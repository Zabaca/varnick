---
problem: transcripts-stay-on-one-mac
title: Each Mac pulls its paired Macs' transcripts once a minute into a folder per Mac, and its sessions are told where they are
summary: Recommended. Once a minute, beside the history sync, each Mac asks each paired Mac for the lines it doesn't have yet, by byte offset, with one new peer request answered from the transcripts folder alone. The copies go in a folder per Mac inside this Mac's transcripts folder, with the same file names, so this Mac's own files stay where they are. Varnick's tool server, which every Claude pane on a Mac loads, gains a paragraph of instructions saying where each Mac's transcripts are. No protocol bump, but both Macs need the new build for the text to travel. Saved audio never travels; the phone and headless hosts get nothing.
status: proposed
---

## Solution

**What travels.** Listening's day files, as text: the files named `<yyyy-MM-dd>.md` at the top of a Mac's transcripts folder, line for line as written. Never saved audio. Never a copy that a Mac holds of a third Mac's day, so a line goes one hop, from the Mac that heard it to the Macs paired with that Mac, and no further.

**How it travels.** Once a minute, the loop that runs the history sync also asks each paired Mac for its transcripts, with a new peer request, `transcripts`. The request says how many bytes this Mac already holds of each of that Mac's days. The other Mac's relay answers from its transcripts folder alone, so it answers even while that Mac's Varnick isn't running, as `rows` does from the search database. It lists every day it has with its size. For each day that has grown, it sends the lines after the held bytes, newest day first, up to about 1 MB a reply. The asking Mac appends them to its copy.

A Mac that was asleep, off or not running Varnick catches up at the first minute when both are awake and its own Varnick runs, one reply a minute until it has everything. Nothing is pushed, and the Mac that heard the call keeps no record of what the other has.

**Where the copies land.** Inside this Mac's own transcripts folder, in a folder for each paired Mac, named as Settings › Peers names that Mac, with the file names that Mac gave them:

```
transcripts/
  2026-12-01.md          what this Mac heard
  2026-11-30.md
  Mac Studio/
    2026-12-01.md        what the Mac Studio heard, copied
    2026-11-28.md
```

This Mac's own files, their names and Listening are unchanged.

**How sessions learn where they are.** Varnick's tool server, which every Claude pane on a Mac loads, gains instructions; today only the channel's server sends any. They are one paragraph: this Mac's transcripts folder; that `<date>.md` there is what this Mac heard; that each paired Mac's days are in a folder named for that Mac, with the same file names, copied about a minute behind; the line format and what each source means. A session asked about today's call lists the folder and reads each Mac's file for the day.

**The Transcript pane** stays as it is: it follows what this Mac hears, as it hears it. Its tab's file tree (the tab's Files toggle) is rooted at the transcripts folder, so a paired Mac's day already opens from there in a file pane, which reloads as the copy grows. That was read in the code, not tried.

## Trade-offs

- **Small.** One new request, read-only on the Mac that answers. There's no new state beyond the copies themselves: a copy's size is how much of that day this Mac holds.
- **A minute behind, not live.** Enough for "after the call". Following a call live from the other Mac is option 02.
- **Both Macs need the new build.** The Mac that heard the call must answer the request, and the Mac that reads must ask and tell its sessions. There's no protocol bump (ADR 0007's amendment of 2026-11-07: a new request and new optional fields are additions). So a Mac on an older build stays paired, and sessions, search, Recent and messages between the two keep working. It only answers "Unknown request", and its transcripts don't arrive until it is built from this commit.
- **Only while the Mac that heard is reachable.** If it is asleep, the copy waits for it.
- **The copies mirror the source.** A day deleted on the Mac that heard it goes from the copies at the next pull. Removing a Mac from the peer list deletes its folder here, as its prompts go today.
- **A paragraph in every session's context**, in every Claude pane on a Mac, whether or not it ever reads a transcript.
- **Only sessions in Varnick's panes are told.** A Claude session started outside Varnick learns of the folders only from what the user tells it.
- **More copies of other people's words.** What the other side of a call said now sits on every paired Mac. A session there that reads it sends it to Anthropic, as one on the Mac that heard it already can.

## User Stories

1. As the user, after a call on one Mac, I want a Claude session on my other Mac to find that call's transcript without my saying which Mac took the call or copying a file.
2. As the user, I want each Mac's lines kept in a file of their own, so that I and my sessions can tell which Mac heard what.
3. As the user, I want every Claude session in a Varnick pane to know where this Mac's transcripts are and where each paired Mac's are, without my telling it.
4. As the user, when both Macs listened on the same day, I want a session to find both days' files and read them side by side.
5. As the user, I want a Mac that was asleep, off or quit to catch up on the other Mac's days by itself once both are on.
6. As the user, I want the other Mac's lines to arrive even when Varnick isn't running on the Mac that heard them, as long as that Mac is awake.
7. As the user, I want transcripts to reach only my paired Macs: never my phone, and never a headless host.
8. As the user, I want saved audio to stay on the Mac that recorded it.
9. As the user, I want a Mac I remove from the peer list to take its transcripts off this Mac.
10. As the user, I want a day I delete on the Mac that heard it to be deleted from the copies too.
11. As the user, I want this Mac's own transcript files, their names and the Transcript pane to stay exactly as they are.
12. As the user, I want a paired Mac still on an older build to keep working for everything else, and the log not to repeat its refusal every minute.
13. As the user, I want to open a paired Mac's day from the Transcript tab's file tree and see it grow.

## Implementation Decisions

**The request.** No protocol bump.
- A new `PeerOp.transcripts`, added to `PeerProtocol.isMacsOnly`, so the relay refuses a listed device before anything is read. `make check-slots`' set of what a device is refused gains it.
- The request gains one optional field: the bytes held of each day, keyed by day name (`yyyy-MM-dd`). It lists only the days this Mac has a copy of; a day it doesn't list counts as 0.
- The reply gains one optional list, one entry for every day file the answering Mac has. Each entry gives the day name and the file's size. A day with lines to send also gives `from`, the byte offset its text starts at, and `text`. The existing `more` says the budget cut the reply.
- It is answered through the `PeerHost` seam, as `rows` is. `MacPeerHost` reads the transcripts folder in Varnick's support folder, which is where Listening writes. `HeadlessPeerHost` answers with no days. Listing and cutting the files is a type of its own in `Packages/VarnickPeer`, with Foundation only, so it builds on Linux and a package check can run it on a scratch folder.
- `MacPeerHost` refuses the request from a peer that its saved list marks as headless. `rows` isn't refused to one today. Decision 2 names the headless host, and nothing on one would ask.

**What the answering Mac sends.**
- Only files at the top of the folder whose name is a date and `.md`. A subfolder is never read, so a copy is never passed on. Neither is any other file.
- For a day longer than what is held: the bytes from the held offset up to the last line break at or before the end. Only whole lines go, so the text is always valid UTF-8. Listening writes each line in one append, but a read can still land in the middle of one.
- For a day shorter than what is held (cut or replaced by hand): the whole file, `from` 0.
- Newest day first, until about 1 MB of text. The rest waits for the next minute (`more`). A day's file is small (measured on the user's machine; figures kept locally), so a first catch-up takes a few minutes at most.
- No transcripts folder means no days: that Mac never listened. A folder that exists but can't be listed is a failure, never an empty list, because an empty list deletes the copies.
- It only reads. The relay writes no saved state.

**The pull.**
- A new `TranscriptCopies`, app side. The app's per-minute history loop (`AppDelegate.syncHistory`) starts it alongside `HistorySync.run`. The command-line `--sync` never starts it, since that run must not write into the user's Application Support.
- Sibling: `HistorySync.pullPeers`, whose filter of peers it copies: skip a Mac on another protocol (`mismatch`) and one that removed this Mac (`removedThisMac`). It also skips peers marked headless. It uses the same 15 s per request. The loop runs one sync at a time, so two pulls never overlap.
- The bytes held of a day are the size of its copy on disk. No UserDefaults key, nothing in `sessions.json` and nothing in the search database.
- It applies each reply off the main actor. For each Mac:
  - When `from` equals the copy's size, it appends the text, creating the copy owner-only if needed.
  - When `from` is 0 and the copy holds more than the day's size, it replaces the copy whole, by rename.
  - Anything else changes nothing. The next pull asks again from the copy's size.
  - It deletes a day that the answering Mac no longer lists.
- It logs a failure once per Mac until its kind changes, not every minute. That matters most for an older build, which answers "Unknown request". No transcript text is ever logged.

**The folder per Mac.**
- The folder is named after the peer: `/` and `:` are replaced, leading dots are dropped and the name is trimmed. A second paired Mac with the same name gets " 2".
- A hidden file inside the folder holds the peer's id. A Mac whose name changed has its folder renamed at the next pull. A folder whose id is no longer a paired Mac, removed here or having removed this Mac, is deleted at the next pull. Removing a Mac already starts a sync at once (`PeerManager.onRemoved`).
- A folder without that file is the user's own, and is never touched.

**Telling sessions.**
- The Mac's tool server (`ScreenMCP.answer`) passes `instructions` to `MCPServer.answer`, which already takes them for the channel's server. The text names no Mac, since the folder lists them, and gives the folder's full path. The words decide what a session is told:

> Listening's transcripts are in <folder>. `<yyyy-MM-dd>.md` there is what this Mac heard that day. Each paired Mac's days are copied into a folder named for that Mac, with the same file names, about a minute behind while both Macs are awake, so a call held on another Mac is in that Mac's folder. Each line is `HH:mm:ss [source] text`: `mic` is the user's microphone, `system` is the Mac's own audio (the other side of a call), `varnick` is what Varnick said. Times are in the time zone of the Mac that heard them.

- Only the Mac's server sends them. A headless host's `--mcp` is unchanged, since its sessions get no transcripts.
- A session reads them when it starts. A session already running learns of them at its next start (Restart pane).

**Docs that change.**
- `docs/privacy-and-security.md`:
  - **Paired Macs** gains Listening's transcripts, the text only, never saved audio.
  - **What stays on your Mac**, under Listening: written on this Mac, and copied as text to the Macs you paired.
  - **ElevenLabs** keeps "never sent" for the day's transcript. Its "stays on your Mac" becomes "stays on your Macs".
- **The guide's Listening section** gains a paragraph on the copies, the folder per Mac and the one-minute delay.
- **CONTEXT.md**, under **Transcript**: one file per day for each Mac, this Mac's own and, in a folder named for it, a copy of each paired Mac's.
- **`docs/agents/where-it-breaks.md`**:
  - Under Peers, the request's rules: refused to devices and headless peers; one hop; date-named top-level files only; a failure, never an empty list; whole lines.
  - Under Listening: copies count on the transcript staying append-only.
- **ADR 0007** gains a dated amendment beside its rule that a peer's prompts are copied: Listening's transcript text is copied too, between paired Macs only, one hop, and saved audio never.
- **Info.plist's permission strings** stay as they are. They say the transcribing happens on this Mac, which stays true.

## Testing Decisions

**No test target yet.** A package check (`make check-*`, as the other `Packages/VarnickPeer` checks are) on a scratch folder covers the pure parts:
- The answer: only date-named top-level files; subfolders ignored; whole lines only; newest first; the cut at the budget with `more`; a shorter file sent whole; no folder gives no days; a folder that can't be listed is a failure.
- Applying a reply: append, replace, skip, delete.
- Naming the folder: odd characters, two Macs with the same name.

`make check-slots` gains the request among those a device is refused.

**Build.** `make build`, and the package built on the headless host's Linux, as for any change to `Packages/VarnickPeer`.

**By hand**, after the user builds both Macs from this commit and restarts Varnick on each:
- Listening on Mac B, a few lines said. Within about a minute Mac A has `transcripts/<B's name>/<today>.md`, the same bytes as B's file (`shasum` on each).
- A Claude pane on A, restarted, asked what was said on the other Mac today, finds B's folder without being told where.
- Both Macs listening on the same day: each has its own file and a copy of the other's, and nothing is merged.
- Varnick on A quit while B listens, then started again: A's copy catches up at its next minute.
- Varnick on B quit, B awake: A still gets B's new lines.
- B renamed: its folder on A follows at the next pull.
- B removed on A: B's folder goes from A.
- A day deleted on B: its copy goes from A.
- B on the old build: A logs B's refusal once, and search, sessions, Recent and messages between them still work.
- The Transcript pane on A is unchanged. Its tab's file tree lists B's folder, and B's day opened from it grows as lines arrive.
- Save audio on on B: nothing of B's recordings appears on A.

## Out of Scope

- Following another Mac's call live (option 02).
- Merging Macs' lines into one file or one view (decision 1).
- Saved audio (decision 3).
- The phone, a headless host, or a Mac that isn't paired with the one that heard (decision 2).
- Searching transcripts, from the panel or a tool.
- Which call a transcript holds and who spoke (`transcript-doesnt-know-which-call`, `transcript-cant-tell-callers-apart`). Whatever lines those add to a day's file travel with it. A labelled copy written beside a day, as option 03 there would write, doesn't, since only date-named files travel.
- Refusing `rows` to a headless peer, which the relay allows today and no headless host asks for.

## Further Notes

**Considered, not proposed.**
- **Files side by side in one folder,** such as `2026-12-01 Mac Studio.md` beside `2026-12-01.md`. One glob finds a day. But renaming or removing a Mac touches many files, and this Mac's own file stays without a name among them. A folder per Mac keeps each Mac's files in one place.
- **A folder named by the peer's id.** Stable, but neither a session nor the user can tell which Mac it is.
- **Reading the other Mac's file through a tool when asked, with no copy.** Decision 1 puts the files beside this Mac's, and this would find nothing while the Mac that heard is asleep.
- **The Transcript pane following the copies too,** with one `tail -F` over several files. On macOS, `tail -F` prints the first lines of a file that appears after it started under the previous file's header (tried on this Mac on 2026-12-01). So a paired Mac's first lines of the day would read as this Mac's. The file tree's file pane has no such problem.
- **A `transcripts` tool instead of instructions.** Claude Code may defer an MCP tool until a search finds it, while instructions are always in context. The copies are plain files, which a session already reads with its own tools.
- **Riding inside `HistorySync.pullPeers`.** It already has the peers, but it also runs from `--sync --peers`, which must not write here, and its storing step is a search database transaction.

**Known limits.**
- A hand edit that changes earlier lines and leaves the file no shorter goes unseen, and the copy keeps the old bytes. Listening never does this. Deleting the copy fetches the day whole.
- Each Mac writes its own local time. Two Macs in different time zones write different clocks, and the instructions say so.
- A note the user keeps for Claude outside Varnick that names the folder still holds for this Mac's own files. It says nothing of the copies until the user updates it.

**Verified in the code at bbaa8f2.**
- Listening opens the day file for appending, never truncates it, and writes each line in one write.
- The relay answers `rows` from the search database alone, to a listed peer, and refuses a device (`isMacsOnly`). A headless host answers `rows` with none.
- A new request and new optional fields don't bump the protocol: an older relay answers "Unknown request".
- The history loop runs every 60 s, one sync at a time, and pulls peers' rows and pages. A removed peer starts a sync at once.
- Every Claude pane on a Mac loads the `varnick` tool server. `MCPServer.answer` takes `instructions`, which only the channel's server passes.
- The Transcript pane's folder is the transcripts folder. A tab's file tree is rooted at its focused pane's folder, and a file pane reloads when its file changes.

**Inferred, not checked.** That Claude Code puts the tool server's instructions, loaded through `--mcp-config`, in a session's context as it does the channel plugin's: both come in the same `initialize` reply. That a first catch-up takes a few minutes, from the size of the user's files.
