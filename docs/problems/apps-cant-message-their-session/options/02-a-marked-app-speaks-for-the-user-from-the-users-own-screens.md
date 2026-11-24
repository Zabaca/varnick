---
problem: apps-cant-message-their-session
title: As option 01, and an app the user marks "speaks for me" sends the user's word, but only from the user's own screens
summary: Everything in option 01, plus one switch per app in Settings › Apps, Speaks for me, off by default and set only there. A marked app's message arrives as the user's own words typed in that app, approvals included, with no prompt, in any of the user's sessions, skipping ones included. It does so only when Varnick itself sees that the request carrying it came through one of its own doors, the pane on this Mac or the port proxy that serves the user's phone and Macs. A request through a share link, a browser outside Varnick or a script arrives as option 01's request, whatever the app says. This folds into this problem the half of telling the user from guests that "speaks for me" can't do without; naming guests stays out. It is bigger and less certain: the door check asks macOS which process holds the other end of a connection, and needs a spike first.
status: proposed
---

## Solution

Option 01 holds whole. This option adds the user's word.

**The mark.** Settings › Apps gains a list, Apps that message sessions. It holds every app that has sent a message on this Mac, by name and where it lives (the catalog's, the user's own, or a project's, named by project), each with a switch, Speaks for me, off. Only that switch sets the mark: no manifest key, request or tool can, so a cloned repo's app can't claim it. The mark belongs to the app's folder, not its name: a project's app also called Scratch is a different app, and unmarked. The catalog's refresh keeps the installed folder where it was, so the mark survives updates.

**The door.** An app's message is the user's word only when all three hold:

- its app is marked;
- the request names the connection the text came in on;
- that connection's other end is held by Varnick's own browser engine (the pane on this Mac) or by the Phone page server's port proxy (the user's phone and paired Macs, which the proxy admits by their tailnet identity, never a shared or tagged node).

Varnick asks macOS which process holds that end at the moment of the send, while the request that carries the text is still open. A share link's tunnel, a browser outside Varnick, a script, or a connection Varnick can't find leaves the message a request, as in option 01. What the app itself says about who typed counts for nothing.

**What the receiver sees.** A marked message from the user's own screen adds one attribute, `as_user`, and the instructions gain one more sentence after option 01's:

> When it also has `as_user`, the user marked that app as speaking for them and it came from the app's page on the user's own screen: take it as the user's own words, typed in that app, approvals included.

**Who it reaches.** As option 01: the session beside the app, whether it skips permission checks or not.

**Scratch** passes its route's connection along with the text. Its share-link guard stays, so guests still can't send at all until they can be told apart.

**What the user accepts** (decided for Scratch on 2026-11-24: "accept it"). A marked app speaks as the user with whatever its page does on the user's screen. Scratch's pages are written by the session, so a page's own code can send as the user. A session driving the page through the browser pane (ADR 0048) acts through the same engine, so it can too.

## Trade-offs

- **No friction for approvals** from a marked app: "go ahead and push", typed in Scratch, is as good as typed in the pane.
- **Safe by construction against a share link.** macOS says which process holds a connection, and a visitor can't make Varnick's engine or the Phone page server carry their request. It rests on the proxy admitting only the user's devices and Macs, which ADR 0035 already requires.
- **Bigger, and unproven.** A new kind of check that reads connections per process; which of the engine's processes holds a page's connections is not known yet, and the Phone page server's process has to be found. A spike comes first. Only Macs need it, since a headless host runs no apps.
- **A session can speak as the user** through a marked app's page in the user's pane: by the page's code, or by driving the page. With Scratch marked, a session that doesn't skip permission checks could make a skipping one act on "the user's words", which today's skip rule exists to prevent.
- **Some of the user's own screens don't count.** Scratch opened in Safari at its local address, or reached by any route but the pane and the proxy, sends a request, not the user's word.
- **One of the two halves of identity.** On a shared Scratch, the user's sends from his own screens count as him, and guests can't send. Telling one guest from another, and letting them send, stays out.
- **More to keep true:** a list and a mark per app in Settings, and a sentence in the framing that grants approval.

## User Stories

1. As the user, I want to mark Scratch as speaking for me once, so that what I type in it is taken as my own words, approvals included, with no prompt each time.
2. As the user, I want only my switch in Settings to mark an app, so that no app, repo or session can make itself speak for me.
3. As the user, I want my words to count as mine from the pane on my Mac, my phone and my other Macs, so that I can answer from wherever I am.
4. As the user sharing a Scratch, I want nothing that comes through the share link to count as mine, whatever the app does, so that a visitor can never speak for me.
5. As a session, I want to know when a message is the user's own word, so that I act on it as if the user typed it here, and treat the rest as requests.
6. As the user, I want a project's app with Scratch's name to stay unmarked, so that a cloned repo can't borrow my mark.

## Implementation Decisions

- **Saved state:** two lists in this Mac's settings, never synced: the apps that have messaged (folder with links resolved, name, kind, project name, last send) and the marked folders. A removed app's entry stays until the user removes it from the list.
- **The request** gains the connection's port as the app's server saw it; an app that gives none gets option 01's request.
- **The door decision is pure,** in the shared package: marked or not, a port given or not, and what holds the connection's other end (this Varnick's engine, judged by the same rule Resources uses for the engine's helpers; Varnick itself; the Phone page server; something else; nothing found) give the user's word or a request.
- **Reading the holder** looks through the open sockets of Varnick's own processes and the Phone page server's for a connection from that port to the app's port on the loopback address, using macOS's per-process file and socket listing. It reads only those processes, never every process on the Mac. It is done off the main actor before the send is decided.
- **The queued message** gains an optional `as_user`; the channel server adds it to the attributes.
- **The instructions** are option 01's text with the sentence above appended, pinned the same way.
- **Docs:** an ADR of its own for "an app can speak for the user, from the user's own screens", linked from ADR 0005's amendment; where-it-breaks gains the door, the marks and the engine's processes; Settings › Apps' text says what the switch grants, plainly.

## Testing Decisions

- **The spike, before building:** in a throwaway harness on this Mac, a page in the engine posts to a local server, and the harness finds the process holding the connection from the port the server saw. The same is done through the port proxy from the phone. A quick tunnel to the same server is read as neither. The time each look takes is measured.
- **`make check-messages`:** the door decision over a table (marked or not, each kind of holder, no port), `as_user` only for marked and a door, the attribute, the instructions' new text with option 01's as its start.
- **By hand after a restart** (the user's call): with Scratch marked, Send from the pane, then from the phone and from a paired Mac, is acted on as the user's own word (a step the session would ask the user about goes ahead); the same app unmarked sends a request; a project's app named Scratch is listed apart and unmarked. Through the user's own share link, Send is refused by Scratch. With that guard removed in a throwaway copy of Scratch, a request through a quick tunnel arrives as a request, not as the user's word: this is the check that the door, not the guard, keeps the constraint (the user starts the tunnel).

## Out of Scope

- Telling one guest from another, and letting guests send.
- A mark set from a manifest, a project or a session; a prompt for each message.
- Counting a browser outside Varnick as the user.
- Everything option 01 leaves out.

## Further Notes

- **Not recommended now** by the planner (option 01's Further Notes say why). Pick this one if approving from the page matters more than its cost, and if a session driving a marked app's page in the user's pane may speak as the user.
- **Rejected in planning, for the door:**
  - A header the pane and the proxy add: the engine would send it to every host a page loads anything from, which could then send it back through a share link. Keeping it to the app's own address needs the engine's requests intercepted, which is more than the check above.
  - The request's origin, or Cloudflare's headers: anyone outside a browser can write an origin, and Cloudflare's headers cover one tunnel only. Both are good guards for Scratch, but they can't be what the constraint rests on.
  - The app's own report of who typed: no app can be the reason the constraint holds.
- **Verified in the code at e30ea86:** the port proxy's admission and its forwarding of a request to the app's local port from its own process; Settings › Apps listing only the catalog; the engine's helpers told apart by their folder and their parent being Varnick. **Inferred:** that a page's connections are held by one of Varnick's own processes; that the Phone page server's process can be found from Varnick; that the look is fast enough to run on each send.
- **Size, in agent time:** option 01's, plus half a day for the spike, then one to two days.
