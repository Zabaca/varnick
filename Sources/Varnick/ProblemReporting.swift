import AppKit
import VarnickPeer

/// "Report a Problem…" and the crash offer (vn-report; docs/privacy-and-security.md, Reporting a problem or a crash). Both end the same way: the user's browser opens a prefilled
/// new-issue page of Zabaca/varnick (`ProblemReport`), and the user writes the rest and submits on GitHub. Varnick makes no request of its own and sends nothing.
@MainActor
enum ProblemReporting {
    /// This Mac as a report names it: Varnick's version (a copy with no version names its commit), macOS and the model. Nothing else is read.
    static func system() -> ProblemReport.System {
        let info = Bundle.main.infoDictionary
        let stamp = LaunchSnapshot.runningStamp
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return ProblemReport.System(
            version: ProblemReport.versionLine(version: info?["CFBundleShortVersionString"] as? String, build: info?["CFBundleVersion"] as? String,
                                               commit: stamp?.commit, dirty: stamp?.dirty, inBundle: ResourceFolder.current.inBundle),
            macOS: ProblemReport.macOSLine(major: os.majorVersion, minor: os.minorVersion, patch: os.patchVersion),
            model: modelIdentifier())
    }

    /// The Mac's model identifier, "Mac15,14".
    static func modelIdentifier() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 1 else { return "unknown" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: bytes)
    }

    /// The menu item: the bug form, with the three facts filled in.
    static func reportProblem() {
        NSWorkspace.shared.open(ProblemReport.bug(system()).url)
    }

    // MARK: The crash offer

    static var reportsFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
    }

    /// What names the user in a report, for the scrub: the account's names, the Mac's name, and the words of the full name.
    static func userNames() -> [String] {
        var names = [NSUserName(), NSFullUserName()]
        names += NSFullUserName().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count >= 3 }
        if let mac = Host.current().localizedName { names.append(mac) }
        return names.filter { !$0.isEmpty }
    }

    /// At launch, once: the newest crash report of Varnick's own written since the last launch and not offered before (`CrashSummary.unseen`) is read off the main thread,
    /// summarised, and put to the user in full. Nothing is read when the setting is off, and a report is not offered twice whatever the answer: the date offered through is stored
    /// first (a later crash rewrites the report and is offered again). This launch's time is stored either way, so a report from before it is never offered later, by turning the
    /// setting on. Nothing leaves the Mac here; the browser opens only on the button.
    static func offerLastCrash() {
        let settings = Settings.shared
        let lastLaunch = settings.lastLaunchAt
        settings.lastLaunchAt = Date()
        guard settings.offerCrashReports else { return }
        let offeredThrough = settings.crashOfferedThrough
        let folder = reportsFolder
        let names = userNames()
        let home = NSHomeDirectory()
        Task {
            let found = await Task.detached(priority: .utility) { () -> (CrashSummary.Summary?, Date)? in
                let keys: [URLResourceKey] = [.contentModificationDateKey]
                let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
                let files = urls.compactMap { url -> (CrashSummary.Found, URL)? in
                    guard let modified = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate else { return nil }
                    return (CrashSummary.Found(name: url.lastPathComponent, modified: modified), url)
                }
                guard let pick = CrashSummary.unseen(in: files.map(\.0), offeredThrough: offeredThrough, lastLaunch: lastLaunch, now: Date()),
                      let url = files.first(where: { $0.0 == pick })?.1 else { return nil }
                // Past the size a report has (a few hundred KB) is not one of macOS's.
                guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map({ $0 <= 8_000_000 }) ?? false,
                      let data = try? Data(contentsOf: url),
                      let summary = CrashSummary.make(report: data, userNames: names, home: home) else { return (nil, pick.modified) }
                return (summary, pick.modified)
            }.value
            guard let (summary, modified) = found else { return }
            settings.crashOfferedThrough = modified
            guard let summary else { return }
            present(ProblemReport.crash(summary), settings: settings)
        }
    }

    /// The offer: the whole text that would be filled in, in a box the user can read, and two answers. The check box turns the setting off.
    private static func present(_ draft: ProblemReport.Draft, settings: Settings) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Varnick quit unexpectedly last time"
        alert.informativeText = "You can report it as a GitHub issue. This is everything Varnick would put in it: no file paths beyond the app's own, no user name, no project or session names. "
            + "Nothing is sent from here: Open Issue opens a GitHub page in your browser with this filled in, and you can change it or close it before you submit."
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 190))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = false
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.string = draft.preview
        text.autoresizingMask = [.width]
        text.textContainerInset = NSSize(width: 4, height: 4)
        scroll.documentView = text
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Open Issue")
        alert.addButton(withTitle: "Not Now").keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't offer to report crashes"
        let answer = alert.runModal()
        if alert.suppressionButton?.state == .on { settings.offerCrashReports = false }
        if answer == .alertFirstButtonReturn { NSWorkspace.shared.open(draft.url) }
    }
}
