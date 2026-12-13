import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// The menu bar icon and the states it shows.
extension AppDelegate {
    /// The one place the menu bar icon is drawn from: Listening's state, voice mode's and whether Varnick is busy with a request. Its description and
    /// tooltip name the state. While Varnick works or speaks in voice mode the red pulses, unless Reduce motion is on.
    private func showIcon() {
        let look: FoldMark.MenuLook
        switch voiceLook {
        case .off: look = recordingNow ? .recording : listeningNow ? .listening : .off
        case .waiting: look = .voiceWaiting
        case .busy: look = .voiceBusy(dimmed: pulseDimmed)
        }
        statusItem.button?.image = FoldMark.menuBarImage(look)
        statusItem.button?.toolTip = look == .off ? nil : look.description
        let pulsing = voiceLook == .busy && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if pulsing, pulse == nil {
            // In the common modes, so it goes on while the menu is open.
            let timer = Timer(timeInterval: Self.pulseEvery, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pulseDimmed.toggle()
                    self?.showIcon()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            pulse = timer
        } else if !pulsing, let timer = pulse {
            timer.invalidate()
            pulse = nil
            pulseDimmed = false
        }
    }

    /// Voice mode changed (`SpokenRequests.look`): the icon and the menu item follow.
    func showVoiceMode(_ look: SpokenRequests.ModeLook) {
        voiceLook = look
        showIcon()
        showVoiceItem()
    }

    /// The menu item: Start or End Voice mode with the key's label, disabled with the reason when it can't start.
    func showVoiceItem() {
        let active = spoken?.voiceModeActive ?? false
        let keySuffix = Settings.shared.combo(.toggleVoiceMode).map { " (\($0.label))" } ?? ""
        let why = active ? nil : spoken?.cannotStartVoiceMode
        voiceItem.title = (active ? "End Voice mode" : "Start Voice mode") + keySuffix + (why.map { " (\($0))" } ?? "")
        voiceItem.isEnabled = active || why == nil
    }

    /// The recorder changed: the icon shows it over the listening look (voice mode's red still wins), and the menu item says what a click does, with the
    /// key's label, or why nothing can start.
    func showRecording() {
        let recorder = ScreenRecorder.shared
        recordingNow = recorder.isRecording
        showIcon()
        let keySuffix = Settings.shared.combo(.recordCall).map { " (\($0.label))" } ?? ""
        recordItem.title = recorder.menuAction + keySuffix + (recorder.menuNote.map { " (\($0))" } ?? "")
        recordItem.toolTip = recorder.rowDetail
        recordItem.isEnabled = recorder.menuEnabled
    }

    /// The icon shows at a glance whether Varnick is off, listening or in voice mode; the menu item says what a click
    /// does, or why listening isn't running.
    func showListening(_ state: Listener.State) {
        listeningNow = state.isListening
        showIcon()
        showVoiceItem()
        let available: Bool
        if case .unavailable = state { available = false } else { available = true }
        let keySuffix = available ? Settings.shared.combo(.toggleListening).map { " (\($0.label))" } ?? "" : ""
        listenItem.title = state.action.capitalized + keySuffix + (state.note.map { " (\($0))" } ?? "")
        listenItem.toolTip = state.detail
        listenItem.isEnabled = available
    }

    // The tab windows are one Space (where-it-breaks, Windows): shown and hidden together, floating, and hidden only when the person says so. Whether they are up is `VarnickShown.isUp`,
    // which this keeps: it is read by everything that must not read or draw for a Varnick nobody sees (the board's and Resources' tickers, the summary ticker, the show/hide toggle).
}
