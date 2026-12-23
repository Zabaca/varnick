<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/varnick-mark-dark.svg">
    <img src="docs/assets/varnick-mark-light.svg" width="64" height="64" alt="">
  </picture>
</p>

<h1 align="center">Varnick</h1>

<p align="center">
  <b>Your Claude sessions, one keystroke away.</b><br>
  A floating panel for Claude Code on your Mac: sessions, terminals and web pages side by side, and every session you've had one search away.
</p>

<p align="center">
  <a href="https://github.com/Zabaca/varnick/releases/latest/download/Varnick.dmg">Download for Mac</a>
  &nbsp;·&nbsp;
  <a href="https://varnick.com">varnick.com</a>
</p>

<p align="center">
  <img src="docs/assets/varnick-demo.gif" width="960" alt="Varnick's panel. Describing an old Claude session finds it and return resumes it; # picks the project and return starts Claude there. A session opens a web page beside itself, reads it, picks a date range and clicks Export, and the file lands in Downloads. With messages switched on in Settings, one session messages another and gets an answer. The session board lists sessions by what Claude is doing, one marked Needs permission. The Runs tab shows an automation that ran on its schedule and is waiting on you, with the mark in the menu bar.">
</p>

<p align="center">
  <sub>Needs an Apple silicon Mac on macOS 14 or later, and the <a href="https://claude.com/claude-code">Claude Code</a> CLI.
  Source available under Fair Source. Not affiliated with or endorsed by Anthropic.</sub>
</p>

## What it does

- **Keep a session next to what it works on.** Claude Code sessions, terminals, files and web pages open side by side
  in one tab. Pages are drawn by Chromium inside Varnick, and a session can read a page and drive it, as you see it.
- **Let sessions work together.** A session can open a pane beside its own or start a session in another of your
  projects. With Messages between sessions on, it can send text to another session on this Mac, and on your paired Macs
  with a second switch on, and what you type in a custom app's page reaches a session as your own words. Both are off until you turn them on, and the first takes one administrator-password approval.
- **Run prompts on a schedule.** Automations send a Claude prompt every 15 minutes up to weekly, in the background, on
  your Claude plan.
- **Know when a session needs you.** When a turn ends, or a session stops on a permission dialog, a question or an API
  error, the menu bar icon gets a dot, a sound plays and the menu lists the session. The session board shows every tab
  by what Claude is doing in it. The installed app also posts a macOS banner for a session out of sight, asking permission at the first one (a switch in Settings turns it off).
- **Find any session or page by describing it.** Every Claude Code session you've had is listed and searchable, by
  words, and by meaning once you download the 650 MB search model (only when you ask). So is a Chrome history archive on your Mac that outlives Chrome's own.
- **Reach a session on another machine, or from your phone.** Pair your other Macs over SSH, or a headless x86_64 or aarch64
  Linux host (set up from a source checkout, with Swift, `apt` and passwordless `sudo` on it). The phone page, served to
  your own devices over Tailscale, lists your sessions, takes notifications and has a voice mode.
- **Ask out loud.** In Settings, turn on Listening and Hey Varnick (both off until you do;
  Listening needs macOS 26 and is off again at each launch), then say "Hey Varnick". Your request goes to a Claude
  Code session of yours that runs with permissions skipped, so anything the microphone hears can run a command on
  your Mac. It needs Claude Code logged in, and Claude Code's one-time skip-permissions warning accepted.

## Install

You need an Apple silicon Mac with macOS 14 or later, and the [Claude Code](https://claude.com/claude-code) CLI, which
has to be found by your login shell.

1. Download `Varnick.dmg` from [the latest release](https://github.com/Zabaca/varnick/releases/latest) and open it.
2. Drag Varnick onto Applications in the window, then open it. Opened from the disk image instead, it offers to
   move itself there. macOS asks once whether to open an app downloaded from the Internet; choose Open. Varnick's
   panel opens and names its hotkey and the menu bar icon.
3. macOS asks for each permission the first time a feature needs it. Nothing else asks at the first launch.
   (Pairing a Mac, or opening a page on your local network, brings macOS's local-network question.)

The app is signed and notarized: Apple checked it for malicious software and none was detected. If Claude Code
isn't installed, Varnick says so and where to get it.

**Updates.** The app updates itself. At its second launch it asks whether it may check for a newer build once a
day; Settings › Updates turns the check off, and Check for Updates in the menu bar menu checks by hand. When the
check finds a newer build, nothing opens by itself: the menu bar icon gets a small dot and the menu's top line
reads "Update available", which opens the offer. Nothing installs until you choose Install, which asks before it restarts Varnick (Return and Escape both mean Not now,
so Restart takes a click). Your sessions keep running through an update, and each pane reconnects when you open it; Not now installs it the next time you
quit Varnick, with "Restart to update" at the top of the menu meanwhile, and a logout, restart or shutdown may not install it. Updates are signed with Varnick's update key and checked before
they install. A copy built from a checkout never checks. If you installed 2026.10.22 or 2026.10.10, replace the
app by hand once with the 2026.12.2 build or later; after that it updates itself.

**Removing it.** If the Phone page is on, turn it off first (Settings › Peers): its server runs apart from Varnick's
sessions. Quit Varnick, choosing End Sessions when it asks (it asks only while sessions run), then move the app to the
Trash. Sessions you chose to keep running
would go on without the app until the Mac restarts or shuts down; logging out does not end them.

Chrome (the only browser it reads), [Bun](https://bun.sh) and [Tailscale](https://tailscale.com) are optional;
the [guide](docs/guide.md#requirements) says which features need them. Settings › Apps turns on apps from
Varnick's catalog, such as Scratch, a live page Claude shows beside its session ([custom apps](docs/guide.md#custom-apps)).

## Privacy

Your history archive, Claude transcripts, voice transcripts and search models are stored on your Mac. Out of the box,
Varnick makes these requests:

- to the pages in your history, once each and without cookies, to read their descriptions;
- to Hugging Face, only when you ask for a model;
- to GitHub, in the downloaded app, once a day if you allow it at the second launch, for the release feed (no
  profile of your Mac goes with it; GitHub sees your address);
- to Anthropic, through your own Claude Code and on your plan: from the Claude sessions you start (they have no switch to
  refuse it) and from the session summaries and titles below.

On by default, through your own Claude Code:

- **Session summaries and titles** (Settings › Search). In the background, Varnick has Claude Code write a sentence on
  what each stretch of six exchanges of a session is about, and a title for a session with no name, so a search for a
  topic finds it. That sends those exchanges' prompts and Claude's replies (less code blocks, tables, links and long
  numbers) to Anthropic. Switch it off, or choose On this Mac for Text generation (Settings › Models), to keep it local.

Anything else leaves only when you turn it on:

- **Pairing a Mac** copies to it your whole browsing-history archive, your Claude prompts with Claude's last reply to
  each, which tab holds each session, and Listening's transcripts (what you and the other side of your calls said, as
  text), about once a minute while both Macs are awake.
- **Choosing TypeSafe** for the relevance filter sends your searches, and the titles, sites and descriptions of
  their results, to TypeSafe. Experimental's own-steps Hey Varnick and Point at the screen send more, listed in
  [Privacy and security](docs/privacy-and-security.md#typesafe).
- **Hey Varnick,** once on, hands each request to a Claude Code session of yours: what you say, and everything that
  session reads and does, goes to Anthropic under your Claude account. It runs with permissions skipped.
- **Choosing an ElevenLabs voice** for Hey Varnick sends every line Varnick speaks to ElevenLabs, and Transcribe
  requests with ElevenLabs sends the audio of each request. The voices installed on your Mac send nothing.
- **Screen access** lets Claude sessions read the window in front, or take a picture of it (which shows everything
  on it, typed text included), which goes to Anthropic with the session, and click, type, drag and resize windows
  for you without asking. A picture of your whole screen includes Varnick's own window and every password field.
- **Messages between sessions** lets a Claude session in one pane send text to another on this Mac, which may act on it with its own
  permissions without asking you. It also lets every custom app you open, or one a session writes and opens, send your own words,
  approvals included, to any session on this Mac ([what stops a website, and what relies on the app](docs/privacy-and-security.md#anthropic-through-messages-between-sessions)).
  The text goes to Anthropic with the receiving session, and so does the sender's project or app name. Turning it on
  also means approving Varnick's channel in this Mac's Claude Code policy (the administrator password, once) and letting Claude Code send Anthropic usage data.
  With **Also between my Macs and hosts** on, the same reaches sessions on your paired Macs that have turned it on, and on your headless hosts once you have approved them from a Mac's Settings, over the link they already use.
- **Automations** start Claude sessions with nobody there to answer a dialog. A run acts with the permissions its
  automation allows, which follow your Skip permissions setting unless the automation says otherwise. You make
  one in Settings, and a Claude session can make one too (Claude Code asks first unless Skip permissions is on).
- **The phone page** is off until you turn it on. Its notifications go through Apple's or Google's push service, which
  sees that a push went and when, never what is in it. It is served to your tailnet only, and has a known weakness:
  on a Mac with the Tailscale app, any program on the Mac can pose as a listed device, so don't serve it on a Mac
  others use or that runs programs you don't trust ([details](docs/privacy-and-security.md#the-phone-page)).
- **A model server** you name gets your searches, your prompts and the text it embeds, and nothing goes past it.

Claude sessions in Varnick's panes can also, with no switch, read what Varnick shows: whether it is up, which tab and pane each window shows, what is over it (the launcher, the
board, Settings, Resources or a card), which has the keyboard, the session board's cards (every session's title, folder, turn and
note), the text on the screen of any terminal pane, other sessions' and shells' too, whatever it shows, and can show a pane's tab or run a command that opens a tab (not the search or the board, which take the keyboard). They can press keys in the launcher or the board while Varnick has the keyboard and you are not typing in
it, but never the ones that end, mark done or restart a session, start one, quit or paste. They can also open a pane beside their own and close
the ones they opened, and a session that reads a page pane is given an address with which it can drive every page in Varnick, logged in as you are
(it has no password and stays up for 30 minutes after the last read, so any program on this Mac can use it meanwhile). They can search your Claude sessions, browsing history and bookmarks as the launcher does, read another session's prompts and
Claude's replies (never tool output), and open what they find as Return does. What they read, history addresses included, goes to Anthropic
with the session. It needs no permission.

Every terminal pane, Claude session and app pane Varnick starts is also given your Mac's ssh agent, as a Terminal
window is, so a session can use its keys for any command it is allowed to run. The voice session always runs
commands without asking, and so does an automation run that follows Skip permissions while it is on, or is set to Skip, so those can use the keys without asking.

Everything Varnick reads, records and sends, and what it lets others do, is in
[Privacy and security](docs/privacy-and-security.md).

## More

- [Guide](docs/guide.md): every feature, its settings and its defaults.
- [Building from source](docs/building.md), and installing the relay on a Linux host.
- [Privacy and security](docs/privacy-and-security.md): what Varnick sends, what Skip permissions, peers, the
  Phone page and upgrades let others do, and how to report a vulnerability.
- [Contributing](CONTRIBUTING.md): how the code is checked and how work is planned. The design is in
  [`docs/adr/`](docs/adr/) and [`docs/problems/`](docs/problems/).
- The varnick.com page is in [`site/`](site/).

## Licence

Varnick is [Fair Source](https://fair.io), under the Functional Source License 1.1 with an Apache 2.0 future
licence ([`LICENSE`](LICENSE)). You can use it, at work too, read and change the code, and send changes back. What
you can't do is offer it, or a fork of it, in a commercial product or service that competes with Varnick. Two years
after each version is released, that version is also yours under the Apache License 2.0, with no such limit.

Earlier versions, up to and including release 2026.10.10, were published under the Apache License 2.0 and stay
under it. `Sources/Varnick/LayaModel.swift` is under the Apache License 2.0 too. Third-party code and models are
listed in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

**Trademarks.** "Varnick" and the Varnick logo are Zabaca's trademarks, and neither licence grants them. A fork
needs its own name and logo; it may say it is based on Varnick.

Copyright 2026 Zabaca.
