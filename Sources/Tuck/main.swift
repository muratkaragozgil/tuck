import AppKit

let arguments = CommandLine.arguments

// `Tuck --self-test`: checks the sandbox, keychain, encryption and pasteboard handling of this very
// binary, on private pasteboards (the user's clipboard is never touched), then exits.
if arguments.contains("--self-test") {
    let code = MainActor.assumeIsolated {
        _ = NSApplication.shared
        return SelfTest.run()
    }
    exit(code)
}

// `Tuck --snapshot <folder>`: draws the panel from sample data into PNG files, then exits.
if let flag = arguments.firstIndex(of: "--snapshot"), arguments.indices.contains(flag + 1) {
    let folder = arguments[flag + 1]
    let code = MainActor.assumeIsolated {
        _ = NSApplication.shared
        return Snapshot.render(to: folder)
    }
    exit(code)
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
