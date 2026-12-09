---
problem: panes-cant-leave-their-tab
title: Option 01, and across machines a pane is carried, its conversation continuing on the other machine
summary: Everything option 01 does. In addition, a pane dropped into, or picked for, a tab of another machine is carried there rather than refused. A Claude pane's conversation is copied to that machine and resumed there under a new id, and the old session ends, after a question if it is working. A terminal opens fresh in the folder of the pane it lands beside, and a page at an outside address opens there. An app, a page at a local address, a file and the Transcript stay, and the drop says so. The process doesn't move, so a running turn, background work, a shell's command and uncommitted files stay behind or end. Needs a spike before it is specified for building.
status: proposed
---

## Solution

**Option 01 first, whole.** Its three slices, its move, picker, drag and rules hold as written. This option changes one thing: what a cross-machine target does.

**A cross-machine target carries the pane.**
- The picker lists another machine's tabs, marked "carried".
- The drag's ghost reads "Carry to ‹Mac›: ‹what carries›".

A pane is carried by its kind:

| Pane | Carried as | Left behind |
|---|---|---|
| **Claude** | Its conversation, copied to the target machine and resumed there under a new id, in the target tab's place | The turn if one is running, background shells and agents, teammates, the Scratch area's files, uncommitted changes in its folder. The old session ends, and its conversation stays in its tab's history on its own machine. |
| **Terminal** | A new terminal on the target machine, in the folder of the pane it lands beside | The shell, its command and its scrollback, which end |
| **Page at an outside address** | The same address opened on the target machine, which must be a Mac | Its state and its sign-in: each Mac's pages have their own profile |
| **App, page at a local address, file, Transcript** | Nothing | The drop is refused: "‹pane› stays on ‹Mac›: its ‹server / file› is there." |

**It asks first** when something would be lost:
- a Claude turn working, or background work running (Done's question);
- a terminal (⌘W's question on another machine's terminal).

**The folder on the target machine.** A Claude pane goes to the project of the same name there, as `#name` picks one. Without one it goes to the folder of the pane it lands beside, and the carried pane says which folder it is in.

**If any step fails, nothing ends.** The new pane is made only once the target machine has started it. The old one ends only after that.

## Trade-offs

- **Decision 2 holds in every direction.** Any tab gives or takes any pane, with a clear word for what is not carried.
- **It isn't a move.** What was running stops, and the conversation continues under another id on another machine. A user expecting the pane to keep running (option 03) is surprised once.
- **The conversation's earlier work refers to the old machine's paths and files.** Claude reads the history but works in the target folder, which may not hold the same changes.
- **The conversation exists on both machines after a carry,** under two ids. Search shows both, each with its machine.
- **Two new requests,** to read a conversation from its host and to write it into another. Conversations can be large, so they go in chunks, as page rows do.
- **A spike is needed** before this can be specified.
- **The most useful case may be this one:** moving work from a laptop to an always-on host before closing the lid. That is a feature of its own, and could be asked for as one.

## User Stories

1. As the user, I want to drop a Claude pane from this Mac into a tab of the always-on host, and carry on the conversation there.
2. As the user, I want to bring a paired Mac's Claude conversation into a tab here.
3. As the user, I want to be asked before a working turn or a terminal is ended by a carry.
4. As the user, I want to be told which panes can't be carried and why.
5. As the user, I want nothing ended when a carry fails.

## Implementation Decisions

**Order:** option 01's three slices, then the spike, then the carry.

**The spike**, in the problem's scratch folder, with measurements kept locally. Each question is answered by trying it, never by reading alone:
1. Copy a real conversation's transcript from one Mac to another, into Claude Code's folder for a different working folder, and start `claude --resume <id> --fork-session` there.
   - Does it load the whole conversation and take a new id?
   - What does it say about the old folder?
   - Does anything else it keeps per session (file history, to-dos, plans) matter when missing?
2. The same onto a headless host's Claude Code on Linux.
3. The size of the user's longest conversations, and the time to carry one over the peer link in chunks.

The spike's answers decide whether the carry is specified at all, and with which folder rule.

**The carry, once the spike passes.**
- **A carry is option 01's move with three steps in front:**
  1. read the conversation from its host;
  2. write it on the target machine;
  3. start it there with `--resume` and `--fork-session`, labelled for this Mac.

  Only then does the old session end, by the `end` a close sends, after the question above.
- **This Mac drives the carry.** It is in control of both tabs, the rule option 01 already checks. Neither host talks to the other.
- **A new id on the target** keeps CONTEXT.md's "a session's host never changes" true: the carried conversation is a new session there.
- **Search and Tab history** take both conversations by their own ids, each on its own machine.
- **A page is carried only to a Mac.** A headless host runs no pages (ADR 0035).
- **Two new requests,** each for a listed Mac only: the conversation read in chunks, and the conversation written. No protocol bump: an older build answers "Unknown request", read as "upgrade that host".

**State and persistence:** option 01's. The carried pane is a new pane on its new machine, saved as any pane there is.

**Several Spaces:** option 01's notes hold. A carry is between machines, never between Spaces.

## Testing Decisions

- **Option 01's checks and hand tests,** then the spike's own tries.
- **By hand, once built:**
  - a waiting Claude pane carried each way between two Macs, and to a headless host: it resumes, answers about its earlier exchanges, and the old pane is gone;
  - a working one asks first;
  - a terminal carried opens in the right folder;
  - a page carried opens at its address;
  - an app and a local page are refused with the sentence;
  - a carry that fails midway, with the target machine unreachable, ends nothing.

## Out of Scope

- Carrying files, uncommitted changes or a Scratch area's pages with a conversation.
- Carrying background work or a running turn.
- Carrying by itself when a lid closes (`closed-lid-pauses-sessions`).

## Further Notes

- **The user's decisions of 2026-12-08:** as option 01's.
- **ADR:** a carried conversation is a new session on its new host. That is a decision across machines and goes in an ADR once accepted, amending ADR 0034's "a pane moving between machines: out of scope".
- **Verified in the code at 7592938:**
  - nothing in Varnick copies a conversation between machines;
  - resuming is worked out from the folder path;
  - a headless host runs no pages.
- **Unverified:**
  - `--fork-session`, read in Claude Code's CLI reference;
  - everything the spike asks.
