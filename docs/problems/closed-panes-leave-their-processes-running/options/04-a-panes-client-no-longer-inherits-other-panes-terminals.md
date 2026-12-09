---
problem: closed-panes-leave-their-processes-running
title: A pane's client no longer inherits other panes' terminals, so it ends when Varnick does
summary: Varnick marks each pane's terminal so that the next pane's client does not inherit it. Today every pane's zmx client, its daemon and its program hold the terminals of the panes started before it, so a client's terminal never hangs up when Varnick ends, and the client stays attached for days. Not built; it changes what "Controlled on" reads after a restart, which needs a check with a paired machine.
status: proposed
---

## Solution

**Why clients are left (seen on the user's Mac, 2026-12-08).** Varnick's child for a pane is the pane's zmx client, on a terminal whose other end Varnick holds. A client ends when that other end closes. But Varnick's end of each terminal is inherited by every pane client started after it, by the zmx daemon that client starts, and by the pane's program under the daemon. So when Varnick stops, the terminal is still held open by other panes' daemons and programs, and the client never sees a hangup. Checked both ways: a client whose terminal nobody else held was no longer attached three seconds after its holder was ended (a scratch zmx folder, one run), and the terminal of a five-day-old client was held by three other leftover clients, a running session's daemon and that session's `claude`.

**The change.** Varnick marks its end of a pane's terminal, as soon as the pane's client has started, so that no process it starts later inherits it. Clients then end when Varnick stops, whatever stopped it, and zmx's client counts say who is really attached.

**What it does not do.** It does not end the clients already left: each of those goes when the last daemon holding its terminal has ended, at the latest when the Mac restarts.

## Trade-offs

- **"Controlled on" becomes true after a restart, which nobody has seen yet.** Today a leftover client keeps a zmx session reading as attached on this Mac while Varnick is not running, and after a restart, before its pane is shown again. With this change such a session reads as not attached, "Last controlled on", on a paired Mac and on the phone, and anything that decides by the count (whether a pane is open elsewhere) decides differently. That is what the design says should happen, and it has been masked.
- **A pane's program stops holding other panes' terminals,** which it has no business holding.
- **Old clients fade slowly,** and one more step (ending them at launch) would need to tell a client from a daemon by more than its arguments, which are the same.

## User Stories

1. As a user, I want Varnick's stop to leave no clients attached to my sessions, so that a session reads as attached only where someone has it open.
2. As a user of a paired Mac or the phone, I want "Controlled on" to say whether the other Mac really has the session open.

## Implementation Decisions

- The mark is set where the app starts a pane's client, on the terminal the terminal view reports, right after the start. Panes start one at a time on the main actor, so no client is started between a terminal's opening and its mark.
- The relay's own clients (a headless host's, the Phone page's server) already start with nothing inherited.
- Nothing else Varnick holds open is changed here, though a pane's client inherits those too.

## Testing Decisions

- By hand after a restart: two new panes; each new zmx daemon holds one terminal and each new client none (`lsof`); after Varnick is stopped with its zmx sessions kept, the new panes' clients are gone and zmx lists their zmx sessions with no client; after it starts again the panes reconnect.
- By hand with a paired Mac and the phone: a session of this Mac while Varnick here is stopped, and after it restarts and before the pane is shown: what each reads ("Controlled on", "Last controlled on"), and whether Take over asks as it should.

## Out of Scope

- Ending the clients already left.
- The other descriptors a client inherits.

## Further Notes

- The headless relay's way of starting a client names this fault for other descriptors already (a pipe end a client holds stalls its reader); the app's panes start through the terminal view, which has no such switch.
