---
problem: an-app-cant-bring-up-a-session
title: A click in the app's own pane shows the session
summary: A third call for an app's server, `--app-show`, that brings up the tab of a Claude pane it names, taken when the click came in through Varnick's browser engine on this Mac, or on a paired Mac, where the session comes up in that Mac's own Varnick.
status: shipped
---

## Solution

The user clicks a session's name on an app's page. Its tab comes up with that pane focused, in its own window and Space; a tab closed since is reopened whole.

## Trade-offs

- A page can move the user to a session without a click, since the engine carries a script's request as it carries a click's. An app already runs with the user's rights, so this is a nuisance and not a new power; ten a minute bounds it.
- Bringing back a closed tab resumes its Claude session, which draws on the user's plan, as it does from the board.

## User Stories

1. As the user, I click the session's name on an item and land in that session, so that I can go on in it.
2. As the user, I click one whose tab I closed, and it comes back whole.
3. As the user on my phone or another Mac, I am told the link works only on the Mac the app runs on.

## Implementation Decisions

[ADR 0062](../../../adr/0062-an-apps-page-brings-up-a-session-only-from-a-click-in-its-pane-on-this-mac.md). The rules are `AppShow` in Packages/VarnickPeer, the running half `AppShowAccess`, the opening `LauncherModel.openSession(ofPane:)`.

## Testing Decisions

`make check-messages` covers the door, the rate and the command. What it opens is checked by hand after a restart (`docs/agents/where-it-breaks.md`, App panes).

## Out of Scope

A `varnick://` link, opening a session from the phone, and naming a session any other way than by its pane.
