import AppKit
import SwiftUI
import UserNotifications
import VarnickPeer

/// The macOS banners of notices (option 03 of `sessions-finish-unnoticed`; where-it-breaks, Notices and banners). Only the installed Varnick.app talks to the notification
/// center: a checkout's bare executable raises an Objective-C exception at its first use, which would end Varnick, so nothing here touches it unless `available`.
/// What a banner says and when one is posted are `NoticeBanner`'s (`make check-banners`).
@MainActor
final class NoticeBanners: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeBanners()

    /// Whether this process may use the notification center at all: it runs from an app bundle (its executable in one, and the main bundle itself a `.app`).
    static var available: Bool { ResourceFolder.current.inBundle && Bundle.main.bundleURL.pathExtension == "app" }

    /// A click on a banner: the pane to show (`AppDelegate.openBannerPane`), nil when the banner carried none.
    var onClick: ((UUID?) -> Void)?
    private var asking = false

    private var center: UNUserNotificationCenter? { Self.available ? UNUserNotificationCenter.current() : nil }

    /// Becomes the delegate before the app finishes launching, so a click that launched Varnick is received, and withdraws what the last run left (what those
    /// banners said is no longer known to hold). Asks for nothing: the permission is asked at the first banner (`post`), never here.
    func start() {
        guard let center else { return }
        center.delegate = self
        center.removeAllDeliveredNotifications()
    }

    /// The system's answer now, nil outside an installed app.
    func permission() async -> NoticeBanner.Permission? {
        guard let center else { return nil }
        return Self.permission(of: await center.notificationSettings().authorizationStatus)
    }

    private static func permission(of status: UNAuthorizationStatus) -> NoticeBanner.Permission {
        switch status {
        case .notDetermined: .notAsked
        case .authorized, .provisional: .allowed
        default: .off
        }
    }

    /// Posts the banner of a notice just raised, asking macOS first when it has not been asked. A newer banner for a pane replaces its older one (the identifier and the thread are the pane's id).
    /// `stillStands` is asked again after the system answers, since the notice may be gone by then. No sound: Varnick's own sound has played for the notice, and the system's Focus
    /// modes decide whether the banner shows.
    func post(_ content: NoticeBanner.Content, pane: UUID, paneShown: Bool, quiet: Bool, stillStands: @escaping () -> Bool) {
        guard let center else { return }
        let switchOn = Settings.shared.notifyBanners
        Task {
            let permission = Self.permission(of: await center.notificationSettings().authorizationStatus)
            switch NoticeBanner.step(inBundle: true, switchOn: switchOn, permission: permission, paneShown: paneShown, quiet: quiet) {
            case .none: return
            case .post: break
            case .askThenPost:
                // One question at a time: a second notice while the first waits on the user's answer asks nothing and posts nothing.
                guard !asking else { return }
                asking = true
                let granted = (try? await center.requestAuthorization(options: [.alert])) ?? false
                asking = false
                guard granted else { return }
            }
            guard stillStands() else { return }
            let banner = UNMutableNotificationContent()
            banner.title = content.title
            banner.body = content.body
            banner.threadIdentifier = content.thread
            banner.userInfo = NoticeBanner.userInfo(pane: pane)
            do { try await center.add(UNNotificationRequest(identifier: content.thread, content: banner, trigger: nil)) } catch {
                NSLog("Varnick: a banner wasn't posted: \(error.localizedDescription)")
            }
        }
    }

    /// Takes a pane's banner out of Notification Center, as its notice goes (the turn moved on, the pane came on screen or closed, the category was switched off).
    func withdraw(_ panes: [UUID]) {
        guard let center, !panes.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: panes.map { $0.uuidString.lowercased() })
    }

    /// Switching the banners off takes down the ones standing.
    func withdrawAll() { center?.removeAllDeliveredNotifications() }

    // MARK: The delegate

    /// While Varnick is the front app, macOS posts nothing unless asked: a notice for a pane that is not the one shown still gets its banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let pane = NoticeBanner.pane(inUserInfo: response.notification.request.content.userInfo)
        await MainActor.run { onClick?(pane) }
    }

    /// System Settings' Notifications pane, on Varnick's own entry when macOS knows it.
    static func openSystemSettings() {
        let entry = Bundle.main.bundleIdentifier.map { "?id=\($0)" } ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension\(entry)") { NSWorkspace.shared.open(url) }
    }
}

/// Settings › Notifications' banners row: the switch, and the system's answer beside it (allowed, asked at the first banner, or off in System Settings with a way there).
struct NoticeBannersRow: View {
    @ObservedObject var settings: Settings
    @State private var permission: NoticeBanner.Permission?

    var body: some View {
        SettingRow(title: "Show banners",
                   detail: NoticeBanners.available
                   ? "Also posts a macOS banner for a session out of sight, naming it and what it needs; clicking it opens the pane. The banner holds the session's title and that one line, never the conversation, but macOS keeps it in Notification Center and shows it wherever the screen is seen, on the lock screen if you allow that. Focus modes and System Settings decide whether it shows; details in docs/privacy-and-security.md, Banners."
                   : "Needs the installed Varnick app: a copy run from a checkout never asks macOS for banners, and keeps the menu bar mark and the sound.") {
            if NoticeBanners.available {
                switch permission {
                case .allowed: Text("Allowed in macOS").font(.system(size: 12)).foregroundStyle(.secondary)
                case .off:
                    Text("Off in System Settings").font(.system(size: 12)).foregroundStyle(.orange)
                    Button("Open System Settings") { NoticeBanners.openSystemSettings() }
                case .notAsked: Text("macOS asks at the first banner").font(.system(size: 12)).foregroundStyle(.secondary)
                case nil: EmptyView()
                }
            }
            Toggle("", isOn: $settings.notifyBanners).labelsHidden().toggleStyle(.switch).controlSize(.small)
                .disabled(!NoticeBanners.available)
        }
        .task { permission = await NoticeBanners.shared.permission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { permission = await NoticeBanners.shared.permission() }
        }
    }
}
