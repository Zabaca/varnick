import VarnickPeer
import SwiftUI

// MARK: - Design tokens

enum Theme {
    static let corner: CGFloat = 12
    static let gutter: CGFloat = 16
    static let listWidth: CGFloat = 300
    static let rowHeight: CGFloat = 48
    /// How far a session is indented under the row of its tab in the prompt's list and in a search's results.
    static let underTabIndent: CGFloat = 14

    static let hairline = Color.primary.opacity(0.08)
    static let selection = Color.primary.opacity(0.09)
    static let tileFill = Color.primary.opacity(0.06)
    /// The ground of a card that must read over any pane, dark terminal or light page: opaque, so its text keeps the contrast the window's own appearance gives it.
    static let cardFill = Color(nsColor: .windowBackgroundColor)
    /// Orange text that holds its contrast on `cardFill` and the window's ground in both appearances: the system orange is too light on a light ground (about 2:1).
    static let caution = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .systemOrange : NSColor(red: 0.65, green: 0.30, blue: 0, alpha: 1)
    })
    /// The ground of a column beside a tab's panes: the file tree.
    static let sidebar = Color(nsColor: NSColor(white: 0.12, alpha: 1))
    /// The line on a split's divider while the pointer is over it or drags it.
    static let dividerLit = Color.accentColor
    /// Text on a filled accent or orange badge.
    static let onAccent = Color.black.opacity(0.85)

    /// A Space's colour wherever one is drawn: its chip and dot on the board, and the `:name` badge on a window's strip.
    static let spaceTint = sourceColor("transcript")

    static func sourceColor(_ source: String) -> Color {
        switch source {
        case "chrome": Color(red: 0.38, green: 0.68, blue: 0.98)
        case "bookmark": Color(red: 0.95, green: 0.72, blue: 0.30)
        case "claude", FavoritesStore.sessionSource: Color(red: 0.85, green: 0.47, blue: 0.34)
        case "terminal": Color(red: 0.45, green: 0.78, blue: 0.55)
        case "web": Color(red: 0.40, green: 0.62, blue: 0.98)
        case "file": Color(red: 0.72, green: 0.74, blue: 0.80)
        case "app": Color(red: 0.90, green: 0.55, blue: 0.75)
        case "transcript": Color(red: 0.70, green: 0.56, blue: 0.95)
        default: .secondary
        }
    }

    static func sourceSymbol(_ source: String) -> String {
        switch source {
        case "chrome": "clock.arrow.circlepath"
        case "bookmark": "bookmark.fill"
        case "claude", FavoritesStore.sessionSource: "sparkle"
        case "terminal": "terminal"
        case "web": "globe"
        case "file": "doc.plaintext"
        case "transcript": "waveform"
        default: "star"
        }
    }

    static func sourceName(_ source: String) -> String {
        switch source {
        case "chrome": "Chrome history"
        case "bookmark": "Chrome bookmark"
        case FavoritesStore.sessionSource: "Claude session"
        default: source.capitalized
        }
    }
}

// MARK: - Root

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @FocusState private var focused: Bool

    /// The launcher: only the search, in the overlay's window over a window's tabs (or over the main display).
    var body: some View {
        searchContent
            // The window's height is what the list wants, cut at the display's edge (`SearchOverlay.height`); the ground fills it. In a cut window the session
            // and Spaces lists are shorter and scroll; `minHeight: 0` holds what is still too tall to the top, where it would otherwise be centred and lose the search field.
            .frame(width: LauncherModel.panelWidth, alignment: .top)
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
            .background {
                ZStack {
                    VisualEffect()
                    Color(nsColor: .windowBackgroundColor).opacity(0.72)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            }
    }

    private var searchContent: some View {
        VStack(spacing: 0) {
            searchBar

            switch model.mode {
            case .prompt:
                Theme.hairline.frame(height: 1)
                promptLine
                if !model.suggestions.isEmpty {
                    Theme.hairline.frame(height: 1)
                    suggestionList
                } else if !model.results.isEmpty {
                    Theme.hairline.frame(height: 1)
                    promptSessionList
                }
            case .command:
                Theme.hairline.frame(height: 1)
                commandList
            case .spaces:
                Theme.hairline.frame(height: 1)
                spaceList
            case .search:
                Theme.hairline.frame(height: 1)
                if !model.results.isEmpty { searchResults } else if model.searchText.isEmpty { searchHint } else { emptyState }
            case .sessions:
                if model.showsStartError {
                    Theme.hairline.frame(height: 1)
                    promptLine
                }
                if model.showsWelcome {
                    Theme.hairline.frame(height: 1)
                    WelcomeCard(model: model)
                } else if model.showsSessionList {
                    Theme.hairline.frame(height: 1)
                    sessionList
                } else if model.showsFirstRunHint {
                    Theme.hairline.frame(height: 1)
                    firstRunHint
                }
            }
        }
        .onAppear { focusSearch() }
        .onChange(of: model.focusToken) { _, _ in focusSearch() }
    }

    /// A `?` search's results, preview and footer.
    private var searchResults: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ResultList(
                    results: model.results,
                    selection: model.selection,
                    sessionCount: model.sessionCount,
                    relevantCount: model.relevantCount,
                    rerankedBy: model.rerankedBy,
                    openConversations: model.openConversations,
                    onSelect: { model.selection = $0 },
                    onOpen: { model.selection = $0; model.openSelected() }
                )
                .frame(width: Theme.listWidth)
                Theme.hairline.frame(width: 1)
                if let r = model.previewed { PreviewPane(result: r) }
            }
            .frame(height: LauncherModel.resultsHeight)
            Theme.hairline.frame(height: 1)
            footer
        }
    }

    /// Deferred a tick: after a Claude session ends, the search field is only just being
    /// re-inserted and the window's first responder is the removed terminal, so setting
    /// focus synchronously is dropped.
    private func focusSearch() {
        DispatchQueue.main.async {
            let home = NSApp.windows.first(where: { $0 is SearchOverlayWindow })
            if let home, home.isVisible {
                // Not while another app is the active one: the overlay, which stays up there, taking the key window would take the keyboard from it.
                if NSApp.isActive { home.makeKey() }
                home.makeFirstResponder(nil)
            }
            focused = true
        }
    }

    /// The tabs, each paired Mac's open tabs and Recent; the list scrolls past `LauncherModel.sessionListHeight` and keeps the highlight in view.
    private var sessionList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                sessionRows
            }
            .scrollIndicators(.never)
            .frame(maxHeight: model.sessionListHeight)
            // A turn later: this first runs before the window has its new height, and a list scrolled while it is squeezed stays scrolled.
            .onChange(of: model.sessionSelection, initial: true) { _, i in
                DispatchQueue.main.async {
                    if let id = model.sessionRowID(at: i) { proxy.scrollTo(id) }
                }
            }
        }
        .padding(.bottom, 8)
    }

    private var sessionRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            let shown = model.shownTabs
            if !shown.isEmpty {
                HStack {
                    SectionLabel(text: "Tabs")
                    Spacer()
                    ShortcutHint(label: "Switch", action: .nextTab).font(.system(size: 11))
                }
                .padding(.trailing, Theme.gutter)
                .frame(height: LauncherModel.sessionHeaderHeight)
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.viewID) { i, t in
                        TabRow(tab: t, selected: i == model.sessionSelection, pills: model.pills(for: t.focused.record),
                               sessions: model.tabSummaries[t.viewID] ?? [], mark: model.tabMarks[t.viewID])
                            .id(model.sessionRowID(at: i))
                            .onTapGesture { model.tabDrag.tap { model.activate(t) } }
                            .reorderable(t, among: shown, in: model, axis: .vertical, place: { model.fullGap($0, among: shown) })
                    }
                }
                .tabDropMarker(model.tabDrag, in: shown, axis: .vertical)
            }
            // Each paired Mac's open tabs, under its name; ↩ opens one whole, in its host's layout, on cards.
            let peerTabs = model.peerListTabs
            ForEach(Array(peerTabs.enumerated()), id: \.element.viewID) { i, tab in
                if i == 0 || peerTabs[i - 1].peer.id != tab.peer.id {
                    SectionLabel(text: tab.peer.name)
                        .frame(height: LauncherModel.sessionHeaderHeight)
                }
                PeerOpenTabRow(tab: tab, selected: model.peerRowsStart + i == model.sessionSelection,
                               pills: model.pills(folder: tab.folder, agent: tab.agent, host: tab.peer.id))
                    .id(model.sessionRowID(at: model.peerRowsStart + i))
                    .onTapGesture { model.openPeerTab(tab) }
            }
            if !model.shownRecent.isEmpty {
                SectionLabel(text: "Recent")
                    .frame(height: LauncherModel.sessionHeaderHeight)
                ForEach(Array(model.shownRecent.enumerated()), id: \.element.id) { i, r in
                    RecentTabRow(tab: r, selected: model.recentRowsStart + i == model.sessionSelection,
                                 pills: r.leading.map { model.pills(for: $0) } ?? SessionPills(), done: model.isDone(r),
                                 note: model.hostAsk[r.id]?.text)
                        .id(model.sessionRowID(at: model.recentRowsStart + i))
                        .onTapGesture { model.openRecent(r) }
                }
            }
        }
    }

    /// What is typed, as the session it would start: the Claude tile, the Mac, project and agent its words
    /// resolved to, and the message. It has the highlight unless the user moved down to a session.
    private var promptLine: some View {
        // Under an empty field (`showsStartError`) ↩ starts nothing, so the line has neither the highlight nor its key.
        let selected = model.mode == .prompt && model.promptLineSelected
        return HStack(spacing: 12) {
            SourceTile(source: "claude")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Ask Claude Code").font(.system(size: 13, weight: .medium))
                    if let peer = model.claudePeer { WordBadge(text: model.token(for: .peer(peer))) }
                    if let project = model.claudeProject { WordBadge(text: model.token(for: .project(project))) }
                    if let agent = model.claudeAgent { WordBadge(text: "@" + agent.name) }
                }
                if let error = model.claudeError {
                    // The words take the panel's own text colour: its ground is translucent, and over a dark window an orange one reads under 4.5:1.
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.caution)
                        Text(error).lineLimit(2)
                    }
                    .font(.system(size: 11.5))
                } else if let mac = model.peerStarting {
                    Text("Starting on \(mac)…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(model.claudeMessage.isEmpty ? "Start an interactive session" : model.claudeMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if selected { KeyHint(label: "Start", keys: ["↩"]) }
        }
        .padding(.horizontal, Theme.gutter)
        .frame(height: LauncherModel.promptHeight)
        .background(selected ? Theme.selection.padding(.horizontal, 8).padding(.vertical, 6) : nil)
    }

    /// The sessions that match the prompt, under it: ↓ moves into them and ↩ or a click opens one. The selected row opens up to show more of what matched
    /// (`PromptSessionRow`); the list scrolls past `SessionRowLayout.listMax`.
    private var promptSessionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Sessions")
                .frame(height: LauncherModel.sessionHeaderHeight)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.results.enumerated()), id: \.element.id) { i, r in
                            Group {
                                if r.isTab {
                                    TabResultRow(result: r, isSelected: i == model.promptSelection)
                                } else {
                                    let blurb = model.promptBlurb(of: r)
                                    PromptSessionRow(result: r, selected: i == model.promptSelection, pills: model.promptPills[r.id] ?? SessionPills(),
                                                     isOpen: model.openConversations.contains(r.sessionID), underTab: r.tab != nil, state: model.promptStates[r.id],
                                                     summary: blurb.summary, hits: blurb.hits, hitTotal: blurb.total, terms: model.promptTerms)
                                }
                            }
                            .padding(.horizontal, r.isTab ? 6 : 0)
                            .onTapGesture { model.promptSelection = i; model.submitPrompt() }
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxHeight: model.promptListHeight)
                .onChange(of: model.promptSelection) { _, i in
                    if let i, model.results.indices.contains(i) { proxy.scrollTo(model.results[i].id) }
                }
            }
        }
        .padding(.bottom, 8)
    }

    /// The one quiet line of a first launch: the hotkey as set and the menu bar icon (`LauncherModel.showsFirstRunHint`).
    private var firstRunHint: some View {
        Text(model.firstRunHint)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: LauncherModel.firstRunHintHeight)
    }

    /// A bare `?`: what it searches.
    private var searchHint: some View {
        Text("Search history, bookmarks and sessions")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: LauncherModel.emptyHeight)
    }

    /// Projects or agents matching the `#` / `@` word being typed; ⇥ or ↩ fills one in.
    private var suggestionList: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { i, suggestion in
                SuggestionRow(suggestion: suggestion, token: model.token(for: suggestion),
                              selected: i == model.suggestionSelection)
                    .onTapGesture { model.suggestionSelection = i; model.completeSuggestion() }
            }
        }
        .padding(.vertical, 4)
    }

    /// `!` commands matching what's typed; ↩ runs the highlighted one.
    @ViewBuilder private var commandList: some View {
        if model.commands.isEmpty {
            VStack(spacing: 4) {
                Text("No such command").font(.system(size: 13, weight: .medium))
                Text(LauncherCommand.allCases.map { LauncherModel.commandPrefix + $0.rawValue }.joined(separator: "   "))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: LauncherModel.emptyHeight)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(model.commands.enumerated()), id: \.element.id) { i, command in
                    CommandRow(command: command, selected: i == model.commandSelection)
                        .onTapGesture { model.commandSelection = i; model.runCommand() }
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// `:` Spaces matching what's typed, and a last row to make one; ↩ switches to the highlighted one or makes it, ⇥ completes its name. ⌃R renames and ⇧↩ moves the
    /// window the launcher was asked from; the line under the rows names them and says why one is refused. There is no key to delete: a Space goes when its last window does.
    private var spaceList: some View {
        VStack(spacing: 0) {
            // Scrolls when the window is cut at the display's edge; the footer stays.
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.spaceRows.enumerated()), id: \.offset) { i, row in
                            Group {
                                switch row {
                                case .space(let id):
                                    if let space = model.spaces.first(where: { $0.id == id }) {
                                        SpaceRow(space: space, line: model.spaceLine(space), current: id == model.currentSpaceID, selected: i == model.commandSelection,
                                                 renaming: model.renamingSpace == id ? $model.spaceRenameText : nil, save: { model.commitSpaceRename() }, cancel: { model.endSpaceRename() })
                                    }
                                case .new(let name):
                                    NewSpaceRow(name: name, selected: i == model.commandSelection)
                                }
                            }
                            .id(i)
                            .onTapGesture { if model.renamingSpace == nil { model.commandSelection = i; model.runSpace() } }
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxHeight: CGFloat(max(model.spaceRows.count, 1)) * LauncherModel.spaceRowHeight)
                // A turn later, as the session list does.
                .onChange(of: model.commandSelection, initial: true) { _, i in
                    DispatchQueue.main.async { proxy.scrollTo(i) }
                }
            }
            .padding(.vertical, 4)
            Theme.hairline.frame(height: 1)
            spaceFooter
        }
    }

    /// The keys of the selected row, those that can't act dimmed; after one was refused, why, until the selection or the query changes.
    private var spaceFooter: some View {
        HStack(spacing: 14) {
            if let note = model.spaceNote {
                Label(note, systemImage: "exclamationmark.circle").foregroundStyle(.orange).lineLimit(1)
            } else if model.renamingSpace != nil {
                KeyHint(label: "Save", keys: ["↩"])
                KeyHint(label: "Cancel", keys: ["esc"])
            } else if let space = model.selectedSpace {
                KeyHint(label: space.id == model.currentSpaceID ? "Close" : "Switch", keys: ["↩"])
                KeyHint(label: "Rename", keys: ["⌃", "R"])
                KeyHint(label: "Move window here", keys: ["⇧", "↩"]).opacity(model.moveRefusal(into: space) == nil ? 1 : 0.4)
            } else {
                KeyHint(label: "Make", keys: ["↩"])
            }
            Spacer()
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, Theme.gutter)
        .frame(height: LauncherModel.spaceFooterHeight)
        .background(Color.primary.opacity(0.025))
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            // Claude's sparkle where typing asks Claude; the magnifier under `?`, `!` and `:`.
            let asks = model.mode == .sessions || model.mode == .prompt
            Image(systemName: asks ? "sparkle" : "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(asks ? AnyShapeStyle(Theme.sourceColor("claude")) : AnyShapeStyle(.tertiary))
            TextField("Ask Claude Code…   ? search   ! commands   : Spaces", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 19, weight: .regular))
                .focused($focused)
                .onKeyPress(.upArrow) { model.move(-1); return .handled }
                .onKeyPress(.downArrow) { model.move(1); return .handled }
                .onKeyPress(.escape) { model.escapeSearch(); return .handled }
                .onKeyPress(.tab) {
                    if model.mode == .spaces {
                        model.completeSpace()
                        return .handled
                    }
                    guard !model.suggestions.isEmpty else { return .ignored }
                    model.completeSuggestion()
                    return .handled
                }
                // ⌃R in the `:` list. The press's key is read as the character too: a control chord may arrive as the control character.
                .onKeyPress(phases: .down) { press in
                    guard model.mode == .spaces, model.renamingSpace == nil else { return .ignored }
                    if press.modifiers == .control, press.key == KeyEquivalent("r") || press.characters == "\u{12}" {
                        model.beginSpaceRename()
                        return .handled
                    }
                    return .ignored
                }
                .onKeyPress(keys: [.return]) { press in
                    switch model.mode {
                    case .prompt: model.submitPrompt()
                    case .command: model.runCommand()
                    case .spaces:
                        if press.modifiers.contains(.shift) { model.moveWindowHere() } else { model.runSpace() }
                    case .search, .sessions:
                        if press.modifiers.contains(.command) { model.copySelectedURL() } else { model.openSelected() }
                    }
                    return .handled
                }
            if model.semanticStatus == .pending || model.rerankStatus == .pending {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, Theme.gutter + 2)
        .frame(height: LauncherModel.searchHeight)
        .background(WindowDragArea())
    }

    /// A `?` search that found nothing.
    private var emptyState: some View {
        VStack(spacing: 4) {
            Text(model.semanticStatus == .pending ? "Searching…" : "No results")
                .font(.system(size: 13, weight: .medium))
            if model.semanticStatus != .pending {
                Text("Try different words — semantic search matches meaning, not just keywords.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .frame(height: LauncherModel.emptyHeight)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                statusIcon
                Text(footerSummary)
            }
            .foregroundStyle(.tertiary)
            Spacer()
            let selected = model.selected
            let onSession = selected?.isSession == true || selected?.isTab == true
            KeyHint(label: selected?.isTab == true || selected?.tab != nil ? "Open tab" : onSession ? "Resume" : "Open", keys: ["↩"])
            if !onSession { KeyHint(label: "Copy Link", keys: ["⌘", "↩"]) }
            KeyHint(label: "Close", keys: ["esc"])
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, Theme.gutter)
        .frame(height: LauncherModel.footerHeight)
        .background(WindowDragArea())
        .background(Color.primary.opacity(0.025))
    }

    /// Sessions are counted before pages; the relevance check is about pages only.
    private var footerSummary: String {
        // The first `sessionCount` rows are the session matches and the rows of their tabs; only the matches are counted.
        let sessions = model.results.prefix(model.sessionCount).filter(\.isSession).count, pages = model.results.count - model.sessionCount
        let sessionText = sessions == 1 ? "1 session" : "\(sessions) sessions"
        let pageText = sessions > 0 ? "\(pages) pages" : "\(pages) results"
        guard pages > 0 || sessions == 0 else { return sessionText }   // nothing to check the relevance of
        let prefix = sessions > 0 ? sessionText + " · " : ""
        switch model.rerankStatus {
        case .pending: return prefix + "\(pageText) · checking relevance…"
        case .failed: return prefix + "\(pageText) · relevance check failed"
        case .ok:
            let n = model.relevantCount ?? 0
            return prefix + (n == 0 ? "No strong matches · \(pageText)" : "\(n) relevant · \(pages - n) more")
        case .off: return prefix + pageText
        }
    }

    @ViewBuilder private var statusIcon: some View {
        if model.rerankStatus == .ok {
            Image(systemName: "checkmark.seal").help((model.rerankedBy ?? .typesafe).filteredHelp)
        } else if model.rerankStatus == .failed {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .help((model.rerankedBy ?? .typesafe).failedHelp)
        } else {
            searchModeIcon
        }
    }

    /// Why semantic search isn't running: switched off, no model, or the pages aren't embedded yet.
    private var keywordOnlyHelp: String {
        if !Settings.shared.semanticSearch { return "Keyword only. Semantic search can be turned on in Settings › Search." }
        if let server = model.embeddingServerHelp { return server }
        if Settings.shared.activeEmbeddings.runOn == .local, !model.baseEmbedder.isReady {
            return "Keyword only. Semantic search needs its model: Settings › Models."
        }
        return "Keyword only until the pages are embedded."
    }

    @ViewBuilder private var searchModeIcon: some View {
        switch model.semanticStatus {
        case .ok:
            Image(systemName: "sparkles")
                .help(model.semanticVia == .fallback ? "Hybrid: keyword + semantic (on this Mac: the server isn't answering)" : "Hybrid: keyword + semantic")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .help("Semantic search failed — keyword only")
        case .off where model.embedder == nil:
            Image(systemName: "text.magnifyingglass").help(keywordOnlyHelp)
        case .pending, .off:
            Image(systemName: "text.magnifyingglass")
        }
    }
}

// MARK: - Result list

struct ResultList: View {
    let results: [SearchResult]
    let selection: Int
    /// The first `sessionCount` results are Claude sessions, shown under their own label.
    let sessionCount: Int
    /// Counted among the pages, after the sessions.
    let relevantCount: Int?
    /// Who judged the relevance shown on the rows.
    let rerankedBy: RelevanceBackend?
    let openConversations: Set<String>
    let onSelect: (Int) -> Void
    let onOpen: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Identity is the result id only; a positional .id() here left stale rows on screen.
                VStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                        if sessionCount > 0, i == 0 { SectionLabel(text: "Sessions") }
                        if sessionCount > 0, i == sessionCount { SectionLabel(text: "Pages") }
                        if let n = relevantCount, n > 0, i == sessionCount + n { SectionLabel(text: "Less relevant") }
                        Group {
                            if r.isTab {
                                TabResultRow(result: r, isSelected: i == selection)
                            } else {
                                ResultRow(result: r, isSelected: i == selection, demoted: isDemoted(i), scoredBy: rerankedBy,
                                          isOpen: r.isSession && openConversations.contains(r.sessionID), underTab: r.isSession && r.tab != nil)
                            }
                        }
                        .onTapGesture(count: 2) { onOpen(i) }
                        .simultaneousGesture(TapGesture().onEnded { onSelect(i) })
                    }
                }
                .padding(8)
            }
            .scrollIndicators(.never)
            .onChange(of: selection) { _, i in
                if results.indices.contains(i) { proxy.scrollTo(results[i].id) }
            }
            .onChange(of: results.first?.id) { _, id in
                if let id { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }

    /// Only demote when the relevance filter found at least one relevant result to promote.
    private func isDemoted(_ i: Int) -> Bool {
        guard let n = relevantCount, n > 0 else { return false }
        return i >= sessionCount + n
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(text.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.tertiary)
            Theme.hairline.frame(height: 1)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

struct ResultRow: View {
    let result: SearchResult
    let isSelected: Bool
    var demoted = false
    /// Who judged `result.relevance`.
    var scoredBy: RelevanceBackend?
    /// A session that a tab has open.
    var isOpen = false
    /// A session listed under the row of its tab.
    var underTab = false

    var body: some View {
        HStack(spacing: 10) {
            if underTab { Color.clear.frame(width: Theme.underTabIndent, height: 1) }
            SourceTile(source: result.source)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let mac = result.host.map({ PeerManager.shared.name(of: $0) }) { WordBadge(text: mac) }
            if isOpen { WordBadge(text: "open") }
            if let rel = result.relevance, rel >= RelevanceSearch.threshold {
                Circle().fill(Color.green.opacity(0.8)).frame(width: 6, height: 6)
                    .help((scoredBy ?? .typesafe).scoreHelp(rel))
            } else if result.match != .keyword {
                Image(systemName: "sparkles")
                    .font(.system(size: 9))
                    .foregroundStyle(.quaternary)
            }
        }
        .opacity(demoted && !isSelected ? 0.5 : 1)
        .padding(.horizontal, 8)
        .frame(height: Theme.rowHeight)
        .background(isSelected ? Theme.selection : .clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }

    /// Highlighted snippet, falling back to the link's host when there's no text. A session shows
    /// its snippet only when a keyword matched in it, else its folder and when it was last used.
    private var subtitle: AttributedString {
        if result.isSession, !result.snippet.contains(FavoritesStore.hlStart) {
            let folder = (result.url as NSString).lastPathComponent
            return AttributedString(result.date.map { folder + " · Last used " + $0.formatted(.relative(presentation: .named)) } ?? folder)
        }
        let snip = Self.highlighted(result.snippet)
        if !snip.characters.isEmpty { return snip }
        return AttributedString(URL(string: result.url)?.host() ?? result.url)
    }

    /// Turn FTS5 snippet markers into emphasized runs; collapse whitespace for the one-line row.
    static func highlighted(_ s: String) -> AttributedString {
        var out = AttributedString()
        var bold = false
        var buf = ""
        func flush() {
            var part = AttributedString(buf)
            if bold {
                part.font = .system(size: 11.5, weight: .semibold)
                part.foregroundColor = .primary
            }
            out += part
            buf = ""
        }
        for ch in s {
            if String(ch) == FavoritesStore.hlStart { flush(); bold = true }
            else if String(ch) == FavoritesStore.hlEnd { flush(); bold = false }
            else if ch.isWhitespace { if buf.last != " " { buf.append(" ") } }
            else { buf.append(ch) }
        }
        flush()
        return out
    }
}

/// The row of a tab above its matching sessions in a search's results: its name, and whether it is open, closed or done, and where.
/// ↩ on it opens the tab.
struct TabResultRow: View {
    let result: SearchResult
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.sourceColor("claude"))
                .frame(width: 18)
            Text(result.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Text(result.snippet).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if isSelected { KeyHint(label: "Open tab", keys: ["↩"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 8)
        .frame(height: LauncherModel.tabRowHeight)
        .background(isSelected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }
}

struct SourceTile: View {
    let source: String
    var size: CGFloat = 28
    /// In place of the source's own symbol (a `!` command's).
    var symbol: String? = nil

    var body: some View {
        Image(systemName: symbol ?? Theme.sourceSymbol(source))
            .font(.system(size: size * 0.43, weight: .semibold))
            .foregroundStyle(Theme.sourceColor(source))
            .frame(width: size, height: size)
            .background(Theme.sourceColor(source).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    }
}

extension SearchResult {
    /// `createdAt` as a date; for a session, when it was last used.
    var date: Date? { FavoritesStore.timestamps.date(from: createdAt) }
}

// MARK: - Preview

struct PreviewPane: View {
    let result: SearchResult

    private static let maxTags = 10
    private static let maxDescription = 2500

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if !tags.isEmpty { tagChips }
                Theme.hairline.frame(height: 1)
                Text(description)
                    .font(.system(size: 13))
                    .lineSpacing(4)
                    .foregroundStyle(.primary.opacity(0.85))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .scrollIndicators(.never)
        .id(result.id) // reset scroll position per result
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(result.title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(3)
                .textSelection(.enabled)
            HStack(spacing: 6) {
                Text(Theme.sourceName(result.source))
                    .foregroundStyle(Theme.sourceColor(result.source))
                    .fontWeight(.medium)
                if isSession {
                    Text("·").foregroundStyle(.quaternary)
                    if let mac = result.host.map({ PeerManager.shared.name(of: $0) }) {
                        Text("on " + mac).lineLimit(1)
                        Text("·").foregroundStyle(.quaternary)
                    }
                    Text(isHostedElsewhere ? result.url : (result.url as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle)
                } else {
                    // A page only a paired Mac visited names that Mac, as a session does.
                    if let mac = result.host.map({ PeerManager.shared.name(of: $0) }) {
                        Text("·").foregroundStyle(.quaternary)
                        Text("on " + mac).lineLimit(1)
                    }
                    if let host = URL(string: result.url)?.host() {
                        Text("·").foregroundStyle(.quaternary)
                        Text(host).lineLimit(1)
                    }
                }
                if isSession, let date = result.date {
                    Text("·").foregroundStyle(.quaternary)
                    Text("Last used " + date.formatted(.relative(presentation: .named))).lineLimit(1)
                } else if !result.createdAt.isEmpty {
                    Text("·").foregroundStyle(.quaternary)
                    Text(formattedDate)
                }
                if let rel = result.relevance {
                    Text("·").foregroundStyle(.quaternary)
                    Text("\(Int(rel * 100))% relevant")
                        .foregroundStyle(rel >= RelevanceSearch.threshold ? Color.green : Color.secondary)
                } else if result.match != .keyword {
                    Text("·").foregroundStyle(.quaternary)
                    Label("semantic", systemImage: "sparkles").labelStyle(.titleAndIcon)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
    }

    private var tagChips: some View {
        FlowLayout(spacing: 5) {
            ForEach(tags.prefix(Self.maxTags), id: \.self) { tag in
                Text(tag)
                    .font(.system(size: 11))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Theme.tileFill, in: Capsule())
                    .foregroundStyle(.secondary)
            }
            if tags.count > Self.maxTags {
                Text("+\(tags.count - Self.maxTags)")
                    .font(.system(size: 11))
                    .padding(.vertical, 3)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var tags: [String] { result.tags.split(separator: " ").map(String.init) }

    private var isSession: Bool { result.isSession }

    /// The folder is on another Mac, so this Mac's home folder doesn't abbreviate it.
    private var isHostedElsewhere: Bool { result.host != nil }

    private var description: String {
        let trimmed = result.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "No description." }
        return trimmed.count > Self.maxDescription
            ? String(trimmed.prefix(Self.maxDescription)) + "…"
            : trimmed
    }

    private var formattedDate: String {
        let iso = String(result.createdAt.prefix(10))
        let parse = DateFormatter()
        parse.dateFormat = "yyyy-MM-dd"
        guard let date = parse.date(from: iso) else { return iso }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

// MARK: - Pieces

struct KeyHint: View {
    let label: String
    let keys: [String]

    var body: some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(minWidth: 18, minHeight: 18)
                        .padding(.horizontal, key.count > 1 ? 4 : 0)
                        .background(Theme.tileFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Wrapping horizontal layout for tag chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: .unspecified)
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

/// Watches the tab so the row follows its focused pane.
struct TabRow: View {
    @ObservedObject var tab: ClaudeTab
    let selected: Bool
    let pills: SessionPills
    /// What it says of its Claude sessions when it has several (`TabSummary`).
    let sessions: [String]
    /// What a session of the tab waits on the user for, in the board's orange (`LauncherModel.tabMarks`).
    var mark: String? = nil

    var body: some View {
        SessionRow(session: tab.focused, name: tab.name, panes: tab.sessions.count, sessions: sessions,
                   otherPanes: tab.sessions.count - tab.claudeSessions.count, selected: selected, pills: pills, mark: mark)
    }
}

struct SessionRow: View {
    @ObservedObject var session: ClaudeSession
    var name: String? = nil
    let panes: Int
    /// A tab of several Claude sessions: how many, and how many wait or work. Then only the panes that aren't sessions are counted.
    var sessions: [String] = []
    var otherPanes = 0
    let selected: Bool
    let pills: SessionPills
    /// A tab's session waits on the user: what for, as the board's card says it.
    var mark: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: session.kind)
            VStack(alignment: .leading, spacing: 1) {
                Text(name ?? session.label).font(.system(size: 13, weight: .medium)).lineLimit(1)
                SessionDetailLine(pills: pills, folder: session.record.folderName, host: session.hostName, rest: rest)
            }
            Spacer()
            if let mark { OrangeMark(text: mark) }
            if selected { KeyHint(label: "Open", keys: ["↩"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.sessionRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    /// Whether a card shows, then when it started.
    private var rest: [String] {
        var parts: [String] = []
        if let note = session.awayNote { parts.append(note) }
        if !sessions.isEmpty {
            parts += sessions + (otherPanes > 0 ? ["\(otherPanes) other pane\(otherPanes == 1 ? "" : "s")"] : [])
        } else if panes > 1 {
            parts.append("\(panes) panes")
        }
        parts.append(session.started ? "Started \(session.startedAt.formatted(.relative(presentation: .named)))" : "Resumes when opened")
        return parts
    }
}

struct SuggestionRow: View {
    let suggestion: Suggestion
    /// What ⇥ types for it (`#name`, `#group/name`, `@name`).
    let token: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(Theme.sourceColor("claude"))
                .frame(width: 20)
            Text(token).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text(tag)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            if selected { KeyHint(label: "Use", keys: ["⇥"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.suggestionRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    private var symbol: String {
        switch suggestion {
        case .peer: "desktopcomputer"
        case .project: "folder"
        case .agent: "person.crop.circle"
        }
    }

    private var detail: String {
        switch suggestion {
        case .peer(let peer): peer.name
        case .project(let project): ((project.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        case .agent(let agent): agent.description
        }
    }

    /// Macs: whether it can host (only a Mac on an earlier build can say Keep sessions running is off). Projects: when Claude last ran there. Agents: where the file lives.
    private var tag: String {
        switch suggestion {
        case .peer(let peer): peer.info?.keepSessions == false ? "Keep sessions running is off" : peer.address
        case .project(let project): project.lastUsed.map { $0.formatted(.relative(presentation: .named)) } ?? ""
        case .agent(let agent): agent.project ? "project" : "user"
        }
    }
}

/// A `!` command; `!listen` follows listening as it starts, stops or fails, and `!record` the screen recording.
struct CommandRow: View {
    let command: LauncherCommand
    let selected: Bool
    /// Not read directly: redraws the row when listening or the recording changes.
    @ObservedObject private var listener = Listener.shared
    @ObservedObject private var recorder = ScreenRecorder.shared

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: "transcript", symbol: command.symbol)
            VStack(alignment: .leading, spacing: 1) {
                Text(command.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(command.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(command.needsAttention ? Color.orange : Color.secondary)
                    .lineLimit(1)
                    .help(command.detail)
            }
            Spacer(minLength: 8)
            Text(LauncherModel.commandPrefix + command.rawValue)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            if selected { KeyHint(label: "Run", keys: ["↩"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.commandRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }
}

/// A `^host`, `#project` or `@agent` a session starts with.
struct WordBadge: View {
    let text: String
    /// The colour of the text and its ground; a session's word is Claude's.
    var tint = Theme.sourceColor("claude")

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }
}

/// The `^host`, `#project` and `@agent` words a session shows as pills, in the prompt line's order, in the
/// session list and the tab header (`LauncherModel.pills`). A nil word isn't shown.
struct SessionPills: Equatable {
    var host: String?
    var project: String?
    var agent: String?

    var words: [String] { [host, project, agent].compactMap { $0 } }
}

/// The pills of a session row or board card. The host's tooltip is the Mac's full name, since the pill
/// is its short handle.
struct SessionPillBadges: View {
    let pills: SessionPills
    let hostName: String?

    var body: some View {
        Group {
            if let host = pills.host { WordBadge(text: host).help(hostName ?? host) }
            if let project = pills.project { WordBadge(text: project) }
            if let agent = pills.agent { WordBadge(text: agent) }
        }
        .lineLimit(1)
        .layoutPriority(1)
    }
}

/// A session row's second line: its pills, then the detail, which is what gives way when the row is
/// narrow. The folder and the Mac's name are in the detail only when no pill says them.
struct SessionDetailLine: View {
    let pills: SessionPills
    let folder: String
    /// The name of the Mac it runs on, when that isn't this one.
    let host: String?
    /// The rest of the detail, after the folder and the Mac.
    let rest: [String]
    /// A highlighted keyword match, shown in place of the detail.
    var match: AttributedString?

    var body: some View {
        HStack(spacing: 6) {
            SessionPillBadges(pills: pills, hostName: host)
            Text(match ?? AttributedString(detail))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var detail: String {
        var parts: [String] = []
        if pills.project == nil { parts.append(folder) }
        if pills.host == nil, let host { parts.append("on " + host) }
        return (parts + rest).joined(separator: " · ")
    }
}

/// A tab open on a paired Mac, in the session list: ↩ opens it whole, its Claude and terminal panes on their cards, where Take over is. It says its name or its first
/// session's title, and for a tab of several sessions how many there are and how many wait or work; for one, who is in control.
struct PeerOpenTabRow: View {
    let tab: LauncherModel.PeerOpenTab
    let selected: Bool
    let pills: SessionPills

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: tab.rows.isEmpty ? (tab.listing.panes.first?.kind?.rawValue ?? "terminal") : "claude")
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                let summary = TabSummary.parts(sessions: tab.rows.count, waiting: tab.waiting, working: tab.working)
                SessionDetailLine(pills: pills, folder: (tab.folder as NSString).lastPathComponent, host: tab.peer.name,
                                  rest: summary.isEmpty ? [tab.note] : summary)
            }
            Spacer()
            if selected { KeyHint(label: "Open", keys: ["↩"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.sessionRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }
}

/// A session listed under the prompt line: Claude's tile, the title with its pills, and what it is doing and when it was last used with its Mac. Under them a line of what
/// the session is (`summary`) and a line of the match: the first exchange that holds the words with some context, else the search's keyword snippet, else the folder. The
/// selected row opens up: the summary in two lines, up to three exchanges that hold the words, each labelled you or Claude with its number (the one `session_read` takes),
/// and how many more there were. ↩ opens it: "Open" when it is open somewhere, "Resume" when not. Its height is fixed from what it shows (`SessionRowLayout`), so the
/// window can follow the list.
struct PromptSessionRow: View {
    let result: SearchResult
    let selected: Bool
    let pills: SessionPills
    let isOpen: Bool
    /// Listed under the row of its tab, whose tab ↩ opens.
    var underTab = false
    /// What it is doing (`SessionBlurb.state`).
    var state: String?
    /// What the session is, once read.
    var summary: String?
    /// The exchanges that hold the words, best first, once read for the words typed, and how many held them.
    var hits: [SessionBlurb.Hit] = []
    var hitTotal = 0
    var terms: [String] = []

    private var height: CGFloat {
        CGFloat(selected ? SessionRowLayout.open(summary: summary, hits: hits) : SessionRowLayout.closed(summary: summary != nil))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if underTab { Color.clear.frame(width: Theme.underTabIndent, height: 1) }
            SourceTile(source: result.source)
            VStack(alignment: .leading, spacing: 0) {
                head
                if let summary {
                    Text(summary)
                        .font(.system(size: 11.5)).foregroundStyle(.primary.opacity(0.78))
                        .lineLimit(selected ? SessionRowLayout.summaryLinesOpen : 1)
                        .frame(height: CGFloat(selected ? SessionRowLayout.lines(summary, limit: SessionRowLayout.summaryLinesOpen) : 1) * SessionRowLayout.textLine, alignment: .top)
                        .padding(.top, SessionRowLayout.gap)
                }
                if selected, !hits.isEmpty {
                    ForEach(Array(hits.prefix(SessionRowLayout.hitsShown).enumerated()), id: \.offset) { _, hit in hitRow(hit) }
                } else {
                    Text(matchLine)
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                        .frame(height: SessionRowLayout.textLine, alignment: .top)
                        .padding(.top, SessionRowLayout.gap)
                }
                if selected { foot }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, SessionRowLayout.padding / 2)
        .frame(height: height, alignment: .top)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    private var head: some View {
        HStack(spacing: 6) {
            Text(result.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            SessionPillBadges(pills: pills, hostName: result.host.map { PeerManager.shared.name(of: $0) })
            Spacer(minLength: 8)
            if let standing { Text(standing).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            if pills.host == nil, let mac = result.host.map({ PeerManager.shared.name(of: $0) }) { WordBadge(text: mac) }
            if isOpen { WordBadge(text: "open") }
        }
        .frame(height: SessionRowLayout.titleLine)
    }

    /// "Waiting · 11 min. ago": what it is doing and when it was last used, whichever are known.
    private var standing: String? {
        let when = result.date.map { $0.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) }
        let parts = [state, when].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// One exchange that holds the words: who said it and which exchange, then its text around the words.
    private func hitRow(_ hit: SessionBlurb.Hit) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(hit.speaker.label) #\(hit.exchange)")
                .font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
                .frame(width: 60, alignment: .leading)
            Text(Self.emphasised(hit.text, terms: terms))
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .lineLimit(SessionRowLayout.hitLinesMax)
        }
        .frame(height: CGFloat(SessionRowLayout.lines(hit.text, limit: SessionRowLayout.hitLinesMax)) * SessionRowLayout.textLine, alignment: .top)
        .padding(.leading, 8)
        .overlay(alignment: .leading) { Theme.hairline.frame(width: 2) }
        .padding(.top, SessionRowLayout.hitGap)
    }

    /// How many exchanges held the words beyond those listed, and the key.
    private var foot: some View {
        HStack {
            if hitTotal > 0 {
                Text(hitTotal > hits.count ? "+\(hitTotal - hits.count) more" : hitTotal == 1 ? "1 match" : "\(hitTotal) matches")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            Spacer()
            KeyHint(label: underTab ? "Open tab" : isOpen ? "Open" : "Resume", keys: ["↩"]).font(.system(size: 11))
        }
        .frame(height: SessionRowLayout.footLine)
        .padding(.top, SessionRowLayout.gap)
    }

    /// The line of the match: the first exchange that holds the words, else the search's own snippet where a keyword matched, else the folder.
    private var matchLine: AttributedString {
        if let hit = hits.first { return Self.emphasised(hit.brief, terms: terms) }
        if result.snippet.contains(FavoritesStore.hlStart) { return ResultRow.highlighted(result.snippet) }
        return AttributedString(pills.project == nil ? (result.url as NSString).lastPathComponent : "")
    }

    /// `text` with the words in semibold, as the search's own snippets are (`ResultRow.highlighted`).
    static func emphasised(_ text: String, terms: [String]) -> AttributedString {
        var out = AttributedString()
        for piece in SessionBlurb.segments(text, terms: terms) {
            var part = AttributedString(piece.text)
            if piece.isMatch {
                part.font = .system(size: 11.5, weight: .semibold)
                part.foregroundColor = .primary
            }
            out += part
        }
        return out
    }
}

/// A closed tab in Recent: ↩ opens it whole. It says its name or its focused session's title, how many sessions it held, its folder, the Mac
/// when that is another, and when it closed.
struct RecentTabRow: View {
    let tab: TabRecord
    let selected: Bool
    let pills: SessionPills
    /// Marked done, here or by its host.
    let done: Bool
    /// A reopen under way, or why it failed.
    var note: String?

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: "claude").opacity(0.6)
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                    .font(.system(size: 13, weight: .medium)).lineLimit(1)
                SessionDetailLine(pills: pills, folder: tab.leading?.folderName ?? "",
                                  host: tab.host.map { PeerManager.shared.name(of: $0) }, rest: rest)
            }
            Spacer()
            if selected { KeyHint(label: "Open", keys: ["↩"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.sessionRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    /// How many sessions it held when that is more than one, then when it closed, or "Done" when it was marked.
    private var rest: [String] {
        let sessions = tab.claudeRecords.count
        let when = tab.lastUsed.formatted(.relative(presentation: .named))
        return (note.map { [$0] } ?? []) + (sessions > 1 ? ["\(sessions) sessions"] : []) + [(done ? "Done " : "Closed ") + when]
    }
}

/// Drags a tab window from empty chrome (the Claude header).
/// SwiftUI content doesn't pass clicks to isMovableByWindowBackground, so do it by hand.
/// A tab window is placed by its wish and stays where the user put it, so a double-click does nothing more.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount < 2 { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
