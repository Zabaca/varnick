import Foundation

// The quick view's screen for a session that is live in zmx while its pane has no terminal attached yet, as after a restart with the tab not shown since (ADR 0055's amendment of
// 2026-12-10, fifth). The pure rules, so `make check-windows` can run them with no screen: when the screen is read from zmx, what is drawn before, between and after a read, how
// often it is read, and what grid it is drawn on. The board only runs the read (`Zmx.readScreen`) and draws.

extension BoardQuickView {
    /// What the view does for a restored pane that has not started (no terminal attached).
    public enum Unopened: Equatable {
        /// Its zmx session is gone: it resumes when its tab is opened.
        case resumes
        /// Its zmx session is live on this Mac: the screen is read from zmx.
        case reads
        /// A pane on a paired Mac's or a host's session: this Mac's zmx has nothing of it, so the screen shows once its tab has been opened.
        case opensFirst
    }

    /// `zmxHasSession` is `LauncherModel.hasZmxSession`, which takes a session to be there until zmx has answered. `onPeer` is a pane whose session runs on another machine.
    public static func unopened(onPeer: Bool, zmxHasSession: Bool) -> Unopened {
        onPeer ? .opensFirst : zmxHasSession ? .reads : .resumes
    }

    public static let resumesLine = "This session resumes when its tab is opened."
    public static let opensFirstLine = "This session is running. Its screen shows once its tab has been opened."
    public static let readingLine = "Reading…"
    public static let unreadableLine = "This session is running, but its screen could not be read just now. It is tried again shortly."

    /// What the board holds of the reads of one session: the last text that was read, when, and the reads that failed since.
    public struct Read: Equatable {
        /// The screen's text as the last good read gave it (empty for a blank screen); nil until one has.
        public var text: String?
        public var readAt: Date?
        /// Reads that failed in a row since the last good one.
        public var failures: Int

        public init(text: String? = nil, readAt: Date? = nil, failures: Int = 0) {
            self.text = text
            self.readAt = readAt
            self.failures = failures
        }

        /// A read came back with `text`, or failed (nil): a good one replaces the text and clears the failures, a failed one keeps the last text for the card.
        public func after(_ text: String?, at now: Date) -> Read {
            text.map { Read(text: $0, readAt: now) } ?? Read(text: self.text, readAt: readAt, failures: failures + 1)
        }
    }

    /// What the view draws for a session's reads.
    public enum Drawn: Equatable {
        /// Nothing has come back yet: the muted "Reading…" line.
        case reading
        /// Every read so far has failed, and none gave a text.
        case unreadable
        /// The screen. `stale` when a read has failed since the text: it is the last text read, not a current one, and the view says when it was read.
        case screen(String, stale: Bool)
    }

    public static func drawn(_ read: Read) -> Drawn {
        if let text = read.text { return .screen(text, stale: read.failures > 0) }
        return read.failures > 0 ? .unreadable : .reading
    }

    /// The wait between the end of a read and the start of the next while the view stays on the card. A read costs two process launches (`zmx ls` for the session's terminal, then
    /// `zmx history`) and a pass of the text through a terminal emulator, about 10 ms for a short screen
    /// (8 ms for both launches in a scratch zmx), so every 2.5 s is a negligible load and the screen lags the session by a few seconds. After failures it backs off (5, 10, 20, then 30 s), so a session zmx cannot answer for is never asked in a tight loop.
    public static let refreshDelay = 2.5
    public static let retryDelayFirst = 5.0
    public static let retryDelayLongest = 30.0

    public static func nextDelay(failures: Int) -> TimeInterval {
        failures <= 0 ? refreshDelay : min(retryDelayFirst * pow(2, Double(failures - 1)), retryDelayLongest)
    }

    /// The most a read may take, zmx's every answer together. It ends the zmx command it is waiting for at this time and the read counts as failed.
    public static let readTimeout = 3.0

    /// The grid the screen is drawn on. zmx's own is the grid the session's terminal holds, which the history was laid out on, so it is the one that gives the rows as they were.
    /// Without it (zmx gave no pid or no size) the pane's own terminal's size is the base, but at least 200 columns and 50 rows: the history's rows are already broken where the
    /// session's terminal broke them, so a grid narrower than that one breaks them again (a box's lines come out ragged and the text shifts), and one that is wider changes nothing;
    /// too few rows cut the top of the screen off.
    public static let fallbackColumns = 200
    public static let fallbackRows = 50

    public static func grid(zmx: PeerGrid?, pane: (cols: Int, rows: Int)) -> PeerGrid {
        zmx ?? PeerGrid(cols: max(pane.cols, fallbackColumns), rows: max(pane.rows, fallbackRows))
    }
}
