---
title: A call's transcript keeps nothing of what was on the screen
description: Listening keeps a call's words in the day's transcript, and with Save audio on, its sound. Nothing keeps what was on the screen during the call, such as the call's window, the people on video or a shared screen. On 2026-12-07 the user asked for a video of the screen kept with a call's transcript. They have not said why, what it should show, when it should start and stop, or how long it should be kept.
impact: Whatever was shown on a call is gone once the call ends, unless another tool recorded it. Which part of that loss matters to the user is unverified. It could be watching a call back, seeing again what someone shared, or a Claude session reading the screen alongside the words. The user hasn't said.
severity: low
evidence: The user's words on 2026-12-07, relayed by the lead (below). Code read on 2026-12-07 at 973e1b8. Also read on 2026-12-07, ScreenCaptureKit's and AVFoundation's headers in the macOS 26.5 SDK and two pages of Apple's Mac User Guide (Control Center, and Screen & System Audio Recording). Nothing was built or run.
status: open
---

## What the user said (2026-12-07)

> possible to support screen recording?

The lead offered three uses, worded by the lead:
1. a recording the user starts, saved to a file;
2. a recording tool for sessions, beside `look`;
3. video kept alongside Listening's transcript of a call.

The user answered:

> right now i'm thinking #3

That is everything the user has said about it. The rest of this page doesn't guess at their reasons. The severity is low only because nothing yet says what the gap costs; their answers to Left to decide may raise it.

## Working name

The glossary keeps **Recording** away from Listening and Saved audio. So the new thing is called **Screen recording**: a video of the screen, or of a window on it, kept as a file on this Mac. A screen recording may also hold the call's sound. It is neither the **Transcript** nor **Saved audio**.

## Done when

After a call, the user, or a Claude session they ask, finds what the screen showed during that call next to the call's transcript. They can go to the moment of any transcript line. "Next to the transcript" and "the moment of any line" are the planner's reading of the user's "alongside". The user hasn't confirmed either.

## Today

Verified in the code at 973e1b8 unless marked.

**Listening**
- **Needs macOS 26.** Varnick itself runs on macOS 14 and later (`platforms: [.macOS(.v14)]`). Listening uses Speech's `SpeechAnalyzer`.
- **Off at each launch.** The menu item turns it on, and so do its shortcut, `!listen` and voice mode's key. Voice mode's key turns Listening off again only when that key was what turned it on.
- **A Claude session can't turn it on.** Panel access refuses `!listen`, Return on the `!listen` row and Listening's shortcut.
- **One run.** The microphone comes in through `AVAudioEngine`. The Mac's output comes in through a Core Audio process tap, which leaves Varnick's own process out so that its voice isn't transcribed. When the microphone or the output device changes, the run ends and a new one starts a second later.
- **It has no idea of a call.** Nothing decides that a call started or ended.
  - The only call sense in Varnick is voice mode's call watch (`CallWatch`). It reads Core Audio's list of the processes that hold audio input. It leaves out Varnick's own process and the system's speech services.
  - It runs only while voice mode is on, once a second.
  - Which apps hold the microphone outside a call has never been measured (`docs/agents/where-it-breaks.md`, Listening and spoken requests).

**The transcript**
- **One file a day:** `Varnick/transcripts/<yyyy-MM-dd>.md` under Application Support.
  - Each line is `HH:mm:ss [mic|system|varnick] text`.
  - The time is on this Mac's clock, at the second the phrase's audio began.
  - Lines are only ever appended.
- **`[varnick]` lines** hold what Varnick said, a failure to listen, and voice mode's "Voice mode on." and "Voice mode off.". The voice mode lines are the existing case of a marker line in the transcript.
- **Paired Macs get the text,** once a minute. Only the day files at the top of the transcripts folder travel.

**Saved audio** (Settings › Listening › Save audio, off by default)
- **Two m4a files per run of Listening,** one for the microphone and one for the Mac's audio, in `Varnick/recordings/<yyyy-MM-dd>/` under Application Support. They are cut into 15-minute files, each named by its own start time (`HH-mm-ss-mic.m4a`, `HH-mm-ss-system.m4a`).
- **Never deleted and never sent.** Nothing in the code keeps any file out of Time Machine.
- **A file holds less audio than the wall-clock time it covers.** This was measured on the user's saved audio on 2026-10-13, in agent-lab, and the figures are kept locally. So a line's time maps into an audio file only by fitting.
- **Every way Varnick ends closes the open files first,** in 2 s at most, because an m4a that is never closed can't be read. The ways out are a quit, a restart's SIGTERM and an upgrade's relaunch. The SIGTERM handler is kept to that close and the exit. The 15-minute cut limits what a crash loses.
- **The user decided on 2026-12-01** (`transcripts-stay-on-one-mac`) that saved audio stays on the Mac that recorded it, and only text is shared.

**The screen**
- **Varnick makes no video anywhere.** Neither `Sources/` nor `Packages/` uses `SCStream`, `SCRecordingOutput`, `AVAssetWriter` or `SCContentSharingPicker`.
  - ScreenCaptureKit takes stills only, with `SCScreenshotManager.captureImage`.
  - A still is of either one window (Point at the screen's text step, and `look`'s picture) or the displays (`look` with `screen` or `display`).
- **Varnick itself never saves a picture of the screen to a file.**
  - The text step's picture is never written, logged or sent (privacy page).
  - A `look` picture goes to the session that asked, and Claude Code's transcript of that session keeps it.
  - A screen recording would be the first file of the screen that Varnick writes itself.
- **Screen Recording is asked for in one place,** the Grant button in Settings. A grant switched on after asking takes effect only after a restart.
- **Every pane's process gets Varnick's Screen Recording grant** (privacy page, Screen permissions reach every pane). So any session can already capture the screen, and any session could read a recording's files.
- **The user has three displays** (`tabs-tied-to-one-window`, 2026-12-03).
- **`Info.plist`'s microphone and system-audio strings** say that Varnick transcribes into today's transcript. A recording that keeps sound goes beyond what they say.
- **The menu bar icon has three looks:** off, listening, and voice mode (red). The privacy indicators that macOS draws are separate from it.

## Facts the options rely on

### Confirmed in the macOS 26.5 SDK's headers

- **`SCRecordingOutput`, where macOS writes the file itself, needs macOS 15.**
  - Its configuration has only three settings: the file's URL, the video codec (H.264 by default, with the others listed at run time) and the file type (MPEG-4 by default).
  - It has no bitrate, frame-rate or fragment setting. Frame rate and size come from the stream's configuration.
- **A stream takes one recording output at a time.**
  - Changing the stream's configuration during a recording stops the recording.
  - Stopping capture without removing the output finishes the file.
  - The stream's configuration decides what is recorded: the screen, system audio, the microphone.
- **System audio in a stream** (`capturesAudio`) needs macOS 13, as does leaving the app's own audio out of it (`excludesCurrentProcessAudio`).
- **The microphone in a stream** (`captureMicrophone`) needs macOS 15. It is the system's default microphone unless a device is named.
- **The stream's configuration sets** the least time between frames (`minimumFrameInterval`, 1/60 s by default), the output's width and height, and whether the cursor shows.
- **`streamDidBecomeInactive`** (macOS 15.2) reports that every window the stream was sharing has closed.
- **macOS's content picker** (`SCContentSharingPicker`, macOS 14) offers five modes: one window, several windows, one app, several apps, one display.
  - Its configuration can leave windows and apps out, and can stop the user changing the choice later.
  - It can't preselect anything.
- **`SCScreenshotManager.captureImage(contentFilter:configuration:)`** needs macOS 14.
- **`AVAssetWriter`'s `movieFragmentInterval`:** when writing is cut off, the file still opens and plays up to the last whole interval.

So the brief's claims hold. `SCRecordingOutput` and microphone capture in a stream are macOS 15 and later, and on macOS 14 the way is an `SCStream` with an `AVAssetWriter`. Anything tied to Listening runs on macOS 26, so it has both.

### From Apple's Mac User Guide (read 2026-12-07)

The pages opened on the guide's newest version, which lists macOS 27. They weren't compared with the macOS 26 version.

- **Privacy & Security › Screen & System Audio Recording** lists the apps allowed to record. An app can be allowed to record the screen and audio, or audio only.
- **Control Center's privacy dots:**
  - orange, the microphone is in use;
  - green, a camera is in use;
  - purple, system audio is being recorded.

  Only one dot shows at a time. The page says nothing of an indicator for screen capture.

### Unverified

- **What macOS shows on macOS 26 while Varnick records the screen:** a menu bar indicator of its own, or nothing beyond the dots.
- **Whether macOS asks again after some weeks** if Varnick may keep recording the screen. The privacy page already marks this "not verified".
- **Whether a file `SCRecordingOutput` was writing can still be read** after the process is killed or crashes. It has no fragment setting.
- **Whether a gap opens** when one recording output is removed and the next added, which cutting 15-minute files would mean.
- **Whose process the stream's microphone shows under** in Core Audio's process list, Varnick's or a system one. If it is a system process, the call watch would count Varnick's own recording as a call.
- **Whether the content picker works for Varnick,** which has no Dock icon, and whether a stream from the picker needs the Screen Recording grant at all.
- **Whether a moment in the file maps to the wall clock.** A screen that doesn't change sends no new frames (inferred).
- **File sizes.** Nothing was recorded.
  - At 32 kbps, Save audio comes to about 14 MB an hour per source.
  - Video at 1 Mbit/s would be about 450 MB an hour.
  - Both figures are arithmetic, not measurements. `SCRecordingOutput` doesn't let Varnick set the bitrate.
- **How long Listening runs in a day on the user's Macs.** It could run all day or only for calls; that isn't known.
- **What a Claude session can read.** Claude Code's Read tool lists images, PDFs and notebooks, and no video. This is from the tool's own description; no session was tried on a video file.

## Left to decide

These are the user's to answer, and each comes with a recommendation.

1. **What is it for?** The choices:
   - watching a call back;
   - seeing again what was shown or shared, for the user;
   - a Claude session reading the screen alongside the words. A session can read a picture file but not a video.

   Recommended: video if the user will watch it, and pictures every few seconds if a session will read it.
2. **What is recorded?** One display, all three, the call's window, or something picked at each start. Recommended: picked at each start in macOS's own picker, offering the window first.
3. **When does it start and stop?** The choices:
   - for as long as Listening runs;
   - when the user starts and stops it;
   - when Varnick notices a call and offers, and the user says yes;
   - when Varnick notices a call, without asking.

   Recommended: the user starts it. An offer can follow if starting by hand gets forgotten. Never without asking.
4. **Is the call's sound in the file?** It could be video only, with Save audio holding the sound, or the file could hold the sound too. Sound in the file keeps everyone's voice as Save audio does. Recommended: the sound goes in the file, because Save audio's files run short of the wall clock and would drift against the video.
5. **How long is it kept, and is it backed up?** It could be kept until the user deletes it, as Save audio is, or deleted after a set number of days. It could go into Time Machine or be left out. Recommended:
   - kept until the user deletes it;
   - left out of Time Machine;
   - Settings shows the folder's size.
6. **Does it ever leave the Mac?** Recommended: never, paired Macs included, by the same rule the user set for saved audio on 2026-12-01. A Claude session on the Mac can still read the files, as it can read any file.
7. **What limits a recording?** Recommended:
   - a recording stops after 3 hours, with a notice;
   - it won't start, and it stops, when free disk space is under 5 GB.
8. **What about the other people on the call?** Varnick can't tell them they are being recorded, and the rules on recording people differ by place. Recommended: the privacy page and the Settings text say so, with no prompt at every call.
9. **The name.** Recommended: Screen recording.

## Related

- **`transcript-doesnt-know-which-call`** (open, no options). Its open question 2 asks for a prompt as a call starts, and for start and end markers in the transcript. A marker line for a recording uses the same seam. Whichever is built first sets the marker's form.
- **`transcripts-stay-on-one-mac`** (closed). Its third decision keeps saved audio on the Mac that recorded it. A recordings folder beside the transcripts folder is outside what travels.
- **`listening-never-answers`** (closed). Its option 10 built the call watch, the only place Varnick notices that a call may be under way.
- **`sessions-cant-see-or-act-on-the-screen`** (options 07 and 08 shipped). `look`'s window and display pictures are the existing captures. The lead's second use, a recording tool for sessions, belongs to that problem, not this one.
- **Speaker names** (being planned in another session, not yet committed). It leans on saved audio, which is kept forever. A video of the same calls adds to what is kept.
