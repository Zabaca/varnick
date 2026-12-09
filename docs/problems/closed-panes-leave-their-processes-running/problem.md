---
title: A pane that ends leaves the processes it started running
description: When Varnick ends a pane's zmx session (closing the pane, Done, End Sessions at Quit, a pane's Restart, a run's end, the launch cleanup), the pane's own program ends and almost nothing it started does. Dev servers, watchers, background commands and stuck scripts a Claude session started go on running with no window, for anyone who uses Claude panes, until the Mac restarts or someone finds them by hand. Two smaller leaks of the same family ride along. Clients of earlier runs of Varnick stay attached to zmx sessions, and a zmx session a session started for a job of its own is never ended.
impact: Memory, processor time and ports stay taken by work nobody is looking at, and nothing in Varnick shows it. On the user's Mac one script from an ended session held a whole core for three days, and processes of sessions ended two months earlier were still running. A dev server left on its port makes the next session's start of the same server fail, or answer from stale code. Each cleanup is a session's time with `ps`, and a careless one ends things the user wanted kept.
severity: high
evidence: The user's ask of 2026-12-08, relayed by the lead, "when a Varnick session ends, the processes that session started must end with it", with the lead's read of the user's Mac that day (Varnick at 9aeba98, zmx 0.8.1), and the planner's own read-only looks the same day (`ps`, zmx's listing, a scratch program reading the kernel's process table). Figures below are counts only; what the processes were stays out of the repo. Code read at 03efaa7.
status: open
---

## What the user asked for (2026-12-08)

"When a Varnick session ends, the processes that session started must end with it." The user asked for it to be planned and built.

## Measured (2026-12-08, on the user's Mac)

- **64 processes whose parent was launchd still named 29 panes' zmx sessions that zmx no longer listed,** in the `ZMX_SESSION` each had inherited. The oldest were 65 days old. One had held a whole core for three days.
- **16 of the 64 were not leaks.** A cleanup by hand that day found them to be things that were meant to outlive the pane they were first started from: an app the user had a session launch and was still using, with its helper processes; daemons that many programs share and that happened to be started first from a pane (GnuPG's key daemon, a Claude Code plugin's worker); the daemons of zmx sessions that a session had started for a job of its own; and a tunnel with the server behind it. A sweep by the inherited name alone would have ended all 16.
- **About 20 zmx clients of earlier runs of Varnick were still running** under launchd, each on a terminal nobody holds any more, some five days old, some for zmx sessions already ended. zmx counted them: zmx sessions with one pane on screen were listed with two or three clients.
- **Three zmx sessions a session had started for a job of its own** (each a tunnel) were 12 to 30 days old with nobody attached. They were started with the user's own skill and the user's own zmx, not by Varnick.

## Why the processes are left

Verified by reading the code and the process table, unless marked.

- **A pane's program is the one process zmx knows.** For a Claude pane that is `claude` (the login shell execs it); for a terminal it is the shell; for an app pane the shell that runs the app's command. Ending the zmx session ends that one process and closes its terminal.
- **Closing a terminal reaches only what is still on it.** The kernel hangs up the terminal's foreground process group, and an interactive shell hangs up its own jobs. That is why a terminal pane mostly cleans up after itself (inferred, not measured). zmx 0.8.1 also ends the program's own process group when it kills a session (seen in a scratch zmx folder: a job in the program's group was gone, `nohup` or not).
- **Claude Code starts every Bash command in a process session of its own, with no terminal.** The command's shell leads a new process session and process group (seen: a session leader with no controlling terminal, its group id its own pid). Nothing of the terminal's hangup reaches it. When `claude` ends without tidying up, as it does when its zmx session is killed, each of these shells and everything under it is handed to launchd and goes on.
- **An app pane's command is in a process group of its own too** (`zsh -l -i -c` makes it an interactive job), so its server can be left the same way.
- **Ancestry is lost at that moment.** While the pane runs, everything it started hangs under its program in the process table. Once the program is gone, its children are launchd's, and nothing in the table says whose they were. What remains is the environment each inherited: `ZMX_SESSION`, the name of the pane's zmx session, and `VARNICK_PANE_ID`.
- **The inherited name says where a process came from, not whether it was meant to stay.** A daemon that put itself in the background on purpose, an app launched to be used, and a server someone forgot all carry the same name. Signal handling, process groups and process sessions do not tell them apart either: Claude Code's own command shells lead sessions exactly as daemons do.
- **Some processes leave the tree before the pane ends.** A command a session put in the background itself (`server &` inside one Bash call, whose shell then exits) is launchd's child from that moment. So is everything under a `claude` that ended on its own or crashed.
- **Varnick ends a pane's zmx session in one place.** Every way a pane ends, on this Mac, for a paired machine or the phone, and on a headless host, goes through the same few functions that ask zmx to kill the zmx session. The launch cleanup and End Sessions at Quit do too.
- **A watch already ends its command's whole tree** when its zmx session is killed: a snapshot of the tree before the first signal, TERM, then KILL a second later (ADR 0054; `where-it-breaks`, Watches). Panes have nothing like it.

## The two smaller leaks

- **Clients of earlier runs.** Varnick's own child for a pane is the pane's zmx client. When Varnick is stopped (a restart, an update, a crash), the clients seen above did not exit with it and stayed attached. The cause was found the same day: Varnick's end of each pane's terminal is inherited by every pane client started after it, and through the client by its zmx daemon and the pane's program, so the terminal is never hung up when Varnick ends (option 04 has what was seen). zmx counts the leftover clients, and the counts are what "Controlled on" and "Last controlled on" are decided from, so a session can read as attached when nobody has it open.
- **zmx sessions a session started for itself.** A session can start a zmx session of its own (with Varnick's zmx or the user's), and nothing ever ends it. Those seen were started by a skill of the user's own, outside this repository, so the fix for them is in that skill. What Varnick could do for any such session is only to show it.

## What an answer has to decide

- **What "belongs to the pane" means.** Its process tree at the moment it ends is certain. What carries its name but has left the tree is not.
- **What is spared on purpose,** and how a user keeps something running past the pane that started it.
- **Whether what is uncertain is ended without asking, shown with a way to stop it, or left alone.**
