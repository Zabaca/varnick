---
problem: closed-panes-leave-their-processes-running
title: Varnick ends by itself whatever still names an ended pane
summary: When a pane ends, and at every launch, Varnick ends without asking every process that carries the name of a Claude or an app pane's zmx session that no longer runs, except what is in a zmx, tmux or screen session, what was started with nohup, and an app with a Dock icon with its tree. Nothing for the user to look at, and it ends some things that were meant to stay.
status: in-progress
---

## Solution

Builds on option 01, which ends a pane's tree. This option ends what had left that tree before the pane ended and still runs: a command a Claude session put in the background, a daemon a tool started for itself, everything under a `claude` that exited or crashed by itself.

**What is ended.** Every process of this account whose environment says it was started in a Claude pane or an app pane of this Mac, and whose pane's zmx session no longer runs, with everything under it: TERM, then KILL a second later, as option 01 ends a tree.

**When.** After every end of a pane's zmx session, whichever pane it was, and once at each launch that read its saved tabs. So the first launch after the update ends the whole backlog.

**How Varnick knows a zmx session has ended.** Only from a listing by zmx that came back, asked for after the processes were read, and that does not name it; and never while a zmx process still holds a program for it. When zmx does not answer, or the listing fails, nothing is ended.

**What stays, each with everything under it:**

- A zmx, tmux or screen process: a session of its own kind. A watch, the Phone page's server and anything Varnick itself runs detached are zmx sessions.
- What was started with `nohup`, by option 01's two signs.
- A terminal pane's processes. Only what a Claude or an app pane started is named; what a person kept past their own shell is theirs, as in option 01.
- What a pane of another zmx folder started (another copy of Varnick, a check).
- The whole tree that holds an app with a Dock icon, or Varnick itself: an app the user can see and quit is in use, and what launched it and what it launched stay with it.

**What the user is told** (the guide): what ends, and that the way to keep something past a Claude pane is a zmx or tmux session of its own, a terminal pane, or a start outside Varnick.

## Trade-offs

- **Nothing to look at, nothing to decide.** The user's ask, "the processes that session started must end with it", is met also for what a session put in the background itself and for what a crashed `claude` left.
- **It ends things that were meant to stay, and nothing can tell them apart.** On the user's Mac it would have ended 16 processes of 64 that were no leak: an app the user had a session launch and was still using, with its helpers; GnuPG's key daemon; a Claude Code plugin's worker that other sessions were using; a tunnel and the server behind it. The app with a Dock icon now stays, with its own tree; its helpers that had detached from it do not, nor do the daemons, which start again when next needed, and whatever was using the worker fails first.
- **`nohup` does not keep a Node server that was put in the background.** Node undoes `nohup`, and the shell that said it is gone, so nothing shows it was asked to stay. `nohup npm run dev &` is what an agent most often types to keep a server, and that server now ends with its pane.
- **It acts while the user is away,** at a launch, on processes started days before by panes long closed.
- **On a Mac some leftovers cannot be seen.** macOS does not let one process read the environment of its own programs, so a leftover that runs a system shell, the system's Python, `sleep` or `ssh`, with no readable leftover above it, stays.
- **No list of names never to end.** It would grow by one each time something was ended that should not have been, after the fact.

## User Stories

1. As a user, I want nothing a Claude pane started to outlive it, whatever the command did to stay, so that I never have to look for leftovers.
2. As a user, I want a tmux or zmx session an agent started, and an app I can see in the Dock, to stay when the pane they came from ends.
3. As a user of a terminal pane, I want what I kept past my shell to stay, as in any terminal.

## Implementation Decisions

- **Which processes end is a pure rule** in the shared package, over option 01's process facts, the zmx session each process's environment names, and the names a listing gave, with a table of cases. It ends each named process with its tree, by option 01's rule and signals.
- **A process is named only when three of Varnick's own variables agree:** the zmx session is a pane's, the zmx folder is this Varnick's, and the variable only a Claude pane or an app pane is given is there. Nothing else is taken from an environment, and nothing read is kept, shown or logged.
- **The environments are read from the kernel,** every process of the account at each pass, before the listing is asked for.
- **The listing is zmx's long one,** which also names a zmx session whose daemon did not answer in time; the short one leaves that one out.
- **It runs where every pane's zmx session is ended,** after the tree, and in the launch sweep. The Mac app turns it on as it starts, with the one fact only it can read (whether a process shows in the Dock); the relay never does.
- **A read-only listing** of what would be ended on this machine, as a make target, for a look before a build with it is launched.

## Testing Decisions

- The rule over a made-up table: a running pane's detached process (by listing, by its program's own name alone, and by the command line of the zmx daemon that holds its program), an ended pane's, each kind that stays, a tree with a shown app, the tree of the process that asks, a process under another account's.
- The reading of a name from made-up environments: each kind of pane, another folder, a name that is not a pane's.
- For real in `check-tree`: commands that leave the check's tree as they start, named for a zmx folder of the check's own, found and ended once the made-up zmx session is gone, and not while it is listed or its program is held; one of the system's own programs, asserted unseen on a Mac and ended on Linux. The check refuses to end anything it did not start.
- Through zmx in a throwaway folder (`check-tree-zmx`): each way of ending a pane also ends what had left its tree; two panes, where ending one ends its leftover and nothing of the other's; a terminal-shaped pane, whose detached command stays. Before starting anything it asserts that nothing on the machine reads as a leftover of the throwaway folder.
- By hand after a restart: the list is in `where-it-breaks`, Checking by hand. The Dock sign and the launch sweep are checked only there.

## Out of Scope

- A headless host: the relay shares the code and ends no leftover.
- Leftovers a Mac cannot read (above).
- A way to mark one command as kept that works for Node (an environment mark).

## Further Notes

- Written as not recommended: option 02 gave the same reach with the choice left to the user. The user chose this one on 2026-12-08 ("end now auto", relayed by the lead), after being told in plain words what it costs: it will sometimes end a shared helper, a tunnel, or an app a session launched and he still uses, as 16 of the 64 in the cleanup by hand were.
