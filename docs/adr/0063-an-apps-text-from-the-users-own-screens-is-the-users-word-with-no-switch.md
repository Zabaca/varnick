# An app's text from its own page on the user's screens is the user's word, with no switch

Supersedes parts of [ADR 0049](0049-an-apps-message-is-the-users-word-a-request-or-a-guests-note-by-the-door-it-came-through.md) (the request kind, Speaks for me, and the marks of its amendment of 2026-12-23) and of [ADR 0059](0059-scratch-speaks-for-the-user-with-no-switch-and-every-other-app-keeps-speaks-for-me.md) (every other app keeps the switch, and Scratch is the one app named in code). Decided by the user on 2026-12-23: "i want to remove this perm toggle and just allow."

Speaks for me was a switch in Settings › Apps of the Mac that runs the app. Away from that Mac, the user could not reach it: their answers arrived as requests, or were refused, and a button on their own screen did nothing.

## Decision

- **The user's word is from the user's door and the app's own page,** approvals included, whichever app sent it. The door is ADR 0049's: the pane on the app's Mac, or the port proxy that carries the user's phone and paired Macs. The page is the request's `Origin` header, which the app passes on exactly as it received it (`--origin <value>`, on every send that came from a page): exactly `http://127.0.0.1:<port>` or `http://localhost:<port>`, where the port is the one Varnick keeps for the app pane, never one the app states. The port proxy rewrites its own address to `http://localhost:<port>`, so the phone and paired Macs read the same.
- **Anything else is a guest's note:** another door, another `Origin`, `null`, an empty one or none, and whatever the app passes on with `--guest`. There is no request kind. A kind Varnick doesn't know, the `request` of an earlier build still in a queue, reads as a guest's note and is never dropped.
- **Why the page as well as the door.** The door says which of the user's screens held the connection, not which page: it accepts any of the browser engine's helpers, so a website open in any browser pane could post to an app's local server and be found like the app's own page. A browser writes `Origin` on a post and a page's script cannot change it.
- **A secret is stored by the same rule** (ADR 0060). It had the same hole: a website's post to an app's secret route would have handed its own value to the destination. A store needs `--origin`; `--describe`, a frame's load with no `Origin`, asks no page and stores nothing. Scratch's own three checks would have covered Scratch, and nothing covered another app.
- **`--to` for every app.** An app names any Claude pane open on its Mac, with the text as the user's word only: a guest's text, `--guest`, a send with no connection and one from another page are refused. Scratch may name one too.
- **One switch over all of it:** Messages between sessions.
- **Nothing is kept about an app.** There is no list and no mark. The three stored values of earlier builds (the apps that had messaged and the two lists of marks) are removed at launch and mean nothing. So is the folder an app pane's record kept for them: a mark was made against a folder, so a restored pane whose app had come to resolve to another folder had to be told apart. With nothing granted to a folder it guarded nothing, since any app may give itself any name.
- **Unchanged:** the door check, the limits, the receiver's checks, the script and the request's version that keep a `--to` from ever being dropped, and the log. Secret destinations (ADR 0060) keep their own Allow.

## What this costs

**What stops a website:** its post carries its own `Origin`, or `null`, so it is a guest's note, can name no session and stores no secret. So is a post from a page on another local port.

**What still relies on the app being honest and careful,** since Varnick has only the app's word for the header:

- **An app that states an `Origin`** instead of passing the one it received lets any page through.
- **A page of the app that is made to act,** by a script it loads, by outside content it shows as HTML, or by sending what its address or another page hands it with no press, is the app's own page.
- **Any app the user opens can speak as them to any session on that Mac, approvals included,** sessions that skip permission checks too: a project's app from a cloned repository, its packages and scripts with it. No press is needed. Its server too, while a page of it is open on one of the user's screens.
- **A session can write an app, open it (`pane_open`) and speak through it as the user, with nobody pressing anything,** into itself or another session.
- **So can any session driving such a page** through the browser engine (ADR 0048), and any program on a listed phone or a paired Mac that reaches it through the proxy, which writes what headers it likes. A session that asks before its tools can get one that doesn't to act this way, which the skip rule exists to stop between sessions.
- **Varnick can't tell whom a text was meant for.** The app picks the id.

Opening an app is now the whole of the trust. It already ran with the user's rights (ADR 0005), so it could write a session's queue itself; what is new is that the ordinary call does it, and does it from a page.

## Considered and not chosen

- **The switch, kept and reachable from a paired Mac or the phone:** the user chose no switch.
- **No switch for the user's own apps, a switch for a project's:** an exception to reason about, and a button that does nothing until someone finds the right Mac.
- **A request for a send with no press:** Varnick can't see a press.
- **The door narrowed to the app's own pane:** the helper that holds a connection is the engine's network process, which every pane shares.

## Consequences

- **An app that doesn't pass `--origin` is a guest** until it does and its pane is opened again: a server already running keeps the code it started with. That is Scratch too, in every pane opened before the update; the line at the page says to close it and open it again, and a launch has already put the new copy in place.
- **A sending route must be a POST:** a browser writes no `Origin` on a same-origin GET. A form posted by a page whose referrer policy is `no-referrer` says `null`; a `fetch` says the origin.
- An older Varnick ignores `origin` in the request, and an older command passes over `--origin`, through the script too.
- A session started by an earlier build keeps the words its channel was given. They name `as: user`, `request` and `guest`; only `user` and `guest` arrive.
- Going back to an earlier build finds no list and no mark, so every app but Scratch is a request again until marked. A pane started by this build saved no folder, so an older build treats Scratch as a request too until it is reopened.
