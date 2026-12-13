import Carbon
import Combine
import VarnickPeer
import SwiftUI

/// A `!` command; its name is what's typed after `!`. Run by `LauncherModel.runCommand`.
enum LauncherCommand: String, CaseIterable, Identifiable {
    case listen, record, transcript, kanban, resources

    var id: String { rawValue }

    /// Why a session may not run it, nil when it may: listen and record turn on what hears or sees the user's Mac, and resources opens an overlay that takes the keyboard; only the user does these.
    var sessionRefusal: String? {
        switch self {
        case .listen: "it turns on the microphone"
        case .record: "it records the screen"
        case .resources: "it opens an overlay that takes the keyboard"
        case .kanban: "it opens the session board, an overlay that takes the keyboard (board_read reads it)"
        case .transcript: nil
        }
    }

    /// What matches it after `!`: `!tabs` is another name for `!kanban`, so both find the one row.
    var names: [String] {
        switch self {
        case .kanban: [rawValue, "tabs"]
        case .resources: [rawValue, "memory"]
        case .listen, .record, .transcript: [rawValue]
        }
    }

    var symbol: String {
        switch self {
        case .listen: "waveform"
        case .record: "record.circle"
        case .transcript: "text.alignleft"
        case .kanban: "rectangle.split.3x1"
        case .resources: "memorychip"
        }
    }

    /// What ↩ will do, following listening's state.
    @MainActor var title: String {
        switch self {
        case .listen: Listener.shared.state.action
        case .record: ScreenRecorder.shared.rowTitle
        case .transcript: "Show transcript"
        case .kanban: "Show session board"
        case .resources: "Show Resources"
        }
    }

    @MainActor var detail: String {
        switch self {
        case .listen: Listener.shared.state.detail
        case .record: ScreenRecorder.shared.rowDetail
        case .transcript: "Today's transcript in a tab, following new lines"
        case .kanban: "Claude sessions by turn: Running, Stopped, Completed (also !tabs)"
        case .resources: "Memory by tab, pane and helper (also !memory)"
        }
    }

    /// Shown in orange: listening failed, can't run, or may not hear system audio.
    @MainActor var needsAttention: Bool {
        switch self {
        case .listen: Listener.shared.state.needsAttention
        case .record: ScreenRecorder.shared.needsAttention
        case .transcript, .kanban, .resources: false
        }
    }
}
