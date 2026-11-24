---
title: A session can't tell one guest on a shared page from another
description: With option 02 of `apps-cant-message-their-session` (accepted 2026-11-24), anyone who sends from an app page reached through a share link (a Scratch the user shares with his `scratch-share` skill) arrives in the session as a guest's note, all under one label. When two or more people are on the page, the session can't say who wrote which note, and neither can the user reading the session's account of them.
impact: Low while the user shares a page with one person at a time. With several guests on one page, notes run together, a guest can write as if they were another, and the user can't follow or answer one guest's thread. Nothing here can make a guest's note the user's word or a request; that stays fixed by the door check.
severity: low
evidence: The user's words on 2026-11-24, quoted in `apps-cant-message-their-session`, and his later answer, relayed by the coordinator the same day ("no per-guest names yet; telling guests apart from each other stays a follow-up"). Nothing built yet; it follows option 02 of that problem.
status: open
---

## Where it stands

- **What a guest is** (option 02 of `apps-cant-message-their-session`): any app message whose connection the door check doesn't place as the pane on the Mac or the port proxy. A guest's note is information only, never the user's word and never a request, and it carries no name.
- **One link for everyone.** The user's share is a Cloudflare quick tunnel run outside Varnick: every guest uses the same address, and to the app every guest arrives the same way. Cloudflare's headers carry each visitor's network address (not checked on this Mac), which says nothing about who they are.

## Notes for options later

- **A name the guest types,** carried as the note's name: costs little and lives in the app. It says who a guest claims to be and proves nothing, so the receiver would be told so.
- **A link per person,** so the door itself names the guest: needs a share Varnick runs, not the user's tunnel. `work-cant-be-shared-with-other-people` holds such options (option 04, a relay on the user's Cloudflare, set back to proposed on 2026-11-08).
- **Fixed for any option:** a guest's note is never the user's word and never a request, whatever it is named.
