---
problem: voice-mode-answers-come-late-after-a-silent-wait
title: The reply's voice comes to the phone in pieces as the Mac makes it, and the first plays at once
summary: When Claude's answer is read, the phone gets its text at once and its voice in pieces as the Mac makes it, over option 01's held ask, and starts playing the first piece while the rest is made. Both voices already hand the Mac their audio as they make it; today the Mac gathers it all first. Cuts only the making and the download of the audio, probably about a second on ElevenLabs and less on the installed voice, unmeasured. A page that doesn't ask for pieces gets the whole reply as today. Built after option 01.
status: accepted
---

## Solution

**The reply starts speaking before its whole audio is made.** When the Mac reads Claude's answer, the phone gets the answer's text at once, and then its voice in pieces as the Mac makes it: the first piece once about half a second of audio is made, then about a second at a time, and the rest at the end. The phone plays the first piece as it arrives and each next one right where the one before ends. Both voices make audio faster than it plays, so the pieces should keep ahead and play as one.

The pieces come over option 01's held ask: each of the phone's asks is answered as soon as a piece is there, and pieces made faster than the phone asks come together in one reply.

**Both voices already give pieces.** ElevenLabs streams the audio to the Mac (the pinned `eleven_flash_v2_5`, from its stream endpoint) and the installed voice hands it over in buffers as it makes them; today the Mac only waits for all of it before sending. Nothing is split into sentences: one ElevenLabs request per answer, as today, so the voice and the cost are unchanged.

**What it gains, honestly.** Claude's turn is most of the wait, and the Mac reads the answer only when the turn ends; this leaves that untouched. It cuts only the time to make the whole audio and to download it: probably about a second on ElevenLabs, less on the installed voice, which makes two sentences quickly. Unmeasured; the hand test measures it. The answer's words also show as soon as it is read, where today they wait for the audio.

**The microphone stays held** until the last piece has played and 0.5 s more, as it is today after the whole reply.

**A page that doesn't ask for pieces gets the whole reply,** text and one WAV together, as today; so does a page talking to a Mac that doesn't know pieces.

## Trade-offs

- **Pieces through the held ask, not a stream.** Nothing new stays open on the Mac (ADR 0043 chose short relay requests over a streaming channel). A piece costs one relay round, so the first is heard about one round after it is made; later ones batch when they come faster than the phone asks.
- **A late piece is a gap.** A piece that arrives after the one before has ended starts at once, so the gap is silence over the keep-alive tone. Both voices make audio faster than it plays, so this should be rare; untried.
- **Joins.** Each piece is decoded on its own and starts exactly where the last ends; whether a join can be heard is untried, and the hand test listens for it.
- **ElevenLabs failing part way.** Today a failure falls back to the installed voice for the whole reply. Before the first piece has gone, it still does. After, starting again in the other voice would repeat the start, so the voice stops where it was and the page says the rest of it didn't come and the words are above.
- **The same cap.** A reply's audio, all pieces together, stays under today's limit (about 20 s). A longer one plays up to the limit and the page says the rest is in the text; today such a reply is not heard at all. The spoken form is two sentences, so this is rare.
- **The words lead the voice** on screen by up to a second, where today they come together.

## User Stories

1. As the user in the car, I want the reply to start speaking as soon as its first words are made, so that I wait less after Claude is done.
2. As the user, I want the reply to sound as one piece of speech, so that the pieces aren't noticeable.
3. As the user, I want to see the answer's words as soon as the Mac has them, so that a glance at the screen gives the answer even before the voice.
4. As the user, I want the microphone to stay closed until the reply has finished playing, so that Varnick never hears itself as my next request.
5. As the user, I want the same voice as today, ElevenLabs or the installed one, so that nothing about how it sounds changes.
6. As the user, I want no new cost, so that streaming doesn't spend more of the ElevenLabs allowance.
7. As the user, I want a reply whose ElevenLabs voice fails part way to stop cleanly and say so, so that I don't hear the start twice in two voices.
8. As the user, I want an ElevenLabs failure before any audio to fall back to the installed voice as today, so that I still hear the answer.
9. As the user with a page loaded before the update, I want the whole reply played as today, so that an update never breaks Voice mode mid-use.
10. As the user, I want a very long reply to play what fits and say the rest is in the text, so that I know it didn't just stop.
11. As the user, I want no "still working" chime once the answer has come, so that nothing plays over or between the pieces.
12. As the maintainer, I want the Mac's timing line to say when the first and the last piece were made, and in which voice, so that the gain can be measured.

## Implementation Decisions

- **The page asks for pieces.** Its status asks carry an optional mark saying it plays pieces; the page server passes it on; the Mac's record of the request remembers it. When the answer is read, the Mac sends pieces only to a request so marked, and the whole WAV as today otherwise.
- **The events, with pieces.**
  - The answer event comes at once, with the text and the spoken form and a mark that its voice follows in pieces. With that mark, the answer no longer ends the request.
  - A piece event for each piece, in order, each a small 16 kHz mono WAV, the same form as today's reply, so the page decodes it the way it already does.
  - The last piece is marked last and ends the request; it is also marked when the voice was cut at the cap or stopped by a failure. A reply with no audio at all ends with a last piece that has none, and the page shows the text alone, as today.
  - Whether an event ends the request is decided in the shared package, from its kind and these marks.
- **The reply's recorder hands out pieces as it fills.** Both voices already fill it; it gives the first piece at about 0.5 s of audio, then about 1 s each, and the rest at the end. Named constants. The total stays under today's reply cap.
- **ElevenLabs falls back to the installed voice only before the first piece has gone.**
- **The record keeps pieces as events,** so the page's count and the Mac's next work as today. A reply carrying every piece of the largest reply fits a reply line, since the total is under today's one-WAV cap.
- **The deadline is the turn's.** The pieces come after the answer, so the 60 s deadline never cuts them, and the request's own end ("The request ended.") comes only after the last piece.
- **The page.**
  - An answer with the pieces mark puts its text in the exchange and goes to Speaking, with the request still open.
  - Each piece is decoded and set to start, on the page's one audio context (the one the Start tap unlocked), where the one before ends, or at once if that time has passed.
  - At the last piece the request is over; the microphone is let go 0.5 s after the last piece ends, and the state goes back to Listening then.
  - A piece that can't be decoded is skipped, and the page says once that the reply's voice couldn't play and its words are above.
  - An answer with its whole audio (a host that doesn't know pieces) plays as today.
  - The page keeps following the request through its pieces with option 01's held ask; option 01's chime rule ("no answer yet") never chimes after the answer.
  - Where each piece starts and when the microphone is let go are one pure rule in the page's rules module.
- **The page server** keeps the new event kind, its audio (under the same per-event limit as today's answer) and its marks, and drops a kind it doesn't know, as today.
- **The Mac's timing line** gains, for a reply in pieces, the time from the answer read to the first piece and to the last, the number of pieces and the voice: durations, counts and kinds only.
- **No protocol bump; it stays 35.** One optional mark on the status ask, optional marks on events, and one new event kind. The new kind travels only from a running Varnick to its own relay and page server, from one build (the relay link is moved to the running build at each launch, and the page server is restarted on a new build); no Mac sends Voice mode's requests to another and a headless host refuses them. A page loaded before the update never asks for pieces and skips a kind it doesn't know. This is the course of ADR 0043's amendments of 2026-10-31, at the user's word for ADR 0040's.
- **What the records say** (the builder writes them):
  - **ADR 0043, an amendment dated with the build:** the reply comes back as its text at once and its voice in pieces, over the held ask, for a page that asks for them; the whole WAV otherwise. No protocol bump.
  - **`docs/agents/where-it-breaks.md`, Voice mode on the phone:** the pieces, the answer that no longer ends a request with the mark, the fallback only before the first piece, the cap across all pieces, and the hold until the last piece plus 0.5 s.
- **Built after option 01,** which it needs: without the held ask, each piece would wait up to a second for the next poll, which would undo the gain. The two touch the same files.

## Testing Decisions

A good test here goes through what the Mac's record and recorder give and what the page decides, not how.

- **The shared package, by `make check-voice`,** beside the record's cases there:
  - the recorder's pieces: the first at its threshold, the next ones' sizes, the rest at the end, the total under the cap, and the cut mark past it;
  - an answer with the pieces mark doesn't end the record and the last piece does; an event after the last is dropped;
  - a read carrying every piece of the largest reply fits a reply line;
  - a record not marked gets the whole WAV.
- **The page and its server, by `bun test` in the page's folder,** as `voice.test.ts` does today ("what the host said", "the view the host's events make"):
  - the server keeps the piece kind, its audio and its marks, and drops an over-long piece;
  - the view: an answer with the mark goes to Speaking with the request open; pieces queue in order; the last ends it; an answer with its whole audio still plays;
  - the timing rule: where each piece starts, and the microphone let go 0.5 s after the last ends;
  - no chime after the answer.
- **`make build`** clean with no new warnings, and every `make check-*` target clean on the merged result.
- **By hand, on the user's phone, once the user has restarted Varnick on the build,** on option 01's build first for the before and this one after:
  1. **Measure, on the Mac,** for five spoken requests per voice (ElevenLabs on, then off for the installed voice): the time from the answer being read to the page server's access line of the status reply that carried its first audio (before: the whole WAV; after: the first piece), from the Mac's timing line and that access line, on the Mac's clock. The phone decodes a small piece faster than a whole WAV, so the cut it hears is at least this. Expected: about a second less on ElevenLabs, less on the installed voice; unmeasured until then. The figures go in the problem's scratch folder, as in option 01.
  2. **By ear:** the reply sounds as one, with no gap or click between pieces, on the phone's speaker and in Car mode.
  3. **Speak during the reply:** nothing is collected until about half a second after it ends.
  4. **A Mac on an older build than the page** isn't something a user meets, so it is covered by the tests (the whole answer still plays), not by hand.

## Out of Scope

- Speaking before Claude's turn ends: the Mac reads the answer only then, so the turn's time is untouched.
- Splitting the answer into sentences for the voice.
- A streaming channel (a websocket relay) for the audio.
- Barge-in, a Stop button, ending the mode when idle.
- Hey Varnick at the Mac, which already plays ElevenLabs' audio as it streams.
- A headless host, which has no Voice mode.

## Further Notes

- **Accepted by the user on 2026-12-05,** relayed by the coordinator, choosing from the coordinator's list, his words: "ok from your list, lets do 3, 4, 7" (7 is this option: start speaking before the whole answer is ready; 3 and 4 are option 01).
- **Siblings:**
  - option 01's held ask, which carries the pieces;
  - the reply's recorder, which both voices already fill as they make audio, and which this has hand out what it has;
  - the page's reply play through its one audio context, which each piece follows.
- **Verified in the code at b5bfd0b:**
  - ElevenLabs is read from its stream endpoint byte by byte and handed on in 50 ms buffers, and the installed voice's audio arrives by a callback per buffer;
  - the Mac writes the answer, text and audio together, only once the whole WAV is made;
  - the reply's audio cap and the reply line's limit;
  - an ElevenLabs failure or 1.5 s of quiet falls back to the installed voice;
  - the relay link is moved to the running build at each launch and the page server is restarted when its files change, so neither is older than the running Varnick that writes the replies (the relay can be newer, before a restart, and reads the old kinds).
- **Inferred, not tried:**
  - how soon the first audio comes from each voice, and how long the whole takes, so the size of the gain;
  - that pieces keep ahead of playback over the phone's network;
  - that joins between separately decoded pieces can't be heard.
- **Defaults this option sets, which the hand test may move:** the first piece at about 0.5 s of audio and the rest at about 1 s.
- **Size:** a build of about three hours, a review of about 45 minutes and a fix round if one is needed: about 5 hours of agent time, after option 01 is merged, then the user's restart and a hand test of about 20 minutes on both voices.
- **Live:** as option 01. Merging releases nothing; a release stays the user's word.
