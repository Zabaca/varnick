import Foundation

/// A git repo under the project folders (Settings) that a session can start in (`#name`).
public struct Project: Identifiable, Equatable, Sendable {
    public let path: String
    /// Newest Claude Code transcript for this folder: projects Claude ran in lately sort first.
    public let lastUsed: Date?

    public init(path: String, lastUsed: Date?) {
        self.path = path
        self.lastUsed = lastUsed
    }

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    /// Parent folder, e.g. "zabaca": tells apart repos with the same name.
    public var group: String { ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent }

    private static let skipped: Set<String> = [
        "node_modules", ".build", "build", "dist", "target", "vendor", "Pods", "DerivedData", "venv", "__pycache__",
    ]
    private static let maxDepth = 5

    /// Folders under `roots` with a `.git` directory (worktrees, whose `.git` is a file, are
    /// left out), most recently used by Claude first, then by name. A walk of every folder: seconds over tens
    /// of thousands of them, so not for the main thread.
    public static func scan(roots: [String]) -> [Project] {
        listed(Set(roots.flatMap { repos(under: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }))
    }

    /// An earlier scan's projects that are still repos, their last use read again, in a scan's order. No walk, so one made since isn't in it.
    public static func stillThere(_ projects: [Project]) -> [Project] {
        listed(projects.map(\.path).filter { isRepo(URL(fileURLWithPath: $0)) })
    }

    private static func listed(_ paths: some Sequence<String>) -> [Project] {
        let used = lastUsedByFolder()
        return paths
            .map { Project(path: $0, lastUsed: used[claudeFolder($0)]) }
            .sorted {
                if $0.lastUsed != $1.lastUsed { return ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    #if canImport(Darwin)
    /// The links macOS keeps at the top of the disk: the only ones `FileManager`'s enumerator reads through when one is the project folder.
    private static let systemLinks: Set<String> = ["/tmp", "/var", "/etc"]

    private static func repos(under root: URL) -> [String] {
        // The walk finds what's inside `root`, so a project folder that is a repo itself is checked first.
        var found = isRepo(root) ? [root.path] : []
        // Nothing is read through a project folder that is a link, bar the system's, and what is inside one is named by its real path.
        let isLink = (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
        if !isLink || systemLinks.contains((root.path as NSString).standardizingPath.lowercased()), let real = realpath(root.path, nil) {
            var info = stat()
            if lstat(real, &info) == 0 { addRepos(in: String(cString: real), on: info.st_dev, level: 1, to: &found) }
            free(real)
        }
        return found
    }

    /// `readdir` says which entries are folders without a look at each file. `FileManager`'s enumerator looks, and takes several times as
    /// long over the same tree. Foundation is still asked whether a folder is hidden or a package, which are more than its name says.
    /// A volume mounted inside (`device` is the project folder's) is listed if it is a repo and not walked into, as with the enumerator:
    /// its folders are another disk's, a container's or a server's.
    private static func addRepos(in folder: String, on device: dev_t, level: Int, to found: inout [String]) {
        guard let listing = opendir(folder) else { return }
        var names: [String] = []
        while let entry = readdir(listing) {
            // A file system may not say what an entry is; `lstat` does below.
            guard entry.pointee.d_type == DT_DIR || entry.pointee.d_type == DT_UNKNOWN else { continue }
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if !name.hasPrefix(".") { names.append(name) }
        }
        // Closed before going down, so the walk holds one folder open however deep it is.
        closedir(listing)
        for name in names {
            let path = folder + "/" + name
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { continue }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            let values = try? url.resourceValues(forKeys: [.isHiddenKey, .isPackageKey])
            if values?.isHidden == true { continue }
            if isRepo(url) { found.append(path) }
            if level < maxDepth, info.st_dev == device, !skipped.contains(name), values?.isPackage != true {
                addRepos(in: path, on: device, level: level + 1, to: &found)
            }
        }
    }
    #else
    private static func repos(under root: URL) -> [String] {
        let fm = FileManager.default
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        // The walk yields what's inside `root`, so a project folder that is a repo itself is checked first.
        var found = isRepo(root) ? [root.path] : []
        for case let url as URL in walk {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
            if skipped.contains(url.lastPathComponent) || walk.level >= maxDepth { walk.skipDescendants() }
            if isRepo(url) { found.append(url.path) }
        }
        return found
    }
    #endif

    private static func isRepo(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    /// ~/.claude/projects/<folder with every non-alphanumeric as "-"> → its newest transcript.
    private static func lastUsedByFolder() -> [String: Date] {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var used: [String: Date] = [:]
        for folder in folders {
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let newest = files
                .filter { $0.pathExtension == "jsonl" }
                .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
                .max()
            if let newest { used[folder.lastPathComponent] = newest }
        }
        return used
    }

    /// The project: the git repo holding `directory`, else `directory` itself (`VARNICK_PROJECT`).
    public static func root(of directory: String) -> String {
        repoRoot(of: directory) ?? directory
    }

    /// The nearest folder upward with a `.git` directory or file (a worktree has a file); nil outside any repo.
    public static func repoRoot(of directory: String) -> String? {
        var url = URL(fileURLWithPath: directory).standardizedFileURL
        while true {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) { return url.path }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { return nil }
            url = parent
        }
    }

    /// Claude Code's folder for `path` under ~/.claude/projects.
    public static func claudeFolder(_ path: String) -> String {
        String(path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }
}
