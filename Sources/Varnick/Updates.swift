import AppKit
import Foundation
import ObjectiveC
import VarnickPeer

// The installed app updates itself with Sparkle 2 (ADR 0052). Sparkle is not linked: the app carries `Sparkle.framework` in Contents/Frameworks, as it
// carries Zebkit.framework, and loads it here at run time, only when it runs from a bundle and holds a real public key. A checkout (`make build`,
// `make run`) has no framework, loads none and makes no feed request. The rules that need no Sparkle are in VarnickPeer's `SelfUpdate`
// (`make check-update`); this file is only the bridge to the framework's own classes and the one place Varnick's own question is asked.

/// Sparkle's `SPUStandardUpdaterController` and its delegate, reached by name. Sparkle reads the delegate with `respondsToSelector`, so no
/// protocol is adopted, and every selector is spelled out in `@objc`.
@MainActor
final class Updates: NSObject {
    static let shared = Updates()

    /// Set once the updater is running, nil in a checkout and in a build without the release's public key.
    private var controller: NSObject?
    private let delegate = SparkleDelegate()
    private let userDriverDelegate = SparkleUserDriverDelegate()
    /// Why the updater isn't running here, for Settings; nil while it is.
    private(set) var unavailableNote: String?
    /// An update has been downloaded and the installer is about to end Varnick (`updater:willInstallUpdate:`), until it aborts. While it holds, the
    /// quit Sparkle's installer asks for is answered by Varnick's Restart question (`quitNeedsQuestion`).
    fileprivate(set) var updateWaiting = false
    /// What Varnick shows of an update it has not put in front of the person: the icon's mark and the menu's top line (`UpdateReminder`). The app sets `onReminderChange`
    /// to redraw them.
    fileprivate(set) var reminder = UpdateReminder() {
        didSet { if reminder != oldValue { onReminderChange?() } }
    }
    var onReminderChange: (() -> Void)?
    /// Whether the person is in Varnick now (its panel is the key window of the active app), set by the app: a scheduled check that finds an update then lets Sparkle
    /// show the offer at once, and otherwise leaves it to the reminder.
    var personIsInVarnick: () -> Bool = { false }

    var isRunning: Bool { controller != nil }

    private var frameworkFolder: URL { ResourceFolder.current.frameworks.appendingPathComponent("Sparkle.framework", isDirectory: true) }

    private var updater: NSObject? { controller?.value(forKey: "updater") as? NSObject }

    /// Sparkle's own "check automatically" setting, which it asks the user about at the second launch.
    var automaticChecks: Bool {
        get { (updater?.value(forKey: "automaticallyChecksForUpdates") as? Bool) ?? false }
        set { updater?.setValue(newValue, forKey: "automaticallyChecksForUpdates") }
    }

    // MARK: Starting

    /// Loads Sparkle and starts it, once, at launch. Nothing is loaded outside a bundle, or without a usable public key in this app's Info.plist (the
    /// updater would refuse every update). A check build carries the real key, so it starts only when a test feed is set in the `sparkleTestFeed` default,
    /// and then reads only that: opened by accident it asks no real feed anything.
    func start() {
        guard controller == nil else { return }
        guard ResourceFolder.current.inBundle else { return }
        let checkBuild = (Bundle.main.object(forInfoDictionaryKey: "VarnickCheckBuild") as? Bool) == true
        guard SelfUpdate.mayStartUpdater(checkBuild: checkBuild, testFeed: SelfUpdate.testFeed(UserDefaults.standard.string(forKey: "sparkleTestFeed"))) else {
            unavailableNote = "This is a check build, which doesn't look for updates."
            NSLog("Varnick: updates are off: a check build with no test feed")
            return
        }
        if let problem = SelfUpdate.keyProblem(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String) {
            unavailableNote = "This copy was built without the key that checks updates, so it doesn't look for them."
            NSLog("Varnick: updates are off: \(problem)")
            return
        }
        guard let bundle = Bundle(url: frameworkFolder) else {
            unavailableNote = "This copy has no updater, so it doesn't look for updates."
            NSLog("Varnick: updates are off: no Sparkle.framework in Contents/Frameworks")
            return
        }
        do { try bundle.loadAndReturnError() } catch {
            unavailableNote = "This copy's updater didn't load, so it doesn't look for updates."
            NSLog("Varnick: updates are off: Sparkle didn't load: \(error.localizedDescription)")
            return
        }
        guard let controllerClass = NSClassFromString("SPUStandardUpdaterController") as? NSObject.Type,
              let allocated = (controllerClass as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
        else {
            unavailableNote = "This copy's updater didn't start, so it doesn't look for updates."
            NSLog("Varnick: updates are off: Sparkle has no SPUStandardUpdaterController")
            return
        }
        let initializer = NSSelectorFromString("initWithStartingUpdater:updaterDelegate:userDriverDelegate:")
        guard controllerClass.instancesRespond(to: initializer) else {
            unavailableNote = "This copy's updater didn't start, so it doesn't look for updates."
            NSLog("Varnick: updates are off: this Sparkle has no \(NSStringFromSelector(initializer))")
            return
        }
        typealias Initialize = @convention(c) (AnyObject, Selector, Bool, AnyObject?, AnyObject?) -> Unmanaged<AnyObject>?
        let initialize = unsafeBitCast(class_getMethodImplementation(controllerClass, initializer), to: Initialize.self)
        // Sparkle reads these two by selector; declaring the protocols too costs nothing, and covers a check by conformance.
        if let proto = objc_getProtocol("SPUStandardUserDriverDelegate") { class_addProtocol(SparkleUserDriverDelegate.self, proto) }
        if let proto = objc_getProtocol("SUVersionDisplay") { class_addProtocol(SparkleVersionDisplay.self, proto) }
        guard let made = initialize(allocated, initializer, true, delegate, userDriverDelegate)?.takeRetainedValue() as? NSObject else {
            unavailableNote = "This copy's updater didn't start, so it doesn't look for updates."
            NSLog("Varnick: updates are off: Sparkle's controller wasn't made")
            return
        }
        controller = made
    }

    /// Check for Updates…: Sparkle's standard window, or the one already showing (a download under way, or an update ready to install, which asks the
    /// Restart question again).
    func checkNow() {
        guard controller != nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        _ = controller?.perform(NSSelectorFromString("checkForUpdates:"), with: nil)
    }

    // MARK: The quit the installer asks for

    /// 'why?', the quit event's reason parameter (`kAEQuitReason`), present when the system logs out, restarts or shuts down.
    private static let quitReasonKey = AEKeyword(0x7768_793F)

    /// Whether the quit being handled (`applicationShouldTerminate`) is Sparkle's installer asking Varnick to end for an update, which Varnick answers
    /// with its Restart question; the decision itself is `SelfUpdate.asksRestartQuestion`.
    func quitNeedsQuestion() -> Bool {
        guard controller != nil, updateWaiting else { return false }
        var quit = SelfUpdate.Quit(isAppleEvent: false)
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == AEEventClass(kCoreEventClass), event.eventID == AEEventID(kAEQuitApplication) {
            quit.isAppleEvent = true
            quit.reason = event.paramDescriptor(forKeyword: Self.quitReasonKey)?.enumCodeValue
            if let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value, pid > 0 {
                quit.senderBundlePath = NSRunningApplication(processIdentifier: pid)?.bundleURL?.resolvingSymlinksInPath().path
            }
        }
        return SelfUpdate.asksRestartQuestion(updateWaiting: updateWaiting, quit: quit, updaterFolder: frameworkFolder.resolvingSymlinksInPath().path)
    }
}

/// What Sparkle's standard window asks of its own delegate (`SPUStandardUserDriverDelegate`): which object writes the versions it shows, and the gentle
/// scheduled reminders. Sparkle reads each selector with `respondsToSelector`, so a wrong name is a silent no-op and a wrong type a crash: every name and its
/// type encoding is in `scripts/check-sparkle-delegate.sh`, which reads them from the pinned framework (`make check-sparkle-delegate`).
private final class SparkleUserDriverDelegate: NSObject {
    private let display = SparkleVersionDisplay()

    @objc(standardUserDriverRequestsVersionDisplayer)
    func versionDisplayer() -> AnyObject? { display }

    /// Declares the gentle reminders below. Without it Sparkle logs that a background app may show a scheduled update where the person does not notice it,
    /// and over the app they are in at launch.
    @objc(supportsGentleScheduledUpdateReminders)
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// A scheduled check found an update: Sparkle shows the offer at once only when the person is in Varnick; anywhere else it is Varnick's reminder
    /// (`UpdateReminder.whoShowsScheduled`), whatever `immediateFocus` (a recent launch) says. Not asked for a check the person started.
    @objc(standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:)
    func shouldHandleShowingScheduledUpdate(_ update: AnyObject, andInImmediateFocus immediateFocus: Bool) -> Bool {
        MainActor.assumeIsolated { UpdateReminder.whoShowsScheduled(personInVarnick: Updates.shared.personIsInVarnick()) == .sparkle }
    }

    /// An update is about to be shown, by Sparkle (`handleShowingUpdate`) or left to Varnick: the one left to Varnick becomes the reminder.
    @objc(standardUserDriverWillHandleShowingUpdate:forUpdate:state:)
    func willHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: AnyObject, state: AnyObject) {
        let item = update as? NSObject
        // Unreadable counts as scheduled: a reminder that shows is better than an update nobody shows (a user's check is always shown by Sparkle).
        let userInitiated = ((state as? NSObject)?.value(forKey: "userInitiated") as? Bool) ?? false
        let short = (item?.value(forKey: "displayVersionString") as? String) ?? ""
        let build = (item?.value(forKey: "versionString") as? String) ?? ""
        let info = Bundle.main.infoDictionary
        let version = SelfUpdate.offerVersions(updateShort: short, updateBuild: build,
                                               currentShort: (info?["CFBundleShortVersionString"] as? String) ?? "",
                                               currentBuild: (info?["CFBundleVersion"] as? String) ?? "").update
        MainActor.assumeIsolated {
            Updates.shared.reminder.willShow(handledBySparkle: handleShowingUpdate, userInitiated: userInitiated, version: version)
        }
    }

    /// The person brought the offer in front, or chose Install, Skip or Remind Me Later.
    @objc(standardUserDriverDidReceiveUserAttentionForUpdate:)
    func didReceiveUserAttention(forUpdate update: AnyObject) {
        MainActor.assumeIsolated { Updates.shared.reminder.receivedAttention() }
    }

    /// The update session is over: skipped, put off or failed.
    @objc(standardUserDriverWillFinishUpdateSession)
    func willFinishUpdateSession() {
        MainActor.assumeIsolated { Updates.shared.reminder.sessionFinished() }
    }
}

/// Writes the versions of Sparkle's offer (`SUVersionDisplay`): two builds made on one day carry the same short version, so the offer would read
/// "2026.12.2 is now available, you have 2026.12.2"; `SelfUpdate.offerVersions` adds the build number to both when that happens. Anything Sparkle
/// doesn't give as a string leaves its own version as it was.
private final class SparkleVersionDisplay: NSObject {
    @objc(formatUpdateDisplayVersionFromUpdate:andBundleDisplayVersion:withBundleVersion:)
    func formatUpdateDisplayVersion(from update: AnyObject, andBundleDisplayVersion bundleDisplayVersion: AutoreleasingUnsafeMutablePointer<NSString>,
                                    withBundleVersion bundleVersion: NSString) -> NSString {
        let item = update as? NSObject
        let updateShort = (item?.value(forKey: "displayVersionString") as? String) ?? ""
        guard let updateBuild = item?.value(forKey: "versionString") as? String, !updateShort.isEmpty else { return updateShort as NSString }
        let shown = SelfUpdate.offerVersions(updateShort: updateShort, updateBuild: updateBuild,
                                             currentShort: bundleDisplayVersion.pointee as String, currentBuild: bundleVersion as String)
        bundleDisplayVersion.pointee = shown.current as NSString
        return shown.update as NSString
    }
}

/// What Sparkle asks of its delegate. Every method is optional on Sparkle's side and called on the main thread.
private final class SparkleDelegate: NSObject {
    /// A feed for a hand test, written to this default from a terminal (`defaults write <bundle id> sparkleTestFeed <address>`); `SelfUpdate.testFeed`
    /// says which addresses are taken. Every update from it still needs the release key's signature. nil is Info.plist's own `SUFeedURL`.
    @objc(feedURLStringForUpdater:)
    func feedURLString(for updater: AnyObject) -> String? {
        guard let feed = SelfUpdate.testFeed(UserDefaults.standard.string(forKey: "sparkleTestFeed")) else {
            // A check build never gets here without one (`Updates.start`); this is a published build's own feed.
            return nil
        }
        NSLog("Varnick: the update check reads the test feed in the sparkleTestFeed default, not the release's")
        return feed.absoluteString
    }

    /// The installer is about to end Varnick, after the user chose Install and Relaunch.
    @objc(updater:willInstallUpdate:)
    func updater(_ updater: AnyObject, willInstall item: AnyObject) {
        MainActor.assumeIsolated {
            Updates.shared.updateWaiting = true
            Updates.shared.reminder.willInstall()
        }
    }

    /// The update couldn't go on (the download failed, or the installer did): nothing is waiting.
    @objc(updater:didAbortWithError:)
    func updater(_ updater: AnyObject, didAbortWithError error: NSError) {
        MainActor.assumeIsolated {
            Updates.shared.updateWaiting = false
            Updates.shared.reminder.aborted()
        }
        NSLog("Varnick: update stopped: \(error.localizedDescription)")
    }
}
