---
problem: calls-keep-no-video-of-the-screen
title: The user starts a screen recording for a call, picks what to record in macOS's picker, and the file keeps the call's sound with marker lines in the transcript
summary: Recommended first, if the user wants to watch calls back. The user starts it with Record Call in the menu bar menu, `!record` or a shortcut (⌃⌥R by default). macOS's own picker then asks what to record, a window first, or an app or a display. Listening starts too if it is off, and goes off again with the recording only if the recording turned it on, as voice mode does. macOS writes the file (or an asset writer does, if the spike finds that a killed recording is lost). The file holds the picked content's video and the call's sound (the Mac's audio without Varnick's own voice, plus the microphone). It goes in the day's recordings folder. The transcript gets a line where the recording starts and one where it stops, each naming the file. The recording stops on the same command, when the picked window closes, after 3 hours, when the disk runs low, or when Varnick ends. The Fold in the menu bar shows it the whole time. Only what the user picked is recorded, and only while they asked. The cost is a step at every call, and a call whose start is forgotten isn't recorded.
status: accepted
---

Working name: **Screen recording** (problem, Left to decide, 9).

## Solution

**Starting**
- **Three ways in:**
  - a **Record Call…** item in the menu bar menu, under Listening's;
  - a `!record` row;
  - a Record Call shortcut in Settings › Shortcuts, ⌃⌥R by default. It works in any app, as Listening's does, and gives way to a key the user already gave another action, as voice mode's does.
- **Needs macOS 26** (it starts Listening) **and Screen Recording.** When either is missing, the item and the row say why, as Listening's do, and nothing starts.
- **macOS's picker opens** in window mode, and its app and display modes are offered too. Cancel starts nothing. Once something is picked, the recording starts at once, and Listening starts too if it is off.
- **Only the user starts it.**
  - A Claude session can't: Panel access refuses `!record`, Return on its row and its shortcut, as it refuses `!listen`.
  - The phone and paired Macs have no way to start it.

**What it records**
- **The picked content, as the picker gives it:**
  - a window alone (other windows over it are left out, as in `look`'s window picture);
  - an app's windows;
  - or a whole display, with everything on it.
- **The call's sound:**
  - the Mac's audio, without Varnick's own (its spoken answers stay out of the recording as they stay out of the transcript);
  - the default microphone.
- **At most 10 frames a second,** at most 1,920 pixels on the long side, cursor shown. Both numbers are guesses for the spike to check (Testing Decisions).

**The file**
- **It goes in the day's recordings folder,** beside Save audio's files. It is named `<HH-mm-ss>-screen` (an `.mp4`) by when the recording started, on this Mac's clock, the clock the transcript uses.
- **One file per recording,** unless the spike shows that a file still being written is lost when Varnick is killed (Implementation Decisions).

**The transcript**
- **A line at each end:**
  - "Recording the screen: <file name>." where the recording starts;
  - "Screen recording stopped: <reason>." where it stops.

  Both are `[varnick]` lines, written the way voice mode's on and off lines are.
- **Finding a moment:** a reader finds the video through the start line. The moment of any later line is that line's time minus the file's start.
- **Paired Macs get the lines** with the rest of the transcript: a file name and two times, no more. The video stays on this Mac.

**While it runs**
- **The Fold shows it:** a fourth look, recording, shown over the listening look. Voice mode's red still wins while voice mode is on. That seldom overlaps, because voice mode is refused or ended whenever another app holds the microphone, as a call app does.
- **The menu item becomes "Stop Recording Call (12 min)".**

**Stopping.** Each of these writes the stop line with its reason:
- Stop Recording Call, from the menu, the shortcut or `!record`;
- the picked window closing, or every picked window when there were several;
- the 3-hour limit, with a notice;
- free disk space under 5 GB, checked at the start (where it refuses) and once a minute;
- the stream failing (for example, Screen Recording turned off, or the display unplugged).

When Varnick ends, every way out finishes the file the way Save audio's files are closed. No stop line is written then (Trade-offs).

**Listening alongside it.**
- Stopping Listening by hand doesn't stop the recording, which has its own sound.
- Stopping the recording turns Listening off only if the recording turned it on.

**Kept**
- **Kept until the user deletes it.** Never sent.
- **Left out of Time Machine** (problem, Left to decide, 5).
- **Settings › Listening shows the size,** in a row with the folder's total size and Show in Finder.

## Trade-offs

- **It records only what the user picked, only while they asked.** That answers "what" and "when" at every call, and each start is the user's own say-so.
- **A step at every call.** A forgotten start records nothing. Option 03 offers the start when a call begins.
- **The picker every time.** A few clicks, and it can't be preset to the call's window.
- **Sound in the file.** Everyone's voice is kept, until deleted, as Save audio keeps it. Now there are faces and anything shared as well. The privacy page has to say so. Varnick tells no one on the call.
- **A whole display shows everything:** notifications, other apps, and Varnick's panel with other sessions' text, as `look` with `screen` does. Picking a window avoids that.
- **Two captures of the same sound while Listening runs.** Listening keeps its own tap, and the stream takes the Mac's audio and the microphone again. The cost is believed small (inferred).
- **The call watch may take the recording for a call** (unverified, problem's Facts). If the stream's microphone shows under a process other than Varnick's, voice mode will refuse or end during a recording. That is the safe side.
- **A restart ends the recording, and nothing resumes it,** as nothing resumes Listening. The SIGTERM handler may only close files and exit, so a restart leaves a start line with no stop line. A reader takes the file's length.
- **macOS chooses the bitrate** when it writes the file. The size per hour is what macOS makes, and is unmeasured.
- **Not readable by a Claude session** as it stands. Claude Code's Read tool takes pictures, not video (problem's Facts). Option 04 is the reading case.

## User Stories

1. As the user, when a call starts I choose Record Call, pick the call's window and get on with the call.
2. As the user, I see in the menu bar that the screen is being recorded, for as long as it is.
3. As the user, after the call I find the video from the transcript's start line, and go to the moment someone said something by that line's time.
4. As the user, I hear both sides of the call in the video, and none of Varnick's spoken answers.
5. As the user, if I forget to stop it, it stops when the call's window closes, or after 3 hours at most.
6. As the user, I know no session, phone or other Mac can start a recording of my screen.
7. As the user, I see how much disk my recordings take, and delete them myself.

## Implementation Decisions

**Who writes the file.** Decided by the spike (Testing Decisions):
- **If a file still being written plays after the process is killed,** macOS's recording output writes it. One stream per recording, one output per stream, one file.
- **Otherwise,** an asset writer with a 10-second movie fragment interval writes it, fed by the stream's sample handler. Then:
  - the handler only hands each buffer to the writer's own serial queue, by Save audio's rule that an audio or video callback never encodes, creates a file or touches the disk;
  - the file still plays up to the last fragment after a kill.

**The stream**
- Its configuration is fixed for the whole recording, because a change stops the recording output. The picker's later change of selection is off. To record something else, stop and start again.
- Varnick's own audio is left out with the stream's own setting, matching what Listening's tap leaves out.
- "Every picked window closed" is read from the stream's inactive callback (macOS 15.2).

**Exits**
- A registry of live recordings is finished by the same close-all that closes Saved audio:
  - at a quit;
  - from the restart's SIGTERM handler, which stays limited to closing files and exiting;
  - before the upgrade's relaunch.
- The 2-second budget is shared with Saved audio. The spike says whether finishing a recording fits in it. A recording that doesn't fit is the reason to use fragments.

**Listening.** A started-it flag, like voice mode's: stopping the recording stops Listening only when the flag is set. A Listening failure leaves the recording running.

**Refusals.** `!record`, Return on its row and the Record Call shortcut join every list that refuses `!listen` and Listening's shortcut to a session.

**State.** The new shortcut action has a default key and is saved only as an override when the user rebinds it, like every other shortcut. No new UserDefaults key, and no change to `sessions.json`. The recording itself lives in memory only.

**Strings and docs**
- **`Info.plist`:** the microphone and system-audio strings also say that a recording the user starts keeps the call's sound with its video.
- **The privacy page:** a Screen recordings section. It says:
  - what is recorded and where;
  - that files are never sent or deleted, and are left out of Time Machine;
  - that sessions can read the files;
  - that nobody else on the call is told.
- **The guide:** Listening's section gets Record Call.
- **`CONTEXT.md`:** Screen recording, with "Recording" alone on its avoid list.
- **`docs/agents/where-it-breaks.md`:** the exits, the callback rule, the fixed configuration and the refusals.
- **An ADR once accepted:** this is the first time Varnick itself keeps the screen in a file. Until now, its pictures went only to the session that asked for them.

**The menu bar.** The recording look goes through the one place that draws the icon's looks, and is checked on light, dark and tinted menu bars, as the red look is.

## Testing Decisions

**Before building: a spike, run by the user or with their OK, since it records their screen.** It is a small command-line tool outside Varnick: a stream of one window with system audio and the microphone, into macOS's recording output. It checks four things:
- after `kill -9` at 2 minutes, whether the file plays;
- what macOS shows in the menu bar while it records;
- which process Core Audio lists as holding the microphone;
- the MB per hour for a call's window at 10 frames a second, so the frame rate and size can be set.

**Build.** `make build`; there is no test target.

**By hand, after a restart:**
- A call with its window picked gives the start and stop lines. The file plays both sides' sound, and none of Varnick's voice.
- Seeking to a line's time minus the file's start lands within a couple of seconds of what was said.
- Closing the call's window stops the recording, with its line.
- A restart mid-recording leaves a file that plays.
- With Listening off at the start, it is off again after Stop.
- A session's `!record` and its shortcut are refused.
- The limit and the low-disk stop work, checked with both thresholds lowered in a scratch build.

## Spike results (2026-12-08)

Run by the lead with the user's go-ahead, on macOS 26.5.1: two 2-minute recordings of the Activity Monitor window at 1560x1920, 10 frames a second, H.264 `.mp4`, with the Mac's audio and the microphone, through macOS's recording output. The tool is in `.scratch/calls-keep-no-video-of-the-screen/spike/`.

- **A killed recording plays.** After `kill -9` at 2 minutes the file opened, 119.8 s long, with its video and sound. So macOS's recording output writes the file, one file per recording, and the asset writer route isn't needed.
- **The file isn't finished when `stopCapture` returns.** It returned in 0.06 s with the file still at 0 bytes; a check right after the process exited found 1 MB that wouldn't open, and a later check found the whole file, playing. `com.apple.replayd` writes it, outside the process. A stop therefore waits for the recording output's did-finish callback before it writes the stop line or lets anything read the file; an exit needn't wait, since the file is finished without the process.
- **`com.apple.replayd` holds the microphone,** not the recording process, for as long as the stream runs. The call watch doesn't leave that id out, so as it stands voice mode would refuse or end during a recording, and option 03's stop needs it left out.
- **About 320 MB an hour** for this window (10.8 MB for 123 s). A call's window with moving faces may differ.
- **One sound track in the file.** Whether it holds the microphone, the Mac's audio or both mixed wasn't checked: nobody has listened to it. To check by hand before this ships.
- **Not answered:** what macOS shows in the menu bar while it records. The user was asked to look.

## Out of Scope

- **Starting when a call is noticed** (option 03).
- **Pictures instead of video** (option 04).
- **A tool for sessions to read a recording,** such as a frame at a time.
- **Recording from the phone, or on another Mac** from this one.
- **Deleting, trimming or editing recordings.**
- **Calendar titles** (`transcript-doesnt-know-which-call`).

## Further Notes

**Verified in the code at 973e1b8:**
- no video capture anywhere;
- Saved audio's folder, names, 15-minute cut and close on every exit;
- voice mode's transcript lines and its started-Listening rule;
- Panel access's refusals of `!listen`;
- the menu bar's three looks drawn in one place.

**Verified in the macOS 26.5 SDK's headers:**
- the recording output (macOS 15) and its three settings;
- one output per stream;
- a configuration change stops the recording;
- microphone in a stream (macOS 15);
- excluding the app's own audio (macOS 13);
- the picker and its modes (macOS 14);
- the inactive callback (macOS 15.2);
- the asset writer's fragments.

**Inferred:**
- that the stream's frames map to the wall clock closely enough to seek by a line's time;
- that two captures of the same audio cost little.

**Unverified:** see the problem's list. The spike settles the ones this option leans on: a killed file, the indicator, the microphone's process and the size.

## Built differently from this text

Where the build on branch `record-call` went past or away from what is written above, and why:

- **Notices for the low-disk and failure stops,** not only the 3-hour limit's. A recording the user believes is running that stops on its own, for any of the three, would otherwise show only in the transcript. The notice is a menu line with a sound, cleared by choosing it or Clear all.
- **A stop from macOS's own control for the stream is its own reason** ("you stopped it in macOS's menu bar"), not a failure, and raises no notice. macOS reports it as `SCStreamErrorUserStopped`, a different thing from the stream failing.
- **A display pick doesn't stop when its windows close.** The stream's inactive callback is reported for every kind of filter, and a display recording shouldn't end because the windows on it did. It stops this way only for a picked window or app.
