import AppKit
import AVFoundation
import Combine
import CoreMedia
import ScreenCaptureKit
import SwiftUI
import Synchronization

/// Screen recording (CONTEXT.md, Screen recording; ADR 0056): the user starts it, picks what to record in macOS's picker, and macOS writes one mp4 with the call's
/// sound, with a transcript line at each end. Only the user starts it, and nothing leaves the Mac. Off at each launch.
@MainActor
final class ScreenRecorder: ObservableObject {
    static let shared = ScreenRecorder()

    enum State: Equatable {
        case off
        /// macOS's picker is up.
        case picking
        /// Something is picked and the stream starts.
        case starting
        case recording(since: Date)
        /// Stop asked: waiting for macOS to finish the file.
        case stopping
        /// The last start failed, and why; nothing is recording.
        case failed(String)
    }

    /// Why a recording ended, for the transcript's line and, for the ones the user didn't ask, a notice.
    enum StopReason {
        case asked, stoppedInMacOS, windowClosed, limit, lowDisk, failed(String)

        var text: String {
            switch self {
            case .asked: "you stopped it"
            case .stoppedInMacOS: "you stopped it in macOS's menu bar"
            case .windowClosed: "what was recorded closed"
            case .limit: "the \(ScreenRecordings.limitWords) limit was reached"
            case .lowDisk: "free disk space fell under \(ScreenRecordings.leastFreeWords)"
            case .failed(let why): "the recording failed (\(why))"
            }
        }

        /// What the menu's notice says; nil for a stop the user asked for or can see (the window they picked closing).
        var notice: String? {
            switch self {
            case .asked, .stoppedInMacOS, .windowClosed: nil
            case .limit: "Screen recording stopped: the \(ScreenRecordings.limitWords) limit was reached"
            case .lowDisk: "Screen recording stopped: under \(ScreenRecordings.leastFreeWords) of disk left"
            case .failed(let why): "Screen recording stopped: \(why)"
            }
        }

        /// The stream is already stopped (a failure, or the user's stop in macOS), so a stop has no file to wait long for.
        var streamEnded: Bool {
            switch self {
            case .failed, .stoppedInMacOS: true
            case .asked, .windowClosed, .limit, .lowDisk: false
            }
        }
    }

    @Published private(set) var state = State.off
    /// Where a notice goes (`SessionNotifier.raiseRecordingNotice`); set at launch.
    var onNotice: ((String) -> Void)?
    /// The running `ScreenCapture` (macOS 26 only, so not typed as one) and the picker while it is up.
    private var capture: AnyObject?
    private var picker: AnyObject?
    /// Whether this recording turned Listening on, so that stopping it turns Listening off again; cleared as soon as Listening goes off by any
    /// other way, so a Listening the user turned on later is never ended by it.
    private var startedListening = false
    private var startLineWritten = false
    private var excluded = false
    /// An end that came while the stream was still starting, taken once it is up.
    private var earlyEnd: StopReason?
    private var watching: Task<Void, Never>?
    private var listeningWatch: AnyCancellable?

    private init() {
        listeningWatch = Listener.shared.$state.dropFirst().sink { [weak self] state in
            if !state.isOn { self?.startedListening = false }
        }
    }

    // MARK: What the menu, the row and the key show

    /// Why a recording can't start on this Mac now, short; nil when it can. Read as the menu opens, the row draws and the key is pressed.
    var cannotStart: String? { blocker?.note }

    private enum Blocker {
        /// Listening can't run here, which says why ("Needs macOS 26").
        case listening(String)
        case screenRecording

        var note: String {
            switch self {
            case .listening(let why): why
            case .screenRecording: "Needs Screen Recording"
            }
        }
    }

    private var blocker: Blocker? {
        if case .unavailable(let why) = Listener.shared.state { return .listening(why) }
        return ScreenText.hasAccess ? nil : .screenRecording
    }

    /// What choosing it does now, for the menu; the elapsed time rides in it while recording.
    var menuAction: String {
        switch state {
        case .off, .picking, .failed, .starting: "Record Call…"
        case .recording(let since): "Stop Recording Call (\(ScreenRecordings.elapsedWords(since: since)))"
        case .stopping: "Stop Recording Call"
        }
    }

    /// Short, after the menu item's title; nil when there's nothing to add.
    var menuNote: String? {
        switch state {
        case .off: cannotStart
        case .picking: nil
        case .starting: "starting…"
        case .recording: nil
        case .stopping: "finishing the file…"
        case .failed(let why): why
        }
    }

    /// Whether the menu item can be chosen: not while a start or a stop is under way, nor when it can't start.
    var menuEnabled: Bool {
        switch state {
        case .off, .failed: cannotStart == nil
        case .picking, .recording: true
        case .starting, .stopping: false
        }
    }

    /// The `!record` row's title.
    var rowTitle: String {
        if case .recording = state { return "Stop recording call" }
        return "Record call…"
    }

    /// The `!record` row's second line.
    var rowDetail: String {
        switch state {
        case .off:
            switch blocker {
            case .listening(let why): why
            // The grant is asked for in Settings, in one place (`ScreenText.askForAccess`).
            case .screenRecording: "Needs Screen Recording: grant it in Settings › Claude, under Screen access"
            case nil: "Record a display, a window or an app with the call's sound, kept on this Mac"
            }
        case .picking: "Choose what to record in macOS's picker"
        case .starting: "Starting…"
        case .recording(let since): "Recording the screen and the call's sound: \(ScreenRecordings.elapsedWords(since: since))"
        case .stopping: "Finishing the file…"
        case .failed(let why): why
        }
    }

    /// A failure, or a recording that can't start: shown in orange.
    var needsAttention: Bool {
        switch state {
        case .failed: true
        case .off: cannotStart != nil
        case .picking, .starting, .recording, .stopping: false
        }
    }

    /// Recording: the menu bar's recording look.
    var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    // MARK: Starting and stopping

    /// The menu, the key and `!record`: starts the picker, brings it up again if it is up, or stops the recording. Where nothing can start it beeps; the
    /// menu item and the row already say why.
    func toggle() {
        switch state {
        case .off, .failed: start()
        case .picking: pick()
        case .recording: stop(.asked)
        case .starting, .stopping: NSSound.beep()
        }
    }

    private func start() {
        guard #available(macOS 26, *), cannotStart == nil else { return NSSound.beep() }
        if let free = ScreenRecordings.freeBytes(), free < ScreenRecordings.leastFreeBytes {
            state = .failed("Under \(ScreenRecordings.leastFreeWords) of disk free")
            return
        }
        state = .picking
        pick()
    }

    private func pick() {
        guard #available(macOS 26, *) else { return }
        let picker = (self.picker as? ContentPicker) ?? ContentPicker()
        self.picker = picker
        picker.onPick = { [weak self] filter in self?.picked(filter) }
        picker.onCancel = { [weak self] in self?.pickEnded(nil) }
        picker.onFail = { [weak self] why in self?.pickEnded(why) }
        picker.present()
    }

    @available(macOS 26, *)
    private func pickEnded(_ failure: String?) {
        (picker as? ContentPicker)?.dismiss()
        picker = nil
        guard state == .picking else { return }
        state = failure.map { .failed($0) } ?? .off
    }

    @available(macOS 26, *)
    private func picked(_ filter: SCContentFilter) {
        (picker as? ContentPicker)?.dismiss()
        picker = nil
        guard state == .picking else { return }
        state = .starting
        earlyEnd = nil
        startLineWritten = false
        excluded = false
        Task { [weak self] in
            // Asked first, so a permission prompt doesn't count into the time that names the file and stamps the start line.
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                self?.state = .failed("Microphone access denied")
                return
            }
            guard let self, self.state == .starting else { return }
            let started = Date()
            let capture = ScreenCapture(filter: filter, url: SavedAudio.screenFile(at: started), started: started)
            self.capture = capture
            capture.onEvent = { [weak self, weak capture] event in
                guard let capture else { return }
                Task { @MainActor in self?.handle(event, from: capture) }
            }
            do {
                try await capture.start()
            } catch {
                await capture.abandon()
                guard self.capture === capture else { return }
                self.capture = nil
                self.state = .failed(error.localizedDescription)
                return
            }
            guard self.capture === capture else { return await capture.abandon() }
            self.state = .recording(since: started)
            // Listening goes on with the recording, and off again with it only when this turned it on.
            if !Listener.shared.state.isOn {
                self.startedListening = true
                Listener.shared.start()
            }
            self.watch(since: started, file: capture.url)
            if let end = self.earlyEnd { self.stop(end) }
        }
    }

    /// Ends the recording and writes its stop line once macOS has finished the file (`stopCapture` returns before that: replayd writes it out of
    /// process). No line when no start line was written.
    func stop(_ reason: StopReason) {
        guard #available(macOS 26, *), let capture = capture as? ScreenCapture else { return }
        if case .starting = state { earlyEnd = earlyEnd ?? reason }
        guard case .recording = state else { return }
        state = .stopping
        watching?.cancel()
        watching = nil
        Task { [weak self] in
            await capture.stop(waiting: reason.streamEnded ? ScreenRecordings.streamEndedFinishWait : ScreenRecordings.finishWait)
            self?.finish(capture, because: reason)
        }
    }

    @available(macOS 26, *)
    private func finish(_ capture: ScreenCapture, because reason: StopReason) {
        guard self.capture === capture else { return }
        _ = ScreenRecordings.excludeFromBackup(capture.url)
        if startLineWritten { Transcript.append(.varnick, "Screen recording stopped: \(reason.text).") }
        startLineWritten = false
        self.capture = nil
        if startedListening {
            startedListening = false
            if Listener.shared.state.isOn { Listener.shared.stop() }
        }
        state = .off
        if let line = reason.notice { onNotice?(line) }
    }

    @available(macOS 26, *)
    private func handle(_ event: ScreenCapture.Event, from capture: ScreenCapture) {
        guard self.capture === capture else { return }
        switch event {
        case .started:
            guard !startLineWritten else { return }
            startLineWritten = true
            Transcript.append(.varnick, "Recording the screen: \(capture.url.lastPathComponent).", at: capture.started)
            excluded = ScreenRecordings.excludeFromBackup(capture.url)
        case .inactive:
            stop(.windowClosed)
        case .stoppedInMacOS:
            stop(.stoppedInMacOS)
        case .streamStopped(let why), .outputFailed(let why):
            stop(.failed(why))
        }
    }

    /// The limit and the disk, checked at least once a minute while recording, and the Time Machine exclusion retried until the file exists to carry it.
    private func watch(since start: Date, file: URL) {
        watching?.cancel()
        watching = Task { [weak self] in
            while !Task.isCancelled {
                let left = ScreenRecordings.longest - Date().timeIntervalSince(start)
                try? await Task.sleep(for: .seconds(max(1, min(ScreenRecordings.checkEvery, left))))
                guard !Task.isCancelled, let self, case .recording = self.state else { return }
                if Date().timeIntervalSince(start) >= ScreenRecordings.longest { return self.stop(.limit) }
                if let free = ScreenRecordings.freeBytes(), free < ScreenRecordings.leastFreeBytes { return self.stop(.lowDisk) }
                if !self.excluded { self.excluded = ScreenRecordings.excludeFromBackup(file) }
            }
        }
    }
}

/// What a screen recording is held to, and its files (option 02 of `calls-keep-no-video-of-the-screen`).
enum ScreenRecordings {
    /// A recording stops after this, with a notice.
    static let longest: TimeInterval = 3 * 60 * 60
    /// None starts, and a running one stops, with less free than this.
    static let leastFreeBytes: Int64 = 5_000_000_000
    /// How often the limit and the disk are looked at.
    static let checkEvery: TimeInterval = 60
    /// At most this many frames a second and this many pixels on the long side: the stream's setting, since macOS's recording output sets neither.
    static let framesPerSecond: Int32 = 10
    static let longSide = 1920
    /// How long a stop waits for macOS to finish the file before it writes its line anyway; a stop of a stream that ended on its own doesn't wait as long.
    static let finishWait: Duration = .seconds(60)
    static let streamEndedFinishWait: Duration = .seconds(10)

    /// "3 hours": the limit in whole hours.
    static var limitWords: String { "\(Int(longest / 3600)) hours" }

    static var leastFreeWords: String { "\(leastFreeBytes / 1_000_000_000) GB" }

    /// "12 min", or "2 h 5 min" from an hour on.
    static func elapsedWords(since start: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// The size of the stream's frames: `points` at `scale` pixels to the point, at most `longSide` pixels on the long side, each side even (H.264).
    /// Nil when the content has no size.
    static func pixelSize(points: CGSize, scale: CGFloat) -> (width: Int, height: Int)? {
        let width = points.width * scale, height = points.height * scale
        guard width >= 2, height >= 2, width.isFinite, height.isFinite else { return nil }
        let shrink = min(1, CGFloat(longSide) / max(width, height))
        return (max(2, Int(width * shrink) / 2 * 2), max(2, Int(height * shrink) / 2 * 2))
    }

    /// Free space on the volume the recordings go to, counting what macOS would free for it; nil when it can't be read, which counts as enough.
    static func freeBytes() -> Int64? {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    /// Leaves the file out of Time Machine. False while there is no file to carry the mark yet (macOS writes it out of process).
    static func excludeFromBackup(_ file: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        return (try? url.setResourceValues(values)) != nil
    }

    /// At launch: marks every screen recording that lacks the exclusion, such as one cut off by a quit or a restart before the file existed to carry
    /// it. Reads the disk, so it is called off the main actor.
    nonisolated static func markUnexcluded() {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isExcludedFromBackupKey]
        guard let files = FileManager.default.enumerator(at: SavedAudio.directory, includingPropertiesForKeys: keys) else { return }
        for case let file as URL in files where SavedAudio.isScreenRecording(file) {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  values.isExcludedFromBackup != true else { continue }
            _ = excludeFromBackup(file)
        }
    }

    /// What the recordings folder holds: the screen recordings' bytes and everything's, for Settings. Reads the disk, so it is called off the main actor.
    nonisolated static func sizes() -> (screen: Int64, all: Int64) {
        var screen: Int64 = 0, all: Int64 = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: SavedAudio.directory, includingPropertiesForKeys: keys) else { return (0, 0) }
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let bytes = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            all += bytes
            if SavedAudio.isScreenRecording(file) { screen += bytes }
        }
        return (screen, all)
    }
}

// MARK: Settings

/// Settings › Listening's row for screen recordings: what they are, how much room they take, and the folder.
struct ScreenRecordingsRow: View {
    @ObservedObject private var recorder = ScreenRecorder.shared
    @State private var sizes: (screen: Int64, all: Int64)?

    var body: some View {
        SettingRow(title: "Screen recordings",
                   detail: "Record Call (the menu bar, !record or its shortcut) records a window, an app or a display you pick, with the call's sound, other people's voices included, as an mp4 in \(SavedAudio.displayPath)/<day>/. Nothing is sent anywhere, Time Machine skips them and nothing deletes them: remove them yourself. Nobody on the call is told, and a whole display shows everything on it (docs/privacy-and-security.md, Screen recordings).") {
            if let sizes {
                Text("\(Self.words(sizes.screen)) of recordings, \(Self.words(sizes.all)) in the folder")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Button("Show in Finder") {
                try? FileManager.default.createDirectory(at: SavedAudio.directory, withIntermediateDirectories: true)
                NSWorkspace.shared.open(SavedAudio.directory)
            }
        }
        // Read when the row shows and when a recording starts or its file is finished, off the main thread: it walks the folder.
        .task(id: recorder.state == .off) {
            sizes = await Task.detached(priority: .utility) { ScreenRecordings.sizes() }.value
        }
    }

    private static func words(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: The picker

/// macOS's content picker, opened on its own chooser of a display, a window or an app: opened with a style it goes straight into that one and offers
/// no way to the others (seen 2026-12-08). Its choice can't be changed once made: a stream's configuration is fixed for the recording.
@available(macOS 26, *)
@MainActor
private final class ContentPicker: NSObject, SCContentSharingPickerObserver {
    var onPick: (SCContentFilter) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onFail: (String) -> Void = { _ in }
    private var observing = false

    func present() {
        let picker = SCContentSharingPicker.shared
        if !observing {
            var configuration = SCContentSharingPickerConfiguration()
            configuration.allowedPickerModes = [.singleWindow, .multipleWindows, .singleApplication, .multipleApplications, .singleDisplay]
            configuration.allowsChangingSelectedContent = false
            picker.defaultConfiguration = configuration
            picker.maximumStreamCount = 1
            picker.add(self)
            observing = true
        }
        picker.isActive = true
        picker.present()
    }

    /// Takes the observer off and turns the picker off: nothing the picker does afterwards reaches a recording.
    func dismiss() {
        guard observing else { return }
        SCContentSharingPicker.shared.remove(self)
        SCContentSharingPicker.shared.isActive = false
        observing = false
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        nonisolated(unsafe) let filter = filter
        Task { @MainActor in self.onPick(filter) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in self.onCancel() }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        let why = error.localizedDescription
        Task { @MainActor in self.onFail(why) }
    }
}

// MARK: The stream

/// One recording: a stream of the picked content into macOS's recording output, which writes the file. Not main-actor, since macOS calls its delegates
/// from its own queues; `SavedAudio.closeAll` stops what is still in `live`.
@available(macOS 26, *)
final class ScreenCapture: NSObject, SCStreamDelegate, SCRecordingOutputDelegate, @unchecked Sendable {
    enum Event {
        /// macOS began writing the file.
        case started
        /// Everything picked, which was a window or an app, has closed.
        case inactive
        /// The user ended it with macOS's own control for a stream.
        case stoppedInMacOS
        case streamStopped(String)
        case outputFailed(String)
    }

    /// Every recording not yet finished, for `stopAll`.
    private static let live = Mutex<[ObjectIdentifier: ScreenCapture]>([:])

    let url: URL
    /// Names the file, and times the start line.
    let started: Date
    /// Set before `start()`; called from any thread.
    var onEvent: (Event) -> Void = { _ in }
    private var stream: SCStream!
    private var output: SCRecordingOutput?
    /// A picked display doesn't stop when its windows close, whatever macOS reports.
    private let endsWithItsWindows: Bool
    /// Set once Varnick is ending: nothing macOS reports then is passed on, so no stop line is written.
    private let silenced = Atomic(false)
    private let finished = FinishGate()

    init(filter: SCContentFilter, url: URL, started: Date) {
        self.url = url
        self.started = started
        endsWithItsWindows = filter.style != .display
        super.init()
        let configuration = SCStreamConfiguration()
        // The frame is the content's own pixels (the filter's size in points at its pixel scale), never larger: a window on a 1x display sized as if it
        // were on a Retina one is drawn in a corner of the frame with black around it.
        if let size = ScreenRecordings.pixelSize(points: filter.contentRect.size, scale: CGFloat(filter.pointPixelScale)) {
            configuration.width = size.width
            configuration.height = size.height
        }
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: ScreenRecordings.framesPerSecond)
        configuration.showsCursor = true
        configuration.capturesAudio = true
        // Varnick's spoken answers stay out of the file as they stay out of the transcript.
        configuration.excludesCurrentProcessAudio = true
        configuration.captureMicrophone = true
        stream = SCStream(filter: filter, configuration: configuration, delegate: self)
    }

    /// Throws with a reason to show; `abandon()` then releases whatever had started.
    func start() async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let configuration = SCRecordingOutputConfiguration()
        configuration.outputURL = url
        configuration.outputFileType = .mp4
        configuration.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: configuration, delegate: self)
        self.output = output
        try stream.addRecordingOutput(output)
        Self.live.withLock { $0[ObjectIdentifier(self)] = self }
        try await stream.startCapture()
    }

    /// Stops the stream, which finishes the file: `stopCapture` returns at once and macOS finishes the file after it, so this waits for the output's
    /// did-finish callback, or `waiting` at most.
    func stop(waiting: Duration) async {
        do { try await stream.stopCapture() } catch { Self.log("stopping", error) }
        await finished.wait(timeout: waiting)
        Self.live.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(self)) }
    }

    /// A start that failed or was given up: stops what started and removes a file macOS left empty.
    func abandon() async {
        silenced.store(true, ordering: .relaxed)
        try? await stream.stopCapture()
        Self.live.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(self)) }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
        if bytes == 0 { try? FileManager.default.removeItem(at: url) }
    }

    /// Asks every running recording to stop, each in `group`, and passes nothing on to the recorder. A recording cut off at the exit plays anyway.
    static func stopAll(in group: DispatchGroup) {
        let all = live.withLock { Array($0.values) }
        for capture in all {
            capture.silenced.store(true, ordering: .relaxed)
            group.enter()
            capture.stream.stopCapture { _ in group.leave() }
        }
    }

    private func emit(_ event: Event) {
        guard !silenced.load(ordering: .relaxed) else { return }
        onEvent(event)
    }

    /// The domain and code only: what a recording shows is never logged.
    private static func log(_ what: String, _ error: Error) {
        let code = error as NSError
        NSLog("Varnick: screen recording, %@: %@ %ld", what, code.domain, code.code)
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Self.log("the stream stopped", error)
        let code = error as NSError
        emit(code.domain == SCStreamErrorDomain && code.code == SCStreamError.userStopped.rawValue ? .stoppedInMacOS
             : .streamStopped(error.localizedDescription))
    }

    func streamDidBecomeInactive(_ stream: SCStream) {
        if endsWithItsWindows { emit(.inactive) }
    }

    // MARK: SCRecordingOutputDelegate

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        emit(.started)
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        finished.fire()
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Self.log("the file", error)
        finished.fire()
        emit(.outputFailed(error.localizedDescription))
    }
}

/// Opens once, when the recording output says the file is finished or failed, or when the wait runs out. One waiter.
private final class FinishGate: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    private var waiter: CheckedContinuation<Void, Never>?

    func fire() {
        lock.lock()
        fired = true
        let waiting = waiter
        waiter = nil
        lock.unlock()
        waiting?.resume()
    }

    func wait(timeout: Duration) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if fired {
                lock.unlock()
                return continuation.resume()
            }
            waiter = continuation
            lock.unlock()
            Task {
                try? await Task.sleep(for: timeout)
                self.fire()
            }
        }
    }
}
