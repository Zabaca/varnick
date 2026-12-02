import Foundation

/// What Varnick shows of an update it has not put in front of the person (ADR 0052, the amendment of 2026-12-02), pure so `make check-update` can run it over
/// made-up events. Sparkle's standard window is never shown for a scheduled check: over the app the person is in it takes the keyboard, and with Varnick active it
/// goes behind every window and stays unseen. Varnick marks the menu bar icon and adds a line to the menu instead, and the person opens the offer from there. A
/// staged update that waits for the next quit (Not now, `Updates.updateWaiting`) has a line of its own. `Updates` feeds it Sparkle's standard user driver
/// delegate calls and the installer's, and the app draws what it says.
public struct UpdateReminder: Equatable {
    /// The version text of an update a scheduled check found while the person was elsewhere, and who has not looked at its offer yet.
    public private(set) var available: String?
    /// An update is downloaded and waits for the quit that installs it, after the person answered Not now (or before they answer the question).
    public private(set) var waiting = false

    public init() {}

    // MARK: Who shows a scheduled update

    /// `standardUserDriverShouldHandleShowingScheduledUpdate`: always no, so a scheduled check that finds an update never shows Sparkle's window, whoever is where.
    /// Sparkle 2.10.1 treats Varnick (no Dock icon) as a background app: with the app active and a key window up, it would put the offer *behind* every window and
    /// bring it forward never (`SPUStandardUserDriver.m`, `showingUpdateInBack`), the pending session would block later scheduled checks, and nothing would say
    /// there is an update; over another app, or at launch, it takes the keyboard with Install Update as the default button. Varnick's reminder is the same
    /// in every case, the icon's mark and the menu's line, and the offer comes up in front only when the person asks for it (Check for Updates, or the line).
    public static let sparkleShowsScheduledUpdate = false

    // MARK: Events

    /// `standardUserDriverWillHandleShowingUpdate`: an update is about to be shown, by Sparkle (`handledBySparkle`: a check the person asked for) or left to
    /// Varnick (every scheduled one). Only a scheduled update left to Varnick becomes a reminder; one the person asked for is on screen already.
    public mutating func willShow(handledBySparkle: Bool, userInitiated: Bool, version: String) {
        available = !handledBySparkle && !userInitiated ? version : nil
    }

    /// `standardUserDriverDidReceiveUserAttentionForUpdate`: the person brought the offer in front, or chose Install, Skip or Remind Me Later.
    public mutating func receivedAttention() { available = nil }

    /// `standardUserDriverWillFinishUpdateSession`: the offer was answered (skipped, put off) or the session failed. A put-off update comes back with Sparkle's
    /// next scheduled check (`SUScheduledCheckInterval`, a day unless the Info.plist says otherwise), as a reminder again if the person is not in Varnick then.
    public mutating func sessionFinished() { available = nil }

    /// `updater:willInstallUpdate:`: the person chose Install and Relaunch; the installer is about to ask Varnick to quit.
    public mutating func willInstall() {
        available = nil
        waiting = true
    }

    /// `updater:didAbortWithError:`: nothing is waiting any more.
    public mutating func aborted() {
        available = nil
        waiting = false
    }

    // MARK: What shows

    /// The mark on the menu bar icon: the quietest form Varnick has, the dot a standing notice has, which is blue unless something needs the person now. Only
    /// an offer they have not seen marks it; a staged update, which they put off themselves, has its menu line and no mark.
    public var marksIcon: Bool { available != nil }

    public enum Line: Equatable {
        /// "Update available: 2026.12.3…", which opens Sparkle's offer in front.
        case available(version: String)
        /// "Restart to update…", which opens Varnick's own update question.
        case restart
    }

    /// The menu's top line: a staged update's own comes first, since the offer for it is answered.
    public var line: Line? {
        if waiting { return .restart }
        return available.map { .available(version: $0) }
    }

    public static func title(of line: Line) -> String {
        switch line {
        case .available(let version): "Update available: \(version)…"
        case .restart: "Restart to update…"
        }
    }

    /// What the icon says to VoiceOver beside any notices, or nil.
    public var iconNote: String? { marksIcon ? "update available" : nil }
}
