# The user starts a screen recording of a call, picks what to record in macOS's picker, and macOS writes one file with the call's sound

Builds on [ADR 0015](0015-spoken-requests-are-answered-locally-aloud-only-through-listening.md) (Listening, and what it leaves out), [ADR 0021](0021-a-window-whose-tree-lacks-the-thing-is-read-from-a-screenshot-on-this-mac.md) (Screen Recording, and a picture of the screen that is never kept) and [ADR 0023](0023-sessions-reach-the-screen-through-varnick-which-relays-look-point-and-click-on-its-socket.md) (what a session may do with the screen). Option 02 of `calls-keep-no-video-of-the-screen` is the spec; option 03 of it, which offers the start when a call begins, builds on this and is not built.

The user asked on 2026-12-07 for a video of the screen kept with a call's transcript, and accepted options 03 and 02 the same day. This is the first time Varnick itself keeps the screen in a file: until now, its pictures went only to the session that asked for them, and the text step's picture was never written, logged or sent.

- **The user starts it,** with Record Call in the menu bar menu, `!record` or a shortcut (⌃⌥R by default). It needs macOS 26 and Screen Recording. macOS's own picker asks what to record, a window first, or an app or a display. Cancel starts nothing. Only what is picked is recorded, only until it is stopped, and a session, the phone and a paired Mac can't start one.
- **macOS writes the file.** One `SCStream`, one `SCRecordingOutput`, one `.mp4` in the day's recordings folder beside Saved audio's files, named `<HH-mm-ss>-screen` by when it started. The stream takes the picked content at up to 10 frames a second and 1,920 pixels on the long side, the Mac's audio without Varnick's own, and the microphone. A spike on 2026-12-08 found that a recording killed at 2 minutes still plays, so no asset writer is needed and an exit needn't wait for the file.
- **The transcript has a line at each end** ("Recording the screen: <file>." and "Screen recording stopped: <reason>."), and the stop line is written after macOS says the file is finished, which comes after `stopCapture` returns. A restart ends the recording and leaves no stop line.
- **It stops** on the same command, when what was picked closes, after 3 hours with a notice, under 5 GB of free disk with a notice, or when the stream fails with a notice. Listening starts with it if it was off and goes off with it only if the recording turned it on.
- **It is kept until the user deletes it, never sent, and left out of Time Machine.** Settings › Listening shows what the recordings take and opens the folder.

## Amends

- [ADR 0021](0021-a-window-whose-tree-lacks-the-thing-is-read-from-a-screenshot-on-this-mac.md): "a picture is never written to disk" holds for the text step's picture and a `look`; a screen recording is a file of the screen that Varnick's own command makes, on the user's word each time.
- [ADR 0023](0023-sessions-reach-the-screen-through-varnick-which-relays-look-point-and-click-on-its-socket.md): a session can still read any file the user has, a recording's included, and can't start a recording.

## Considered Options

- **Recording a display whenever Listening runs (option 01), and pictures of the screen every few seconds (option 04):** not built. The first records everything and every time; the second is for a session to read, which Claude Code can't do with video.
- **An asset writer with fragments, fed by the stream's sample handler:** not needed. The spike found that macOS's recording output leaves a playable file when the process is killed.
- **Recording from the start of Listening to its end:** rejected. It answers none of what, when or whose call; each start here is the user's own say-so.

## Consequences

- **The user has a step at every call,** and a forgotten start records nothing. Option 03 offers the start when a call begins.
- **Everyone's voice on a call is kept, with faces and anything shared,** until the user deletes it, and nobody on the call is told. `docs/privacy-and-security.md` and the Settings row say so. A whole display also holds notifications, other apps and Varnick's panel.
- **`com.apple.replayd` holds the microphone for a recording,** so voice mode refuses to start and ends during one, because `CallWatch` doesn't leave that process out. Option 03's stop needs it left out.
- **Not checked yet:** what macOS shows in the menu bar while it records, whether the file's one sound track holds the microphone, the Mac's audio or both, and whether the picker works for an app with no Dock icon.
