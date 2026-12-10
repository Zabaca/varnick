import SwiftUI
import VarnickPeer

/// What the board's quick view draws of a session: the text of its screen, or why there is none. It is read on the board's tick and drawn, and goes no further: the text can hold
/// secrets, so it is never logged, saved or sent (ADR 0055's amendment of 2026-12-10).
struct QuickScreen: Equatable {
    /// The terminal's rows as `pane_read` gives them, plain; nil when there is no screen to show.
    var text: String?
    /// Where the screen is from, or why there is none.
    var caption: String

    /// The screen of the card's most urgent session, in the pane that session has here: a live terminal as it is now, a pane showing a card with the screen the card holds (and when it
    /// stopped). A closed card, a paired Mac's tab with no pane here, and a pane that has not started have none.
    @MainActor static func read(of card: SessionBoard.Card, in model: LauncherModel) -> QuickScreen {
        if card.hasNoPane { return none("A tab of a paired Mac that no tab here shows: its screen is not on this Mac.") }
        if card.closed != nil { return none("This tab is closed, so there is no screen to show.") }
        guard let session = model.tabs.lazy.flatMap(\.sessions).first(where: { $0.id == card.lead.id }) else {
            return none("No pane here shows this session.")
        }
        if session.awayNote != nil {
            let held = session.screen
            guard held.serial > 0 else { return none("The pane shows a card and holds no screen of it yet.") }
            let terminal = session.view.getTerminal()
            let text = PanePanelView.rows(ofVT: held.content.text, grid: held.content.grid, fallback: (terminal.cols, terminal.rows))
            return QuickScreen(text: text.isEmpty ? nil : text,
                               caption: held.stoppedAt.map { "Last screen at " + $0.formatted(date: .omitted, time: .shortened) }
                                   ?? "Screen of a session another Mac or device controls")
        }
        guard session.started else { return none("This session starts when its tab is opened.") }
        let text = PanePanelView.rows(of: session.view.getTerminal())
        return QuickScreen(text: text.isEmpty ? nil : text, caption: "Screen now")
    }

    private static func none(_ why: String) -> QuickScreen { QuickScreen(text: nil, caption: why) }
}

/// The quick view: a pane on the board's right that shows the selected card's session without opening it (ADR 0055's amendment of 2026-12-10). The title, project and Space, the
/// state, then the session's screen, read only; and the keys that work with it open. `raised` is the view lying over the columns, which gives it a shadow.
struct BoardQuickPane: View {
    @ObservedObject var board: SessionBoard
    let card: SessionBoard.Card
    let now: Date
    let raised: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Theme.hairline.frame(height: 1)
            screen
            Theme.hairline.frame(height: 1)
            footer
        }
        .background(Theme.cardFill, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(raised ? 0.2 : 0.12), lineWidth: 1))
        .clipShape(shape)
        .shadow(color: .black.opacity(raised ? 0.35 : 0), radius: 14, y: 4)
        // Clear of the board's edge, where the resize band is (the outer 6 points).
        .padding(EdgeInsets(top: 6, leading: raised ? 0 : 2, bottom: 10, trailing: 10))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(card.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            HStack(spacing: 6) {
                SessionPillBadges(pills: card.pills, hostName: card.hostName)
                if let space = board.name(of: card.space) { WordBadge(text: space, tint: Theme.sourceColor("transcript")).lineLimit(1) }
            }
            HStack(spacing: 6) {
                Text(card.turnText(at: now))
                    .foregroundStyle(card.inRunningColumn ? Theme.sourceColor("claude") : .secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let mark = card.mark { OrangeMark(text: mark).layoutPriority(2) }
            }
            .font(.system(size: 11.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    @ViewBuilder private var screen: some View {
        if let held = board.quickScreen {
            if let text = held.text {
                VStack(spacing: 0) {
                    Text(held.caption)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.top, 6)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(text)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Color.clear.frame(height: 1).id(Self.end)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                        }
                        // A terminal's newest line is at its bottom: the view stays there as the screen changes.
                        .onAppear { proxy.scrollTo(Self.end, anchor: .bottom) }
                        .onChange(of: text) { _, _ in proxy.scrollTo(Self.end, anchor: .bottom) }
                        .onChange(of: card.id) { _, _ in proxy.scrollTo(Self.end, anchor: .bottom) }
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                Text(held.caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            Color.clear.frame(maxHeight: .infinity)
        }
    }

    private static let end = "end"

    private var footer: some View {
        HStack(spacing: 12) {
            KeyHint(label: "Open", keys: ["↩"])
            KeyHint(label: "Move", keys: ["↑", "↓"])
            KeyHint(label: "Close", keys: ["space", "esc"])
        }
        .font(.system(size: 11.5))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 7)
    }
}
