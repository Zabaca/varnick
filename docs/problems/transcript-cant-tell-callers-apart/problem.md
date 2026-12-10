---
title: Listening's transcript can't say who is talking on a call
description: Listening writes everything it hears from the Mac's audio as `[system]` lines. On a call, the user's own words are `[mic]` lines, and everyone on the other side is `[system]`, whether that is one person or several. Nothing in a line tells one remote person from another, or a caller from a video playing.
impact: Once more than one other person speaks, a call's transcript can't be read back as a conversation. Who asked for what and who agreed to it are lost, and a reader has to guess, whether that is the user or a Claude session asked to sum the call up. Save audio was added to collect calls for this. The audio is piling up, kept forever and included in backups, and nothing uses it yet.
severity: mid
evidence: The user's words on a call on 2026-10-13 (below). The code was read on 2026-10-14 at a552c89. An eval on 2026-10-13 in agent-lab, `experiments/2026-10-13-speaker-id-saved-audio` (commit 9f75407), ran on the user's saved audio from that day; its per-segment figures and the audio stay on the user's machine. Save audio's privacy review of 2026-10-12, relayed by the coordinator.
status: open
---

## What the user said (2026-10-13)

On a call, about the transcript:

> if this were a meeting with multiple people on the other side … they all show up as system … it can't differentiate you or another person

The mic is the user. Only `[system]` lines need a speaker.

## Today

All of this was read in the code at a552c89 unless marked.

**Listening**
- One run of Listening has two `SpeechAnalyzer`s with Apple's `SpeechTranscriber`. One takes the mic, through `AVAudioEngine`. The other takes the Mac's output, through a Core Audio process tap. Each converts its audio to the speech model's format before feeding it. The eval read that format as 16 kHz mono.
- The tap leaves Varnick's own process out, so its spoken answers and wake sound are never `[system]` lines.
- Each final result becomes one line, `HH:mm:ss [source] text`. The sources are `mic`, `system` and `varnick`; a `varnick` line is an answer Varnick spoke or a failure to listen. Nothing anywhere names a speaker.
- Each result comes with the time range of its audio (`.audioTimeRange` is asked for). The range is counted in samples fed to that analyzer. Varnick uses it only to date the line, through `AudioClock`, and the line keeps only the second it began. Finals arrive 1 to 2 s after their audio.
- Listening is off at each launch. Only the menu item, its shortcut and `!listen` turn it on. Nothing turns it on again after a restart.

**The transcript**
- One file a day under Application Support, `Varnick/transcripts/<yyyy-MM-dd>.md`. Lines are only ever appended: the file is opened for appending, never truncated, and both sources write through one queue.
- **Readers in Varnick:** only the Transcript pane (`!transcript`, the menu bar), which runs `tail -n 200 -F` on today's file. Search doesn't index the transcript. Hey Varnick doesn't read it; it takes the mic's results directly.
- **Readers outside Varnick:** any Claude session can read the file. With Panel access on, a session can read the text on a terminal pane's screen, and the Transcript pane is a terminal (inferred). The eval's scripts find calls by the times of `[system]` lines.

**Save audio** (Settings › Listening, off by default, since 2026-10-12)
- While Listening runs, it writes the mic's and the Mac's audio to m4a files, the converted speech-format audio at 32 kbps AAC. A run's files are cut every 15 minutes, under `Varnick/recordings/<day>/`.
- Varnick never deletes them and never sends them. Nothing excludes them from Time Machine; no file of Varnick's is excluded. The privacy review noted both.
- **A file holds less audio than the wall-clock time it covers.** The eval measured 827 s of audio in a 900 s segment. Its guess is that the tap drops frames evenly (not checked). So a line's time maps to a place in the file only by fitting. The eval fitted speech activity to line times, and every region landed within about 1.4 s of a `[system]` line.

**Models**
- Each on-device model downloads from Hugging Face at a pinned revision, when the user asks in Settings › Models. Download, a progress bar, then Installed, or the error and Retry. Files go into a `.partial` folder that is moved into place once every size checks out.
- That download creates only the model's top folder, so a file inside a subfolder would fail to land (inferred from the code; not tried).
- Each model unloads 10 minutes after its last use.
- Varnick has no Core ML model and no Core ML code today. Its models are MLX.

**Resources** (memory-use-is-invisible, option 01, shipped). The app's On-device models line is MLX's own count, in use plus cached, with the names of the models loaded. Memory a Core ML model holds would not be in that figure.

## Measured (2026-10-13)

Carried out by the `eval` agent in agent-lab, on that day's saved audio: one call with one remote caller, a second call with another, the user's mic in both, a stretch of music and a stretch of radio and game audio. Who was on which call came from the user. Figures for segments and voices stay on the user's machine.

| What | Result |
|---|---|
| Apple AAC at 32 kbps alone | moves speaker scores by about 0.01: the format isn't the problem |
| FluidAudio's WeSpeaker ResNet34 (Core ML), 3 s segments | every segment of both remote callers and of the user went to the right person; smallest margins 0.12 to 0.37 |
| Same model, music and radio or game audio | highest score 0.22, against 0.39 for the lowest real segment, at 3 s |
| A cosine threshold of about 0.35 to 0.39 at 3 s | rejects every music and game window and keeps every real segment |
| Speed | about 18 ms a segment with Core ML on all compute units, 96 ms on CPU alone, about 4 s for the first load, in a command-line tool outside Varnick |
| TitaNet-Large, through sherpa-onnx | ties WeSpeaker on the same segments; it isn't shipped as Core ML |

**The package, as the eval read it:**
- FluidAudio is Apache-2.0 and actively maintained. v0.17.4 was tested; v0.17.7 was out by 2026-10-08.
- Its WeSpeaker embedder is 7.9 MB and CC-BY-4.0, so it needs attribution.
- It enrolls and scores voices: `DiarizerManager.extractSpeakerEmbedding(from:)` pads a clip to 10 s and returns a 256-number embedding. `SpeakerManager`'s `initializeKnownSpeakers` and `findSpeaker` then score it by cosine distance.
- It also ships pyannote segmentation-3.0 (5.8 MB, MIT), for splitting the voices in one stream, and an offline diarizer set (about 21 MB, CC-BY-4.0).
- By default it links a prebuilt NeMo binary framework. `traits: []` keeps that out of the link, but SwiftPM still downloads it.

**What the evidence doesn't cover:**
- **Few voices.** There were three voices, two of them remote and one per call. Similar voices weren't tested.
- **One call each.** Each remote voice was enrolled and tested within the same call. Only the user's test crossed sessions. The same person on another day or another call app is untested.
- **Clean segments.** The tests used 3 s segments of speech, not real `[system]` lines, which can be shorter or hold two people.
- **No group calls.** Overlapping remote voices in one stream are untested.
- **Not inside Varnick.** Its speed inside Varnick and the compute unit Core ML picks weren't checked.

## Related

- **Listening is off after every restart, and the user restarts Varnick often.** A third call on 2026-10-13 went untranscribed, likely because of this (unverified). Any labelling stops with Listening, and whatever it holds only in memory is lost at a restart. That gap is worth a problem of its own and isn't solved here.
- **Voice prints are biometric data.** A print of a voice can identify the person it came from, and some laws require that person's consent before one is kept. Today Varnick makes none. `docs/privacy-and-security.md` says what stays on the Mac and what leaves it, and it would have to say this too.
- **`memory-use-is-invisible`.** The Resources view is where a new model's memory should show.
