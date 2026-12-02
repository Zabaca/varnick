import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The rules of Varnick's self-update that need neither Sparkle nor the app (ADR 0052): the public key the app is built with, the feed entry a release
/// writes, which feed the app may be pointed at for a test, and which quit the update's Restart question is asked for. Beside that last one, since it
/// reads a quit the same way, what every quit does (`quitAction`: go through, ask the update's question, ask the Quit card, or end the sessions first;
/// option 06 of `restart-ends-sessions`) and the Quit card's keys. Foundation only (CryptoKit where there is one), so `make check-update` runs them over
/// made-up values and `update-tool` serves the release build with the same code.
public enum SelfUpdate {
    // MARK: The public key

    /// What `Info.plist` holds in `SUPublicEDKey` until the real public key is committed. A build that would be published refuses it, and the app
    /// never starts Sparkle with it.
    public static let placeholderKey = "PLACEHOLDER-the-release-key-has-not-been-made-yet"

    public enum KeyProblem: Equatable, CustomStringConvertible {
        case missing
        case placeholder
        case notBase64
        case wrongLength(Int)

        public var description: String {
            switch self {
            case .missing: return "Info.plist has no SUPublicEDKey"
            case .placeholder: return "SUPublicEDKey in Info.plist is still the placeholder; the real public key comes from the release key (docs/releasing.md, \"The key\")"
            case .notBase64: return "SUPublicEDKey in Info.plist is not base64"
            case .wrongLength(let count): return "SUPublicEDKey in Info.plist decodes to \(count) bytes, and an EdDSA public key is 32"
            }
        }
    }

    /// Why `value`, a `SUPublicEDKey`, can't be published or started with, nil when it is a 32-byte EdDSA key in base64.
    public static func keyProblem(_ value: String?) -> KeyProblem? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return .missing }
        if value == placeholderKey { return .placeholder }
        guard let data = Data(base64Encoded: value) else { return .notBase64 }
        return data.count == 32 ? nil : .wrongLength(data.count)
    }

    // MARK: The feed entry

    /// The one `item` of the appcast a release attaches (docs/releasing.md): the zip the release carries, its EdDSA signature and size, and what a
    /// Mac needs to know to be offered it. Everything is checked against a pattern before it is written, so a typo in a tag or a stray character
    /// can't make a feed that Macs read wrongly, or refuse for good.
    public struct Entry: Equatable {
        public var shortVersion: String
        public var buildVersion: String
        public var tag: String
        public var archiveName: String
        public var length: Int
        public var signature: String
        public var published: Date
        public var minimumSystem: String
        public var repository: String

        public init(shortVersion: String, buildVersion: String, tag: String, archiveName: String = "Varnick.zip", length: Int, signature: String,
                    published: Date, minimumSystem: String = "14.0.0", repository: String = "Zabaca/varnick") {
            self.shortVersion = shortVersion
            self.buildVersion = buildVersion
            self.tag = tag
            self.archiveName = archiveName
            self.length = length
            self.signature = signature
            self.published = published
            self.minimumSystem = minimumSystem
            self.repository = repository
        }
    }

    public struct EntryProblem: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    /// The tag a release of this short version takes: `v2026.10.10`, and `v2026.10.10-2` for a second release of the same date.
    public static func tagMatches(_ tag: String, shortVersion: String) -> Bool {
        tag == "v" + shortVersion || (tag.hasPrefix("v" + shortVersion + "-") && Int(tag.dropFirst(shortVersion.count + 2)).map { $0 >= 2 } == true)
    }

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }

    /// The appcast document, or why the entry can't be written.
    public static func appcast(_ entry: Entry) throws -> String {
        func refuse(_ reason: String) -> EntryProblem { EntryProblem(description: reason) }
        guard matches(entry.shortVersion, #"^[0-9]{4}\.[1-9][0-9]?\.[1-9][0-9]?$"#) else { throw refuse("the short version \"\(entry.shortVersion)\" is not year.month.day without leading zeros") }
        guard matches(entry.buildVersion, #"^[0-9]{8}\.[0-9]{4}$"#) else { throw refuse("the build version \"\(entry.buildVersion)\" is not yyyymmdd.hhmm") }
        guard matches(entry.tag, #"^v[0-9]{4}\.[1-9][0-9]?\.[1-9][0-9]?(-[0-9]+)?$"#), tagMatches(entry.tag, shortVersion: entry.shortVersion) else {
            throw refuse("the tag \"\(entry.tag)\" is not v\(entry.shortVersion), or v\(entry.shortVersion)-2 and up: the zip would be looked for at an address no release has")
        }
        guard matches(entry.archiveName, #"^[A-Za-z0-9._-]+$"#) else { throw refuse("the archive name \"\(entry.archiveName)\" has characters an address can't carry as is") }
        guard matches(entry.repository, #"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$"#) else { throw refuse("the repository \"\(entry.repository)\" is not owner/name") }
        guard matches(entry.minimumSystem, #"^[0-9]+\.[0-9]+\.[0-9]+$"#) else { throw refuse("the minimum system \"\(entry.minimumSystem)\" is not three numbers") }
        guard entry.length > 0 else { throw refuse("the archive's length is \(entry.length)") }
        guard let signature = Data(base64Encoded: entry.signature), signature.count == 64 else {
            throw refuse("the signature is not a base64 EdDSA signature (64 bytes)")
        }

        let page = "https://github.com/\(entry.repository)/releases/tag/\(entry.tag)"
        let archive = "https://github.com/\(entry.repository)/releases/download/\(entry.tag)/\(entry.archiveName)"
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(identifier: "UTC")
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss '+0000'"
        return """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
            <channel>
                <title>Varnick</title>
                <link>https://github.com/\(entry.repository)/releases</link>
                <description>The newest build of Varnick.</description>
                <language>en</language>
                <item>
                    <title>Varnick \(entry.shortVersion) (build \(entry.buildVersion))</title>
                    <link>\(page)</link>
                    <sparkle:version>\(entry.buildVersion)</sparkle:version>
                    <sparkle:shortVersionString>\(entry.shortVersion)</sparkle:shortVersionString>
                    <sparkle:minimumSystemVersion>\(entry.minimumSystem)</sparkle:minimumSystemVersion>
                    <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
                    <sparkle:fullReleaseNotesLink>\(page)</sparkle:fullReleaseNotesLink>
                    <pubDate>\(date.string(from: entry.published))</pubDate>
                    <description><![CDATA[<p>What is new in this build is on its <a href="\(page)">release page</a>.</p>]]></description>
                    <enclosure url="\(archive)" sparkle:edSignature="\(entry.signature)" length="\(entry.length)" type="application/octet-stream"/>
                </item>
            </channel>
        </rss>

        """
    }

    // MARK: The signature

    /// Whether `signature` (base64) is the EdDSA signature of `archive` under `publicKey` (base64), the check a Mac makes before it extracts anything.
    /// Nil where this platform has no EdDSA to ask (a Linux host, which never builds an app).
    public static func signatureVerifies(archive: Data, signature: String, publicKey: String) -> Bool? {
        #if canImport(CryptoKit)
        guard let signature = Data(base64Encoded: signature), let key = Data(base64Encoded: publicKey),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key) else { return false }
        return publicKey.isValidSignature(signature, for: archive)
        #else
        return nil
        #endif
    }

    // MARK: A feed for a test

    /// The feed address a hand test writes to the `sparkleTestFeed` default, when the app may take it: an https address, or an http one on this Mac.
    /// Nothing else is taken (Sparkle itself reads only http and https), so a stray value can't send the daily check to a plain-text address elsewhere.
    /// An update from any feed is still refused unless the archive carries the release key's signature (or, as Sparkle's key rotation allows, this
    /// app's own Developer ID team's, with a key of its own that matches).
    public static func testFeed(_ value: String?) -> URL? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty, let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return nil }
        switch scheme {
        case "https": return url.host?.isEmpty == false ? url : nil
        case "http": return ["127.0.0.1", "localhost", "[::1]", "::1"].contains(url.host?.lowercased() ?? "") ? url : nil
        default: return nil
        }
    }

    /// Whether the updater may start. A check build (`make app-bundle CHECK_BUILD=1`, marked `VarnickCheckBuild` in its Info.plist) carries the real public
    /// key, so it must not ask the real feed: it starts only when a test feed is set, and then reads only that.
    public static func mayStartUpdater(checkBuild: Bool, testFeed: URL?) -> Bool {
        !checkBuild || testFeed != nil
    }

    // MARK: Which quit the question is for

    /// What the app can tell of a request to quit it (the Apple event Sparkle's updater sends, or the system's).
    public struct Quit: Equatable {
        /// Whether it arrived as an Apple event. Quit in the menu bar menu and ⌘Q are `terminate:` calls with none.
        public var isAppleEvent: Bool
        /// The event's quit reason when it has one (`kAEQuitReason`): the system logging out, restarting or shutting down.
        public var reason: UInt32?
        /// The path of the sending process's bundle, when it could be read.
        public var senderBundlePath: String?

        public init(isAppleEvent: Bool, reason: UInt32? = nil, senderBundlePath: String? = nil) {
            self.isAppleEvent = isAppleEvent
            self.reason = reason
            self.senderBundlePath = senderBundlePath
        }
    }

    /// Whether this quit gets the update's Restart question (the list of panes it would end), rather than going through: only the one Sparkle's
    /// installer asks for, while an update waits to be installed. Never the user's own Quit, which installs it afterwards, and never the system's, which
    /// a question must not hold up. A sender that can't be read is asked, since the question is the safe way to be wrong.
    /// `updaterFolder` is the Sparkle framework's folder in this app, whose `Updater.app` is the sender of a real one.
    public static func asksRestartQuestion(updateWaiting: Bool, quit: Quit, updaterFolder: String) -> Bool {
        guard updateWaiting, quit.isAppleEvent, quit.reason == nil else { return false }
        guard let sender = quit.senderBundlePath else { return true }
        return sender.hasPrefix(updaterFolder.hasSuffix("/") ? updaterFolder : updaterFolder + "/")
    }

    // MARK: What each quit does

    /// How the Quit card or the update's question was just answered, for the quit that follows the answer.
    public enum QuitAnswer: Equatable {
        /// Keep Running on the Quit card.
        case keepRunning
        /// End Sessions on the Quit card.
        case endSessions
        /// Restart Varnick on the update's question.
        case installUpdate
    }

    public enum QuitAction: Equatable {
        /// The quit goes through, and Varnick ends no session.
        case goThrough
        /// The quit goes through once Varnick has ended every session that counts (End Sessions on the Quit card).
        case endSessions
        /// The quit is cancelled and the update's Restart question asked (`asksRestartQuestion`).
        case askUpdateQuestion
        /// The quit is cancelled and the Quit card asked: keep the running sessions, or end them.
        case askQuitCard
    }

    /// What a quit does, in this order. One that follows an answer goes through as answered: End Sessions ends, anything else ends nothing. Sparkle's
    /// quit while an update waits asks the update's question, as before. A quit that is no Apple event (Quit in the menu bar menu, ⌘Q) asks the Quit
    /// card while a session that counts runs. Every other quit goes through and ends nothing: the system's at logout, restart or shutdown, which a card
    /// must never hold up and nobody could answer; another app's or a script's, since nobody may be at the panel and keeping loses nothing; and the
    /// person's own with nothing running. `sessionsRunning` is read only where it decides (it asks zmx), so never for the system's quit.
    public static func quitAction(_ quit: Quit, updateWaiting: Bool, updaterFolder: String, answered: QuitAnswer?,
                                  sessionsRunning: @autoclosure () -> Bool) -> QuitAction {
        if let answered { return answered == .endSessions ? .endSessions : .goThrough }
        if asksRestartQuestion(updateWaiting: updateWaiting, quit: quit, updaterFolder: updaterFolder) { return .askUpdateQuestion }
        if !quit.isAppleEvent, sessionsRunning() { return .askQuitCard }
        return .goThrough
    }

    // MARK: What a key does on the Restart card

    /// What a key pressed while the Restart Varnick card shows decides.
    public enum CardChoice: Equatable {
        case restart
        case cancel
        /// The card takes the key and does nothing with it.
        case ignore
    }

    /// The macOS key codes the card reads (`kVK_Escape`, `kVK_Return`, `kVK_ANSI_KeypadEnter`), spelled out here so the rule needs no Carbon.
    public static let escapeKeyCode = 53
    public static let returnKeyCodes: Set<Int> = [36, 76]

    /// The card's keys: esc cancels, ↩ restarts, any other key (or one with a modifier) is used up and chooses nothing. The update's question is the exception
    /// for ↩: it comes up by itself, mid-sentence in a terminal pane, once the download is done, so a ↩ typed for the pane must never restart Varnick
    /// under the person's hands; there ↩ and esc both answer Not now, and Restart takes a click.
    public static func cardChoice(keyCode: Int, hasModifiers: Bool, forUpdate: Bool) -> CardChoice {
        guard !hasModifiers else { return .ignore }
        if keyCode == escapeKeyCode { return .cancel }
        if returnKeyCodes.contains(keyCode) { return forUpdate ? .cancel : .restart }
        return .ignore
    }

    // MARK: What a key does on the Quit card

    /// What a key pressed while the Quit card shows decides. There is no case for End Sessions: it takes a click.
    public enum QuitCardChoice: Equatable {
        case keepRunning
        case cancel
        /// The card takes the key and does nothing with it.
        case ignore
    }

    /// The Quit card's keys, as the Restart card a person asked for from the menu: ↩ and enter give the default, Keep Running, and Varnick quits; esc
    /// cancels; any other key (or one with a modifier) is used up and chooses nothing. No key ends the sessions, so a reflex never ends work.
    public static func quitCardChoice(keyCode: Int, hasModifiers: Bool) -> QuitCardChoice {
        guard !hasModifiers else { return .ignore }
        if keyCode == escapeKeyCode { return .cancel }
        return returnKeyCodes.contains(keyCode) ? .keepRunning : .ignore
    }

    // MARK: What the panel does after a no

    /// How the update's question was answered no.
    public enum NotNowAnswer: Equatable {
        /// ↩, enter or esc on the card, or its Not now button: the person is at the card, in the panel.
        case answered
        /// The panel was hidden while the question showed (the hotkey, a click away, the pin): the person chose to leave it.
        case panelHidden
    }

    public enum AfterNotNow: Equatable {
        /// The panel stays up, pinned as it was, with the keyboard back where it was, so typing carries on in the pane that had it.
        case stayUp
        /// The panel goes, as it was never there: the question had brought it up by itself over another app.
        case hide
    }

    /// What the panel does once the update's question is answered no, and once the Quit card is cancelled, which follows the same rule (its Cancel, esc
    /// or the panel hidden under it). The update's question brings the panel up and pins it so it can't vanish while it waits;
    /// when the person was already in the panel (visible and key, perhaps mid-command in a terminal pane) the answer puts everything back, because hiding it
    /// sends the keys still being typed to the app behind it (a letter selects a Finder item, a ↩ renames it). A panel that was not up, or was behind another
    /// app, goes away again. A panel hidden by the person while the question showed is hidden, whatever it was. It must also be the key window when the answer
    /// comes: a person who clicked into another app meanwhile left the pinned panel visible but not key, `resignKey` has already run, and an unpinned panel
    /// left that way would sit over their apps with nothing to hide it.
    public static func afterNotNow(_ answer: NotNowAnswer, panelWasKey: Bool, panelIsKeyNow: Bool) -> AfterNotNow {
        answer == .answered && panelWasKey && panelIsKeyNow ? .stayUp : .hide
    }

    /// What the panel does when the keyboard leaves it while the Quit card shows (a click in another app), which cancels the card. The card's panel is
    /// not pinned while it shows: it floats in front of every app, and a card left pinned waited behind the app the person clicked, where a later Quit
    /// opened it again out of sight. So the panel hides with the click, as an unpinned panel always does, unless the person had pinned it before the
    /// card: that panel stays up, pinned as it was, as it does whenever they click elsewhere, and only the card goes.
    public static func afterQuitCardLostKeyboard(panelWasPinned: Bool) -> AfterNotNow {
        panelWasPinned ? .stayUp : .hide
    }

    // MARK: The versions Sparkle's window shows

    /// The version strings Sparkle's offer shows for the update and for the build running, as "Varnick 2026.12.2 is now available, you have 2026.12.2".
    /// Two builds made on one day share the short version (it is the commit's date), so when the short versions are equal each gets its build number
    /// (`yyyymmdd.hhmm`) after it, which is what tells them apart; otherwise the plain versions show, as Sparkle would have shown them.
    public static func offerVersions(updateShort: String, updateBuild: String, currentShort: String, currentBuild: String) -> (update: String, current: String) {
        guard updateShort == currentShort, updateBuild != currentBuild else { return (updateShort, currentShort) }
        return ("\(updateShort) (build \(updateBuild))", "\(currentShort) (build \(currentBuild))")
    }
}
