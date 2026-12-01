---
title: A call's transcript stays on the Mac that heard it
description: Listening writes each day's transcript to a file on the Mac it runs on. The user works on two paired Macs. A call held on one Mac is in that Mac's file only, so a Claude session on the other Mac can't find it, and the user has to say which Mac took the call or carry the file over.
impact: After a call, the user asks a session to sum it up, fill in notes from it or draft a follow-up. When the call ran on the other Mac, that session finds nothing, or finds only the calls held on its own Mac and reports the day as complete. Paired Macs already share their Claude sessions, so the gap is easy to miss.
severity: mid
evidence: The user's words on 2026-11-24 (below) and their decisions of 2026-12-01. Code read on 2026-11-24 at 4ded2c6 and re-checked on 2026-12-01 at bbaa8f2. On 2026-11-24 the user held three calls on the Mac Studio, and a session there read all of them from that Mac's file.
status: closed
---

## What the user said (2026-11-24)

> i wish my transcripts are synced/shared amongst my paired machines, so that if i held a call frmo another machine it's still available to you here

The use: after a call on the Mac Studio, a session on the other Mac sums it up or drafts a follow-up, without anyone carrying the file over.

## Decided by the user (2026-12-01)

1. **One file per Mac, side by side.** Another Mac's lines are not merged into this Mac's day file. They sit beside it, as a file per Mac for the same date. Readers are told where each Mac's files are and which Mac each came from: any Claude session that reads transcripts, and the Transcript pane if that makes sense.
2. **Paired Macs only,** by the same rule as a session's prompts (`sessions-tied-to-one-mac`), and never further: not the phone, and not a headless host unless that is already the rule for session history.
3. **Saved audio stays on the Mac that recorded it.** Only the text is shared.

## Today

Read in the code at 4ded2c6 and re-checked at bbaa8f2 unless marked. Between the two, only the peer protocol changed here, by an optional field that didn't bump its version (still 35).

- **Where a transcript lives.** Listening appends to one file a day under the Mac's Application Support, `Varnick/transcripts/<yyyy-MM-dd>.md`, as `HH:mm:ss [mic|system|varnick] text` lines. The file is only ever appended to: it is opened for appending, never truncated, and each line is one write. Nothing copies it anywhere else.
- **What paired Macs share.** The peer relay answers `rows` requests for Claude sessions (their prompts and replies) and the history sync keeps them in `peer_sessions`. Transcripts aren't part of the peer protocol. "Transcript" in that code means a Claude Code session file, not Listening's.
- **Who gets `rows`.** The relay answers them to any peer its saved list holds, and refuses a listed device such as the phone. Only a Mac's Varnick asks for them, once a minute in its history sync. A headless host is a peer, but it answers `rows` with none and never asks for them.
- **Who reads the transcript.** The Transcript pane tails today's file on its own Mac. Any Claude session reads the file from disk, so it sees only the file on the Mac it runs on.
- **How a session finds the file.** Nothing in Varnick tells a session where the transcript is. The SessionStart hook writes a file and prints nothing to Claude. The tool server that every Claude pane on a Mac loads sends no instructions, and the channel's instructions are about messages. A session finds the file only from a note the user keeps for Claude outside Varnick, or by being told.
- **Two Macs, one day.** If both Macs listen on the same day, each has its own file for that date. A merged view would have to interleave them by time and say which Mac each line came from (inferred).
