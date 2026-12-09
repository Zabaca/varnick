---
problem: calls-keep-no-video-of-the-screen
title: Instead of video, a picture of the picked window every few seconds when it has changed, each named by its time, beside the transcript
summary: Recommended if the screen is wanted for reading, by the user or a Claude session, rather than for watching back. It starts and stops as option 02 does, from Record Call and macOS's picker, with the same transcript lines. But in place of a video it keeps a picture of the picked window or display every 5 seconds, only when the picture has changed. The pictures are JPEGs at the size `look` sends, in a folder named for the recording, each file named by its time. A Claude session can open any of them directly and match it to transcript lines by name, which it can't do with a video. No sound is kept, and the files are smaller than video (estimated). But it isn't video. Motion and the pointer are lost, and so is anything shown for less than 5 seconds, and the call can't be watched back.
status: proposed
---

Working name: **Screen recording** (problem, Left to decide, 9), here as pictures, not video.

## Solution

- **Starting, stopping, the limits, the Fold, the transcript lines and the refusals** are all option 02's. The start line names a folder, not a file.
- **What is kept:**
  - every 5 seconds, a picture of the picked content, scaled to 1,568 pixels on the long side (the size `look` sends, which Claude reads without shrinking it again);
  - saved as JPEG at `look`'s quality;
  - only when it differs from the last picture kept.
- **Where:** a folder `<HH-mm-ss>-screen` in the day's recordings folder, named by when the recording started. Each picture is named `<HH-mm-ss>.jpg` by its own time on this Mac's clock, so a picture and a transcript line of the same second share a time.
- **No sound,** so none of option 02's sound decisions apply. Listening's transcript holds the words, and Save audio the sound if it is on.
- **Kept** as option 02's are: until deleted, never sent, left out of Time Machine, with the folder's size in Settings.

## Trade-offs

- **A Claude session can read it.** Claude Code's Read tool opens JPEGs (problem's Facts). "What was on the screen when they said X" is one file away, found by the line's time.
- **Smaller than video, and no sound kept.** A JPEG at that size is believed to be a few hundred KB. At most one every 5 seconds, and only on change, so a still slide costs one picture (estimated, unmeasured).
- **It isn't video.** Motion, the pointer and anything shown for less than 5 seconds are lost, and the call can't be watched back. That may not be what the user asked for: they said "video" (via the lead's wording) and "screen recording".
- **The change test is a guess.** A camera tile moving in the call's window counts as a change and keeps nearly every picture. Recording a shared-screen area, or raising the threshold, are tuning questions.
- **The capture is the one Varnick already has.** It is `look`'s screenshot path (macOS 14), with no stream, no asset writer, and no file left half-written by a kill, since each JPEG is written whole.

## User Stories

1. As the user, I ask a session "what was on the screen when they talked about pricing", and it opens the picture at that line's time.
2. As the user, I scroll a call's pictures like a contact sheet, each named by its time.
3. As the user, a call where a slide stayed up for ten minutes keeps one picture of it.

## Implementation Decisions

- **The capture** is the screenshot call `look` uses, given the filter the picker returned. One capture every 5 seconds, on a timer off the main actor, which skips a tick while the last capture is still running.
- **Changed or not:** a tiny greyscale copy of each picture is compared with the last one kept, and the picture is kept when the mean difference is over a threshold. The threshold is set by the hand test.
- **Each JPEG is written whole** to a temporary name and moved into place. A kill loses at most the picture being written, so no exit handling is needed beyond stopping the timer.
- **Exits:** the timer stops at a quit and a restart, with nothing to close. The SIGTERM handler is unchanged.
- **Docs:** the same set as option 02. `Info.plist` doesn't change, since no new sound is kept.

## Testing Decisions

- **Build:** `make build`.
- **By hand, after a restart:**
  - a call with a shared slide that changes three times gives about three pictures for that stretch, plus the faces' changes;
  - a session given the transcript and the folder finds the picture for a line;
  - a restart mid-recording leaves every finished picture readable;
  - the MB per hour is noted for a call with cameras on and one without.

## Out of Scope

- **Video and sound** (option 02).
- **Reading text from the pictures** (Point at the screen's text step could, later).
- **Deleting pictures.**

## Further Notes

**Verified in the code at 973e1b8:**
- `look`'s screenshot capture of a window and of displays;
- its long side of 1,568 pixels and JPEG quality 0.8.

**Verified in the SDK's headers:** the screenshot call with a filter (macOS 14).

**Verified in Claude Code's Read tool description:** it reads images and lists no video.

**Inferred:** the sizes, and that the picker's filter works with the screenshot call as it does with a stream.

**What could make it the first choice:** the user's answer to the problem's Left to decide, 1. If a session is to read the screen alongside the words, this does it with the least kept.
