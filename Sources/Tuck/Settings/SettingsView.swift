import AppKit
import Combine
import ServiceManagement
import SwiftUI
import TuckCore

/// The Settings window, laid out like the system's own: one toolbar button per pane (symbol over
/// label), and the window titled after the pane shown.
///
/// The panes are SwiftUI, hosted one per tab of an `NSTabViewController`. A SwiftUI `TabView` is
/// not used: since macOS 26 it moves its tabs into the title bar as one segmented control.
@MainActor
final class SettingsWindowController {
    static let paneSize = NSSize(width: 600, height: 520)
    private var window: NSWindow?

    func show(app: AppController) {
        if window == nil {
            window = Self.makeWindow(app: app)
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(app: AppController) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []
        addPane(GeneralPane(app: app, settings: app.settings, status: app.status), title: "General", symbol: "gearshape", to: tabs)
        addPane(HistoryPane(app: app, settings: app.settings, status: app.status), title: "History", symbol: "clock.arrow.circlepath", to: tabs)
        addPane(PrivacyPane(settings: app.settings), title: "Privacy", symbol: "hand.raised", to: tabs)
        addPane(AboutPane(), title: "About", symbol: "info.circle", to: tabs)

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setContentSize(paneSize)
        window.center()
        window.setFrameAutosaveName("TuckSettings")
        return window
    }

    private static func addPane<Pane: View>(_ pane: Pane, title: String, symbol: String, to tabs: NSTabViewController) {
        let host = NSHostingController(rootView: pane.frame(width: paneSize.width, height: paneSize.height))
        host.title = title
        host.preferredContentSize = paneSize
        let item = NSTabViewItem(viewController: host)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        tabs.addTabViewItem(item)
    }
}

// MARK: - General

struct GeneralPane: View {
    let app: AppController
    @ObservedObject var settings: AppSettings
    @ObservedObject var status: AppStatus
    @State private var canPaste = Paster.hasPermission
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginNote: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Open the history with") {
                    HotKeyRecorderView(combo: $settings.hotKey) { recording in
                        app.setHotKeySuspended(recording)
                    }
                    .frame(width: 200, height: 24)
                }
                if let problem = status.hotKeyProblem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Picker("Show the panel", selection: $settings.panelPosition) {
                    ForEach(PanelPosition.allCases) { Text($0.title).tag($0) }
                }
            }

            Section {
                Toggle("Paste into the app in front", isOn: $settings.pasteAutomatically)
                Toggle("Paste as plain text by default", isOn: $settings.plainTextByDefault)
                if settings.pasteAutomatically {
                    if canPaste {
                        Label("Accessibility access is granted.", systemImage: "checkmark.circle").foregroundStyle(.green)
                    } else {
                        HStack {
                            Label("Pasting needs Accessibility access.", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Allow…") {
                                Paster.requestPermission()
                                Paster.openAccessibilitySettings()
                            }
                        }
                    }
                }
            } header: {
                Text("Pasting")
            } footer: {
                Text("In the panel, ↩ does what is set here, ⌥↩ does the other, and ⇧↩ switches between formatted and plain text. ⌘1 to ⌘9 use the first nine entries. Accessibility access is used for one thing only: sending ⌘V.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Open Tuck at login", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                if let loginNote {
                    Text(loginNote).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Show Tuck in the menu bar", isOn: Binding(get: { status.menuBarIconVisible }, set: { app.setMenuBarIconVisible($0) }))
            } footer: {
                Text("With the icon hidden, \(settings.hotKey.display) still opens the history. To come back here, open Tuck again from Spotlight, Raycast or the Applications folder. You can also ⌘-drag the icon out of the menu bar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            canPaste = Paster.hasPermission
        }
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            canPaste = Paster.hasPermission
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginNote = SMAppService.mainApp.status == .requiresApproval
                ? "Approve Tuck in System Settings → General → Login Items."
                : nil
        } catch {
            loginNote = "Couldn’t change the login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - History

struct HistoryPane: View {
    let app: AppController
    @ObservedObject var settings: AppSettings
    @ObservedObject var status: AppStatus
    @State private var confirmErase = false

    var body: some View {
        Form {
            Section {
                Picker("Keep up to", selection: $settings.historyLimit) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0) entries").tag($0) }
                }
                Picker("Keep entries for", selection: $settings.retentionDays) {
                    Text("1 day").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("Forever").tag(0)
                }
                Picker("Largest entry", selection: $settings.maxItemMB) {
                    ForEach([5, 10, 25, 50, 100], id: \.self) { Text("\($0) MB").tag($0) }
                }
            } footer: {
                Text("Pinned entries are never removed by either limit. Pictures are stored as lossless PNG. A copy over the size limit keeps only its plain text, or is skipped and the panel says so.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Save the history to disk, encrypted", isOn: $settings.persistHistory)
                Toggle("Clear the history when Tuck quits (keeps pinned)", isOn: $settings.clearOnQuit)
                if let problem = status.storageProblem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } header: {
                Text("Storage")
            } footer: {
                Text("The history is encrypted with AES-256-GCM. Its key stays in this Mac’s keychain and never syncs, and the folder is left out of Time Machine. Turned off, the history lives in memory only, and the saved history and its key are deleted.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text(status.itemCount == 1 ? "1 entry" : "\(status.itemCount) entries")
                    Spacer()
                    Button("Clear History") { app.clearHistory() }
                    Button("Erase Everything…", role: .destructive) { confirmErase = true }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Erase all history?", isPresented: $confirmErase) {
            Button("Erase Everything", role: .destructive) { app.eraseEverything() }
        } message: {
            Text("Every entry, pinned ones included, is deleted and the encryption key is replaced. This can’t be undone.")
        }
    }
}

// MARK: - Privacy

struct PrivacyPane: View {
    @ObservedObject var settings: AppSettings
    @State private var newBundleID = ""
    @State private var newType = ""

    var body: some View {
        Form {
            Section("Keep") {
                Toggle("Rich text (RTF, HTML)", isOn: $settings.captureRichText)
                Toggle("Images", isOn: $settings.captureImages)
                Toggle("Files", isOn: $settings.captureFiles)
                Toggle("Copies from other devices (Universal Clipboard)", isOn: Binding(
                    get: { !settings.ignoreRemoteClipboard },
                    set: { settings.ignoreRemoteClipboard = !$0 }))
            }

            Section {
                ForEach(settings.ignoredBundleIDs, id: \.self) { bundleID in
                    HStack {
                        if let icon = AppIcons.icon(forBundleID: bundleID) {
                            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                        }
                        let name = Self.appName(bundleID)
                        if name == bundleID {
                            Text(bundleID).font(.system(.body, design: .monospaced))
                            Text("not installed").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(name)
                            Text(bundleID).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            settings.ignoredBundleIDs.removeAll { $0 == bundleID }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
                HStack {
                    Menu("Add a Running App") {
                        ForEach(Self.runningApps(), id: \.bundleID) { app in
                            Button(app.name) { addBundleID(app.bundleID) }
                        }
                    }
                    .fixedSize()
                    TextField("or a bundle identifier", text: $newBundleID)
                        .onSubmit { addBundleID(newBundleID) }
                }
            } header: {
                Text("Ignored apps")
            } footer: {
                Text("Nothing copied while one of these apps is in front is kept.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(PasteboardTypes.alwaysIgnored.sorted(), id: \.self) { type in
                    HStack {
                        Text(type).font(.system(.body, design: .monospaced))
                        Spacer()
                        Image(systemName: "lock.fill").foregroundStyle(.secondary).help("Always ignored")
                    }
                }
                ForEach(settings.ignoredTypes, id: \.self) { type in
                    HStack {
                        Text(type).font(.system(.body, design: .monospaced))
                        Spacer()
                        Button {
                            settings.ignoredTypes.removeAll { $0 == type }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
                TextField("Add a type", text: $newType)
                    .onSubmit {
                        let type = newType.trimmingCharacters(in: .whitespaces)
                        if !type.isEmpty, !settings.ignoredTypes.contains(type) { settings.ignoredTypes.append(type) }
                        newType = ""
                    }
            } header: {
                Text("Ignored pasteboard types")
            } footer: {
                Text("Password managers mark the passwords they copy with these types, and Tuck never reads such a copy. The locked ones can’t be removed.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Clipboard access") {
                PasteboardAccessRow()
            }
        }
        .formStyle(.grouped)
    }

    private func addBundleID(_ raw: String) {
        let bundleID = raw.trimmingCharacters(in: .whitespaces)
        if !bundleID.isEmpty, !settings.ignoredBundleIDs.contains(bundleID) {
            settings.ignoredBundleIDs.append(bundleID)
        }
        newBundleID = ""
    }

    static func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func runningApps() -> [(bundleID: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private struct PasteboardAccessRow: View {
    var body: some View {
        if #available(macOS 15.4, *) {
            switch NSPasteboard.general.accessBehavior {
            case .alwaysAllow:
                Label("Tuck may always read the clipboard.", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            case .alwaysDeny:
                Label("Tuck is denied the clipboard, so nothing can be kept.", systemImage: "xmark.octagon")
                    .foregroundStyle(.red)
                note
            case .ask:
                Label("macOS asks before every copy is read.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                note
            default:
                Text("macOS asks the first time Tuck reads a copy: choose Always Allow.")
            }
        } else {
            Text("This version of macOS needs no separate permission.")
        }
    }

    private var note: some View {
        Text("Set Tuck to Always Allow in System Settings → Privacy & Security.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - About

struct AboutPane: View {
    /// Set by the snapshot renderer, which runs outside the app bundle.
    static var infoOverride: [String: Any]?

    private var version: String {
        let info = Self.infoOverride ?? Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "development"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tuck").font(.title.bold())
                    Text("Version \(version)").foregroundStyle(.secondary)
                    Text("A private clipboard history for the Mac.").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                guarantee("network.slash", "No network access. The sandbox grants none, so macOS itself blocks every connection.")
                guarantee("shippingbox", "No third-party code. Apple’s frameworks only.")
                guarantee("lock", "The history is encrypted with AES-256-GCM, its key in your keychain.")
                guarantee("eye.slash", "Password manager copies are never read, and the panel stays out of screenshots and screen sharing.")
                guarantee("chart.bar.xaxis", "No updater, no analytics, no crash reports.")
            }
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func guarantee(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint)
        }
    }
}
