import AppKit
import Carbon.HIToolbox
import TuckCore

/// The history panel: a search field, the list, a preview, and a footer with the keys.
@MainActor
final class PanelController: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    static let size = NSSize(width: 800, height: 480)

    private unowned let host: PanelHost
    let panel: ClipPanel
    private let background = NSVisualEffectView()
    private let searchField = NSTextField()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let preview = PreviewView()
    private let countLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: "")
    private var rows: [ClipItem] = []
    private var lastHidden = Date.distantPast

    /// Digit keys by key code, so ⌘⇧1 is still "1" whatever shift does on the layout.
    private static let digitKeys: [UInt16: Int] = [
        UInt16(kVK_ANSI_1): 1, UInt16(kVK_ANSI_2): 2, UInt16(kVK_ANSI_3): 3, UInt16(kVK_ANSI_4): 4, UInt16(kVK_ANSI_5): 5,
        UInt16(kVK_ANSI_6): 6, UInt16(kVK_ANSI_7): 7, UInt16(kVK_ANSI_8): 8, UInt16(kVK_ANSI_9): 9,
    ]

    init(host: PanelHost) {
        self.host = host
        panel = ClipPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true)
        super.init()
        configurePanel()
        buildLayout()
    }

    // MARK: - Showing and hiding

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    /// A click on the menu bar icon first takes the keyboard from the panel, which hides it;
    /// that click must not open it again.
    func toggleFromStatusItem() {
        if isVisible {
            hide()
        } else if Date().timeIntervalSince(lastHidden) > 0.3 {
            show()
        }
    }

    func show() {
        searchField.stringValue = ""
        reload(keepSelection: false)
        place()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        lastHidden = Date()
    }

    func historyChanged() {
        guard panel.isVisible else { return }
        reload(keepSelection: true)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: - Layout

    private func configurePanel() {
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Keeps the history out of screenshots, screen recordings and screen sharing.
        panel.sharingType = .none
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
    }

    private func buildLayout() {
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 14)
        panel.contentView = background

        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        glass.symbolConfiguration = .init(pointSize: 16, weight: .medium)
        glass.contentTintColor = .secondaryLabelColor

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 19, weight: .regular)
        searchField.placeholderString = "Search your clipboard…"
        searchField.cell?.isScrollable = true
        searchField.cell?.wraps = false
        searchField.delegate = self

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("clip"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .inset
        tableView.rowHeight = 32
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.backgroundColor = .clear
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.refusesFirstResponder = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)

        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let topLine = Self.separator()
        let middleLine = Self.separator()
        let bottomLine = Self.separator()

        for label in [countLabel, hintLabel] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
        }
        hintLabel.alignment = .right
        hintLabel.lineBreakMode = .byTruncatingHead
        hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        for view in [glass, searchField, topLine, scrollView, middleLine, preview, bottomLine, countLabel, hintLabel, emptyLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }

        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 20),
            glass.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            glass.widthAnchor.constraint(equalToConstant: 20),

            searchField.topAnchor.constraint(equalTo: background.topAnchor, constant: 16),
            searchField.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -20),
            searchField.heightAnchor.constraint(equalToConstant: 26),

            topLine.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 14),
            topLine.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: background.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scrollView.widthAnchor.constraint(equalToConstant: 390),
            scrollView.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),

            middleLine.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            middleLine.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),
            middleLine.leadingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            middleLine.widthAnchor.constraint(equalToConstant: 1),

            preview.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            preview.leadingAnchor.constraint(equalTo: middleLine.trailingAnchor),
            preview.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),

            bottomLine.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -30),

            countLabel.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 16),
            countLabel.centerYAnchor.constraint(equalTo: background.bottomAnchor, constant: -15),
            hintLabel.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
            hintLabel.centerYAnchor.constraint(equalTo: countLabel.centerYAnchor),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: countLabel.trailingAnchor, constant: 16),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])
    }

    private static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    private func place() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let size = panel.frame.size
        var origin: NSPoint
        switch host.settings.panelPosition {
        case .center:
            origin = NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + frame.height * 0.08)
        case .cursor:
            origin = NSPoint(x: mouse.x + 8, y: mouse.y - size.height - 8)
        }
        origin.x = min(max(origin.x, frame.minX + 8), frame.maxX - size.width - 8)
        origin.y = min(max(origin.y, frame.minY + 8), frame.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    // MARK: - Content

    /// Fills the list for the current query.
    func reload(keepSelection: Bool) {
        let previousID = keepSelection ? selectedItem?.id : nil
        let previousRow = tableView.selectedRow
        rows = host.items(matching: searchField.stringValue)
        tableView.reloadData()

        var target: Int? = rows.isEmpty ? nil : 0
        if keepSelection, !rows.isEmpty {
            if let previousID, let index = rows.firstIndex(where: { $0.id == previousID }) {
                target = index
            } else if previousRow >= 0 {
                target = min(previousRow, rows.count - 1)
            }
        }
        if let target {
            select(row: target)
        } else {
            tableView.deselectAll(nil)
        }

        emptyLabel.isHidden = !rows.isEmpty
        emptyLabel.stringValue = host.totalCount == 0 ? "Nothing copied yet." : "No matches."
        updateFooter()
        updatePreview()
    }

    /// For drawing the panel from sample data: types a query and selects a row.
    func prepareForSnapshot(query: String, selectedRow: Int) {
        searchField.stringValue = query
        reload(keepSelection: false)
        select(row: selectedRow)
        background.layoutSubtreeIfNeeded()
    }

    var contentView: NSView { background }

    private func updateFooter() {
        let total = host.totalCount
        let noun = total == 1 ? "item" : "items"
        var left = rows.count == total ? "\(total) \(noun)" : "\(rows.count) of \(total) \(noun)"
        if host.isPaused { left += "  ·  ⏸ Paused" }
        if let notice = host.notice { left += "  ·  ⚠︎ \(notice)" }
        countLabel.stringValue = left

        let settings = host.settings
        let enter = settings.pasteAutomatically ? "Paste" : "Copy"
        let optionEnter = settings.pasteAutomatically ? "Copy" : "Paste"
        let shiftEnter = settings.plainTextByDefault ? "Formatted" : "Plain text"
        hintLabel.stringValue = "↩ \(enter)    ⌥↩ \(optionEnter)    ⇧↩ \(shiftEnter)    ⌥P Pin    ⌥⌫ Delete"
    }

    private func updatePreview() {
        guard let item = selectedItem else {
            preview.showPlaceholder(host.totalCount == 0 ? "Copy something and it shows up here." : "")
            return
        }
        preview.show(item)
        guard item.kind == .image else { return }
        let id = item.id
        host.loadPayload(id: id) { [weak self] payload in
            guard let self, let payload, let data = ClipFactory.imageData(in: payload), let image = NSImage(data: data) else { return }
            self.preview.setFullImage(image, for: id)
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ClipCellView.reuseIdentifier, owner: nil) as? ClipCellView ?? ClipCellView()
        cell.configure(rows[row], shortcutNumber: row < 9 ? row + 1 : nil)
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ClipRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updatePreview()
    }

    @objc private func rowDoubleClicked() {
        let row = tableView.clickedRow
        guard rows.indices.contains(row) else { return }
        use(rows[row], flags: NSApp.currentEvent?.modifierFlags ?? [])
    }

    private var selectedItem: ClipItem? {
        rows.indices.contains(tableView.selectedRow) ? rows[tableView.selectedRow] : nil
    }

    private func select(row: Int) {
        guard rows.indices.contains(row) else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    private func moveSelection(by delta: Int) {
        guard !rows.isEmpty else { return }
        let current = tableView.selectedRow
        select(row: current < 0 ? 0 : min(max(current + delta, 0), rows.count - 1))
    }

    // MARK: - Keyboard

    func controlTextDidChange(_ notification: Notification) {
        reload(keepSelection: false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1)
        case #selector(NSResponder.pageUp(_:)), #selector(NSResponder.scrollPageUp(_:)):
            moveSelection(by: -8)
        case #selector(NSResponder.pageDown(_:)), #selector(NSResponder.scrollPageDown(_:)):
            moveSelection(by: 8)
        case #selector(NSResponder.moveToBeginningOfDocument(_:)), #selector(NSResponder.scrollToBeginningOfDocument(_:)):
            select(row: 0)
        case #selector(NSResponder.moveToEndOfDocument(_:)), #selector(NSResponder.scrollToEndOfDocument(_:)):
            select(row: rows.count - 1)
        case #selector(NSResponder.insertNewline(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertLineBreak(_:)):
            useSelected(flags: NSApp.currentEvent?.modifierFlags ?? [])
        case #selector(NSResponder.cancelOperation(_:)):
            if searchField.stringValue.isEmpty {
                hide()
            } else {
                searchField.stringValue = ""
                reload(keepSelection: false)
            }
        default:
            return false
        }
        return true
    }

    /// Shortcuts the search field would otherwise swallow.
    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if flags.contains(.command), !flags.contains(.control), let digit = Self.digitKeys[event.keyCode] {
            guard digit <= rows.count else {
                NSSound.beep()
                return true
            }
            use(rows[digit - 1], flags: flags)
            return true
        }
        if flags == .option, key == "p" {
            if let item = selectedItem { host.togglePin(item.id) }
            return true
        }
        if flags == .option, event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
            if let item = selectedItem { host.delete(item.id) }
            return true
        }
        if flags == .command, key == "," {
            host.openSettings()
            return true
        }
        if flags == .command, key == "w" {
            hide()
            return true
        }
        return false
    }

    private func useSelected(flags: NSEvent.ModifierFlags) {
        guard let item = selectedItem else {
            NSSound.beep()
            return
        }
        use(item, flags: flags)
    }

    /// ↩ does what the settings say; ⌥ swaps paste and copy; ⇧ swaps formatted and plain.
    private func use(_ item: ClipItem, flags: NSEvent.ModifierFlags) {
        let settings = host.settings
        host.use(item, mode: UseMode(
            paste: settings.pasteAutomatically != flags.contains(.option),
            plainText: settings.plainTextByDefault != flags.contains(.shift)))
    }
}
