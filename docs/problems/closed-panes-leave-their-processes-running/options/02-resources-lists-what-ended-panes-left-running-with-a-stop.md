---
problem: closed-panes-leave-their-processes-running
title: Resources lists what ended panes left running, with a Stop
summary: Resources gets a group, "Left by ended panes", of the processes that still carry the name of a pane's zmx session that no longer runs, with their memory and age, a Stop on each and a Stop all. Varnick ends none of them by itself. It covers what option 01 cannot reach, and the backlog from before it.
status: rejected
reason: The user chose option 03 on 2026-12-08 (relayed by the lead), in his words "end now auto": what ended panes left running is ended without him looking at a list. He was told what option 03 costs before choosing (it will sometimes end a shared helper, a tunnel, or an app a session launched and he still uses).
---

## Solution

Builds on option 01, which ends what is certain. This option is for what is not: processes that had left a pane's tree before the pane ended, and still run.

**How they are found.** Every process a pane starts inherits the name of the pane's zmx session. A process of this account that carries the name of a pane's zmx session zmx no longer lists, and that is not a zmx process or under one, was started from a pane that has ended.

**Where they show.** In Resources, below the tabs: one group, "Left by ended panes", with how many there are and what they hold. Open, it lists each process tree by its top process: what it runs, how long it has run, its memory. A pane's leftovers are together.

**What the user can do.** Stop on a row ends that process and everything under it, TERM then KILL a second later, as option 01 ends a pane's tree. Stop all ends every row, after one confirmation that says how many. Nothing is ended without one of the two.

**What Varnick never does here:** end one of these by itself, at launch or at any other time. The group is read only while Resources shows.

## Trade-offs

- **The user has to look.** Nothing tells them the group has grown. A line in the menu bar menu when it passes some size could be added later.
- **The list holds things that were meant to stay.** A daemon other programs share, an app the user launched from a session and still uses, a tunnel: each shows beside the forgotten servers, and only the user knows which is which. That is the reason it is a list and not a sweep (option 03).
- **Varnick reads other processes' environments,** which it does not do today. Only the two names Varnick itself set are looked for, and nothing read is shown, logged or kept.
- **Stop all is as blunt as option 03,** once, with the list on screen and a confirmation.
- **A process that changed its environment, or was started through something that clears it, is not found.**
- **Mac only.** A headless host has no Resources; its leftovers would need a command of the relay's, which this does not add.

## User Stories

1. As a user whose Mac is slow, I want to see in Resources what ended panes left running and how much memory it holds, so that I know whether that is the cause.
2. As a user, I want to stop one leftover, or all of them, from that list, so that I need no terminal and no `ps`.
3. As a user, I want Varnick never to end by itself something that only might be a leftover, so that a daemon or an app I rely on keeps running.
4. As a user who updates to the build with option 01, I want the leftovers of every pane I closed before it to show, so that the backlog can be cleared once.

## Implementation Decisions

- **Which processes are listed is a pure rule** in the shared package, over the process facts of option 01 plus the zmx session name each process carries, the names zmx lists, and Varnick's own pid: a pane's zmx session name, not listed, not a zmx process nor under one, not Varnick or under it. A table of cases checks it.
- **The name is read from the kernel** for this account's processes that are launchd's children or under one, only while Resources shows, off the main actor, with the rest of the measure. Only the value of the zmx session's variable is taken from an environment.
- **The group is a new place for a process in the attribution,** which keeps its rule that every process is placed once.
- **Stop ends a listed process's tree** with option 01's rule and signals (a zmx process and one that ignores hangup under it stay), by pid and start time.
- **A listing that did not come back lists nothing:** only an answer from zmx may say a zmx session is gone.

## Testing Decisions

- The rule over a table: a leftover, a process of a running pane, a zmx daemon that carries an ended pane's name, a process under it, Varnick's own tool processes, a name that is not a pane's.
- The reading of the name, for real, on processes the check starts with a made-up name.
- By hand after a restart: a Claude pane that runs `sleep 1234 &` inside one command and is then closed shows one row; Stop ends it; a pane still open shows none of its own.

## Out of Scope

- Ending anything without the user (option 03).
- A headless host's leftovers.
- A notice when leftovers pile up.

## Further Notes

- The cleanup by hand on the user's Mac (the problem's measurements) found 48 leaks and 16 keepers among 64. With this option those 64 would have been one group of rows, and the choice the user's.
