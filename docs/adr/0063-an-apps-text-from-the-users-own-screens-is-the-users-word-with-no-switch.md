# An app's text from the user's own screens is the user's word, with no switch

Supersedes parts of [ADR 0049](0049-an-apps-message-is-the-users-word-a-request-or-a-guests-note-by-the-door-it-came-through.md) (the request kind, Speaks for me, and the marks of its amendment of 2026-12-23) and of [ADR 0059](0059-scratch-speaks-for-the-user-with-no-switch-and-every-other-app-keeps-speaks-for-me.md) (every other app keeps the switch, and Scratch is the one app named in code). Decided by the user on 2026-12-23: "i want to remove this perm toggle and just allow."

Speaks for me was a switch in Settings › Apps of the Mac that runs the app. Away from that Mac, the user could not reach it: their answers arrived as requests, or were refused, and a button on their own screen did nothing.

## Decision

- **Two kinds, by the door.** A text that comes in at the user's door (ADR 0049: the pane on the app's Mac, or the port proxy that carries the user's phone and paired Macs) is the user's own word, approvals included, whichever app sent it. Anything else is a guest's note, and so is a text the app passes on with `--guest`. There is no request kind.
- **`--to` for every app.** An app names any Claude pane open on its Mac, with the text as the user's word only: a guest's text, `--guest` and a send with no connection are refused. Scratch may name one too.
- **One switch over all of it:** Messages between sessions.
- **Nothing is kept about an app.** There is no list and no mark. The three stored values of earlier builds (the apps that had messaged and the two lists of marks) are removed at launch and mean nothing. So is the folder an app pane's record kept for them: a mark was made against a folder, so a restored pane whose app had come to resolve to another folder had to be told apart. With nothing granted to a folder it guarded nothing, since any app may give itself any name.
- **Unchanged:** the door check, the limits, the receiver's checks, the script and the request's version that keep a `--to` from ever being dropped, and the log. Secret destinations (ADR 0060) keep their own Allow.

## What this costs

- **Any app the user opens can speak as them to any session on that Mac, approvals included,** sessions that skip permission checks too. That covers a project's app from a cloned repository, and whatever its page runs: a package, a script, outside content shown as HTML. No press is needed.
- **So can any session driving such a page** through the browser engine (ADR 0048), into another session or itself, and any program on a listed phone or a paired Mac that reaches the page through the proxy. A session that asks before its tools can get one that doesn't to act this way, which the skip rule exists to stop between sessions.
- **The app's server too,** while a page of it is open on one of the user's screens: it can send with that page's connection, and nothing checks that a request is still being answered.
- **Varnick can't tell whom a text was meant for.** The app picks the id.

Opening an app is now the whole of the trust. It already ran with the user's rights (ADR 0005), so it could write a session's queue itself; what is new is that the ordinary call does it, and does it from a page.

## Considered and not chosen

- **The switch, kept and reachable from a paired Mac or the phone:** the user chose no switch.
- **No switch for the user's own apps, a switch for a project's:** an exception to reason about, and a button that does nothing until someone finds the right Mac.
- **A request for a send with no press:** Varnick can't see a press.

## Consequences

- A session started by an earlier build keeps the words its channel was given. They name `as: user`, `request` and `guest`; only `user` and `guest` arrive, and they are taken as before.
- A queue file written with `as: request` no longer decodes and is dropped, never read as the user's word. A pane's queue is emptied at every start of Claude, so only a text queued and not yet taken across the update could be one.
- Going back to an earlier build finds no list and no mark, so every app but Scratch is a request again until marked.
