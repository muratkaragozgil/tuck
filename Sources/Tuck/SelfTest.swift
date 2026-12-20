import AppKit
import CryptoKit
import TuckCore
import Security

/// Checks, from inside the signed app, what the unit tests cannot: that the sandbox is really on,
/// that no network entitlement is granted, and that keychain, encryption and pasteboard work there.
/// It uses private, uniquely named pasteboards and a throwaway key: the user's clipboard and
/// history are never touched.
@MainActor
enum SelfTest {
    private static var failures = 0

    static func run() -> Int32 {
        print("Tuck self-test")
        checkSandbox()
        checkKeychain()
        checkStore()
        checkPasteboard()
        checkPanel()
        report()
        print(failures == 0 ? "\nAll checks passed." : "\n\(failures) checks failed.")
        return failures == 0 ? 0 : 1
    }

    private static func check(_ passed: Bool, _ message: String) {
        print(passed ? "  ✓" : "  ✗", message)
        if !passed { failures += 1 }
    }

    private static func note(_ message: String) {
        print("  •", message)
    }

    private static func entitlement(_ name: String) -> CFTypeRef? {
        guard let task = SecTaskCreateFromSelf(kCFAllocatorDefault) else { return nil }
        return SecTaskCopyValueForEntitlement(task, name as CFString, nil)
    }

    private static func checkSandbox() {
        print("Sandbox")
        check((entitlement("com.apple.security.app-sandbox") as? Bool) == true, "The signature carries the sandbox entitlement")
        check(NSHomeDirectory().contains("/Library/Containers/\(AppController.bundleID)/"), "The home folder is the app’s container")
        check(entitlement("com.apple.security.network.client") == nil, "No entitlement for outgoing network connections")
        check(entitlement("com.apple.security.network.server") == nil, "No entitlement for incoming network connections")

        guard let account = getpwuid(getuid()) else { return }
        let realHome = String(cString: account.pointee.pw_dir)
        let probe = URL(fileURLWithPath: realHome).appendingPathComponent(".tuck-sandbox-probe-\(UUID().uuidString)")
        let wrote = FileManager.default.createFile(atPath: probe.path, contents: Data("x".utf8))
        if wrote { try? FileManager.default.removeItem(at: probe) }
        check(!wrote, "Nothing can be written outside the container")
    }

    private static func checkKeychain() {
        print("Keychain")
        let provider = KeychainKeyProvider(service: AppController.bundleID, account: "self-test-\(UUID().uuidString)")
        do {
            let created = try provider.loadKey(createIfMissing: true)
            let loaded = try provider.loadKey(createIfMissing: false)
            let same = created.withUnsafeBytes { Data($0) } == loaded.withUnsafeBytes { Data($0) }
            check(same && created.bitCount == 256, "A 256-bit key is created and read back")
            try provider.deleteKey()
            check((try? provider.loadKey(createIfMissing: false)) == nil, "A deleted key stays deleted")
        } catch {
            check(false, "Keychain error: \(error)")
            try? provider.deleteKey()
        }
    }

    private static func checkStore() {
        print("Encrypted storage")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-self-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let store = try HistoryStore(directory: directory, sealer: Sealer(key: SymmetricKey(size: .bits256)))
            let secret = "TUCK-OZ-SINAMA-GIZLI-METIN"
            let payload = ClipPayload(items: [[Representation(type: PasteboardTypes.string, data: Data(secret.utf8))]])
            let item = ClipFactory.makeItem(payload: payload, sourceBundleID: nil, sourceAppName: nil)
            try store.savePayload(payload, id: item.id)
            try store.saveIndex([item])
            check(try store.loadPayload(id: item.id) == payload && store.loadIndex() == [item], "What is written reads back")

            var clean = true
            for name in ["index.tuck", "items/\(item.id.uuidString).tuck"] {
                let bytes = try Data(contentsOf: directory.appendingPathComponent(name))
                if bytes.range(of: Data(secret.utf8)) != nil { clean = false }
            }
            check(clean, "No plain text on disk")
            let mode = (try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("index.tuck").path)[.posixPermissions] as? NSNumber)?.intValue
            check(mode == 0o600, "Files are 0600")
        } catch {
            check(false, "Storage error: \(error)")
        }
    }

    private static func checkPasteboard() {
        print("Pasteboard handling (on private pasteboards)")
        let source = NSPasteboard(name: NSPasteboard.Name("io.target1m.tuck.self-test.\(UUID().uuidString)"))
        let target = NSPasteboard(name: NSPasteboard.Name("io.target1m.tuck.self-test.\(UUID().uuidString)"))
        defer {
            source.releaseGlobally()
            target.releaseGlobally()
        }

        let text = "Tuck self-test ✓"
        let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
        let rtf = attributed.rtf(from: NSRange(location: 0, length: attributed.length), documentAttributes: [:])
        source.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let rtf { item.setData(rtf, forType: .rtf) }
        item.setData(Data("ozel".utf8), forType: NSPasteboard.PasteboardType("com.example.private-format"))
        source.writeObjects([item])

        guard case .success(let payload) = PasteboardIO.read(source, rules: CaptureRules(), sourceBundleID: "com.apple.TextEdit") else {
            check(false, "The copy could not be read")
            return
        }
        check(!payload.allTypes.contains("com.example.private-format"), "Unknown private types are not read")
        let clip = ClipFactory.makeItem(payload: payload, sourceBundleID: "com.apple.TextEdit", sourceAppName: "TextEdit")
        check(clip.kind == .richText && clip.title == text, "Rich text is recognised")

        PasteboardIO.write(payload, plainText: nil, to: target)
        check(target.string(forType: .string) == text && target.data(forType: .rtf) != nil, "It is written back with its formatting")
        PasteboardIO.write(payload, plainText: ClipFactory.plainText(of: payload), to: target)
        check(target.string(forType: .string) == text && target.data(forType: .rtf) == nil, "It is written back as plain text")

        source.clearContents()
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3024, pixelsHigh: 1964, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0),
           let tiff = rep.tiffRepresentation {
            source.setData(tiff, forType: .tiff)
            let rules = CaptureRules(maxItemBytes: 10 * 1024 * 1024)
            if case .success(let raw) = PasteboardIO.read(source, rules: rules, sourceBundleID: "com.apple.Preview"),
               case .success(let kept) = CaptureFilter.finish(raw, rules: rules) {
                let item = ClipFactory.makeItem(payload: kept, sourceBundleID: "com.apple.Preview", sourceAppName: "Preview")
                check(item.kind == .image && kept.allTypes == [PasteboardTypes.png],
                      "\(Format.bytes(tiff.count)) TIFF picture is kept as a \(Format.bytes(kept.byteCount)) PNG")
            } else {
                check(false, "A big TIFF picture was not kept")
            }
        }

        source.clearContents()
        let secret = NSPasteboardItem()
        secret.setString("parola-123", forType: .string)
        secret.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        source.writeObjects([secret])
        let skipped = PasteboardIO.read(source, rules: CaptureRules(), sourceBundleID: nil)
        check(skipped == .failure(.ignoredType("org.nspasteboard.ConcealedType")), "A password manager’s copy is skipped unread")

        source.clearContents()
        source.setString("1Password'den", forType: .string)
        let fromApp = PasteboardIO.read(source, rules: CaptureRules(ignoredBundleIDs: ["com.1password.1password"]), sourceBundleID: "com.1password.1password")
        check(fromApp == .failure(.ignoredApp("com.1password.1password")), "A copy from an ignored app is skipped")
    }

    private static func checkPanel() {
        print("Panel")
        let host = DemoHost()
        let controller = PanelController(host: host)
        check(controller.panel.sharingType == .none, "The panel is hidden from screen capture and sharing")
        check(controller.panel.styleMask.contains(.nonactivatingPanel), "The panel does not take the front app’s place")
        let code = KeyboardLayout.keyCode(for: "v")
        check(code != nil, "⌘V found in the keyboard layout (key code \(code.map(String.init) ?? "-"))")
    }

    private static func report() {
        print("Status (for information)")
        note("Accessibility (pasting): \(Paster.hasPermission ? "granted" : "not granted")")
        if #available(macOS 15.4, *) {
            let behavior: String = switch NSPasteboard.general.accessBehavior {
            case .alwaysAllow: "always allowed"
            case .alwaysDeny: "denied"
            case .ask: "asks every time"
            default: "not asked yet"
            }
            note("Clipboard access: \(behavior)")
        }
    }
}
