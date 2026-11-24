---
title: A call's transcript stays on the Mac that heard it
description: Listening writes each day's transcript to a file on the Mac it runs on. The user works on two paired Macs. A call held on one Mac is in that Mac's file only, so a Claude session on the other Mac can't find it, and the user has to say which Mac took the call or carry the file over.
impact: After a call, the user asks a session to sum it up, fill in notes from it or draft a follow-up. When the call ran on the other Mac, that session finds nothing, or finds only the calls held on its own Mac and reports the day as complete. Paired Macs already share their Claude sessions, so the gap is easy to miss.
severity: mid
evidence: The user's words on 2026-11-24 (below). Code read on 2026-11-24 at 4ded2c6. On that day the user held three calls on the Mac Studio, and a session there read all of them from that Mac's file.
status: open
---

## What the user said (2026-11-24)

> i wish my transcripts are synced/shared amongst my paired machines, so that if i held a call frmo another machine it's still available to you here

## Today

Read in the code at 4ded2c6 unless marked.

- **Where a transcript lives.** Listening appends to one file a day under the Mac's Application Support, `Varnick/transcripts/<yyyy-MM-dd>.md`, as `HH:mm:ss [mic|system|varnick] text` lines. Nothing copies it anywhere else.
- **What paired Macs share.** The peer relay answers `rows` requests for Claude sessions (their prompts and replies) and the history sync keeps them in `peer_sessions`. Transcripts aren't part of the peer protocol. "Transcript" in that code means a Claude Code session file, not Listening's.
- **Who reads the transcript.** The Transcript pane tails today's file on its own Mac. Any Claude session reads the file from disk, so it sees only the file on the Mac it runs on.
- **Two Macs, one day.** If both Macs listen on the same day, each has its own file for that date. A merged view would have to interleave them by time and say which Mac each line came from (inferred).

## Open questions

1. Should another Mac's transcript lines join this Mac's file for the day, or sit beside it (one file per Mac), with readers told where both are?
2. Are transcripts like a session's prompts, which go to paired Macs only (the rule in `sessions-tied-to-one-mac`), and never further?
3. Saved audio (Settings › Listening) is larger and private. Does it stay on its own Mac when the text is shared?
