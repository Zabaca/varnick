import Foundation

/// When a repeated failure is logged: once as a run of failures begins, and once when it ends with how many tries failed, so a paired Mac that is
/// asleep or away for days writes two lines rather than one a minute (it wrote 127k of the log's 232k lines). Keyed by what failed (a Mac and a request).
public struct FailureRuns: Sendable {
    private var runs: [String: (message: String, count: Int)] = [:]

    public init() {}

    /// Counts a failure; true when it begins a run, the one to log.
    public mutating func failed(_ key: String, _ message: String) -> Bool {
        if runs[key] != nil {
            runs[key]?.count += 1
            runs[key]?.message = message
            return false
        }
        runs[key] = (message, 1)
        return true
    }

    /// Ends the key's run on a success: how many tries failed and the last failure, nil when none was held.
    public mutating func succeeded(_ key: String) -> (count: Int, message: String)? {
        runs.removeValue(forKey: key).map { (count: $0.count, message: $0.message) }
    }

    /// Drops the runs of keys no longer asked (a Mac removed here), so none is held for ever.
    public mutating func keep(where included: (String) -> Bool) {
        runs = runs.filter { included($0.key) }
    }

    /// The line for the end of a run: "<what> again, after <n> failed tries (<last failure>)".
    public static func endLine(_ what: String, count: Int, message: String) -> String {
        "\(what) again, after \(count) failed \(count == 1 ? "try" : "tries") (\(message))"
    }
}
