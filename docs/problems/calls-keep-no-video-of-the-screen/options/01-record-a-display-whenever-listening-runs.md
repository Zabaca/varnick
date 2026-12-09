---
problem: calls-keep-no-video-of-the-screen
title: A Record screen switch keeps a video of one display for as long as Listening runs, beside Saved audio
summary: Recommended against, unless the user wants every minute Listening runs on video. This is Save audio's twin. It is a switch in Settings › Listening, off by default, read each time Listening starts. While a run lasts, one display (chosen in Settings, the main display by default) is recorded as video only, at a few frames a second. The video goes into 15-minute files named by their start times, in the day's Saved audio folder, so the files line up with Save audio's by name. Nothing new has to be started, stopped or detected. But it records whatever that display shows for as long as Listening runs, calls or not. It records one display of the user's three, keeps everything until the user deletes it, and has no sound of its own.
status: proposed
---

Working name: **Screen recording** (problem, Left to decide, 9).

## Solution

- **A Record screen switch** in Settings › Listening, under Save audio, off by default, with a display menu beside it:
  - the main display, or display 2, 3 and so on, numbered as `look` numbers them;
  - the row's text says what is recorded and where, that nothing is sent or deleted, and that the switch takes effect the next time Listening starts;
  - without Screen Recording, the row says so, and the Grant button Settings already has is the way to fix it.
- **Each run of Listening** with the switch on also records that display as video, with no sound:
  - at most 5 frames a second;
  - at most 1,920 pixels on the long side;
  - the cursor shown.
- **The files:**
  - each is `<HH-mm-ss>-screen` beside the run's `-mic` and `-system` files;
  - they are cut every 15 minutes on Saved audio's own boundaries (the run's start, then every 15 minutes after it), so the three files of one stretch share a name.
- **It stops with the run:** Stop, a failure, a device change (which starts a new run, and new files) and every way Varnick ends.
- **The transcript is unchanged.** A reader finds the video by name, at the line's time minus the file's start.
- **The menu bar:** the listening look, and the Listening item's note adds "recording the screen".

## Trade-offs

- **The smallest change.** It has Save audio's whole shape: a switch, files tied to the run, the same cut, the same names, the same exits. Nothing new starts, stops or detects anything.
- **It records everything on the display while Listening runs.**
  - That includes messages and notifications, text typed in fields that don't hide it, and Varnick's panel with other sessions' text, as well as calls.
  - How long Listening runs in a day on the user's Macs isn't known (problem's Facts). It could be hours of video a day.
- **One display of three.** A call on another display is missed. A call window covered by another window is recorded covered.
- **No sound in the video.** Watching a call back means playing an m4a beside it, and Saved audio's files run short of the wall clock (measured, problem's Today), so the two drift apart over a file.
- **Disk, kept until deleted, and unmeasured.**
- **No marker in the transcript.** A session finds the video only if it knows the folder and the naming.
- **Not readable by a Claude session,** which reads pictures but not video (problem's Facts).

## User Stories

1. As the user, with one switch on, every call I take while Listening runs is on video, with nothing to start.
2. As the user, the video of a stretch of the day has the same name as its audio files.
3. As the user, I choose which display is recorded.

## Implementation Decisions

- **The stream:** one per run, of the chosen display, video only. Its configuration is fixed for the run, because a change stops a recording.
- **Who writes the file** follows the same rule as option 02, whether or not option 02 is accepted:
  - macOS's recording output, if a file still being written plays after the process is killed;
  - otherwise an asset writer with a 10-second movie fragment interval on its own serial queue, the stream's handler only handing buffers over.

  The 15-minute cut means removing one recording output and adding the next, and the spike measures whether that leaves a gap.
- **Exits:** joins Saved audio's close-all on every way out, within its 2-second budget.
- **Settings:** two UserDefaults keys. `recordScreen` (a bool; when absent, it reads off) and `recordScreenDisplay` (the display's number; when absent, it reads the main display). A display that is gone at the start falls back to the main display, and the transcript gets a `[varnick]` line saying so.
- **Docs:**
  - the privacy page, since this is the first file of the screen that Varnick writes itself;
  - the guide;
  - `CONTEXT.md`;
  - `docs/agents/where-it-breaks.md`;
  - an ADR once accepted.

  `Info.plist` doesn't change, since no new sound is kept.

## Testing Decisions

- **Before building:** option 02's spike, with a display in place of a window and the 15-minute swap added.
- **Build:** `make build`; there is no test target.
- **By hand, after a restart:**
  - 20 minutes of Listening give two screen files named like the audio files;
  - a restart mid-run leaves a file that plays;
  - a device change starts new files;
  - a missing display falls back to the main display, with its line;
  - the MB per hour is noted.

## Out of Scope

- Sound in the video.
- Windows.
- More than one display.
- Deleting old files.
- Transcript markers.

## Further Notes

**Verified in the code at 973e1b8:**
- Saved audio's folder, names, boundaries and exits;
- `look`'s numbering of displays.

**Verified in the SDK's headers:**
- the recording output's settings, and that a configuration change stops it.

**Unverified:** see the problem's list, especially file sizes and how long Listening runs in a day.

**Reason, if rejected:** it records the whole display for as long as Listening runs, which is more than a call, and keeps it until deleted.
