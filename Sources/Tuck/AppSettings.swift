import AppKit
import Carbon.HIToolbox
import TuckCore

/// A global shortcut: a virtual key code and a Carbon modifier mask.
struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let standard = HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey | shiftKey))

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        return mask
    }

    @MainActor var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + KeyboardLayout.keyName(for: UInt16(keyCode))
    }
}

enum PanelPosition: String, CaseIterable, Identifiable {
    case center
    case cursor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .center: "Center of the screen"
        case .cursor: "Next to the pointer"
        }
    }
}

enum SettingsChange {
    case hotKey
    case historyLimit
    case retention
    case persistence
    case appearance
    case capture
}

/// The user's settings, kept in the app's own (sandboxed) preferences. None of them is secret.
@MainActor
final class AppSettings: ObservableObject {
    static let defaultIgnoredApps = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "org.keepassxc.keepassxc",
    ]

    private enum Key {
        static let hotKey = "hotKey"
        static let pasteAutomatically = "pasteAutomatically"
        static let plainTextByDefault = "plainTextByDefault"
        static let panelPosition = "panelPosition"
        static let historyLimit = "historyLimit"
        static let retentionDays = "retentionDays"
        static let persistHistory = "persistHistory"
        static let clearOnQuit = "clearOnQuit"
        static let ignoreRemoteClipboard = "ignoreRemoteClipboard"
        static let captureRichText = "captureRichText"
        static let captureImages = "captureImages"
        static let captureFiles = "captureFiles"
        static let maxItemMB = "maxItemMB"
        static let ignoredBundleIDs = "ignoredBundleIDs"
        static let ignoredTypes = "ignoredTypes"
    }

    private let defaults: UserDefaults
    /// Called after a setting has changed and been saved.
    var onChange: ((SettingsChange) -> Void)?

    @Published var hotKey: HotKeyCombo {
        didSet {
            defaults.set(try? JSONEncoder().encode(hotKey), forKey: Key.hotKey)
            onChange?(.hotKey)
        }
    }
    @Published var pasteAutomatically: Bool {
        didSet { save(pasteAutomatically, Key.pasteAutomatically, .appearance) }
    }
    @Published var plainTextByDefault: Bool {
        didSet { save(plainTextByDefault, Key.plainTextByDefault, .appearance) }
    }
    @Published var panelPosition: PanelPosition {
        didSet { save(panelPosition.rawValue, Key.panelPosition, .appearance) }
    }
    @Published var historyLimit: Int {
        didSet { save(historyLimit, Key.historyLimit, .historyLimit) }
    }
    /// 0 keeps entries forever.
    @Published var retentionDays: Int {
        didSet { save(retentionDays, Key.retentionDays, .retention) }
    }
    @Published var persistHistory: Bool {
        didSet { save(persistHistory, Key.persistHistory, .persistence) }
    }
    @Published var clearOnQuit: Bool {
        didSet { save(clearOnQuit, Key.clearOnQuit, .capture) }
    }
    @Published var ignoreRemoteClipboard: Bool {
        didSet { save(ignoreRemoteClipboard, Key.ignoreRemoteClipboard, .capture) }
    }
    @Published var captureRichText: Bool {
        didSet { save(captureRichText, Key.captureRichText, .capture) }
    }
    @Published var captureImages: Bool {
        didSet { save(captureImages, Key.captureImages, .capture) }
    }
    @Published var captureFiles: Bool {
        didSet { save(captureFiles, Key.captureFiles, .capture) }
    }
    @Published var maxItemMB: Int {
        didSet { save(maxItemMB, Key.maxItemMB, .capture) }
    }
    @Published var ignoredBundleIDs: [String] {
        didSet { save(ignoredBundleIDs, Key.ignoredBundleIDs, .capture) }
    }
    @Published var ignoredTypes: [String] {
        didSet { save(ignoredTypes, Key.ignoredTypes, .capture) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.pasteAutomatically: true,
            Key.plainTextByDefault: false,
            Key.panelPosition: PanelPosition.center.rawValue,
            Key.historyLimit: 200,
            Key.retentionDays: 30,
            Key.persistHistory: true,
            Key.clearOnQuit: false,
            Key.ignoreRemoteClipboard: false,
            Key.captureRichText: true,
            Key.captureImages: true,
            Key.captureFiles: true,
            Key.maxItemMB: 25,
            Key.ignoredBundleIDs: Self.defaultIgnoredApps,
            Key.ignoredTypes: PasteboardTypes.defaultIgnored,
        ])
        hotKey = defaults.data(forKey: Key.hotKey).flatMap { try? JSONDecoder().decode(HotKeyCombo.self, from: $0) } ?? .standard
        pasteAutomatically = defaults.bool(forKey: Key.pasteAutomatically)
        plainTextByDefault = defaults.bool(forKey: Key.plainTextByDefault)
        panelPosition = PanelPosition(rawValue: defaults.string(forKey: Key.panelPosition) ?? "") ?? .center
        historyLimit = defaults.integer(forKey: Key.historyLimit)
        retentionDays = defaults.integer(forKey: Key.retentionDays)
        persistHistory = defaults.bool(forKey: Key.persistHistory)
        clearOnQuit = defaults.bool(forKey: Key.clearOnQuit)
        ignoreRemoteClipboard = defaults.bool(forKey: Key.ignoreRemoteClipboard)
        captureRichText = defaults.bool(forKey: Key.captureRichText)
        captureImages = defaults.bool(forKey: Key.captureImages)
        captureFiles = defaults.bool(forKey: Key.captureFiles)
        maxItemMB = defaults.integer(forKey: Key.maxItemMB)
        ignoredBundleIDs = defaults.stringArray(forKey: Key.ignoredBundleIDs) ?? Self.defaultIgnoredApps
        ignoredTypes = defaults.stringArray(forKey: Key.ignoredTypes) ?? PasteboardTypes.defaultIgnored
    }

    var captureRules: CaptureRules {
        CaptureRules(
            ignoredTypes: Set(ignoredTypes),
            ignoredBundleIDs: Set(ignoredBundleIDs),
            ignoreRemoteClipboard: ignoreRemoteClipboard,
            captureRichText: captureRichText,
            captureImages: captureImages,
            captureFiles: captureFiles,
            maxItemBytes: max(maxItemMB, 1) * 1024 * 1024
        )
    }

    private func save(_ value: Any, _ key: String, _ change: SettingsChange) {
        defaults.set(value, forKey: key)
        onChange?(change)
    }
}
