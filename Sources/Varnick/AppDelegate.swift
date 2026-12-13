import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    var model: LauncherModel!

    /// A banner's click that came before the model existed (`openBannerPane`): the pane it named, or nil; handled at the end of the launch.
    var pendingBannerPane: UUID??

    /// Hey Varnick: answers spoken requests heard by Listening.
    var spoken: SpokenRequests?

    var hotKey: HotKey?

    var listenHotKey: HotKey?

    var voiceHotKey: HotKey?

    var recordHotKey: HotKey?

    /// ⌃⌥1 to ⌃⌥9, one for each Space while two or more exist (`registerSpaceHotKeys`).
    var spaceHotKeys: [HotKey] = []

    static let toggleHotKeyID: UInt32 = 1

    static let listenHotKeyID: UInt32 = 3

    static let voiceHotKeyID: UInt32 = 4

    static let recordHotKeyID: UInt32 = 5

    /// The Space keys' ids come after the four in use: this and the digit.
    static let spaceHotKeyBase: UInt32 = 5

    var statusItem: NSStatusItem!

    var listenItem: NSMenuItem!

    var recordItem: NSMenuItem!

    var voiceItem: NSMenuItem!

    /// What the menu bar icon is drawn from (`showIcon`): Listening running, the screen recorded, voice mode's look, and the pulse while Varnick works in voice mode.
    var listeningNow = false

    var recordingNow = false

    var voiceLook = SpokenRequests.ModeLook.off

    var pulse: Timer?

    var pulseDimmed = false

    static let pulseEvery: TimeInterval = 0.5

    /// The reading of whether a call holds the microphone, started as the menu opens (`menuNeedsUpdate`).
    var callRead: Task<Void, Never>?

    var showItem: NSMenuItem!

    var restartItem: NSMenuItem!

    var updatesItem: NSMenuItem!

    /// The menu's top line while an update is to be told of, and the line under it (`showUpdateLine`; `UpdateReminder`).
    var updateLineItem: NSMenuItem!

    var updateLineSeparator: NSMenuItem!

    /// The standing notices the icon's dot also follows (`showDot`).
    var standingNotices: [SessionNotifier.Notice] = []

    /// The menu bar icon's dot while a notice stands (`SessionNotifier`), and the menu's items for them, found by this tag.
    let noticeDot = NoticeDot()

    static let noticeItemTag = 9001

    /// The menu's Spaces and its New Space item, rebuilt as the menu opens (`showSpaceItems`).
    static let spaceItemTag = 9002

    var sizeSub: AnyCancellable?

    var settingsSubs: [AnyCancellable] = []

    let embedder = Embedder()

    let localReranker = LocalReranker()

    let textGenerator = TextGenerator()

    let embeddingServer = ModelServerState.forEmbeddings()

    let textGenerationServer = ModelServerState.forTextGeneration()

    let claudeCode = ClaudeCodeState()

    var syncing = false

    var syncAgain = false

    var copying = false

    static var databasePath: String { DatabaseLocation.path(supportFolder: SupportFolder.url) }

    /// Set by an answer that quits (Restart Varnick on the update's question, Keep Running or End Sessions on the Quit card), so the quit that follows
    /// goes through as answered.
    var quitAnswer: SelfUpdate.QuitAnswer?

    /// The quit going through follows End Sessions: `applicationWillTerminate` ends every session that counts. No other quit sets it.
    var endsSessionsAtQuit = false

    /// Whether a window of Varnick's had the keyboard when a quit's card came up, while the card shows, and which: where an answer of no puts it back.
    var beforeQuestion: Bool?

    var cardCameFrom: TabSurface?

    /// A card is being closed with Varnick left to its caller (`swapCards`): another card takes its place, or the Quit card goes because the keyboard left
    /// (`windowDidResignKey`). The card's no then does nothing to the windows.
    var swappingCards = false

    /// The launcher's overlay (`LauncherModel.openSearchOverlay`): made once and kept; it is up exactly while `model.overlaySurface` is set.
    var overlay: SearchOverlayWindow?
}
