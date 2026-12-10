import SwiftUI
import VarnickPeer

/// What the board's quick view draws of a session: the text of its screen, or why there is none. It is read on the board's tick and drawn. Varnick does not log, save or send it, but the pane
/// draws it as ordinary text, so anything that reads Varnick's own window can read it, as it can a terminal on screen (ADR 0055's amendment of 2026-12-10, fourth).
struct QuickScreen: Equatable {
    /// The terminal's rows as `pane_read` gives them, plain; nil when there is no screen to show.
    var text: String?
    /// Where the screen is from, or why there is none.
    var caption: String

    /// The screen of the card's most urgent session, in the pane that session has here: a live terminal as it is now, a pane showing a card with the screen the card holds (and when it
    /// stopped). A restored pane with no terminal attached yet whose zmx session is live shows what zmx holds of the session (`QuickZmxReads`); one whose session is gone, or runs on another
    /// machine, says why in one line. A closed card and a paired Mac's tab with no pane here have none.
    @MainActor static func read(of card: SessionBoard.Card, in model: LauncherModel, reads: QuickZmxReads) -> QuickScreen {
        // Only the case that reads zmx keeps its reads going; every other way out ends them.
        var reading = false
        defer { if !reading { reads.want(nil) } }
        if card.hasNoPane { return none("A tab of a paired Mac that no tab here shows: its screen is not on this Mac.") }
        if card.closed != nil { return none("This tab is closed, so there is no screen to show.") }
        guard let session = model.tabs.lazy.flatMap(\.sessions).first(where: { $0.id == card.lead.id }) else {
            return none("No pane here shows this session.")
        }
        // A tab with several Claude sessions shows its most urgent one: the caption says which.
        let which = card.lines.count > 1 ? " · " + card.lead.title : ""
        if session.awayNote != nil {
            let held = session.screen
            guard held.serial > 0 else { return none("The pane shows a card and holds no screen of it yet.") }
            let terminal = session.view.getTerminal()
            let text = PanePanelView.rows(ofVT: held.content.text, grid: held.content.grid, fallback: (terminal.cols, terminal.rows))
            return QuickScreen(text: text.isEmpty ? nil : text,
                               caption: (held.stoppedAt.map { "Last screen at " + $0.formatted(date: .omitted, time: .shortened) }
                                   ?? "Screen of a session another Mac or device controls") + which)
        }
        guard session.started else {
            // `SessionBoard.line(for:)`'s own test for a restored pane whose zmx session is gone.
            switch BoardQuickView.unopened(onPeer: session.isOnPeer, zmxHasSession: model.hasZmxSession(session)) {
            case .resumes: return none(BoardQuickView.resumesLine)
            case .opensFirst: return none(BoardQuickView.opensFirstLine)
            case .reads:
                reading = true
                reads.want(session)
                switch BoardQuickView.drawn(reads.read) {
                case .reading: return none(BoardQuickView.readingLine)
                case .unreadable: return none(BoardQuickView.unreadableLine)
                case .screen(let text, let stale):
                    let when = reads.read.readAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? ""
                    return QuickScreen(text: text.isEmpty ? nil : text,
                                       caption: (stale ? "Last read at \(when) · it could not be read since" : "Screen now") + which)
                }
            }
        }
        let text = PanePanelView.rows(of: session.view.getTerminal())
        return QuickScreen(text: text.isEmpty ? nil : text, caption: "Screen now" + which)
    }

    private static func none(_ why: String) -> QuickScreen { QuickScreen(text: nil, caption: why) }
}

/// The quick view: a pane on the board's right that shows the selected card's session without opening it. The title, project and Space, the state, then the session's screen, read only, and the
/// keys that work with it open. `raised` is the view lying over the columns, which gives it a shadow.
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
        // Clear of the resize band the board's overlay takes along its edges and corners (`BoardEdges`).
        .padding(EdgeInsets(top: BoardEdges.edgeWidth, leading: raised ? 0 : 2, bottom: BoardEdges.cornerSize, trailing: BoardEdges.cornerSize))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 6) {
                Text(card.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                Spacer(minLength: 0)
                CloseButton(help: "Close quick view (space or esc)") { board.closeQuick() }
            }
            HStack(spacing: 6) {
                SessionPillBadges(pills: card.pills, hostName: card.hostName)
                if let space = board.name(of: card.space) { WordBadge(text: space, tint: Theme.spaceTint).lineLimit(1) }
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
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.top, 6)
                    QuickScreenText(text: text, card: card.id)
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

/// The screen's text in the terminal's own shape: lines keep their width (box drawing stays whole) and the view scrolls sideways from the left. It follows the bottom, as a terminal's newest line
/// is there, until the user scrolls up, and again once they are back at the bottom or the card changes (`BoardQuickView.follow`). The size is the card's own 11, which fits more of a row than 11.5.
private struct QuickScreenText: View {
    let text: String
    let card: UUID
    @State private var following = true
    @State private var lastHeight: Double?

    private struct Extent: PreferenceKey, Equatable {
        var height = 0.0
        var maxY = 0.0
        static let defaultValue = Extent()
        static func reduce(value: inout Extent, nextValue: () -> Extent) { value = nextValue() }
    }

    private static let space = "quick-screen"
    private static let end = "end"

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        // The sideways scroll is inside the vertical one, so following the bottom never moves it.
                        ScrollView(.horizontal) {
                            Text(text)
                                .font(.system(size: 11, design: .monospaced))
                                .fixedSize()
                                .padding(.horizontal, 12).padding(.vertical, 8)
                        }
                        .id(card)
                        .background(GeometryReader { content in
                            Color.clear.preference(key: Extent.self, value: Extent(height: content.size.height, maxY: content.frame(in: .named(Self.space)).maxY))
                        })
                        Color.clear.frame(height: 1).id(Self.end)
                    }
                }
                .coordinateSpace(name: Self.space)
                .onPreferenceChange(Extent.self) { extent in
                    let next = BoardQuickView.follow(following: following, height: extent.height, lastHeight: lastHeight, maxY: extent.maxY, viewport: viewport.size.height)
                    following = next.following
                    lastHeight = extent.height
                    if next.scrollToEnd { toEnd(proxy) }
                }
                .onChange(of: card) { _, _ in
                    following = true
                    toEnd(proxy)
                }
            }
        }
    }

    private func toEnd(_ proxy: ScrollViewProxy) { proxy.scrollTo(Self.end, anchor: .bottom) }
}
