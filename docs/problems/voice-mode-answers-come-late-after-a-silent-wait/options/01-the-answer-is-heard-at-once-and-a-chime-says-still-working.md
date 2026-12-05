---
problem: voice-mode-answers-come-late-after-a-silent-wait
title: The Mac holds the phone's ask until there is news, and a soft chime says Claude is still working
summary: Once the Mac has taken a spoken request, the phone's ask about it waits on the Mac until something happens (the answer above all) or 8 s pass, and the phone asks again at once, so an answer is heard up to a second sooner. Past 15 s with no answer, the phone plays a short soft chime, again every 15 s, three at most. Two optional fields, no protocol bump; a page or host that doesn't know them polls once a second as today.
status: accepted
---

## Solution

Two changes to Voice mode on a Mac's Phone page.

**The answer is heard as soon as the Mac has it.** Once the Mac has taken a request and Claude is working on it, the phone's ask about that request no longer comes back at once with nothing new. The Mac holds it until there is news (the request taken by the session, the web looked up, the answer, a question for the user, a failure, the deadline) or 8 s have passed, then answers, and the phone asks again at once. So the answer reaches the phone the moment the Mac writes it, not at the next once-a-second ask: up to a second sooner, about half a second on average. Everything before "over" still polls once a second, as today.

**A soft chime says Claude is still working.** If no answer, question or end has come 15 s after the Mac took the request, the phone plays a short, soft two-note chime, and again every 15 s, three times at most (at 15, 30 and 45 s), so the 60 s deadline comes without a fourth. It stops at the answer, a question for the user, a failure, the deadline, a lost host, End, and the view closing. The state line and the exchange read as today. In Car mode it comes through the same speakers as the reply.

## Trade-offs

- **One ask held open instead of one a second.** While Claude works, a relay process waits on the Mac for up to 8 s; that is about 8 relay processes a minute instead of 60.
- **Only after the request is taken.** From "over" until the Mac takes the request, and whenever the page follows more than one segment, it polls once a second as today. That leaves the page's order rule for several segments (newest asked first, news applied oldest first) untouched, and the wait it leaves is the one the user feels least: their request line filling in, not the answer.
- **8 s, not longer,** so that no limit on the path changes: the relay gives the running Varnick 10 s, the page server gives the relay 15 s and drops an idle request at 30 s. A longer wait would save a few relay processes a minute and need three limits raised.
- **One more relay per device.** A view closed while its ask is held leaves that ask on the Mac for up to 8 s. Voice mode's relay takes three of a device at a time (a chunk, a poll, and one left by a closed view) and six in all, so End then Start again at once is never "The host is busy".
- **A chime, not words.** The Voice session says no Acknowledgement (ADR 0042: "Let me check." is Varnick's own steps'). A spoken "still working" needs a voice: the phone's own speech plays outside the audio context the Start tap unlocked and takes the phone's own audio route, untried in Car mode; a clip made on the Mac costs a render and a new event. And a sentence every 15 s is a lot to listen to while driving. The chime is made in the page, goes out the way the reply does, and costs nothing.
- **Three chimes at most.** A request that runs to the deadline hears three, then the deadline's line. Fewer would leave 30 s of silence before the deadline; more would nag.
- **Car mode's microphone hears the chime** (echo cancellation is off there), but the microphone is already held from the moment the request is taken until the reply has played, so the chime can't begin a segment.

## User Stories

1. As the user in the car, I want to hear the answer the moment the Mac has it, so that the exchange feels like a conversation.
2. As the user, I want a soft sound when a request is taking long, so that I know Varnick is still on it and hasn't dropped it.
3. As the user, I want that sound to be unlike an answer or an error, so that I don't mistake it for either.
4. As the user, I want the sound to stop as soon as the answer, a question or a failure comes, so that it never plays over the reply.
5. As the user, I want to hear it no more than three times, so that a slow request doesn't nag me.
6. As the user in Car mode, I want the chime through the car's speakers like the reply, so that I hear it over the road.
7. As the user, I want the chime never taken as something I said, so that it can't start a request.
8. As the user, I want End and then Start again right away to work, so that a held ask from the last view doesn't make the Mac say it is busy.
9. As the user, I want the page to say it lost the Mac after about as long as today, so that a restart of Varnick on the Mac isn't mistaken for a lost host, and a gone Mac isn't waited on longer.
10. As the user with a page loaded before the Mac's update, I want Voice mode to go on working as before until I reload, so that an update never breaks it mid-use.
11. As the user, I want the state line ("Working…", "Searching the web…") to read as it does today, so that what I see doesn't change.
12. As the maintainer, I want the Mac's timing line to say when the answer was written and how long its audio took to make, so that this option and option 02 can be measured.

## Implementation Decisions

- **The status ask gains an optional ask to wait.**
  - The page sends it only when it follows one segment and that segment's request has been taken (the view's asking segment). Otherwise it polls as today.
  - The page server takes it in the status query and passes it to the relay; any other value is refused as a bad query, as a bad count is.
- **The Mac's answer to a waiting status** (Voice mode's adapter, on the main actor):
  - at once when its record of the request has an event past the page's count, is finished, or is gone ("That request is gone", as today);
  - otherwise it holds the ask until the next write to that request's record (an event added, or the record finished) or the longest wait, whichever is first, then reads and answers as today.
  - The wait is woken by the write itself, never by looking again every so often: every write to the record goes through the one place that wakes it. Each wait ends once.
  - The longest wait, 8 s, is a named constant in the shared package beside the record, below the 10 s the relay gives the running Varnick for a status, so no limit on the path changes.
- **A reply to a status that asked to wait says it waited** (an optional mark the page server passes on). The page asks again at once only after a reply that says so. A reply without it (a host that ignores the ask) is taken as today's: the next ask a second after the last began. So a page newer than its host polls once a second.
- **Losing the host.** After a failed ask the page waits a second before the next, so "lost the host" still takes six failed asks in a row, at least a second apart, about as long as today. A held ask that runs into a limit on the path fails like any other.
- **The wait choice and the spacing are one pure rule** in the page's rules module, beside the segments being followed.
- **Voice mode's relay on the page server** takes three relays of a device and six in all.
- **No protocol bump; it stays 35.** One optional field on the request and one on the reply, ignored by a build that doesn't know them. Voice mode's requests go only from a host's own page server to its own running Varnick, from one build; no Mac sends them to another, and a headless host refuses them by kind before reading them (verified). ADR 0043's two amendments of 2026-10-31 took the same course.
- **The chime's timing.**
  - Counted from when the page learns the Mac took the request (its `heard` event).
  - First at 15 s, then every 15 s, three at most.
  - Only while no answer, question for the user, failure, deadline or lost host has come for that request, the mode runs and the view is open. The rule is "no answer yet", not "the request is still open", so option 02's pieces, which keep the request open after the answer, never chime.
  - A pure rule in the page's rules module: given when the request was taken, the time and what has come, whether to chime now and when next.
- **The chime's sound.** Two short rising sine notes (about 660 Hz then 880 Hz, about 150 ms each, with a soft start and end), peaking at about ten times the keep-alive tone and well under the reply's voice. Named constants, which the hand test tunes.
- **The chime's path.** Made in the page's one audio context, the one the Start tap made and resumed, never a second context or an audio element: an iPhone's browser plays only through a context unlocked by a tap, and the reply already plays this way on Android. A context that isn't running is resumed first, as the reply's play does; when it can't be, there is no chime and nothing is said.
- **The microphone's hold is unchanged.** It is held from the moment the request is taken until the reply has played and 0.5 s more, and while held every block of audio is dropped and the segment finder reset (verified), so the chime lands inside the hold.
- **The chime is not a line of the exchange and is not logged.**
- **The Mac's timing line** gains a line written when the answer is written to the record, saying how long its audio took to make and in which voice: durations and kinds only, as the log rule says.
- **What the records say** (the builder writes them):
  - **ADR 0043, an amendment dated with the build:** `voiceStatus` is no longer only polled once a second: once the request is taken, the page asks the Mac to wait for news, up to 8 s, and the phone plays a soft chime past 15 s with no answer. No protocol bump.
  - **`docs/agents/where-it-breaks.md`, Voice mode on the phone:** the held ask, its 8 s and the limits it must stay under, the three relays per device, the spacing that keeps "lost the host" at about six seconds, and the chime (one context, inside the hold, stops at the answer).

## Testing Decisions

A good test here goes through what the page decides and what the Mac answers, not how either does it.

- **The page and its server, by `bun test` in the page's folder,** as `voice.test.ts` does today ("a typed ask and a status poll", "the segments being followed", "Voice mode's own relay"):
  - the status query takes the ask to wait and refuses another value; the relay request carries it; the shaped reply keeps the waited mark;
  - the follow rule: waits only with one followed segment that is the asking one; asks again at once after a reply that waited; a second after a plain or failed one; six failures in a row lose the host, and never sooner than five seconds after the first;
  - the chime rule: none before 15 s; one at 15, 30 and 45 s; never a fourth; none after an answer, a question, a failure, the deadline or a lost host;
  - Voice mode's relay takes three of a device and six in all (the existing test, raised).
- **The shared package, by `make check-voice`,** beside the record's cases there: a read with news, a finished record and a gone one answer at once; a record with nothing new is one to wait on; the longest wait is below the relay's 10 s.
- **The waiting itself lives in the app's adapter,** which has no test target: the hand test covers it.
- **`make build`** clean with no new warnings, and every `make check-*` target clean on the merged result, as the merge rule asks; `make check-slots` still pins protocol 35.
- **By hand, on the user's phone, once the user has restarted Varnick on the build** (agents don't drive the screen, and a restart is the user's call):
  1. **Before the restart, on the running build,** ask five short spoken questions. After it, ask five more.
  2. **Measure, on the Mac,** for each: the time from the answer being written (the Mac's timing line) to the page server's access line of the status reply that carried it. Both are on the Mac's clock, and the phone's decode and play after that reply are the same before and after, so this gap is the cut. Expected: before, 0 to about 1 s (about 0.5 s on average); after, under 0.3 s each. The figures are the user's own data, so they are kept in the problem's scratch folder, and the option's Results say "measured on the user's machine; figures kept locally".
  3. **A long request** (one that sends Claude to the web, or asks for something that takes 30 s or more): a soft chime at about 15 s and again about every 15 s, none once the answer starts, three at most.
  4. **In Car mode,** in the car or on a Bluetooth speaker: the chime comes through the same speakers as the reply, and nothing is collected from it.
  5. **End during a long wait, then Start and speak at once:** the first segment is taken, with no "The host is busy".
  6. **Quit Varnick on the Mac during a wait:** the page says it lost the host after about six seconds, as today.

## Out of Scope

- Speaking the reply in pieces before its whole audio is made: option 02, built after this one.
- Barge-in, a Stop button, ending the mode when idle.
- The wait from "over" to the Mac taking the request, and the collected lines before it: they still poll once a second.
- A still-working sound for Hey Varnick at the Mac, which says its own Acknowledgements.
- A headless host, which has no Voice mode.
- Making Claude's turn itself faster, which is most of the wait.

## Further Notes

- **Accepted by the user on 2026-12-05,** relayed by the coordinator. Asked whether to make both changes (the answer heard at once, and a still-working sound), his words: "lets do both?". Later the same day, choosing from the coordinator's list: "ok from your list, lets do 3, 4, 7" (3 is this option's first change, 4 its second; 7 is option 02).
- **Siblings:**
  - the existing status ask and the page's follow loop, which this keeps and gives a wait;
  - the reply's play through the page's one audio context, which the chime follows;
  - the keep-alive tone, the page's other sound made in that context.
- **Verified in the code at b5bfd0b:**
  - the page asks once a second, one ask at a time, and loses the host after six failures in a row;
  - the relay's 10 s for a status, the page server's 15 s for a relay and its 30 s idle limit;
  - the running Varnick's socket answers each request in its own task, so a held ask doesn't hold up any other request;
  - Voice mode's requests are sent only by a host's own page server and refused by kind on a headless host;
  - the microphone is held from `heard` until the reply has played and 0.5 s more, and drops every block while held;
  - the Mac reads the answer only after Claude's turn ends, and the deadline is 60 s.
- **Inferred, not tried:**
  - that the tailnet's serve in front of the page server keeps an 8 s request open (not looked into; the page server's own 30 s is the shortest limit known on the path);
  - that the chime is audible in a car at the chosen level; the hand test tunes it.
- **Defaults this option sets, which the hand test may move:** the chime's sound, its first time (15 s), its interval (15 s) and its count (three); the longest wait (8 s).
- **Size:** a build of about an hour and a half, a review of about 45 minutes and a fix round if one is needed: about 3 hours of agent time, then the user's restart and a hand test of about 15 minutes.
- **Live:** Varnick is released. Merging to `main` releases nothing; the user restarts his own Mac onto the build for the hand test, and a release that brings it to everyone stays his word.
