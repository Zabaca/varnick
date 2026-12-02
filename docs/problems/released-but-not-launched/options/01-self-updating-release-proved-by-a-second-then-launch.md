---
problem: released-but-not-launched
title: A self-updating release, proved by a second one the next day, then the launch
summary: Accepted by the user on 2026-12-01 and in progress. Done by 2026-12-02 (UTC) are the browser engine's licences and source, the two first-hour faults, self-update with Sparkle (option 04 of runs-only-from-a-checkout, cut to what a launch needs), a stranger's first run in a clean macOS virtual machine driven by agents with the fixes it called for, release N (v2026.12.2), release N+1 (v2026.12.2-2) with a real install updating itself to it from the public feed, and a third release (v2026.12.2-3) at the user's word of 2026-12-02, after that update showed its offer opening unseen. Left, in order, are the user's read of the launch kit; the kit merged, the site deployed and the repository's page set; and the user's posts. Planned at about 13 to 17 hours of agent wall-clock to launch-ready, no sittings of the user's (the virtual machine has no Claude Code login), two public releases; three were made.
status: in-progress
---

## Decided by the user (2026-12-01)

> go with option 01, keep slide 10 as is. it is within terms

The tenth slide of the pick's deck was Anthropic's terms (below). The yes carries these defaults, as decided:

- The engine's source is attached to each release; no written three-year offer.
- Product Hunt on a date the user picks; Hacker News and X first.
- Settings › Peers is not wired to Sparkle at launch.
- Text generation, session summaries and titles included, keeps running through each user's own Claude Code, on by default for a new install: the user judges it within Anthropic's terms.
- The acceptance is the user's word for releases N and N+1.

## Decided by the user (2026-12-02)

The user said yes to a third release before the posts, recommended because whoever downloads on launch day gets the latest build, and from the third build on every update a person receives arrives without a window opening by itself (The real update and the third release, below). It was published the same day.

## Solution

Nobody is invited until a stranger's Mac can install Varnick, get through the first hour, and receive the next build by itself.

### The path

Four streams start at once (the notarization trial they waited on passed on 2026-12-01). Each is a branch of its own, reviewed and merged on its own. Steps 1 to 3 and 5 to 9 are done, and a third release followed at the user's word; the kit (4) is drafted, and 10 is left.

1. **The engine's licences and source.** Done: merged on 2026-12-01 as 30a51b4, reviewed twice (the notices came from a later zebkit archive of the same Chromium, so nothing had to be generated from source).
2. **The two first-hour faults.** Done: merged on 2026-12-01 as d3e5ccd. Voice mode's check is fixed; Allowed tools only took the "Otherwise" branch below, stated plainly, with holding a run to its list left to `allowed-tools-only-cant-hold-a-run-to-its-list`.
3. **Self-update** with Sparkle. Done: merged on 2026-12-01 as b6a849c, reviewed twice (ADR 0052).
4. **The launch kit,** drafts only. Drafted: the README and site text on one branch, the video on another, the posts, the repository's description, topics and preview image beside them; nothing merged or published. It waits for the user's read.
5. **A release candidate** built from main once streams 1 to 3 are merged. Done twice: the first from 53ffdbc (build 20261202.0238), never published; the second from a1d2b45 (build 20261202.0347), which became N.
6. **A stranger's first run,** in a clean macOS virtual machine on the user's Mac, driven by agents. Done on 2026-12-01, without a Claude Code login (The trial, as run, below).
7. **Fixes** for what it finds, a new candidate, and a re-run of what failed. Done: 53ffdbc (first launch), f8c7cda (the update's question), a1d2b45 (first run), a3d15c2 (after Not now, which reached people with N+1), and, from the real update in step 9, fd366cc (the update reminder, which reached people with the third release).
8. **Release N** published: the candidate that passed, the same file. Done: v2026.12.2, published on 2026-12-02 (UTC).
9. **Release N+1** built from the next commit on main and published. In the virtual machine, N installed from the real release link finds it, asks, installs it and relaunches (about an hour, an agent). Done: v2026.12.2-2, published on 2026-12-02 (UTC), and N updated itself to it from the public feed. It showed the offer opening unseen, so a third release, v2026.12.2-3, followed at the user's word.
10. **The launch:** the README and varnick.com go live, the repository's preview and topics are set, and the user posts.

From acceptance to launch-ready was planned at about 13 to 17 hours of agent wall-clock, two working days, with no sitting of the user's: an agent drives the virtual machine. Launch day itself is the user's post and two or three hours of answering comments.

### What is left, in order (2026-12-02)

1. **The user's read of the kit:** the README, the site, the posts, the video, the repository's description and the preview image. The first-launch line is put to the user with it (a change would need a fourth release), and so is a Claude Code sign-in in the virtual machine (below).
2. **The kit put live:** the README and site branch and the video branch merged, the site deployed, and the repository's description, topics and preview set (step 10).
3. **The user's posts.**

Not reached by any trial, and so unproven at the launch: a Claude session in the installed build on a Mac that is not the user's (the virtual machine has no Claude Code login), voice, automations running, the Phone page and peers.

### What needs the user's word, and why

- **How the engine's source is offered** (decided with the pick: attached to each release): it is a promise in Zabaca's name.
- **A Claude Code login in the virtual machine:** without it the first run there starts no Claude session, voice mode, text generation or automation run. It is the user's own account, so the sign-in is theirs to make or decline. The virtual machine has none, so those steps were not reached.
- **Two public releases,** N and N+1. Releases are the user's word; accepting this option gives it for these two. Both are out (2026-12-02), and a third was published at the user's word of 2026-12-02.
- **The new README and site text,** shown before they go live, since both are published (the README is published the moment it reaches main). Next.
- **The posts:** the drafts are approved by the user and posted by the user from their own accounts (Hacker News and X don't let an agent post).
- **Product Hunt,** on a date the user picks; this month is taken by another launch there.
- **Anthropic's terms** (below): decided with the pick; the default keeps text generation as it is.

Not needed: quitting or restarting the user's own Varnick, or anything on the user's screen. The virtual machine runs with no window and a private network only.

## Trade-offs

- **Launch-week installs stay current.** Most new users arrive in the first two days, and the fixes for what their Macs find follow within days. With self-update those fixes reach them, and after the next protocol bump their Macs still pair.
- **A few hours more than option 03.** The self-update stream is the longest of the four, and the second release and the update check add about an hour and a quarter.
- **A new dependency and a key to keep.** Sparkle (MIT) goes in the app, with an ADR (0052), as the coding standards require for any dependency. An EdDSA private key signs every release from N on. A valid signature by that key is enough for Sparkle to install an update: it then checks only that the new app has a valid code signature, never whose, so Zabaca's Developer ID is not a second lock. What must be protected is the key file together with write access to the releases: whoever holds both can install anything on every Mac that updates itself. Losing the key strands every install on its build until it is replaced by hand once, since Sparkle's key rotation needs a download that carries an Apple signature of its own (a signed disk image; untried). The user was told this on 2026-12-01, and the key has a second copy outside the release Mac.
- **Each update downloads the whole app,** about 140 MB since the Chromium framework (2026.12.2's zip, which is what an update downloads, is 141.8 MB; its disk image 131.0 MB), with no deltas. The app is 409 MB once unpacked.
- **A daily request to GitHub.** Sparkle asks at the second launch whether to check automatically; with yes, the app asks GitHub once a day. The README's "the only requests Varnick makes" and the privacy page change with it.
- **Settings › Peers doesn't drive Sparkle yet** (a default below): someone with several installed Macs updates each from its own window, and Upgrade all skips them, as today.
- **The 92 people on 2026.10.22 replace the app by hand one last time;** N's notes say so.

## User Stories

1. As someone who has never used Varnick, I want to download it from the README or varnick.com and open it with nothing from macOS beyond its usual question, so that I trust it enough to try.
2. As a new user, I want Varnick to tell me plainly what is missing (Claude Code, a login, Bun, Chrome) when a feature needs it, so that my first hour isn't spent guessing.
3. As a new user, I want a Browser pane to show a page on my Mac as it does on the maker's, so that the feature the launch shows works for me.
4. As a new user who follows Settings' advice for voice mode, I want voice mode to start afterwards, so that the advice means something.
5. As a user who sets an automation to Allowed tools only, I want its run held to the list I wrote, or to be told plainly what else applies, so that I know what an unattended run can do.
6. As a new user, I want Varnick to tell me when a newer build is out and install it when I agree, so that I get fixes without visiting GitHub.
7. As a user, I want to see which of my panes an update's relaunch would end before it happens, as Restart Varnick shows them, so that an update never ends my work by surprise.
8. As a user, I want to turn automatic checks off and check by hand from the menu bar menu.
9. As a user, I want an update that isn't signed with Varnick's update key to be refused, and that key guarded together with the right to publish releases, since those two are all that let an update onto my Mac. (Corrected on 2026-12-01: this story asked for the key and the Developer ID, but Sparkle checks only the key; ADR 0052.)
10. As a user on 2026.10.22, I want the release notes to tell me this is the last update by hand, and that my other Macs and hosts move together.
11. As a reader of the launch post, I want the README and the site to show what Varnick does today, with a short video, so that I can judge it in a minute.
12. As a reader, I want the licence described as it is (source available, Fair Source), not as open source, so that the post holds up to the first comment about it.
13. As someone who receives the app, I want the browser engine's licences, notices and source to come with it, as the LGPL requires.
14. As the user, I want to approve the README, the site and every post before anything goes out, and to post myself.
15. As the user, I want my own Varnick left running throughout, so that my work isn't interrupted by the launch.
16. As the user, I want the release published to be the very file that passed the stranger's trial.
17. As the user, I want the update path proved on a real install before anyone depends on it.

## Implementation Decisions

### The engine's licences and source (stream 1)

- **First, find what the framework carries.** Open the engine's credits page in a Browser pane; if the framework carries it, save it as Chromium's notices. If not, generate the notices with Chromium's own licence tool at the revision zebkit 0.4.0 was built from (untried; it needs Chromium's source at that revision, a large download).
- **List the LGPL parts** from the notices: zebkit itself at its release tag, FFmpeg as Chromium builds it at that revision, and any other library the notices mark LGPL.
- **The licences folder** gains the LGPL 2.1 text and Chromium's notices; the notices file's zebkit entry says what ships and where its source is; the releasing doc's blocker becomes a step.
- **The source offer, default:** each release carries one more attached file, the source of every LGPL part at the exact revisions built, so the source sits in the same place as the binary and nothing is promised beyond the release page. The alternative is a written offer to send the source on request for three years, a promise in Zabaca's name for that long. The user chooses; the default applies if they say yes without choosing. Decided on 2026-12-01: attached to each release.
- **The release notes** say where the source is.

### Voice mode's check reads both records (stream 2)

- The check that Claude Code's skip-permissions warning was accepted counts it accepted when either record says so: the older key at the top of Claude Code's config file, or the newer setting in the user's own Claude Code settings file (under Claude Code's config folder when the environment moves it, as the config file's lookup already follows).
- An unreadable or missing file still never refuses, as today. Settings' advice line stays as it is: it is right once the check reads the record it produces.
- It lives in the shared package beside today's check.

### Allowed tools only keeps to its list (stream 2)

- **A probe first** (about half an hour), on a throwaway interactive `claude` in its own zmx session, as the "don't ask" check of 2026-10-15 was made: with the setting sources narrowed to none, does the folder's agent still load, does the folder's CLAUDE.md still load, do Varnick's hooks and the notify tool still run, and is a tool that only the user's own settings allow now refused? It also lists what else the narrowing drops for the run (the user's own hooks and plugins, inferred).
- **Default:** if the agent, CLAUDE.md, Varnick's hooks and notify still work and the tool is refused, a run set to Allowed tools only starts with no setting sources but Varnick's own, on a Mac and on a headless host alike, since both build the command from the shared package; Ask and Skip runs are unchanged. The narrowing follows from the mark already stored on the run's record, so a resumed or reopened run gets it too and no saved state changes.
- **Otherwise:** the command stays as it is, and the automation editor, the phone's form, the guide and the privacy page say that Claude Code's own allow rules apply as well as the list. Holding a run to its list then becomes a problem of its own: allowed-tools-only-cant-hold-a-run-to-its-list.

### Self-update (stream 3): option 04 of runs-only-from-a-checkout, cut and brought up to today

Option 04 was written on 2026-10-08. This is what changes from it; the rest of it stands. As built, ADR 0052 has it.

- **Names and buttons** are Varnick's: Restart Varnick, not Restart Launchy.
- **The framework is fetched and carried like the Chromium framework:** pinned by version and checksum, placed only in the app's Frameworks folder, signed inside out with the identity, the hardened runtime and the secure timestamp (its helpers first), never with deep signing, and loaded at run time only in the app, as the Chromium framework is. A checkout neither links nor loads it, which settles option 04's first open question.
- **The feed** is one appcast file attached to every release beside the disk image and the zip, read through the latest-release download address. The release build writes its entry after the zip is stapled and signs the zip with the EdDSA key. The releasing doc's publish step attaches it.
- **The key** is made once on the release Mac with Sparkle's tool. The release build reads the private half from a file named in the untracked local settings, as the notary key is read, so it works with the screen locked; a second copy is kept outside the release Mac. Nothing about it enters a tracked file but the public half, in the app's Info.plist. It is the one lock on an update, together with write access to the releases (Trade-offs).
- **In the app:** Sparkle's standard window (Install, Skip, Remind me later), Check for Updates in the menu bar menu, and Settings' automatic-check switch. Sparkle's own default of asking at the second launch stands. No system profile is sent.
- **Before a relaunch,** choosing Install asks Varnick's own Restart question, with the list of panes that would end, as the menu's Restart Varnick does. No defers the install until Varnick next quits.
- **Settings › Peers is not wired to Sparkle at launch** (a default, accepted on 2026-12-01; option 04's Upgrade and Restart for installed Macs come later). An installed Mac's row says the app updates itself and names Check for Updates, in place of "update it by downloading the newest build".
- **Docs:** the README's install, update and privacy lines; the guide's Install and update; the privacy page (what the daily check sends); the releasing doc (the key, the appcast, attaching it); where-it-breaks (the framework's signing beside the Chromium framework's, the run-time load, the relaunch rule). An ADR for the dependency.

### The candidate and a stranger's first run (steps 5 to 7)

- The candidate is the release build from main, notarized, with nothing published. It reaches the virtual machine with the quarantine a browser's download sets, so Gatekeeper judges it as it will judge a download.
- **The virtual machine** (set up on 2026-12-01; its recipe is in the problem's local scratch folder): a clean macOS 26.6 guest on the user's Mac, Cirrus Labs' vanilla Tahoe image run with Tart. A never-booted copy is kept and each trial starts from a fresh working copy. No window on the user's screen; a private network only (NAT).
- **How it differs from a Mac out of the box:** Gatekeeper was off in the image and was turned on through the screen; it logs in by itself; it has no Apple Account. System Integrity Protection is on.
- **Who does what:** agents, by SSH and through the guest's screen: they open the download, answer macOS's prompts, and read the processes, the log and any crash reports.
- **What it can't give:** a Claude Code login (it has none); a microphone or system audio; Tailscale, a second Mac or a phone; a Chrome history. The testing list marks what waits on each.

### The trial, as run (2026-12-01)

In the virtual machine above, driven by agents, in place of a test account on the user's Mac (the user's amendment of 2026-12-01).

- **What ran:**
  - the Chromium check from a bundle and a first launch, with the notarized build of bb41b80 opened as a download;
  - the first candidate (53ffdbc), dragged into Applications in Finder from its disk image, as a person would, then its first run and the Chromium check again;
  - the update cases, with two test builds signed by a throwaway key and a test feed: a wrong signature refused; N finding N+1, with Keep sessions running on and off; Not now, then Quit; the menu's Restart with an update staged; a logout with one staged;
  - a second candidate (a1d2b45), run the same way, which became N;
  - the published 2026.12.2, downloaded from its public link in the guest's browser, installed, and asked for updates: "You're up to date".
- **Found and fixed:**
  - macOS's local-network question at the first launch, with no words of Varnick's (53ffdbc);
  - a missing Claude Code shown as an exit code instead of a plain message, and the guide's claim that the app opens with no security warning (53ffdbc);
  - Return on the update's question answering Restart (f8c7cda);
  - the question's card unreadable over a dark pane (f8c7cda);
  - Settings › Updates not existing: the switch was a row at the bottom of the Claude page (f8c7cda);
  - panes and sessions started without SHELL, TMPDIR and the Mac's ssh agent, so a git push over ssh from a session failed (a1d2b45);
  - nothing explaining the panel at the first launch: the empty panel now names its hotkey and the menu bar icon until the hotkey is first used (a1d2b45);
  - a false Open at login warning (a1d2b45);
  - an installed copy's Peers page talking of fetching (a1d2b45, a3d15c2);
  - typing falling through to the app behind after Not now (a3d15c2; it reaches people with N+1).
- **Found and left:**
  - a logout, restart or shutdown may not install a staged update: Sparkle's installer aborted once, when its connection ended before it had seen the app quit, and the next check offered the update again, which installed. The docs say so (ADR 0052's amendment).
  - Sparkle's own sentence at the second launch says "from the Varnick menu"; it is the framework's text, which can't be changed without patching the framework.
  - Screen Recording: once its list stayed empty after Grant, and once macOS prompted; Varnick's Finder reveal and hint stay.
  - From the first launch: Varnick makes its skill link in Claude Code's folder before Claude Code is installed (left on purpose; whether Claude Code's own install minds it is untried), and the hotkey's first press after a launch can hide the panel, which shows itself at each start (the guide says so).
- **What fails in the first hour is fixed before N;** anything else the trial finds becomes a problem of its own.

### The real update and the third release (2026-12-01 and 2026-12-02)

- **N to N+1, through the public feed** (the evening of 2026-12-01, local time): an install of N from its public link, with a terminal pane and a Browser pane open, found N+1 about a second after it opened, downloaded the 141.8 MB zip in about 4 seconds, and was back on N+1 about 3 seconds after Restart Varnick, with its panes kept, the update's signature checked, and no password prompt and no Gatekeeper question.
- **What it found: a scheduled offer opened unseen, in N and N+1.** When the daily check finds an update while the person works in another app, or in Varnick, Sparkle's offer opens behind the front window, where nobody sees it, and nothing on the menu bar icon or its menu says an update is waiting. It comes forward, holding the keyboard, the next time the panel is hidden with the hotkey, where one Return starts the download; it can't restart Varnick without a click, so no work is lost.
- **The fix, the update reminder (fd366cc):** a scheduled check that finds an update opens nothing by itself. The menu bar icon gets the notices' dot and the menu's top line says an update is available and opens the offer; an update put off with Not now has a line of its own, "Restart to update"; closing the offer, or Remind Me Later, brings the dot back at the next daily check. Tried in the virtual machine with test builds: every case it could raise passed.
- **The third release, at the user's word of 2026-12-02:** v2026.12.2-3, build 20261202.0551, from fd366cc, published on 2026-12-02 (UTC) as the latest release; its links, feed and checksums were verified. Its two checks in the virtual machine: the installed N+1 found it on the public feed one second after it opened, the signature was checked 5 seconds after Install, and the new build was running within the same second as the click on Restart Varnick, with its panes kept and no password prompt or Gatekeeper question; and a fresh download from the public latest-release address installed and ran clean (macOS's first-open question, the first-launch line, a terminal pane with its environment, a Browser pane drawn by the bundled engine, "You're up to date!", the second launch's question about automatic checks, and a clean log). The virtual machine's verdict: fit to point a launch at. N+1's own offer of it still arrives the old way, as the third release's notes say.
- **Known and left:** quitting and reopening Varnick drops the update dot until the next daily check; and during the first session, before the second launch asks, Settings › Updates shows the automatic-check switch off.

### Releases N and N+1 (steps 8 and 9)

- **N** is the candidate that passed, published as the releasing doc says, with the LGPL sources and the appcast attached. Its notes: what is new since 2026.10.22; that the peer protocol moved (35), so every Mac, headless host and phone page moves together; that this is the last update by hand; the requirements; where the engine's source is; signed and notarized; the commit, the build and both SHA-256 sums; not affiliated with or endorsed by Anthropic.
- **N, as published:** v2026.12.2, build 20261202.0347, from a1d2b45, published on 2026-12-02 (UTC) with the disk image, the zip, their checksums, the appcast and the engine's source file (SHA-256 486d0010716d73a57981c85c2abc833e19c13ea5e8999c4ec62b84bee2a3ba6a). Its links, feed and checksums were verified, and a clean install from the public link answers "You're up to date". The first candidate (53ffdbc, build 20261202.0238) was never published.
- **N+1** is the next build of main, published within the day: v2026.12.2-2, build 20261202.0438, from a3d15c2, published on 2026-12-02 (UTC). In a fresh copy of the virtual machine N, installed from the real release link this time, finds it, asks the Restart question, installs, relaunches as N+1, and its Browser pane still shows a page. If it doesn't, nothing is launched: the fault is fixed and N+2 proves it, and only N's few installs (the virtual machine's, and anyone who came to GitHub on their own) are left to update by hand.

### The launch kit (stream 4)

Drafts only until the release they describe is out; croft's kit is the model.

- **README:** the first screen says what Varnick is in one line, shows the demo and the download; the features are today's (Chromium pages a session can read and drive, automations, messages between sessions, voice mode, the phone); install and update say it updates itself; the licence is "source available, Fair Source", never "open source".
- **varnick.com:** sections for the new work; every Questions answer re-checked against today's app (notifications, voice mode, updates); checked at a phone's width and a desktop's; deployed through zbc once the user has approved the text.
- **The demo:** the video project's hero re-cut with scenes for the new work, on made-up data only; a landscape video for X and the README's gif from it. No recording of the user's own screen.
- **GitHub:** the description, topics, and a social preview image (uploaded by hand in the repository's settings; GitHub has no API for it).
- **Posts:** a Show HN title and text and the maker's first comment; an X post with the video. Hacker News and X first is the recommendation the user has; Product Hunt later. Each post names what Varnick needs (an Apple silicon Mac, Claude Code) in its first lines, says it is not Anthropic's, and makes no claim the app doesn't meet on a fresh Mac.
- **Product Hunt, when the user picks a date** (2 to 3 hours then): tagline, description, a square thumbnail, a gallery of six, the maker's first comment and the video on YouTube, as croft's kit has.

### Anthropic's terms

- **Decided (2026-12-01): text generation keeps running through the user's own Claude Code,** session summaries and titles included, on by default for a new install. It runs the unmodified `claude` under the user's own login, which the terms name as allowed, and Varnick never sees or offers a login. The user judges this default to be within the terms.
- The releasing doc's "read before the first release that ships the SDK" line is reworded as done (2026-10-21), with a line to re-read the terms before a change in who uses Varnick as large as a launch.

## Testing Decisions

- **There is no test target.** The changes are checked by `make build`, the `make check-*` targets and the hand checks below.
- **Harness seams, at the shared package:** the voice check gains cases for the newer setting alone, both records, neither, and unreadable files (prior art: its skip-warning cases); the slot check asserts the narrowed setting sources appear only with Allowed tools only and never with Skip (prior art: its Allowed tools only command-line cases). Both run without the app.
- **Self-update:** the real update from N to N+1 in the virtual machine (above), and before N, against a test feed the app is pointed at by a setting only a terminal writes: a feed entry with a wrong EdDSA signature is refused, and a checkout build makes no feed request. The test-feed cases ran on 2026-12-01 with two test builds and a throwaway key (The trial, as run); the real update ran from N to N+1 and from N+1 to the third release (The real update and the third release).
- **A stranger's first run, in the virtual machine, by an agent** ("login" marks a step that waits on a Claude Code login there; the virtual machine has none, so those were not reached):
  1. The candidate opens from its disk image with only macOS's first-open question; Move to Applications works, and so does a real drag in Finder; no crash report.
  2. The first launch asks nothing without Varnick's words for why (the local-network question, fixed); the hotkey shows the panel on its first press, after a relaunch too.
  3. Before Claude Code exists there, starting a Claude session says in words what is missing (fixed), and nothing is written into Claude Code's folder (the skill link is left; The trial, as run).
  4. A Browser pane shows a script-heavy public page; its renderer runs from inside the app's Frameworks; it survives quitting and reopening. Passed on 2026-12-01 with bb41b80's build and again on the candidates. A session reads the page (login).
  5. After Claude Code is installed, a session in Home starts without a trust question, answers, and its turn shows (login).
  6. An automation set to Allowed tools only: the editor says Claude Code's own allow rules apply as well as the list, and Run now runs a listed command (login).
  7. Keep sessions running on, then Restart Varnick from the menu: the sessions come back (login).
  8. Screen access grants name Varnick, and Settings offers the restart after Screen Recording.
  9. With no Chrome history and no Bun, history search and the catalog's apps say what they need.
  10. The log has no errors at start that the steps above don't explain.
  Not in the virtual machine: voice mode (no microphone or system audio; its fixed check is covered by the voice check), the Phone page and peers.
- **The site:** pictures at a phone's width and a desktop's before the user sees it; after the deploy, both download links answer and the SHA-256 of the downloaded disk image matches N+1's notes (the releasing doc, step 5).
- What was seen is kept in the problem's local scratch folder; a summary, with no private detail, goes in this option (The trial, as run).

## Out of Scope

- Settings › Peers driving Sparkle for installed Macs (option 04's Upgrade and Restart): after the launch.
- Delta updates, a beta channel, updating a headless host.
- The Phone page and peers on a fresh Mac.
- Fixing what the trial finds beyond the first hour: each becomes a problem.
- The Product Hunt kit, until the user picks a date.
- Changing the published 2026.10.22 or its notes.

## Further Notes

- **Assumptions.** Apple's notary service accepts the app with the Chromium framework (the trial of 2026-12-01 passed, and 2026.12.2's app and disk image are both notarized). Sparkle's installer works under the hardened runtime with the Chromium framework beside it, and replaces an app in the shared Applications folder for an administrator without a prompt: seen with the test builds in the virtual machine, whose account is an administrator's, and with the real releases from the public feed on 2026-12-01 and 2026-12-02. Current Claude Code writes the newer acceptance record (the November notes; the fix holds either way). The time figures are estimates in agent wall-clock, except the release build's, which the trial measured loosely at about 20 minutes for the build and the app's notarization.
- **Why a quiet release first, and never a launch-day release:** the trial has to run on the exact file that is published; a launch-day release would put the first run of the published file in front of everyone at once; and N+1 proves N's updater before anyone relies on it.
- **Option 04 of runs-only-from-a-checkout.** Accepting this option accepts that option as amended above, with its Settings › Peers part left for later. Option 03 there (Varnick's own updater) answers the same question, and option 04's own notes say the two can't both be accepted; setting it rejected is the user's.
- **Settled by the probe of 2026-12-01: a plain statement for Allowed tools only.** Confining a run lost the folder's agent, the project notes and the user's deny rules; holding a run to its list is `allowed-tools-only-cant-hold-a-run-to-its-list`.
- **Decided (2026-12-01): the source offer.** The sources are attached to each release, which promises nothing beyond the page.
