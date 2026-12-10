import Foundation
import VarnickPeer

/// The screen of the session the board's quick view shows when its pane has no terminal attached yet and its zmx session is live (ADR 0055's amendment of 2026-12-10, fifth), read from
/// zmx where it is: `Zmx.readScreen`, off the main actor. One session at a time, the one the view is on. It is read again after `BoardQuickView.nextDelay` once a read has ended, never
/// while another is running, and stops when the view leaves the session or closes, which drops the text. It attaches no client, sends nothing, marks nothing seen and changes no card:
/// it only asks zmx for what the session's screen is. The text is only drawn, never logged or saved.
@MainActor final class QuickZmxReads {
    private(set) var session: UUID?
    private(set) var read = BoardQuickView.Read()
    /// Told when a read has ended, so the view draws it without waiting for the board's tick.
    var changed: (() -> Void)?

    private var loop: Task<Void, Never>?
    /// The read in flight, kept so that the next loop starts after it: a card chosen and left in a moment must not leave two reads of zmx running.
    private var inFlight: Task<String?, Never>?

    /// The view wants `pane`'s screen read, or none (nil) when it is on another kind of card or closed. The same pane again changes nothing.
    func want(_ pane: ClaudeSession?) {
        guard pane?.id != session else { return }
        loop?.cancel()
        loop = nil
        session = pane?.id
        read = BoardQuickView.Read()
        guard let pane else { return }
        let id = pane.id
        let previous = inFlight
        loop = Task { [weak self, weak pane] in
            _ = await previous?.value
            while !Task.isCancelled {
                guard let self, self.session == id else { return }
                // A hidden Varnick reads nothing, as the board's own tick does not.
                guard VarnickShown.isUp else {
                    try? await Task.sleep(for: .seconds(BoardQuickView.refreshDelay))
                    continue
                }
                // The pane's own terminal is only the size to fall back on when zmx can't say the session's.
                let terminal = pane?.view.getTerminal()
                let fallback = (cols: terminal?.cols ?? 0, rows: terminal?.rows ?? 0)
                let work = Task.detached(priority: .utility) { Self.read(id, fallback: fallback) }
                self.inFlight = work
                let text = await work.value
                guard !Task.isCancelled, self.session == id else { return }
                self.read = self.read.after(text, at: Date())
                self.changed?()
                try? await Task.sleep(for: .seconds(BoardQuickView.nextDelay(failures: self.read.failures)))
            }
        }
    }

    /// One read: the screen as the session's terminal shows it, drawn on the grid zmx holds for it (or `BoardQuickView.grid`'s), as `pane_read` gives a screen's rows. Nil when zmx
    /// gave nothing in time.
    nonisolated private static func read(_ id: UUID, fallback: (cols: Int, rows: Int)) -> String? {
        guard let screen = Zmx.readScreen(ofPane: id, within: BoardQuickView.readTimeout) else { return nil }
        let grid = BoardQuickView.grid(zmx: screen.grid, pane: fallback)
        return PanePanelView.rows(ofVT: screen.text, grid: grid, fallback: (grid.cols, grid.rows))
    }
}
