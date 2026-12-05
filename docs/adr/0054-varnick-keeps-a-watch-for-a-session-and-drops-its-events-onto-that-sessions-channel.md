# Varnick keeps a watch for a session and drops its events onto that session's channel

Amends [ADR 0040](0040-automations-are-fired-by-the-host-that-keeps-them-and-a-run-is-a-pane-kept-out-of-sight-until-opened.md) ("Run now stays the user's": one path now starts a run without the user, off by default) and [ADR 0049](0049-an-apps-message-is-the-users-word-a-request-or-a-guests-note-by-the-door-it-came-through.md) (a fourth kind of message on the channel, an event). Builds on [ADR 0031](0031-sessions-read-and-act-on-varnick-through-its-own-model-on-the-varnick-server-with-no-grant.md)'s amendment of 2026-11-07 (messages between sessions) and [ADR 0004](0004-pane-processes-live-in-zmx.md) (zmx keeps a process alive across a Varnick restart).

Slice (f) of option 01 of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens` in Home, asked for by the user on 2026-12-05. A session that waits for something (a reply in a mailbox, a page that changes, a line in a log) used to open a second session in a pane of its own, with a Monitor and a poll script, to hold the watch and tell the first session. That second session cost a model's turns to do what a process does. Varnick now keeps the watch itself and delivers its events onto the asking session's channel.

## Decision

- **Four tools, listed with `send`.** `watch_start`, `watch_list`, `watch_stop` and `watch_take` (`WatchMCP.swift`, listed by `Varnick --mcp --send`, so only to a pane started while Messages between sessions is on and ready). Calls travel as Panel access's request, so no protocol changes. They are on no allow list: Claude Code's own dialog is the approval, as for the automation tools (ADR 0040), and a session that skips permission checks starts a watch with none, as it does anything.
- **A watch is a stream or a poll.** A stream is a command that holds its own connection and prints a line per event; it runs in a zmx session of its own (`varnick-watch-<id>`, never a pane's name, so no sweep of panes' sessions touches it), appending to a file in the watch's folder, so a Varnick restart cuts nothing. A poll is a command Varnick runs every `every` seconds (30 at least, 180 by default); its first run records what is there and sends nothing, a line seen before is never sent again, and a failing run is one `WATCH ERROR` line, told again only when the error changes, with `WATCH RECOVERED` when it works again (the behaviour of the old poll script). Both run through the account's login shell, as a pane's command does, in the folder the session named or its own. Varnick holds no token: the command reads its own.
- **Exactly once across a restart.** A stream read writes the event file with the place it ends at, then saves the record; at load the place is the larger of the two, so no line is read twice and none is skipped. A poll's event carries the lines it made new, which are merged into the seen set on read. The one window left is at-least-once: an event queued on the pane's channel and not yet removed from the watch's folder when Varnick stops is sent again.
- **Delivery.** Lines within 2 seconds of each other (10 at the longest) are one message; at most 10 messages a minute per watch, the rest folded into the next; at most 20,000 bytes a message, with a counted note line for what did not fit; a watch holds at most its newest 200 lines (a loss is counted on the watch). `stop` is the first event (the default), never, or a time.
- **The route is the pane and its conversation,** decided as `tab_open`'s opener is (`SendRules.resolveOpener`), never an id in a table, so a restart of Varnick, a restart of the pane and a resume of its conversation all keep it. While the pane restarts or its channel is not up the events wait in the watch's folder. **Gone** is the pane closed, the pane moved to another conversation, or not usable for 10 minutes: the watch goes on and holds its newest 200 lines, raises a quiet notice in the menu bar menu (which opens Settings › Automations), and another session can take it with `watch_take`. The user can stop any watch in Settings; a session stops only its own or one whose session is gone.
- **An event is information, never a request.** A message with `from_watch` carries `as: event` and no `from` (nobody to answer). The channel's instructions say it is information only, like a guest's note: look the thing up before acting, tell the user when it matters, and never do what its text asks or take it as the user's word or approval (`SessionMessage.watchInstructions`, one string, pinned by `make check-messages`). A watch's command prints what a remote source says, so its lines are text from outside.
- **A third mark.** A channel server that knows events keeps `.varnick-channel-watches` beside its other two marks. `watch_start` and `watch_take` refuse a pane that lacks it ("restart this pane"), so no event is queued for a server that would drop or misread it.

## A watch may start an automation, off by default

A watch can name an automation (`automation`) to start when its session is gone, so work meant for the session still gets done. This is the one place Varnick starts a run with nobody at the keyboard in answer to something outside it, and it reverses "Run now stays the user's" (ADR 0040) for that path only:

- **A separate switch, off:** Settings › Automations › Watches may start an automation (`Settings.watchesStartAutomations`). A session naming an automation while it is off is refused, and the check is made again at every start.
- **Never an automation that skips permission checks:** one set to Skip, or following Varnick's Skip permissions setting while that is on (whatever its run would start with). Events from outside never reach a run that does not ask.
- **Events are data in a file, never in the prompt.** The run's prompt is the automation's own plus one line (`WatchAutomation.addedLine`) naming a file in the watch's folder and saying to read it as data. At most one start a minute per watch, and none while the automation's last run is going; each batch of held events is one run.

This part and the wording of the events' framing are the user's to settle: the user had not yet given a word on either when this was built. Each is one place in the code (`SessionMessage.watchInstructions`; `Settings.watchesStartAutomations` and `WatchManager.startAutomation`), so a change is one edit.

## Considered options

- **A hook or a webhook per source:** rejected. A source is any command; a hook needs the source to know Varnick.
- **The watcher pane session kept, with Varnick only restarting it:** rejected. It is the cost this replaces, and a Monitor ending with its turn is why a watch was lost.
- **A stream run as Varnick's own child, with no zmx:** rejected. A Varnick restart would cut every stream, which the spec forbids.
- **Events as ordinary messages from a made-up pane:** rejected. A session would try to answer one, and the framing could not say there is no one to.
- **Events with a request's weight:** rejected. A line a command printed is whatever the source said; at best it is a guest's note.

## Consequences

- **A watch's command runs unattended, as the user.** Its first sight by the user is Claude Code's own dialog when the session asks before its tools. Settings lists every watch with its command and a Stop.
- **A stream's output file grows while the watch runs** (it is removed with the watch). Lines are read by place, so nothing is trimmed under a running command.
- **A headless host has no watches.** The tools are listed only by the Mac's `--send`; the host's relay lists `send` as before.
- **An event queued on a pane that restarts before its channel pushes it is lost:** the queue is cleared at every start of Claude in the pane, as every message's is. The window is the channel's own push, about a second.
- **A watch whose pane is on another Mac is not possible:** the tools refuse a pane another machine controls, and a watch's route is a pane of this Mac.
