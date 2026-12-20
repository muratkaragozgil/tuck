import Foundation
import Testing
@testable import TuckCore

@Suite("Capture rules")
struct CaptureFilterTests {
    let rules = CaptureRules()

    @Test("A password manager's concealed copy is skipped before anything is read")
    func concealedTypeIsSkipped() {
        let types = [PasteboardTypes.string, "org.nspasteboard.ConcealedType"]
        #expect(CaptureFilter.preflight(types: types, sourceBundleID: nil, rules: rules) == .ignoredType("org.nspasteboard.ConcealedType"))
    }

    @Test("The always-ignored types cannot be switched off by settings")
    func alwaysIgnoredSurvivesEmptySettings() {
        var open = rules
        open.ignoredTypes = []
        let types = [PasteboardTypes.string, "org.nspasteboard.TransientType"]
        #expect(CaptureFilter.preflight(types: types, sourceBundleID: nil, rules: open) == .ignoredType("org.nspasteboard.TransientType"))
    }

    @Test("Copies made while an ignored app is in front are skipped")
    func ignoredAppIsSkipped() {
        var withApp = rules
        withApp.ignoredBundleIDs = ["com.1password.1password"]
        #expect(CaptureFilter.preflight(types: [PasteboardTypes.string], sourceBundleID: "com.1password.1password", rules: withApp) == .ignoredApp("com.1password.1password"))
        #expect(CaptureFilter.preflight(types: [PasteboardTypes.string], sourceBundleID: "com.apple.Safari", rules: withApp) == nil)
    }

    @Test("Universal Clipboard copies are skipped only when asked")
    func remoteClipboard() {
        let types = [PasteboardTypes.string, PasteboardTypes.remoteClipboard]
        #expect(CaptureFilter.preflight(types: types, sourceBundleID: nil, rules: rules) == nil)
        var strict = rules
        strict.ignoreRemoteClipboard = true
        #expect(CaptureFilter.preflight(types: types, sourceBundleID: nil, rules: strict) == .remoteClipboard)
    }

    @Test("Unknown and private types are never read")
    func unknownTypesDropped() {
        let read = CaptureFilter.typesToRead(["com.apple.private.thing", PasteboardTypes.string, "dyn.ah62d4rv4gu8y"], rules: rules)
        #expect(read == [PasteboardTypes.string])
    }

    @Test("TIFF is dropped when a PNG is there, images when a file URL is there")
    func redundantImagesDropped() {
        #expect(CaptureFilter.typesToRead([PasteboardTypes.tiff, PasteboardTypes.png], rules: rules) == [PasteboardTypes.png])
        #expect(CaptureFilter.typesToRead([PasteboardTypes.fileURL, PasteboardTypes.tiff, PasteboardTypes.string], rules: rules)
            == [PasteboardTypes.fileURL, PasteboardTypes.string])
    }

    @Test("Disabled kinds are not read")
    func disabledKinds() {
        var noRich = rules
        noRich.captureRichText = false
        noRich.captureImages = false
        #expect(CaptureFilter.typesToRead([PasteboardTypes.rtf, PasteboardTypes.string, PasteboardTypes.png], rules: noRich) == [PasteboardTypes.string])
        var noFiles = rules
        noFiles.captureFiles = false
        #expect(CaptureFilter.preflight(types: [PasteboardTypes.fileURL], sourceBundleID: nil, rules: noFiles) == .filesDisabled)
    }

    @Test("An oversized copy keeps its plain text, or is skipped")
    func sizeLimit() throws {
        var small = rules
        small.maxItemBytes = 100
        let big = Representation(type: PasteboardTypes.png, data: Data(count: 1_000))
        let text = Representation(type: PasteboardTypes.string, data: Data("merhaba".utf8))

        let kept = try CaptureFilter.fit(ClipPayload(items: [[big, text]]), rules: small).get()
        #expect(kept.items == [[text]])

        let result = CaptureFilter.fit(ClipPayload(items: [[big]]), rules: small)
        #expect(result == .failure(.tooLarge(1_000)))
    }

    @Test("A copy with nothing readable is empty")
    func emptyPayload() {
        #expect(CaptureFilter.fit(ClipPayload(items: [[], []]), rules: rules) == .failure(.empty))
    }
}
