---
title: Voice mode on the phone hears an answer later than it could, and waits in silence while Claude works
description: On a Mac's Phone page, Voice mode learns of an answer only at its next once-a-second ask, so a ready answer sits unheard for up to a second. While Claude works on a request, which can take most of the minute the phone waits, the page plays nothing but its quiet keep-alive tone, and only the state line says it is working. When the answer comes, the Mac first makes the whole reply's audio and only then sends it, text and voice together, so nothing is heard until all of it is made and downloaded.
impact: Voice mode is meant for when the user can't look at the screen, in the car above all. A long silence after "over" sounds like a dropped request, so the user repeats it, looks at the phone, or gives up; and every answer starts later than it needs to, which makes the exchange feel less like a conversation. The cost grows with how much Voice mode is used.
severity: mid
evidence: The user's choice of 2026-12-05, relayed by the coordinator. Code read at b5bfd0b (main), the researcher's pointers checked against it. Nothing is measured yet; the cuts below are estimates from the code.
status: open
---

## What the user wants

1. **The phone hears an answer as soon as the Mac has it.**
2. **A sound while Claude is still working,** once the wait passes about 15 s, until the answer or the deadline.
3. **The reply starts speaking before its whole audio is made.**

## Today

Verified in the code at b5bfd0b unless marked.

- **The page polls.** It asks the Mac about each segment it follows once a second, one ask at a time. Each ask is one short relay process: the page server, then the relay, then the running Varnick's socket, where Voice mode's adapter reads its record of the request and answers at once. An answer that is ready waits for the next ask: 0 to 1 s, about half a second on average (inferred from the loop, not measured).
- **The limits on that path.** The page server gives a relay 15 s; the relay gives the running Varnick 10 s for a status; the page server drops a request idle for 30 s. Voice mode's own relay on the page server takes two relays of a device at a time (a chunk and a poll) and four in all.
- **Losing the host.** Six failed asks in a row, about a second apart, and the page says it lost the host.
- **Who speaks these requests.** Only a host's own page server sends Voice mode's requests, to its own running Varnick, from the same build. No Mac sends them to another Mac, and a headless host refuses them by kind. A page left loaded in the phone's browser from before an update is the only older peer the Mac meets.
- **The wait.** The Mac reads the answer only after Claude's turn ends. The phone stops waiting at 60 s (the deadline) and says "That's taking a while. Check the Mac."; the turn goes on. Meanwhile the page shows "Working…" or "Searching the web…" and plays nothing but its 220 Hz keep-alive tone. The microphone is held from the moment the Mac takes the request until the reply has played and 0.5 s more.
- **The Voice session says no Acknowledgement** ("Let me check."): only Varnick's own steps do (ADR 0042).
- **The reply.** The Mac makes the answer's spoken form (two sentences at most) into audio in the Voice setting's voice and records it instead of playing it. ElevenLabs already streams it to the Mac (the pinned `eleven_flash_v2_5`, as 24 kHz PCM, handed on in 50 ms buffers), falling back to the installed voice when it fails or is quiet for 1.5 s; the installed voice also hands its audio over in buffers as it makes them. The Mac gathers all of it into one 16 kHz WAV, and only then writes the answer, text and audio together, into its record of the request. The phone then downloads it (a few hundred KB as base64), decodes it whole and plays it. So the text waits for the audio too.
- **How long the audio takes to make is not logged.** The Mac's timing line gives the whole request's time.
