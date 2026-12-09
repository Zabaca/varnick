---
problem: calls-keep-no-video-of-the-screen
title: When another app starts using the microphone while Listening runs, Varnick offers to record the call
summary: Builds on option 02 and comes after it. A switch, Offer to record calls, is off by default. While Listening runs, Varnick reads the call watch that voice mode already has, every 5 seconds. When an app other than Varnick has held the microphone for 10 seconds, a notice in the menu offers "Record this call? (<app>)". Choosing it opens option 02's picker, and ignoring it records nothing. A recording started this way stops 30 seconds after that app lets go of the microphone, as well as by option 02's stops. This turns "remember to start" into "say yes". On 2026-11-24 the user asked for that shape (a prompt to confirm a call is happening) for calendar labels in another problem, not for recording. Three things limit it. Which apps hold the microphone outside a call is unmeasured. The recording's own microphone may look like a call to the watch (unverified). And a call in a browser tab names the browser, not the call.
status: accepted
---

Working name: **Screen recording** (problem, Left to decide, 9).

## Solution

- **The switch.** Settings › Listening › Offer to record calls, off by default, shown only where option 02's Record Call can run.
- **Noticing a call.** While Listening runs and no recording is under way:
  - Varnick reads the call watch every 5 seconds, off the main actor;
  - an app that holds the microphone in two readings 10 seconds apart counts as a call.
- **The offer.** A notice in the menu bar menu: "Record this call? (<app's name>)".
  - Choosing it opens option 02's picker, and the recording runs as option 02's does.
  - An offer that is cleared or left alone records nothing.
  - It is withdrawn when the app lets go of the microphone.
  - One offer per call: the same app isn't offered again until it has let go for 30 seconds.
- **The extra stop.** A recording started from an offer also stops 30 seconds after the app that prompted it lets go of the microphone. The stop line says "the call ended".
- **Never without a yes.** Nothing records until the user picks something in the picker.

## Trade-offs

- **The user says yes instead of remembering to start.** Missed starts should drop, since the offer comes as the call begins (inferred).
- **The watch's guess is unmeasured.** Which apps hold the microphone without a call (a browser tab allowed the microphone, an app that keeps its input open) has never been measured. A false offer costs a click to clear. A missed call costs the recording.
- **A browser call names the browser,** and a call on a phone or another device isn't seen at all.
- **The recording's own microphone may count as a call** (unverified, problem's Facts). If the stream's microphone shows under a process other than Varnick's, the end of the call can't be told from the recording's own microphone. The 30-second stop then needs that process left out by its bundle id, once the spike has named it.
- **The watch runs whenever Listening does, with this switch on,** where today it runs only during voice mode. It costs one Core Audio read every 5 seconds (inferred small).
- **It touches the notices,** which have their own rules: a new kind of notice needs its clear and its open handled where every other kind is.

## User Stories

1. As the user, when a call starts, the menu offers to record it, and one choice and a pick start the recording.
2. As the user, when I hang up, the recording stops by itself.
3. As the user, a call I don't want recorded needs nothing from me.

## Implementation Decisions

- **The same call watch** as voice mode, with its list of what is left out. The recording's own capture is added to that list if the spike shows it under another process.
- **The offer's notice** goes through the notices' existing paths: the menu, Clear all and opening a notice each get a branch, by the rule in `docs/agents/where-it-breaks.md` (the menu bar).
- **Logging:** the bundle ids counted are logged when an offer is made, as voice mode logs them, so a false offer can be traced. Never a word of the call.
- **Settings:** one UserDefaults key, `offerToRecordCalls` (a bool; when absent, it reads off).
- **Docs:**
  - the privacy page: the watch now runs with Listening, and reads only which apps hold the microphone;
  - the guide;
  - `docs/agents/where-it-breaks.md`.

## Testing Decisions

- **Before building:** with the user's OK, the `eval` agent or the user logs the call watch's readings over a working day with Listening on (bundle ids only). That measures false and missed calls before an offer is shown.
- **Build:** `make build`.
- **By hand, after a restart:**
  - a call in a call app and a call in a browser each give one offer;
  - Yes and a pick record;
  - hanging up stops the recording within about 30 seconds;
  - clearing the offer records nothing;
  - a recording started by hand isn't stopped by the watch.

## Out of Scope

- **Starting a recording without asking.**
- **Calendar events** (`transcript-doesnt-know-which-call`, which may offer the same prompt from a calendar).
- **Naming the call in the transcript.**

## Further Notes

**Verified in the code at 973e1b8:**
- the call watch and its exclusions;
- the watch runs only in voice mode today;
- the notices' rule in `docs/agents/where-it-breaks.md`.

**Verified in the problems:** the user's words of 2026-11-24 in `transcript-doesnt-know-which-call`, "varnick automatically prompts to confirm the scheduled call is happening". That was said about labelling the transcript, not about recording. Whether the user wants the same for recordings is unverified.

**Measured 2026-12-08 (option 02, Spike results):** the recording's own microphone shows under `com.apple.replayd`, so the watch leaves that id out while a recording runs. Another app recording the screen with the microphone would show under the same id.

**Unverified:** which apps hold the microphone outside calls.
