# An app's message is the user's word, a request or a guest's note by the door it came through

Amends [ADR 0005](0005-custom-apps-are-local-web-servers.md) (apps get no Varnick API: they get this one call) and [ADR 0031](0031-sessions-read-and-act-on-varnick-through-its-own-model-on-the-varnick-server-with-no-grant.md)'s amendment of 2026-11-07 (a message to a session comes from another session: now also from an app). Option 02 of `apps-cant-message-their-session` is the spec, accepted by the user on 2026-11-24 over option 01, which was rejected and whose mechanism it folds in.

A custom app's server can hand Varnick a text for the Claude session its pane was split from. Whose word the text is does not depend on the app or on a header it adds: it depends on the door the text came in by, which Varnick finds out from macOS.

- **One call.** The app's environment names a command, `VARNICK_APP_MESSAGE` (the link the panes' tool servers run), and the app runs it with `--app-message`, the text on standard input and, when the text came from a page, `--port <the client port of the page's request, as the app's server saw it>`. The app's own pane id is `VARNICK_PANE_ID`. It names no target: the session is the pane the app was split from, from the app pane's saved record, so it can reach no other pane. One line comes back on standard output, with exit 0 when sent, 1 when refused and 2 when Varnick isn't answering. On the socket the request has its own key (`appMessage`) and no `op`, as an outline append has, so the relay refuses it from every Mac and device.
- **Delivery is `send`'s.** The text joins the receiving pane's queue and its channel pushes it, under the same switch (Messages between sessions), the same limits (20,000 bytes, 10 a minute from one app pane, counted apart for guests) and the same receiver checks (a Claude session, running, its channel running, never the voice session or a run). There is no skip rule: an app already runs with the user's rights, so it borrows none from a session that skips permission checks, and a guest's note asks for nothing. It reaches skipping sessions too.
- **Three kinds, by the door.** A message is the user's own word, a request, or a guest's note.

  | The text came in through | App marked Speaks for me | App not marked |
  |---|---|---|
  | The pane on this Mac (Varnick's browser engine), or the port proxy (the user's phone and paired Macs) | the user's word | a request |
  | Anything else: a share link's tunnel, a browser outside Varnick, a script, a connection Varnick can't find, or none given | a guest's note | a guest's note |

- **The door is Varnick's finding.** While the request that carried the text is still open, Varnick looks for the process that holds the client end of the connection, in macOS's per-process socket listing, over Varnick's own processes and the Phone page server's only (never every process on the Mac). The engine's helpers are told apart as Resources tells them, by the folder they run from and their parent being this Varnick (`EngineHelpers`); the Phone page server is the process in its zmx session. Only those are the user's door. It runs off the main actor, before the decision.
- **An app can lower a message, never raise it.** It may say the text is a guest's (`--guest`) and it is. Scratch says so for a request that carries what Cloudflare adds to everything it forwards, which a share link's tunnel always adds and its sender can't remove; that is a second reason for a guest's note, never the one the guarantee rests on.
- **A share-link visitor can never send the user's word, or even a request.** Their text comes through a tunnel, which holds neither Varnick's engine nor the Phone page server, so it is a guest's note whatever the app does. The guarantee rests on the port proxy admitting only the devices and Macs the host lists (ADR 0035).
- **The mark.** Settings › Apps lists every app that has sent a message on this Mac, each with a switch, Speaks for me, off. Only that switch sets the mark: no manifest key, request or tool can. The mark belongs to the app's folder, links resolved, never its name, so a project's app also named Scratch is another app and unmarked; the catalog's refresh keeps the installed folder, so the mark survives updates. Two lists in this Mac's settings, never synced: the apps that have messaged, and the marked folders. Removing an app from the list takes its mark with it.
- **What the receiver sees.** The text with `from` (the app pane, an id in the receiver's table), `from_project`, `from_app` (the manifest's name) and `as` (`user`, `request` or `guest`). The channel's instructions keep every word they had and gain one paragraph after them saying how to take each kind; `make check-messages` pins the new text and that today's is its unchanged start. An app's message can't be answered with `send`: an app is neither a sender nor a receiver of sessions' messages.
- **A session started before this is refused, not misled.** Its channel was told every message is another session's. Each channel server now keeps a second mark beside its pane mark, dated with it; Varnick reads both, and the pane mark's form is unchanged for an earlier Varnick. Without the second mark the app is told to restart that pane.
- **What the app is told,** on one line for the person at the page: how the text was taken ("Sent as your words.", "Sent as a request.", "Sent as a guest's note: the session reads it and may tell the user."), then where the session is, or why nothing was sent.
- **Scratch's Send.** Scratch's server has one route of its own, at a path no page file can take, ahead of Vite's own middleware. It refuses a request whose host is not its own local address, refuses a request a browser marks as from another site (`Sec-Fetch-Site` other than `same-origin`), and passes the text on with the connection's port, as a guest's when it carries Cloudflare's headers. The scratch skill teaches a session to put a form on the page; a page never sends by itself.
- **The log** holds the outcome's kind, the message's kind, the receiver's turn word and the text's byte count: never the text, an id, an app's name, a project or a port.

## What the user accepted (2026-11-24)

- A marked app speaks as the user with whatever its page does on the user's screen. Scratch's pages are written by the session, so a page's own code can send as the user.
- A session driving the page in the user's Scratch pane through the browser engine (ADR 0048) acts through the user's door, so it counts as the user too.
- A session that doesn't skip permission checks can get a skipping one to act on "the user's words" through a marked app's page, which the skip rule exists to prevent between sessions.

## The test run that came first

The door check rests on one finding, which holder macOS reports for a connection from a page. It was measured before anything else was built, in a throwaway harness kept out of the repo:

- **A page's connections in Varnick's engine are held by the engine's network helper,** one of the helpers whose parent is Varnick, and not by Varnick's own process. On a running Varnick every established loopback connection from a page to a local app server was held by it, and the look found it in 0.16 ms (median, over 28 processes). So the look covers Varnick's own process and its helpers.
- **A Bun process standing in for the Phone page server, fetching from the server, is found by its process id,** and the real Phone page server's process is the pid `zmx ls` gives for its session (its shell execs Bun). A tunnel stand-in (a local forwarder), a script and a browser outside Varnick each held their own connections and were found by no look over Varnick's processes and the Phone page's, which is the guest's note.
- **Each look takes well under 50 ms,** the Phone page server's included; the one `zmx ls` it needs is kept for 5 s.
- **Not measured as a page posting in a harness of its own:** the engine would not run in a standalone, ad-hoc-run program (its helpers stop at launch), so the page's side was read from the running Varnick instead. A hand test settles the rest (Where it breaks, Messages between sessions).

## Consequences

- **Bigger than `send`.** A new kind of check reads connections per process; it reads only Varnick's and the Phone page server's, and a Mac only (a headless host runs no apps).
- **Some of the user's own screens count as a guest.** Scratch opened in Safari at its local address, or reached any way but the pane and the proxy, sends a guest's note; so does an app that sends on its own with no page request behind it.
- **Guests all look alike.** One label for every guest (`shared-page-cant-tell-guests-apart`).
- **A guest's note still starts a turn** in a waiting session, at most 10 a minute from one app.
- **Panes started before the build** must restart once to receive app messages. An app server started before the build has no command in its environment until its pane runs the app again, and Scratch's update waits until no pane runs Scratch.
