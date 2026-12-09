# The user starts a screen recording of a call, picks what to record in macOS's picker, and macOS writes one file with the call's sound

Builds on [ADR 0015](0015-spoken-requests-are-answered-locally-aloud-only-through-listening.md) (Listening, and what it leaves out). Amends [ADR 0021](0021-a-window-whose-tree-lacks-the-thing-is-read-from-a-screenshot-on-this-mac.md) ("The image is never kept" holds for that step's picture; a screen recording is a file of the screen that Varnick's own command makes, on the user's word each time) and [ADR 0023](0023-sessions-reach-the-screen-through-varnick-which-relays-look-point-and-click-on-its-socket.md) (a session can read any file the user has, a recording's included, and can't start a recording). Option 02 of `calls-keep-no-video-of-the-screen` is the spec; its option 03, which offers the start when a call begins, builds on this and is not built.

The user asked on 2026-12-07 for a video of the screen kept with a call's transcript, and accepted options 03 and 02 the same day. This is the first time Varnick itself keeps the screen in a file: until now, its pictures went only to the session that asked for them.

## Decision

- **The user starts it,** with Record Call in the menu bar menu, `!record` or a shortcut. It needs macOS 26, Screen Recording and the microphone. macOS's own picker asks what to record, and only what is picked is recorded, only until it is stopped. A session, the phone and a paired Mac can't start one.
- **macOS writes the file.** One `SCStream`, one `SCRecordingOutput`, one `.mp4` beside Saved audio's files, with the Mac's audio (Varnick's own left out) and the microphone. A spike on 2026-12-08 found that a recording killed at 2 minutes still plays, so no asset writer is needed and an exit needn't wait for the file.
- **The transcript has a line at each end,** and the stop line is written after macOS says the file is finished, which comes after `stopCapture` returns. A restart ends the recording and leaves no stop line.
- **It is kept until the user deletes it, never sent, and left out of Time Machine.**
- **The guide's Listening section says how it starts, what it records, where the file goes, how it stops and what ends it;** the privacy page says what is kept and who is not told.

## Considered Options

- **Recording a display whenever Listening runs (option 01), and pictures of the screen every few seconds (option 04):** not built. The first records everything and every time; the second is for a session to read, which Claude Code can't do with video.
- **An asset writer with fragments, fed by the stream's sample handler:** not needed. The spike found that macOS's recording output leaves a playable file when the process is killed.
- **Recording from the start of Listening to its end:** rejected. It answers none of what, when or whose call; each start here is the user's own say-so.

## Consequences

- **The user has a step at every call,** and a forgotten start records nothing. Option 03 offers the start when a call begins.
- **Everyone's voice on a call is kept, with faces and anything shared,** until the user deletes it, and nobody on the call is told.
- **`com.apple.replayd` holds the microphone for a recording,** so voice mode refuses to start and ends during one, because `CallWatch` doesn't leave that process out. Option 03's stop needs it left out.
- **Not checked yet:** what macOS shows in the menu bar while it records, whether the file's one sound track holds the microphone, the Mac's audio or both, and whether the picker works for an app with no Dock icon.
