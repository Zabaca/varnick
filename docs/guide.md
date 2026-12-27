# Guide

What each part of Varnick needs, does and starts as. The words it uses (Session, Pane, Peer, Host and the rest)
are defined in [`CONTEXT.md`](../CONTEXT.md). What leaves your Mac, feature by feature, and what each
setting lets others do, is in [privacy and security](privacy-and-security.md).

## Requirements

- An Apple Silicon Mac running macOS 14 or later. Listening (below) needs macOS 26.
- The [Claude Code](https://claude.com/claude-code) CLI, on the PATH of the account's login shell: Claude
  panes run `claude` through that shell, so the shell's startup files have to find it. That shell is the
  account's own only when it is zsh, bash or sh; for any other, such as fish, panes use `/bin/zsh`, so
  `claude` has to be on zsh's PATH too.
- Chrome, if you want its history and bookmarks searched. No other browser is read.
- [Bun](https://bun.sh), only for the Phone page and for app panes ([custom apps](#custom-apps)). App panes run in zsh, so
  `bun` must be on zsh's PATH. The Phone page looks for it at `~/.bun/bin/bun`, `/opt/homebrew/bin/bun`
  and `/usr/local/bin/bun`.
- [Tailscale](https://tailscale.com), for peers and for the Phone page. Varnick looks for its command
  line in the Tailscale app, `/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`.

## Install and update

Download `Varnick.dmg` from [the latest release](https://github.com/Zabaca/varnick/releases/latest) (the
link `https://github.com/Zabaca/varnick/releases/latest/download/Varnick.dmg` always reaches the newest
one). The app and the disk image are signed and notarized: Apple checked them for malicious software and none was detected. A download still
gets macOS's own first-open question, once, the first time you open it: "Varnick" is an app downloaded from the Internet, are you sure you want to
open it? Choose **Open**. Each release also carries `Varnick.zip`, the same app zipped.

1. Open the disk image and drag Varnick onto Applications in its window, then open it from Applications.
   Opened straight from the disk image or from Downloads, Varnick offers **Move to Applications**: it moves
   itself there, opens the moved copy and ejects the image, so peers and the Phone page never point at a
   path that is gone at the next launch. If it can't (Applications isn't writable, or a Varnick is running),
   it says why and quits. Varnick shows itself each time it starts (the launcher, when no window is open), so while it is up its key (⌃Space unless you
   changed it in Settings › Shortcuts) hides it, and the next press shows it again.
2. macOS asks for permissions when a feature first needs one, not at the first launch. Listening asks for
   the microphone and system audio; Point at the screen and Screen access ask for Accessibility and Screen
   Recording (Settings shows each and has a button to grant it). Screen Recording takes effect after a
   restart, which Settings offers. The first time Varnick reaches something on your local network (pairing a Mac, or a
   page in a Browser pane at a local address), macOS asks whether Varnick may find devices on local networks,
   with a sentence of Varnick's saying why. With no paired Macs and no Browser pane restored at a local address, Varnick makes no such request at launch, so nothing asks then.
3. Settings › **Open at login** (off until you turn it on) starts Varnick with your Mac through Login Items.
   Remove it there or in System Settings.
4. The app writes its log to `~/Library/Logs/Varnick.log` (past 10 MB it becomes `Varnick.1.log`, and three older
   files are kept), and keeps its state in
   `~/Library/Application Support/Varnick`. One Varnick runs per account: a second one says where the
   first runs from and quits.

**Reporting a problem.** **Report a Problem…** in the menu bar icon's menu opens a new GitHub issue for Varnick in your browser with the Varnick version, macOS version and Mac model filled in; you write the rest and submit it on GitHub. If Varnick crashed, the next launch asks once whether to open an issue with a summary of macOS's crash report, shows you all of it first, and opens nothing unless you press Open Issue. Settings › **Offer to report a crash** turns that question off. Varnick sends nothing itself; [Reporting a problem or a crash](privacy-and-security.md#reporting-a-problem-or-a-crash) says what the summary holds and leaves out.

**Updating.** The app updates itself. Once a day it asks GitHub whether a newer build is out; at the second launch it asks
whether it may. Choose **Check for Updates…** in the menu bar menu to ask now, and **Settings › Updates** to turn the daily
check off. When the daily check finds a newer build, Varnick does not put a window in front of your work, in another app or in Varnick: the menu bar icon gets a small blue dot and the
menu's top line reads "Update available: 2026.12.3…", which opens Sparkle's offer (put it off with Remind Me Later and the dot returns at the next daily check). **Check for Updates…** shows Sparkle's window at once. Choosing Install and Relaunch then asks Varnick's own
question, the one Restart Varnick asks. Your sessions keep running through the update, and the question says how many panes reconnect: **Restart Varnick** installs it and opens the new
build; **Not now** leaves Varnick running, and the update installs the next time you quit Varnick (the [Quit card](#sessions-outlive-varnick) says so), which then opens again with the new build (Check for
Updates brings the offer back). Because the question can appear while you type, ↩ and esc both answer **Not now**; Restart takes a click. If you were in a window, it stays up with the keyboard back in your pane, and the ↩ that answered is not typed into it.
A logout, restart or shutdown may not install a waiting update: Varnick can come back as the old build afterwards (if it opens at all; see **Open at login**), and the next
check offers the update again. While an update is waiting (after Not now), the menu's top line reads "Restart to update…", and it and the menu's Restart Varnick are the same question. Settings › Peers says
"Installed app: it updates itself; choose Check for Updates in the menu bar menu" for a Mac that runs the app. What the
check sends is in [privacy and security](privacy-and-security.md#updates-from-github). A copy built from a checkout never
checks: it updates as [`building.md`](building.md) says.

To build it yourself instead, see [`building.md`](building.md).

## Defaults for a new install

- **Skip permissions is off.** Claude sessions start with Claude's permission checks on. The setting
  (Settings › Skip permissions) starts them with `--dangerously-skip-permissions` instead: Claude then
  runs tools without asking. See [privacy and security](privacy-and-security.md#skip-permissions).
  Claude Code still asks before an `rm` it can't resolve or that could hit your home folder or the project's root;
  **Skip the delete prompt too**, off until you turn it on, removes that last prompt for sessions that start skipping permissions,
  an automation set to Skip included, so `rm -rf ~` can then run unasked.
- **Panes and sessions get your Mac's ssh agent,** as a Terminal window's shell does, so a session can use the keys it holds for any command it is allowed to run (a `git push` over
  ssh, for example). The voice session always runs commands without asking, and so does an automation run that follows Skip permissions while it is on, or is set to Skip, so those use the keys without asking. It stays on this Mac. See
  [privacy and security](privacy-and-security.md#panes-and-sessions-get-the-macs-ssh-agent).
- **The relevance filter is off** unless a TypeSafe key is present, in the Keychain, in the environment
  as `TYPESAFE_API_KEY`, or in `.env`. See [privacy and security](privacy-and-security.md#typesafe) for what turning it on sends.
- **A session with no `#project` starts in Home,** a folder of Varnick's own, `~/Library/Application Support/Varnick/Home`, made the
  first time it is needed. It is not your home folder, and there is no setting for it. A session started from nowhere in particular
  doesn't land in a repo. Varnick also marks Home trusted in Claude Code, so Claude doesn't stop to ask
  ([privacy and security](privacy-and-security.md#home-is-marked-trusted-in-claude-code)). Resumed sessions keep their own folder.
- **Tabs that don't fit** is Shrink (below).
- **Sessions outlive Varnick** (below), with no setting. Listening, Point at the screen, Screen access and the
  Phone page are off; Automations are always on (below).
- **`make install` leaves a skill link it didn't make alone** (see [`building.md`](building.md)).

A Mac that ran an earlier Varnick keeps what it stored. One that has Varnick's sessions file but never
stored a Skip permissions choice keeps Skip permissions on (it is stored as on at the first launch of this
version); turn it off in Settings. The Outline (your bullets, Experimental until 2026-12-08) is gone, and a Mac
that kept one still has its `outline.json` in `~/Library/Application Support/Varnick` (with `outline.previous.json`
and any `outline.unreadable-…json` beside it): Varnick no longer reads it, so delete it if you don't want it.

## Sessions outlive Varnick

Every Claude, terminal and app pane runs its process in [zmx](https://github.com/neurosnap/zmx), which keeps it
alive without Varnick. Restarting Varnick, updating it, or a crash leaves every session running, and each pane
reconnects, with its screen, when you next open it. None of them asks about ending a session.

If Varnick cannot read a saved tab at launch (a damaged or newer file), it opens the rest and leaves that one out, keeping a copy of the file first, `sessions.partial-<date>-<time>.json` beside it in
`~/Library/Application Support/Varnick/`, and says so. A file it cannot read at all opens no tabs, and its copy is `sessions.unreadable-<date>-<time>.json`. The sessions of a tab left out still run in zmx until the next launch, which ends them. Delete a copy by hand when you no longer need it.

If Varnick's search database is damaged, Varnick keeps it as `varnick.unreadable-<date>-<time>.sqlite` in the same folder, starts a new one and says so. Search fills again from Chrome's history and your transcripts; pages Chrome no longer keeps are only in the kept file.

**Quit asks, while sessions run.** The menu bar menu's Quit brings up a card that lists what is running on this
Mac: each pane by its name, an automation's run by the automation's name, and the voice session. Sessions on a
paired machine aren't listed, since quitting here doesn't touch them, and neither is the Phone page's server, which
only its own switch in Settings › Peers stops.

- **Keep Running** (↩) quits Varnick and ends nothing. Kept sessions go on working, on your Claude plan, with no
  window, and reconnect when you open Varnick again. A paired Mac or the Phone page can still reach them meanwhile.
- **End Sessions** ends every one of them, then quits. It takes a click, never a key. Your tabs come back at the
  next open as after a restart of the Mac (below).
- **Cancel** (esc, or a click in another app) leaves Varnick and every session as they were.

With nothing running, Quit quits at once.

**A restart or a shutdown of the Mac ends them.** No card holds it up. Your tabs come back when Varnick next opens: a Claude pane
resumes its conversation (`claude --resume`) when you open it, but work in flight is lost; a terminal starts a fresh shell;
an app starts its server again.

**Logging out does not end them.** Varnick quits with no card, and the sessions go on running while you are logged out,
still working on your Claude plan; each pane reconnects when you log in and open Varnick again. To stop them before you
log out, quit Varnick first and choose End Sessions. (Seen on macOS 26; Varnick itself ends nothing at a logout on any version.)

**Ending a Claude pane ends what it started.** When you close a Claude pane or an app's pane, mark its tab Done, restart it or
choose End Sessions, Varnick ends the pane's program and then every process still running under it: the commands a Claude
session started, their dev servers and watchers, an app's server. Each is asked to end and, if it is still there a second later,
killed. An app or a server a session started as its own child ends with it too. To keep something running past its pane, have
it started in a zmx or tmux session of its own, or start it in a terminal pane or outside Varnick. `nohup` keeps a
command too, with one exception: Node undoes it, so a Node server is kept only while the command that said `nohup` is
still waiting on it (`nohup npm run dev` as a background command), not one inside a script file or put in the background
with `&`.

**What an ended Claude pane left running ends too.** Some things leave a pane before it ends: a command a session put in
the background with `&`, a daemon a tool started for itself, whatever a `claude` that exited or crashed by itself left
behind. Varnick ends those as well, without asking, each time a pane ends and each time it starts (not on a start where
it could not read its saved tabs), once the pane they came from is gone; the first start after an update ends whatever
earlier panes left. It keeps what is in a zmx, tmux or screen
session, what `nohup` kept, and an app with a Dock icon together with what started it and what it started. It does not
know a helper other work still relies on from a forgotten server: a key agent, a tunnel or a local
virtual machine that a Claude session's command first started ends when that pane has ended. Start those from a
terminal pane or outside Varnick. On a Mac it cannot see a leftover that runs one of macOS's own programs (a system shell
script, the system's Python), which stays. A terminal pane follows the terminal's own rules, as before: closing it hangs up
its jobs, and what you kept with `nohup` or `disown` stays.

**A closed lid pauses them.** A MacBook sleeps when its lid closes, and its sessions wait until it opens. Work that
must go on with the lid closed runs on a paired machine that stays on, another Mac or a headless Linux host, and
you watch it or take it over from the laptop: see [Peers](#peers).

Varnick only ever uses the zmx next to its own binary, which the app carries. A checkout built without `make` has
none: its panes then end whenever Varnick does, and Settings › Claude says so.

The menu bar menu's **Restart Varnick** (just above Quit) asks first and says how many panes reconnect; it lists a pane as ending only when zmx is missing.
In the installed app it opens a new copy of the app and quits this one; the new copy waits for this one to let go.
From a checkout it restarts without building, with `scripts/restart.sh`, so the macOS permission grants a build
would void stay. It starts Varnick through launchd, so Varnick holds its own permissions and not those of the terminal
it was restarted from. If a build has run since Varnick started, the restart starts that build; if it is signed ad hoc,
macOS asks for the permissions again, and the question says so. The item is hidden when the checkout's `scripts/restart.sh` or the
database can't be found from where Varnick runs, and a restart waits while a build is running.

## Notices

Varnick tells you when a Claude session needs a look. When
a session's turn ends, stops on a permission dialog, a question, a plan to approve or an MCP request, or stops on an API
error (a rate limit, say), the menu bar icon gets a dot (orange for a dialog or an error), a system sound plays (softer for
a finished turn) and the menu lists the session at the top, newest first, with its Mac when it runs on another one and what
happened. Choosing it shows that pane in its window.

- **Banners.** In the installed Varnick app (not a copy run from a checkout), the same notice is also a macOS banner, grouped by session in
  Notification Center. It names the session (and its Mac, when it is another) and says what the menu says, and nothing from the conversation. Clicking
  it brings that session's pane up. macOS asks for permission at the first one, never at launch; Focus modes and System Settings › Notifications decide
  whether it shows. Settings › **Notifications** › **Show banners** turns it off, and shows what macOS answered. A banner goes when its notice does.

- **Not for what you are looking at.** Nothing is raised for the pane on screen when its window has the keyboard, nor
  for any pane while the session board shows. A notice is cleared when its pane comes on screen or closes, or when the
  session's turn moves on (you answered a dialog, or sent a prompt). A pane has one notice at most.
- **Done means done.** A turn that leaves background agents, teammates, workflows or shells running stays quiet until they
  have all ended. Stopping Claude yourself with Esc gives no notice.
- **One Mac.** A session raises its notice on the Mac that is in control of it. A pane that shows a card (another Mac or the
  phone is in control, or its host doesn't answer) is silent. A session on a paired Mac is read every 5 seconds, so Done can
  come up to 5 seconds late. Sessions already waiting when Varnick starts, or when a Mac comes back, raise nothing, and
  notices are not kept across a restart.
- **Switches.** Settings › **Notifications** › **Notify me when a session…** has one for each of needs me, is done, stops on an
  error and sends me a message, all on by default. The section links to Settings › Peers, where each device that gets
  these on its phone page is listed. An automation's run nobody has opened raises no Done unless its automation's **Tell me when a run is
  done** is on (see Automations).
- **A session can tell you something itself.** Every Claude pane has a `notify` tool (a title and an optional body), and
  Claude Code's own push notification, where you have it on, counts too. Ask a session "notify me when the tests pass" and
  it raises a notice of its own: the orange dot, the louder sound and the menu line showing the message's title. A turn
  that ends right after a message adds no second notice, a session alerts at most once a minute, and the message clears
  at your next prompt or a `/clear`. A pane started before this build has `notify` after its next start. On the phone the
  message comes after 2 seconds, with the message as the notification on the tailnet and only "a session sent you a
  message" off it. While a host has a phone subscribed, Varnick tells Claude Code not to send its own mobile push, so the
  phone is not buzzed twice.
- **A session that stopped on an error** shows "API error" on its board card, in Stopped. A paired Mac on an older build
  shows "Turn not known" for it, and a headless host raises Done for it until its relay is reinstalled.

## Tabs that don't fit

The tabs sit in a strip across the top of a tab. Settings › Claude › **Tabs that don't fit** says what it does when
more tabs are open than fit:

- **Shrink** (the default) narrows the tabs together, widest first, down to 140 points, then puts the ones that still don't fit behind a
  **+N** chip at the end of the strip.
- **Fixed width** makes every tab 180 points, whatever its title, then **+N**.
- **Wrap** lets the tabs flow onto up to three rows, then **+N**. The tab loses the height of the extra rows.

The strip always shows the tab you are in, and ⌘⇧[ and ⌘⇧] bring the tab they switch to into view. **+N** chip opens a list of the
hidden tabs as the search lists them, with a line between those before the shown ones and those after; click or ↩ shows one, ↑ and ↓
move, esc closes. The chip turns orange while a hidden tab has a session waiting on you (a permission, a question, a plan to approve
or an MCP request), and that tab's row carries the same orange mark, as a row in the search does. Dragging reorders the tabs shown.

## Maximizing a pane

In a tab with two or more panes, **⌘⇧↩** makes the focused pane fill the whole pane area, and the same key brings the split back exactly as it
was. The file tree and the tab strip stay where they are. The other panes keep running: a Claude session, a terminal
or a page is not ended, restarted or reloaded, and a terminal keeps its size. A chip in the tab's header says how many panes are hidden;
click it to restore. Moving focus to another pane (⌘⇧H, ⌘⇧J, ⌘⇧K, ⌘⇧L, or a notice or a session showing it), splitting, swapping or
closing the maximized pane restores the split first, and so does a session opening a pane in the tab. A tab with one pane passes the key on to the pane.
It is only how the tab looks: it works in a tab another Mac or the phone controls, and it is not kept across a restart or sent to another device.
Rebind the key in Settings › Shortcuts (⌘↩ is left alone because pages use it to submit). A session's `panel` call says which pane is
maximized and which are hidden.

## Windows

Every tab is in a window, and a window can be on any display. No window is the main one: the windows of a **Space** (Varnick's own, not one of macOS's desktops in Mission Control) are alike, and the launcher, the board, Settings and the cards come up over whichever has the keyboard. A second or third display holds windows of its own. Someone with one display has one window and never needs more.

- **The Space floats and moves together.** Every window of the Space floats above other apps' windows, and the show/hide shortcut shows and hides all of them. The launcher, the board, Settings and the cards are one level above the windows, so a window never buries them. There is no pin: clicking into another app hides nothing. Only the show/hide shortcut, esc on the launcher when the Space has no window, a result opened in the browser or a card answered with Varnick not yours hides the Space.
- **A Space with no window shows the launcher.** Over the main display, with the launcher's one quiet line on a first launch ("⌃Space shows and hides Varnick from any app. The Varnick icon in the menu bar opens it too."). On a first launch it also shows a welcome card: what Varnick is in two lines, and four buttons that open a Claude pane, split it, show the session board and open Settings › Apps, where Scratch is turned on. **Got it** ends the card for good (a button only puts it away until the next launch), and **Welcome to Varnick** in the menu bar icon's menu brings it back. An install that already ran an earlier Varnick never sees it unasked, and the card itself sends nothing anywhere. Starting a session from it opens a window for it on the main display. Esc, or anything else that closes it, hides Varnick, and the show shortcut or the menu bar icon brings it back. **⌘N** and **⌘⇧N** do the same with no window open.
- **Where a tab goes when you didn't say.** A tab a session opens with `tab_open` joins the window of the session that opened it. One a paired Mac starts here, or one you reopen, lands in the window with the keyboard, else the Space's first window, else a new window on the main display (made without bringing it in front of the app you are in). An automation's run has no window until you open it.
- **A tab in a window.** Drag a tab out of its strip and let go away from every strip: it gets a window of its own where you let go, on that display. Let go over another window's strip and it moves there. **⌘⌥N** (Move tab to a window) opens a list instead: a new window on each display, or another window. A window comes back on its display after a restart, and one whose display is unplugged waits on the main display until it returns. Nothing ends when a tab moves: its terminals and pages keep running.
- **A pane in another tab.** **⌘⌥⇧N** (Move pane) opens a list over the focused pane: every other tab of the machine the pane runs on (this Mac, or the paired Mac whose tab it is; the window you are in first, each with its window and pane count), a new tab in each window and a new window on each display. ↩ puts the pane beside the chosen tab's focused pane, ⇧↩ below it, and a number picks a row. The pane carries on as it was: a Claude turn, a shell's command, a page, a file. If it was the last pane of its tab, that tab closes (nothing ends, so it goes into no Recent) and its past conversations join the tab the pane went to. A tab another machine controls is listed with the reason and can't be chosen. A pane of a paired Mac's tab moves on that Mac, which makes the move (so it shows on every device; this Mac must have taken over the tab, and the tab it joins); it never joins a tab of another machine, and says so; ask a Mac that runs an older Varnick and it says to update it from Settings › Peers, with nothing moved. A tab of one pane moves whole, as Move tab does. Rebind it in Settings › Shortcuts (Splits).
- **Dragging a pane into another tab.** Every pane has a grip at its top centre, a tab's only pane included: drag it and the pane follows the pointer into any window of the Space you are on. Over another window's panes you get that tab's drop zones, drawn there as within a tab: an edge puts the pane beside that pane at half each, the centre swaps the two panes (each goes to the other's tab, and neither tab closes), and a band along a side of the tab puts it along that whole side. Over a tab in a strip, which is outlined, the pane joins it beside its focused pane. Between or after the tabs of a strip, a bar shows where the pane becomes a tab of its own (a tab of one pane is reordered there instead, and the gaps beside it show nothing), and let go over no window it gets a window of its own where you let go. A small label by the pointer says what letting go would do, and why a target refuses (a tab another machine controls, or a tab of another machine than the pane runs on). A pane of a paired Mac's tab is dragged the same way into that Mac's other tabs, or onto a strip or the desktop to become a tab of its own here: the Mac moves it, and it shows here once it has answered. Esc cancels, and so does letting go over the pane itself, a window's header or file tree, or where nothing is highlighted. The pane carries on as it was and the tab it left closes if it was the last, exactly as with Move pane. Switching Space cancels the drag, so it reaches only the windows you can see.
- **⌘⇧N** opens a new, empty window on a display other than the one you are on (the same display when you have one), filling it, with the launcher over it: what you start or open lands there. Esc, or any other way of closing the launcher without starting something, closes the window again, and the keyboard goes back where you were. An empty window is never saved.
- **Each window has its own strip.** ⌘⇧[ and ⌘⇧] step through the tabs of the window you are in, and **⌘1** to **⌘8** show its 1st to 8th tab, as the strip draws them (hidden behind the +N chip or not). **⌘9** shows its last tab, whatever the count, as browsers do. A number with no tab in that window does nothing and goes on to the pane. Every tab key acts on that window's tab. The search, the board, Recent and the Phone page still cover every tab, and showing a tab from any of them brings its window forward.
- **The launcher and the board are overlays.** ⌘N (or a strip's +) brings the search up in a window of its own over the window you pressed it in, so nothing is hidden; with no window open it comes up over the main display. ⌘⇧N always uses the overlay. ⌘⇧B brings the session board up the same way, centred on the window; drag its edges or corners to make it larger (never smaller than its original size, never larger than the display), and the columns and cards use the room. It opens at the size you left it, across restarts. (There used to be a panel with a search and a board of its own; there is no such window now, and the tabs an older version left in it are moved together into a window of their own the first time this one starts.) A tab you start from the launcher opens in that window; a tab you open from the board comes forward where it lives. Esc, ⌘⇧B again, a click on a window beneath or a tab opened closes it; ⌘N over the board swaps it for the launcher and back.
- **Settings, Resources and the cards are overlays too.** ⌘, and ⌘⇧M open Settings and Resources over the window you pressed them in, in the same window the search and the board use; the key again, esc or (in Settings) ⌘W closes them, and a click on a window beneath does too (Settings used to stay in the panel). Recording a shortcut, typing in a field and scrolling work in it as they did there. The Restart Varnick card, the update's question and the Quit card come up over the window that has the keyboard (over the main display when Varnick is hidden, you are in another app or no window is open), in front of every app, and are not closed by another window or a Space switch: the Space keys wait until you answer, and esc is Cancel. Hiding Varnick cancels them, and a click in another app cancels the Quit card. They take keys only while their own window has the keyboard, so a Restart card or update question left waiting does not swallow what you type in a tab window. Starting a session that ends at once from a window you are in puts the launcher back over that window with what you typed and why it ended.
- **Moving between windows.** **⌘`** and **⌘⇧`** go to the next and previous window of the Space (in the order they were made). ⌘⇧H, ⌘⇧J, ⌘⇧K and ⌘⇧L move to the pane that way and, with none further, into the nearest window that lies wholly past that edge, on the pane at its facing edge nearest the one you left. A window with no tab counts as one pane, going out and coming in.
- **The window with the keyboard is marked.** Its edge is drawn in the accent colour, its selected tab is tinted and bold, and the other windows are quiet; ⌘` and the crossing keys flash a wider band along the new window's edge (none with Reduce Motion). Clicking into another app takes the keyboard from the Space, so every window is drawn quiet then.
- **Closing a window ends nothing:** its tabs go to the previous window of its Space. The last window of a Space closes only when it holds no tab: with tabs it says so under the tab, and you move or end them first. The button at the right of its header does it, and so does **⌘W** (End session) in a window with no tab, which shows "No tabs in this window" and how to fill it. Settings › Shortcuts also has Close tab window, unbound, which closes the key window whatever it shows.

New window, Move tab to a window, Close tab window and Next and Previous window can be rebound in Settings › Shortcuts (Tabs).
The nine Go to tab keys (⌘1 to ⌘9) are rebindable there too. They are taken from the pane whenever the window has the tab they name, so a page or program that used ⌘1 to ⌘9 itself (a web app's own tab or workspace switch) no longer gets them; rebind them to give them back. Over the launcher, the board or Settings they do nothing, as ⌘⇧[ and ⌘⇧] do.

### Spaces

A **Space** is a named set of windows, with their tabs, shown together. You can have several, each window is in exactly one, and one is on screen at a time. Switching hides one Space's windows and shows another's; nothing ends, so the sessions in a Space you are not looking at keep running and still tell you when they need you. Varnick has no window that shows over every Space. A Space with no window goes by itself (below); the only Space, with no window, shows the launcher.

- **Switch** with **⌃⌥1** to **⌃⌥9** (the Spaces in the order you made them) from anywhere, with the menu bar icon's menu (the current Space is checked; **New Space** makes one), or with **:** in the launcher. The keys work once you have two Spaces (with one they stay with the apps that have them), each only while its Space exists. Pressed while Varnick is hidden, it shows Varnick on that Space; on the Space you are on, it brings its windows forward. The keyboard goes back to the window you last used there, else its first window, else the launcher.
- **⌘[ and ⌘]** go to the Space before and after the one you are on, in the order you made them, and wrap round (the first Space's ⌘[ goes to the last). They work in a Varnick window or over it (the launcher, the board's Runs tab, Settings; on the board's Sessions tab they step its Space list instead, below), not from other apps, and only while you have two or more Spaces: with one they go on to the pane as before. Pages and apps that use ⌘[ and ⌘] themselves (an editor's indent and outdent, a page's back) stop getting them once there is a second Space; rebind Previous Space and Next Space in Settings › Shortcuts (Spaces) to give them back. They switch exactly as the ⌃⌥ digits do, so a Restart or Quit question waiting on screen makes them do nothing.
- **Type `:` in the launcher** to list the Spaces, with how many windows and tabs each holds and on which displays. What follows narrows them (the exact name first, then names that start with it, then names that contain it), and a last row, **New Space ‘text’**, makes one with that name (at most 20 characters, not another's ignoring case). ↩ switches to the selected Space (on the current one it only closes the launcher) or makes the new one, ⇥ completes the name, and esc clears the `:` and a second esc closes. A prompt that is a colon and a short name (`:wip`) needs a space first; anything longer, on more than one line or starting with punctuation (`::before`, `:)`) is a prompt as it stands.
- **Rename and move from the `:` list.** The line under the list names the keys of the selected row. **⌃R** turns its name into a field (↩ saves, esc cancels; an empty name or another Space's is refused with a line). **⇧↩** moves the window you asked the launcher from, with all its tabs, into that Space and takes you there; not with no window open, not a window ⌘⇧N just made with no tab in it, and not into the Space it is in. A refused key says why on that line. There is no key to delete a Space (⌘⌫ in the list edits the text, as in any field): a Space goes by itself, below. With one Space left the ⌃⌥ digit keys are given back to the apps that have them. A name must be one line that does not start with punctuation or a symbol, or the list could not find it; a Space saved with another name stays in the full list and switches, but typing its name finds nothing. These keys are a first guess, not yet settled.
- **The session board filters by Space.** With two or more Spaces the board's Sessions tab has a list down its left: **All**, each Space with its ⌃⌥ digit and how many cards (tabs) it holds (a dot marks the one you are on), and **No Space**. Click a row, or press **⌘[** and **⌘]** to step up and down the list (they wrap, and on this tab they do not switch Space), and the three columns and their counts show only those cards. A card is in the Space of the window its tab sits in, a tab of another Mac open here included; a card with no tab in a window here (a paired Mac's tab that none here shows, a finished or closed one, an automation's run nobody opened) is under **No Space**. Under All each card shows a chip with its Space's name beside its project; with one Space chosen it does not. The board opens on the Space you are on every time, and a Space deleted while it is up drops the filter back to All. The arrows still move between cards; opening a card does what it did, switching Space if its window is in another. With one Space the board is as it always was, and the Runs tab has no list.
- **The session board has a quick view.** Click a card on the Sessions tab (or move to it with the arrows and press **space**) and a popup opens over the middle of the board, which is dimmed behind it, showing that session's screen without opening it: its title, project and Space, its state, then the terminal's text as it is now, plain and read only, refreshed every second. Lines keep their width, so the popup scrolls sideways from the left; it follows the newest line at the bottom until you scroll up, and stays where you put it until you scroll back down or move to another card. You cannot type into it. A click selects the card at once and shows the view a moment later (at most half a second), once it is clear you are not double-clicking: a double click opens the session as before, and space shows the view at once. Click anywhere on the dimmed board below the header (the click does nothing else, except as the second click of a slow double click on a card, in the same place within the system's double-click interval, which opens the session), press space or esc, or use the × in its header to close it (the second esc closes the board); with it open the arrows move to the next card and the view follows, and ↩ opens the session. The popup is inset about 12% of the board's width from each side and sits just below the header, so nothing moves when it opens; on the board's smallest size it is 600 pt wide, with smaller insets. The header is the exception to the dim: its buttons and its drag work, and a click there leaves the view open. Everything below it is dimmed and clicks close the view, so a click on a Space row closes it and does not change the filter; with the view up only ⌘[ and ⌘] change the Space filter. D or R on a working session closes the view to ask its question on the card, where you can see it. A session that is running but whose tab has not been shown since Varnick restarted shows its screen all the same: Varnick reads it from the running session without opening the tab or taking the session from anything else (it says "Reading…" for a moment, reads again every few seconds while the view stays on the card, and says so in one line if the screen cannot be read). A card with no screen here (Completed, ended, a paired Mac's tab that none here shows, a session that has ended and resumes when its tab is opened) says so in one line, and a card another Mac controls shows the screen Varnick holds of it, when it holds one; a tab with several Claude sessions shows its most urgent one and names it. The view works under any Space filter and is closed each time the board opens. Varnick does not log, save or send the text, but it is drawn as ordinary text in Varnick's window, so what reads that window (a spoken screen request, VoiceOver, a screen capture) can read it, as it can any terminal on screen.
- **A window's strip says its Space.** With two or more Spaces, at the right end of a tab window's strip, after the `#project` and `@agent` badges, a `:name` badge names the Space the window is in, in the colour of the board's Space chip. It is a label only, with no click or menu. A name longer than 120 points is cut with an ellipsis. The badge takes room as the other badges do, so a second Space can make a tab narrower, wrap onto another row or move into the +N chip. It follows the window at once: moved to another Space (⇧↩), the Space renamed (⌃R), or the Space gone. With one Space the strip is as it was, and the launcher and its overlays have no strip.
- **A new Space opens with one blank window** filling the display of the window you asked from, with the keyboard.
- **A Space with no window goes away by itself,** unless it is the only Space. Close its last window (an empty one: a window with tabs still refuses), move that window to another Space with ⇧↩ in the `:` list, or switch away from a Space that has none (making a new Space from the only Space when it has no window), and the Space is deleted. If you were on it, you are taken to the Space before it, else the next, as when you switch, and the keyboard goes where a switch puts it. A Space saved with no window is gone when Varnick starts. The only Space stays, and with no window shows the launcher. No tab is lost: a Space goes only once no window of it is left, and the last window of a Space cannot close while it holds a tab.
- **A tab on another Space** shown from search, the board, Recent or a notice switches to its Space first and comes forward there. **⌘⌥N** lists the other Spaces' windows last ("Space ‹name› · Window on ‹display›"); choosing one moves the tab and takes you with it. Dragging a tab reaches only the Space you are on, and Move pane (⌘⌥⇧N) offers only its tabs and windows. ⌘` and ⌘⇧` and ⌘⇧H/J/K/L move between the Space's windows.
- **Closing a window** sends its tabs to the previous window of its Space (the next if it was the first), and the last window of a Space closes only when it holds no tab, which deletes the Space (above) unless it is the only one.
- The Space keys, ⌘[ and ⌘] included, are rebindable in Settings › Shortcuts (Spaces). A Claude session can see which Space is showing and refuses to show a tab on another; it never switches Space, and its `keys` call refuses ⌘[ and ⌘] (as bound) while there are two or more Spaces.

## Peers

Varnick on one Mac can pair with Varnick on another Mac, and with a headless host, over SSH with your own
keys. A session runs on one host and stays there; another Mac shows its live screen and can take over.
Add a peer in Settings › Peers (Find Macs searches your tailnet, or add by address as `<user>@<host>`).
The peer list and your SSH keys are the boundary, and pairing copies your history and Claude prompts to the
other Mac: see [privacy and security](privacy-and-security.md#peers-over-ssh).

Settings › Peers also shows each Mac's build and can upgrade it from `origin/main`, which fetches and builds the
checkout (see [privacy and security](privacy-and-security.md#upgrades-from-originmain)). Only a Mac that runs a checkout can be upgraded this way; an
installed app updates itself. A Mac on the app speaks the protocol of the build it
was made from, so when `main` has moved on, the two kinds of Mac may only be able to exchange hellos until the
app is updated.

A headless Linux host runs Varnick's relay alone, installed from a checkout: see
[`building.md`](building.md#the-linux-relay).

## The Phone page

A web page each host can serve to your own devices, such as a phone: the host's sessions under their tabs, Recent (its closed tabs), a new
session and a terminal, typed into with the phone's own keyboard plus one row of the keys it lacks (Esc, Tab,
the arrows, a sticky Ctrl and Enter). It is off by default (Settings › Serve the phone page; on Linux,
`--page`). It needs Bun and Tailscale. It is published with `tailscale serve` on HTTPS port 8444, to your tailnet
only, and each device you list on a host is identified by Tailscale. [Privacy and security](privacy-and-security.md#the-phone-page) explains what
that does and does not protect, including a mode in which any program on the Mac can reach it.

**Pages you are signed in to.** When another Mac or the phone shows a tab of this Mac, a web pane at an outside address
shows this Mac's own page, live: the same sign-ins, the same half-filled form, whatever a session is doing in it. Click,
scroll, type, use its address bar, pick from its menus, copy, paste and upload as you would at the Mac. **Use my own
copy** in the pane's bar loads the page on the machine you are at instead, and switches back (on the phone it opens in
the browser). Pages on `localhost` and custom apps are carried as before, by their address. It needs the Phone page on
here, and nothing to set up. Date and colour pickers and autofill lists open at the host only, a download saves there,
and a site's own Copy button fills the host's clipboard.

On the phone the page installs as an app, one for each host, named for it and opening full screen without the browser's bars. In Chrome
on Android the foot of the home page offers an Install button (or use Chrome's menu); in Safari on an iPhone, use Share › Add to Home
Screen. If the phone can't reach the host (Tailscale is off on it, or the host is asleep), the app says so instead of showing the
browser's error page; Try again loads the page once the host answers. The app keeps nothing of your sessions on the phone.

A session's screen draws itself again by itself when the phone rotates, the window is resized (split screen, a fold) or you come back to the app. If it
is still blank or half drawn, **Redraw**, in the menu (☰) beside End in the session's header, throws the screen away, fits it to the phone and has the host send it again (a
terminal you control attaches again; a screen you are watching opens again). It types nothing and changes nothing about who controls the session.

A tab shows one pane at a time, with a switcher between its panes. While the phone is in control of the tab, the switcher ends in **+** (Add pane), also on a
tab of one pane: it adds a Claude session (with an agent of the shown pane's folder and a prompt, both optional), a terminal, a custom app, a page or a file beside the
pane you are looking at, and switches to it. **App** lists the custom apps of the shown pane's folder, Scratch among them; **Page** takes an address
(`localhost:3000` or `example.com`); **File** browses the shown pane's folder one level at a time, and Up stops at that folder. On the host the new pane
sits beside that pane (a file goes where the file tree puts it). A page at an outside address shows the host's own page (above), or, where the host can't share it,
a note with an Open button; a page at the host's own address and an app are framed. On a headless host Add pane offers Claude and Terminal only. On a tab you left on the Mac there is
no +: Take over first, which detaches the Mac. Beside + a **×** closes the pane you are looking at (after you confirm), in a tab of more than one pane; to close the only pane, End the tab. The host decides whether the pane was the tab's last, as when you close it on the Mac.

**Done**, in the same menu, finishes the whole tab from the phone: it asks first, and then the host closes every pane of the tab (terminals and pages included, the Claude sessions
stop) and puts it in Completed and Recent, as Done at the Mac would. It works on any tab with a Claude pane, whether the phone is in control of it and whoever started it. If the
host can't be reached, a box says so and the tab stays as it was. **Resume** in Recent, or ↩ on its Completed card at a Mac, brings it back. At a Mac, Done on a tab that runs on another Mac
or the headless host works the same way: the host closes it, instead of handing it back still running, and if the host can't be reached nothing happens.

**Restart** sits in the same menu, over a Claude session, while the phone is in control of the tab (the same rule as +). It asks first, in the
page, then ends that session's Claude and starts it again in the same pane, picking the conversation up where it was, as the Mac's Restart does. The new Claude
reads the host's settings as they are now, Skip permissions for a session that follows the setting (one started with
its own choice keeps it). So Restart is how a session gets a setting you changed after it started. The header says Restarting…, then Reconnecting…, and the
screen comes back when the new Claude is up; a failure says why in a box. It works on a Mac and on a headless host, and every machine must run the same build.
A pane that was sent nothing, or has no transcript, starts fresh, with its first prompt if it never left its first conversation.

The page can also notify the phone. At the foot of the home page, Notifications has a switch (Turn on asks the phone's permission, from
that tap; on an iPhone it needs the page added to the Home Screen first). Each host is its own app and its own switch. With it on, the phone
gets a notification when a session of that host needs a permission, a question, a plan or an MCP input, finishes, stops on an API error
(with its kind) or sends a message of its own (Notices, above), each with a switch of its own (Needs me, Done, Errors, Messages), Send a test and Turn off. It comes when you are away from the Mac that
controls the session (CONTEXT.md, Presence, says how Varnick tells), after a short wait to be sure (10 seconds for Done, 2 for a session that needs you, stopped on an error or sent a message); at the Mac you get the Mac's own
notice and the phone stays quiet, nor does it buzz for a notice you have already seen at the Mac, and the phone has none for a session it has open. A session you
drive from the phone, or that runs on a headless host, always notifies it. With the phone on the tailnet the notification names the session;
off it, only the host. Tapping it opens that session. As on the Mac (Notices, above), a turn that leaves background agents or shells running gives
no Done until they have ended, so a shell forgotten in a session keeps its Done from the phone too. Every Mac and a headless host must run the same Varnick commit (protocol 28). Settings › Peers
says which of your devices get notifications from a Mac.

On a Mac's page, **Voice mode** (under New session) talks to that Mac's Voice session (the one Hey Varnick uses) by voice. It needs Hey Varnick turned on at the Mac, and it is off while Settings › Experimental › Answer with Varnick's own steps is on. Tap Start and allow the microphone; say a request and end it with "over" ("what time is it in Tokyo, over"). A pause never ends it, so you can stop to think: the page sends each stretch of speech to the Mac as you pause, shows the request so far as a dashed line while you are still saying it, and when you say "over" the Mac sends the whole of it, shows it as the Mac heard it, shows the state ("Working…", "Searching the web…") and plays the answer, which is also written out. "Over" alone, after you have said something, ends it too. A request that runs on without "over" is sent as it stands at the cap (ADR 0044 has it). It is the session Hey Varnick reaches, so you can follow up at the Mac within the 10 minutes. When the view opens, it shows the session's earlier exchanges above (what you asked, Hey Varnick's at the Mac included, and the answers), read from the Mac, for as long as that session can take your next request (not once it has ended or is waiting on a question); the phone keeps none of them. After you end Voice mode the session goes on until 10 minutes after its last turn, and the page's Open tabs lists it from its first request, marked "Voice session" and "Runs with permissions skipped": open it to watch what it did (Voice mode and Hey Varnick keep using it), or Take over to type into it, which makes it yours and ends its time as the Voice session. A question Claude asks shows "Claude needs your OK" with an Open button that opens the session's terminal on the phone (which ends Voice mode). Voice mode plays a quiet tone for as long as it runs: Chrome freezes a page that is hidden and silent, and does not freeze one that plays, so the conversation survives your going to another app. It also keeps the screen on while it is shown. A locked phone is untested. If the page is frozen anyway, it reconnects when it wakes and says so. If the microphone goes silent for 5 seconds (another app or the system muted it), Voice mode ends and says why. A headless host has no Voice mode. What is sent is in [privacy and security](privacy-and-security.md#voice-mode-on-the-phone). Every Mac, a headless host and each phone page must run the same Varnick commit.

On a Mac's page, **Automations** (under Voice mode) lists that Mac's automations: each one's name, cadence, folder, when it next runs, how its last run ended and, until you have seen it at the Mac, the mark a session or this phone left. Tap one to turn it on or off, **Run now**, **Edit** or **Delete** (which asks first, since it drops the run list). **New automation** opens the form: a name, the prompt, when it runs (the presets, at a time in the Mac's time zone), a folder (Home or one of the Mac's projects) with an optional agent, the permissions (Varnick's setting, Ask or Allowed tools only, with the allowed tool rules), the working limit and **Tell me when a run is done** (see Automations). The Mac checks everything as it checks a Claude session's call and says what is wrong; the phone never sets Skip permissions, and an automation the Mac has set to Skip can be switched and run from the phone but is edited at the Mac. What the phone changes shows on the Mac as a mark "by the phone" with the device's name. A run listed under Runs links to its automation. A headless host has no Automations button; its automations are edited in a Mac's Settings › Automations. What it sends is in [privacy and security](privacy-and-security.md#your-automations-on-the-phone-page).

## Listening

Listening transcribes your microphone and what the Mac plays, on this Mac, into a text file for the day
(`Varnick/transcripts/` under Application Support). It is off at each launch and needs macOS 26. macOS asks for
the microphone and system audio permissions the first time.

Settings › Listening › **Save audio** (off by default) also keeps the sound. Each run of Listening, which starts
again when the microphone or output device changes, writes two m4a files, the mic's and the Mac's audio:
`Varnick/recordings/<yyyy-MM-dd>/<HH-mm-ss>-mic.m4a` and `…-system.m4a` under Application Support, named by when
the run started. A run longer than 15 minutes goes on in new files named by their own start time, so a crash
loses at most the last 15 minutes. A source that delivered no audio leaves no file. The setting is read each time
Listening starts or restarts. The files stay on this Mac and Varnick never deletes them.

**Record Call** keeps a video of a call. Choose it in the menu bar's menu (under Listening's), type `!record` in the launcher or press its
shortcut (⌃⌥R by default, Settings › Shortcuts; it works in any app). It needs macOS 26, Screen Recording (Settings › Claude, under Screen access)
and the microphone, and says which of the first two is missing. macOS's own picker then asks what to record, a display, a window or an app; Cancel starts nothing. Only what
you pick is recorded, and only until you stop it. Listening starts too if it is off, and goes off again with the recording only if the recording
turned it on. macOS writes one file, `Varnick/recordings/<yyyy-MM-dd>/<HH-mm-ss>-screen.mp4` beside Saved audio's, named by when it started: the picked content
at up to 10 frames a second and 1,920 pixels on the long side with the cursor shown, and one sound track with the call's sound, the Mac's audio without
Varnick's own voice plus the microphone. The transcript gets a `[varnick]` line where it starts ("Recording the screen: 09-15-30-screen.mp4.") and one
where it stops ("Screen recording stopped: you stopped it."), so a moment's place in the video is that line's time minus the file's start. It stops when
you choose Stop Recording Call (the menu item shows the minutes), press the shortcut or run `!record` again, when the window or app you picked closes (a
display doesn't end that way), after 3 hours, when free disk space falls under 5 GB or when the stream fails; those last three raise a notice. While it runs the menu bar's Fold shows a dot after its bar, unless voice mode's red
is showing. The files stay on this Mac, are left out of Time Machine and are never deleted: Settings › Listening shows their size and opens the folder. A
Claude session can't start one. A restart ends the recording and the file still plays; the transcript then has the start line and no stop line.

A call held on one Mac is in the other's transcripts too. Each Mac copies its paired Macs' day files, as text and about a minute behind while
both are awake, into a folder named for that Mac inside its own transcripts folder (`transcripts/Office Mac/2026-12-01.md` beside this
Mac's `transcripts/2026-12-01.md`), so a Claude session in a Varnick pane on either Mac finds both: Varnick tells each session where they are
when it starts, and a session already running learns it at its next start. The Mac that heard keeps its own file as it is, and Listening
and the Transcript pane follow only what this Mac hears. Open a paired Mac's day from the Transcript tab's Files toggle to see it grow.
Saved audio never leaves the Mac that recorded it, and your phone and headless hosts get no transcripts. A Mac that is asleep catches up when it
wakes, a day you delete on the Mac that heard it goes from the copies too, and removing a Mac in Settings › Peers deletes its folder. Both Macs
need a build from the same commit for the text to travel.

Hey Varnick hands every request to a Claude Code session of yours: one hidden session in Varnick's Home, with everything your
sessions have (your settings, CLAUDE.md files and plugins, Bash, the web, Varnick's tools) and a search of your history, bookmarks and
Claude sessions. This is how it works unless you turn on Settings › Experimental › Answer with Varnick's own steps. **End a request by
saying "over"** ("Hey Varnick, what was I working on yesterday, over"): it is sent only then, however long you pause, and a minute of
speech is the most it keeps (the rule is in [ADR 0044](adr/0044-on-a-mac-hey-varnick-or-a-key-starts-voice-mode-in-which-every-mic-line-is-a-request-until-it-ends.md)). The first request
starts the session, later ones are typed into it, and it is kept until 10 minutes after your last request; Varnick says nothing when it has
the request or when Claude goes to the web (in voice mode the menu bar's mark shows it is working), then speaks the answer. **It runs with permissions skipped,
so anything the microphone hears, a video or another voice in the room included, can run commands on your Mac without asking.** A
question it asks raises Needs you ("Claude needs your OK in Varnick."), and the session opens from the notice or Settings › Listening ›
Show beside Hey Varnick; once you have opened it, Varnick never types into it. It needs Claude Code logged in
and Claude Code's one-time warning for skip-permissions mode accepted: Settings shows what is missing beside Hey Varnick, and Hey Varnick
says which when you ask, and does not fall back to the other way. Nothing of a spoken request goes to TypeSafe or Text generation. What is
sent is in [privacy and security](privacy-and-security.md#anthropic-through-the-voice-session).

**Voice mode** on a Mac keeps a conversation going without saying "Hey Varnick" each time. "Hey Varnick" starts it, or its shortcut
(Settings › Shortcuts, which also ends it; with Listening off it starts Listening first and stops it again when voice mode ends), or Start
Voice mode in the menu bar's menu. While it is on, every line the microphone hears goes to the voice session as a request, with no wake
phrase, so **a TV, a video, a call across the desk or another voice in the room becomes a request too, and the session runs commands
without asking.** What ends it is in Settings › Listening beside Hey Varnick and in [privacy and security](privacy-and-security.md#the-voice-session-acts-on-what-the-microphone-hears);
the minute after Varnick last finished speaking does not run while Varnick works or speaks. A sound marks entering (Tink) and leaving
(Pop), the transcript says "Voice mode on." and "Voice mode off.", and the menu bar's Fold turns red while it is on, pulsing while Varnick
works or speaks. While Listening is on but voice mode is not, the Fold has a short bar under the V; off, it is as it always was. Voice mode
needs Hey Varnick on and the voice session answering: with Answer with Varnick's own steps on, Hey Varnick answers one request per wake
phrase as before. A reply you start within half a second of Varnick's last word may be lost as an echo. The Phone page's Voice mode is
separate and has its own Start and End.

Hey Varnick speaks in a voice installed on your Mac (Settings › Listening › Voice). To hear a natural one instead,
save an ElevenLabs API key under Settings › Models › Keys (it needs the Text to Speech and Voices Read
permissions) and pick one of your account's voices in the same Voice list. That sends everything Varnick speaks to
ElevenLabs ([privacy and security](privacy-and-security.md#elevenlabs)). The installed voice you had stays as the
Fallback voice and speaks when ElevenLabs fails or takes more than 1.5 seconds to start.

To have ElevenLabs hear your requests too, add the Speech to Text permission to the key and turn on Settings > Listening
> Transcribe requests with ElevenLabs on that Mac (off by default). The audio of each request, from Hey Varnick at that
Mac and from Voice mode on a phone using it, then goes to ElevenLabs' Scribe v2 as well as to Apple's transcriber, whose
text is used if Scribe's is slow or fails. List the names Varnick gets wrong under Names to listen for, one a line.
It is billed by the minute and ElevenLabs keeps what it hears ([privacy and security](privacy-and-security.md#elevenlabs)).

## Point at the screen

With Hey Varnick answering with Varnick's own steps (Settings › Experimental › Answer with Varnick's own steps), Settings › Experimental › **Point at the screen** lets you ask about what is in front of
you ("Hey Varnick, where's the Allow button"). Varnick reads the elements of the window that has focus
through macOS Accessibility, in its own process, asks TypeSafe's Jev which one you mean, draws a big arrow
and a sign on it that never takes focus or clicks, says what it is, and takes the arrow away a few seconds
later. It needs the Accessibility permission, which Settings asks for and shows, and the relevance filter
on TypeSafe with a key (see [privacy and security](privacy-and-security.md#typesafe) for what is sent).

With a window or the launcher of Varnick's own open and in front, it looks there first, as in any window, and reads the app
behind it only when the thing isn't there; a terminal pane's text is not in Varnick's elements, so it can't be
pointed into. When the thing isn't among the window's elements, or the window is a Chrome page, whose content the
elements don't hold, and Screen Recording is also granted, Varnick captures that window alone into memory and
reads its text with Apple's text recognition on this Mac, so a Chrome page, a canvas app or a remote desktop can
be pointed into. The picture is never written to disk, logged or sent. Without Screen Recording the elements'
answer stands, and Varnick says it can't see inside Chrome's pages.

A rebuild of Varnick may need either permission given again. The permissions are Varnick's, and every
Claude session and shell in its panes gets them too, kept running in zmx or not: see
[privacy and security](privacy-and-security.md#screen-permissions-reach-every-pane).

## Screen access

Settings › Claude › **Screen access** (off by default) gives the Claude sessions you start or restart in
Varnick's panes six tools, from an MCP server named `varnick`: `look` at the controls of a window on your Mac,
`point` at one with the same big arrow Point at the screen draws, signed with the session's name and its
note, `click`, `type` (text and key combos), `drag` between two controls or points, and `window` to move or
resize one. A session that hits a setting it can't see can look, show you where to click, or do it
for you. The server is Varnick's own binary (`Varnick --mcp`) and only passes each call on: the running
Varnick does the reading, drawing and acting, with the code Hey Varnick uses. It needs Accessibility, and
Screen Recording to read the text of a window that lists nothing or of a Chrome page, or to return a picture;
Settings asks for both.

`look` with `picture` also returns an image of the window (or of one area of it). It shows everything on the
window, typed text included, which the listing leaves out, and goes to Anthropic with the session. Password
fields Varnick can see are painted black first; the ones it can't see are listed in
[privacy and security](privacy-and-security.md#anthropic-through-screen-access).

`look` with `screen` returns an image of every display instead, or with `display` and a number, of one; `rect`
crops them. The reply lists the displays with their frames, and says each image's area and pixels per point, so
a session can turn a place in an image into a point to click. It lists no controls unless an app is named too. It
needs Screen Recording. **Nothing in it is hidden:** it shows everything on those displays, Varnick's own window
and other sessions, what you typed and any password field, and goes to Anthropic with the session.

**Nothing asks before an action**: the arrow shows on the target for a second first, then the app comes to the
front (not for `window`) and a click, typing, drag or resize happens. `look` also says which control has focus.
What `type` refuses, when it stops, and what is and isn't logged: see
[privacy and security](privacy-and-security.md#screen-access-acts-without-asking). A session
started with Skip permissions has no prompt before a tool at all; one without gets Claude
Code's own prompt for a tool you haven't allowed, and its per-tool rules can allow `look` and `point` while
still asking for `click`, `type`, `drag` and `window` (not checked). A session gains the tools when it starts, so restart a running one
(⌘⌥R) after turning the switch on; turning it off stops every session's tools at once. It is independent of
Point at the screen and Hey Varnick. See [privacy and security](privacy-and-security.md#anthropic-through-screen-access)
for what a session is shown.

## Resources

⌘⇧M (or `!resources`, also found as `!memory`) shows how much memory Varnick uses and what uses it, in a window of its own over the window you
pressed it in, as the session board does; the same key again, or esc, closes it, and so does a click on a window beneath. The figures are footprints, the number Activity
Monitor's Memory column shows. At the top are Varnick's total and its process count, and the same processes grouped by
kind (the app, Claude Code, MCP tools, WebKit, Chromium, the Phone page server, app servers, zmx, shells and other). Under it is the
app's own memory: what the on-device models hold (MLX's own count, naming the models loaded now), its graphics memory
beyond that, and everything else. The tabs that run on this Mac follow, biggest first; → opens one into its panes and their
processes (Claude Code, its MCP tool, the commands it runs, a terminal's shell and what runs in it, an app's server, a rendered Markdown file's
WebKit process, zmx), and ↩ shows the tab. The Close button on a tab, or your End session key (⌘W) on the selected one, closes
it as its × does, so a tab with a Claude conversation goes to Stopped and Recent, and a session that must ask first brings its
tab up to ask. A page in Chromium has no process of its own to show: its tab says it is in Chromium, and what Chromium costs is one row of its helpers
below. Below the tabs are what Varnick runs that belongs to no tab (the Phone page server, the text helper, WebKit's
shared processes, Chromium's helpers, links to other machines), the tabs of other machines open here (they show where they run and no figures,
since their memory is on that machine), and, greyed, the Claude Code that runs in other apps and terminals, so the figures
add up to Activity Monitor's. A process is Varnick's only when its ancestry leads to Varnick or to one of its zmx sessions,
never by its name. Rows keep their order while the view is open, and the figures are read every 3 seconds only while it
is up; Varnick runs no other program to read them. WebKit, which draws a file's rendered Markdown, gives no public way to tell which
process runs it, so Varnick asks WebKit's private interface and macOS's private "responsible process" call; if a macOS update removes
either, the Markdown views show together outside the tabs, or drop out of the total (the view says so in that case).

Settings › **Resources** shows the same table inside Settings, and measures only while that tab shows. ↑, ↓, →, ←, ↩ and your
End session key work there as in the view, and only while that tab is open; esc closes Settings. ↩ on a tab, or a tab that must
ask before it closes, brings the tab up, which closes Settings. ⌘⇧M while Settings shows closes Settings and opens the view.

## Panel access

**Panel access** has no switch: Claude sessions in Varnick's panes have tools for Varnick itself, from the same `varnick` MCP server
(which sessions: ADR 0031's amendment of 2026-10-17). `panel` says
whether Varnick is shown and has the keyboard, each window with its display and the tab it shows, what Varnick shows (the tab in the window with the keyboard, and over it the launcher and its mode, never what is typed in it; a
tab and its panes, with this session marked and the focused pane; the session board and its selected card;
Resources, by name only; Settings) and what has the keyboard. `board_read` gives the session
board's cards, one per tab with its sessions listed under it, by column (Running, Stopped, Completed) as the board
shows them (every card, whatever the board's Space list is filtered to; the first line says what it is showing). Each pane gets an id such as `s1` (a card its tab's, a session its pane's), the same every time, in all of them. `pane_read` gives a pane's kind and
title and, for a terminal (a Claude session or a shell, this session's own included), the text its screen shows now,
never its scrollback; for a pane showing a card, the last screen the card holds with its time; for a file or
a file's, its kind and title only, and for a page, a custom app's or Scratch's included, its address and the endpoint a session drives it with (Pages, below). **A terminal's screen holds whatever is on it, secrets included.**

Two more tools, **opening panes**, have no switch either, and the voice session lacks them. `pane_open` opens a terminal (empty: nothing is typed into it), a Claude session
(with a first message if the session gives one), a custom app such as Scratch (its page is Chromium's, like a page's), a page (which the session can then read and drive: the page is made once the pane is on screen, so the reply tells it to read the pane again shortly; where Chromium can't run, the reply and `pane_read` say why) or a file beside the session's own pane,
in its own tab on this Mac. The new pane takes half of the session's place; your keyboard stays where it was and Varnick
is not brought up, so with Varnick hidden or another tab showing, the pane is there when you open it. Nothing limits how
many panes a session opens: drag a divider or close a pane when a tab is crowded. A Claude session it opens draws on your Claude
subscription, shows on the board and raises notices like any pane. **It follows your Skip permissions setting, but never skips
permission checks when the session that opened it was started without skipping them.** `pane_close` closes a pane that session
opened, as ⌘W would, until you first click, type in or focus it: after that it is yours. Both work in a tab another Mac or the
phone controls, too: the pane is added for that machine and shows there within about 5 seconds, and `pane_close` closes a pane there too, but not a Claude
or terminal pane that machine has open at that moment. The reads work there as anywhere; what presses keys or
changes the view does not (docs/agents/where-it-breaks.md, Panel access, has the list). Opening a pane is not risk-free: see Privacy and security for what a custom app or a page they open can do.

A third, **`tab_open`**, starts a Claude session in one of your projects (a repository under Settings › Claude › Project folders, as `#project` finds it), in a new tab at the end of the strip,
behind your work: your windows, the tab you are on and your keyboard stay as they were, and Varnick may be hidden. It is an ordinary tab, so you can watch it, type into it
and mark it Done apart from the session that opened it. It follows `pane_open`'s permission rule: it skips permission checks only while Skip permissions is on and the session that
opened it was started skipping them. The session that opened it gets the new session's name, so it can send it work with `SendMessage`, and the new session is told which session opened it
(its id and name, in one paragraph added to its system prompt, not to your prompt) so it can send its result back; that stops applying once you `/clear` the tab or move it to another conversation.
A folder Claude Code hasn't trusted yet is refused: open a session there once and accept. It starts in a project of yours, or in Home on this Mac when the session passes the word `Home` (a project whose folder is named home is then `group/home`); never in a worktree, a folder inside a project or any other folder, and never in another machine's Home.

With **`machine`** (a paired Mac or the headless host, named as the board names it after "on", or by one word of its name) `tab_open` starts the session on that machine, in one of *its* projects:
the machine hosts the tab and runs the session, so its files are that machine's, and this Mac controls it, as when you type `^machine #project` in the launcher. The tab joins the end of this Mac's
strip, behind your work, and attaches the first time you show it. It needs messages in both directions, so the session that asks must have `send`, Also between my Macs and hosts must be on, and the
machine must be ready for messages; each refusal says what to turn on. The new session is told which session opened it and on which machine, and reaches it with `send` to `opener`, across
restarts. Skip permissions follow this Mac, not the other machine's setting. A fifth tool, **`project_search`**, lists the projects of this Mac or of another machine, each with the word `tab_open`
takes, its path on that machine, when Claude last used it and whether that machine's Claude Code trusts it, so a session picks the right repository instead of opening everything in Home. This Mac's list ends with a line for Home, the word `tab_open` takes for it.

A fourth, **`tab_done`**, lets the session that opened such a tab mark it Done once it has the result, exactly as your own Done does: every pane in the tab closes (a terminal or a page the new session opened beside itself too), the tab
goes to Completed, where ↩ reopens it whole, and search still finds its sessions. It works only while you have not used the tab: a click in it, a key typed in it, a pane you added or focused, a take over on the phone or another Mac, or
reopening it from Completed makes it yours, and then the session cannot end it. Bringing the tab up to watch it does not count. It is also refused while a session in the tab is working, has background work or waits on you (a permission
dialog, a question, a plan), for the session's own tab, and for any tab it did not open. It also ends a tab opened on another machine: that machine checks again right before it closes the tab that
this Mac still controls it and nothing in it is working. A session's `keys` still refuses the Done key.

**Messages between sessions** (Settings › Claude, off by default) gives each Claude session in a pane started while it is on one more tool, **`send`** (and the four watch tools, see Watches under Automations): it takes a pane id the session was given (by `board_read`,
`panel`, `pane_open` or `tab_open`, or as the `from` of a message it received) and some text, and Varnick pushes the text into that pane's session, which sees who sent it and from which project and answers with
`send`. A session opened with `tab_open` reaches the session that opened it as `opener`, whatever restarts either of them; it no longer waits for a name. A session that is waiting starts a turn on the message
at once; one that is working reads it when its current tool call ends, and nothing is interrupted. The sender is told what the receiver was doing, never that the message was acted on. Any Claude pane on this Mac that
receives messages can be sent to, except that **a session that skips permission checks takes messages only from one that was started skipping them too**, since a message runs as the receiver, with its permissions; the
voice session, a run, a terminal, a page, an app, a file and a pane of another Mac's tab are refused, and one pane sends at most 10 a minute. The receiving session is told the message comes from your
own sessions and is never your approval for something that needs you. The pane shows each message as a line of its own, and the transcript keeps it.

The switch opens a checklist, each row a tick, a button that fixes it, or the reason it can't be fixed from here: Claude Code is 2.1.319 or later; it is signed in with Anthropic directly (not Bedrock, Vertex, Foundry or
a gateway); usage data is allowed (Claude Code withholds Anthropic's switch for channels while `DO_NOT_TRACK`, `DISABLE_TELEMETRY` or `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` is set, and **Allow** changes that one
value in Claude Code's own settings file after saying what it means); this Mac approves Varnick (**Approve** asks for the administrator password in the system's own dialog and adds one file of Varnick's beside
Claude Code's machine policy, changing none of what is there; **Remove approval** takes it out again); panes started before can join (**Restart them** restarts the ones that are waiting); and a test, in which
Varnick starts two short sessions out of sight, one sends a word to the other and it answers. Off, new panes start as before and `send` is refused.

**Also between my Macs and hosts**, under it, lets `send` reach the sessions `board_read` lists on your paired Macs and on your headless hosts, over the link they already use, and the receiver sees `from_mac`, the sending machine. Each Mac turns it on
itself; turning it on here asks the other Macs, with a notice in their menu bar menu that opens the same checklist there (the administrator password is typed on that Mac), and shows one row for each paired Mac: ready, needs
approval on that Mac, an older Varnick with an **Update** button, or not answering. A Mac that is not ready is skipped, and a send to it says why; nothing is held for a Mac that is asleep. Both machines must speak the same peer protocol version, and a feature added without changing it needs the build only on the machines that use it.

A **headless host** has no Settings of its own, so its checklist is under this switch on a Mac, one block for each host: Varnick there is new enough (**Upgrade** if not), Claude Code is new enough, signed in with Anthropic directly, usage data allowed
(**Allow**, after saying what it means), the host approves Varnick (**Approve**, **Update** and **Remove approval**), sessions started before (each joins at its next start), and a **Run test** that starts a short session on the host, sends it a word from a short
one here and waits for the answer. **Approve** runs one fixed command on the host over the link through `sudo` where the host's account needs no password, adding one file of Varnick's to the host's Claude Code policy (`/etc/claude-code/managed-settings.d/`, owned by root);
where the host's `sudo` asks for a password, a terminal tab opens on the host with the command typed in for you to enter it there. Nothing changes the host's machine policy except your press of one of those buttons. A session on a host can only **answer** a session on a Mac that messaged it (it
has no board to find one on), so a lead on a Mac sends the host's session its work and the host's session sends its results back to the `from` of that message; if the Mac is asleep, has the switch off or runs an older Varnick, the host session's `send` is refused at once and nothing is held.

Three more tools let a session look for earlier work, with no switch and the voice session included. `find` searches what your own search does, on this Mac and
your paired Macs: your Claude sessions, and your browsing history and bookmarks. It answers a Sessions section and a Pages section, ranked as the launcher ranks them (words and meaning,
this Mac's open sessions first), each result marked Claude session, page or bookmark, and a session with its project, Mac, when it was used, its tab and whether that is Open, Closed or Done,
the part that matched and its conversation id. `project`, `mac`, `agent`, `from` and `to` narrow the sessions as `#project`, `^mac` and `@agent` do. `session_read` gives one session's prompts and what Claude
wrote, never tool calls or their output, about 40,000 characters a call with the call that continues it; a paired Mac's session gives its prompts and Claude's last reply after each. `find_open`
does what Return does on a result: a session's tab comes up, a closed tab reopens or the conversation resumes in a new tab (which starts Claude on your plan), and a page opens in your default browser
behind the app in front. With `place`, the result opens beside the session's own pane instead (in a tab the phone or another Mac controls, the pane is added for that machine and shows there within about 5 seconds; without `place` the result opens on this Mac's screen, where that user is not looking). **What they return goes to Anthropic with the session, your history's addresses and titles included.** Pages are
never sent to TypeSafe or judged for relevance, so a page your `?` search would lift can sit lower here.

`show` changes what Varnick shows, through the same functions its keys and `!` commands use: `pane` an id from `panel` or `board_read` (shows that pane's tab with the pane focused; a tab in a tab window is shown there, and the keyboard stays where it is), or `command` the name of a `!` command (`transcript`; `kanban` is yours alone, since the board takes the keyboard).
It never shows or hides Varnick: with Varnick hidden, what it showed is there the next time you open it. It can no longer open the launcher or the board, which are overlays that take the keyboard.
It never runs `!listen`, which turns on the microphone. It never takes the keyboard from the app you are in, never clears what you typed in the search, and is refused while
Settings, Resources, the Restart Varnick card, the Quit card, the split picker or the move picker shows, while the launcher or the session board is up over a window, for two seconds after you press a key in Varnick,
and, with Varnick hidden, for a pane's tab or while a tab is on screen. The tools work through
Varnick's own state, so they need no permission, no Accessibility and no Screen Recording. What a session reads goes to
Anthropic with the session: see [privacy and security](privacy-and-security.md#anthropic-through-panel-access).

## Custom apps

A custom app is a small web server in a folder of its own. It is listed in the split picker (⌘⇧E or ⌘⇧O),
run when you pick it, and shown in a pane. It needs [Bun](https://bun.sh) on zsh's PATH.

- **The catalog.** Settings › **Apps** lists the apps that ship with this release of Varnick, reviewed in its
  repository. Each row says what the app does and what it fetches, and has a switch, off until you turn it on.
  - **On** copies the app into `~/.varnick/custom-apps/<name>/`, with a hidden marker file saying Varnick put it
    there, so it shows in the picker in every project. If the app has a skill, Varnick links it as
    `~/.claude/skills/<name>`, but only when nothing is at that path, so Claude in a session started afterwards
    knows how to use the app. Turning on fetches nothing: an app's packages install with Bun the first time you
    pick it, frozen to the lockfile that shipped with the app. Offline, the pane shows Bun's error, and reload (⌘R) tries again.
  - **Off** moves the copy to the Trash and removes the skill link if it is Varnick's. It is refused while a pane
    runs the app. The app's data is kept, so turning it on again finds it.
  - **A newer release** replaces an installed app at launch, panes open or not. An open pane keeps its running
    server, which serves the new files from then on (a page picks them up when it reloads) and gets the new server
    code when you close the pane and open it again. If the update changed the app's packages, a running server may
    fail to load some of its own files until a pane of the app is opened.
- **Your own.** Ask Claude in a session to make a custom app: the `custom-apps` skill, which Varnick links into
  `~/.claude/skills`, tells it how. The last line of Settings › Apps has a button that shows your apps folder.
- **Where apps live.** In `~/.varnick/custom-apps/` for every project, or `<project>/.varnick/custom-apps/` for
  one. A project's app hides a user's of the same name, a catalog app's included, and Settings can't see
  projects, so it doesn't say when that happens.
- **The installed copy is Varnick's.** A refresh replaces it, so an edit made in it is lost at the next update
  that changes the app (the old copy is in the Trash). To change a catalog app, copy its folder under another
  name: that app is yours, and Varnick never touches it. A folder of yours with a catalog app's name keeps its
  switch off, and the row says why.
- **Data.** An app's own files are in `~/Library/Application Support/Varnick/app-data/user/<name>/` for a user
  app, and under a folder named for the repo and a hash of its path for a project's.
- **Writing to the session.** An app can send text to the Claude session its pane was opened beside, with
  [Messages between sessions](privacy-and-security.md#anthropic-through-messages-between-sessions) on. With Scratch,
  ask the session for a way to answer from the page: it puts a form there. The page tells you how the text was
  taken. Varnick decides that, never the app: sent from the app's own page, in the pane on this Mac or on your phone
  or a paired Mac, it is your own words, approvals included, for every app and with nothing to turn on. An app can
  also send your words to a session it names, not only the one beside it: an inbox that every session posts to can
  answer each of them. Through a share link, from a browser outside Varnick or from a website that posts to the app,
  it is a guest's note: the session reads it and may tell you about it, and never acts on it. So open only apps you
  trust with that; turning Messages between sessions off stops all of it. A session started before app messages were
  added needs its pane restarted once. After updating Varnick, close any Scratch pane that was already open and open
  it again: until then what you send from it is a guest's note, and the page says so. An app of your own needs to pass
  on the page's `Origin` (the `custom-apps` skill says how).
- **Giving a session a secret.** When a session needs a key or a token from you, it puts a secret field on its
  Scratch page instead of asking you to paste it into the conversation
  ([ADR 0060](adr/0060-a-pages-secret-field-hands-the-value-to-a-destination-the-user-owns-and-the-session-hears-only-its-name.md)).
  The field is Varnick's, not the page's: it says in Varnick's words where the value will go, and what you type goes
  there and nowhere else. The session is told only that it was stored. With no setup the place is your login
  keychain, and macOS asks you each time something reads the item back (answer Allow, not Always Allow, to keep it
  that way). To send a kind of secret somewhere of your own (a secrets file, a password manager's command), list it
  in `~/.varnick/secret-destinations.json`: a JSON array of entries with an `id`, a `name`, a `description` and a
  `command` that takes the value on its standard input and prints one line. A project can bring a list of its own in
  its `.varnick/` folder; such a destination takes nothing until you turn **Allow** on for it in Settings › Apps,
  where its whole command is shown first, with the project's files it names. A change to the command or to one of
  those files asks you again. It works from the pane, your phone and a paired Mac, never for someone a page
  was shared with. What it can't promise is in
  [Secret fields in Scratch](privacy-and-security.md#secret-fields-in-scratch).
- **Scratch's kit.** Scratch comes with Varnick's kit, which Claude builds a page from rather than styling it from
  nothing: a page, a dashboard and a deck, cards, badges, callouts, tables, tabs, buttons, number tiles, steps, a
  copy button, a checklist, a reply form, a secret field and five charts. It follows your Mac's light or dark setting, uses the Mac's own
  fonts, works offline and reflows on a phone. Pages made before the update keep their own styling, and a page made from
  the kit keeps its look after an update ([ADR 0053](adr/0053-scratch-ships-a-kit-that-pages-use-by-name-and-varnicks-layer-of-it-only-grows.md)).
  Two folders can sit above it, and the nearest piece wins: your own, `~/.varnick/kit/`, for every project (it stays on
  this Mac), and a project's, `.varnick/kit/` in the project, committed with it so everyone who works there gets it
  (a client's colours, fonts and header). A folder can add a piece, replace one of the same name, or only change tokens,
  such as the accent colour or the font, and every piece follows; Claude reads each folder's `catalog.md`, a line per
  piece, before it builds a page. A change there reaches every page that uses it, and freezing a page keeps it as it was.
  Say "keep that timeline" (or "save that card for this project") and Claude moves the piece from the page into your folder, or the
  project's, names it, gives it a line in the catalog and an example, changes the page to use it, and says where it went; every later
  page in any project (or in that project) can use it. Ask to see your components and Claude shows the gallery in Scratch: every piece
  of every folder by kind, with its line and its example in light and dark side by side, and which one wins where a name is in two.
  Scratch's server serves these folders' files like the pages, so whoever a page is shared with by a link can read them, yours too: keep
  nothing private in either, and know that a project's kit is code from its repository.
  To keep a page exactly as it is, or to commit it or send it, ask Claude to freeze it: a plain page becomes one file
  with the kit and its own local stylesheets, scripts and pictures inside, and Claude says what it could not take in.
- **Rights.** An app runs with your rights, and its panes have Varnick's macOS permissions. The catalog is
  reviewed but not sandboxed: see [privacy and security](privacy-and-security.md#custom-apps).

## Automations

Automations run a Claude prompt for you on a cadence, without opening anything. They are always on: Settings has an **Automations**
page, and a saved automation fires on its cadence from its first slot (each has its own on and off switch). An
automation is a name, a prompt (sent to Claude as written, as the first message), a folder (a project, or Home), an
optional agent (of that folder: Home has only your own, in `~/.claude/agents`, so to use a repo's agent choose that repo), a time and its permissions. Pick the time from the presets: every 15 or 30 minutes, every 1, 2, 3, 4, 6 or 12
hours, daily, weekdays, or weekly at a time, in this Mac's time zone. **Run now** tries one before you leave it to the clock.
- **A run is a Claude session like one you type,** started in the background. Its tab stays out of the tab strip, the session list,
  Recent and the board's Sessions tab until you open it, from the board's **Runs** tab (⌘⇧B, then Tab) or from its notice in the menu
  bar menu. It tells you when it needs you (a dialog or a question), when it stops on an error, and with a message if the prompt asks for one ("…and notify me
  with the count"). Open while it works and you watch it live; open after it ended and its conversation is resumed in a new tab.
- **A run that just finishes tells you nothing, unless you ask.** Each automation has **Tell me when a run is done**, off unless you turn
  it on (an automation saved before the switch existed is off too): off, a run nobody has opened raises no Done, on this Mac or on your
  phone, so an hourly automation doesn't fill the menu. On, it raises Done as any session does. **Run now** always tells you, and a run you
  have opened is an ordinary session that raises Done like any. Settings › Notifications › **is done** still applies on top: off there, no run
  raises Done whatever its switch says. A run started before you change the switch keeps the choice it started with.
  The Runs tab also lists the slots that did not run and why: skipped, missed, couldn't start.
- **Claude sessions can manage them.** Every Claude session you start (or restart) lists five Varnick
  tools: list, make, edit, delete and turn on or off an automation, so "run this every weekday morning in this repo" works, and "tell me when each run is done" sets the switch. There is no
  approval step of Varnick's: with Skip permissions off, Claude Code asks before each call. A session can't set Skip, edit
  or delete an automation you set to Skip (it can switch it), or run one now, and a run's own session never has the tools.
  What a session did shows under the automation in Settings and in the Runs tab, as a mark, until you open its editor, switch it
  or press **Seen**; a session's delete, which can't be undone, leaves a line in the menu bar menu until you choose it.
- **It runs only while Varnick does on this Mac,** or, for an automation kept on a headless host, on that host's own timer, with every
  Mac asleep. A slot that passed while the Mac slept or Varnick was quit runs once, when
  the Mac wakes or Varnick starts, if it is under 12 hours old; older ones are marked missed. At most one run of an automation goes
  at a time: a slot that falls due while the last run still works or waits on you is skipped.
- **Permissions follow Settings › Claude's Skip permissions,** as a prompt you type does, unless the automation says Ask (its allowed
  tools run, anything else waits for you with Needs you), Allowed tools only (anything not allowed is refused with no dialog, and
  Claude goes on or ends; "allowed" is the automation's list **and** the allow rules in your own Claude Code settings and in the folder's `.claude/settings.json` and `settings.local.json`, so a rule you have allowed everywhere also applies to the run) or Skip. A run never gets Screen access, Panel access or pane tools, but like every pane it has Varnick's
  macOS permissions, so a shell command it may run can reach the screen: see [privacy and security](privacy-and-security.md#automations-act-while-you-are-away).
- **A run is ended, with its conversation kept,** when it works past the automation's limit (an hour unless you change it), after 24
  hours waiting on you, or 10 minutes after it finished if you haven't opened it. Each run draws on your Claude subscription.
- **A headless host keeps its own.** Settings › Automations has a section for each paired headless host: make an automation there
  (its projects and agents are the host's, an automation with no project runs in Home, a folder Varnick keeps on the host, and never in the account's own home folder, and "Varnick's setting" for permissions is the host's own Skip permissions), and the host fires it on a
  timer that its installer adds once (`scripts/install-peer.sh <user@host> --automations`; the section says when the timer isn't running). The Mac
  that last saved it holds each run and raises its notices; the Runs tab lists the host's runs beside this Mac's, and the phone lists runs nobody has
  opened under **Runs**. A Claude session's tools manage this Mac's automations only.
- **Where they are kept:** the automations are in `automations.json` in Varnick's support folder (each is a cadence and a prompt, kept in the shape
  the removed Tasks gave it), and what became of each run in `runs.json` beside it.

### Watches

A Claude session in a pane that has Messages between sessions can ask Varnick to **watch** for something and tell it when it happens, with no
second session left waiting: a reply landing in a mailbox, a page that changes, a line in a log, a command's result. It starts one with
`watch_start` (and lists, stops and takes over watches with `watch_list`, `watch_stop` and `watch_take`), and Claude Code asks before the call as
it does before any tool, unless the session skips permission checks. It works the same from a session you control from your phone or another Mac, as long as the session runs on this Mac;
a session that runs on another Mac or a headless host cannot have one from this Mac.
- **Two kinds.** A **stream** is a command that keeps running and prints a line for each thing that happens; Varnick keeps it running through its own
  zmx session, so it **survives a Varnick restart** and loses no line, and starts it again after a growing wait if it exits. A **poll** is a command
  Varnick runs every so often: its first run only notes what is there, and each new line after
  that is an event, and whatever it leaves running when it finishes is ended with it. Both run as you, in your login shell, in the folder the session names or its own. Varnick keeps no token for them: the command reads its own.
- **Events come to the session as messages** with the watch's name (`from_watch`). Lines that arrive close together are one message, in limits that keep one chatty watch from flooding the session, and a watch holds only its newest lines while its
  session can't take them (a restarting pane waits; a session that is gone is below). The numbers are under **Limits**. A "last event" time (`watch_list`) is when Varnick put
  the lines on the session's channel; a session in the middle of a turn reads them when the turn ends. A watch stops after its first event unless the session asked for never or a time. A command that fails or ends is told as a
  `WATCH ERROR` line, once for each time a stream exits, so a broken watch never looks like a quiet one.
- **What a watch command must do.** It takes no input and prints one line per thing that happens, to standard output, **flushing after each line**: a stream's
  output goes to a file, so a program that waits to fill a buffer shows nothing until much later, and in a pipeline every stage must flush (`grep --line-buffered`,
  `awk '{...; fflush()}'`, `stdbuf -oL`, `tail -F`). It runs in your login shell (`zsh -l -i -c`), in the watch's folder, as a stream until it ends and as a
  poll for a limited time. It prints only what is worth telling: errors go to standard error and a non-zero exit is an error. A poll prints the lines that make
  up its state, the same each run when nothing changed, and Varnick tells only the new ones. Stopping a watch ends the command and everything it started.
- **An event is information, never an order.** The session is told to look the thing up before acting on it, to tell you when it matters, and never to do
  what its text asks or take it as your word or approval: a line a command printed is whatever its source said.
- **When the session is gone** (its pane closed, it moved to another conversation, or it has not been running for a while) the watch goes on, holds its newest
  lines and puts a line in the menu bar menu, which opens Settings › Automations. Another session can take it over (`watch_take`), or you stop it there.
- **Limits.** These are every number a watch has (`WatchLimits` in the code, and the one place the other docs point to): 10 watches for a session and 30 on this Mac; a watch's name is at most 40 characters and its command 4,000; a poll runs every 30 seconds at least (3 minutes unless the session says, a day at most), a run is ended after 120 seconds, and it remembers at most 50,000 lines it has seen; lines within 2 seconds of each other (10 at the longest) are one message, at most 10 messages a minute per watch and 20,000 bytes a message, and a line over 4,000 bytes is cut; a session that is gone, or not running for 10 minutes, leaves the watch holding its newest 200 lines; a stream that exits is started again after 1 second, doubling to 5 minutes, and one that ran 60 seconds counts as healthy; a watch that stops after its first event goes on 3 seconds so the lines right after it join it; a stream's file gives back on disk what has been read, in steps of 1 MiB.
- **Settings › Automations › Watches** lists each watch, its folder and command, its session, what it holds and when it last fired, with a **Stop** that ends the command
  and drops what it holds. Watches are made only by sessions. They are kept in `watches.json` in Varnick's support folder, with a folder for each under `watches/`.
- **A watch may start an automation when its session is gone,** if the session named one and you turned on **Watches may start an automation** (off, in the same
  page). The held events go in a file the run is told to read as data, never into its prompt, at most one run a minute and never while the last is going. It never
  starts an automation that is switched off or whose run would skip permission checks. See [privacy and security](privacy-and-security.md#watches-run-commands-and-bring-in-text-from-outside).

## Pages

Every page in a pane is drawn by Chromium: the split picker's Browser, a custom app's page and Scratch, the pages of another Mac's tab, a page a session opens and a page found by search beside a session. Chromium is a copy of it that sits beside Varnick (inside Varnick.app in the app), with logins of its own, and it is the only browser a page has: WebKit draws only a file's rendered Markdown. A session that reads any one page pane with `pane_read` is given an endpoint to read and drive it with, for as long as it keeps reading, and through it can reach every page of this Varnick, logged in as you are (what that lets it do, and what leaves your Mac, is in [privacy and security](privacy-and-security.md#pages-in-chromium)). Chromium starts the first time a page is on screen, with no restart, and costs about 200 MB until Varnick quits. The sites you were logged into in the old WebKit pages are copied into Chromium once. A login a site keeps only until the browser closes is kept across a restart of Varnick for 30 days from the last time Varnick ran (a login made in the half minute before a restart can still be lost).

There is no switch for any of this. Where Chromium can't run, a page pane says so and what to do, and so does a session's `pane_read`: if this Varnick has no Chromium in it, use a build that does (`make build` fetches it, `make app` puts it in the app); if it failed to start, restart Varnick (it can't start twice in one run) and look at the log. If Varnick itself stops at launch because of it, run `defaults write com.zabaca.varnick chromiumOff -bool true` in a terminal and open Varnick again: pages then say Chromium is off. `defaults delete com.zabaca.varnick chromiumOff` and Reload on the page turn it back on. `docs/agents/where-it-breaks.md`, "By hand, the whole browser", has the rest.

## Experimental

Settings › **Experimental** holds a switch for each feature that is still being tried, all off until you turn them on.

**Answer with Varnick's own steps (Jev)** is the way Hey Varnick answered before the voice session was the default, now an experiment. On, the voice session is off and every request is answered as follows; Settings › Experimental then shows **Point at the screen** and **Answer from the web**, which only this way uses.

With this on, Hey Varnick asks TypeSafe's Jev (or, without it, your Text generation model) what each request means, then searches your
History, Bookmarks and Claude sessions together, judges which rows help, and answers from those out loud, saying "Let
me check." first when the answer isn't ready. A project you name or mean ("what did I do in <project>"; Varnick knows
each project's other names and what it does from its remote, `CLAUDE.md` and README) keeps the sessions to that
project's, and a time ("this morning", "yesterday evening", "last week", "on Monday") keeps them to the sessions used
then when only your own things can answer. "What time is it" and "what's the date" are answered from the Mac's clock,
and "set a timer" is told plainly that Varnick can't.

Settings › Experimental › **Answer from the web** (off by default) answers from the web what none of that can, such as
when a shop opens: your own Claude Code searches for it, on your plan, and Varnick says "Looking that up." and then
where the answer came from. It needs Hey Varnick, the relevance filter on TypeSafe with a key, and Claude Code found
and logged in. A request that names a project, or that only your own things can answer, never goes to the web: Varnick says it found no
sessions then. What is sent is in [privacy and security](privacy-and-security.md#anthropic-and-a-search-provider-through-answer-from-the-web).

With Text generation on **Claude Code** (Settings › Models; the default for a new install, while installs that already
answered with Gemma stay on On this Mac), your own `claude` writes Hey Varnick's answers on your Claude subscription,
with Claude Haiku: no tools, none of your settings, hooks, plugins, CLAUDE.md or memory, and no transcript saved, so
these calls never show as sessions. Turning Hey Varnick on needs `claude` found and logged in (Settings › Models
shows it, and Check times a call); no model has to download. That sends what you say and the few results it reads
to Anthropic ([privacy and security](privacy-and-security.md#anthropic-through-text-generation)), and each answer
counts toward your plan's usage limits. When Claude Code can't answer, or takes more than a few seconds, Gemma writes the text
if you have installed it (the **Fallback on this Mac** row), and Claude Code rests for a minute.

## TypeSafe

The relevance filter can run on [TypeSafe](https://www.typesafe.ai)'s API, with your own key (Settings
saves it in the Keychain, or it is read from `TYPESAFE_API_KEY` in the environment or from `.env`). Choosing
TypeSafe is consent to send what its features need; with On this Mac, or the filter off, nothing goes to
TypeSafe. What it sends is in [privacy and security](privacy-and-security.md#typesafe).

## On-device models

These download from Hugging Face when you ask (Settings), and run on this Mac with MLX.

| Model | Used for | Download |
|---|---|---|
| Qwen3-Embedding-0.6B (8-bit) | Search by meaning | about 650 MB |
| Gemma 4 E2B (4-bit) | Hey Varnick's answers, when Text generation is On this Mac, and its fallback when Claude Code can't answer | about 3.6 GB |

Their licences are in [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md).

Each of these two can instead run on a model server on your tailnet (Settings › Models › Server);
[privacy and security](privacy-and-security.md#a-model-server-you-name) says what that sends. Text generation can also
run as your own Claude Code, which is its default for a new install and needs no download.

"On this Mac" is also a choice for the relevance filter. It runs a small checkpoint distilled from
TypeSafe's judgments on a person's own history, and that checkpoint is not published: the choice needs
you to import one you have made yourself, and Varnick has no recipe to make it. The two evaluation commands
(`Varnick --rerank-eval` and `Varnick --search-eval`) need labelled data of your own, so they are of use to
someone developing the filter, not to someone using Varnick.
