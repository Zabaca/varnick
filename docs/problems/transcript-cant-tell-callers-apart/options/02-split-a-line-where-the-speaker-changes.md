---
problem: transcript-cant-tell-callers-apart
title: Group calls, a line from the Mac's audio is split where the speaker changes
summary: Built on option 01, and recommended only after it, once a real group call in Saved audio shows how often one `[system]` line holds two people. Each finished `[system]` line long enough to hold two voices is also run through pyannote's segmentation model, which FluidAudio ships (5.8 MB, MIT). Where the model finds a change of speaker, the line is cut at the nearest word boundary, using the word times the transcriber already gives. Each piece is matched as option 01 matches a line, and written as a line of its own with its own time and name. Overlapping speech stays with whoever began the stretch. It adds a second model and a second pass per line, and group calls are untested.
status: proposed
---

## Solution

Everything in option 01 stands: the setting, the voice prints, the names, `Voice N`, the line format, and the transcript staying append-only. This adds one step to a `[system]` line before it is matched.

- **Checking a line.** A line whose audio is at least twice option 01's minimum (4 s to start with) is run through the segmentation model. The model marks which stretches of the audio belong to which local speaker, and where two overlap.
- **One speaker:** the line goes on exactly as in option 01.
- **Two or more:**
  - **Cutting.** The line is cut at each change, at the word whose time range is closest to it. The transcriber gives a time range for each word, and Varnick already asks for them.
  - **Matching.** Each piece long enough to judge is matched on its own audio. A piece too short to judge takes the speaker of a neighbouring piece only if the model says it is the same local speaker. Otherwise it is unlabelled.
  - **Writing.** Each piece is written as its own line, dated by its first word.

```
14:02:15 [system] Alex: friday works if the review is done
14:02:18 [system] Voice 2: I can do it tomorrow
```

**Overlap.** Where two people talk at once, the transcriber writes one stream of words and gives no way to tell whose they are. The overlapping words stay with the piece in which they begin.

## Trade-offs

- **Fast exchanges in a group call read correctly.** Without this, a reply with no pause before it is written into the previous speaker's line, under that speaker's name.
- **How much this buys is unknown.** How often a `[system]` line holds two people has not been measured. The transcriber ends a line at a pause, and a change of speaker usually comes with one (inferred). If mixed lines are rare, this is a second model for little.
- **A second model and a second pass.** 5.8 MB more to download, and a segmentation pass on each long line. Its cost inside Varnick is unmeasured.
- **Cuts land on words, not on the model's boundary.** A cut can move a word to the wrong side. The word times are from Apple's documentation, not checked on Varnick's output.
- **More, shorter lines.** Short pieces are harder to name, so more go unlabelled.
- **Overlapping speech is never split.** Its words go to one person.

## User Stories

1. As the user, I want a quick reply from a second person in a group call written as their line, not inside the first person's.
2. As the user, I want each piece of a split line to carry its own time, so the transcript still reads in order.
3. As the user, I want a line from one person to come through exactly as option 01 writes it.
4. As the user, I want a piece Varnick can't judge left unlabelled rather than given a wrong name.

## Implementation Decisions

**The model**
- pyannote segmentation-3.0, as FluidAudio ships it as Core ML, from the same Hugging Face repository and revision as option 01's model. It is listed in the same Settings › Models row, which then downloads both models; the row's size grows to about 14 MB.
- It loads and unloads with option 01's model, and the Resources line names both while loaded.
- Only the segmentation is used. Splitting a line and matching its pieces are Varnick's own, so option 01's comparison function serves both. FluidAudio's streaming diarizer and its speaker tracking are not used: tracking speakers is option 01's job.

**Running it**
- Only on a `[system]` line whose audio is at least twice the minimum, cut from option 01's ring by the line's own sample range.
- The model takes 10 s windows; a longer line is run in overlapping windows.
- A change of speaker counts only where the new speaker lasts at least the minimum, so a cough or a "mm" never cuts a line.

**Cutting**
- **The cut:** each change maps to the word whose time range is nearest to it.
- **The words:** they come from the runs of the result's attributed text and their `audioTimeRange`. That is the attribute option 01 already relies on for the line's range, here read per word.
- **The pieces:** each keeps its words' text, joined as the transcriber gave them, and starts at its first word's time. A piece with no words is dropped.
- **Writing:** the pieces are written in order, through the transcript's one queue, before the next result.

**Matching the pieces.** As option 01 matches a line, with its threshold, its candidates and its second-line rule. Two pieces that the segmentation calls the same local speaker are averaged before matching, so a person who speaks twice in one line is matched once.

**Logs:** option 01's counts at stop, plus the number of lines split and the pieces they made. No text, names or times.

**Docs:** option 01's, plus a sentence in the guide and the privacy page saying a line can be split. THIRD_PARTY_NOTICES gains the segmentation model (MIT), and where-it-breaks gains the rule that a split's pieces are written in order through the one queue.

## Testing Decisions

**Before building.** The `eval` agent runs the write-up's first follow-up on a real group call in Saved audio: at least three remote voices, enrolled from one call and tested on another. It counts how many `[system]` lines hold more than one speaker. Fewer than about one line in twenty argues for leaving this unbuilt.

**No test target yet.** Once there is one:
- mapping changes to words (a change between words, inside a word, at a line's edges);
- the minimum stretch rule;
- piece dating;
- merging pieces of one local speaker.

**By hand:**
- In a group call, or a recording of one played through the Mac, a fast reply comes out as its own line under its own label.
- A single speaker's long line is not split.
- Talking over each other leaves the overlap with one person.
- The Transcript pane shows the pieces in order.

## Out of Scope

- **Splitting overlapping speech** between two people.
- **Splitting `[mic]` lines.**
- **FluidAudio's streaming or offline diarizer** as the whole pipeline.
- **Correcting a cut by hand.**

## Further Notes

**Recommended only after option 01,** and only once the measurement above shows mixed lines are common enough.

**Verified in the code at a552c89:** Listening asks for `.audioTimeRange` and today uses only the result's overall range.

**Inferred, not checked:**
- that the attributed text carries a range per word;
- that a change of speaker usually comes with a pause the transcriber ends a line at;
- that the segmentation model comes as a folder of files at that revision.
