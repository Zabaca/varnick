# Privacy and security

Varnick works on your own data, mostly on your Mac, and runs programs as you: on this Mac, on your other Macs
and from your phone. This page says what it reads and sends, and who can make it act as you. It describes the
code as it is; where a statement rests on a design decision, the decision is in [`docs/adr/`](adr/). To report a
vulnerability, see [the end of this page](#reporting-a-vulnerability).

## What stays on your Mac

- **Your Chrome history.** Varnick reads the History of every Chrome profile and copies it into a local archive
  that only grows, with every profile's bookmarks beside it.
- **Your Claude Code transcripts.** It reads every transcript under `~/.claude/projects`, to list your sessions
  and make your prompts searchable, and keeps the last thing Claude wrote after each prompt (cut at 1,000
  characters), which only the search by meaning reads.
- **A copy of a saved-tabs file Varnick could not read.** If `sessions.json` (your open tabs and their prompts) cannot be decoded at launch, wholly or in part, Varnick first keeps a copy
  beside it, `sessions.unreadable-<date>-<time>.json` (none of it read) or `sessions.partial-<date>-<time>.json` (some tabs left out) in `~/Library/Application Support/Varnick/`, with the same
  contents (prompts included), so a later save cannot lose them. Nothing sends or prunes it; delete it by hand when you no longer need it.
- **A search database Varnick could not read.** If `varnick.sqlite` is damaged at launch, Varnick keeps it as `varnick.unreadable-<date>-<time>.sqlite` (with its `-wal` and `-shm` files)
  in the same folder, with everything it held (your history archive and sessions' prompts and replies), and starts a new one. Nothing sends or prunes it; delete it by hand when you no longer need it.
- **What you say and hear, while Listening is on.** It records the microphone and the Mac's system audio and
  writes what it transcribes, on this Mac, to the day's transcript file, and copies that text, never the sound, to
  the Macs you paired (see [Paired Macs](#paired-macs)). The one exception is the audio of a
  spoken request, with Settings › Listening › Transcribe requests with ElevenLabs on (off by default): see
  [ElevenLabs](#elevenlabs).
- **Saved audio, only with Settings › Listening › Save audio on (off by default).** It also keeps the sound itself,
  other people on calls included and the mic while Varnick speaks, as mono AAC (32 kbps) m4a files in
  `~/Library/Application Support/Varnick/recordings/` (layout: the guide's Listening section). They are never sent
  anywhere and Varnick never deletes them: you do. Nothing encrypts them beyond your Mac's disk encryption. Files
  already saved stay when the setting is turned off. Varnick's log says only that saving stopped, with an error
  code, never what was heard.
- **Screen recordings, only when you start one with Record Call (menu bar, `!record` or its shortcut).** macOS's own
  picker asks what to record, and macOS writes what you pick, a window, an app or a whole display, as an mp4 in
  `~/Library/Application Support/Varnick/recordings/<day>/`, beside Saved audio's files. **The file holds the call's sound
  too, other people's voices included:** the Mac's audio without Varnick's own, and the microphone. A whole display
  shows everything on it, notifications, other apps and Varnick's windows with other sessions' text; a window shows that
  window alone. **Nobody else on the call is told**, and the rules on recording people differ by place. The files are
  never sent anywhere, to paired Macs and your phone included (the transcript's two lines about one, a file name and
  two times, travel with the rest of the text), and Varnick never deletes them: you do. They are left out of Time
  Machine. Nothing encrypts them beyond your Mac's disk encryption. **A session can read them**, as it can read any file
  of yours, and can't start one: Panel access refuses `!record`, Return on its row and its shortcut. Only you start a
  recording (what ends it is in the guide's Listening section). Varnick's log says only that a recording stopped, with an
  error code, never what was on the screen. It needs Screen Recording, the same grant as Screen access's (see
  [Screen permissions reach every pane](#screen-permissions-reach-every-pane)), and the microphone.
- **The logins of your Browser panes, copied into Chromium's profile.** At Varnick's Chromium engine's first starts on this
  Mac, every cookie in the store your Browser panes used before they were Chromium's (WebKit's), HttpOnly ones too, is copied into the engine's own
  profile (`chromium-profile` in Varnick's support folder), so a site you were logged into stays logged in in a Chromium
  pane. The copy is checked at a later start and tried again until it shows, at most three times; after the last
  check Varnick stops, and its settings hold a mark that says so. For the check, Varnick writes one cookie of its own, on a made-up
  host that is not a real site, as the last of the copy, and deletes it when the next start finds it, so it sits in the profile
  between the copy and its confirmation (and for up to 180 days if its deletion fails).
  At each engine start until the copy is done, Varnick reads that store through a hidden web view, with nothing shown, and checks the size of its
  cookie file (never its contents); a store that reads empty while its file is large is read again at the next start. A small file in the profile
  folder keeps a count, and, only if the engine refuses that cookie, scrambled (salted, hashed) fingerprints of the
  carried cookies' names and sites, never the names themselves; it is deleted when the copy stops. Whether the
  copy reaches the profile has not been seen working yet. Local storage and IndexedDB are not copied. WebKit's store is
  left where it is, on disk, and Varnick never deletes it. The copy is between two stores on this Mac, never sent anywhere
  (a session reading a Chromium page can use those logins, as [Pages in Chromium](#pages-in-chromium) says). Varnick's log holds counts only, never a cookie's name, value or
  site. Logins that a site keeps only until the browser closes (cookies with no expiry) are kept across a restart of Varnick: while Chromium runs, Varnick gives each such cookie an expiry 30 days ahead through the engine, and again each day, so it lasts 30 days from the last time Varnick ran. Chromium stores them in its profile as it does any cookie, and Varnick writes no copy of its own; a small file in the profile folder lists scrambled (salted, hashed) fingerprints of which cookies it did this to, never their names, values or sites. Logging out of a site, or the site ending the login itself, removes the cookie as before. Your Chrome's logins are not read.
- **Banners, only in the installed Varnick.app, with Settings › Notifications › Show banners on (the default).** A notice (a session that is done, needs you,
  stopped on an error, or sent you a message) is also posted as a macOS banner under Varnick's name. It holds the session's name (and its Mac's name when it runs on another
  one; a session with no name of its own is called "Claude session", with its project's folder name, never its first prompt) and the notice's own line, such as "Needs permission", "Done" or a message's title; never a message's body, a prompt, a reply or any other text from the conversation. Nothing is sent
  anywhere: macOS shows it. **macOS keeps it,** in Notification Center until it is cleared, on the lock screen if System Settings › Notifications allows that for Varnick, in a screen share
  or recording of the display. Varnick asks macOS for the permission once, when the first
  banner would be posted (never at launch), and never again after a refusal; **Focus modes and System Settings decide whether a banner shows.** A banner is withdrawn when its notice goes,
  and Varnick withdraws what the last run left when it starts. Clicking one brings Varnick forward on that session. A copy run from a checkout never posts or asks. Turning the switch off takes
  down the banners that stand; the name in a banner is the one the board shows, so a name you would not want seen is a reason to turn it off.
- **Varnick's own crash reports.** When Varnick crashes, macOS itself writes a report to `~/Library/Logs/DiagnosticReports/Varnick-<date>.ips`; Varnick does not write it. At the next launch, with
  **Settings › Offer to report a crash** on (the default), Varnick reads, once and on this Mac, the newest such report written since the previous launch (on the first launch of a version that has
  this, within the last day, since there is no previous launch to go by; never one older than 14 days) to offer a summary of it
  ([Reporting a problem or a crash](#reporting-a-problem-or-a-crash)). It remembers, in its settings, only the date of the newest report offered and the time of the last launch. It never copies,
  moves or deletes the report, and with the switch off it does not read the folder.
- **Teammates, as far as a transcript has been read.** To say whether a session's teammates are still working, the relay that answers another
  Mac or the Phone page, and on a headless host also the minute timer that runs its automations, keeps, for each transcript it read for that, the teammates' names and task descriptions, when each was last sent
  work and last idle, and the transcript's path and last 64 bytes read, in `teams/` in Varnick's support folder (on a headless host, its
  state folder), readable by your account alone. Nothing of it is sent anywhere. Files not written for 30 days are removed as new ones are
  made.
- **Pictures of the screen.** When it reads a window from a picture, the picture is never written to disk,
  logged or sent.

## What leaves your Mac

Out of the box, four things:

- **Requests to the pages in your history,** one each and without cookies, to read and store each page's own
  description. They go to the sites you visited.
- **Model downloads from Hugging Face,** when you ask, at fixed revisions.
- **A daily check for a newer build,** in the downloaded app only, to GitHub ([Updates from GitHub](#updates-from-github)).
- **Session summaries and titles,** on by default, in the background, while Semantic search is on: with Claude Code as Text generation (the default for a
  new install) the prompts and replies of each block of a session go to Anthropic, under your account and on your plan
  ([Anthropic, through Text generation](#anthropic-through-text-generation)). Settings › Search turns it off, and Text generation On this Mac keeps it local.

A fifth goes with the Claude sessions you start, which have no switch to refuse it: they can read what Varnick shows and search your sessions and
browsing history through it, and what they read goes to Anthropic ([Anthropic, through Panel access](#anthropic-through-panel-access)).
Everything else leaves only when you turn it on.

### Updates from GitHub

The downloaded app (never a checkout, which makes no such request) asks GitHub once a day for one small file, the newest release's
`appcast.xml` (`https://github.com/Zabaca/varnick/releases/latest/download/appcast.xml`). The request carries no cookie, no query and no
profile of your Mac: GitHub sees your IP address, as it does for any request, and a user agent of Varnick's name and version and Sparkle's
version (`Varnick/<version> Sparkle/<version>`). `SUEnableSystemProfiling` is off, so Sparkle sends no hardware or system details.
Sparkle asks at the second launch whether to check automatically; the answer, and **Settings › Updates**, turn the daily check off, and
**Check for Updates…** in the menu bar menu still checks when you ask. Nothing downloads until you choose Install in Sparkle's window,
and that download, of `Varnick.zip`, is from GitHub too. [Updates install a new app](#updates-install-a-new-app) says what that trusts.

### Reporting a problem or a crash

Varnick sends nothing about a problem or a crash. Both ways below end in your browser, on a GitHub page you can edit, close or submit; what leaves your Mac is what you submit there, to GitHub,
under your own GitHub account, in the public issue tracker of `Zabaca/varnick`, where anyone can read it. Varnick makes no request to GitHub for either.

- **Report a Problem…** in the menu bar icon's menu opens `https://github.com/Zabaca/varnick/issues/new` in your default browser with the bug form's first three fields filled in: **the Varnick
  version** (the installed app's version and build and its commit; a copy run from a checkout names its commit, and "with changes" if it was built with uncommitted ones), **the macOS version**
  and **the Mac model** (for example `Mac15,14`). Nothing else is filled in: no user or Mac name, no project or session, no log and no settings. You write the rest and submit it on GitHub yourself.
- **A crash report, offered once.** At the first launch after a crash, if macOS left a report of Varnick's own (`~/Library/Logs/DiagnosticReports/Varnick-*.ips`, written since the previous
  launch and after the last one offered), Varnick asks whether to open a prefilled issue and **shows you the whole text first**, in a box in the question, with the title. It opens the page only on **Open Issue**.
  **Not Now** and closing the question both end the offer for that report: Varnick stores only the report's date to know that. A crash that happens again rewrites the same report
  (macOS updates its file), so the next launch asks about it afresh, as a new crash. A check box in the question, and
  **Settings › Offer to report a crash**, turn the offer off for good (the offer is on by default because it does nothing but ask; nothing is read or shown with the switch off).
  What the summary holds: the exception type and signal, the termination line, up to eight frames, the first being the first in Varnick's own code (frames of the runtime and of the system's exception handling above it are skipped; for an uncaught exception these are the exception's own backtrace, and with none in Varnick's code, the first eight), each the image's name, the symbol and its offset, or the offset alone, and the
  versions the crashed run had (Varnick's, macOS's and the Mac model). It is cut to 1,400 characters, plain ASCII, and the whole address to a size GitHub accepts. **What it never holds:** a file
  path other than one inside `Varnick.app` (every other path, the home folder's included, is replaced by `<path>`), your account's short and full name, the Mac's name (each replaced by
  `<user>`), the report's own list of loaded libraries and their paths, its application-specific messages (which can hold file names), the process list, a prompt, a session or a project name.
  The scrub is applied again to the finished text, so it does not depend on macOS having already hidden your folder name in the report (it usually has).
- **Nothing is sent automatically, ever.** There is no crash reporter, no background upload and no account. Whether the summary is clear of private names is the scrub's job and your reading of the box
  before you press Open Issue; a third-party library's name in a frame is the one thing that comes from your Mac that the scrub cannot know is private, and you see it too. Reading the page on
  GitHub, the issue templates and what the forms ask: [`.github/ISSUE_TEMPLATE/`](../.github/ISSUE_TEMPLATE/). A security problem is reported privately instead ([the end of this page](#reporting-a-vulnerability)).

### Paired Macs

Between Macs you have paired, Varnick copies, for Recent and search:

- **Your Claude prompts,** with each session's folder, title and agent, and the last thing Claude wrote after each.
- **Which tab holds each session,** and the tab's name if you gave it one.
- **Listening's transcripts,** the text only and never saved audio: each Mac copies the day files of the Macs paired with it, once a
  minute while both are awake, into a folder named for that Mac inside its own transcripts folder. That is what the other side of your
  calls said, and what you said, on every paired Mac, and a Claude session there that reads it sends it to Anthropic as one on the Mac
  that heard it can. A copy goes one hop, from the Mac that heard to the Macs paired with it. Your phone and your headless hosts get
  none. A day you delete on the Mac that heard it goes from the copies at the next pull.
- **Your whole browsing-history archive:** full page addresses, titles, the names of your Chrome profiles, visit
  counts and last visits, the terms you searched, and each page's description.

The other Mac keeps them (the transcripts' copies go at the next pull) until you remove it from the peer list (or it removes this one). Pair only Macs you
would show that history to.

### TypeSafe

Choosing TypeSafe for the relevance filter is consent to send what a feature backed by it needs, Varnick's own
panel and the names of your sessions and projects included. To keep things private, set the filter to **On this
Mac** or leave it off (it is off by default): then none of this happens.

- **Searches.** Each search, with the title, site and page description of up to 20 results. Never full addresses
  or tags.
- **Hey Varnick, with Varnick's own steps on** (Settings › Experimental; off by default, and Hey Varnick then goes to the voice session instead, below). Two calls. The text you say after "Hey Varnick" goes to TypeSafe's Jev, with today's date and time and
  **a list of your projects**, to decide what you mean: the time, something Varnick can't do, the screen, which project
  and which time it names, whether only your own things can answer it, and which of its words to search for. Each
  project in the list (up to 40, most recently used first) has its folder name, its other names (from its git remote
  and the title of its `CLAUDE.md` or README), a one-line description from its README or `CLAUDE.md` (cut to 120
  characters), its last three session titles and when it was last used; the list is sent twice in the call, once to
  choose among and once to refer to. Your paired Macs' projects go by folder name and session titles only. Then the
  same text goes again in a second call, with
  today's date and where this week started, and for each row Varnick found: its kind (page, bookmark or Claude
  session), title, site or the session's folder name, when (its weekday and part of the day, such as "Monday
  evening, 2 days ago", for the past week), and its own description or a session's prompts, cut to 300 characters.
  That is the top 20 pages, as a typed search sends them, and up to 3 sessions, which a typed search never sends.
  Never an address or a paired Mac's name. A time window's hours are worked out on this Mac from the label chosen.
  Both calls start before you have quite finished, so words said so far may be sent and then discarded. If TypeSafe
  doesn't answer in time, the first call's questions go to Text generation instead (below).
- **Point at the screen** (Settings › Experimental; off by default, and only with Varnick's own steps on). A request about the screen also sends the title of the window in
  front and, for each of its first 255 elements, the label, kind, nearby text and whether it is dimmed. That is
  the window's visible text, not only the text near its controls: a message list's subjects and senders, an open
  mail's body, a page's text in Safari, a file's name in a tab, the account's name in a sidebar. With Varnick's
  window or the launcher open and in front, it is read first like any window, so its session titles, folders, projects, agents,
  Macs' names, page titles and sites go too, and so does the text of a page in a Browser pane ([Pages in Chromium](#pages-in-chromium) says when Chromium's is readable). A terminal pane's text is not among them. The
  elements never hold what is typed in a field, and a password field is not read.
- **Short lines read from a picture.** If the elements don't have the thing, or the window is a Chrome page, and Screen
  Recording is granted, a picture of that window alone is read for text on this Mac, and its short lines go too: at most 6 words and
  60 characters each, at most 150, with no positions. Lines inside a field the elements find (a native one, or a
  web page's in Safari or an Electron app) and inside the field with focus are dropped. **A field Varnick can't
  place is not, so typed text of 6 words or fewer there may reach TypeSafe:** a Chrome page's field, a canvas
  app's, a remote desktop's or a virtual machine's, one past the limits of the read, or one that moved before
  the picture was taken. Don't use this with a password or other secret typed in such a field (ADR 0021).

None of this goes to a model server.

### ElevenLabs

Saving an ElevenLabs key under Settings › Models › Keys lets Varnick ask ElevenLabs for your account's voices, when
you save it and whenever Settings › Listening opens; that request carries only the key. Choosing one of those
voices in Settings › Listening › Voice is consent to send every line Varnick speaks to ElevenLabs. To keep the
lines private, leave the voice on one installed on this Mac, which is the default: then no line is sent.

- **What is spoken.** The text of each line, with the voice's id and the key. An answer names pages, sites,
  page descriptions, session titles and folders, and what your prompts said, and can repeat words of your request.
  The fixed lines ("I couldn't answer that.") go too. Never audio from your Mac, or the rows themselves except as
  an answer repeats them.
- **The warm-up.** When "Hey Varnick" is heard, Varnick asks ElevenLabs for the chosen voice, to have the
  connection open when the answer is spoken. It carries the voice's id and the key and nothing of yours.
- **The fallback.** When ElevenLabs fails, is slow or can't be reached, the line is spoken again in the installed
  voice you chose before, on this Mac.
- **The key** is kept in the macOS Keychain and goes only to ElevenLabs, in a request header, and no redirect is
  followed. Varnick never reads it from the environment or a file, and never logs it or what it speaks.

Settings › Listening › **Transcribe requests with ElevenLabs** is a second, separate consent, off by default and
kept per Mac. With it on and a key saved, the audio of each spoken request is also sent to ElevenLabs' speech to
text (Scribe v2), and Apple's transcriber on this Mac still runs on it, whose text is used when Scribe's is slow,
fails or can't be reached.

- **What you say.** The audio of a request, as you say it. At this Mac that is the line holding "Hey Varnick" and
  each line after it until "over", and in Voice mode every line the microphone hears that becomes a request: so
  anything else the microphone heard in those seconds goes too, a passenger or a television included. On your
  phone, with Voice mode on a Mac that has the switch on, it is every stretch of speech the phone sends from Start,
  which is everything said since then that the Mac has not yet taken, a radio or the car's speakers included. The
  Mac holds the last minute of its microphone in memory for this, only while the switch, a saved key, Listening and
  Hey Varnick are on and the voice session answers, and drops it when any goes off; it is never written to disk.
- **What is never sent.** Anything before "Hey Varnick" at this Mac (the audio of that line is cut from the word "Hey"), the Mac's own audio (what its speakers play),
  and Listening's transcript of your day. Listening's transcript stays Apple's text and stays on your Macs.
- **The names.** The list in Settings › Listening › Names to listen for, and "Varnick", go with each piece of audio
  so Scribe listens for them.
- **ElevenLabs keeps it.** ElevenLabs keeps request data under its privacy policy, and turning that off (zero
  retention) is for enterprise customers only, so your plan can't. It is billed by the second of audio sent,
  silence included, from your plan's monthly allowance, which spoken answers also use.
- **The key needs the Speech to Text permission** as well as Text to Speech and Voices Read. Without it, or with an
  empty allowance, Apple's text is used and the note under the switch says why.
- **Not logged.** The log holds which text was used, why Apple's was if it was, and how long each took. Never the
  audio, either text, a name from your list or the key.

### Anthropic, through Text generation

Text generation writes Hey Varnick's answers when Settings › Experimental › Answer with Varnick's own steps is on (otherwise the voice session answers, and nothing here is used). Choosing **Claude Code** for it (Settings › Models; the default for an install that never chose) is consent to send what it
needs to Anthropic, under your own Claude account and on your plan. Hey Varnick is off until you turn it on, and its
setting says so; nothing is sent before that. To keep the text on this Mac, choose **On this Mac**. An install that
already answered with it stays there when it upgrades.

- **What you say.** The request after "Hey Varnick", cut to 1,500 characters.
- **The decisions,** when TypeSafe isn't used (the relevance filter is On this Mac or off, or no key is saved) or doesn't
  answer in time: the same questions as TypeSafe's first call, as one prompt, with today's date and time and the list
  of your projects above. With Claude Code that goes to Anthropic, with a server to the server, and with this Mac's
  model nowhere.
- **The judging,** when the relevance filter is on TypeSafe and there is no key or TypeSafe doesn't answer (or the route's
  call to it already failed in the same request), or the filter is off: the request and today's date with the same rows
  TypeSafe's judge gets, up to 20 pages and 3 sessions (kind, title, site or folder, when and description or prompts, cut
  to 300 characters), as one prompt to decide which help. With Claude Code that goes to Anthropic, with a server to the
  server, and with this Mac's model nowhere. **With the filter On this Mac it never does:** if its model isn't ready, the
  top results are read unjudged, and nothing is sent.
- **The results it reads,** for the answer: each one's kind, title, site or folder, when (its weekday and part of the
  day, how long ago), and description (cut to 300 characters), and for a Claude session its prompts, your paired Macs'
  too. With them go today's date and where this week started, so "this week" is answered right.
- **Session summaries and titles** (Settings › Search › Session summaries, on by default, and only with Semantic search on; ADR 0050, 0051), in the background
  rather than for a request. For each block of six exchanges of a Claude session, this Mac's and your paired Macs', the prompts and
  Claude's replies, less fenced code, tables, links and numbers of five characters or more, cut to 3,500 characters, with the session's
  title, go as one prompt to write a sentence or two on what the block is about. With Claude Code that goes to Anthropic and counts toward
  your plan, 12 blocks at most in a sync, the sessions used last first; with a server it goes to the server; with this Mac's model nowhere.
  It is written only by the writer you chose: when Claude Code can't answer, no summary is written, and nothing waits on it. The sentence
  is kept in the local database and embedded like an exchange.
  **Titles** go under the same switch, to the same writer, with the same cleaned text: for a session of this Mac's that has no ⌘⇧R name, no
  /rename name and no title from Claude (which a session started with an agent never gets), one block of it (its
  latest full block, or its first) goes as a prompt to write a few words naming the session, again when another block of six exchanges
  completes, 6 sessions at most in a sync, before the summaries. Nothing is sent for a session that has a name, and nothing beyond what the
  summaries send; with Claude Code those calls count toward your plan too. The title is kept in the local database, and your paired Macs read
  it as the session's title, as they read any other. Titles are never logged.
- **What Claude Code itself sends** with a call: your account's token, and device and account ids in metadata, as a
  pane's Claude does.

It never sends your Claude settings, hooks, plugins, CLAUDE.md or memory, a `.env`, tools or files, nor the working
folder, the OS or the date that Claude Code would add (a filter drops them); the only date is the one in Varnick's own
prompt, above. Nothing is saved as a transcript, so a call is not a session: it is on no board and in no search. Each
answer counts toward your plan's usage limits.

The call runs through a copy of Bun inside the app, driving your own `claude` with the environment your login shell
builds, as a pane's does. Varnick reads that environment once per launch, keeps it in memory, never logs or writes it,
and gives it only to Bun and `claude`. It holds whatever your shell exports, other services' tokens included, as a
pane's Claude does; the model has no tools to read it back. An `ANTHROPIC_API_KEY` in it is removed, so your plan is
billed and not a key. When Claude Code can't answer or is slow, this Mac's Gemma writes the text if you have installed
it, and nothing is sent for that.

### Anthropic, and a search provider, through Answer from the web

Settings › Experimental › **Answer from the web** (off by default; shown, and used, only while Answer with Varnick's own steps is on; it needs Hey Varnick, the relevance filter on
TypeSafe with a key, and Claude Code found and logged in) answers what your pages, bookmarks and Claude sessions can't,
such as when a shop opens, from the web. Turning it on is the consent: there is no prompt per request. A request goes
to the web when nothing Varnick found helps answer it, or when the writer finds what it found too thin and no
session was read. A request that names one of your session folders, or is only a time ("what did I do last week"), never goes.

- **What goes to Anthropic,** through your own `claude` on your plan: the request after "Hey Varnick", cut to 500
  characters, with today's date and time and your Mac's unit system, in Varnick's fixed prompt. **Nothing about what
  Varnick found:** no row, kept or not, no title, folder or project name, no screen text.
- **What goes to Anthropic's search provider:** the search words Claude writes, sent by Anthropic. Claude Code's search
  tool is described as US only, so elsewhere the search may be refused.
- **What Claude Code itself sends** with a call, as above.
- **The one tool** is WebSearch, which runs on Anthropic's side. There is no tool that reads your files, the shell
  environment or the Mac, and none that fetches pages from your Mac.
- The call is not a session: nothing is saved as a transcript. Each answer is two or three model turns and a search,
  and counts toward your plan's usage limits.
- Varnick speaks a sentence or two naming where the answer came from, and writes them to today's transcript. It does
  not log the request, the prompt, the search words, the reply or the answer.

### Anthropic, through Automations

An automation (Settings › **Automations**, which every install has) starts a Claude session on a cadence, with the prompt you
saved. It is a session like one you type: its prompt, what Claude reads and the transcript go to Anthropic on your plan, and are
kept in Claude Code's own folders on this Mac. Nothing else leaves because of it. A run never gets Screen access's or Panel access's
tools, so what those send is not sent. Each run is at least one model turn and counts toward your plan's usage limits; nothing
caps how many a day's cadence adds up to beyond its 15-minute floor and one run of an automation at a time. The automations
(names, prompts, folders) are in `automations.json` in Varnick's support folder, and what became of each run (its state, the prompt it
started with and its conversation's id) in `runs.json` beside it; both are owner-only and are not sent to paired Macs or the
phone; a run's tab is listed to them marked as a run nobody opened, which other Macs keep out of their lists and the phone lists under Runs, with the automation's name as its title.

An automation kept on a headless host (Settings › Automations, a section for each) is saved on that host over ssh, from any Mac it lists: its name, prompt, folder, cadence and permissions are in `automations.json` there, and what became of its runs in `runs.json`, both owner-only in the relay's state folder, and the prompt goes to Anthropic from that host with the session. The host fires it from a systemd timer that runs its relay once a minute (added with the installer's `--automations`); nothing else is resident.

A Claude session you start can also list, make, edit, switch and delete automations (below). A session that lists
them sends every automation's name, prompt, folder and cadence to Anthropic with the rest of that session, as anything else it reads
in the conversation; the tools send nothing else, and the list never leaves this Mac but through that session.

### Anthropic, through the Voice session

Every "Hey Varnick" request goes to a Claude Code session of yours in Home, out of sight until you open it (the default; Settings › Experimental ›
Answer with Varnick's own steps turns it off and answers the older way, above). It is a session like one you type, so everything it reads goes to
Anthropic on your plan with it, and the transcripts are kept in Claude Code's own folders on this Mac and are found by session search like any
session's:

- **What you say after "Hey Varnick",** with a line in front of every request that gives today's date and time, whether it was said on this Mac
  or from the phone, and the unit system (US or metric), and asks for a short spoken answer.
- **Whatever the session does for the request:** the files it reads, the commands it runs and their output, the pages it fetches, the web
  searches it makes (Claude's search words go on to Anthropic's search provider), and pictures of your screen when it uses Screen access's
  `look` with a picture, which it can with the screen tools on.
- **What its search tool finds.** The session can search your history, bookmarks and Claude sessions through Varnick, which answers up to 20
  pages (title, site, address, when, and a description) and 3 sessions (title, folder, when, prompts cut to 300 characters, the conversation id and,
  for one on this Mac, the transcript's path, or the paired Mac's name). Nothing is filtered or judged first, so rows that do not help go too.
  The tool is listed for sessions started as the voice session, until they are opened, and the app refuses a call from any other pane; a pane id is not a
  secret, though, so any process on this Mac that knows the voice session's pane id and can open Varnick's socket could call it.
- **The first request and its hint are saved as the session's prompt** in `sessions.json` in Varnick's support folder, with the session's record, as any
  session's first prompt is. Later requests are in Claude Code's transcript only.
- **Each request counts toward your plan's usage limits;** it is at least one model turn, and a session is kept until 10 minutes after your
  last request.
- **A listed device sees the session's requests and answers.** When Voice mode opens on a Mac's Phone page, the Mac reads the transcript of the Voice session its next request would continue
  and sends that page the requests it holds (the hint taken off) with the last text Claude wrote for each, the newest that fit a total (sent oldest first), which includes what
  you asked at the Mac by Hey Varnick. Any device on the Mac's device list can ask for it (`voiceExchanges`; ADR 0043's amendment of 2026-10-31); nothing else
  can: a paired Mac and a headless host are refused. It goes over the tailnet to that page and is not kept there. A device could already open the session's
  terminal through Needs you, so this is no new kind of reach, but it is a way to read the desk's questions from the phone: remove a device you do not trust
  from the list.

Nothing of a spoken request goes to TypeSafe, and Text generation, the relevance filter's part in a spoken request, Answer from the
web and Point at the screen are not used for it. The Voice session needs Hey Varnick on (for Voice mode on the phone too: nothing runs with permissions skipped on a Mac whose user never turned it on) and Claude Code found and logged in, and
Claude Code's one-time warning for skip-permissions mode accepted; when one is missing Hey Varnick says so and the setting shows it beside Hey Varnick, and
nothing falls back to Varnick's own steps, so nothing is sent by another route.
What the session does is shown in its tab (Settings › Listening › Show beside Hey Varnick, its Needs you notice, or, on a device you have added, that Mac's Phone page, which lists it in Open tabs from its first request until it ends, marked as the Voice session and as running with permissions skipped: the device can watch it, and Take over to type into it, which makes it yours and ends its time as the Voice session; it is listed to your added devices only, never to your other Macs); Varnick's log says only how long a
request took, whether the session was started or reused, and how it ended, never a word of the request, the answer or what Claude did.

### Anthropic, through Screen access

With Screen access on (off by default), the Claude sessions started or restarted after you turn it on can read
the window in front, or one they name. What they read goes to Anthropic with the session and stays in its
transcript on this Mac: the window's title, its first 255 controls' label, kind and nearby text and, for a
window that lists nothing or a Chrome page, its short lines read from a picture (the same limits as above), and
which control has the keyboard focus, by its id or its kind ("a text field that isn't listed", "a password
field"), never its label or what it holds. The same caveat holds: typed text of 6 words or fewer in a field
Varnick can't place may be among the lines. Nothing on this path goes to TypeSafe. Varnick's own windows are never
read.

A session can also ask for a **picture** of the window (`look` with `picture`, or one area of it). A picture shows
everything on the window, including what you typed into a field, which the listing leaves out, and it goes to
Anthropic with the session and stays in its transcript on this Mac. Varnick paints black the password fields it
can see before it sends the picture. It can't see one where the app doesn't report it (a Chrome page whose tree
is hidden, a canvas app, a remote desktop, a virtual machine), in a window with more controls than it reads,
where an app shows a password in a plain field ("show password"), or in a field that has no frame, and those
show. The reply says when it reached only part of a window. The picture needs Screen Recording. Varnick's log
holds its kind, pixel size and byte count, never what it shows. If you don't want what is on a window sent to
Anthropic, leave Screen access off, or close the window first.

A session can also ask for a picture of **every display, or of one** (`look` with `screen` or `display`, or one area
of them). **Nothing is hidden in it.** It shows everything on those displays: Varnick's own window, with other
sessions' text, whatever you typed, and every password field, because Varnick reads none of the windows on a
screen and so can't find their fields to paint black. It goes to Anthropic with the session and stays in its
transcript on this Mac. The reply says nothing was blacked out. It needs Screen Recording. The log holds the number
of pictures and each one's kind, pixel size and byte count, never what they show. If you don't want your screen sent
to Anthropic, leave Screen access off, or close what you don't want seen first.

### Anthropic, through Panel access

Panel access has no switch (ADR 0031's amendment of 2026-10-17 says which sessions have it), so a Claude session you start in a
Varnick pane can, with no setting to refuse it, through Varnick itself (ADR 0031):

- **read the screen of any terminal pane, secrets included,** other sessions' and shells' too, which goes to Anthropic with the session;
- **read the session board and what Varnick shows;**
- **change which tab Varnick shows and press keys in the launcher or the board,** while Varnick has the keyboard and you are not typing in it;
- **search your Claude sessions, browsing history and bookmarks, read other sessions' prompts and Claude's text, and open what they find,** which goes to Anthropic with the session (below);
- **open panes beside its own:** a terminal, a Claude session that draws on your Claude subscription, a custom app whose code runs outside
  Claude Code's permission checks, a page that loads with your cookies for that site, or a file, and close the ones it opened (the limits are below);
- **start a Claude session in any of your projects, or in Home, in a new tab of its own** (`tab_open`): a repository under Settings › Claude › Project folders, or Varnick's Home folder on this Mac (where your own files and agents are, which go to Anthropic with what that session reads, as they do for a session you start there), behind your work, on your Claude subscription,
  with your Skip permissions setting only when the session that opened it was itself started skipping permission checks. Varnick reads that session's name, and the opener's, from the small file Claude Code keeps
  for each running session, and tells the new session who opened it, adding the opener's name, session id and project to its system prompt, so they go to Anthropic with it;
- **list the projects of any of your machines, and start a session on another one** (`project_search`, and `tab_open` with `machine`): the names and paths of a paired Mac's or the headless host's projects, with whether
  its Claude Code trusts them, go to Anthropic with the session that asks, as file paths on this Mac already do. The new session runs on that machine, in a project its Claude Code has trusted, on your Claude subscription,
  skipping permission checks only when Skip permissions is on on this Mac and the session that opened it was itself started skipping them, whatever the other machine's own setting says. Opening a tab there needs messages both
  ways (Also between my Macs and hosts on, and that machine ready), and the new session is told which session opened it and the name of this Mac, which goes to Anthropic with its system prompt. A listed device cannot start sessions this way;
- **mark Done a tab it opened with `tab_open`** (`tab_done`), as your own Done would: every pane in it closes, with what runs in them, and it goes to Completed, where ↩ reopens it. Only a tab you have not used:
  a click, a key, a pane you added or focused, or a take over on the phone or another Mac makes it yours, and so does reopening it. It is refused while a session in it works, has background work or waits on you.

The same holds in a tab that the phone or another Mac is driving: a session there can read every terminal screen, the board, and what this
Mac shows, search and read sessions, and open panes in the tab for that machine. It
cannot press keys, change what Varnick shows or open a found result beside its own pane for that machine, and a plain `find_open` there still opens on this Mac's screen (a tab brought up or reopened, or a page in the default browser) where that user is not looking.

What they read goes to Anthropic with the session and stays
in its transcript on this Mac: whether Varnick is shown and has the keyboard; what it shows, with the names and kinds of
the tab and panes in it (the session board's selected card, Settings, or the Restart Varnick or Quit card when one is up; a session can't answer either card);
and which of those has the keyboard, and each tab window, by the display it is on and the name and kind of the tab it shows. Each of Varnick's windows is titled with the name of the tab it shows ("Varnick" when none), which no window draws; any app you have given Accessibility or Screen Recording, and a screen-share window picker, can read it. They can also read **the session board** (`board_read`): for every session
it lists, on this Mac or a paired one, the title (which can be a prompt's first line or a name you gave it), the
folder, the Mac, the turn and how long, any background work and the card's note. Before it answers, the read asks each
paired Mac and headless host what is open on it (the same request Varnick's own panel makes, over the same link), unless
they were asked in the last few seconds, and waits up to 5 seconds; a machine that does not answer in time is named in the reply. They can also read **the text on the screen of any terminal pane**
(`pane_read`): another session's, a shell's, or their own. That is whatever the terminal shows at that moment, as
you would see it: a session's latest exchange, a command's output, a secret that was just printed or typed where it
echoes. Only the live screen is read, wherever you have scrolled to, and anything that scrolled off it is not read, and a pane showing a card of a session another Mac
controls gives the last screen the card holds. A file gives its kind and title only, except a **page** (a Browser pane, a custom app or Scratch,
all drawn by Chromium: [Pages in Chromium](#pages-in-chromium)): its read gives the page's address and the address of its DevTools endpoint (CDP, on
127.0.0.1 with no password), which can do more than that one page (see Pages in Chromium). The endpoint is served
only after such a read, for a limited time (ADR 0048), but while it is served any program on
this Mac can reach it. All
of it goes to Anthropic with the session. The search field's mode (the session list, a prompt, a `?` search or a `!`
command list) and whether it is empty are read, never what is typed in it. Nothing on this path goes to TypeSafe.
It reads no window through Accessibility and needs no permission. Varnick's log holds the tool, the outcome's kind, a count of lines and the time, never a name, a title or a screen's
text. Reading a pane's screen resizes, writes to and focuses nothing in it. What a terminal shows can't be kept from a
session: keep a secret off a screen while a session is running.

A session can also change what Varnick shows (`show`): a pane's tab, or a
`!` command (`!transcript`), the same changes your keys make. It never shows, hides or pins
Varnick, never takes the keyboard from the app you are in, never turns on Listening (`!listen` is refused), and is
refused while Settings or a dialog of Varnick's shows and for two seconds after a key you pressed in Varnick.

A session can also press keys in Varnick (`keys`): text and key combos for the launcher's search or the session board, sent inside Varnick
to its own key handling, as your keys go. Nothing is sent to another app and no permission is used. It works only while
Varnick has the keyboard, never brings it up, and stops at once when you type in it. It never presses the keys that end,
mark done or restart a session, Varnick's shortcuts that work anywhere, quit, paste, or Return where it would start a Claude
session, turn on Listening or open a page. Varnick's log holds the tool and counts, never the keys.

A session can also search your Claude sessions, browsing history and bookmarks (`find`), read another session (`session_read`) and open what it finds
(`find_open`), with no switch. `find` ranks as the launcher's search does, on this Mac, from this Mac's index and your paired Macs' copies. It answers
up to 20 sessions (each with its name, folder, Mac, agent, first and last use, tab and standing, the pane here that is on it, an excerpt of a prompt or
of the exchange that matched, and its conversation id) and up to 40 pages and bookmarks (each with its address, title, site, last visit, the Mac that
alone visited it, an excerpt, and its description, the History title when it differs and the search terms that led to it, cut to 300 characters).
`session_read` gives a session's prompts and everything Claude wrote in text, never a tool call, a tool's output or thinking, so a command's output or a
file a session read is not in it; a paired Mac's session gives the prompts it sent and Claude's last reply after each, cut to 1,000 characters.
**All of it goes to Anthropic with the session and stays in its transcript on this Mac, your browsing history's addresses and titles included.** Chrome
profile names and bookmark folders are not sent. Nothing goes to TypeSafe: a page is ranked by words and meaning and never judged for relevance,
so the relevance filter's model is not loaded for it. A session's own raw transcript was always readable by its file tools; these tools add the
ranking, your paired Macs' sessions, your history and the tabs. `find_open` can start a Claude session on your plan, bring a tab to the front while the
Varnick is up (as Return would), and open a page in your default browser, which loads it with your cookies for that site, behind the app in front,
or in a Browser pane beside the session. It opens only a page that is in your history or bookmarks. Varnick's log holds the tool, the outcome's kind,
counts and the time, never a query, a name, an address or a conversation id.

Those sessions (not the voice session) can also open a terminal, a Claude session, a custom app, a page
or a file beside their own pane, in their own tab on this Mac, close the panes they opened until you first use one, and mark Done a tab they opened with `tab_open`, on this Mac or another of your machines, until you first use that. They read
nothing more than the tools above let them, but opening a pane is not free of risk: a custom app they open runs that app's code
outside Claude Code's permission checks, a page they open loads in Varnick's browser with your cookies for that site, and it can be driven by any program on this Mac while its endpoint is served ([Pages in Chromium](#pages-in-chromium)), and a Claude session
they open draws on your Claude subscription. Whether it skips permission checks is in the guide (Panel access); the limits are in
docs/agents/where-it-breaks.md (Panel access). Varnick's log holds the tool, the kind of pane, the outcome and the time, never a prompt,
an address or a path.

### Anthropic, through Messages between sessions

Settings › Claude › **Messages between sessions** (off by default; ADR 0031's amendment of 2026-11-07) lets a Claude session in a Varnick pane send text to another Claude pane on this Mac, with Varnick's `send` tool. Varnick delivers the
text through a Claude Code channel it loads into each pane while the switch is on, and nothing outside your own machines can send one.

- **The text goes to Anthropic with the receiving session,** as any text a session reads does, with the sending pane's id and its project's folder name (Home for the home folder). The sender's copy was already sent with its session.
- **A message steers the receiver.** It runs as that session, with that session's permissions, and the receiver is told it is a request from another of your sessions, never your approval for something that needs you.
  A session that asks before its tools cannot send to one that skips permission checks; a session that skips them can still steer another one that skips them, as `SendMessage` already lets it, so a page or a file
  read by one skipping session can reach the others. One pane sends at most 10 messages a minute, so two sessions that keep thanking each other stop.
- **It reaches Claude sessions in Varnick's panes on this Mac,** and, with **Also between my Macs and hosts** on, on your paired Macs that have it on and are ready and on your headless hosts that you have approved from this Mac's Settings. Not the voice session, a run, a terminal, a page, an app, a file or a session that is not running.
- **Also between my Macs and hosts sends the text over the link the Macs already use** (SSH, the same one that carries the board), to the Mac that hosts the target, with the sending pane's id, project and Mac name and whether it skips permission checks. Each Mac turns it on itself: turning it on here only asks the others, with a notice in their menu, and a Mac that has not turned it on is skipped. The receiving Mac trusts the sender's facts as it trusts any request from a listed Mac, so a session misled on one Mac can steer the skipping sessions of every ready paired Mac. A listed phone or other device cannot send one. Nothing is held for a Mac that is asleep, and nothing goes through a third party but Anthropic, with the receiving session.
- **Turning it on changes Claude Code's setup on this Mac, each step on your press of a button.** **Approve** adds one file of Varnick's to Claude Code's machine policy (`/Library/Application Support/ClaudeCode/managed-settings.d/`), behind the
  system's administrator password dialog; it changes none of the entries already there, lists Varnick's channel and Anthropic's own approved channel plugins (a policy list replaces Anthropic's), and **Remove approval** takes it out.
  **Allow** changes one value in Claude Code's own settings file (`DO_NOT_TRACK` set to `0`, or one of the other two tracking settings removed): Claude Code then sends Anthropic usage data and fetches its feature switches, which
  it does not while those are set. A user who keeps usage data off cannot have messages. The approval names a plugin, not its code: any plugin folder named `varnick` loaded with both flags passes, which adds no reach to
  whoever can already start `claude` on this Mac.
- **A headless host's session can answer, and reaches only the sessions that messaged it.** With the switch on, a session on a host can push text into a Mac session that sent it a message, for as long as that Mac session is open: it never sends first, a Mac takes the message only for a pane that addressed that host, and the skip rule holds both ways. The host's answer waits in the host's outbox until the Mac collects it over the same link (one request held open for up to 20 s while a Mac pane has messaged that host, so one more SSH channel is held on the connection the Mac already shares with it), and is taken back and refused if no Mac takes it within 5 s. A host session misled by what it read can steer a skipping Mac session that is in a conversation with it. A listed phone or other device cannot send or collect one.
- **Setting up a host changes the host, each step on your press.** **Allow** makes Claude Code on the host send Anthropic usage data and fetch its feature switches, which it does not while its settings turn usage data off (a host that keeps it off cannot have messages). **Approve**, **Update** and **Remove approval** run one fixed command on the host, over the link the Macs already use, through `sudo -n`: where the host's account uses sudo without a password, one press adds Varnick's one file to the host's Claude Code machine policy (`/etc/claude-code/managed-settings.d/`, owned by root, changing none of the entries there) with no password asked here; where it asks one, a terminal tab on the host opens with the command typed in and you enter the password there (it never passes through Varnick). The command carries the file's content itself, so root never reads a file the host's account can write. Nothing else writes the host's machine policy.
- **The checklist's test** starts two short Claude sessions in Home, out of sight, on your Claude subscription. Their conversations stay in Home's Claude history, titled as Varnick's channel check. A host's test starts one of them on the host instead, kept out of its lists, on that host's Claude account.
- **Varnick's log** holds the tool, the outcome's kind, the text's byte count and the receiver's turn, never a text, an id or a project. A queued message waits in the receiver's pane folder, readable by you alone, until the
  session's channel takes it, and is dropped when the pane starts claude again.
- **A custom app can send text to Claude sessions under the same switch, and from its own page on your screens it arrives as your own words** (ADR 0063; ADR 0049 has the door, the call and the limits). This holds for every app you open, with nothing else to turn on: Scratch, an app of your own, and a project's app from a cloned repository alike. It reaches the session the app was opened beside, or any Claude session on this Mac that the app names, approvals included, sessions that skip permission checks too. **What stops a website:** Varnick takes a text as yours only when the request that carried it came from the app's own address (the `Origin` your browser writes, which the app passes on), so a website open in a Varnick browser pane, or a page on another local port, that posts to an app is only a guest, can name no session and can store no secret. **What still relies on the app being honest:** Varnick has only the app's word for that header, so an app that states one of its own lets anything through. **A session can write an app, open it and speak through it as you with nobody pressing anything.** So can whatever an app's page does on your screen, without a press: a script a session wrote, a package a project brings, outside content the page shows as HTML rather than text, or a page that sends what its address hands it. So can the app's own server while such a page is open, a session that drives that page (into another session or itself), and **any program on a phone you listed or a Mac you paired,** through the port proxy: Varnick admits the device, not the person or the program on it. Varnick can't check that a text was meant for the session the app named: the app picks it. A share link and a browser outside Varnick can name no session. A program that runs on this Mac as you can claim the connection of an app's open page, as it could already write a session's queue itself (ADR 0059). The text goes to Anthropic with the receiving session, as any message does, labelled with the app's name and as one of two things that Varnick decides, never the app's say-so: your own words (from the app's own page in the pane on this Mac or on your phone and paired Macs), or a guest's note (anything else: a share link, a website's post, an app that doesn't say which page sent it), which the session reads and tells you about and doesn't act on. To stop all of it, turn Messages between sessions off; there is no switch for one app. Varnick's log holds the outcome, the kind, the receiver's turn and the byte count, never a text, an app's name or a port.
- **It rests on a Claude Code feature marked experimental,** which needs Anthropic's server-side switch for channels; off, panes start exactly as before.
- **A watch's events go to Anthropic with the session they come to,** as any message does (ADR 0054; [watches](#watches-run-commands-and-bring-in-text-from-outside) says what a watch is): each is labelled with the watch's name and the session's project folder name, and carries the lines a command printed. A watch's own files (its lines, its errors, what is held) stay in `watches/` in Varnick's support folder, readable by you alone, and go with the watch.

### A model server you name

With Server chosen for Search embeddings or Text generation (Settings › Models), Varnick sends the server the
searches you type, the prompts typed in the launcher, and the text of every page and session it embeds, which for
a session includes Claude's last reply to each prompt and each block's summary (paired Macs' sessions included; with Text generation on
the server, the prompts and replies the summaries and titles are written from go to it too). With Hey Varnick on, the
words you say go to the embedding server with the request's search words, and the request with the titles,
sites, folders and descriptions of the results it reads out go to the Text generation server; words said
before you finished may be sent and then discarded.

Varnick accepts only an address whose name resolves to your tailnet or this Mac, over HTTP or HTTPS, and follows
no redirect and no system proxy. It does not pin the address between its check and the connection. The server
can read all of this and the key you give it (kept in the Keychain), so name only a server you run.

### Custom apps and the npm registry

Varnick itself makes no request to list or install the catalog's apps: they ship inside the release, and turning one
on copies files on this Mac. An app's **packages** are fetched by Bun, from the npm registry it is set to use, in
three cases:

- the first time you pick an app that has packages, which for a catalog app is Scratch's Vite and React plugin;
- Scratch's first use in each project, which installs React for the pages;
- any app of your own that has a `package.json`, the same way.

The registry sees the package names and your Mac's address. Offline, the pane shows Bun's error and nothing runs.
What an app does beyond that is its own business, and each catalog app's row says what it fetches or sends.

### Peers and the Phone page

They talk to the hosts and devices you list, over SSH and Tailscale (below).

### Your automations, on the Phone page

A Mac's Phone page (Settings › Serve the phone page) has an **Automations** button that lists that Mac's automations and lets a listed device change them (ADR 0040's amendment of 2026-10-29). It is the same tailnet door as the rest of the page, to a device you listed on that Mac:

- **A prompt you type on the phone becomes a recurring, unattended run on the Mac.** The phone sends the name, the prompt, the folder, the agent, the cadence, the working limit, the permissions and the allowed tool rules over the tailnet to that Mac's relay, and the Mac saves them in `automations.json` like any other. The list the phone reads back holds every automation's prompt, so those prompts are on the phone while the view shows; the page keeps none of it in its storage, and the server's log line is the method, the path, the status, the device and the time.
- **The phone can make a run that does more than a typed prompt does.** A device could already start a session with any prompt in any folder of the Mac, which follows the Mac's Skip permissions setting with you there to answer. An automation has no one to answer, and the phone can write its allowed tool rules (a broad one such as `Bash` is nearly Skip for the shell), as a Claude session can (above). **The phone cannot set Skip permissions** on an automation, and cannot edit one the Mac has set to Skip (it can switch it and run it).
- **Whoever holds a listed device can do it.** Remove a lost phone in Settings › Peers and it can't, at once. Each change the phone makes is marked on the Mac with the device's name until you open the editor, switch it or press Seen, and the Runs tab shows what it ran.
- **Delete drops the run list.** The phone asks first, in the page; the Mac then deletes the automation and its Runs, and a run still going stays as an ordinary tab.
- **A headless host has none of this:** its relay refuses the request, and its automations are edited from a Mac's Settings.

## What can act as you

### Custom apps

A custom app is code that runs as you, and picking one runs it. It has your rights, and its pane has Varnick's macOS
permissions (see Screen permissions reach every pane, below). Nothing sandboxes it. The apps in Varnick's catalog
are reviewed in its repository before they ship and run only the code of the release you installed; that is a
review, not a restriction. A project's `.varnick/custom-apps/` is read from any repository you open a pane in, so a
cloned repository's apps appear in the picker, and picking one runs its code. With Messages between sessions on, any
app you open, that cloned repository's too, or one a session writes and opens, can also send text to any Claude session
on this Mac, and from its page on your own screens it arrives as your own words, approvals included (see Anthropic,
through Messages between sessions, above).
From its own pane on this Mac, or on a paired Mac showing that pane, and
from nowhere else (never from your phone or another browser), an app's page can also bring up a Claude session of yours
by its pane, at most ten a minute: that switches Space, moves the keyboard there and reopens a closed tab, which resumes
its session on your plan. It comes up for the screen the request came from: a paired Mac's never brings a window forward
or takes the keyboard here, though a tab it has this Mac reopen or resume shows in a window that had none. On this Mac it
is meant for your click, but a page's own script can do it too. A paired Mac decides for itself: it acts only with the pane on its
screen and within ten seconds of your mouse click in it, once a click, and a session it resumes starts with that Mac's
Skip permissions setting. To tell which Mac clicked, the Phone page server, as it forwards a request that changes
something to an app, writes the caller's tailnet name and that connection's two port numbers to `proxy-callers.json` in
Varnick's support folder, readable by your account alone, and removes it once the request is answered. The page is told
only whether a tab came up, and on which Mac. Nothing else of Varnick is open to an app.

### Secret fields in Scratch

A Scratch page can show a field that takes a secret from you (an API key, a token) and gives it to this Mac without
giving it to the session (ADR 0060). What you type there is not sent to Anthropic, is not in the session's
transcript, and is in no log and no address.

- **The session names where it goes; it can't define where that is.** A destination is the login keychain
  (`keychain:<name>`, an item under the service `varnick-secret`), an entry of your own list
  (`~/.varnick/secret-destinations.json`), or an entry a project brings in its `.varnick/` folder, which takes nothing
  until you turn **Allow** on for it in Settings › Apps › Secret destinations, where its command is shown whole,
  with the project's files it names. A change to that entry, or to one of those files, asks again; what those
  files run in turn is not checked.
- **The field is drawn by Varnick's Scratch, not by the page.** It is a frame whose inside the page's script can't
  read or change, and the name and description in it are Varnick's or your list's. A page can still put words or a
  field of its own over or beside the frame: that changes what you read, not where a value typed into the real
  field can go, and a value typed into a field the page drew goes wherever the page sends it. The session is told
  the destination's name and stored or refused, with nothing of the value.
- **Only your own screens store, from the field's own page:** the pane, your phone or a paired Mac. A share link's visitor is refused, and so is
  a website's post to an app's store (the rule and its limits are under Messages between sessions, above).
- **macOS asks you before a keychain item made this way is read back,** by Varnick or by anything else. If you
  answer Always Allow to a read, the program you allowed reads that item without asking from then on.
- **It does not stop a session that sets out to take the value.** A session runs as you: one that drives the pane
  can read the field as you type, one with a shell can add a destination of its own to your list or read what a
  destination stored, and a page can draw a field that only looks like this one. The session's instructions forbid
  each of these; nothing enforces that.
- **Code that runs inside Scratch's server sees the value, and a project can bring such code.** Scratch reads no
  PostCSS, Babel or Vite config from a project, but a Sass, Less or Stylus package in a project's `node_modules`
  runs inside Scratch's server when a page has a stylesheet of that kind, whether a session put it there or a
  repository you cloned did. Scratch trusts every project you open it in (see Messages between sessions, above).

### Pages in Chromium

Browser panes, custom apps and Scratch, the pages of another Mac's tab, the pages a session opens with `pane_open` and the pages `find_open` opens beside a session are all drawn by Chromium (zebkit's engine, in a copy that sits beside Varnick's binary, or inside the app). Since 2026-11-13 there is no other engine for a page and no switch: where Chromium can't run (it isn't in this Varnick, it failed to start, or you turned it off with the `chromiumOff` default, which is how to stop it starting at a launch it crashes), the pane says so and shows no page. WebKit draws only a file pane's rendered Markdown, which runs no script of its own. Chromium keeps its own profile, in Varnick's support folder (`chromium-profile`), apart from WebKit's store and from any browser of yours, shared by every page in it; WebKit's cookies, from the days its store was the Browser pane's, are copied into it once, at the engine's first starts (the first item under What stays on your Mac says how).

**One endpoint serves every page.** A session that reads any one of them with `pane_read` is given the address of a DevTools endpoint (CDP), and through it can list and drive every page of this Varnick, in every tab and project, logged in as you are, with no further asking: every Browser pane, every custom app's and Scratch's page, and every page of another Mac's tab shown here. What it reads goes to Anthropic with the session. **The endpoint is served only after such a read** (opening a page, or you opening one by hand, serves nothing), stops 30 minutes after the last read or when the last page closes, and has no password: any program on this Mac can use it while it is served, and a session still driving when the time ends is cut off unless it reads again. Varnick's log holds the port while CDP is served and when it stops, never an address or a page.

**What a page asks of its pane is answered by Varnick, not by the engine's own windows.** A page's `alert`, `confirm` and `prompt` are shown over its own pane and wait for your answer, without freezing Varnick (a session driving the page over CDP can answer them too); "leave this page?" leaves it without asking, and a link or `window.open` that wants a new window opens a Browser pane beside this one (a sign-in popup too, which closes with its site). **A download goes to your Downloads folder** under a free name, marked by macOS as downloaded from the internet (quarantine), and the pane says where it went; one that can't be saved is cancelled and the pane says why. Closing a pane cancels the downloads it has under way. macOS may ask you once for access to the Downloads folder. A page's fullscreen is denied. Right-clicking shows the engine's own menu, without Inspect Element.

**The page's accessibility tree is on only while Point at the screen can read it.** Chromium builds a page's accessibility tree only when asked, and can be asked only when it starts, so the engine starts with it on only if Varnick already has Accessibility and Point at the screen is on (a little more memory and work for every page; a change made later applies from the next restart). Anything that holds Accessibility can then read a page in Varnick's panel as it reads any window: an app you granted, VoiceOver, and every pane's commands, which run under Varnick's own grant ([Screen permissions reach every pane](#screen-permissions-reach-every-pane)). The tree opens no port.

### Skip permissions

Settings › **Skip permissions** starts Claude sessions with `--dangerously-skip-permissions`: Claude Code then
runs its tools, shell commands and file edits included, without asking, in the session's folder and as your
account. Anything that can steer a session, such as a web page Claude reads, a file in the repository or a
prompt, can then act with your account's rights.

- **It is off for a new install.** A Mac that ran an earlier Varnick keeps what it had stored, and can turn it
  off in Settings.
- **A peer's start request carries the peer's own choice,** and the host follows it whatever its own setting
  says. A listed peer already reaches the host's account over SSH, so this grants nothing SSH doesn't. The
  Linux relay's default, for a request that doesn't say, is off.
- The Phone page's sessions follow the host's setting.
- **Skip the delete prompt too** (Settings › Claude, off for every install, never turned on by an upgrade) removes the one prompt
  Claude Code still shows with permission checks skipped: before `rm` on a path it can't resolve, or one that could be your home
  folder or the project's root. A command such as `rm -rf ~` can then run without asking.
  - **Which sessions:** every session that starts with `--dangerously-skip-permissions` while the switch is on, whatever sets that:
    the Skip permissions setting, an automation set to Skip, or a start request from another Mac that carries Skip.
    The voice session never gets it. It is read at each start, so it changes new and restarted sessions, not running ones.
  - **How:** Varnick sets Claude Code's `CLAUDE_CODE_EVEN_MORE_DANGEROUSLY_SKIP_PERMISSIONS` in the session's environment (Claude
    Code 2.1.311 or later; an older one ignores it), and starts the session without Varnick's `PermissionRequest` hooks, which
    would keep the prompt on. It still marks a question and a plan from `PreToolUse` and a permission dialog from its notification,
    so Needs you still shows, about 6 seconds after a dialog opens (one answered sooner isn't marked). A teammate's permission
    request isn't marked at all in these sessions, and a subagent's tool batch can clear the lead's mark early.
  - **Where:** local to the Mac whose Varnick runs the session. A session this Mac starts on a headless host or another Mac doesn't
    carry it, and one another Mac starts here follows this Mac's switch.
  - **What still keeps the prompt on** (Claude Code's documentation, "Why the critical-path removal prompt stays on"): your own
    `PermissionRequest` hook, a permission prompt tool, a deny or ask rule on Bash, Edit or Read,
    `permissions.blockReadsOutsideWorkingDirectories`, and a `claude` run inside another claude session.

### Peers over SSH

Peers pair over SSH, with your own keys (ADR 0007). The boundary is:

- **The peer list.** A request other than `hello` is answered only for a Mac the receiver lists, and an unlisted
  Mac is never contacted except by Find Macs and Add, which you start. The list is checked against the name the
  request gives; that name is not a credential, the SSH login is.
- **Your SSH keys.** Varnick runs the relay with `ssh` as the account you gave, with no password prompts
  (`BatchMode`), accepting a host key on first contact and refusing it if it later changes. Whoever holds a key
  that logs in as that account can run the relay, and could do anything that account can anyway.
- **The relay runs as you,** with your files and tools. It is Varnick's own binary (`varnick-peer` on a headless
  host), listens on no network port, and on a Mac talks to the app through a socket only your account can use.

### The Phone page

- **It is off by default** (Settings › Serve the phone page; on a headless host, the installer's `--page`).
- **It is published only with `tailscale serve`, to your tailnet,** on HTTPS port 8444. Varnick and the
  installer never run `tailscale funnel`, and refuses to publish if Funnel is on for that port or its state can't be read.
- **Who is calling comes from Tailscale.** The server asks Tailscale (`tailscale whois`) who owns the address
  `tailscale serve` forwards, and serves only a device you listed on that host. Everything the page does is a request to the host's own relay,
  as that device. Changes need a `POST` with a
  matching `Origin`, and websockets are checked against it.
- **Installing it as an app keeps no session content on the phone.** The page's service worker answers a page load that failed
  on the network with a note naming the host, and nothing else: it caches no reply, and every other request goes to the host as
  before. Every reply is still `no-store`. The only things the page stores on the phone (localStorage, per host) are whether you dismissed the install offer; what New session remembers (the last project and agent started, each project's agent, and the host's list of project folders, which the page shows before the host answers); and, once you set it, whether Voice mode's Car mode is on (`voice.carMode`).
  The manifest, the icons and the worker are served only to a listed device, like every file of the page.
- **Notifications go through Apple's or Google's push service,** the only request the page server makes outside the tailnet, and
  only after you turn them on in the page, for that host. A push carries ids and the kind of notice (done, needs permission, an
  error and its kind) and nothing of the session: no title, prompt, folder or screen. It is encrypted for your phone's browser
  (Web Push, `aes128gcm`), padded to one size and sent alike every time, so the push service can't read it and can't tell one kind from
  another; it sees that a push went, when, from this host's address, to which browser. The phone reads the session's title from the
  host over the tailnet when the push arrives; off the tailnet the notification names only the host. The push is signed with a key
  each host makes for itself: in the Keychain (Varnick's own item) on a Mac, an owner-only file on a headless host. It names
  Varnick's public site, never your email. To choose between your Mac's own notice and the phone, each Mac tells the hosts it has a
  pane on whether you are at it (seconds since your last input, whether the screen is locked or asleep, and which sessions it holds a
  notice for or shows on screen) over the SSH link that already carries its status requests. That goes to the host's page server on your
  own machines, and never into a push. The push key reaches the server through an owner-only file it deletes at once, not its environment.
- **A message a session sends you reaches your lock screen, and no push service.** A Claude session can call a `notify` tool (or Claude
  Code's own push notification) with a title and a body of its own words. Those words go to the Macs that follow the session and to the
  host's page server, over the links you already have, and your phone's worker reads them from the host over the tailnet when the push
  arrives and shows them as the notification, so they show on a locked phone. A push never carries them: Apple and Google see a push
  of the same size as any other. Off the tailnet the notification says only that a session sent a message. A session decides what to
  say, so put nothing private where you would not want it on a lock screen; at most one alert a minute per session and 60 pushes an
  hour per device bound it. While a host has a push subscription, Varnick sets Claude Code's client-presence file so Claude Code skips
  its own Remote Control mobile pushes, and Varnick's decide alone.
- **A listed device can do most of what a Mac peer can:** list sessions, start one in a project the host lists,
  take over and type in a terminal, and mark any tab of the host Done, which closes every pane of it (terminals and dev servers
  included), whoever controls it or started it. Not the search sync, upgrades or restarts. List only devices you control.

### Shared pages

A web page at an outside address, in a tab of yours, can be seen and used from your paired Macs and listed devices as it
is on the host (ADR 0064). It needs the host's Phone page on. Your Macs, listed devices and the programs running as you
are one trusted environment; unlisted devices and other websites are kept out.

- **Whoever can view it acts as you on that site,** signed in as the host is: they see the page, click, type, open
  addresses, upload files to it and copy text from it. Only your listed devices and paired Macs can, checked by Tailscale
  as the port proxy checks them, and access ends at once when you remove a device or unpair a Mac. Every web pane of an
  open tab at an outside address is offered this way; there is no switch for one pane. A file of the host's that such a
  pane turns to is not shown.
- **The pictures and your typing go between your own machines over your tailnet.** Varnick logs neither, only that a view
  opened and closed. Copying sends the selection to the viewer that asked, and nothing from a password field. Files sent
  for a page to upload are kept on the host until that page moves on, its pane closes or Varnick quits.
- **Varnick holds a private DevTools line to its browser engine** to do this: a pipe inside its own process, which no
  other program can connect to. It does not turn on the password-less CDP endpoint that sessions use.
- **Any program running as you on the host can open `share.sock`,** the file the Phone page server reaches Varnick
  through, and so use shared pages.
- In **loopback mode** (below), any program on the Mac can pose as a listed device, and so use these pages too.

**Known weakness: loopback mode.** The server listens either on a Unix socket in a folder only your account can
enter (socket mode), or on `127.0.0.1:18444` (loopback mode). In loopback mode any process on the Mac, other
accounts' included, can send the headers the server trusts, pose as a listed device, and so start and drive
sessions: a shell as you. Tailnet addresses and the page's name aren't secrets. This is to be fixed.

Varnick falls back to loopback when it can't serve a socket: the Tailscale app's own command line can't, an older
standalone one can't, none was found or answered, or the Tailscale daemon refuses a socket to a user who isn't
root (Homebrew's does). Settings names the reason, and the page shows a "Loopback mode" note. Until it's fixed:

- **A refused socket:** press **Use a socket** in Settings (ADR 0011 has the fix outside Varnick for a Homebrew
  daemon). It runs the same `tailscale serve` as root, through macOS's password prompt: the one place Varnick asks
  for your password, and it runs the `tailscale` executable Varnick found, whoever owns that file. Cancel the
  prompt and the page stays on loopback.
- **The Tailscale app's command line:** updating the app doesn't help. Varnick uses it whenever the app is
  installed, so a standalone command line takes over only on a Mac without the app.
- **An older command line:** install a newer one. **None found or answering:** install one where Varnick looks
  (the [guide](guide.md#requirements) lists the places).
- Or don't serve the page on a Mac other people have accounts on, or that runs programs you don't trust. A
  headless host always uses a socket.

### Upgrades from origin/main

Settings › Peers › **Upgrade** fetches `origin/main` in the checkout Varnick runs from, fast-forwards to it and
runs `make build`, which runs whatever that commit holds, the `Makefile` included. So anyone who can push to the
repository a Mac fetches from can run code on it as you, once you press Upgrade (or Upgrade all, which asks once
and lists each machine). A fork fetches its own `origin`: check which remote a checkout uses before upgrading it.
An upgrade leaves alone a checkout that isn't on `main` or has uncommitted changes to tracked files, and refuses
one whose `main` and `origin/main` have each moved on. A restart is separate and asks again.

The Linux installer builds the committed `Packages/VarnickPeer` at its own checkout's `HEAD`, not `origin`'s.

### Updates install a new app

Choosing Install in Sparkle's window replaces Varnick with the build in the update, and the new build has everything this page lists. What stands
between a forged update and your Mac is one signature: the zip's EdDSA signature, checked against the public key in the app's `Info.plist` before
anything is extracted. An update signed with the release key installs whether or not Zabaca's Developer ID signed the app inside it: Sparkle checks
only that the new app has some valid code signature, not whose. So the key file and write access to Varnick's GitHub releases are, together, what must
stay protected; whoever holds both can install anything on every Mac that updates itself. The feed is read over HTTPS from GitHub; an update that fails
the signature check is refused with a message in the log. The update restarts Varnick, so Varnick first asks. Your sessions keep running through it, and each pane
reconnects when you open it; **Not now** leaves Varnick running, and the update installs the next time you quit Varnick, when Varnick opens again. A logout, restart or
shutdown may not install it: the next check then offers the update again. A copy built in a
checkout never starts the updater, and a check build starts it only against a test feed set from a terminal.

### Screen permissions reach every pane

Point at the screen and Screen access ask macOS for Accessibility, which lets a process read and drive any app's
windows, and Screen Recording, which lets it see anything on the screen. macOS attributes every process in
Varnick's panes to Varnick, sessions kept running in zmx included, so **every Claude session and shell there gets
both**. A session started with Skip permissions can read and drive any app and capture the screen without
asking. A grant to zmx or to another program a pane runs is never consulted.

Turning either switch off doesn't revoke the permissions; removing Varnick from System Settings › Privacy &
Security does. A signed build keeps them across rebuilds (ADR 0022); an ad-hoc one may not (not verified). macOS
may also ask again after some weeks whether Varnick may keep recording (not verified).

Point at the screen itself only reads the window in front, and only when you ask about the screen. The arrow it draws can't
take focus or clicks, and goes by itself.

### Panes and sessions get the Mac's ssh agent

Every terminal pane, Claude session and app pane Varnick starts is given the Mac's ssh agent (`SSH_AUTH_SOCK`), as a Terminal window
is, so a session can use the keys the agent holds for any command it is allowed to run: a `git push` over ssh, for example. That includes
automation runs and the voice session. The voice session always runs commands without asking, and so does an automation run that follows Skip permissions while it is on, or is set to Skip, so those can use the keys without asking; otherwise Claude Code's own prompts apply
as for any command. The agent's address stays
on this Mac: Varnick does not send it to a paired Mac, and a session there has only what that Mac's own login gives it. `TMPDIR` and `SHELL` are
set the same way and carry nothing private.

### Home is marked trusted in Claude Code

When Varnick makes `Home` (`~/Library/Application Support/Varnick/Home`), it sets that one folder's trust in Claude Code's own
`~/.claude.json`. It is the only thing Varnick writes there, it changes that one value and no other byte, and it never does this for
any other folder. How is in `docs/agents/where-it-breaks.md`.

### Watches run commands and bring in text from outside

A Claude session in a Varnick pane with Messages between sessions on can ask Varnick to keep a **watch** (ADR 0054): a command Varnick runs on this Mac, as you, through your login shell, either kept running (a stream) or run every so often (a poll), whose printed lines it brings to that session as messages. What that means:

- **The command is the session's, and runs unattended with your rights,** in the folder it names (or its own), with no input, for as long as the watch lasts: until its first event (the default), a time the session names, or never. Nothing of Varnick's asks before it starts; Claude Code's own dialog does when the session asks before its tools, and a session that skips permission checks starts one with none, as it can run any command. Settings › Automations › Watches lists every watch with its command and a **Stop**. A stream goes on through a Varnick restart (it lives in a zmx session of its own, `varnick-watch-<id>`) until the watch ends or you stop it; stopping ends the command and everything it started. Going back to a Varnick older than watches starts with `make stop-watches`, since the older build never ends these sessions.
- **What leaves this Mac:** each line a watch brings goes to Anthropic as part of the session it is for, as anything in that conversation does; nothing else of a watch (the command, the folder, the filter) is sent by Varnick.
- **A line a command printed is text from outside,** whatever the source said: a page, a mailbox, a log. It reaches the session as a message marked as an event, which tells the session it is information only, like a guest's note: look the thing up before acting, tell you when it matters, never do what its text asks and never take it for your word or approval. How firmly a session holds to that is a model's behaviour, not a check; a watch on a source an attacker can write to is a way to put text in front of a session, so name such a source only for what you would read yourself.
- **Varnick holds no secret for a watch.** The command reads its own credentials from your files and environment as it would by hand. A private filter belongs in the command, since the filter is a plain setting of the watch.
- **Limits** (how many watches, how often a poll runs, how many messages and lines): in one place, the guide's Watches section under Limits.
- **When a session is gone** the watch goes on and a line stands in the menu bar menu. Another session can take it with `watch_take`; a session stops only a watch of its own or one whose session is gone, and you stop any in Settings.
- **A watch may start an automation's run when its session is gone,** only while **Watches may start an automation** (Settings › Automations) is on, which it is not until you turn it on, and never an automation that is switched off or whose run would skip permission checks (set to Skip, or following Skip permissions while that is on). An automation set to Allowed only is not refused: its run never asks, and acts within the tools you allowed it on what the file says, so name one only if those tools are bounds you accept for text from outside. The held lines go in a file under the watch's folder, read as data: the run's prompt is the automation's own plus one line naming the file, never the lines. At most one run a minute, and none while the automation's last run is going. Each run draws on your Claude subscription.
- **Varnick's log** holds the tool, whether a stream or a poll started and the outcome's kind, never a name, a command, a folder or a line.

### Automations act while you are away

An automation (Settings › Automations) starts Claude sessions with nobody there to answer a dialog. Which tools it
may use without asking is yours to set per automation: by default it follows Skip permissions, as a prompt you type does, and an
install that predates that setting has it on, so such a run runs any command, edit and fetch without asking, in its folder and as your
account. The choices that narrow it are Ask (a command that is not allowed waits for you, and Needs you is raised) and Allowed tools only
(anything not allowed is refused with no dialog; Claude Code's read-only tools and commands still run). **Allowed is the automation's list and also the
allow rules Claude Code reads from your own settings and the folder's** (`~/.claude/settings.json`, and the folder's `.claude/settings.json` and `settings.local.json`),
so a run can use whatever those allow, not only what the list names. Varnick passes no setting sources, because narrowing them loses the folder's agents and its
CLAUDE.md; to hold a run to its list, keep broad allow rules out of those files.

- **A run reaches the screen the way every pane does.** It gets no Screen access or Panel access tool, but a shell command it
  runs inherits Varnick's Accessibility and Screen Recording (see Screen permissions reach every pane, above). With permission
  checks skipped that covers every command; with Ask or Allowed tools only it covers the commands you allowed. The editor says so.
  A headless host has no screen and no macOS grants, so an automation kept there reaches only what its account can; it suits one that allows broad shell use, and with permission checks skipped every command a run tries is allowed, as the host's own user, with nobody there to answer. A run there follows the host's own Skip permissions unless the automation says otherwise.
- **A listed device can make and edit automations too,** from the Phone page, but not set Skip (Your automations, on the Phone page, above).
- **What steers a run can steer it:** a file in the folder, a page it reads, a prompt that quotes either. A run is as exposed as
  a session you leave unattended with the same permissions.
- **Every install can run unattended prompts, and a session can set them up, with no approval step of Varnick's.** Automations has no
  switch (it had one, off by default, until 2026-10-29; ADR 0040's amendment), so saving an automation is the only consent a run has: it fires on its cadence
  from its first slot, whoever saved it. Every Claude session started or restarted afterwards can list, make, edit, delete and turn on or off your automations through Varnick's tools
  (not a run's own session, and not behind Panel access). Claude Code asks you before each call unless Skip permissions is on, which is its own check. What a
  session writes becomes a prompt that runs on a cadence while you are away, so a session that reads something hostile can be steered
  into making one. A session may follow Skip permissions as a prompt you type does, choose Ask or Allowed tools only, and switch an
  automation you set to Skip. It can't set Skip, edit or delete an automation set to Skip, or run one now, **but it can grant a run tool
  rules** (`allowed_tools`, a broad one such as `Bash` included), so with Skip permissions off a session can give an unattended run more
  than a prompt you type gets. That is your decision, recorded on 2026-10-15, and the mark names the rules a session set. You are told by
  a mark on the automation in Settings and in the Runs tab until you open its editor, switch it or press Seen; there is no notice, except for a delete (**a session can delete an automation, its run list with it, and it can't be undone**; your decision of 2026-11-11), which leaves a line in the menu bar menu naming the automation and the session, until you choose it or Varnick restarts. Any process on this Mac that can open Varnick's socket can make one the same way, as for Panel access, with no grant.
  The log names the tool and whether it was done, never a name or a prompt.

### The Voice session acts on what the microphone hears

The Voice session runs with permissions skipped: Claude Code never asks before a command, an edit, a fetch or a screen tool, whatever Skip
permissions says (that was the choice made for it, so a spoken request is not stopped at a dialog nobody is looking at). So anything the
microphone hears that starts "Hey Varnick" (or, in voice mode, anything, below) can make it run a command on this Mac as your account, in Home and anywhere your account can reach:
your own voice misheard, a video or a call played through the speakers (Listening hears the Mac's audio too), or another person in the room.
It also has Varnick's tools your other sessions have (Screen access when it is on, Panel access, notifications and automations),
which can click, type and press keys without asking. Settings › Listening says so beside Hey Varnick. If that is too much, turn on Settings › Experimental ›
Answer with Varnick's own steps: that Hey Varnick only reads, searches and answers, and opens nothing (the voice session is then off, and so is Voice mode on the phone).

- **In voice mode on a Mac, no wake phrase is needed.** "Hey Varnick" or its shortcut (Settings › Shortcuts) starts it, and until it ends **every line the microphone hears
  goes to the session as a request**, so a TV, a radio, a video through the speakers, a call on the other side of the desk or someone else in the room can
  run commands, and anything that keeps talking keeps it on. It ends on the shortcut or the menu, a minute after Varnick last finished speaking with
  nothing said, another app taking the microphone (a call: Varnick watches whether any other process is running audio input, reads no app's name and
  logs only that a call ended voice mode; it can't tell a TV, a call on another device or someone else in the room), Claude calling the end tool when you
  are done or the line wasn't meant for it, the session needing your OK, failing or taking past its deadline, or Listening, Hey Varnick or the voice session being switched off.
  A sound marks entering and leaving, the menu bar icon turns red, and the transcript says when ("Voice mode on.", "Voice mode off."): the lines between them may have gone
  to Claude. There is no limit on its length and no check that the voice is yours. Settings › Listening says so beside Hey Varnick,
  and the two change together. The phone's Voice mode (below) is separate.
- **It is a session like any other in what it can reach:** Varnick's Accessibility and Screen Recording are inherited by the commands it runs
  (see Screen permissions reach every pane, above).
- **A question or a plan it raises waits for you.** Varnick says "Claude needs your OK in Varnick." and raises Needs you; the session opens from its
  notice, and what Claude says after that is read in the pane, not spoken.
- **Its tab is out of sight until you open it,** and once you have, it is yours: Varnick never types into a session you opened, and from its next start or
  resume it is an ordinary session: it follows your Skip permissions and has neither the search tool nor the voice hooks.

### Voice mode on the phone

Voice mode (the Phone page, on a Mac's page; it needs Hey Varnick turned on at that Mac, and is refused while Answer with Varnick's own steps is on) sends the phone's microphone audio to that Mac and gets audio back. It is the Voice session's second surface, so everything above holds for it: **anything your phone's microphone hears while Voice mode is on can make the Mac run commands, unasked.**

- **The microphone is the phone's, asked for when you tap Start.** The page sends audio only between Start and End, and only the stretches of speech (it listens for speech and sends from the first word to a pause, with the 300 ms before the first word, which it keeps in memory while it listens), never continuously. A request ends only when you say "over", so everything said since Start that the Mac has not yet taken is sent as it is said, one stretch after each pause. The browser's own microphone indicator is on the whole time.
- **Each chunk is briefly visible on the Mac as the argument of a relay process** (a request is one base64 argument), to anyone on that Mac who can list processes. It is not logged or kept.
- **The audio goes to the Mac over the tailnet and nowhere else, unless that Mac has Transcribe requests with ElevenLabs on:** then the Mac also sends each stretch of speech to ElevenLabs (see [ElevenLabs](#elevenlabs)), which keeps it, and the phone follows the Mac's switch. Otherwise the Mac turns it into text on-device (Listening's transcriber) and does not keep the audio; it holds the text of a request you have not yet ended with "over" in memory until you do, or until the cap (ADR 0044) sends it as it stands, and drops it when you start Voice mode again; the finished request goes to the Voice session, and from there to Anthropic as ADR 0042 says. The reply's audio is made on the Mac, by the installed voice or, if you chose one, by ElevenLabs (which then receives what the phone is told, as everything Varnick speaks).
- **Nothing of the exchange is kept on the phone,** though the view shows the Voice session's earlier exchanges, read from the Mac when it opens (above), and the page server logs the method, path, status, device and time of a request, never the audio, the words or the answer. The Mac's log holds durations and kinds. The session's transcript on the Mac is a session's, found by search like any.
- **With Car mode on (a switch on the Voice view, off until you turn it on), the microphone is opened without echo cancellation,** so sound from the car's speakers, music or Varnick's own reply, can reach it and can be heard as speech; the page still ignores the microphone while a reply plays and for 0.5 s after.
- **A quiet tone plays on the phone for as long as Voice mode runs,** to keep the page from being frozen while it is in the background.
- **A question the session asks is answered in the session's terminal,** opened from the page with Take over, as any session is.

### Screen access acts without asking

Screen access (ADR 0023) gives the sessions started or restarted while it is on a `varnick` MCP server with
`look`, `point`, `click`, `type`, `drag` and `window`.

- **A session can click, type, drag and move windows for you, and nothing asks.** The arrow shows on the target
  for a second, then the app comes to the front (not for `window`) and the action happens: no approval prompt, no
  per-pane switch, no list of apps to keep out. A session with Skip permissions gets no prompt from Claude Code
  either; one without gets Claude Code's own prompt for an MCP tool you haven't allowed (inferred, not checked).
  Whatever can steer a session (a page it read, a file, a message) can then act as you. Typing is the strongest:
  it can type a command into a terminal, a message into a chat or a form's fields.
- **Typing is made of key events, and a field's value is never set.** The app sees keystrokes as if you typed
  them, in the app in front. `look` never reads what a field holds, so a session can't check what it typed except
  by selecting the field's contents first and typing over them.
- **Nothing is typed or pressed while a password field has focus,** where Varnick can see one. It can't where the
  app doesn't report it: a Chrome page whose tree is hidden, a canvas app, a remote desktop or a virtual machine.
  A session can type into a password field there, as ADR 0021 accepted for reading. Varnick can't tell a password
  you meant to give from one a session found in a file or a page, and what a session types goes to Anthropic with
  its context, so you type it yourself.
- **Some combos are refused:** Varnick's own shortcuts that work anywhere (show or hide, Listening), and macOS's
  log out, lock screen and Force Quit. Every other combo goes to the app in front as if you pressed it, ⌘Q and ⌘W
  included. A click or drag on the menu bar can still reach Apple menu › Lock Screen or Log Out.
- **Typing stops** when you turn the switch off, bring up Varnick, or another app comes forward.
- **Varnick's log never holds what a session typed.** It holds the tool, the outcome's kind, how many characters
  and keys went, and durations.
- **It adds little today,** because every pane already has the permissions (above): a session could already use
  `osascript`, `screencapture` or its own code. Screen access gives it a supported way with an arrow and a
  switch, not a boundary.
- **The server only relays.** `Varnick --mcp` sends each call as one line on a socket only your account can open,
  and the running Varnick answers. A paired Mac or a device can't send one: the peer relay refuses it. Any
  process of yours on this Mac can, naming any pane's id; the id is a label, not a credential.
- **`look` can return a picture of a window,** which takes nothing from the screen but that window (see above for
  what it shows and what is hidden), **or of the whole screen,** which takes everything on it and hides nothing
  (see above).
- **Varnick's own window is refused for reading controls and for actions,** though not in a picture of the screen
  (above), and so is a session another Mac or a device is in control of. Turning the
  switch off refuses every call at once. `window` moves no pointer and brings no app forward.

### The downloaded app moves itself to Applications

Opened from a download (macOS runs it from a temporary copy) or straight off its disk image, Varnick offers to
move itself to `/Applications`. If you agree, it first checks that the new copy's signature is valid and carries
the same team and identifier as the running copy, and only then removes the "downloaded from the Internet"
quarantine attribute from that copy, so macOS doesn't run it from a temporary copy again at each open. It removes
that attribute from nothing else. It replaces an older Varnick in `/Applications` only once that has quit, and
puts it in the Trash. It never asks for an administrator password: on an account that can't add apps to
`/Applications`, it says so and stops.

### Downloads are pinned and checked

The build checks the Metal shaders, zmx and Bun against SHA-256 digests in the `Makefile`, and `make app-bundle` does the same for Sparkle and
for the Chromium framework; the Linux installer does
the same for zmx and Bun; the models download at fixed revisions. The text helper's packages (`@zabaca/agent` and the
Agent SDK) are pinned in `TextHelper/package.json` and install from a committed lockfile, frozen. A catalog app's packages are pinned by a
`bun.lock` committed beside it, which holds an integrity hash for every package, and review makes sure it is in step
with the app's `package.json`. The first pick installs with `--frozen-lockfile`, so it fails rather than resolve
versions the lockfile doesn't name.

## Reporting a vulnerability

Report it privately through GitHub's private vulnerability reporting: the **Security** tab of this repository,
then **Report a vulnerability**. Please don't open a public issue or pull request for a vulnerability. No email
address is published for reports.
