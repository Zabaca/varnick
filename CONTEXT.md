# Varnick

A macOS launcher: floating windows and an overlay that search browser history, and runs Claude Code sessions side by side with terminals, web pages and files.

Called Launchy until 2026-10. Older records keep that name; [ADR 0024](docs/adr/0024-launchy-is-renamed-varnick.md) maps old names to new.

## Language

### Search

**History**:
Pages visited in Chrome, kept in a local archive after Chrome drops them, and searched from the launcher.
A **Peer**'s History is searched with this Mac's, marked with its Mac when only that Mac visited the page. A Claude **Session** in a Varnick pane can search it too, through **Panel access**'s `find`, which sends the rows to Anthropic with that session.
_Avoid_: Favorite, browsing data, history of a tab (that is its **Tab history**)

**Bookmark**:
A page saved in Chrome's bookmarks, searched alongside **History** whether or not it was visited. Varnick follows Chrome, so a bookmark deleted there leaves search. A Claude **Session** in a Varnick pane can find it through **Panel access**'s `find`.
_Avoid_: Favorite, saved page

**Search term**:
What was typed into a search engine before clicking through to a page of **History**; kept with the page and searched alongside its title.
_Avoid_: Keyword, query (the query is what's typed into Varnick)

**Relevance filter**:
Search's last pass: a model judges which of the top 20 pages match what the search is after and moves them to the top, leaving the rest below in their order. Runs on TypeSafe or on this Mac, for a **Spoken request** as for a typed search; for a typed search a Claude session is never judged, and for a **Spoken request** it also scores up to 3 sessions.
_Avoid_: Reranker (in the UI), Jev

**Page description**:
A page's own summary from its `<head>`, fetched once without cookies, so pages behind a login have none.

### Workspace

**Session**:
One Claude Code conversation: what `/clear` starts fresh and what `/resume` brings back. A pane can move from one session to another without closing, and the **Tab** keeps the ones it has held as its **Tab history**. Search finds sessions, since that is where the text is, and shows each under the tab that holds it. A session in a Varnick pane can search, read and open other sessions through **Panel access** (`find`, `session_read`, `find_open`). The process zmx keeps for a pane is a "zmx session", never just a session.
_Avoid_: Conversation, chat

**Exchange**:
One prompt typed in a **Session** and the last text Claude wrote before the next prompt. Session search embeds each one.
_Avoid_: Turn (what Claude is doing now), chunk (the sync embeds in chunks)

**Block summary**:
One or two sentences, written by Text generation, on what a block of six consecutive **Exchanges** of a **Session** is about, embedded as a vector of its own beside the exchanges'. Session search ranks a session by its best vector, an exchange's or a block summary's, and shows one only when it is within a margin of the best session's (ADR 0050).
_Avoid_: Session summary (a session has one per block, never one), title (a session's name: the user's, Claude's or a **Written title**)

**Written title**:
A few words Varnick has Text generation write as the name of a **Session** that has none of its own: no ⌘⇧R tab name, no /rename name and no title of Claude's, which a session started with an agent never gets. Written by the background sync from the session's latest full block of six **Exchanges**, with the **Block summary**'s writer and switch, and again when another block completes. It ranks below those three names, on the board and in search (ADR 0051).
_Avoid_: Generated title (the titles Varnick wrote from the first prompt until 2026-10-09 were a different thing, made by the pane)

**Turn**:
What Claude is doing in a **Session** right now: working, waiting for the user's next prompt, waiting in the middle of a turn on a permission dialog, a question, a plan to approve or an MCP server's request, background (the turn ended with background agents, busy teammates, workflows or shells still running, which start Claude's next turn when they end), or failed (the turn stopped on an API error, such as a rate limit; derived from the transcript like background, never written to the turn file).
_Avoid_: Status, state, running (a session "runs" while its zmx session is alive)

**Notice**:
A session's call for a look, raised by the Mac in control of it when its **Turn** changes: done (working or background to waiting, but not after the user's own Esc), needs you (a permission dialog, a question, a plan or an MCP request), stopped on an error or, raised by the session itself, a **Message**. It marks the menu bar icon with a dot, plays a sound and heads the menu bar menu, where choosing it opens the pane. A session's deletion of an automation (which leaves no row to carry a mark) raises one of its own, on this Mac only: it makes no sound, ignores Settings › Notifications and is not kept across a restart, and choosing it opens Settings › Automations (ADR 0040's amendment of 2026-11-11). An automation's **Run** nobody has opened raises no Done unless its automation says to tell (ADR 0040's amendment of 2026-11-06). A pane has at most one, cleared when its turn moves on, when the pane comes on screen or closes, or when its category is switched off in Settings › Notifications; none is raised for the pane the user is looking at, for background work still running, or for a pane showing a **Card**. In the installed Varnick.app (never a checkout build) it is also a macOS banner while Settings › Notifications › Show banners is on: the session's title and the notice's own line, one banner a pane, which a click opens. The same table is pushed to the phone by a host's **Phone page** server, routed by who controls the pane and whether they are there (**Presence**); a host's Esc mark and error kind travel to the Macs that follow its panes, so a peer's Esc raises no Done and its error names its kind.

A **Message** is the one notice the session raises itself: a call of the `notify` tool of Varnick's MCP server (a title and an optional body; listed in every Claude pane, a headless host's too) or of Claude Code's own PushNotification, recorded by one PostToolUse hook in the pane's folder. It replaces what stands and gets the louder sound and the orange dot, and the menu line shows its title. A Done that follows a standing message is folded into it, with no time limit, and Needs you and an error replace it. It clears at the user's next prompt, a `/clear` or a start of claude in the pane. A pane alerts for a message at most once a minute. Its words travel only over the user's own links, never in a push.
_Avoid_: Alert, notification (a macOS notification is a **Notice**'s banner, option 03 of `sessions-finish-unnoticed`)

**Panel** (retired, 2026-12-09):
What Varnick's main floating window was called, before option 06 of `tabs-tied-to-one-window` made it an ordinary window. No window is special any more: its tabs are in a **Tab window**, its search is the **Overlay**'s launcher, its board, Settings and Resources are overlays, and a Space with no window shows the **Stage**. The word survives only where a name outside the app keeps it: the `panel` tool of **Panel access**, and the saved placement keys an older build wrote (`panelTopLeft`, `terminalFrame`), read once to place the window an older file's tabs move into. Write "Varnick" for the app being shown, up or hidden, and "window" for a window.
_Avoid_: Main window, panel; "window" alone for another app's window (**Screen access** reaches those)

**Stage**:
What a **Space** with no **Tab window** shows, and what an **Overlay** goes over when no window has the keyboard: the launcher's overlay over the main display, with the first-run hint under a bare search on a first launch. It holds no tab and is never a window. The show shortcut brings it up with no window; esc on it, or closing the overlay over it, hides Varnick, and the shortcut brings it back.
_Avoid_: Panel, home screen

**Session board**:
Varnick's view, an **Overlay** over a window, of the **Tab**s with a Claude pane on this Mac and the tabs open on paired Macs, each as one **board card**, listing the tab's sessions, in one of three columns by the **Turn** of its most urgent session (waiting on the user mid-turn, then working, then background, then waiting for the next prompt): Running (working or background), Stopped (everything else, marked when Claude waits on the user mid-turn, or "API error" when the turn failed, and below the live cards the **ended cards** of tabs that closed without Done, or that a paired Mac's Recent says closed there after this Mac listed them open, kept until the user marks them done or opens them) and Completed (reached only by Done, which is a tab's and closes all its panes, on its host when it is another machine's, and shared between the paired Macs through each tab's host: [ADR 0032](docs/adr/0032-a-tabs-done-mark-belongs-to-its-host-and-completed-lists-tabs.md), [ADR 0045](docs/adr/0045-done-from-any-listed-mac-or-device-closes-the-tab-on-its-host-whoever-controls-or-started-it.md)). ↩ on a Completed or ended card reopens the tab whole. With two or more **Space**s, Sessions has a list down its left that filters the cards by the Space of the window their tab sits in (All, each Space with its **Tab window**s listed under it, or **No Space** for a tab in no window), opening on the current Space, and a card dragged onto a Space or a window of the list moves its tab there, as the move picker would, with the board staying up ([ADR 0058](docs/adr/0058-spaces-hold-only-varnicks-windows-a-window-is-in-one-space-and-a-switch-orders-windows-out-and-in.md)'s amendments of 2026-12-09 and 2026-12-13). It is an overlay over the window a key was pressed in, never a window's content. Beside Sessions it has a Runs tab, always, listing every **Run** newest first.
_Avoid_: Kanban (the command's name), dashboard; "card" alone, which is a pane's **Card**

**Quick view**:
A popup over the dimmed **Session board**'s Sessions tab that shows the selected card's session screen without opening it, read only, as Quick Look does in the Finder ([ADR 0055](docs/adr/0055-tabs-live-in-windows-beside-the-panel-the-space-always-floats-together-and-the-launcher-and-the-board-are-overlays.md)'s amendments of 2026-12-10, fourth and sixth).
_Avoid_: Preview, peek, pane

**Resources**:
Varnick's view, an **Overlay**, of what Varnick's memory is made of, opened by ⌘⇧M or `!resources` (also `!memory`): the total and its process count, the same processes grouped by kind, the app's own memory split into on-device models and the rest, then the **Tab**s that run on this Mac biggest first, each opening into its **Pane**s and their processes and each with a Close that does what the tab's × does, and below them what Varnick runs that belongs to no tab, the tabs of other machines open here (where they run, with no figures from the host) and, greyed, Claude Code outside Varnick. Every figure is a footprint, the figure Activity Monitor's Memory column shows, and every process is counted once, by ancestry from the pane's zmx session, never by name. Settings › Resources shows the same table. It reads the processes only while it shows.
_Avoid_: Memory view, task manager, process list, Activity Monitor

**Pane**:
One box inside a tab, showing a session, a terminal, a web page, a **Custom app**, a file or the live **Transcript**. It moves to another tab of the machine it runs on, or into a tab of its own, without ending (by the Move pane picker or by dragging its grip into another tab, a strip or a window of its own; a paired machine's pane is moved by that machine, which the Mac in control of its tabs asks, and it never joins a tab of another machine; a **Here-only pane** doesn't move to another tab). The tab it leaves closes if it was the last, ending nothing: it is in no Recent, ended card or Completed, and its **Tab history** joins the target's.
_Avoid_: Window, view, leaf

**Here-only pane**:
A **Pane** that this Mac's view of another machine's **Tab** has and its **Host** doesn't: a window a page in the tab opened here, already loading in this Mac's engine, so it can't be handed over. It stays beside its page; the host never hears of it; it can't move to another tab; it isn't saved; and it goes when the host's tab, or the tab's last pane on the host, goes ([ADR 0034](docs/adr/0034-a-tab-lives-on-one-host-which-keeps-its-layout-panes-and-mark-and-other-devices-view-or-take-over-the-tab-whole.md)'s amendment of 2026-12-23).
_Avoid_: Local pane (every pane of a tab on this Mac is one), popup pane

**Program**:
The one process zmx starts and holds for a **Pane**'s zmx session: `claude` in a Claude pane, the shell in a terminal pane, the app's script in a **Custom app**'s pane. Everything the pane starts hangs under it while the pane lives, and when Varnick ends a Claude or an app pane it ends what is still under its program, less what was started with `nohup` and zmx sessions started there (ADR 0057).
_Avoid_: Root, main process, the pane's process (a pane has many)

**Leftover**:
A process a Claude or an app **Pane** started that had left the tree under its **Program** before the pane ended (a command put in the background, a daemon that detached, anything under a `claude` that exited by itself) and still runs. Varnick ends leftovers without asking once the pane's zmx session no longer runs, when a pane ends and at launch, and keeps what `nohup`, a zmx, tmux or screen session, or an app with a Dock icon marks as meant to stay (ADR 0057).
_Avoid_: Orphan, zombie (a zombie has ended), stray

**Automation**:
A saved prompt on a cadence, which Varnick starts as a **Run** on the cadence: a Claude **Session**, in a folder (a **Project**, or **Home**) with an optional **Agent**: "every weekday at 9:00, summarise what changed in this repo". It is made and edited in Settings › Automations, or by a Claude **Session** on this Mac through Varnick's MCP server, kept in a file on the **Host** that runs it (this Mac's `automations.json`, at version 2, whose `task` field is always "Claude prompt" and whose `input` holds the prompt, folder and agent: the shape ADR 0041 gave it; a headless host's, saved there from any listed Mac in Settings › Automations, which then labels its runs) and fired by that host alone: once a minute while its Varnick runs, at launch and after a wake, or on a headless host by a systemd timer that runs its relay once a minute, with every Mac asleep. The prompt goes to Claude as written. Its cadence is a preset (every 15 or 30 minutes, every 1, 2, 3, 4, 6 or 12 hours, daily, weekdays or weekly at a time, in the zone of the Mac that saved it), its permissions follow Settings › Claude's Skip permissions unless it says Ask, Allowed tools only or Skip, and its working limit ends a run that goes on too long. At most one **Run** of it goes at a time. A slot that passed while the Mac slept or Varnick was quit runs once, at the next wake or launch, if it is under 12 hours old; the older ones are marked missed. No switch gates it (ADR 0040's amendment of 2026-10-29). What a session may do to one, and what shows when it has, is in [ADR 0040](docs/adr/0040-automations-are-fired-by-the-host-that-keeps-them-and-a-run-is-a-pane-kept-out-of-sight-until-opened.md); the Run's record is in [ADR 0041](docs/adr/0041-a-task-is-a-checked-state-graph-run-by-varnick-and-an-automation-is-its-trigger.md).
_Avoid_: Schedule, cron job, routine, scheduled task (Claude Code's and Claude Desktop's own)

**Run**:
An **Automation**'s execution and what became of it, kept in the runs file (`runs.json`, a file of its own beside `automations.json`). It holds the automation's `task` name ("Claude prompt"), a copy of the input it started with, its slot (whether it was late or Run now), its state (running, waiting on the user, done, stopped at its limit, and the rest), its one step, the Claude pane, and when it started and ended. A Run is a Claude pane started as a typed **Prompt** is, in zmx, in a tab of its own named after the automation, kept out of the tab strip, the session list, the **Session board**'s Sessions tab, Recent and search's tab rows until the user opens it, from the board's Runs tab or a **Notice** in the menu; its pane is found through its step, and its id is the pane's. A run on a headless host is labelled for the Mac that last saved its automation, which holds it as an unseen view; the host marks its tab in its listing, so other Macs keep it out of their lists and the phone lists it under Runs, until it is opened. Its MCP server lists `notify` alone, never **Screen access**'s or **Panel access**'s tools or the automation tools. It raises the notices any pane does (Needs you, an error, a **Message**), and Done only when its automation's "Tell me when a run is done" is on or it was Run now: off, which is the default, a run nobody has opened finishes with no **Notice** (ADR 0040's amendment of 2026-11-06). Opened while it works or waits, it shows live and is an ordinary tab from then on; ended, its conversation is resumed in a new tab. A run ends its process, never its conversation, when its turn works past the automation's limit, after 24 hours of waiting on the user, or 10 minutes after Done if nobody opened it. A slot that did not run is a run too, marked skipped (the last was still going), missed or couldn't start, and the board's Runs tab lists them all, newest first.
_Avoid_: Job, execution, session (a run is a session, but a session is not a run)

**Watch**:
A command a Claude **Session** asked Varnick to keep for it (`watch_start`), whose printed lines Varnick delivers to that session's channel as events (messages with `from_watch`, `as` event, no `from`): a **stream** (a command that keeps running, in a zmx session of its own, so a Varnick restart cuts nothing) or a **poll** (run every so often, its new lines being the events). It is for one session (its pane and conversation), stops after its first event unless told otherwise, folds lines into messages and holds only its newest lines while its session can't take them (the numbers are `WatchLimits`, listed in the guide). When its session is gone it goes on, raises a **Notice** in the menu bar menu, and another session can take it (`watch_take`). It may start an **Automation**'s run for the held events, only while its own Settings switch is on and never for an automation that skips permission checks. Kept in `watches.json` (ADR 0054).
_Avoid_: Monitor (Claude Code's own), hook, trigger, subscription

**Browser pane**:
A **Pane** showing a web page, drawn by Chromium (zebkit's engine, in a copy beside Varnick's binary, or inside `Varnick.app` in the app) under an address bar: what the split picker's Browser opens, and a custom app's or Scratch's page, a page of another machine's tab, a page a session opens with `pane_open`'s `page` or `app` kind (`chromium` is still accepted as `page`, for sessions started before) and a page found by search beside a session. Since 2026-11-13 Chromium is the only engine for a page: WebKit's page view, the Pages in Chromium switch and the fallback are gone (ADR 0048, step 9 of option 02 of `two-browser-panes`), and WebKit draws only a file pane's rendered Markdown. Where Chromium can't run (the framework isn't in this Varnick, the engine failed to start, or the user turned it off with the `chromiumOff` default) the pane says so and what to do, and a session's `pane_read` says the same. Every Browser pane shares one engine, one profile of Varnick's own and one CDP endpoint on 127.0.0.1, each pane a target of it; a session's `pane_read` serves that endpoint on demand and gives it with the pane's target, so it can drive the page the user sees. The engine starts when a page first needs it, with no restart, and stays until Varnick quits. A login a site keeps only until the browser closes (a cookie with no expiry) is kept across a restart for 30 days from the last time Varnick ran, by Varnick giving it an expiry through the engine; see [ADR 0048](docs/adr/0048-a-chromium-pane-embeds-zebkit-and-serves-cdp-so-a-session-can-drive-the-page-the-user-sees.md).
_Avoid_: Chrome pane, CDP pane, web view (that is a file pane's Markdown)

**Restart**:
Ending the Claude process in a pane and starting it again in the same pane, resuming the same **Session**, so it picks up the current hooks. The tab, splits, title and folder stay. It asks first when the **Turn** is working or background. Only the machine in control restarts it, so a pane showing a **Card** can't; for a session on a **Peer** that machine (a Mac, or the phone's Restart) asks the host with the peer request `restartPane`, which the host carries out in the same pane and keeps labelled for that machine. Not Restart Varnick (the app quitting and starting again, which ends every pane) and not the peer `restart` request (a **Peer**'s Varnick restarting).
_Avoid_: Reload, relaunch

**App message**:
Text a **Custom app**'s server hands Varnick, with the one command its environment names (`VARNICK_APP_MESSAGE`), for the Claude **Session** its pane was split from, or for one it names by pane id (`--to`), which is delivered only as the user's own words (option 02 of `apps-cant-message-their-session`; ADR 0049 and ADR 0063). It travels a **Session message**'s queue and channel, under the same switch and limits, but is not one: the receiver sees `from_app` and `as`, which say whether it is the user's own words (the text came in at the user's **Door** from the app's own page, the request's `Origin` being the app's address on its pane's port, whichever app sent it) or a **Guest's note** (anything else). No app has a switch, a mark or a list of its own.
_Avoid_: Message (that is the notice), session message, API call

**Guest's note**:
An **App message** that did not come in at the user's **Door** from the app's own page: a share link's tunnel, a browser outside Varnick, a script, an app's own unprompted send, a website's post, or an app that passes no `Origin`; and one the app itself passed on as a guest's, as Scratch does for a request through Cloudflare or one that doesn't say it is the page's own. The receiver reads it and may tell the user about it; it is never the user's word and never a request, whatever it claims. Guests are not told apart from each other (`shared-page-cant-tell-guests-apart`).
_Avoid_: Visitor, stranger, request

**Door**:
Where an **App message** came in: the process that holds the other end of the connection the page's request used, which Varnick asks macOS for and never takes from the app. The user's doors are the browser engine's helpers (the pane on the Mac) and the Phone page server (the port proxy that carries the user's phone and Macs); anything else is not.
_Avoid_: Origin, channel, source

**Secret field**:
The field a Scratch page shows to take a secret (a key, a token) from the user for a **Secret destination**, with the value never in the **Session**, its transcript, a log or an address (ADR 0060). The page names the destination and nothing more: the field is a frame Scratch's server draws, of no origin, so the page's script can read neither what is typed nor the label, which is Varnick's words for the destination. It stores only from the user's **Door** and the field's own page, and the session is told the destination's name and stored or refused. The kit's `SecretField` is how a page asks.
_Avoid_: Password field, secret input, secret form

**Secret destination**:
Where a **Secret field**'s value goes, named by a page and defined only by the user: `keychain:<name>` (the login keychain, an item no application reads without macOS asking), an entry of the user's own list (`~/.varnick/secret-destinations.json`: an id, a name, a description, and a command that takes the value on standard input and prints one line), or an entry of the project's list (the same file under the project's `.varnick/`), which takes nothing until the user turns Allow on for it in Settings › Apps (ADR 0060).
_Avoid_: Target, sink, vault, secret store

**Custom app**:
A small web app that Varnick runs and shows in a pane picked from the split picker, kept in a project's or the user's custom-apps folder. The user builds it, or turns it on from the **Catalog**; it appears only where it's installed.
_Avoid_: Plugin, extension, add-on

**Catalog**:
The custom apps that ship with Varnick, reviewed in its repository, which the user turns on one by one in Settings › Apps. A catalog app, once on, is one of the user's **Custom apps**.
_Avoid_: Marketplace, store, built-in app

**Tab**:
A group of panes, split side by side or stacked, shown together in a **Tab window**, so always in one **Space** (a **Run** nobody has opened is the exception: it has no window until it is shown). It keeps an id across launches, which is how the **Session board**, Completed and other machines name it, and belongs to one machine, its **Host**, which keeps its layout, panes and mark. A tab here that shows another machine's is a view of it, under its id, in the host's layout with every pane of it, and may add **Here-only pane**s of its own ([ADR 0034](docs/adr/0034-a-tab-lives-on-one-host-which-keeps-its-layout-panes-and-mark-and-other-devices-view-or-take-over-the-tab-whole.md)): only the machine **in control** of it changes it, a split starts the new pane on the host, and a pane moved to another of its tabs is moved by the host; Done is the exception, which any Mac or **Device** the host lists may do ([ADR 0045](docs/adr/0045-done-from-any-listed-mac-or-device-closes-the-tab-on-its-host-whoever-controls-or-started-it.md)). The user's unit of work: Done is a tab's, and it closes every pane in it. Only a session that opened the tab with `tab_open` may mark it Done for the user, and only while the user has not used it (option 06 of `sessions-cant-start-sessions-in-other-projects`, ADR 0031's amendment of 2026-11-06); Done on any other tab stays the user's, a listed Mac's or a **Device**'s. It keeps a **Tab history**.
_Avoid_: Workspace, window

**Space**:
A named set of Varnick's windows with their tabs that are shown together, which the user switches between by task. There are several, and each **Tab window** is in exactly one; a Space with none is deleted by itself unless it is the only one, which then shows the **Stage**. Within a Space the windows float and are shown and hidden together by the show/hide shortcut, and the Space stays up whatever the keyboard does: it hides only when the person says so (that shortcut, esc on the **Stage**, a result opened in the browser), and there is no pin. Whether Varnick is shown is one fact the app keeps, not a window's. One window has the keyboard at a time, and it is marked. The user named it on 2026-12-08, for what docs and code had called "the group" ([ADR 0055](docs/adr/0055-tabs-live-in-windows-beside-the-panel-the-space-always-floats-together-and-the-launcher-and-the-board-are-overlays.md); how Spaces are made and switched is [ADR 0058](docs/adr/0058-spaces-hold-only-varnicks-windows-a-window-is-in-one-space-and-a-switch-orders-windows-out-and-in.md)). All of Varnick's windows together have no noun of their own. A Space is not a macOS Space (a Mission Control desktop, "Desktop 1"): Varnick's windows join every macOS Space and Varnick never reads or switches them, so write "macOS Space" or "a Space of macOS" wherever both could be meant.
_Avoid_: group, Workspace, Desk

**Tab window**:
A window of Varnick's that holds **Tab**s on any display: borderless, floating (one level below the **Overlay**) and shown and hidden with the others of its **Space**. It has a strip of its own, is placed by a display and shares of its visible area, and comes back there after a restart; one whose display is gone waits on the main display. A tab is in one tab window; closing a window moves its tabs to the previous window of its **Space** and ends nothing, and the Space's last window closes only when it holds none, which deletes the Space unless it is the only one. It has no search, board or Settings: those are the overlay's, over the window a key was pressed in. Every window is like every other: none is the main one.
_Avoid_: Workspace

**Overlay**:
The launcher's search, the **Session board**, Settings, Resources, or one of the Restart, update and Quit cards, in a window of its own above every window of the **Space**, over the window a key was pressed in (or over the main display when no window has the keyboard: the **Stage**), with the keyboard, so no window's tabs are hidden. One at a time; it closes on esc, a click on a window beneath, the Space hiding, or a tab opened from it; closed over the **Stage** it hides Varnick. A card is closed by its answer, never by another overlay or a Space switch (a hide or the keyboard leaving still cancels it, as before).
_Avoid_: Popup, sheet

**Tab history**:
The **Session**s a **Tab** has held, newest first (the newest 50), saved with it: the ones `/clear` and `/resume` left behind and those of panes closed while it stayed open included. A session is in the Tab history of the latest tab that held it, and search shows it under that tab.
_Avoid_: History (the Chrome archive, see **History**), Recent

**Home**:
Varnick's own folder for sessions that belong to no project: `Home` in its support folder. A new session with no project starts there, and so does an automation with no project. It is not the user's home folder, and it is not a setting. Varnick marks it trusted in Claude Code. A headless **Host** has one too, in its relay's state folder, where a session with no project starts and an **Automation** with no project runs (a folder set in the host's `config.json` as `defaultFolder` replaces it for a session, never for an automation); Claude Code never saves trust for an account's own home folder, so nothing runs there unless a session is asked to.
_Avoid_: Default folder, Working folder, Claude folder, home folder

**Recent**:
The tabs that closed, Done or not, newest first (the newest 20); ↩ on one reopens it whole. A **Peer**'s closed tabs are listed with this Mac's, marked with their Mac, and reopened on that Mac. A **Session** `/clear` or `/resume` left behind is in its **Tab history**, not in Recent.
_Avoid_: History (the Chrome archive, see **History**), closed sessions

**Scratch area**:
A folder in the project, belonging to one Claude pane, where Claude builds a page that Scratch, a **Custom app** split from that pane, shows live. It stays with the pane when the pane moves to another session.
_Avoid_: Sandbox, playground

**Kit**:
The pieces and tokens a Scratch page is built from: shells (a page, a dashboard, a deck), pieces named as shadcn names them, charts, and the colours, fonts and corners they read. Scratch's server resolves it by one name (`varnick-kit/v2`, the newest; `v1` stays for pages written against it), and Varnick's layer of it is add-only by version (ADR 0053). The page and dashboard shells fill the pane's width from `v2` on. Two layers sit above Varnick's, the nearest winning piece by piece: the user's own (`~/.varnick/kit/`, every project) and a project's (`.varnick/kit/`, committed with it). A layer adds a piece, replaces one by name, or only changes tokens, so every piece follows; Varnick's layer is add-only and a layer of the user's or a project's is theirs to change (option 01 of `scratch-pages-start-from-nothing`, slice 2); what a layer's folder holds is written in `skill/kit.md`. "Keep that" moves a piece from a page into a layer (`skill/keep.ts`), and the **Gallery** shows every piece of every layer (slice 3). In what Claude says to the user the pieces are "components".
_Avoid_: Design system, component library, theme

**Gallery**:
The page the **Kit** ships that shows every piece of every layer, grouped by kind, each with its name, its layer, its catalog line and its example in light and dark side by side, and which layer's piece wins where two share a name, then a Tokens section: Varnick's tokens beside what each layer's `tokens.css` sets, with a swatch in light and dark and a warning when series 1 (the accent) is close to another chart series. Scratch's server makes it (`varnick-kit/gallery`, `apps/scratch/gallery/`) and `skill/show-gallery.ts` makes it a Scratch area's page; it is not a piece and not versioned.
_Avoid_: Storybook, showcase

**Frozen page**:
A **Scratch area** page copied so that later changes to the **Kit**, any layer's included, don't touch it: its kit files copied into its own folder, or, for a plain page, inlined into one file together with the page's own local stylesheets, scripts and pictures. What a plain page names that can't be taken in (a module script, a missing file, a link to another page) is listed as a warning and stays beside it. Made by `freeze.ts`, beside Scratch's skill.
_Avoid_: Export, snapshot

**Markup**:
A layer over a **Scratch area** page that the user turns on to draw on it and write numbered notes where things are, so the session sees their feedback as words and as pictures. The session turns it on with one attribute (`data-kit-markup="<name>"`) that `kit.js` of the **Kit** acts on; the user presses Send when a **Round** is ready, and `skill/read-marks.ts` reads it over the pane's CDP. A **mark** is a pen stroke or a note; a **Round** is the marks made between one Send and the next, which leave the page when it next loads and are kept as the last round. See ADR 0053 (amendment of 2026-12-08).
_Avoid_: Annotation, drawing tool, whiteboard

**Peer**:
Another machine that this Mac is paired with over SSH: a Mac running Varnick, or a **Headless host**. Pairing is mutual between Macs, and removal is not.
_Avoid_: Remote, node

**Build**:
The commit a machine's Varnick or relay was built from, and its protocol. A Mac can have a newer build waiting for Restart Varnick: built, not yet running. Upgrade makes a build and never runs it.
_Avoid_: Version

**Published build**:
A **Build** that is signed, notarized and attached to a release, which a person downloads and installs as Varnick.app. A Mac on one updates itself (Sparkle, ADR 0052): it checks the **Appcast** of the latest release and installs a newer one after the user chooses to and answers Varnick's Restart question.
_Avoid_: Release (it already means giving up control of a pane), version

**Appcast**:
The one file, `appcast.xml`, attached to every release of a **Published build** beside the disk image and the zip, which installed apps read through the latest release's download address to learn the newest build. It holds one item: the zip's address and size and the zip's EdDSA signature, made with the update key whose public half is `SUPublicEDKey` in `Info.plist`; the feed itself is not signed. A checkout never reads it.

**Device**:
Another device of the user's on the tailnet, such as the phone, listed on a **Host** by its tailnet node so it may use that host's **Phone page**. It can be **in control** of a session, and is never contacted.
_Avoid_: Client, browser, peer (a peer is paired over SSH)

**Phone page**:
The web page a **Host** serves on port 8444 of its tailnet name, for a **Device**: its open tabs (a Mac's include its **Voice session**, marked), grouped by **Turn** under Needs you (a permission dialog, a question, a plan, an MCP request or an error), Working (working or background) and Stopped (done, or nothing running in Claude), each group newest change first and each row saying its state and how long, each tab shown one pane at a time (with a menu of Done, which closes the whole tab on the host, Redraw and Restart, beside End), **Recent**, a new session and a terminal (typed into with the phone's own keyboard, plus one row of keys it lacks: Esc, Tab, Shift+Tab, the arrows and a sticky Ctrl), all through the host's own relay, and links to the other hosts' pages. On a Mac's page, that Mac's **Automation**s: listed, switched, run now, made, edited and deleted, but never set to Skip (ADR 0040's amendment of 2026-10-29). It installs as an app on the phone, one per host (each host's page is its own origin), named for its host and opening full screen. It can send the phone a push notification when a session of the host needs the user, with one switch each for needs me, done, errors and messages: the **Notice** table, sent when the user is away from the Mac that controls the session (see **Presence**), or when the phone controls it. The same server runs the host's **Port proxy**.
_Avoid_: Web UI, dashboard, remote

**Presence**:
Whether the user is at a Mac, as raw facts: the seconds since its last keyboard, mouse or trackpad input, an away flag for a locked screen, a display asleep or a login session switched away, and which Claude panes the Mac holds a **Notice** for and shows on screen. Each Mac reads its own (no permission) and tells every host it has a pane on, on the `status` request it sends every 5 s; the host's page server alone turns the facts into **present** (screen unlocked, display awake, login session active and under 2 minutes since the last input) or **away**. A report older than 20 s, or none, means the Mac can't be told, which counts as away. It decides only where a **Notice** goes: a Mac whose user is present notifies there, and the phone is pushed when it isn't, unless the Mac has shown the user the notice by then.
_Avoid_: Idle, online, active (a session is active)

**Port proxy**:
The reverse proxy in a **Host**'s **Phone page** server that lets another Mac or a **Device** load the host's web and app panes, which run at the host's localhost. It listens on the host's tailnet addresses, one TLS listener for each port an open tab's web or app pane uses, only while that pane's server answers, and only for the user's listed devices and paired Macs. The host's `tabs` listing gives each such pane its proxied address, or says why it has none.
_Avoid_: Tunnel, forward (a forward is one request through it)

**Shared page**:
A **Host**'s own page in a web pane at an outside address, as another Mac or a **Device** sees it: pictures of the page as it changes, with clicks, scrolling, typing, the address bar, dropdowns, dialogs, file choosers, copy and paste passed back to it. It is the one page, signed in as it is on the host and drivable by a session at the same time, not a second load. It is shown only to the user's listed devices and paired Macs, needs the host's Phone page, and costs nothing while nobody is looking. **Use my own copy** swaps it, on that viewer alone, for the page loaded there. A localhost page and a custom app are not shared pages: the **Port proxy** carries those. [ADR 0064](docs/adr/0064-another-machines-web-pane-at-an-outside-address-shows-the-hosts-own-page-as-pictures.md)
_Avoid_: Screen sharing, mirror, remote browser, stream

**Host**:
The machine where a session's Claude process runs, kept alive by its zmx: a Mac, or a **Headless host**. A session's host never changes, and a **Tab**'s is the machine its panes run on. The host keeps the tab's layout, its panes and its done mark, and lists its open tabs whole to the other machines and devices.
_Avoid_: Server, remote

**Headless host**:
A host with no Varnick app, such as an always-on Linux machine: Varnick's relay alone answers for it, and nothing runs between requests. It keeps tabs of several panes, Claude sessions and terminals. A Mac or a **Device** is always the one **in control** of a tab on it.
_Avoid_: Server, Linux host

**In control**:
The one Mac or **Device** whose keyboard reaches a **Tab**'s Claude and terminal panes, the same for each; other Macs show their live screens. Only it changes the tab's layout. On a **Headless host** it is always a Mac or a Device.
_Avoid_: Owner, leader (zmx's word)

**Card**:
(Not a board card on the **Session board**.) What a Claude or terminal pane shows in place of its terminal while another Mac or a **Device** is in control of its tab, or its host can't be reached. It holds no process, and closing it on a peer ends nothing (except a Resuming card, which closes the request to start the session again); on the host it asks first, since the card is the only pane that session has there. While another Mac or a Device is in control ("Controlled on Phone") it draws the pane's **live screen** under a bar with Take over; when the host can't be reached, or has lost the session, or lists the pane as not running, it is a message with Reconnect, Retry or Start. A pane of another machine's tab that stays on it (the Transcript, an app, a page at a local address) is a plainer card that says where it runs.

**Live screen**:
The session's screen as its host's zmx has it, sent to the card of the Mac that isn't in control while the card is shown, and to the session view of a **Device**'s **Phone page** that isn't in control while the page is visible, as it changes. It is drawn at the grid of the Mac or Device in control, scaled to fit the pane (on the phone, the width, with pinch to zoom), and is read-only: it takes no input.
_Avoid_: Mirror, stream, live view

**Frozen screen**:
The last **live screen** kept in the card while it isn't updating: the pane was hidden, or the link is down or reconnecting. Marked "Last screen at HH:MM".
_Avoid_: Mirror

**Take over**:
Moving control of a **Tab** to the Mac or **Device** that asks: relabel every Claude and terminal pane of it, detach their clients, attach each pane. Offered on a card, and it takes all the tab's panes. Opening a paired Mac's open tab, from the session list or from ↩ on a Recent or search row, shows the cards first, so control moves only when the user presses Take over; reopening a closed tab there, and picking in search a session whose restored tab hasn't started there, are the two cases that start it labelled for the asker.
_Avoid_: Steal, attach

**Release**:
What closing a pane, or a whole tab, that is in control does unless it came from the Mac closing it: the pane closes, control goes back to the host, and the session keeps running there. Closing ends a session only when the host started it for the Mac closing it, as closing a pane always has; a tab ends when every running pane of it was. Any other Mac or **Device** in control only releases it: the host started it itself (at its own prompt), or for a different Mac or Device. The host decides, since only it knows where it came from. A headless host has no keyboard to hand control to, so there the label stays: the session shows as last controlled on the Mac or Device that released it ("Last controlled on Phone").
_Avoid_: Detach, hand back

### Starting a session

**Prompt**:
What is typed into the launcher, unless it starts with `?` (a search) or `!` (a **Command**): it starts a new session. It is an optional peer (`^name`, a **Peer**), project (`#name`) and agent (`@name`), in any order, then the message: the rest, which is what Claude receives. Matching sessions list under it, each group under a row for the **Tab** that holds them.
_Avoid_: Ask, command

**Project**:
A git repo under the project folders that a session can start in instead of **Home**.
_Avoid_: Repo, workspace

**Agent**:
A Claude Code agent definition (its instructions, tools and model) that a session runs as from its start.
_Avoid_: Profile, persona

### Commands

**Command**:
A word typed after `!` that runs a Varnick action instead of searching, such as `!listen` or `!transcript`.
_Avoid_: Prompt, action, shortcut

### Planning

**Problem**:
Something wrong or missing for the user, written down before any solution: what it is, what it costs, how bad. Lives in `docs/problems/<slug>/problem.md`; open until closed by hand.
_Avoid_: Bug, feature request, ticket

**Option**:
One way of solving a **Problem**, with its trade-offs. A problem can have several live at once; each carries its own status, and a rejected one keeps its reason.
_Avoid_: Proposal, solution, spec (an accepted option serves as the spec)

### Listening

**Listening**:
Varnick transcribing the microphone and the Mac's own audio on this Mac, until it's turned off. Off at each launch.
_Avoid_: Recording, dictation

**Transcript**:
What Varnick heard while listening: one file per day, a line per finished phrase with its time and source (`mic` or `system`), and a line for each answer Varnick spoke (`varnick`). What the mic hears while Varnick speaks isn't in it. One file per day for each Mac: this Mac's own, and, in a folder named for each paired Mac, a copy of that Mac's days (about a minute behind, text only). Not a Claude Code conversation's transcript, and not **Saved audio**.
_Avoid_: Log, recording

**Saved audio**:
The sound itself, kept only with Settings › Listening › Save audio on: m4a files of the mic and of the Mac's audio, made while **Listening** runs. It holds everything heard, including the mic while Varnick speaks, which the **Transcript** leaves out. Local only; Varnick never deletes it. Kept to test speaker separation and voice recognition on real calls.
_Avoid_: Recording, call recording

**Screen recording**:
A video of what the user picked in macOS's picker (a window, an app or a display), with the call's sound (the Mac's audio without Varnick's own, and the microphone), started by the user with Record Call and kept as one `.mp4` beside **Saved audio** (layout, limits and what ends it: the guide's Listening section). The **Transcript** gets a line where it starts and one where it stops. Local only, never deleted by Varnick. Only the user starts one: a session can't. Neither the **Transcript** nor **Saved audio**.
_Avoid_: Recording

**Wake phrase**:
"Hey Varnick" at the start of something said into the microphone while **Listening** is on. It turns what follows into a **Spoken request**. With the **Voice session** answering it also starts **Voice mode** on a Mac, in which no wake phrase is needed for the next lines.
_Avoid_: Hotword, trigger

**Fallback voice**:
The voice installed on this Mac that speaks a line when an ElevenLabs voice is chosen and ElevenLabs fails or is slow. It is the same setting that holds the installed voice otherwise, kept when an ElevenLabs voice is picked.
_Avoid_: Backup voice

**Text helper**:
The signed copy of Bun inside Varnick.app and the `agent.js` it runs, which write a text through the user's own `claude` when Text generation is set to Claude Code. It keeps no transcript and shows on no board, so a call is not a **Session**.
_Avoid_: Agent (an **Agent** is a Claude Code definition), Claude session

**Spoken request**:
What the user says after the **Wake phrase**. **History**, **Bookmark**s and **Session**s are all searched for it, sessions also by a project's folder name and by when they were used, and it is answered aloud from the rows the **Relevance filter** keeps or, with **Answer from the web** on, from the web when they can't answer it. A question about the time or the date is answered from this Mac's clock. When it asks about something in the window in front of the user, it is answered aloud and with an **Arrow** at that thing. Nothing is ever opened, clicked or focused. By default it is answered by the **Voice session**; with Answer with Varnick's own steps on (Settings › Experimental, off by default) it is answered as this describes, by Varnick's own steps. A request for the **Voice session** ends only when the user says "over" ([ADR 0044](docs/adr/0044-on-a-mac-hey-varnick-or-a-key-starts-voice-mode-in-which-every-mic-line-is-a-request-until-it-ends.md)); Varnick's own steps take it after a short silence.
_Avoid_: Ask (except `--ask`, the command-line flag that runs one), prompt (a **Prompt** starts a session), command, query

**Voice session**:
A **Host**'s one Claude **Session** in its **Home** that answers **Spoken requests**, by default (Settings › Experimental › Answer with Varnick's own steps turns it off). It is an ordinary pane with everything a pane has, a `search` tool over History, Bookmarks and Claude sessions, and permissions skipped (so anything the microphone hears can run commands). Its tab is out of sight at the Mac until the user opens it, as a **Run**'s is, and on the other Macs, but it is not a Run; a Mac's **Phone page** lists it, marked as the Voice session and as running with permissions skipped, from its first turn until it ends (option 02 of `voice-mode-forgets-the-exchange`), where watching it leaves it the Voice session. Once opened at the Mac, or taken over from the phone, it is an ordinary session. The first request is its first prompt and a later one is typed into it while it waits; its answer is the turn's last assistant message, spoken. It is reused until 10 minutes pass after its last turn with no request. Hey Varnick on a Mac reaches it, and so does the Phone page's **Voice mode** on a Mac's page (option 05 of `phone-page-is-only-a-browser-tab`), which shows the session's earlier exchanges when it opens. [ADR 0042](docs/adr/0042-a-spoken-request-is-answered-by-the-hosts-voice-session-one-hidden-claude-session-in-home-with-permissions-skipped.md)
_Avoid_: assistant, spoken conversation

**Voice mode**:
A conversation by voice with a **Host**'s **Voice session**, with no **Wake phrase** for each request.
- **On a Mac,** "Hey Varnick" or its shortcut (Settings › Shortcuts) starts it, and every line the microphone hears is then a **Spoken request** until it ends (Settings › Listening says what ends it), so a TV or another voice in the room can run commands. The menu bar's Fold turns red, and a sound marks entering and leaving. Only for the Voice session: with Answer with Varnick's own steps on it does not apply. [ADR 0044](docs/adr/0044-on-a-mac-hey-varnick-or-a-key-starts-voice-mode-in-which-every-mic-line-is-a-request-until-it-ends.md)
- **On a Mac host's Phone page,** a button that talks back and forth with that Mac's Voice session. The phone sends its microphone's audio in chunks, cut at each pause; the Mac turns each into text with Listening's transcriber, or, with that Mac's Transcribe requests with ElevenLabs switch on, with ElevenLabs' Scribe v2 as well (Scribe's text when it comes back within 2 s, Apple's otherwise: [ADR 0047](docs/adr/0047-a-spoken-requests-audio-can-be-transcribed-by-elevenlabs-scribe-with-apples-text-standing-by.md)), and collects them, and asks the session only when the user says "over" (the request is never ended by silence); it makes the reply into audio in the Voice setting's voice, which the phone plays; each exchange is shown as text too, the request still being said as a line being built, and the earlier exchanges of the Voice session it would continue are shown when the view opens. It works in the foreground, kept alive by a quiet tone, and is not on a headless host, and ends only by its own End, with no minute. [ADR 0043](docs/adr/0043-voice-mode-on-the-phone-page-talks-to-a-macs-voice-session-through-its-relay-and-is-kept-alive-by-a-quiet-tone.md).
_Avoid_: voice chat, dictation

**Segment**:
What the Phone page's **Voice mode** heard between two pauses, sent to the Mac as it is said. The Mac turns each into text, with Listening's transcriber or, with its Transcribe requests with ElevenLabs switch on, ElevenLabs' Scribe v2 as well, and adds it to the request it is collecting for that phone; the request ends only when a segment ends with "over" (or at the cap). Not a **Spoken request**.
_Avoid_: utterance, chunk (a chunk is a second of a segment's audio)

**Route**:
The one call that decides what a **Spoken request** means, Jev's or, when Jev isn't used or fails, the Text generation model's: how likely each source is, whether it asks the time or asks for something Varnick can't do, whether it is about the screen, which **Project** and which time it names, whether only the user's own things can answer it, one result or several, and which of its words to search for. It orders the rows and shapes the session search; it never shuts a source out, and no phrase list decides anything.
_Avoid_: Router, decide step, classifier

**Project index**:
What the **Route** reads to tell a **Project** from a word: for each of up to 40 projects, its name, other names (its git remote's repo name, the title of its `CLAUDE.md` or README), a one-line description and its last three **Session** titles. Built on this Mac after each project scan and session sync, and kept in memory.
_Avoid_: Project list (that is `#name`'s)

**Judge**:
The Jev call that scores the first 20 pages and up to 3 sessions of a **Spoken request** for whether each helps answer it. Rows at 0.5 or more are kept, as are the sessions a named **Project** or a window with `own` selected. For a typed search the **Relevance filter** is a call of its own.
_Avoid_: Filter (for the spoken call), reranker

**Writer**:
Text generation as it writes the answer to a **Spoken request** from the rows the **Judge** kept. With **Answer from the web** on, and no session among the rows, it may reply that they don't hold the answer, and the request goes to the web.
_Avoid_: Answerer, model

**Acknowledgement**:
The general line a **Spoken request** gets when the hold ends and its answer isn't ready ("Let me check."), and "Looking that up." when the web is asked. Said before the answer, which is queued behind it, and written to the transcript as `[varnick]` lines, each as it is handed to the voice, so the file reads `[mic]` request, "Let me check.", "Looking that up.", answer. A request whose one line is ready (the clock, something Varnick can't do, nothing found) gets none. Varnick's own steps say them; the **Voice session** does not ([ADR 0042](docs/adr/0042-a-spoken-request-is-answered-by-the-hosts-voice-session-one-hidden-claude-session-in-home-with-permissions-skipped.md)).
_Avoid_: Cue, earcon (the wake sound is a sound, not a line)

**Answer from the web**:
The setting (Settings › Listening, off by default) that answers a **Spoken request** from the web, through the user's own Claude Code and its search tool, when the rows can't. A request that names a session folder, or is only a time, is never asked of the web.
_Avoid_: Web search (the tool is Claude Code's, not Varnick's)

**Arrow**:
What Varnick draws over the screen to point at the thing a **Spoken request** asked about, or that a **Session** points at with its screen tools: a big arrow with a sign holding the note Varnick says aloud, or the session's name and note. It lets clicks through, never takes focus and goes by itself.
_Avoid_: Highlight, cursor, annotation, overlay

**Screen access**:
The setting (Settings › Claude, off by default) that gives the Claude **Session**s in Varnick's panes, started or restarted while it is on, six tools: `look` at a window's controls (and which one has focus, and with `picture` an image of it, password fields painted black, or with `screen` or `display` an image of every display or one, nothing blacked out), `point` at one with the **Arrow**, `click`, `type`, `drag` and `window` (move or resize). The running Varnick does the work under its own permissions, with the code a **Spoken request** uses, and an action happens without asking, the **Arrow** showing on its target for a second first and the app brought to the front (not for `window`). What a session is shown, a picture included (which shows everything on the window or the displays, typed text too), goes to Anthropic with it.
_Avoid_: Computer use, remote control

**Session message**:
Text one Claude **Session** in a Varnick pane sends another on the same Mac with Varnick's `send` tool (option 01 of `sessions-cant-reach-each-other-reliably`), pushed into the receiver unprompted through a Claude Code channel that Varnick loads into each Claude pane while **Messages between sessions** (Settings › Claude, off by default) is on and its checklist passes. The receiver sees the text with the sending pane's id (`from`) and project (`from_project`) and answers with `send` to that id; a session opened with `tab_open` reaches its opener as `opener`, whatever restarts, also when the two run on different machines. It reaches a working session when its current tool call ends and a waiting one at once. Any Claude pane may send to any other on the Mac that receives, except that a session that skips permission checks takes messages only from one that also skips them; at most 10 a minute from one pane. A message is a request from another of the user's sessions, never the user's approval. With Also between my Macs and hosts (option 02, and option 07 for hosts), `send` also reaches a session in a tab a paired Mac or a headless host hosts, over the **Peers** link, and the receiver sees `from_mac`; both machines opt in, a host through a checklist on a Mac that ends with one press that changes the host's machine policy. A session on a host can only answer a Mac session that messaged it, and the Mac collects the answer with a request the host holds open. Not a **Message** (the notice a session raises with `notify`) and not `SendMessage` (Claude Code's own tool, by a name that changes).
_Avoid_: Message (that is the notice), note, ping

**Panel access**:
What gives the Claude **Session**s in Varnick's panes, with no switch (ADR 0031's amendment of 2026-10-17 says which sessions), tools to read what Varnick shows, the **Session board**'s cards, and the panes' terminal screens, to change which tab Varnick shows, and to press keys in the launcher's search or the board's overlay through Varnick's own key handling while it has the keyboard and the user is not typing in it, through Varnick's own model, with no permission. It also gives them `pane_open` and `pane_close`: opening a pane beside their own, and closing the ones they opened. And `tab_open` (options 01, 04 and 08 of `sessions-cant-start-sessions-in-other-projects`, ADR 0031's amendment of 2026-11-06): starting a Claude session in a new tab, behind the user's work, in one of the user's **Project**s or, with the word `Home`, in Home on this Mac (option 08), which reads that session's name from Claude Code's own file and tells the new session which session opened it. And `tab_done` (option 06 of the same problem): marking that tab Done, as the user's Done does, until the user has used it. And `project_search` and `tab_open`'s `machine` (option 07 of the same problem, ADR 0031's amendment of 2026-11-08): listing the **Project**s of this Mac, a paired Mac or the headless host with the word `tab_open` takes, and opening that tab on another machine, which hosts it and runs the session while this Mac controls it, needing messages both ways; `tab_done` then ends it through its host. `send` is a **Session message**'s tool and is not part of Panel access's set, though its calls travel as Panel access's requests. And `find`, `session_read` and `find_open` (option 01 of `sessions-cant-search-sessions`, ADR 0031's amendment of 2026-10-20): searching the sessions, **History** and **Bookmark**s as the launcher's search does, reading a session's prompts and Claude's text (never tool output), and opening what they find as Return does, which sends what they return to Anthropic with the session.
_Avoid_: Screen access (any app's window, through Accessibility), API, automation (that is the **Automation**)
