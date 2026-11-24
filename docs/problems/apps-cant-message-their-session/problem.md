---
title: A custom app can't send words into the Claude session it was opened beside
description: A custom app runs beside a Claude pane (Scratch shows the page that session writes), but nothing typed into the app's page can reach that session. Varnick's `send` takes only a Claude pane as sender or receiver, and apps get no Varnick API at all (ADR 0005). The user wants to type into a form on a Scratch page, press Send, and have the words arrive in the session Scratch was split from, from the Mac, the phone or another Mac, with no helper process and no watch running in that session; and any custom app to be able to do the same for the pane it was split from.
impact: A page in Scratch can show the user something but can't take an answer back. To reply, the user leaves the page for the Claude pane and types there, which on the phone means switching panes in the tab view. Any app that wants to hand the session something needs a process of its own or a session that keeps polling a file, both of which the user has ruled out. Once apps can send, a page shared with someone through a public link could put a stranger's words into the user's session, and nothing today tells the user's typing apart from theirs.
severity: mid
evidence: The user's request and decisions of 2026-11-24, relayed by the Home session (below). Code read at e30ea86 by that session and by the planner the same day; what was not read in the code is marked.
status: closed
---

## What the user wants (2026-11-24)

He types into a form on a Scratch page, presses Send, and the words arrive in the Claude session Scratch was split from: no helper process, no watch in that session. Any custom app can do the same for the pane it was split from. It must work from the phone and the other Macs, which reach an app through the port proxy (ADR 0035): a page posting to its own app server passes it, a second local port does not.

## Decided with the user (2026-11-24)

- **Whose word an app's message is:** "i think that depends on the app. maybe it's a default but not a strongly held rule. if my intent is to utilize that for to communicate with you - i want it to be possible without too much friction".
- **A shape he engaged with and did not reject, not yet decided:** by default an app's message is a request, as a session's is, never his approval. He can mark an app "speaks for me" once per app, where apps are listed in Settings; only he sets it and an app can't claim it (a cloned repo's apps appear in the picker). A marked app's messages arrive labelled as his words typed in that app, with no prompt for each, and reach any of his sessions, those skipping permission checks included.
- **Scratch's pages are written by the session itself,** so marking Scratch lets a page a session wrote send as him. His answer: "accept it".

## Open: who is typing on a shared Scratch

> the use case i was thining about is when i use /scratch-share and someone else may also be a part of the session and I need to be able to identify myself and differentiate it

Proposed to him and not yet answered: tell people apart by the door they came in by. The pane on the Mac and his devices through the port proxy are him; anyone through a share link is a guest and never his word; guests are told apart by a name they type or a link of their own.

**A hard constraint, from the user's side:** nothing may ship where a share-link visitor's text can arrive marked as the user's word.

## Today

Read in the code at e30ea86 unless marked.

**Session messages**
- `send` is listed only to Claude panes. The sender is looked up as a Claude pane on this Mac, and a receiver that is not a Claude session is refused ("not a Claude session (a terminal, a page, an app or a file)"). An app pane can be neither.
- A message is queued as a file in the receiving pane's own folder and pushed into the session by that pane's channel server; Varnick knows a pane receives from a mark the server keeps fresh. At most 20,000 bytes, and 10 a minute from one pane. A session started skipping permission checks takes messages only from a sender that was too.
- The receiver is told what messages are once, when its session starts: the channel's instructions, one paragraph, pinned word for word by `make check-messages`. They say a message comes from another of the user's Claude sessions and that nothing outside the user's machines can send one. Tested on 2026-11-07: that framing decides whether a session acts on a message at all.
- The channel server reads a queued message by its own fields and ignores any it doesn't know (read in the code), so a session started before a change would push a new kind of message under the old framing.

**Custom apps**
- Apps get no Varnick API and no sandbox; they run with the user's rights (ADR 0005). An app's server is given `PORT`, its own pane id, the project, a data folder and `VARNICK_SPLIT_FROM`: the pane that was focused when the user picked the app, the pane beside it when a split comes from another machine, or the session that opened it with `pane_open`. That pane is saved with the app pane.
- An app's server runs in zmx and outlives a Varnick restart, keeping the environment it was started with.
- Settings › Apps lists only the catalog's apps (Scratch among them). The user's own apps and projects' apps appear only in the picker.
- The catalog's refresh of an installed app waits while any pane runs that app.

**Reaching an app's page**
- On the Mac, the pane loads the app at its local address. The phone and paired Macs load it through the port proxy in the host's Phone page server, which admits only devices and Macs the host lists (never a shared or tagged node), lets a same-origin request through with its body, rewrites the host (and the origin when it is the proxied address) to the local one, and adds nothing that says who is asking.
- Scratch is a Vite dev server over the page the session writes. It has no route of its own: whatever the page needs from a server, Scratch doesn't have today.
- The user shares a Scratch with his own `scratch-share` skill, outside Varnick: a Cloudflare quick tunnel to the app's local port, with the host rewritten to the local address. To Scratch's server a share-link visitor arrives from this Mac with a local host, as the pane does. Cloudflare adds headers of its own to every request it forwards (not checked on this Mac).

**Who is calling**
- The socket only the user can open is the one gate: a request names its pane by id, and a pane id is not a secret (where-it-breaks says so of the voice session's search). A pane's message folder is the user's too, so any process running as the user can already put a message there directly.

**The user's setup**
- The user's sessions start skipping permission checks (Settings › Claude).

## Where it fails

- **No road from an app to its session.** What the user types into an app's page stays in the page unless a process of its own or a watching session carries it.
- **Session messages can't carry it.** An app pane is neither a sender nor a receiver, and the skip rule would turn away the user's own sessions if an app counted as a sender that doesn't skip.
- **The framing would be wrong.** The receiver would be told an app's message came from another session and that nothing outside the user's machines could have sent it; a page can be reached by whoever it is shared with.
- **Nobody knows who typed.** The app sees the pane, the user's phone through the proxy and a share-link visitor alike, as local requests, and Varnick sees only the app.
