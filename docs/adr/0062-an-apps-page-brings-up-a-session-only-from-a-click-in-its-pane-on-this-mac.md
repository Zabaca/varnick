# An app's page brings up a session only from a request made in its pane on this Mac

Adds a third call to the two an app has ([ADR 0049](0049-an-apps-message-is-the-users-word-a-request-or-a-guests-note-by-the-door-it-came-through.md), [ADR 0060](0060-a-pages-secret-field-hands-the-value-to-a-destination-the-user-owns-and-the-session-hears-only-its-name.md)).

## Considered options

- **A `varnick://` link: rejected.** Any site in any browser could hold one, and macOS says nothing of which page was clicked, so a stranger's page could reopen and resume sessions.
- **Letting a session show it (`show`, `find_open`): not enough.** They are a session's tools, refuse another Space and never take the keyboard, because no user asked. Here the user did.

## Decision

- **One call.** `VARNICK_APP_SHOW` names the command; the app's server runs it as `--app-show --session <pane id> --port <n> --address <a>`. The session is named by its pane's `VARNICK_PANE_ID`, which a session can hand an app itself and which stays through `/clear` and `/resume`. The connection is required.
- **The door is ADR 0049's, and narrower.** Only a connection Varnick's own browser engine holds passes. The user's phone and paired Macs, which come in by the port proxy, are told it works only on this Mac: the tab would come up on a screen they are not at. Everything else is refused. (Since 2026-12-22 a paired Mac's click comes up on that Mac: see the amendment at the end. The title says what still holds for this Mac's screen.)
- **It is the user's action,** so it does what the board does: it switches Space, brings the window forward and gives it the keyboard. A closed tab is reopened whole from Completed, the ended cards or Recent; with none left, the conversation that began in the pane is opened as search opens it.
- **No mark and no switch.** Speaks for me is about whose words reach a session; this sends none and returns only whether a tab came up.
- **Ten a minute** from one app pane, held in memory.
- **The log** holds the outcome and the time taken, never an id, an app's name, a project or a port.

## Consequences

- The engine's connection says the request came from the pane, not that a finger did: a page's script can ask too, and so can a session driving the page (ADR 0048), which `show` would refuse the keyboard. An app already runs with the user's rights, and the rate bounds the nuisance.
- An app that shows pages it did not write keeps them from its own routes, as it must for a route that sends (the `custom-apps` skill).
- An app server started before this has no `VARNICK_APP_SHOW` until its pane is closed and the app picked again.

## Amendment, 2026-12-22: a click on a paired Mac brings the session up on that Mac

At the user's word, a click in the app's pane on a paired Mac, where the pane is shown through the port proxy (ADR 0035), brings the session up in that Mac's own Varnick, as clicking the host's tab on its board does. The app's Mac brings nothing forward and gives nothing the keyboard for it, and the app's server and page change nothing: same command, same flags, one line back, exit 0 only when the session came up.

- **The port proxy says which device it was.** It knows the caller from `tailscale whois`, but forwards with `fetch`, which doesn't say which port it connects from, and that port is all the app's server can name its request by. So for a request that changes something (not GET, HEAD or OPTIONS) to a custom app's port, the proxy makes the connection to the server itself, passes the forward through it over a socket in a folder that is the user's alone (a port on 127.0.0.1 could be taken by another process first), and records the connection with the caller's tailnet name in `proxy-callers.json` before any of the request goes through (`PeerProxyCallers`). Nothing an app or a page sends is in the record. Reads, streams, websockets and web panes are forwarded as before.
- **The app's Mac asks that one Mac** with `showSession`, a new request for listed Macs only, carrying the ids of the app pane, the session, its conversation and the closed tab that held it. No protocol bump: an older build answers "Unknown request", which the page is told as "update it".
- **The viewing Mac decides for itself.** It acts only when it lists the asker, has that host's app pane on screen, saw the user click in that pane within the last 10 s (one click, one session), and has brought up fewer than 10 for that host in the last minute. So a host can't move a paired Mac's screen at a time of its choosing.
- **It opens what its board and search would.** A pane there, else the tab open on the host, else the closed tab, which the host reopens whole for the viewing Mac, else the conversation resumed as search resumes it, on that Mac's Skip permissions setting. A conversation with a pane there or open on the host is never resumed again. Only the asking host's sessions: a session the host only views from a third machine is refused.
- **What the app's Mac still does for a closed session** is what it does when any paired Mac reopens or resumes one: the tab joins one of its windows without coming forward or taking the keyboard, and a window with no tab on screen shows it. A Mac with no window in its current Space gets one for a reopened closed tab, not brought forward.
- **The phone and any other browser stay refused,** told that sessions open only in Varnick.
- **The line waits.** The command allows 40 s: the viewing Mac answers within 15, and says so when a reopen or resume has not finished.

Considered and not chosen:

- **The viewing Mac acting from its own web pane, unasked:** it sees the click but not what the click asked for, which only the app's server knows.
- **Asking every paired Mac and letting the one that saw a click answer:** no change to the proxy, but the phone couldn't be told apart, and a phone's request could come up on a Mac where the user happened to click in the same pane.
- **A header the proxy adds:** the app's server would have to pass it on, and a page or a server could write one.
- **Guessing from the proxy's requests in flight:** no change to how it forwards, but a guess between two callers, or of the wrong one when the click's own request was a read.

Consequences:

- From a paired Mac the click's request must not be a GET, and a key press in the page or a session driving it over CDP (ADR 0048) is not a click there: both are refused in words.
- Both Macs need this build: an older app's Mac refuses as before, and an older viewing Mac is named in the line as one to update.
- The record is a file of the user's account. A program running as the user could write one, and the viewing Mac's own checks still stand against it. As on every peer request, the asker's id is its own word over ssh, which already allows far more than this.
