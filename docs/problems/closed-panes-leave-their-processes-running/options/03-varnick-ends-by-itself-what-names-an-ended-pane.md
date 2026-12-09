---
problem: closed-panes-leave-their-processes-running
title: Varnick ends by itself whatever still names an ended pane
summary: When a pane ends, and at every launch, Varnick ends without asking every process that carries the name of a pane's zmx session that no longer runs, except zmx's own and what ignores hangup. Nothing for the user to look at, and it ends some things that were meant to stay.
status: accepted
---

## Solution

Builds on option 01. The same processes option 02 lists are ended instead of listed: when a pane's zmx session is found gone, and once at each launch, every process of this account that carries the name of a pane's zmx session zmx no longer lists is ended, TERM then KILL a second later. A zmx process, a process that ignores hangup, and everything under either stay.

## Trade-offs

- **Nothing to look at, nothing to decide.** The user's ask, "the processes that session started must end with it", is met to the letter, also for what a session put in the background itself and for what a crashed `claude` left.
- **It ends things that were meant to stay, and nothing can tell them apart.** On the user's Mac it would have ended 16 processes of 64 that were no leak: an app the user had a session launch and was still using, with its helpers; GnuPG's key daemon; a Claude Code plugin's worker that other sessions were using; a tunnel and the server behind it. The first loses the user's place in an app; the daemons start again when next needed, and whatever was using the worker fails first.
- **The user would have to know the rule to keep anything:** `nohup` in front of it, or a start outside every pane. A program that puts itself in the background does not know to do that.
- **It acts while the user is away,** at a launch, on processes started days before by panes long closed.
- **An exemption list** (names never ended) would grow by one each time something was ended that should not have been, after the fact.

## User Stories

1. As a user, I want nothing a pane started to outlive it, whatever the command did to stay, so that I never have to look for leftovers.

## Implementation Decisions

- The rule and the reading are option 02's; the difference is that the result is ended, not shown.
- It runs when a pane's zmx session is found gone and at launch after the sweep of zmx sessions no pane owns, never while a listing has not come back.

## Testing Decisions

- As option 02's rule and reading, plus the real end of a tree the check starts with a made-up zmx session name.

## Out of Scope

- A headless host.

## Further Notes

- Written as not recommended: option 02 gave the same reach with the choice left to the user. The user chose this one on 2026-12-08 ("end now auto", relayed by the lead), after being told in plain words what it costs: it will sometimes end a shared helper, a tunnel, or an app a session launched and he still uses, as 16 of the 64 in the cleanup by hand were.
