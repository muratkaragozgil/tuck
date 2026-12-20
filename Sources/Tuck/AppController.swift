import AppKit
import CryptoKit
import TuckCore

/// How an entry chosen in the panel is used.
struct UseMode {
    var paste: Bool
    var plainText: Bool
}

/// What the settings window and the menu show about the app's state.
@MainActor
final class AppStatus: ObservableObject {
    @Published var hotKeyProblem: String?
    @Published var storageProblem: String?
    @Published var isPaused = false
    @Published var ignoreNext = false
    @Published var itemCount = 0
    /// Why the last copy was not kept, when it was too big: shown in the panel until the next copy is kept.
    @Published var skippedNotice: String?
    /// Whether the menu bar icon is shown (the user can also ⌘-drag it away).
    @Published var menuBarIconVisible = true
}

/// What the panel needs from the app (an interface, so the panel can also be drawn from sample data).
@MainActor
protocol PanelHost: AnyObject {
    var settings: AppSettings { get }
    var isPaused: Bool { get }
    var totalCount: Int { get }
    var notice: String? { get }
    func items(matching query: String) -> [ClipItem]
    func use(_ item: ClipItem, mode: UseMode)
    func togglePin(_ id: UUID)
    func delete(_ id: UUID)
    func loadPayload(id: UUID, completion: @escaping @MainActor @Sendable (ClipPayload?) -> Void)
    func openSettings()
}

@MainActor
final class AppController: PanelHost {
    static let bundleID = "io.target1m.tuck"

    let settings: AppSettings
    let status = AppStatus()

    private(set) var history = History()
    private let searchIndex = SearchIndex()
    private let keyProvider = KeychainKeyProvider(service: AppController.bundleID, account: "history-key")
    private var persistence: Persistence?
    /// Payloads when the history is kept in memory only (and nowhere else).
    private var memoryPayloads: [UUID: ClipPayload] = [:]

    private let monitor = PasteboardMonitor()
    private var hotKey: GlobalHotKey?
    private var panel: PanelController?
    private var statusItem: StatusItemController?
    private let settingsWindow = SettingsWindowController()
    private var saveTask: Task<Void, Never>?
    private var housekeeping: Timer?

    init(settings: AppSettings) {
        self.settings = settings
    }

    static var storageDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tuck", isDirectory: true)
    }

    // MARK: - Life cycle

    func start() {
        if settings.persistHistory {
            openStorage(adoptingCurrentHistory: false)
        }
        purgeExpired()

        monitor.onCopy = { [weak self] pasteboard in self?.capture(from: pasteboard) }
        monitor.onStateChange = { [weak self] in self?.monitorStateChanged() }
        monitor.start()

        panel = PanelController(host: self)
        statusItem = StatusItemController(app: self)
        hotKey = GlobalHotKey { [weak self] in self?.togglePanel() }
        registerHotKey()
        settings.onChange = { [weak self] change in self?.settingsChanged(change) }

        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.purgeExpired() }
        }
        RunLoop.main.add(timer, forMode: .common)
        housekeeping = timer
        historyDidChange(save: false)
    }

    func prepareForQuit() {
        if settings.clearOnQuit {
            discardPayloads(history.removeAll(keepPinned: true))
        }
        saveTask?.cancel()
        persistence?.saveIndex(history.items)
        persistence?.flush()
    }

    // MARK: - Storage

    private func makePersistence() throws -> Persistence {
        let key = try keyProvider.loadKey(createIfMissing: true)
        return Persistence(store: try HistoryStore(directory: Self.storageDirectory, sealer: Sealer(key: key)))
    }

    /// Opens the encrypted store. At launch it loads what is there; when the user switches saving on,
    /// it replaces whatever is there with the history in memory.
    private func openStorage(adoptingCurrentHistory: Bool) {
        status.storageProblem = nil
        let store: Persistence
        do {
            store = try makePersistence()
        } catch {
            status.storageProblem = "The encryption key could not be read from the keychain, so history is kept in memory only for this session."
            return
        }
        if adoptingCurrentHistory {
            store.eraseAll()
            for (id, payload) in memoryPayloads {
                store.savePayload(payload, id: id)
            }
            memoryPayloads = [:]
            store.saveIndex(history.items)
        } else {
            do {
                if let items = try store.loadIndex() {
                    history = History(items: items)
                }
            } catch {
                // These files were sealed with a key that is gone; nothing can ever read them again.
                store.eraseAll()
                status.storageProblem = "The saved history could not be opened with this key and was deleted."
            }
            store.removeOrphans(keeping: Set(history.items.map(\.id)))
        }
        persistence = store
    }

    /// Moves the history into memory, deletes it from disk and destroys the key that sealed it.
    private func closeStorage() {
        guard let store = persistence else { return }
        for item in history.items {
            if let payload = store.loadPayloadNow(id: item.id) {
                memoryPayloads[item.id] = payload
            }
        }
        store.eraseAll()
        persistence = nil
        try? keyProvider.deleteKey()
        status.storageProblem = nil
    }

    private func storePayload(_ payload: ClipPayload, id: UUID) {
        if let persistence {
            persistence.savePayload(payload, id: id)
        } else {
            memoryPayloads[id] = payload
        }
    }

    private func discardPayloads(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        for id in ids { memoryPayloads[id] = nil }
        persistence?.deletePayloads(ids)
    }

    private func payloadNow(for id: UUID) -> ClipPayload? {
        memoryPayloads[id] ?? persistence?.loadPayloadNow(id: id)
    }

    func loadPayload(id: UUID, completion: @escaping @MainActor @Sendable (ClipPayload?) -> Void) {
        if let payload = memoryPayloads[id] {
            completion(payload)
        } else if let persistence {
            persistence.loadPayload(id: id, completion: completion)
        } else {
            completion(nil)
        }
    }

    private func scheduleIndexSave() {
        guard persistence != nil else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.persistence?.saveIndex(self.history.items)
        }
    }

    // MARK: - Capture

    private func capture(from pasteboard: NSPasteboard) {
        let front = NSWorkspace.shared.frontmostApplication
        let bundleID = front?.bundleIdentifier
        let appName = front?.localizedName
        let rules = settings.captureRules
        guard case .success(let raw) = PasteboardIO.read(pasteboard, rules: rules, sourceBundleID: bundleID) else { return }
        let copiedAt = Date()
        // Turning a 50 MB TIFF into PNG and drawing its thumbnail takes a moment: not on the main thread.
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = CaptureFilter.finish(raw, rules: rules).map { payload in
                (payload, ClipFactory.makeItem(payload: payload, sourceBundleID: bundleID, sourceAppName: appName, now: copiedAt))
            }
            await self?.store(captured: result)
        }
    }

    private func store(captured result: Result<(ClipPayload, ClipItem), SkipReason>) {
        switch result {
        case .success(let (payload, item)):
            status.skippedNotice = nil
            let (outcome, evicted) = history.insert(item, limit: settings.historyLimit)
            storePayload(payload, id: outcome.id)
            discardPayloads(evicted)
            historyDidChange()
        case .failure(.tooLarge(let bytes)):
            status.skippedNotice = "Last copy not kept: \(Format.bytes(bytes)), the limit is \(settings.maxItemMB) MB"
            panel?.historyChanged()
        case .failure:
            break
        }
    }

    private func historyDidChange(save: Bool = true) {
        status.itemCount = history.items.count
        searchIndex.prune(keeping: Set(history.items.map(\.id)))
        panel?.historyChanged()
        if save { scheduleIndexSave() }
    }

    private func purgeExpired() {
        guard settings.retentionDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(settings.retentionDays) * 86_400)
        let removed = history.purge(olderThan: cutoff)
        guard !removed.isEmpty else { return }
        discardPayloads(removed)
        historyDidChange()
    }

    // MARK: - PanelHost

    var isPaused: Bool { monitor.isPaused }
    var totalCount: Int { history.items.count }
    var notice: String? { status.skippedNotice }

    func items(matching query: String) -> [ClipItem] {
        Search.filter(history.items, query: query, index: searchIndex)
    }

    func use(_ item: ClipItem, mode: UseMode) {
        guard let payload = payloadNow(for: item.id) else {
            NSSound.beep()
            return
        }
        let plain = mode.plainText && item.kind == .richText ? ClipFactory.plainText(of: payload) : nil
        PasteboardIO.write(payload, plainText: plain, to: .general)
        monitor.acceptOwnChange()
        history.markUsed(id: item.id, at: Date())
        panel?.hide()
        historyDidChange()

        guard mode.paste else { return }
        if Paster.hasPermission {
            Task { @MainActor in
                // Give the app in front a moment to take the keyboard back from the panel.
                try? await Task.sleep(for: .milliseconds(60))
                Paster.pasteIntoFrontApp()
            }
        } else {
            Paster.requestPermission()
        }
    }

    func togglePin(_ id: UUID) {
        guard let item = history.item(id: id) else { return }
        history.setPinned(!item.isPinned, id: id, at: Date())
        historyDidChange()
    }

    func delete(_ id: UUID) {
        guard history.remove(id: id) else { return }
        discardPayloads([id])
        historyDidChange()
    }

    func openSettings() {
        panel?.hide()
        settingsWindow.show(app: self)
    }

    func setMenuBarIconVisible(_ visible: Bool) {
        statusItem?.isVisible = visible
    }

    // MARK: - Commands

    func togglePanel() {
        panel?.toggle()
    }

    func togglePanelFromMenuBar() {
        panel?.toggleFromStatusItem()
    }

    func togglePause() {
        monitor.isPaused.toggle()
    }

    func ignoreNextCopy() {
        monitor.ignoreNext.toggle()
    }

    /// Removes every unpinned entry.
    func clearHistory() {
        discardPayloads(history.removeAll(keepPinned: true))
        historyDidChange()
    }

    /// Removes everything, pinned entries included, and replaces the encryption key.
    func eraseEverything() {
        _ = history.removeAll(keepPinned: false)
        memoryPayloads = [:]
        if let store = persistence {
            store.eraseAll()
            persistence = nil
            try? keyProvider.deleteKey()
            openStorage(adoptingCurrentHistory: true)
        }
        historyDidChange()
    }

    func setHotKeySuspended(_ suspended: Bool) {
        if suspended {
            hotKey?.unregister()
        } else {
            registerHotKey()
        }
    }

    private func registerHotKey() {
        guard let hotKey else { return }
        if hotKey.register(settings.hotKey) {
            status.hotKeyProblem = nil
        } else {
            status.hotKeyProblem = "Another app is using \(settings.hotKey.display). Choose another shortcut."
        }
    }

    private func monitorStateChanged() {
        status.isPaused = monitor.isPaused
        status.ignoreNext = monitor.ignoreNext
        statusItem?.refresh()
        panel?.historyChanged()
    }

    private func settingsChanged(_ change: SettingsChange) {
        switch change {
        case .hotKey:
            registerHotKey()
        case .historyLimit:
            discardPayloads(history.trim(limit: settings.historyLimit))
            historyDidChange()
        case .retention:
            purgeExpired()
        case .persistence:
            if settings.persistHistory {
                if persistence == nil { openStorage(adoptingCurrentHistory: true) }
            } else {
                closeStorage()
            }
        case .appearance:
            panel?.historyChanged()
        case .capture:
            break
        }
    }
}
