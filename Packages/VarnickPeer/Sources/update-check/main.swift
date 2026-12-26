import Foundation
import VarnickPeer
#if canImport(CryptoKit)
import CryptoKit
#endif

// `make check-update`: that an update is taken only when the maintainer's key signed it and the entry names the real release (ADR 0052, `SelfUpdate`), and that no
// quit for an update ends the user's sessions unasked. Made-up values, no Sparkle and no network. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-update: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

func b64(_ count: Int, _ byte: UInt8 = 7) -> String { Data(repeating: byte, count: count).base64EncodedString() }

// MARK: The key and the signature

expect("a build with the placeholder, no key or a broken key is refused", SelfUpdate.keyProblem(SelfUpdate.placeholderKey) == .placeholder && SelfUpdate.keyProblem(nil) == .missing
       && SelfUpdate.keyProblem("not base64 at all!") == .notBase64 && SelfUpdate.keyProblem(b64(31)) == .wrongLength(31))
expect("a key of 32 bytes is one", SelfUpdate.keyProblem(b64(32)) == nil)
#if canImport(CryptoKit)
let signer = Curve25519.Signing.PrivateKey()
let key = signer.publicKey.rawRepresentation.base64EncodedString()
let archive = Data((0..<4096).map { UInt8($0 % 251) })
let signature = (try? signer.signature(for: archive))?.base64EncodedString() ?? ""
func verifies(_ zip: Data, _ signature: String, _ key: String) -> Bool { SelfUpdate.signatureVerifies(archive: zip, signature: signature, publicKey: key) == true }
expect("a zip the maintainer signed verifies", verifies(archive, signature, key))
expect("a zip changed after signing does not", !verifies(archive + [0], signature, key))
expect("a zip signed by someone else does not", !verifies(archive, signature, Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()))
expect("a garbled signature or key does not", !verifies(archive, "AAAA", key) && !verifies(archive, b64(64, 0), key) && !verifies(archive, signature, "xyz"))
#endif

// MARK: The entry a release writes

func entry(build: String = "20261201.1730", tag: String = "v2026.12.1", length: Int = 140_234_567, signature: String = b64(64), repository: String = "Zabaca/varnick") -> String? {
    try? SelfUpdate.appcast(SelfUpdate.Entry(shortVersion: "2026.12.1", buildVersion: build, tag: tag, archiveName: "Varnick.zip", length: length, signature: signature,
                                             published: Date(timeIntervalSince1970: 1_796_146_200), minimumSystem: "14.0.0", repository: repository))
}
let xml = entry() ?? ""
#if os(macOS)   // XMLDocument is in Foundation here and in FoundationXML elsewhere, which a Linux host's build of this package doesn't need
expect("it is well-formed XML", (try? XMLDocument(xmlString: xml, options: [])) != nil)
#endif
expect("it carries the build, the signature, the size and the release's own address", xml.contains("<sparkle:version>20261201.1730</sparkle:version>")
       && xml.contains(#"sparkle:edSignature="\#(b64(64))""#) && xml.contains(#"length="140234567""#) && xml.contains(#"url="https://github.com/Zabaca/varnick/releases/download/v2026.12.1/Varnick.zip""#))
expect("it names the system and the chip the app needs, so no Mac is given one it can't start",
       xml.contains("<sparkle:minimumSystemVersion>14.0.0</sparkle:minimumSystemVersion>") && xml.contains("<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>"))
expect("a tag of another day, or with a path in it, is refused", entry(tag: "v2026.12.2") == nil && entry(tag: "v2026.12.1/../x") == nil)
expect("a build number of the wrong shape is refused", entry(build: "2026.12.1") == nil)
expect("no signature, or one of the wrong length, is refused", entry(signature: "") == nil && entry(signature: b64(63)) == nil)
expect("an empty zip and a repository that is none are refused", entry(length: 0) == nil && entry(repository: "Zabaca") == nil)

// MARK: Which feed is read

expect("a test feed is https, or on this Mac", SelfUpdate.testFeed("https://example.com/appcast.xml") != nil && SelfUpdate.testFeed("http://127.0.0.1:8000/appcast.xml") != nil)
expect("never http elsewhere, a lookalike host or a file", ["http://example.com/a.xml", "http://127.0.0.1.example.com/a.xml", "http://localhost.example.com/a.xml", "file:///tmp/a.xml"].allSatisfy { SelfUpdate.testFeed($0) == nil })
expect("a check build never reads the real feed", !SelfUpdate.mayStartUpdater(checkBuild: true, testFeed: nil) && SelfUpdate.mayStartUpdater(checkBuild: false, testFeed: nil))

// MARK: What a quit does to the running sessions

let updater = "/Applications/Varnick.app/Contents/Frameworks/Sparkle.framework"
let menuQuit = SelfUpdate.Quit(isAppleEvent: false)
let logout = SelfUpdate.Quit(isAppleEvent: true, reason: 0x72_6c_67_6f, senderBundlePath: "/System/Library/CoreServices/loginwindow.app")
let updaterQuit = SelfUpdate.Quit(isAppleEvent: true, senderBundlePath: updater + "/Versions/B/Updater.app")
func action(_ quit: SelfUpdate.Quit, waiting: Bool = false, answered: SelfUpdate.QuitAnswer? = nil, running: Bool = true) -> SelfUpdate.QuitAction {
    SelfUpdate.quitAction(quit, updateWaiting: waiting, updaterFolder: updater, answered: answered, sessionsRunning: running)
}
expect("a quit with sessions running asks first", action(menuQuit) == .askQuitCard)
expect("the updater's quit asks first", action(updaterQuit, waiting: true) == .askUpdateQuestion)
expect("a logout is never held", action(logout) == .goThrough && action(logout, waiting: true) == .goThrough)
expect("only End Sessions ends them", action(menuQuit, answered: .endSessions) == .endSessions && [menuQuit, logout, updaterQuit].allSatisfy { quit in
    [true, false].allSatisfy { waiting in [nil, .keepRunning, .installUpdate].allSatisfy { action(quit, waiting: waiting, answered: $0) != .endSessions } }
})
let returnKey = 36
expect("return on the cards neither restarts for an update nor ends the sessions", SelfUpdate.cardChoice(keyCode: returnKey, hasModifiers: false, forUpdate: true) == .cancel
       && SelfUpdate.quitCardChoice(keyCode: returnKey, hasModifiers: false) == .keepRunning)

print("check-update: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
