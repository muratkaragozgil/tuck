import AppKit
import TuckCore

/// A borderless panel that takes the keyboard without activating Tuck, so the app the user
/// was in stays in front and receives the paste.
final class ClipPanel: NSPanel {
    /// Sees every key press first; returns true when it handled it.
    var keyHandler: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let keyHandler, keyHandler(event) {
            return
        }
        super.sendEvent(event)
    }
}

/// Draws the selection in the accent colour even though the table never holds the keyboard focus
/// (the search field does).
final class ClipRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

final class ClipCellView: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("ClipCell")

    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let pin = NSImageView()
    private let shortcut = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseIdentifier
        imageView = icon
        textField = title

        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 13)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pin.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")
        pin.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
        shortcut.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        shortcut.alignment = .right

        for view in [icon, title, pin, shortcut] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            pin.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 6),
            pin.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcut.leadingAnchor.constraint(equalTo: pin.trailingAnchor, constant: 4),
            shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            shortcut.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcut.widthAnchor.constraint(equalToConstant: 26),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ item: ClipItem, shortcutNumber: Int?) {
        title.stringValue = item.title
        icon.image = Self.image(for: item)
        pin.isHidden = !item.isPinned
        shortcut.stringValue = shortcutNumber.map { "⌘\($0)" } ?? ""
        updateColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateColors() }
    }

    private func updateColors() {
        let selected = backgroundStyle == .emphasized
        shortcut.textColor = selected ? NSColor.white.withAlphaComponent(0.8) : .tertiaryLabelColor
        pin.contentTintColor = selected ? .white : .systemOrange
    }

    static func image(for item: ClipItem) -> NSImage? {
        if item.kind == .image, let data = item.thumbnail, let image = NSImage(data: data) {
            return image
        }
        if let icon = AppIcons.icon(forBundleID: item.sourceBundleID) {
            return icon
        }
        let symbol = switch item.kind {
        case .text: "text.alignleft"
        case .richText: "doc.richtext"
        case .image: "photo"
        case .file: "doc"
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }
}

/// The right-hand side of the panel: the selected entry in full, and what is known about it.
final class PreviewView: NSView {
    private let textScroll = NSTextView.scrollableTextView()
    private let imageView = NSImageView()
    private let separator = NSBox()
    private let metaLabel = NSTextField(wrappingLabelWithString: "")
    private let placeholder = NSTextField(labelWithString: "")
    private var shownID: UUID?

    private var textView: NSTextView {
        // scrollableTextView() always holds an NSTextView.
        textScroll.documentView as! NSTextView
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        textScroll.drawsBackground = false
        textScroll.borderType = .noBorder
        textScroll.hasVerticalScroller = true
        textScroll.autohidesScrollers = true
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 12)

        imageView.imageScaling = .scaleProportionallyDown
        // A picture must never size the panel: its natural size would push the window open.
        for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            imageView.setContentCompressionResistancePriority(.defaultLow - 1, for: orientation)
            imageView.setContentHuggingPriority(.defaultLow - 1, for: orientation)
        }
        imageView.imageAlignment = .alignCenter
        separator.boxType = .separator
        metaLabel.font = .systemFont(ofSize: 11)
        metaLabel.textColor = .secondaryLabelColor
        placeholder.font = .systemFont(ofSize: 12)
        placeholder.textColor = .tertiaryLabelColor
        placeholder.alignment = .center

        for view in [textScroll, imageView, separator, metaLabel, placeholder] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            textScroll.topAnchor.constraint(equalTo: topAnchor),
            textScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            textScroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            textScroll.bottomAnchor.constraint(equalTo: separator.topAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            imageView.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -14),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            separator.bottomAnchor.constraint(equalTo: metaLabel.topAnchor, constant: -10),
            metaLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            metaLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            metaLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            placeholder.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: ClipItem?) {
        shownID = item?.id
        guard let item else {
            textScroll.isHidden = true
            imageView.isHidden = true
            separator.isHidden = true
            metaLabel.stringValue = ""
            placeholder.isHidden = false
            return
        }
        placeholder.isHidden = true
        separator.isHidden = false
        if item.kind == .image {
            textScroll.isHidden = true
            imageView.isHidden = false
            imageView.image = item.thumbnail.flatMap { NSImage(data: $0) }
        } else {
            imageView.isHidden = true
            textScroll.isHidden = false
            let text = item.searchText.isEmpty ? item.title : item.searchText
            textView.string = String(text.prefix(60_000))
            textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            textView.textColor = .labelColor
            textView.scrollToBeginningOfDocument(nil)
        }
        metaLabel.stringValue = Self.describe(item)
    }

    func showPlaceholder(_ text: String) {
        show(nil)
        placeholder.stringValue = text
    }

    /// Replaces the thumbnail with the full image once it has been read from disk.
    func setFullImage(_ image: NSImage, for id: UUID) {
        guard id == shownID else { return }
        imageView.image = image
    }

    static func describe(_ item: ClipItem) -> String {
        var lines: [String] = []
        let kind = switch item.kind {
        case .text: "Text"
        case .richText: "Rich text"
        case .image: "Image"
        case .file: "File"
        }
        if let width = item.imageWidth, let height = item.imageHeight {
            lines.append("\(kind) · \(width)×\(height) pixels · \(Format.bytes(item.byteCount))")
        } else if item.kind == .text || item.kind == .richText {
            lines.append("\(kind) · \(item.searchText.count) characters · \(Format.bytes(item.byteCount))")
        } else {
            lines.append("\(kind) · \(Format.bytes(item.byteCount))")
        }
        lines.append("From \(item.sourceAppName ?? "an unknown app")")
        var when = "Copied \(Format.relative(item.lastCopiedAt))"
        if item.copyCount > 1 { when += " · \(item.copyCount) times" }
        lines.append(when)
        if item.isPinned { lines.append("Pinned") }
        return lines.joined(separator: "\n")
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = cache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 32, height: 32)
        cache[bundleID] = icon
        return icon
    }
}

@MainActor
enum Format {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale.autoupdatingCurrent
        formatter.unitsStyle = .full
        return formatter
    }()

    static func relative(_ date: Date) -> String {
        if abs(date.timeIntervalSinceNow) < 5 { return "just now" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
}
