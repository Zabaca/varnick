---
problem: only-releases-add-to-the-launcher
title: A custom app declares `!` commands, and running one shows the app's own page in the panel, in place of the rows
summary: Not recommended as the main road; it is the simplest one. A custom app's `varnick.json` gains `commands`. Each is listed under `!`, and ↩ on one starts the app's server as the split picker does today and shows its page in a web view under the search field, at the panel's fixed height. The text after the command's word reaches the page in its address. The page draws whatever it likes and handles its own keys; Esc and Varnick's shortcuts are taken before it. Almost everything exists already: the runner, the port, the logs, zmx and the Catalog. There is no protocol and no vocabulary to design, and an app author learns nothing new. In exchange, every command looks and behaves differently, a WebKit process and a server stand behind each one, the keyboard has to move into a web view in the panel, and a page can draw anything, Varnick's own prompts included. Nothing is enforced: an app runs with the user's shell environment and Varnick's grants, as it does today. It adds no search sources, board tabs or menu bar items. Amends ADR 0005. Rough effort is four days.
status: proposed
---

## Solution

A **custom app** (ADR 0005) can declare commands in its manifest: a word, a title, a detail and an SF Symbol each. Varnick lists them under `!` after its own, marked with the app's name.

↩ on one starts the app's server, as the split picker starts it today: the user's Bun, the login shell, the app's folder, zmx and a chosen port. Varnick then shows the page in a **web view in the panel**, under the search field and in place of the rows, at the panel's fixed height.
- **The typed text.** What the user typed after the command's word reaches the page in its address, as a query parameter. Typing more changes only the fragment, so the page isn't reloaded.
- **The keyboard** moves into the page, which handles its own keys.
- **Varnick's keys come first.** Esc goes back to the search, and Varnick's shortcuts are taken before the page sees them.
- **The server stays** while the view shows and for five minutes after, then ends as an app pane's does.

The page does everything else itself: what it fetches, what it draws, what a click does. "Open in a pane" moves it into a tab, where it is an ordinary app pane.

## Trade-offs

- **The least new code.** The runner, ports, logs, zmx, restore rules and the Catalog all exist. Authors write an ordinary custom app, so the `custom-apps` skill gains one field and one section.
- **No two commands alike.** Each page has its own look, its own keys and its own idea of ↩. A command is a small website inside the launcher.
- **Heavy.** Each command in use has a server and a WebKit page behind it. The first ↩ waits for Bun to start the server and the page to load, where a native row draws at once.
- **Focus moves into a web view.** The panel's focus rules have so far kept the keyboard in Varnick's own views. A web view that holds it needs the key monitor to take Esc and the shortcuts first, and a page can still swallow keys the monitor lets through. Options 01 and 03 keep the keyboard in the field.
- **A page can draw anything,** a fake Allow button included, inside Varnick's own panel.
- **Nothing enforced, as for any custom app.** The app gets the login shell's environment, tokens included, and Varnick's macOS grants. A Catalog app is reviewed, and any other is the user's own business, as ADR 0027 already says.
- **Only commands.** A page can't add rows to `?`, a board tab or a menu item. Each would need its own place for a web view.

## User Stories

1. As a person, I want `!gh foo` to show a page that searches my issues, without opening a pane.
2. As an app author, I want to add a command to the app I already wrote, with no new API to learn.
3. As a person, I want Esc to bring me back to the search from any command's page.
4. As a person, I want to move a command's page into a pane when I want it to stay.

## Implementation Decisions

- **The manifest** gains `commands`, read by the loader with the rest; the picker ignores it. A Catalog app may carry them, and `make check-apps` checks that their words are unique and are not Varnick's.
- **Which apps:** the user's apps and installed Catalog apps, never a project's, so a cloned repository adds no command.
- **The web view** is a full-height view under the field. It joins `coversTabs` and calls `willCoverTabs` as Resources does, and `panelHeight` treats it as fixed (where-it-breaks, Panel size). The key monitor takes Esc and Varnick's shortcuts before the view does.
- **The server** is an app pane's in all but its pane: the same script and environment, in zmx, with `VARNICK_PANE_ID` set to an id of the command's own and `VARNICK_COMMAND_TEXT` set to the typed text. It ends five minutes after the view closes, and at Quit by the app servers' rule.
- **Panel access:** `show` doesn't run these commands, `panel` names the app and nothing of the page, and `keys` refuses while the page shows.
- **Saved state:** none. The view isn't restored after a restart.
- **ADRs.** It amends ADR 0005: an app can show in the panel as well as in a pane, and its manifest gains `commands`.
- **Effort:** the manifest and the `!` rows, a day; the web view in the panel and its keys, two days; the docs and the skill, a day. Four days.

## Testing Decisions

- `make build`, `make check-apps` on made-up entries (a clashing word, a word of Varnick's), and by hand after a restart:
  - a test app's command shows its page and gets the typed text;
  - Esc returns to the search, and ⌘W never reaches the tab underneath;
  - "Open in a pane" moves the page into a tab;
  - the server ends five minutes after the view closes.

## Out of Scope

- A vocabulary or a protocol, which is option 01.
- Search sources, board tabs and menu bar items.
- Any sandbox or enforcement.

## Further Notes

Option 01's later web slot is this option's mechanism, kept for visuals its vocabulary can't draw, inside a native view. Built alone, it gives commands quickly and leaves every later contribution point as far off as it is today.
