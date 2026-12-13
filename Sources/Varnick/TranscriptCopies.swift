import Foundation
import VarnickPeer

/// Listening's transcripts from the paired Macs (option 01 of `transcripts-stay-on-one-mac`): once a minute, from the history loop, each Mac that can be asked is
/// sent the bytes held of each of its days and answers with the lines after them, which go into a folder for that Mac inside this Mac's transcripts folder
/// (`TranscriptFolders`). The bytes held are the size of each copy on disk: no saved state. A copy mirrors its source, and a Mac removed here, found to have
/// removed this one, or a headless host has its folder deleted. Never run by `--sync`, which must not write into Application Support.
@MainActor
enum TranscriptCopies {
    private static let timeout: TimeInterval = 15
    /// Each Mac's run of failed copies, logged when it begins and when a copy succeeds again (`FailureRuns`), not every minute.
    private static var failures = FailureRuns()

    static func pull() async {
        let manager = PeerManager.shared
        // A Mac that removed this one is read no more, and a headless host has no transcripts to give; a Mac on another protocol keeps its copies and is not asked.
        let paired = manager.peers.filter { manager.status[$0.id] != .removedThisMac && $0.info?.headless != true }
        let asked = paired.filter {
            if case .mismatch = manager.status[$0.id] { return false }
            return true
        }
        let named = paired.map { (id: $0.id, name: $0.name) }
        failures.keep { key in asked.contains { $0.id == key } }
        let (folders, held) = await Task.detached(priority: .utility) { () -> ([String: URL], [String: [String: Int64]]) in
            let folders = TranscriptFolders.reconcile(Transcript.directory, peers: named)
            return (folders, folders.mapValues(TranscriptFolders.held(in:)))
        }.value
        await withTaskGroup(of: (Peer, Result<PeerReply, PeerManager.Refusal>).self) { group in
            for peer in asked {
                var request = PeerRequest(.transcripts)
                request.by = PeerIdentity.id
                request.held = held[peer.id]
                group.addTask { (peer, await PeerManager.shared.send(request, to: peer.id, timeout: timeout)) }
            }
            for await (peer, result) in group {
                switch result {
                case .failure(let refusal):
                    note(refusal.message == "Unknown request" ? "its build doesn't copy transcripts yet (Unknown request)" : refusal.message, for: peer)
                case .success(let reply):
                    guard let days = reply.days, let folder = folders[peer.id] else {
                        note("it sent no list of days", for: peer)
                        continue
                    }
                    let failure = await Task.detached(priority: .utility) { TranscriptFolders.apply(days, to: folder, peer: peer.id) }.value
                    note(failure?.message, for: peer)
                }
            }
        }
    }

    /// Logs a failure (never any transcript text) when a run of them begins for the Mac; a good pull ends the run with its count.
    private static func note(_ failure: String?, for peer: Peer) {
        guard let failure else {
            if let run = failures.succeeded(peer.id) {
                NSLog("Varnick: copied " + FailureRuns.endLine("\(peer.name)'s transcripts", count: run.count, message: run.message))
            }
            return
        }
        if failures.failed(peer.id, failure) {
            NSLog("Varnick: couldn't copy \(peer.name)'s transcripts: \(failure) (not logged again until a copy succeeds)")
        }
    }
}
