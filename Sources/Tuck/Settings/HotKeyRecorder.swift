import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A button that, once clicked, records the next key combination pressed.
final class HotKeyRecorderButton: NSButton {
    var combo: HotKeyCombo {
        didSet { refreshTitle() }
    }
    var onChange: ((HotKeyCombo) -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    private(set) var isRecording = false

    init(combo: HotKeyCombo) {
        self.combo = combo
        super.init(frame: .zero)
        bezelStyle = .push
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(clicked)
        refreshTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func clicked() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        isRecording = true
        window?.makeFirstResponder(self)
        // The current shortcut is still registered system-wide and would swallow the key press.
        onRecordingChange?(true)
        refreshTitle()
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        onRecordingChange?(false)
        refreshTitle()
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if isRecording {
            record(event)
        } else {
            super.keyDown(with: event)
        }
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == UInt16(kVK_Escape), flags.isEmpty {
            stopRecording()
            return
        }
        // A shortcut needs ⌘, ⌥ or ⌃, or it would take a key away from typing.
        guard !flags.subtracting(.shift).isEmpty else {
            NSSound.beep()
            return
        }
        let newCombo = HotKeyCombo(keyCode: UInt32(event.keyCode), modifiers: HotKeyCombo.carbonModifiers(from: flags))
        combo = newCombo
        onChange?(newCombo)
        stopRecording()
    }

    private func refreshTitle() {
        title = isRecording ? "Press a shortcut…  (⎋ to cancel)" : combo.display
    }
}

struct HotKeyRecorderView: NSViewRepresentable {
    @Binding var combo: HotKeyCombo
    var onRecordingChange: (Bool) -> Void

    func makeNSView(context: Context) -> HotKeyRecorderButton {
        let button = HotKeyRecorderButton(combo: combo)
        button.onChange = { combo = $0 }
        button.onRecordingChange = onRecordingChange
        return button
    }

    func updateNSView(_ button: HotKeyRecorderButton, context: Context) {
        if !button.isRecording, button.combo != combo {
            button.combo = combo
        }
    }
}
