---
problem: transcript-cant-tell-callers-apart
title: Each line from the Mac's audio is named live from its own audio, and unknown voices are numbered until the user names them
summary: Recommended. A new Name speakers setting in Settings › Listening is off by default. While it is on, Varnick keeps the last minute of the Mac's audio in memory. When a `[system]` line is finished, Varnick takes exactly that line's audio and makes a voice print of it on this Mac (FluidAudio's WeSpeaker model, an 8 MB download in Settings › Models). The print is compared with the voices the user has named. A match writes the line as `[system] Alex: …`, and a voice it doesn't know is written as `Voice 1:`, `Voice 2:` for the rest of the day. The user names a numbered voice in Settings › Listening. Varnick then appends a `[varnick] Voice 2 is Alex` line and writes the name from then on, so the transcript is never rewritten. Named prints are kept on this Mac only, outside backups, until the user removes them. Prints of unnamed voices are dropped when the day ends. Save audio isn't needed.
status: proposed
---

## Solution

**Turning it on.** Settings › Listening gets a **Name speakers** row below Save audio, off by default. It needs the speaker model. While the model is missing, the row links to Settings › Models, as Semantic search does while its model is missing. Settings › Models gets a **Speaker voices** row with Download, a progress bar, then Installed, or the error and Retry, as the search embedder's On this Mac row has. The download is about 8 MB. The model runs on this Mac only and has no server choice.

**What a line becomes.** With Name speakers on and the model installed, every final `[system]` line is checked before it is written:

```
14:02:11 [mic] so can we ship it friday
14:02:15 [system] Alex: friday works if the review is done
14:02:19 [system] Voice 2: I'll do the review tomorrow
14:05:40 [varnick] Voice 2 is Sam
14:05:52 [system] Sam: done by noon
14:06:03 [system] yeah
```

- **A voice the user named:** the name and a colon go before the text.
- **A voice Varnick can't place:** `Voice N:`. The number is fixed for that voice for the rest of the day, Varnick restarts included. Numbers start again at 1 each day, as the transcript's file does.
- **No label:** a line too short to judge, a line from before the model loaded, and a line whose audio is no longer held are written as they are today. So is a line whose voice has been heard only once (see "Unknown voices").
- `[mic]` and `[varnick]` lines never change.

**Naming a voice.** Settings › Listening shows a **Voices** list under the row:
- **Heard today:** each numbered voice, with the time and first words of its latest line, so the user can tell who it was, and a field to name it. A name already in the list adds this voice to that person rather than making a second one.
- **Named:** each person, with when they were last heard, and Remove. Below the list is Remove all voices.

**What naming does:**
- Varnick appends `HH:mm:ss [varnick] Voice 2 is Sam` to today's transcript and writes "Sam" on that voice's lines from then on.
- Lines already written keep `Voice 2`. The `[varnick]` line tells a reader who that was.
- Renaming a person appends the same kind of line.
- Removing a person deletes their print. Lines already written keep the name.

**Where it runs.** All on this Mac, inside Listening, while Listening runs. Nothing is sent anywhere, and nothing reads Saved audio.

## Trade-offs

- **The transcript says who spoke,** for one remote person and, line by line, for several. That is the user's ask.
- **Voice prints of other people.** While it is on, Varnick makes a voice print of every voice heard on the Mac's audio: callers, and people in videos and podcasts.
  - Unnamed prints stay on this Mac and are gone when the day ends.
  - Named ones stay until removed.
  - Some laws require a person's consent before a print of their voice is kept. Varnick can't ask them. The setting's text and the privacy page say so, and naming someone is the user's act.
- **A line holds one speaker.** Two people in one line (a quick reply with no pause) go to the closer voice, or to none. Splitting a line is option 02.
- **Recognition across calls is unmeasured.** The eval enrolled and tested each remote voice within one call. A person named on Monday may come back on Tuesday, through another call app, as a new `Voice N`. Naming that voice with the same name adds a second print, which should help (inferred).
- **Short lines go unlabelled.** A "yeah" holds too little voice to judge. Where the cut sits is set by measuring.
- **Names come late.** A voice gets its name only on lines written after the user names it. Earlier lines keep the number, with the `[varnick]` line saying who it was. In exchange, the file is never rewritten, and the Transcript pane and every reader keep working.
- **Recognition starts with each run.** A restart in the middle of a call ends Listening, and with it the labels (problem.md, "Related"). The day's numbered voices are on disk, so they keep their numbers once Listening is on again.
- **A new package and a new kind of model.** FluidAudio (Apache-2.0), with its Core ML model (CC-BY-4.0, which needs attribution). The build downloads a NeMo binary it never links. This is Varnick's first Core ML model.
- **A small cost per line.** About 18 ms per line in the eval's tool, inside Varnick unmeasured, plus about 4 MB of audio held in memory. The model loads in about 4 s, when Listening starts, and unloads 10 idle minutes after the last line.

## User Stories

1. As the user, I want each line from the other side of a call to say who said it, so I can read a call back as a conversation.
2. As the user, I want a person I named once to be named on later calls without my doing anything.
3. As the user, I want voices Varnick doesn't know to be told apart as Voice 1, Voice 2, so a group call still reads as several people.
4. As the user, I want to name a voice after hearing it, from what it said, without having set anything up before the call.
5. As the user, I want to give one person a second print when they come back unrecognised, so they are known on the next call.
6. As the user, I want the transcript's existing lines, its file and the Transcript pane to keep working as they do.
7. As the user, I want voice prints made, kept and compared only on this Mac, and never sent or synced.
8. As the user, I want to see every person whose print Varnick keeps, and to remove one or all of them.
9. As the user, I want prints of voices I never named to be gone at the end of the day.
10. As the user, I want music, game and video audio not to be named as a person I know.
11. As the user, I want it off unless I turn it on, and Listening exactly as today while it is off.
12. As the user, I want the model's download and memory to show where the other models' do.

## Implementation Decisions

**The audio of a line**
- Only while Name speakers is on, the system source's `Capture` keeps its last 60 s of converted speech-format audio in a ring in memory. That is about 4 MB at 16 kHz mono float. It is never written to disk.
- The audio callback only hands each buffer to a serial queue, as Save audio's writer does. The ring is filled on that queue. The callback runs on the tap's real-time thread, and anything more there drops system audio (`where-it-breaks.md`, Listening).
- A final result's time range is counted in samples fed to the analyzer, and the ring counts the same samples. So the line's audio is cut exactly, with no fitting to wall-clock time. That fitting is what a pass over the saved files would need. A range partly outside the ring uses what remains.
- A line whose audio is shorter than a minimum (2 s to start with, set by the measurement under Testing Decisions) gets no label.
- A line longer than 10 s is embedded in 10 s pieces, and their embeddings are averaged.
- If the speech format isn't 16 kHz mono, the line's audio is converted to it first. The model takes 16 kHz.

**The model**
- FluidAudio as a Swift package, at an exact version (0.17.4 was tested), with `traits: []`. Only its WeSpeaker embedder is used: `extractSpeakerEmbedding`.
- The comparison is Varnick's own small pure function: cosine against each print, a person's best print counting. It does what `SpeakerManager.findSpeaker` does, but lets one person keep several prints and can be tested.
- The model folder is `wespeaker_v2.mlmodelc` from Hugging Face `FluidInference/speaker-diarization-coreml`, at the eval's revision (df2625ac; the builder pins the full hash). It is downloaded through Varnick's own model download, with the sizes checked, into Varnick's models folder.
- That download must create the subfolders a compiled Core ML model has inside it. It creates only the top folder today.
- FluidAudio's own downloader never runs. The model is always loaded from Varnick's folder, as the eval did.
- The model loads off the main actor when Listening starts with Name speakers on. Lines finished before it has loaded go unlabelled. It unloads 10 minutes after its last line, as the other models do.
- **Resources:** the On-device models line names "speaker voices" while it is loaded. Its memory is Core ML's, not MLX's, so it falls in the app's other figures, not in that line's number. The row's text says so.

**Matching**
- **One threshold** for "same voice", starting at cosine 0.37, from the eval's 0.35 to 0.39 at 3 s. It is one constant, set again by the measurement under Testing Decisions.
- **A known voice:** the best named person at or above the threshold labels the line, and their last-heard date is updated.
- **Unknown voices.** Otherwise, the line is compared with today's unnamed voices.
  - At or above the threshold, it joins the best one. That voice's print becomes the running mean of its lines.
  - Below it, it starts a new candidate.
  - **A candidate gets its number only at its second line,** and its first line stays unlabelled. A lone segment of music or a video then mints no `Voice N`. The eval measured music only against enrolled voices, not against itself.
- **Naming a voice** saves its print, the mean of its lines today, under the name. Naming it with an existing name adds that print to the person, up to 5 prints each.

**Voice prints on disk**
- One file in Varnick's Application Support folder, `voices.json`, readable by the user only. It holds:
  - each named person: an id, the name, up to 5 prints (256 numbers each), when added and when last heard;
  - today's unnamed voices: number, print, count of lines, latest line's time and first words, and the day.
- The file is marked excluded from backups. It is not in `sessions.json` or UserDefaults.
- **Never sent:** not to paired Macs, the Phone page, Panel access or a model server.
- **Never logged:** no names, scores per line or line text.
- Unnamed voices from a past day are dropped whenever the file is read or written. Remove and Remove all rewrite it atomically.
- Each Mac has its own voices. Sharing them between Macs is out of scope.

**The line**
- The line becomes `HH:mm:ss [system] <name>: <text>`. The tag stays `[system]` byte for byte, so every reader that looks for it still works. A reader that takes the text gets the name as its first word.
- **Names:** trimmed, at most 40 characters, with no colon, bracket or line break. A name may not read as `Voice` and a number.
- **The naming line** is a `[varnick]` line, `Voice N is <name>`, appended when the user names a voice. So is `<old> is now <new>` on a rename.
- The transcript stays append-only. No line is ever rewritten.
- **Order:** a `[system]` line waits for its label, about 20 ms, before it is queued. Lines are already 1 to 2 s late, and the mic's lines don't wait.
- **Stopping:** a discarding stop writes nothing after Stop, labelled or not, as today.

**The setting**
- `nameSpeakers`, a UserDefaults Bool, false by default. Existing installs see no change.
- Turning it on takes effect the next time Listening starts or restarts, as Save audio does.
- Turning it off takes effect at once. Lines are no longer labelled, today's unnamed voices are deleted, and the ring is dropped. Named voices stay until removed.
- The row's detail says:
  - what it makes (a voice print of each voice on the Mac's audio, on this Mac);
  - how long prints are kept (named ones until removed, the others until the day ends);
  - that nothing is sent;
  - that some places require a person's consent before a print of their voice is kept.

**Logs:** at each stop, counts only: lines labelled with a name, with a number, and left unlabelled (too short, unknown, not loaded). The embedding time's median, and a failure's kind.

**Docs that change**
- **`docs/privacy-and-security.md`** › What stays on your Mac gains **Voice prints, only with Name speakers on**. It says:
  - what they are, and whose they are;
  - where they are kept, and that they are kept out of Time Machine;
  - how long they are kept, and how to remove them;
  - that they are never sent;
  - that names in the transcript go wherever the transcript goes (a Claude session that reads it sends it to Anthropic);
  - the consent note.
- **CONTEXT.md** gains **Voice print** and **Speaker**, and a line in **Transcript** for the name after `[system]`. Words to avoid: diarization, enrollment.
- **The guide's Listening section** gains a paragraph.
- **THIRD_PARTY_NOTICES.md** gains:
  - FluidAudio, under Swift packages;
  - the WeSpeaker model's CC-BY-4.0 attribution, under what Varnick downloads at runtime;
  - the NeMo artifact, under what the build downloads.
- **`where-it-breaks.md`** › Listening gains the rules: the ring is filled only off the callback; ring and range count the same samples; the transcript is append-only; the voices file is never sent, logged or backed up.
- **A new ADR once accepted** (0036 today). Voice prints are made and kept on this Mac only. Speakers are named in lines written after naming, never by rewriting the transcript.

## Testing Decisions

**Before building.** The `eval` agent runs the write-up's second follow-up on the saved calls of 2026-10-13: score segments cut at real `[system]` line boundaries rather than 3 s windows. That sets the minimum line length and checks the threshold on lines, music included. Music scored against itself (the candidate rule) belongs in the same run.

**No test target yet.** Once there is one, the pure parts:
- the match (best print per person, the threshold, a new candidate, the second-line rule, the running mean);
- mapping a result's range to the ring (inside, partly outside, gone);
- name cleaning;
- dropping a past day's unnamed voices.

**Build:** `make build`.

**By hand, after the user restarts Varnick** (Listening on, Name speakers on, the model installed):
- **Two people:** a call, or a video with two speakers. Their lines show `Voice 1:` and `Voice 2:` from each one's second line on.
- **Naming:** name Voice 2. A `[varnick] Voice 2 is …` line appears, and later lines carry the name. The Transcript pane follows without reprinting the file.
- **A restart mid-day:** the numbers carry on, and the named voice is still named.
- **Music, then a game:** no `Voice N` is minted, and no named person shows.
- **A short "yeah":** unlabelled.
- **Settings › Resources:** names "speaker voices" while it is loaded, and not 10 minutes after the last line.
- **Remove, then Remove all:** the person's later lines are unlabelled or numbered again, and the file holds no voices.
- **Name speakers off:** lines are exactly as today at once, and today's unnamed voices are gone from the file.
- **The model folder deleted while it runs:** lines go unlabelled, and Settings offers the download again.
- **Network off, model present:** labelling works, so the package fetches nothing.
- **The log at stop:** counts only.
- **The voices file:** its mode, and that it is excluded from backups (`tmutil isexcluded`).
- **Next day:** yesterday's unnamed voices are gone, and the numbers start at 1.
- **Across calls:** later, a person named on one call, heard on another.

## Out of Scope

- **Splitting a line** where the speaker changes, and group calls beyond one voice per line (option 02).
- **Naming a voice from a past day's line, or from Saved audio** (option 03). Here, a voice is named from what was heard today, and recognising a person needs them to speak once more.
- **Correcting one line's speaker,** and rewriting lines already written.
- **People in the room with the user,** heard through the mic: the mic is the user.
- **Sharing voices between paired Macs.**
- **Naming by voice** ("Hey Varnick, that was Sam"), a `!voices` command, and a Panel access tool.
- **Turning Listening on again after a restart** (problem.md, "Related").
- **Search over the transcript,** by speaker or otherwise.

## Further Notes

**Considered, not proposed**
- **Names from the call app.** Read the active speaker that the call app shows, through Accessibility. No voice print would be kept. But it needs the call's window and an app that exposes its speaker, works for one app at a time, and nothing was probed. Worth a probe only if voice prints are ruled out.
- **Core ML without the package.** Load the model with Core ML and pad clips as FluidAudio does. That drops the package and the NeMo download, at the cost of re-deriving the model's inputs, which the eval took from FluidAudio. FluidAudio is what the eval measured.
- **Prints in the Keychain.** Encrypted at rest beyond FileVault. But a rebuild with another signature may prompt to read them. Excluding the file from backups was preferred.
- **Rewriting earlier lines when a voice is named.** Breaks the transcript's append-only rule, and with it the Transcript pane's `tail -F`.

**For the user to confirm**
- **The line format.** `[system] Sam: text` reads like a script and keeps `[system]` intact. The other choice is `[system:Sam] text`, which is cleaner to parse but breaks every reader that matches `[system]`. There are none in Varnick's code, only the eval's scripts and anyone reading the file.
- **Unnamed voices on disk until the day ends,** so a restart keeps their numbers. The alternative keeps them in memory only, so no print of an unnamed person ever touches the disk, but every restart starts the numbers again and a voice can't be named after one.
- **Named prints kept until removed,** with last heard shown. The alternative forgets a person not heard for some days, which would silently unname them.
- **A note at the name field, not a consent checkbox.** The row's text and the privacy page carry the consent note. Naming is the user's act.

**Verified in the code at a552c89:**
- Results carry `.audioTimeRange`, counted in samples fed (`AudioClock`'s comment and its use).
- The converted buffer is shared by the analyzer and Save audio's writer, inside the source's closure.
- The transcript's single append-only queue, and the Transcript pane's `tail -F`.
- No reader of the transcript in search or Hey Varnick.
- Model downloads create only the top folder.
- The Resources models line is MLX's count.
- `saveAudio` is read when Listening starts.

**Inferred or taken from the eval, not checked:**
- the speech format being 16 kHz mono;
- FluidAudio's API names and loading from local files;
- the model's memory inside Varnick;
- that more prints per person help across calls;
- that a compiled Core ML model downloads as a folder of files at that revision.
