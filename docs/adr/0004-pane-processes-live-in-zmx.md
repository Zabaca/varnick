# Pane processes live in zmx so they outlive Varnick

Claude and terminal panes run their process inside a zmx session, one background daemon per pane named after it, instead of as a child of Varnick's terminal view. Restarting, quitting or crashing Varnick then only detaches them, and the pane reattaches with its screen restored when Varnick is back. Closing a pane ends its session, and `claude --resume` (ADR 0001) is the fallback once sessions are gone after a reboot. We chose zmx over tmux because zmx restores the screen without a terminal emulator sitting between the program and SwiftTerm, so panes keep SwiftTerm's keys, scrollback and rendering, and because zmx publishes a single binary per release. We chose it over a terminal host of our own because that would be the same daemon, socket protocol and screen restore, written and kept compatible here. The problem and its options are in `docs/problems/restart-ends-sessions/`.

## Considered Options

- **tmux**: rejected. It redraws every pane through its own emulation at all times, moves scrollback into copy mode, and publishes no macOS binary to pin.
- **A Launchy-owned terminal host**: rejected. Same shape as zmx with a second executable and protocol to maintain; SwiftTerm can't serialize a screen to restore it.
- **Re-executing Launchy with the terminals kept open**: rejected. It survives only restarts Launchy performs itself, not crashes, signals, kickstart or Quit.
- **dtach, abduco**: not chosen. They detach and reattach but don't restore the screen.
- **`--resume` alone**: rejected. The conversation comes back, but in-flight work doesn't.

## Consequences

- A runtime dependency besides the Swift packages of ADR 0003: zmx, a prebuilt binary `make build` fetches at a pinned version and checksum and puts next to Varnick. Varnick uses only that copy. A zmx release that changes its IPC protocol can't reach daemons started by the previous one, so bumping the pin ends running sessions once.
- Off by default behind a setting until SwiftTerm's rendering of a reattached Claude Code screen is checked.
- Quit no longer stops sessions; closing a pane does. Launch kills Varnick's zmx sessions that no restored pane points to, unless the saved tabs failed to load.
- Every zmx command Varnick runs sets `ZMX_DIR=/tmp/zmx-<uid>`. Under launchd, zmx would otherwise use `$TMPDIR`, which interactive shells don't, and that path nearly reaches macOS's 104-byte socket path limit. The user's own zmx sees the same sessions.
- zmx attach exits 0 however the session ended, so Varnick no longer gets a zmx pane's exit code.
- Once the setting is on by default, a restart no longer ends the sessions open in Varnick, and the CLAUDE.md rule leaving restarts to the user can be relaxed.

## Amendment, 2026-12-02: the setting is gone, and Quit asks

Every Claude and terminal pane runs in zmx on every install, as an app pane already did, and the Keep sessions running setting is removed with every code path for it being off (`restart-ends-sessions`, option 06). The rendering check the setting waited on was never written down as a record; about two months of the owner's daily use with the setting on, under automations, the voice session, peers and the Phone page, is the evidence. This replaces the second, third and last consequences above.

- **No setting.** Whether a pane runs in zmx depends only on zmx being next to Varnick, which the build sees to. A checkout built without `make` has none: its panes run as Varnick's children and end with it, and Settings › Claude says so in one line. Automations, the voice session, hosting for a paired machine and the Phone page's sessions need zmx and nothing else.
- **Restarts, crashes and updates keep every session and ask nothing about ending one.** The Restart question, the update's question and the dry run of a paired Mac's Restart Varnick list a pane as ending only where zmx is missing. No request quits Varnick from another machine, so the Quit card below only ever shows at this Mac.
- **Quit asks to keep or end while sessions run, the owner's word of 2026-12-02.** Keep Running, the default, quits and ends nothing; End Sessions ends every session of this Mac and waits until zmx lists none; Cancel stays. With none running Quit quits at once. Keeping them silently was passed over because a person who quits would find Claude still working, on their plan, with no window and no word of it; ending them at every Quit because a paired machine or the Phone page would lose its sessions here whenever this Mac quits. The system's quit at logout, restart or shutdown, and any other quit sent as an Apple event (a script's, another app's), never gets the Quit card and ends nothing; Sparkle's quit for an update is the one such quit that is asked anything, the update's own question, and it ends nothing either. A logout does not end the sessions (the first paragraph of this ADR said "after a reboot or logout" until this was seen): in a virtual machine on macOS 26 (2026-12-02) a pane's shell and its zmx daemon ran on through two logouts and logins, the same processes, and the pane reconnected; a restart and a shutdown of the Mac ended them. So sessions a person leaves running at a logout go on working, on their Claude plan, until they log in again or the Mac restarts.
- **Going back a version keeps sessions.** The stored preference is written as on at every launch and never read: an earlier build reads it absent as off, and its launch sweep would end every session.
- **The first update to this build ends open panes once** on an install that had the setting off: the earlier build installs it, and that build's question lists them truthfully.
- **A bump of the zmx pin now reaches every install.** A zmx release that changes its protocol can neither attach to nor end the sessions the previous one started, and their names stay taken. The release that bumps the pin carries the previous zmx under its own name for one release, its first launch ends the old sessions with it (the panes then resume as after a restart of the Mac), and its release notes say in their first line that the update ends running sessions once (`docs/releasing.md`). That mechanism is built with the first bump; the pin stays at 0.8.1 until a fix needs one.
- **The CLAUDE.md rule leaving restarts to the user stays** until the owner decides otherwise: the condition this ADR named for relaxing it is met, and the decision is not made here.

## Amendment, 2026-12-23: a session newer than the saved tabs is kept

The launch sweep took the saved tabs as the whole truth about which panes were open. On a full disk they were not: the write failed, nothing said so, and the next launch ended every session opened since, with what ran in it. The sweep now ends only a session that started before the file was written, a failed save is said and tried again, and a pane the file lacks leaves its record on its zmx session, from which the next launch gives it a tab. The record lives in the daemon because nothing on disk could be relied on to hold it. Panes that were closed are ended as before.
