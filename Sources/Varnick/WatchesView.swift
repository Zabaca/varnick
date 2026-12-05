import SwiftUI
import VarnickPeer

/// Settings › Automations › Watches (slice f of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens`; ADR 0054): the watches sessions asked Varnick to keep on this
/// Mac, each with its session, state and what it holds, and a Stop. A watch is made by a session (`watch_start`), never here; the user can end any of them.
struct WatchesSettingsSection: View {
    @ObservedObject private var manager = WatchManager.shared
    @ObservedObject private var settings = Settings.shared
    /// The watch whose Stop was pressed once: the row asks, and a second press does it.
    @State private var confirming: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Watches")
            Text("A session can ask Varnick to keep a command running, or to run it every so often, and to bring each line it prints back to that session as an event; it goes on through a Varnick restart. The command runs as you, unattended: Stop ends it and drops what it holds. Privacy and security (Watches run commands and bring in text from outside) has the rest.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 8)
            if let problem = manager.problem {
                Text(problem).font(.system(size: 11.5)).foregroundStyle(.orange).padding(.horizontal, 14).padding(.bottom, 8)
            }
            if let error = manager.writeError {
                Text(error).font(.system(size: 11.5)).foregroundStyle(.orange).padding(.horizontal, 14).padding(.bottom, 8)
            }
            // The one place a watch starts something with nobody there (ADR 0054): a run of an automation, for events held while its session is gone.
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Watches may start an automation").font(.system(size: 13, weight: .medium))
                    Text("Off, a watch whose session is gone only holds its events. On, it starts the automation it names, once a minute at most, with the events in a file the run reads as data; never an automation that skips permission checks. Privacy and security (Watches run commands and bring in text from outside) has the rest.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Toggle("", isOn: $settings.watchesStartAutomations).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            if manager.watches.isEmpty {
                Text("No watches.").font(.system(size: 11.5)).foregroundStyle(.tertiary).padding(.horizontal, 14).padding(.vertical, 8)
            }
            ForEach(manager.watches) { watch in
                row(watch)
            }
        }
    }

    private func row(_ watch: Watch) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(watch.label) \(watch.name)").font(.system(size: 13, weight: .medium))
                    Text(summary(watch)).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Text(status(watch)).font(.system(size: 11.5)).foregroundStyle(watch.goneSince == nil ? Color.secondary.opacity(0.7) : Color.orange)
                    if let error = watch.lastError {
                        Text(error).font(.system(size: 11.5)).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 12)
                Button("Stop") { confirming = watch.id }
            }
            if confirming == watch.id {
                HStack(spacing: 8) {
                    let held = WatchFolder(watch: watch.id).heldLines()
                    Text("Stop \"\(watch.name)\"" + (held > 0 ? " and drop its \(held) held line\(held == 1 ? "" : "s")?" : "?"))
                        .font(.system(size: 11.5)).foregroundStyle(.orange)
                    Spacer(minLength: 8)
                    Button("Keep") { confirming = nil }
                    Button("Stop") {
                        confirming = nil
                        manager.remove(watch.id)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    /// "Poll every 180 s · ~/Projects/x · stops after the first event": what it runs, where and until when. The command is a session's, shown here to the user whose Mac it runs on.
    private func summary(_ watch: Watch) -> String {
        var parts = [watch.kind == .stream ? "Stream" : "Poll every \(watch.every ?? WatchLimits.defaultPoll) s", (watch.folder as NSString).abbreviatingWithTildeInPath]
        switch watch.stop {
        case .afterFirst: parts.append("stops after the first event")
        case .never: parts.append("until stopped")
        case .at(let date): parts.append("stops " + date.formatted(date: .abbreviated, time: .shortened))
        }
        if case .automation = watch.whenGone { parts.append("starts an automation when its session is gone") }
        return parts.joined(separator: " · ") + "\n" + watch.command.split(separator: "\n").first.map { String($0.prefix(160)) }.map { "$ " + $0 }.orEmpty
    }

    private func status(_ watch: Watch) -> String {
        var parts: [String] = []
        if watch.isEnded {
            parts.append("Stopped: \(watch.endedWhy ?? "ended")")
        } else if watch.goneSince != nil {
            parts.append("Its session is gone, so its lines are held")
        } else {
            parts.append("For \"\(watch.sessionTitle.isEmpty ? watch.project : watch.sessionTitle)\"")
        }
        let held = WatchFolder(watch: watch.id).heldLines()
        if held > 0 { parts.append("\(held) held") }
        parts.append(watch.lastEvent.map { "Last event " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "No event yet")
        if watch.dropped > 0 { parts.append("\(watch.dropped) lost to the limit") }
        return parts.joined(separator: " · ")
    }
}

private extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}
