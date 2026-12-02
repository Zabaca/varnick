---
title: Varnick is published but has never been launched
description: Varnick has been a public repository with signed, notarized downloads since October, but it has never been put in front of the people it is for, and the build they would download is six weeks and 204 commits behind main. Nobody but the user has run it on a Mac set up from scratch, the downloaded app can't update itself, varnick.com describes the app as it was on 2026-10-12, and two faults would meet a new user in their first hour.
impact: The work done since October reaches nobody but the user. A launch made today would send people to a build without Chromium pages, automations out of Experimental or messages between sessions, through a page whose answers are out of date. Everyone who installed in launch week would stay on that build unless they came back to GitHub to look, and it would refuse to pair with any newer one. A release that carries the new browser engine can't be published at all until the engine's licences and source travel with it.
severity: high
evidence: The user's words of 2026-12-01 (below). GitHub's release list and download counts, and the repository's settings, read on 2026-12-01. Code, docs and git history read on 2026-12-01 at bb41b80. Claude Code's published legal terms read on 2026-12-01. The notarization trial of the app with the Chromium framework, run on 2026-12-01 from bb41b80 as a check build in a worktree of its own (nothing published): Apple's notary service accepted the app ("Ready for distribution", no issues), it stapled and validated, and a quarantined copy passed Gatekeeper's assessment as notarized by Developer ID.
status: open
---

## What the user said (2026-12-01)

> I'd like to release varnick as well

> I'm talking about launching, not a release. we have already released. just like we did with croft and peat

And, after a readiness review: "lets plan and execute, start the notarization trial". So the plan is wanted now and is carried out once an option is accepted, coming back to the user only where a step needs their word.

A launch here means what croft's and Peat's were: a release a stranger can install and keep, a README and site that say what it is today, a short video, and posts on the channels the user picks, which the user makes from their own accounts. Where to post, and when, is the user's choice.

## Done when

A person who has never run Varnick can download it from the release link onto a Mac set up from scratch, get through their first hour without a step that fails or a page that misleads them, and receive the next release without going back to GitHub; and the launch posts are up.

## Today

Read on 2026-12-01 at bb41b80 unless marked.

### What is published

- **Releases.** Four, the latest `v2026.10.22` (build 20261022.0044, from 9b540da). Its disk image has been downloaded 92 times and its zip twice (GitHub's counts).
- **Main is 204 commits past that release.** Among them: Chromium as the only engine for a Browser pane, which a session can read and drive (ADR 0048; WebKit's page path was deleted on 2026-11-13); automations out of Experimental, with the phone's editor and the Outline append (ADR 0040's amendments of 2026-10-29); messages between sessions, on one Mac and between paired Macs; app messages (ADR 0049); ElevenLabs transcription for spoken requests (ADR 0047); search by block summaries and written titles (ADRs 0050, 0051); transcripts on paired Macs.
- **Pairing across the gap is refused.** Main speaks peer protocol 35 and the published build 34, so a new release and 2026.10.22 refuse to pair, as every protocol bump does.
- **varnick.com** (the page in the repository) was last changed on 2026-10-12. It shows none of the work above, and its Questions answer "Will it tell me when a session finishes?" with "Not yet ... Varnick sends no notifications", which stopped being true with 2026.10.22.
- **The demo.** The README's gif and the video project's hero were last rendered on 2026-10-10.
- **The repository** has one star, no topics, and GitHub's generated social preview.

### What blocks a release

- **The browser engine's licences.** The app carries the Chromium framework, which is under the LGPL 2.1 with Chromium and its libraries under their own licences. The releasing doc forbids shipping it until the licences folder carries the LGPL text, the source offer the LGPL requires and Chromium's third-party notices; today that folder holds only the Apache licence. The framework's resource file shows no credits page or LGPL text to a plain search, though it may be compressed (unverified either way). Its binary carries FFmpeg's strings, so FFmpeg, which Chromium builds under the LGPL, is very likely inside it and its source is owed too (inferred). How the source is offered is a commitment in Zabaca's name and is the user's to decide.
- **Notarization with the framework in the app passed on 2026-12-01.** A check build from bb41b80 was accepted by Apple's notary service ("Ready for distribution", no issues), stapled and validated; a quarantined copy passed Gatekeeper's assessment as notarized by Developer ID with its signature intact, and the Chromium helper carries the hardened runtime. The app is 409 MB unpacked and the check disk image 128 MB (the disk image itself was not notarized: a check build skips that). The build and the app's notarization took about 20 minutes from a fresh worktree (measured loosely). **Still not run:** the by-hand Chromium check from a bundle (the releasing doc, step 3), which is the first time a page would render from the app rather than a checkout; the user said on 2026-11-13 that they would test everything once, at the end.

### What would meet a new user

- **No self-update.** The app tells nobody a newer build exists. The README and guide say to quit and replace it by hand. `runs-only-from-a-checkout` has two proposed ways (option 03, Varnick's own updater driven from Settings › Peers; option 04, Sparkle), both written on 2026-10-08 under the old name, before the disk image and the Chromium framework, with estimates in person-weeks.
- **Voice mode tells people to do something that changes nothing.** Before it starts the hidden voice session, Varnick checks that Claude Code's one-time warning for skip-permissions mode was accepted, and reads only the older record of that acceptance in Claude Code's config file (verified in the code). Claude Code now records acceptance as a setting in the user's own settings file. On the user's Mac both records are present, which is why voice mode works for them. A new user who follows Settings' advice ("run claude --dangerously-skip-permissions once in a pane and accept") gets only the newer record, if current Claude Code writes only that one (the user's notes from November say so; not re-checked here), and voice mode stays refused.
- **Allowed tools only allows more than its list.** An automation set to Allowed tools only starts Claude Code with permission mode "don't ask" and puts its list in the settings Varnick passes, but names no setting sources, so Claude Code also applies the allow rules in the user's own settings and in the folder's shared and local settings (verified that no setting sources are passed; the merge is Claude Code's documented behaviour, not tried here). A run can do whatever those rules allow. The guide and the privacy page say anything not allowed is refused. Whether narrowing the sources also stops the folder's agents, skills or CLAUDE.md from loading is unverified.
- **No first run from scratch has been tried.** The user is the only daily user, on a checkout, with Claude Code, Bun, Tailscale, Chrome and every macOS permission already in place. Nothing has checked what a Mac with none of them sees.

### Anthropic's terms

The releasing doc asks for Anthropic's legal agreements to be read before the first release that ships the Agent SDK. The notices file records that the maintainer read them on 2026-10-21, before 2026.10.22 (the commit that recorded it is the one that release was built from). The record says they were read, not what was concluded. Today's text (read 2026-12-01) says third-party developers may not offer Claude.ai login in their own applications "or route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users", and that this does not prevent "an end user from signing in to the unmodified Claude Code binary with their own Claude subscription". Varnick's text helper runs the user's own, unmodified `claude`, under the user's own login, to write Varnick's own text: spoken answers, session summaries and titles (ADRs 0029, 0050, 0051). Its Claude panes are plainly the second case. Whether the helper is too is a reading the user should make before many people run it. If it is not, the way back is this Mac's model (or the user's own server) as the default; option 02 of `text-generation-ignores-the-claude-subscription` answered the SDK's licence, not this, since it too runs on the user's plan.

### Related problems

- `runs-only-from-a-checkout`: options 01 and 02 shipped; 03 and 04 proposed (self-update).
- `two-browser-panes`, option 02: in progress; what is left is the hand checks and the licences (its notarization trial passed on 2026-12-01).
- `text-generation-ignores-the-claude-subscription`: option 01 shipped (the text helper).
