import Foundation

// Listening's transcripts between paired Macs (`docs/problems/transcripts-stay-on-one-mac`, option 01): the Mac that heard a call answers `transcripts` from its
// transcripts folder alone, and each paired Mac copies the days it lacks into a folder of its own for that Mac. Foundation only, so a Linux host builds it and
// `make check-transcripts` runs it on a scratch folder.

/// One day file of the answering Mac's transcripts folder, as `transcripts` lists it. `size` is the file's length in bytes. A day with lines to send also gives
/// `from`, the byte offset `text` starts at, and `text`: whole lines only.
public struct PeerTranscriptDay: Codable, Equatable, Sendable {
    /// `yyyy-MM-dd`, the file's name without `.md`.
    public var day: String
    public var size: Int64
    public var from: Int64?
    public var text: String?

    public init(day: String, size: Int64, from: Int64? = nil, text: String? = nil) {
        self.day = day
        self.size = size
        self.from = from
        self.text = text
    }
}

/// The answering side: which files of a transcripts folder travel, and which lines of them.
public enum TranscriptDays {
    /// About how much text one reply carries; the rest waits for the next minute.
    public static let budget = 1_000_000

    /// What a listing came to: the days, whether the budget cut a reply short, or why the folder couldn't be read.
    public enum Answer: Equatable {
        case days([PeerTranscriptDay], more: Bool)
        case failure(String)
    }

    /// Whether `name` (with or without `.md`) is a day Listening writes: `yyyy-MM-dd`. The only names that ever travel or are written to disk for a peer.
    public static func isDay(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard bytes.count == 10 else { return false }
        return bytes.enumerated().allSatisfy { index, byte in
            index == 4 || index == 7 ? byte == UInt8(ascii: "-") : byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
        }
    }

    /// The day files at the top of `folder`: regular files named `<yyyy-MM-dd>.md`, newest first, with their sizes. A subfolder is never read (a copy of a third
    /// Mac's days must not be passed on), nor a link, nor any other file. Nil when the folder doesn't exist (a Mac that never listened); a folder that exists
    /// and can't be listed is a failure, since an empty list deletes the copies.
    public static func files(in folder: URL) -> Result<[(day: String, size: Int64)]?, TranscriptFailure> {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) else { return .success(nil) }
        guard isFolder.boolValue else { return .failure(TranscriptFailure("The transcripts folder isn't a folder")) }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch {
            return .failure(TranscriptFailure("The transcripts folder couldn't be listed"))
        }
        var found: [(day: String, size: Int64)] = []
        for name in names where name.hasSuffix(".md") && isDay(String(name.dropLast(3))) {
            // `attributesOfItem` doesn't follow a link, so a link is never a regular file here.
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path),
                  attributes[.type] as? FileAttributeType == .typeRegular, let size = (attributes[.size] as? NSNumber)?.int64Value else { continue }
            found.append((String(name.dropLast(3)), size))
        }
        return .success(found.sorted { $0.day > $1.day })
    }

    /// The reply's days for `folder`, given the bytes the asker holds of each day (a day it doesn't list counts as 0): every day file with its size, and for each
    /// that has grown the lines after the held bytes, newest day first, up to `budget` bytes. Only whole lines go, so the text is valid UTF-8. A day shorter
    /// than what is held (cut or replaced by hand) goes whole from 0, and one cut to nothing goes as empty text from 0. A held offset that isn't at the start of a line (the copy was edited) sends nothing.
    public static func answer(folder: URL, held: [String: Int64], budget: Int = TranscriptDays.budget) -> Answer {
        let listing: [(day: String, size: Int64)]
        switch files(in: folder) {
        case .failure(let failure): return .failure(failure.message)
        case .success(let found): listing = found ?? []
        }
        var remaining = budget
        var more = false
        var days: [PeerTranscriptDay] = []
        for file in listing {
            var entry = PeerTranscriptDay(day: file.day, size: file.size)
            let have = max(0, held[file.day] ?? 0)
            if have != file.size, file.size == 0 {
                // A day cut to nothing: the copy is emptied.
                entry.from = 0
                entry.text = ""
            } else if have != file.size {
                if remaining <= 0 {
                    more = true
                } else {
                    let from = have < file.size ? have : 0
                    switch lines(of: folder.appendingPathComponent(file.day + ".md"), from: from, size: file.size, limit: remaining) {
                    case .failure(let failure):
                        return .failure(failure.message)
                    case .sent(let text, let cut):
                        if !text.isEmpty {
                            entry.from = from
                            entry.text = text
                            remaining -= text.utf8.count
                        }
                        more = more || cut
                    }
                }
            }
            days.append(entry)
        }
        return .days(days, more: more)
    }

    private enum Lines {
        case sent(String, cut: Bool)
        case failure(TranscriptFailure)
    }

    /// The whole lines of the file from `from` to `size`, at most `limit` bytes of them. `cut` says lines remain that the limit left out.
    private static func lines(of file: URL, from: Int64, size: Int64, limit: Int) -> Lines {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return .failure(TranscriptFailure("A transcript couldn't be opened")) }
        defer { try? handle.close() }
        do {
            if from > 0 {
                try handle.seek(toOffset: UInt64(from - 1))
                guard try handle.read(upToCount: 1) == Data([UInt8(ascii: "\n")]) else { return .sent("", cut: false) }
            } else {
                try handle.seek(toOffset: 0)
            }
            let wanted = Int(min(Int64(limit), size - from))
            let data = try handle.read(upToCount: wanted) ?? Data()
            guard let lastBreak = data.lastIndex(of: UInt8(ascii: "\n")) else { return .sent("", cut: Int64(wanted) < size - from) }
            let whole = data[data.startIndex...lastBreak]
            guard let text = String(data: whole, encoding: .utf8) else { return .sent("", cut: false) }
            return .sent(text, cut: from + Int64(whole.count) < size && Int64(wanted) < size - from)
        } catch {
            return .failure(TranscriptFailure("A transcript couldn't be read"))
        }
    }
}

public struct TranscriptFailure: Error, Equatable, CustomStringConvertible {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// The asking side's folders and writes. A folder per paired Mac inside the transcripts folder holds `idFile`, which names the Mac; a folder without it is the
/// user's own and is never touched.
public enum TranscriptFolders {
    /// The hidden file in a copy's folder holding the peer's id.
    public static let idFile = ".varnick-peer"

    /// The folder name for a Mac's name: `/` and `:` replaced, control characters dropped, leading dots dropped and the name trimmed.
    public static func clean(_ name: String) -> String {
        let replaced = String(name.unicodeScalars.compactMap { scalar -> Character? in
            if scalar == "/" || scalar == ":" { return "-" }
            if scalar.properties.generalCategory == .control { return nil }
            return Character(scalar)
        })
        let trimmed = replaced.trimmingCharacters(in: .whitespacesAndNewlines)
        let undotted = String(trimmed.drop { $0 == "." }).trimmingCharacters(in: .whitespacesAndNewlines)
        // What is left after the last trim can still be dots (". ." leaves "."), which name this folder or its parent.
        return undotted.isEmpty || undotted.allSatisfy({ $0 == "." }) ? "Mac" : undotted
    }

    /// The folder each peer's copies go in. A peer whose existing folder still reads as its name (the name, or the name and " 2", " 3"...) keeps it, so a
    /// change in the order of the list moves nothing; the rest take their name, with " 2", " 3" and so on after the first when two Macs share one.
    /// `taken` is every other name in the transcripts folder (the day files, the user's own folders), compared without regard to case as the volume does.
    public static func assign(peers: [(id: String, name: String)], existing: [String: String], taken: Set<String>) -> [String: String] {
        var used = Set(taken.map { $0.lowercased() })
        var chosen: [String: String] = [:]
        for peer in peers {
            guard let folder = existing[peer.id], reads(folder, as: clean(peer.name)), !used.contains(folder.lowercased()) else { continue }
            chosen[peer.id] = folder
            used.insert(folder.lowercased())
        }
        for peer in peers where chosen[peer.id] == nil {
            let base = clean(peer.name)
            var candidate = base
            var number = 2
            while used.contains(candidate.lowercased()) {
                candidate = "\(base) \(number)"
                number += 1
            }
            chosen[peer.id] = candidate
            used.insert(candidate.lowercased())
        }
        return chosen
    }

    private static func reads(_ folder: String, as base: String) -> Bool {
        if folder == base { return true }
        guard folder.hasPrefix(base + " ") else { return false }
        let tail = folder.dropFirst(base.count + 1)
        return !tail.isEmpty && tail.allSatisfy { $0 >= "0" && $0 <= "9" }
    }

    /// The folders in `transcripts` that hold an id file, by that id, and the names of everything else at its top.
    public static func scan(_ transcripts: URL) -> (owned: [String: String], others: Set<String>) {
        var owned: [String: String] = [:]
        var others: Set<String> = []
        for name in (try? FileManager.default.contentsOfDirectory(atPath: transcripts.path)) ?? [] {
            let marker = transcripts.appendingPathComponent(name).appendingPathComponent(idFile)
            if let id = (try? String(contentsOf: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty, owned[id] == nil {
                owned[id] = name
            } else {
                others.insert(name)
            }
        }
        return (owned, others)
    }

    /// Brings the folders to the paired Macs: deletes the folder of a Mac that is no longer among `peers` and renames a folder whose Mac was renamed. Returns
    /// each peer's folder, which exists only once something is written to it. A name whose folder wouldn't be directly inside `transcripts` is never used: the
    /// Mac is left out, so nothing is asked of it or written for it.
    public static func reconcile(_ transcripts: URL, peers: [(id: String, name: String)]) -> [String: URL] {
        let (owned, others) = scan(transcripts)
        let wanted = Set(peers.map(\.id))
        for (id, name) in owned where !wanted.contains(id) {
            try? FileManager.default.removeItem(at: transcripts.appendingPathComponent(name, isDirectory: true))
        }
        let names = assign(peers: peers, existing: owned.filter { wanted.contains($0.key) }, taken: others)
        let parent = transcripts.standardizedFileURL.path
        func inside(_ name: String) -> Bool {
            let place = transcripts.appendingPathComponent(name, isDirectory: true).standardizedFileURL
            return name != "." && name != ".." && !name.contains("/") && place.deletingLastPathComponent().path == parent
        }
        // Two Macs that swapped names each want the other's folder, so every folder to be renamed first moves aside to a name of its own, then to its target.
        var aside: [String: URL] = [:]
        for peer in peers {
            guard let name = names[peer.id], inside(name), let was = owned[peer.id], was != name, inside(was) else { continue }
            let temporary = transcripts.appendingPathComponent(".\(idFile)-moving-\(peer.id)", isDirectory: true)
            if (try? FileManager.default.moveItem(at: transcripts.appendingPathComponent(was, isDirectory: true), to: temporary)) != nil { aside[peer.id] = temporary }
        }
        var folders: [String: URL] = [:]
        for peer in peers {
            guard let name = names[peer.id], inside(name) else { continue }
            let target = transcripts.appendingPathComponent(name, isDirectory: true)
            if let temporary = aside[peer.id] {
                // A folder that couldn't take its place waits where it is, and its copies are held and asked for there until the next pull moves it.
                folders[peer.id] = (try? FileManager.default.moveItem(at: temporary, to: target)) != nil ? target : temporary
            } else if let was = owned[peer.id], was != name, inside(was) {
                folders[peer.id] = transcripts.appendingPathComponent(was, isDirectory: true)
            } else {
                folders[peer.id] = target
            }
        }
        return folders
    }

    /// The bytes held of each day in a Mac's folder: the size of its copy.
    public static func held(in folder: URL) -> [String: Int64] {
        guard case .success(let found?) = TranscriptDays.files(in: folder) else { return [:] }
        return Dictionary(found.map { ($0.day, $0.size) }) { first, _ in first }
    }

    /// Applies a reply's days to a Mac's folder. For each day with text: when `from` is the copy's size the text is appended (the copy created owner-only if
    /// missing); when `from` is 0 and the copy is longer than the day, the copy is replaced whole, by rename; anything else changes nothing, and the next pull asks
    /// again from the copy's size. A copy of a day the Mac no longer lists is deleted. Names that aren't days are never written or deleted.
    public static func apply(_ days: [PeerTranscriptDay], to folder: URL, peer id: String) -> TranscriptFailure? {
        let listed = Set(days.map(\.day))
        let have = held(in: folder)
        for day in days where TranscriptDays.isDay(day.day) {
            guard let text = day.text, let from = day.from else { continue }
            let copy = have[day.day] ?? 0
            let file = folder.appendingPathComponent(day.day + ".md")
            if from == copy {
                if text.isEmpty { continue }
                if let failure = prepare(folder, peer: id) ?? append(Data(text.utf8), to: file) { return failure }
            } else if from == 0, copy > day.size {
                if let failure = prepare(folder, peer: id) { return failure }
                do { try OwnerOnlyFile.replace(file, with: Data(text.utf8)) } catch { return TranscriptFailure("A copy couldn't be replaced") }
            }
        }
        for stale in have.keys where !listed.contains(stale) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(stale + ".md"))
        }
        return nil
    }

    /// Makes the folder (owner-only) with its id file.
    private static func prepare(_ folder: URL, peer id: String) -> TranscriptFailure? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let marker = folder.appendingPathComponent(idFile)
            if (try? String(contentsOf: marker, encoding: .utf8)) != id { try OwnerOnlyFile.replace(marker, with: Data(id.utf8)) }
            return nil
        } catch {
            return TranscriptFailure("A folder for the copies couldn't be made")
        }
    }

    private static func append(_ data: Data, to file: URL) -> TranscriptFailure? {
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return TranscriptFailure("A copy couldn't be opened (errno \(errno))") }
        defer { close(descriptor) }
        var offset = 0
        return data.withUnsafeBytes { bytes -> TranscriptFailure? in
            while offset < bytes.count {
                let count = write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                if count > 0 {
                    offset += count
                } else if count < 0, errno == EINTR {
                    continue
                } else {
                    return TranscriptFailure("A copy couldn't be written (errno \(errno))")
                }
            }
            return nil
        }
    }
}

/// What every Claude pane on a Mac is told of the transcripts: where they are, and where each paired Mac's copies are.
public enum TranscriptNote {
    public static func instructions(folder: String) -> String {
        "Listening's transcripts are in \(folder). `<yyyy-MM-dd>.md` there is what this Mac heard that day. Each paired Mac's days are copied into a folder named for that Mac, "
            + "with the same file names, about a minute behind while both Macs are awake, so a call held on another Mac is in that Mac's folder. "
            + "Each line is `HH:mm:ss [source] text`: `mic` is the user's microphone, `system` is the Mac's own audio (the other side of a call), `varnick` is what Varnick said. "
            + "Times are in the time zone of the Mac that heard them."
    }
}
