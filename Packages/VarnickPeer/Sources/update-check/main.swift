import Foundation
import VarnickPeer
#if canImport(CryptoKit)
import CryptoKit
#endif

// `make check-update`: the rules of the self-update that need no Sparkle (ADR 0052, `SelfUpdate`): what a public key may be, the appcast entry a release
// writes and what it refuses, whether a signature verifies under the key the app carries, which feed a test may use, which quit the update's Restart
// question is asked for, what every quit does (through, the update's question, the Quit card, or ending the sessions first), what each key does on
// those cards, and the versions Sparkle's offer shows. Made-up values only, no Varnick, no Sparkle and no network. Neither Varnick nor this package has a test target; this is how
// `check-slots` checks the slot function. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-update: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

func b64(_ count: Int, _ byte: UInt8 = 7) -> String { Data(repeating: byte, count: count).base64EncodedString() }

// MARK: The public key

expect("the placeholder is refused", SelfUpdate.keyProblem(SelfUpdate.placeholderKey) == .placeholder)
expect("a missing key is refused", SelfUpdate.keyProblem(nil) == .missing)
expect("an empty key is refused", SelfUpdate.keyProblem("  ") == .missing)
expect("text that is not base64 is refused", SelfUpdate.keyProblem("not base64 at all!") == .notBase64)
expect("31 bytes are refused", SelfUpdate.keyProblem(b64(31)) == .wrongLength(31))
expect("33 bytes are refused", SelfUpdate.keyProblem(b64(33)) == .wrongLength(33))
expect("32 bytes are a key", SelfUpdate.keyProblem(b64(32)) == nil)
expect("a key with a newline around it is read", SelfUpdate.keyProblem("\n" + b64(32) + "\n") == nil)
expect("the placeholder is not base64 of 32 bytes by accident", Data(base64Encoded: SelfUpdate.placeholderKey)?.count != 32)

// MARK: The appcast entry

let published = Date(timeIntervalSince1970: 1_796_146_200)   // Tue, 01 Dec 2026 17:30 UTC, whatever the Mac's zone
func entry(short: String = "2026.12.1", build: String = "20261201.1730", tag: String = "v2026.12.1", name: String = "Varnick.zip", length: Int = 140_234_567,
           signature: String? = nil, minimum: String = "14.0.0", repository: String = "Zabaca/varnick") -> SelfUpdate.Entry {
    SelfUpdate.Entry(shortVersion: short, buildVersion: build, tag: tag, archiveName: name, length: length, signature: signature ?? b64(64),
                     published: published, minimumSystem: minimum, repository: repository)
}
func written(_ e: SelfUpdate.Entry = entry()) -> String { (try? SelfUpdate.appcast(e)) ?? "" }
func refusal(_ e: SelfUpdate.Entry) -> String? {
    do { _ = try SelfUpdate.appcast(e); return nil } catch { return "\(error)" }
}

let xml = written()
expect("an entry is written", xml.contains("<item>") && xml.hasSuffix("</rss>\n"))
#if os(macOS)   // XMLDocument is in Foundation here and in FoundationXML elsewhere, which a Linux host's build of this package doesn't need
expect("it is well-formed XML", (try? XMLDocument(xmlString: xml, options: [])) != nil)
#endif
expect("the item carries the build number Sparkle compares", xml.contains("<sparkle:version>20261201.1730</sparkle:version>"))
expect("and the version the user reads", xml.contains("<sparkle:shortVersionString>2026.12.1</sparkle:shortVersionString>"))
expect("the zip is at its release's own address", xml.contains(#"url="https://github.com/Zabaca/varnick/releases/download/v2026.12.1/Varnick.zip""#))
expect("with the signature and the size", xml.contains(#"sparkle:edSignature="\#(b64(64))""#) && xml.contains(#"length="140234567""#))
expect("the minimum system and Apple silicon are named", xml.contains("<sparkle:minimumSystemVersion>14.0.0</sparkle:minimumSystemVersion>") && xml.contains("<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>"))
expect("the date is the commit's, in UTC", xml.contains("<pubDate>Tue, 01 Dec 2026 17:30:00 +0000</pubDate>"), xml)
expect("the release page is linked, for the notes", xml.contains(#"<a href="https://github.com/Zabaca/varnick/releases/tag/v2026.12.1">"#))
expect("there is one item and nothing older", xml.components(separatedBy: "<item>").count == 2)
expect("the same entry writes the same bytes", written() == written())
expect("a second release of the day takes -2", written(entry(tag: "v2026.12.1-2")).contains("download/v2026.12.1-2/Varnick.zip"))
expect("and -12", refusal(entry(tag: "v2026.12.1-12")) == nil)
expect("-1 is not a tag this repository uses", refusal(entry(tag: "v2026.12.1-1")) != nil)
expect("a tag of another date is refused: the zip would 404 for every Mac", refusal(entry(tag: "v2026.12.2")) != nil)
expect("a tag without the v is refused", refusal(entry(tag: "2026.12.1")) != nil)
expect("a tag with a path in it is refused", refusal(entry(tag: "v2026.12.1/../x")) != nil)
expect("a short version with a leading zero is refused", refusal(entry(short: "2026.12.01", tag: "v2026.12.01")) != nil)
expect("a build number of the wrong shape is refused", refusal(entry(build: "2026.12.1")) != nil)
expect("a signature that is not base64 is refused", refusal(entry(signature: "not a signature")) != nil)
expect("a signature of the wrong length is refused", refusal(entry(signature: b64(63))) != nil)
expect("a zero length is refused", refusal(entry(length: 0)) != nil)
expect("an archive name with a quote is refused", refusal(entry(name: "Varnick\".zip")) != nil)
expect("a repository that is not owner/name is refused", refusal(entry(repository: "Zabaca")) != nil)
expect("a minimum system that is not three numbers is refused", refusal(entry(minimum: "14")) != nil)
expect("a refusal says what is wrong", refusal(entry(tag: "v2026.12.2"))?.contains("v2026.12.2") == true)

// MARK: The signature

#if canImport(CryptoKit)
let signer = Curve25519.Signing.PrivateKey()
let key = signer.publicKey.rawRepresentation.base64EncodedString()
let archive = Data((0..<4096).map { UInt8($0 % 251) })
let signature = (try? signer.signature(for: archive))?.base64EncodedString() ?? ""
expect("a real key is a usable public key", SelfUpdate.keyProblem(key) == nil)
expect("the key's signature of the zip verifies", SelfUpdate.signatureVerifies(archive: archive, signature: signature, publicKey: key) == true)
expect("a zip changed after signing does not", SelfUpdate.signatureVerifies(archive: archive + [0], signature: signature, publicKey: key) == false)
expect("another key's signature does not (the wrong private key file)",
       SelfUpdate.signatureVerifies(archive: archive, signature: signature, publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()) == false)
expect("a garbled signature does not", SelfUpdate.signatureVerifies(archive: archive, signature: "AAAA", publicKey: key) == false)
expect("a signature of 64 zero bytes does not", SelfUpdate.signatureVerifies(archive: archive, signature: b64(64, 0), publicKey: key) == false)
expect("a public key that is not a key does not", SelfUpdate.signatureVerifies(archive: archive, signature: signature, publicKey: "xyz") == false)
#endif

// MARK: A feed for a test

expect("no setting is no test feed", SelfUpdate.testFeed(nil) == nil && SelfUpdate.testFeed("") == nil)
expect("an https feed is taken", SelfUpdate.testFeed("https://example.com/appcast.xml") != nil)
expect("an http feed on this Mac is taken", SelfUpdate.testFeed("http://127.0.0.1:8000/appcast.xml") != nil && SelfUpdate.testFeed("http://localhost:8000/a.xml") != nil)
expect("an http feed elsewhere is not", SelfUpdate.testFeed("http://example.com/appcast.xml") == nil)
expect("a lookalike host is not this Mac", SelfUpdate.testFeed("http://127.0.0.1.example.com/a.xml") == nil && SelfUpdate.testFeed("http://localhost.example.com/a.xml") == nil)
expect("a file feed is not: Sparkle reads only http and https", SelfUpdate.testFeed("file:///tmp/feed/appcast.xml") == nil)
expect("another scheme is not", SelfUpdate.testFeed("ftp://127.0.0.1/a.xml") == nil && SelfUpdate.testFeed("javascript:alert(1)") == nil)
expect("text that is no address is not", SelfUpdate.testFeed("not an address") == nil)

// MARK: A check build and the real feed

let someFeed = SelfUpdate.testFeed("http://127.0.0.1:8000/appcast.xml")
expect("a published build starts the updater", SelfUpdate.mayStartUpdater(checkBuild: false, testFeed: nil))
expect("and may be pointed at a test feed", SelfUpdate.mayStartUpdater(checkBuild: false, testFeed: someFeed))
expect("a check build with no test feed does not start: it would ask the real feed", !SelfUpdate.mayStartUpdater(checkBuild: true, testFeed: nil))
expect("a check build with a test feed set on purpose does", SelfUpdate.mayStartUpdater(checkBuild: true, testFeed: someFeed))
expect("a check build with a feed that isn't taken does not", !SelfUpdate.mayStartUpdater(checkBuild: true, testFeed: SelfUpdate.testFeed("http://example.com/a.xml")))

// MARK: Which quit gets the question

let updater = "/Applications/Varnick.app/Contents/Frameworks/Sparkle.framework"
let fromUpdater = SelfUpdate.Quit(isAppleEvent: true, senderBundlePath: updater + "/Versions/B/Updater.app")
func asks(_ quit: SelfUpdate.Quit, waiting: Bool = true) -> Bool { SelfUpdate.asksRestartQuestion(updateWaiting: waiting, quit: quit, updaterFolder: updater) }
expect("the updater's quit while an update waits gets the question", asks(fromUpdater))
expect("the same quit with nothing waiting does not", !asks(fromUpdater, waiting: false))
expect("the menu's Quit (no Apple event) does not: the update installs after it", !asks(SelfUpdate.Quit(isAppleEvent: false)))
expect("the system's logout, restart or shutdown never do", !asks(SelfUpdate.Quit(isAppleEvent: true, reason: 0x72_6c_67_6f, senderBundlePath: "/System/Library/CoreServices/loginwindow.app"))
       && !asks(SelfUpdate.Quit(isAppleEvent: true, reason: 0x73_68_75_74)))
expect("another app's quit does not", !asks(SelfUpdate.Quit(isAppleEvent: true, senderBundlePath: "/Applications/Other.app")))
expect("a copy of Varnick elsewhere is another app", !asks(SelfUpdate.Quit(isAppleEvent: true, senderBundlePath: "/Users/x/Varnick.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app")))
expect("a folder that only starts with the framework's name is not it", !asks(SelfUpdate.Quit(isAppleEvent: true, senderBundlePath: updater + "-x/Updater.app")))
expect("a sender that can't be read gets the question: the safe way to be wrong", asks(SelfUpdate.Quit(isAppleEvent: true)))

// MARK: What each quit does

let menuQuit = SelfUpdate.Quit(isAppleEvent: false)
let logout = SelfUpdate.Quit(isAppleEvent: true, reason: 0x72_6c_67_6f, senderBundlePath: "/System/Library/CoreServices/loginwindow.app")
let restartOfMac = SelfUpdate.Quit(isAppleEvent: true, reason: 0x72_65_73_74)
let shutdown = SelfUpdate.Quit(isAppleEvent: true, reason: 0x73_68_75_74)
let scriptQuit = SelfUpdate.Quit(isAppleEvent: true, senderBundlePath: "/System/Library/CoreServices/System Events.app")
func action(_ quit: SelfUpdate.Quit, waiting: Bool = false, answered: SelfUpdate.QuitAnswer? = nil, running: Bool) -> SelfUpdate.QuitAction {
    SelfUpdate.quitAction(quit, updateWaiting: waiting, updaterFolder: updater, answered: answered, sessionsRunning: running)
}
expect("the menu's Quit with sessions running asks the Quit card", action(menuQuit, running: true) == .askQuitCard)
expect("with none running it goes through and ends nothing", action(menuQuit, running: false) == .goThrough)
expect("the quit after Keep Running goes through and ends nothing", action(menuQuit, answered: .keepRunning, running: true) == .goThrough)
expect("the quit after End Sessions ends them", action(menuQuit, answered: .endSessions, running: true) == .endSessions)
expect("an answer is not asked again, with an update waiting or not", action(menuQuit, waiting: true, answered: .keepRunning, running: true) == .goThrough
       && action(menuQuit, waiting: true, answered: .endSessions, running: true) == .endSessions)
expect("a logout, a restart and a shutdown go through and end nothing, with sessions running or not",
       [logout, restartOfMac, shutdown].allSatisfy { action($0, running: true) == .goThrough && action($0, running: false) == .goThrough })
expect("and with an update waiting too: the system's quit is never held", [logout, restartOfMac, shutdown].allSatisfy { action($0, waiting: true, running: true) == .goThrough })
var askedZmx = 0
func counting(_ running: Bool) -> Bool { askedZmx += 1; return running }
_ = SelfUpdate.quitAction(logout, updateWaiting: false, updaterFolder: updater, answered: nil, sessionsRunning: counting(true))
_ = SelfUpdate.quitAction(scriptQuit, updateWaiting: false, updaterFolder: updater, answered: nil, sessionsRunning: counting(true))
_ = SelfUpdate.quitAction(fromUpdater, updateWaiting: true, updaterFolder: updater, answered: nil, sessionsRunning: counting(true))
_ = SelfUpdate.quitAction(menuQuit, updateWaiting: false, updaterFolder: updater, answered: .keepRunning, sessionsRunning: counting(true))
expect("the system's quit, a script's, the updater's and an answered one never wait on the sessions being read", askedZmx == 0, "\(askedZmx)")
_ = SelfUpdate.quitAction(menuQuit, updateWaiting: false, updaterFolder: updater, answered: nil, sessionsRunning: counting(true))
expect("the menu's Quit reads them once", askedZmx == 1, "\(askedZmx)")
expect("Sparkle's quit with an update waiting asks the update's question, sessions running or not",
       action(fromUpdater, waiting: true, running: true) == .askUpdateQuestion && action(fromUpdater, waiting: true, running: false) == .askUpdateQuestion)
expect("and after its yes the quit goes through and ends nothing, with no Quit card", action(menuQuit, waiting: true, answered: .installUpdate, running: true) == .goThrough)
expect("after Not now, the person's own Quit with sessions running gets the Quit card", action(menuQuit, waiting: true, running: true) == .askQuitCard)
expect("and with none running it goes through, and the update installs", action(menuQuit, waiting: true, running: false) == .goThrough)
expect("a script's quit goes through and ends nothing", action(scriptQuit, running: true) == .goThrough && action(scriptQuit, running: false) == .goThrough)
expect("so does an Apple event whose sender can't be read, with no update waiting", action(SelfUpdate.Quit(isAppleEvent: true), running: true) == .goThrough)
expect("the updater's quit with nothing waiting goes through too", action(fromUpdater, running: true) == .goThrough)
expect("no quit ends sessions but the one that follows End Sessions",
       [menuQuit, logout, restartOfMac, shutdown, scriptQuit, fromUpdater].allSatisfy { quit in
           [true, false].allSatisfy { waiting in
               [true, false].allSatisfy { running in
                   [nil, .keepRunning, .installUpdate].allSatisfy { action(quit, waiting: waiting, answered: $0, running: running) != .endSessions }
               }
           }
       })

// MARK: What a key does on the Restart card

let kEscape = 53, kReturn = 36, kEnter = 76, kSpace = 49, kR = 15, kY = 16
func choice(_ keyCode: Int, mods: Bool = false, forUpdate: Bool) -> SelfUpdate.CardChoice { SelfUpdate.cardChoice(keyCode: keyCode, hasModifiers: mods, forUpdate: forUpdate) }
expect("the plain card: esc cancels", choice(kEscape, forUpdate: false) == .cancel)
expect("the plain card: return and enter restart, since the user asked for it", choice(kReturn, forUpdate: false) == .restart && choice(kEnter, forUpdate: false) == .restart)
expect("the update's question: return is Not now, never Restart", choice(kReturn, forUpdate: true) == .cancel && choice(kEnter, forUpdate: true) == .cancel)
expect("the update's question: esc is Not now", choice(kEscape, forUpdate: true) == .cancel)
expect("no key but return and enter ever restarts the update's question", [kSpace, kR, kY, 0, 1, 2, 99].allSatisfy { choice($0, forUpdate: true) != .restart })
expect("no key restarts the update's question, whatever the modifiers", [kEscape, kReturn, kEnter, kSpace, kR, kY].allSatisfy { choice($0, mods: true, forUpdate: true) == .ignore })
expect("any other key is used up and chooses nothing", choice(kSpace, forUpdate: true) == .ignore && choice(kSpace, forUpdate: false) == .ignore && choice(kY, forUpdate: false) == .ignore)
expect("a key with a modifier chooses nothing on the plain card either", choice(kReturn, mods: true, forUpdate: false) == .ignore && choice(kEscape, mods: true, forUpdate: false) == .ignore)

// MARK: What a key does on the Quit card

func quitKey(_ keyCode: Int, mods: Bool = false) -> SelfUpdate.QuitCardChoice { SelfUpdate.quitCardChoice(keyCode: keyCode, hasModifiers: mods) }
expect("the Quit card: return and enter keep the sessions running", quitKey(kReturn) == .keepRunning && quitKey(kEnter) == .keepRunning)
expect("the Quit card: esc cancels", quitKey(kEscape) == .cancel)
expect("the Quit card: any other key is used up and chooses nothing", [kSpace, kR, kY, 0, 1, 2, 99].allSatisfy { quitKey($0) == .ignore })
expect("the Quit card: a key with a modifier chooses nothing", [kEscape, kReturn, kEnter, kSpace, kR, kY].allSatisfy { quitKey($0, mods: true) == .ignore })
expect("the Quit card's Cancel puts the panel back as Not now does", SelfUpdate.afterNotNow(.answered, panelWasKey: true, panelIsKeyNow: true) == .stayUp
       && SelfUpdate.afterNotNow(.answered, panelWasKey: false, panelIsKeyNow: true) == .hide && SelfUpdate.afterNotNow(.panelHidden, panelWasKey: true, panelIsKeyNow: false) == .hide)
// A click in another app cancels the Quit card (the card is not pinned, so it is never left waiting behind that app's window).
expect("the Quit card cancelled by a click in another app: the panel hides, whether or not the person was in it",
       SelfUpdate.afterQuitCardLostKeyboard(panelWasPinned: false) == .hide
       && SelfUpdate.afterNotNow(.answered, panelWasKey: true, panelIsKeyNow: false) == .hide && SelfUpdate.afterNotNow(.answered, panelWasKey: false, panelIsKeyNow: false) == .hide)
expect("the Quit card cancelled by a click in another app: a panel the person had pinned stays up", SelfUpdate.afterQuitCardLostKeyboard(panelWasPinned: true) == .stayUp)

// MARK: What the panel does after Not now

expect("↩, enter and esc on the update's question answer Not now, which a person in the panel keeps on screen",
       [kReturn, kEnter, kEscape].allSatisfy { choice($0, forUpdate: true) == .cancel && SelfUpdate.afterNotNow(.answered, panelWasKey: true, panelIsKeyNow: true) == .stayUp })
expect("the Not now button, which is the same answer, keeps it too", SelfUpdate.afterNotNow(.answered, panelWasKey: true, panelIsKeyNow: true) == .stayUp)
expect("a panel the question brought up over another app goes away again", SelfUpdate.afterNotNow(.answered, panelWasKey: false, panelIsKeyNow: true) == .hide && SelfUpdate.afterNotNow(.answered, panelWasKey: false, panelIsKeyNow: false) == .hide)
expect("a panel the person left for another app while the question showed, no longer key when they answer, hides rather than sitting over their apps", SelfUpdate.afterNotNow(.answered, panelWasKey: true, panelIsKeyNow: false) == .hide)
expect("a panel hidden while the question showed stays hidden, whether or not it had been key", SelfUpdate.afterNotNow(.panelHidden, panelWasKey: true, panelIsKeyNow: true) == .hide && SelfUpdate.afterNotNow(.panelHidden, panelWasKey: false, panelIsKeyNow: false) == .hide)

// MARK: What shows of an update the person has not been shown (UpdateReminder)

typealias Reminder = UpdateReminder
func title(_ line: Reminder.Line?) -> String? { line.map(Reminder.title(of:)) }
var quiet = Reminder()
expect("nothing is shown with no update", quiet.line == nil && !quiet.marksIcon && quiet.iconNote == nil)
expect("Sparkle never shows a scheduled update: with the person in Varnick it would hide the offer behind every window, elsewhere it takes the keyboard", !Reminder.sparkleShowsScheduledUpdate)

var found = Reminder()
found.willShow(handledBySparkle: false, userInitiated: false, version: "2026.12.3")
expect("a scheduled update left to Varnick marks the icon and tops the menu", found.marksIcon && title(found.line) == "Update available: 2026.12.3…" && found.iconNote == "update available")
var inVarnick = Reminder()
inVarnick.willShow(handledBySparkle: false, userInitiated: false, version: "2026.12.3")
expect("a scheduled update found with the person in Varnick marks the icon and tops the menu just the same, since nothing else shows it", inVarnick.marksIcon && title(inVarnick.line) == "Update available: 2026.12.3…")
var asked = Reminder()
asked.willShow(handledBySparkle: true, userInitiated: true, version: "2026.12.3")
expect("Check for Updates, which Sparkle always shows, is no reminder", !asked.marksIcon && asked.line == nil)
var oddly = Reminder()
oddly.willShow(handledBySparkle: false, userInitiated: true, version: "2026.12.3")
expect("an update the person asked for is never left as a reminder", !oddly.marksIcon)
let sameDay = SelfUpdate.offerVersions(updateShort: "2026.12.2", updateBuild: "20261202.1530", currentShort: "2026.12.2", currentBuild: "20261202.0930").update
var twoBuilds = Reminder()
twoBuilds.willShow(handledBySparkle: false, userInitiated: false, version: sameDay)
expect("two builds of one day are told apart in the line", title(twoBuilds.line) == "Update available: 2026.12.2 (build 20261202.1530)…", "\(title(twoBuilds.line) ?? "nil")")

var seen = found
seen.receivedAttention()
expect("the mark and the line go when the person gives the offer attention", !seen.marksIcon && seen.line == nil)
var skipped = found
skipped.sessionFinished()
expect("they go when the session ends (skipped, put off, failed); a put-off update returns with Sparkle's next scheduled check", !skipped.marksIcon && skipped.line == nil)
var again = skipped
again.willShow(handledBySparkle: false, userInitiated: false, version: "2026.12.3")
expect("the next scheduled check marks it again", again.marksIcon && title(again.line) == "Update available: 2026.12.3…")

var staged = found
staged.willInstall()
expect("Install and Relaunch ends the reminder and stages the update: a line of its own, no mark", !staged.marksIcon && title(staged.line) == "Restart to update…" && staged.iconNote == nil)
var stagedStill = staged
stagedStill.receivedAttention()
stagedStill.sessionFinished()
expect("a staged update stays through the end of its session, which is what Not now leaves", title(stagedStill.line) == "Restart to update…")
var aborted = staged
aborted.aborted()
expect("an abort clears everything", aborted.line == nil && !aborted.marksIcon)
var foundWhileStaged = staged
foundWhileStaged.willShow(handledBySparkle: false, userInitiated: false, version: "2026.12.4")
expect("the staged update's line comes before another offer's", title(foundWhileStaged.line) == "Restart to update…" && foundWhileStaged.marksIcon)

// MARK: The versions Sparkle's offer shows

let same = SelfUpdate.offerVersions(updateShort: "2026.12.2", updateBuild: "20261202.0930", currentShort: "2026.12.2", currentBuild: "20261202.0815")
expect("two builds of one day each show their build number", same.update == "2026.12.2 (build 20261202.0930)" && same.current == "2026.12.2 (build 20261202.0815)", "\(same)")
let later = SelfUpdate.offerVersions(updateShort: "2026.12.3", updateBuild: "20261203.0100", currentShort: "2026.12.2", currentBuild: "20261202.0815")
expect("builds of different days show the plain versions", later.update == "2026.12.3" && later.current == "2026.12.2", "\(later)")
let alike = SelfUpdate.offerVersions(updateShort: "2026.12.2", updateBuild: "20261202.0815", currentShort: "2026.12.2", currentBuild: "20261202.0815")
expect("the same build has nothing to tell apart", alike.update == "2026.12.2" && alike.current == "2026.12.2", "\(alike)")

if failures > 0 {
    FileHandle.standardError.write(Data("check-update: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-update: \(cases) cases passed")
