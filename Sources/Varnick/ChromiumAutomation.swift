import Foundation

/// The engine's Playwright commands run in-process on its persistent profile context (`zebkit_automation_call` with no view and no port), which is how
/// `ChromiumLogins` and `ChromiumSessionLogins` read and write cookies without serving CDP (ADR 0048, "Route: in-process").
@MainActor
enum ChromiumAutomation {
    /// The reply of one `zebkit_automation_call`, kept until the engine calls back (once).
    private final class Reply {
        let done: @MainActor (_ json: String?, _ error: String?) -> Void
        init(_ done: @escaping @MainActor (String?, String?) -> Void) { self.done = done }
    }

    /// Runs Playwright's command `method` in the engine on no view (the engine's persistent profile context) once the pump under way has returned; the
    /// engine calls `done` from a later pump, on the main thread.
    static func call(_ kit: Zebkit, _ method: String, _ params: String, _ done: @escaping @MainActor (String?, String?) -> Void) {
        let reply = Unmanaged.passRetained(Reply(done)).toOpaque()
        ChromiumPump.shared.afterPump {
            kit.automationCall(nil, method, params, { _, json, error, data in
                let reply = Unmanaged<Reply>.fromOpaque(data!).takeRetainedValue()
                let result = json.map { String(cString: $0) }, failure = error.map { String(cString: $0) }
                MainActor.assumeIsolated { reply.done(result, failure) }
            }, reply)
        }
    }
}
