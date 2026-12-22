# An app's page brings up a session only from a request made in its pane on this Mac

Adds a third call to the two an app has ([ADR 0049](0049-an-apps-message-is-the-users-word-a-request-or-a-guests-note-by-the-door-it-came-through.md), [ADR 0060](0060-a-pages-secret-field-hands-the-value-to-a-destination-the-user-owns-and-the-session-hears-only-its-name.md)).

## Considered options

- **A `varnick://` link: rejected.** Any site in any browser could hold one, and macOS says nothing of which page was clicked, so a stranger's page could reopen and resume sessions.
- **Letting a session show it (`show`, `find_open`): not enough.** They are a session's tools, refuse another Space and never take the keyboard, because no user asked. Here the user did.

## Decision

- **One call.** `VARNICK_APP_SHOW` names the command; the app's server runs it as `--app-show --session <pane id> --port <n> --address <a>`. The session is named by its pane's `VARNICK_PANE_ID`, which a session can hand an app itself and which stays through `/clear` and `/resume`. The connection is required.
- **The door is ADR 0049's, and narrower.** Only a connection Varnick's own browser engine holds passes. The user's phone and paired Macs, which come in by the port proxy, are told it works only on this Mac: the tab would come up on a screen they are not at. Everything else is refused.
- **It is the user's action,** so it does what the board does: it switches Space, brings the window forward and gives it the keyboard. A closed tab is reopened whole from Completed, the ended cards or Recent; with none left, the conversation that began in the pane is opened as search opens it.
- **No mark and no switch.** Speaks for me is about whose words reach a session; this sends none and returns only whether a tab came up.
- **Ten a minute** from one app pane, held in memory.
- **The log** holds the outcome and the time taken, never an id, an app's name, a project or a port.

## Consequences

- The engine's connection says the request came from the pane, not that a finger did: a page's script can ask too, and so can a session driving the page (ADR 0048), which `show` would refuse the keyboard. An app already runs with the user's rights, and the rate bounds the nuisance.
- An app that shows pages it did not write keeps them from its own routes, as it must for a route that sends (the `custom-apps` skill).
- An app server started before this has no `VARNICK_APP_SHOW` until its pane is closed and the app picked again.
