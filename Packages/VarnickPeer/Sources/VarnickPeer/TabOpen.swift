import Foundation

// `tab_open` (options 01 and 08 of `sessions-cant-start-sessions-in-other-projects`) and the note the session it opens is given (option 04): the parts with no
// Varnick in them, so `make check-open` runs them over a table of cases. Which project a word means, a session's name in Claude Code's own file for it,
// and the paragraph appended to the new session's system prompt. The running Varnick's half is `TabOpening.swift`; the rules are in
// docs/agents/where-it-breaks.md, Panel access.

/// Which project a `tab_open` word means, as the panel's `#` word does: a bare folder name when no other project has it, else `group/name`; or a
/// project's folder as an absolute path; or Home (option 08), by the word `Home` or by Home's path. Nothing else is a project: a worktree and a folder inside one are not.
public enum TabOpen {
    public enum Choice: Equatable {
        case found(Project)
        /// Varnick's Home folder on this Mac. The bare word `home` always means it, so a project whose folder is named home is `group/home`.
        case home
        /// A bare name that several projects share, with the words that would each name one.
        case ambiguous([String])
        /// A word that names no project, with up to `suggestionCount` projects whose names contain it.
        case unknown([String])
        /// An absolute path that is not the folder of a listed project.
        case notAProject
    }

    public static let suggestionCount = 8

    /// `home` is Home's path, given only by the Mac whose Home it is: with it a path to Home is Home, without it (a host, another machine's answer) any path to a Home is
    /// not a project. The word `home` is Home either way.
    public static func choose(_ word: String, among projects: [Project], home: String? = nil) -> Choice {
        var wanted = word.trimmingCharacters(in: .whitespacesAndNewlines)
        if wanted.hasPrefix("#") { wanted.removeFirst() }
        if wanted.caseInsensitiveCompare("home") == .orderedSame { return .home }
        if wanted.hasPrefix("/") || wanted.hasPrefix("~") {
            let given = forms(of: (wanted as NSString).expandingTildeInPath)
            if let home, !forms(of: home).isDisjoint(with: given) { return .home }
            let matched = projects.filter { !forms(of: $0.path).isDisjoint(with: given) }
            return matched.count == 1 ? .found(matched[0]) : .notAProject
        }
        let parts = wanted.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let matched: [Project]
        switch parts.count {
        case 1:
            matched = projects.filter { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }
        case 2:
            matched = projects.filter {
                $0.group.caseInsensitiveCompare(parts[0]) == .orderedSame && $0.name.caseInsensitiveCompare(parts[1]) == .orderedSame
            }
        default:
            matched = []
        }
        if matched.count == 1 { return .found(matched[0]) }
        if matched.count > 1 {
            // Two projects with the same group and name (under different project folders): only their paths tell them apart.
            return .ambiguous(parts.count == 2 ? matched.map(\.path) : matched.map { "\($0.group)/\($0.name)" }.sorted())
        }
        let lowered = wanted.lowercased()
        let near = lowered.isEmpty ? [] : projects.filter { $0.name.lowercased().contains(lowered) }
        return .unknown(Array(near.map { token(for: $0, among: projects) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .prefix(suggestionCount)))
    }

    /// A project's word: its folder's name, or `group/name` when another project has that name or it is named home (the bare word is Home's).
    public static func token(for project: Project, among projects: [Project]) -> String {
        project.name.caseInsensitiveCompare("home") == .orderedSame || projects.contains { $0.name == project.name && $0.path != project.path }
            ? "\(project.group)/\(project.name)" : project.name
    }

    /// A folder as given and as its symlinks resolve, trailing slash left off.
    private static func forms(of path: String) -> Set<String> {
        let url = URL(fileURLWithPath: path)
        return [url.standardizedFileURL.path, url.resolvingSymlinksInPath().standardizedFileURL.path]
    }
}

/// Claude Code's own file for each running interactive session, in its `sessions` folder: the session id, the folder and a name (undocumented, read on
/// 2.1.319). Varnick reads only the name of the entry whose session id it asks for; the rest of a file is dropped as it is decoded.
public enum ClaudeSessionFile {
    /// `sessions` under Claude Code's config folder: `$CLAUDE_CONFIG_DIR`, else `~/.claude` (the trust check finds `.claude.json` the same way).
    public static func folder(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let base = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(".claude", isDirectory: true)
        return base.appendingPathComponent("sessions", isDirectory: true)
    }

    private struct Entry: Decodable {
        var sessionId: String?
        var name: String?
    }

    /// The name of the session with this id, or nil: no such file, no name, a file that can't be read, or a name that isn't one short line.
    /// Another session's file is never taken for it.
    public static func name(ofSession id: String, in folder: URL = folder()) -> String? {
        let wanted = id.lowercased()
        guard !wanted.isEmpty,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let entry = try? JSONDecoder().decode(Entry.self, from: data),
                  entry.sessionId?.lowercased() == wanted else { continue }
            return entry.name.flatMap(plainName)
        }
        return nil
    }

    /// A name `SendMessage` can be given and a prompt can carry: one line, 1 to 80 characters, no control characters.
    static func plainName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard (1...80).contains(trimmed.count),
              trimmed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) }) else { return nil }
        return trimmed
    }
}

/// Who opened a session with `tab_open`, as the opener was when it did (option 04): kept on the new pane's record and turned into one paragraph
/// appended to its system prompt at every start of that pane, until the pane moves to another conversation. The session id is the identity; the name
/// is only where to send now, and goes stale when the opener restarts.
public struct OpenerNote: Codable, Equatable, Sendable {
    /// The opener's session id and its `SendMessage` name at the open, both from Claude Code's file for it, or both nil when that couldn't be read.
    public var session: String?
    public var name: String?
    /// The opener's project (its folder's name) and tab, for the paragraph that has no address to give.
    public var project: String
    public var tab: String?
    /// The opener's pane and the conversation it held at the open (option 01 of `sessions-cant-reach-each-other-reliably`), set when the opener could receive
    /// messages: `send` to `opener` reaches that pane, and is refused when the pane holds another conversation. Optional so older files load; an older build
    /// ignores them.
    public var pane: UUID?
    public var conversation: String?
    /// The Mac the opener runs on, when it is not the machine that runs the new session (option 07 of `sessions-cant-start-sessions-in-other-projects`): its peer id and its
    /// name. `send` to `opener` then reaches the pane over that Mac's peer request, and the paragraph says the files there are not the new session's own. Optional so older
    /// files load; an older build ignores them.
    public var machine: String?
    public var machineName: String?

    public init(session: String?, name: String?, project: String, tab: String?, pane: UUID? = nil, conversation: String? = nil, machine: String? = nil,
                machineName: String? = nil) {
        self.session = session
        self.name = name
        self.project = project
        self.tab = tab
        self.pane = pane
        self.conversation = conversation
        self.machine = machine
        self.machineName = machineName
    }

    /// Whether the paragraph can give the opener's address.
    public var addressed: Bool { session != nil && name != nil }

    /// The text for `--append-system-prompt` when the new session cannot send messages (the two forms settled with the user on 2026-11-06 after tests,
    /// sessions-cant-start-sessions-in-other-projects).
    public var paragraph: String { paragraph(messages: false) }

    /// The text for `--append-system-prompt`. `messages`: this session starts with Varnick's `send`. With it and an opener that could receive (`pane`), the
    /// paragraph has a third form that gives no id and no name: `send` to `opener` reaches that pane whatever restarts either of them (option 01 of
    /// `sessions-cant-reach-each-other-reliably`).
    public func paragraph(messages: Bool) -> String {
        let place = Self.oneLine(project, upTo: 60)
        if messages, pane != nil, let machineName {
            let tab = tab.map { Self.oneLine($0, upTo: 60) }.flatMap { $0.isEmpty ? nil : " (its tab: \($0))" } ?? ""
            return "This session was opened by another Claude session in \(place)\(tab) on \(Self.oneLine(machineName, upTo: 60)), with Varnick's `tab_open`. "
                + "You run on another machine, so its files are not yours. "
                + "You can reach it with Varnick's `send`, with `to` set to `opener`; that works whatever restarts either of you. "
                + "Send it your result when you finish, or a question when you need a decision it can make and the user hasn't. "
                + "If `send` says it can't be reached (that machine asleep, or that session closed), say so here in your own reply, and never send to another pane in its place. "
                + "The user can see this tab and type into it."
        }
        if messages, pane != nil {
            let tab = tab.map { Self.oneLine($0, upTo: 60) }.flatMap { $0.isEmpty ? nil : " (its tab: \($0))" } ?? ""
            return "This session was opened by another Claude session in \(place)\(tab), with Varnick's `tab_open`. "
                + "You can reach it with Varnick's `send`, with `to` set to `opener`; that works whatever restarts either of you. "
                + "Send it your result when you finish, or a question when you need a decision it can make and the user hasn't. "
                + "If `send` says it can't be reached, say so here in your own reply, and never send to another pane in its place. "
                + "The user can see this tab and type into it."
        }
        guard let session, let name else {
            let tab = tab.map { Self.oneLine($0, upTo: 60) }.flatMap { $0.isEmpty ? nil : " (its tab: \($0))" } ?? ""
            return "This session was opened by another Claude session in \(place)\(tab), with Varnick's `tab_open`. "
                + "Varnick could not read that session's address, so you have no way to message it. "
                + "If you have a result or a question for it, say it here in your own reply. The user can see this tab and type into it."
        }
        return "This session was opened by another Claude session in \(place), with Varnick's `tab_open`. "
            + "Its session id is \(session) and its name was \(name) when it opened you. You can reach it with SendMessage to its name. "
            + "Send it your result when you finish, or a question when you need a decision it can make and the user hasn't. "
            + "Its name changes when it restarts: if a send fails, run `claude agents --json`, find the entry whose sessionId is the one above, "
            + "and send to that entry's name. If there is no such entry, that session isn't running: say so here in your own reply, "
            + "and never send to a name the failure suggests instead. The user can see this tab and type into it."
    }

    /// Whitespace and line breaks folded to single spaces, and cut: a tab's title is the user's or Claude's words, and the paragraph is one line of
    /// the system prompt.
    static func oneLine(_ text: String, upTo limit: Int) -> String {
        let folded = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return folded.count > limit ? String(folded.prefix(limit)) + "..." : folded
    }
}
