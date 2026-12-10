---
problem: transcript-cant-tell-callers-apart
title: After the call, a pass over Saved audio writes a copy of the day's transcript with speakers
summary: Recommended against as the main route. This needs Save audio on, so everyone's voice is kept as sound, forever. When Listening stops, or when the user asks, Varnick runs FluidAudio's offline diarizer over the day's saved system audio. It clusters the voices over the whole call, which suits group calls better than matching line by line. It matches the clusters against the named voice prints, maps each `[system]` line to its audio, and writes a labelled copy of the day's transcript beside the original. The original is left as it is. To map lines to audio, Save audio has to start writing timing marks beside each file, because a file holds less audio than the wall-clock time it covers. Any past line can be named, which option 01 can't do. Labels come only after the pass.
status: proposed
---

## Solution

**When it runs**
- With Save audio on and **Name speakers** on, a pass runs over a run's saved system audio a minute after Listening stops, and over any earlier files of the day it hasn't done yet.
- Settings › Listening also has **Name speakers in a day**, which runs it on a chosen past day that has saved audio.
- It needs the diarizer's models, downloaded in Settings › Models as option 01's model is.

**What it does**
1. **Clusters the voices.** FluidAudio's offline diarizer reads the day's system audio, file by file. It finds who spoke when, over a whole file at once, overlap included, and groups the stretches into local speakers.
2. **Matches the clusters.** Each local speaker's voice print is matched against the named voices, as option 01 matches a line. A match takes the person's name. Unmatched voices take `Voice N` for the day, matched across the day's files by the same rule.
3. **Maps the lines.** Each `[system]` line of the day's transcript is mapped to its stretch of audio through the file's timing marks. It takes the speaker who holds most of that stretch.
4. **Writes a copy.** The labelled copy is written beside the transcript, as the day's file with `speakers` in its name, in option 01's line format. The original transcript is never touched.

**Naming.** Settings › Listening lists each day's numbered voices with the first words of a line, as option 01 does, for any day the pass has run on. Naming one saves its print to option 01's voices file and writes the day's copy again. Later passes then know the person. A day already done is done again only on request.

## Trade-offs

- **Group calls are handled better.** Clustering over the whole call sees every stretch of a voice before deciding, and the diarizer marks overlap. A line-by-line match sees one line at a time (inferred; group calls are untested either way).
- **Any past line can be named,** and a whole day can be relabelled after a new name is added. Option 01 can name only voices heard today.
- **It needs Save audio, kept on.** The privacy review of Save audio noted that its files are kept forever and are in backups. This makes keeping every call's sound a requirement for knowing who spoke. Option 01 holds a minute of audio in memory.
- **Labels come after the call,** never during it. A reader of today's transcript sees `[system]` until the pass has run, and then has to read a second file.
- **Two transcripts per day.** Every reader has to know which file to read. The Transcript pane follows the original.
- **Mapping needs new timing marks.** A saved file holds less audio than the wall-clock time it covers (827 s in 900 s, measured), and the transcript keeps only each line's second. So Save audio has to write marks from now on. Files saved before then can only be fitted, as the eval did, to within about 1.4 s, which is too loose for short lines. They are left out.
- **Heavier models.** The offline diarizer's set is about 21 MB (CC-BY-4.0), against option 01's 8 MB. It does a whole file per pass, and its time and memory inside Varnick are unmeasured.
- **Nothing changes while Listening is off.** Like option 01, it labels only what was heard. The restart gap in problem.md's "Related" is untouched.

## User Stories

1. As the user, I want a call's transcript with who said what, overlap and group calls included, after the call.
2. As the user, I want to name a voice from a call last week, and have that day relabelled.
3. As the user, I want later passes to know everyone I have named.
4. As the user, I want the original transcript left exactly as it was written.
5. As the user, I want to choose a past day and have it labelled.

## Implementation Decisions

**Timing marks**
- Save audio writes a small text file beside each m4a file, one mark per 10 s of audio: the samples written so far and the wall-clock time they were fed at.
- Marks are written on the file's own queue, never on the audio callback.
- A file without marks is skipped by the pass.

**The pass**
- It runs off the main actor at a low priority, one file at a time. It reads the m4a, decodes it to 16 kHz mono and runs FluidAudio's offline diarizer (the Community-1 set) with its models loaded from Varnick's models folder.
- Its own downloader never runs. The models download through Varnick's model download, which must create subfolders, at a pinned revision of FluidInference's Hugging Face repository.
- Matching uses option 01's comparison function, threshold and voices file. A local speaker's print is the mean of its stretches.
- **Mapping a line:** the line's second is turned into a range of samples by the marks, from the line's time to the next line's time (or 10 s on). The line takes the local speaker with the most time in that range, if that is at least half of it. Otherwise it is unlabelled.
- **The copy is written whole** to a temporary file and moved into place.
- **Done days:** a day is done once every file with marks has been read. A list of done files is kept in the voices file's folder.

**The voices file:** as in option 01, plus each day's numbered voices kept until the day's audio is deleted or the user removes them. Unlike option 01, unnamed prints outlive the day here, because naming from a past day needs them.

**Docs**
- **The privacy page:** the prints, and that this needs Save audio's files.
- **The guide:** the copy's name.
- **CONTEXT.md:** the copy as a term of its own.
- **where-it-breaks:** the marks are written on the file queue; the original transcript is never written by the pass.
- **THIRD_PARTY_NOTICES:** the diarizer's models.

## Testing Decisions

**Before building.** The `eval` agent checks that the marks would place lines within a fraction of a second, on files recorded with them.

**By hand:**
- A two-person call with Save audio on: the copy appears a minute after Listening stops, with names.
- The original transcript is unchanged, byte for byte.
- Naming a voice from a past day writes that day's copy again.
- Files from before the marks are skipped.

## Out of Scope

- **Labelling live** (option 01).
- **Re-transcribing saved audio** to split lines (option 02 does it live).
- **Fitting files that have no marks.**
- **Deleting Saved audio after a pass.** Varnick never deletes it today.

## Further Notes

**Why it is recommended against as the main route.** It makes keeping every call's sound, forever, the price of a name on a line, and it gives no names during the call. Option 01 does the common case live with a minute of audio in memory.

**What could bring it back.** If naming voices from past days matters, this pass is the way to do it. It would then come after option 01, as a tool for days already saved, not as the labeller.

**Verified in the code at a552c89:**
- Save audio's files are cut by wall-clock time while their samples run short.
- The transcript keeps only each line's second.
- The transcript file is append-only.

**Measured (the eval):** 827 s of audio in a 900 s file, and a fit to within about 1.4 s.

**Inferred:**
- that clustering a whole file beats matching line by line for groups;
- the diarizer's cost inside Varnick.
