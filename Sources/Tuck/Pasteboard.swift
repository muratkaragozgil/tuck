import AppKit
import TuckCore

/// Watches the general pasteboard. macOS has no notification for pasteboard changes, so this polls
/// `changeCount`, a number that reveals nothing about the contents and reading it raises no privacy alert.
@MainActor
final class PasteboardMonitor {
    private let pasteboard: NSPasteboard
    private var lastChangeCount: Int
    private var timer: Timer?

    var onCopy: ((NSPasteboard) -> Void)?
    var onStateChange: (() -> Void)?

    var isPaused = false {
        didSet { onStateChange?() }
    }
    var ignoreNext = false {
        didSet { onStateChange?() }
    }

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        lastChangeCount = pasteboard.changeCount
    }

    func start() {
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Tuck just wrote to the pasteboard itself: that change is not a new copy.
    func acceptOwnChange() {
        lastChangeCount = pasteboard.changeCount
    }

    private func tick() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        if isPaused { return }
        if ignoreNext {
            ignoreNext = false
            return
        }
        onCopy?(pasteboard)
    }
}

@MainActor
enum PasteboardIO {
    /// Reads what was copied, skipping it entirely (without reading any data) when the rules say so.
    /// The result is raw: `CaptureFilter.finish` compacts pictures and applies the size limit.
    static func read(_ pasteboard: NSPasteboard, rules: CaptureRules, sourceBundleID: String?) -> Result<ClipPayload, SkipReason> {
        let types = (pasteboard.types ?? []).map(\.rawValue)
        if let reason = CaptureFilter.preflight(types: types, sourceBundleID: sourceBundleID, rules: rules) {
            return .failure(reason)
        }
        var items: [[Representation]] = []
        for pasteboardItem in pasteboard.pasteboardItems ?? [] {
            let wanted = CaptureFilter.typesToRead(pasteboardItem.types.map(\.rawValue), rules: rules)
            var representations: [Representation] = []
            for type in wanted {
                if let data = pasteboardItem.data(forType: NSPasteboard.PasteboardType(type)), !data.isEmpty {
                    representations.append(Representation(type: type, data: data))
                }
            }
            items.append(representations)
        }
        return .success(ClipPayload(items: items))
    }

    /// Puts an entry back on the pasteboard, exactly as it was copied, or as plain text.
    static func write(_ payload: ClipPayload, plainText: String?, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if let plainText {
            pasteboard.setString(plainText, forType: .string)
            return
        }
        let items = payload.items.map { representations -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for representation in representations {
                item.setData(representation.data, forType: NSPasteboard.PasteboardType(representation.type))
            }
            return item
        }
        pasteboard.writeObjects(items)
    }
}
