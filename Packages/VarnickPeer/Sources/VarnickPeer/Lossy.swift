import Foundation

/// Decodes one element of a saved list, or nothing, so one bad entry doesn't take the rest.
public struct Lossy<Element: Decodable>: Decodable {
    public var value: Element?
    /// Why the element didn't decode (`SkippedEntry.why`), when it didn't.
    public var failure: String?
    public init(from decoder: Decoder) throws {
        do { value = try Element(from: decoder) } catch { failure = SkippedEntry.why(error, within: decoder.codingPath.count) }
    }
}

/// An entry of a saved list left out because it didn't decode: the list's key, its place in the list (none when the key's value was no
/// list at all) and why. It names no value, so it can be logged.
public struct SkippedEntry: Equatable, CustomStringConvertible {
    public var key: String
    public var index: Int?
    public var why: String

    public init(key: String, index: Int?, why: String) {
        self.key = key
        self.index = index
        self.why = why
    }

    public var description: String { "\(key)\(index.map { "[\($0)]" } ?? ""): \(why)" }

    /// A decoding error as what and where, without the value (`DecodingError`'s own description can quote the data); the place leaves out
    /// the first `within` keys, the entry's own.
    public static func why(_ error: Error, within: Int = 0) -> String {
        func place(_ path: [CodingKey]) -> String {
            let inside = path.dropFirst(within)
            return inside.isEmpty ? "" : " at " + inside.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        }
        switch error as? DecodingError {
        case .keyNotFound(let key, let context)?: return "no \(key.stringValue)\(place(context.codingPath))"
        case .valueNotFound(_, let context)?: return "a null\(place(context.codingPath))"
        case .typeMismatch(let type, let context)?: return "not a \(type)\(place(context.codingPath))"
        // Its debug text can quote the value (a date string, say), so only where.
        case .dataCorrupted(let context)?: return "an unreadable value\(place(context.codingPath))"
        default: return String(describing: type(of: error))
        }
    }
}

extension KeyedDecodingContainer {
    /// The list under `key`, each element decoded on its own: one that fails is left out and added to `skipped`, and the rest are kept. No
    /// key, or null, is nil; a value that is no list is nil and added to `skipped` too.
    public func decodeEach<Element: Decodable>(_ type: Element.Type, forKey key: Key, skipped: inout [SkippedEntry]) -> [Element]? {
        do {
            guard let entries = try decodeIfPresent([Lossy<Element>].self, forKey: key) else { return nil }
            for (index, entry) in entries.enumerated() where entry.value == nil {
                skipped.append(SkippedEntry(key: key.stringValue, index: index, why: entry.failure ?? "unreadable"))
            }
            return entries.compactMap(\.value)
        } catch {
            skipped.append(SkippedEntry(key: key.stringValue, index: nil, why: SkippedEntry.why(error)))
            return nil
        }
    }

    /// The value under `key`, or nil when it doesn't decode, which is added to `skipped` (with no place). No key, or null, is nil.
    public func decodeOne<Value: Decodable>(_ type: Value.Type, forKey key: Key, skipped: inout [SkippedEntry]) -> Value? {
        do {
            return try decodeIfPresent(type, forKey: key)
        } catch {
            skipped.append(SkippedEntry(key: key.stringValue, index: nil, why: SkippedEntry.why(error)))
            return nil
        }
    }
}
