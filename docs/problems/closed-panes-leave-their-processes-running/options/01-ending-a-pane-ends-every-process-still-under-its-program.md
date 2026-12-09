---
problem: closed-panes-leave-their-processes-running
title: Ending a Claude or app pane ends every process still under its program
summary: Whenever Varnick ends the zmx session of a Claude pane or an app pane, it first reads the processes under the pane's program, and once the zmx session is gone it ends each of them that is still running, TERM and then KILL a second later. A zmx process and what was started with `nohup` stay, with everything under them. What had already left the pane's tree is not touched, and a terminal pane is left to the terminal's own rules.
status: in-progress
---

## Solution

The user asked on 2026-12-08, relayed by the lead, for this to be planned and built; this option is the part of the answer that needs no further choice.

**A pane's processes are its process tree at the moment it ends.** Everything the pane's program started and that still hangs under it, at any depth, in whatever process group or process session: the commands a Claude session runs, their dev servers and watchers, an app pane's server.

**Varnick ends that tree with a Claude pane or an app pane.** Every way Varnick ends such a pane's zmx session does the same three things, in order:

1. It reads the tree, before anything is ended, because the tree cannot be read afterwards.
2. It ends the zmx session as it does today, which ends the pane's program.
3. Once the zmx session is gone, it tells every process of the tree that is still running to end (TERM), waits up to a second, and kills what is left (KILL). A process started in the meantime by one of them is found and ended with them.

That covers closing a pane, Done, a pane's Restart, End Sessions at Quit, the end of an automation's run and of the voice session, the launch cleanup of zmx sessions no pane owns, an end asked by a paired machine or the phone, and every end on a headless host.

**Two things stay, each with everything under it:**

- **A zmx process.** A zmx session started from inside a pane stands by itself, made to outlive what started it, and its daemon hangs under the client that started it for as long as that client lives.
- **What was started with `nohup`:** the one instruction on a command line that says "keep this after its terminal is gone", whoever typed it. It is read in two ways, because the first does not cover Node. A process that ignores hangup, which is what `nohup` sets and a child inherits, stays. Node sets every signal back as it starts, so nothing under `nohup node server.js` or `nohup npm run dev` ignores a hangup (seen in review, 2026-12-08, Node 24); so a process whose command line holds the word `nohup` stays too, with everything under it. That is the shell Claude Code runs the command in, which holds the command's text and waits on it.
- **Varnick itself,** when the Varnick that ends a pane was built and run from that pane, with what it is under.

**A terminal pane is ended as it is today.** Its program is a person's own shell, and closing it already does what closing any terminal does: the terminal's foreground job and the shell's jobs are hung up. What is left afterwards is what the person kept on purpose, in the shell's own ways (`nohup`, `disown`, `setsid`, a shell told not to hang up its jobs), and most of those leave no mark Varnick could read. So nothing under a terminal pane's shell is ended by Varnick. Varnick tells the two kinds apart by how the session was started: a Claude or an app pane's command runs a script, a terminal's is a shell with none.

**What had left the tree is not touched.** A daemon that put itself in the background, an app opened through the system, a command a session backgrounded itself and whose shell is gone: none of these is under the pane's program any more, so none is ended. Whether to do anything about those was options 02 and 03; the user chose option 03 on 2026-12-08, which ends them once the pane has ended.

**How a user keeps something past a Claude pane:** have it started with `nohup` on the command the session runs, or in a zmx or tmux session of its own, or start it in a terminal pane or outside Varnick.

## Trade-offs

- **It ends more than today, on purpose.** An app or a server that a session started as its own child, and that the user went on using after closing the pane, now ends with the pane. That is the ask. It is also what Claude Code itself promises for its background commands when it exits by itself.
- **It does not catch everything.** What left the tree before the pane ended is still left: a command put in the background inside one Bash call, and everything under a `claude` that exited or crashed by itself (Claude Code tidies its own background commands on a clean exit; nothing does on a crash). The measured backlog of earlier leaks is not touched either.
- **A session's `nohup` is honoured.** A Claude session that runs a server under `nohup` as a child keeps it past the pane, also when the agent typed `nohup` out of habit and nobody asked for it. Most such commands also background themselves, which takes them out of the tree anyway, so honouring it costs little, and ending something a person asked to keep is the worse mistake.
- **A command line that only mentions `nohup` keeps what is under it too.** The word is read with no shell grammar, so `echo nohup; server` run as one command keeps the server. Rare, and it errs towards what happened before this option.
- **A `nohup` inside a script file is not seen when the program it starts sets its signals back.** `./start.sh`, with `nohup node server.js` inside it, leaves nothing to read: the script's command line does not say it and Node does not ignore the hangup, so the server ends with the pane. Bun, Python and plain commands keep the hangup ignored and stay wherever the `nohup` was typed (the same review). For such a script: its own zmx or tmux session, or a terminal pane.
- **A terminal pane gains nothing.** A person's `server &!` in a terminal pane goes on after the pane closes, as it does today and in any terminal.
- **Ending a pane can take a second longer** when something in its tree ignores TERM: a pane's Restart, an end asked by another machine, and End Sessions at Quit wait for the kill. A tree that ends at TERM adds a few hundredths of a second.
- **A process of another account is not ended** (a command run under `sudo`): Varnick cannot signal it and does not see it.
- **The program itself is still zmx's to end.** If zmx ends the zmx session and the program somehow lives on, this option does not kill it.

## User Stories

1. As a user who closes a Claude pane, I want the dev server, watcher and background commands it started to stop, so that their memory, processor time and ports are free again.
2. As a user who marks a tab Done, restarts a pane or chooses End Sessions at Quit, I want the same, so that no way of ending a pane leaves work running that nobody is looking at.
3. As a user of a paired Mac, the phone or a headless host, I want a pane ended from there to clean up on the machine it ran on.
4. As a user of a terminal pane, I want what I kept with `nohup`, `disown` or `setsid` to go on after I close the pane, as in any terminal.
5. As a user who runs a zmx or tmux session from inside a pane, I want it to outlive the pane.
6. As a user, I want Varnick never to end a process because of where it was first started from: only what is still under the pane.

## Implementation Decisions

- **The seam is the place zmx is asked to kill a pane's zmx session.** Every caller, in the app and in the headless relay, already goes through it, so none changes. The fire-and-forget kill, the kill that waits, the confirmed end for a restart, the confirmed end of many at Quit and the launch sweep all take the tree first and end it after.
- **The listing the tree is read from has a time limit.** When zmx does not answer in it, the pane is killed as before and nothing under it is ended.
- **The tree is ended only once the zmx session is known to be gone:** zmx said it killed it, or a listing that came back no longer names it. When zmx cannot be asked, nothing of the tree is touched, as a restart starts nothing then.
- **Whether a zmx session is a terminal pane's is read from the command zmx lists for it:** a shell's flags that include its script flag mean a Claude or an app pane, which is how both are started on a Mac and on a headless host; anything else, and a command that cannot be read, counts as a terminal and nothing is read under it.
- **The root is the pid zmx lists for the zmx session, and it must be a zmx process's child.** That is how a pane's program hangs today, and it keeps a stale or reused pid from naming another process's tree.
- **Which processes end is a pure rule** over plain facts (pid, parent, start time, name, whether hangup is ignored, and the command lines of the processes under the program, read one by one from the kernel), in the package the relay shares, with a table of cases. The process table is read with one kernel call on macOS and from `/proc` on Linux, for this account only, with no subprocess.
- **A process is the same process only with the same start time.** Each signal goes to a pid read from the table a moment before with the start time the tree was read with, since the system reuses pids.
- **The pane's program is not signalled,** only what is under it. Ending the program stays zmx's, unchanged.
- **Signals are TERM, then KILL after one second,** as a watch's cleanup already does. TERM goes to each process, not to process groups: only processes read as the pane's are signalled.
- **zmx sessions that are not a pane's are left as they are:** the Phone page's server, an upgrade's build and a watch (which has its own cleanup) are ended the way they were.
- **Nothing is saved and no setting is added.**

## Testing Decisions

- **A new check** (`make check-tree`), built like the other package checks: the pure rule over made-up process tables (a command in a process session of its own, what it started, a zmx process with a zmx session under it, a process that ignores hangup with what it started, a command line that says `nohup` over processes that ignore nothing, the Varnick that asks, a daemon that left the tree, another pane, a reused pid, a process started after the tree was read, a root that is not zmx's child) and over Linux's process lines, then the rule run for real: the check starts a tree of its own processes in a scratch folder, each command leading a process session of its own as Claude Code's do (one with a job, one that ignores TERM with a job, one under `nohup`, one named zmx holding a child, and three that put `nohup` in front of a program that sets its hangup back: a helper of the check's from a command line, a real Node from a command line where the machine has one, and the helper from inside a script file, which is the limit above and is asserted to end), under a copy of itself named zmx, ends the program as zmx would, and asserts which are gone, which are left, and how long it took. It signals only processes it started.
- **The same through zmx itself** (`make check-tree-zmx`, a local check after a build): a pane's zmx session in a throwaway zmx folder, never the user's zmx sessions, per way of ending one (the kill that waits, the confirmed end, the confirmed end of many, the kill that does not wait), and one started the way a terminal's is, under which nothing is ended. With the tree's end switched off, zmx 0.8.1 left the four processes in sessions of their own running in each of the four (2026-12-08): the leak, reproduced.
- **The Linux reader** was compiled and `check-tree` run in a Linux container once (2026-12-08, Swift 6.2.4, aarch64): 50 cases, none failed (the seven cases of which command is a terminal's were added after, and are plain text rules run on the Mac only). The shared package did not compile there as it stands, on an expression this option does not touch (see Further Notes), so the run used a copy with that one expression split.
- **By hand after a restart** (the user's): the list is in `where-it-breaks`, Checking by hand.

## Out of Scope

- Processes that had left the tree: options 02 and 03.
- Clients of earlier runs of Varnick: option 04.
- zmx sessions a session started for itself with a skill of the user's own: that skill's to end.
- The Phone page's server, an upgrade's build and watches.
- A pane on another machine: its host ends it, with this same rule once that host runs this build.

## Further Notes

- Resources already reads the process table in the app, for memory. The reader this option adds is a second, smaller one in the shared package, because the relay needs it and cannot link the app's. Folding the two together is not part of this.
- Claude Code's own promise, read 2026-12-08 in its interactive-mode documentation (code.claude.com/docs/en/interactive-mode.md): "Background tasks are automatically cleaned up when Claude Code exits", and on macOS and Linux processes that detached from a task's shell stop too. A pane ended through zmx gives it no chance to.
- **Seen while checking, not part of this option:** in a Swift 6.2.4 container on aarch64 Linux the shared package fails to compile at the base commit too, at the one long expression that builds claude's arguments ("unable to type-check this expression in reasonable time"). Whether an x86_64 host's install hits it was not tried.
