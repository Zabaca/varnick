---
title: Varnick is published but has never been launched
description: Varnick has been a public repository with signed, notarized downloads since October, but it has never been put in front of the people it is for, and the build they would download is six weeks and 204 commits behind main. On a Mac set up from scratch it has only been opened, in a virtual machine with no Claude Code login; the downloaded app can't update itself; and varnick.com describes the app as it was on 2026-10-12.
impact: The work done since October reaches nobody but the user. A launch made today would send people to a build without Chromium pages, automations out of Experimental or messages between sessions, through a page whose answers are out of date. Everyone who installed in launch week would stay on that build unless they came back to GitHub to look, and it would refuse to pair with any newer one.
severity: high
evidence: The user's words of 2026-12-01 (below). GitHub's release list and download counts, and the repository's settings, read on 2026-12-01. Code, docs and git history read on 2026-12-01 at bb41b80. Claude Code's published legal terms read on 2026-12-01. The notarization trial of the app with the Chromium framework, run on 2026-12-01 from bb41b80 as a check build in a worktree of its own (nothing published): Apple's notary service accepted the app ("Ready for distribution", no issues), it stapled and validated, and a quarantined copy passed Gatekeeper's assessment as notarized by Developer ID. Option 01's streams 1 (the engine's licences and source, reviewed twice) and 2 (the first-hour faults), merged on 2026-12-01 as 30a51b4 and d3e5ccd, and their reviews. A first launch and the Chromium check from a bundle in a clean macOS virtual machine on the user's Mac, run by an agent on 2026-12-01 (its recipe and notes kept in the problem's local scratch folder). The trial that followed in the same virtual machine, driven by agents on the evening of 2026-12-01 (first run, a drag install, the update cases, a second candidate, and the published build from its public link; notes and screenshots kept in the same folder), and the merges it led to, up to a3d15c2. Release v2026.12.2 and its assets, read from GitHub on 2026-12-02.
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

Read on 2026-12-01 at bb41b80 unless marked. Where it stands on 2026-12-02, at a3d15c2, is marked as such; option 01 has the path and what is left.

### What is published

- **Releases.** Five. The latest is `v2026.12.2` (build 20261202.0347, from a1d2b45), published on 2026-12-02 (UTC): option 01's release N, with the engine's source attached and the appcast that installed copies read (2026-12-02). Before it, `v2026.10.22` (build 20261022.0044, from 9b540da), whose disk image had been downloaded 92 times and its zip twice (GitHub's counts, 2026-12-01).
- **Main was 204 commits past 2026.10.22.** Among them: Chromium as the only engine for a Browser pane, which a session can read and drive (ADR 0048; WebKit's page path was deleted on 2026-11-13); automations out of Experimental, with the phone's editor and the Outline append (ADR 0040's amendments of 2026-10-29); messages between sessions, on one Mac and between paired Macs; app messages (ADR 0049); ElevenLabs transcription for spoken requests (ADR 0047); search by block summaries and written titles (ADRs 0050, 0051); transcripts on paired Macs. 2026.12.2 carries all of it (2026-12-02).
- **Pairing across the gap is refused.** 2026.12.2 speaks peer protocol 35 and 2026.10.22 speaks 34, so the two refuse to pair, as every protocol bump does; 2026.12.2's notes say to upgrade every Mac, headless host and phone page together (2026-12-02).
- **varnick.com** (the page in the repository) was last changed on 2026-10-12. It shows none of the work above, and its Questions answer "Will it tell me when a session finishes?" with "Not yet ... Varnick sends no notifications", which stopped being true with 2026.10.22. Its new text is drafted on a branch and waits for the user's read; nothing is deployed (2026-12-02).
- **The demo.** The README's gif and the video project's hero were last rendered on 2026-10-10. The re-cut is on a branch, not merged (2026-12-02).
- **The repository** has one star, no topics, and GitHub's generated social preview; they change at the launch.

### What blocked a release (cleared: release N is out)

- **The browser engine's licences: done, bar the user's choice of offer.** Since 30a51b4 the app's licences folder carries the LGPL 2.1 text, Chromium's third-party notices, the notices of what zebkit compiles in outside Chromium's list (Playwright, a yaml library and pixelmatch, found in review), and a statement of where the engine's source is. The source is one more file attached to each release (about 36 MB by the builder's measure), built reproducibly by a script from public repositories pinned by commit: zebkit with its patches, FFmpeg as Chromium builds it, and Chromium's other LGPL parts, at the revisions built, with the rest of Chromium pointed to at its public repository. The release build refuses when the engine it fetches and the licence pins differ. zebkit 0.4.0's archive carries no notices, so they come from 0.5.0's, which the reviewer compared: the same Chromium release and build profile. Still unverified: that the 0.4.0 archive was built from its tag. The source offer was decided with the pick on 2026-12-01: attached to each release, as 2026.12.2's is. Left for the user: the judgements below, which don't block the work.
- **Notarization with the framework in the app passed on 2026-12-01.** A check build from bb41b80 was accepted by Apple's notary service ("Ready for distribution", no issues), stapled and validated; a quarantined copy passed Gatekeeper's assessment as notarized by Developer ID with its signature intact, and the Chromium helper carries the hardened runtime. The app is 409 MB unpacked and the check disk image 128 MB (the disk image itself was not notarized: a check build skips that). The build and the app's notarization took about 20 minutes from a fresh worktree (measured loosely). **The Chromium check from a bundle passed on 2026-12-01** (the releasing doc, step 3, run for the first time), in a clean macOS 26.6 virtual machine on the user's Mac, with the notarized build of bb41b80 opened as a download: a script-heavy page rendered and a video played, the renderer ran from inside the app's Frameworks, and the page survived quitting and reopening. No crash reports; the virtual graphics caused no fault. 2026.12.2's app and disk image are both notarized (2026-12-02).

### What would meet a new user

- **Self-update is merged (b6a849c) and released (2026-12-02).** From 2026.12.2 on, the installed app asks at its second launch whether it may check once a day, and installs only when the user chooses Install. The published 2026.12.2, installed from its public link in the virtual machine, read the real feed and answered "You're up to date". An update through that feed is proved only once the next release is out and an install of 2026.12.2 updates itself to it: option 01's next step. Installs of 2026.10.22 replace the app by hand once more; 2026.12.2's notes say so. `runs-only-from-a-checkout` option 04 is the same work, in progress as amended by option 01.
- **The two first-hour faults are handled (d3e5ccd).** Voice mode's check now counts Claude Code's skip-permissions warning as accepted by either record of it, the older one in the config file or the newer one in the user's settings file (the only one Claude Code 2.1.334 writes), so following Settings' advice starts voice mode. Allowed tools only is stated plainly instead of fixed: the editor, the phone's form, the automation tool, the guide and the privacy page say that the allow rules in the user's own and the folder's Claude Code settings apply as well as the list, because a probe showed that narrowing what Claude Code reads also loses the folder's agent, the project notes and the user's deny rules. Holding a run to its list is `allowed-tools-only-cant-hold-a-run-to-its-list`.
- **A stranger's first run has been tried, without a Claude login (2026-12-02).** It ran in a clean macOS 26 virtual machine on the user's Mac, driven by agents, in place of a test account (the user's amendment of 2026-12-01); option 01 lists what it found, what was fixed and what was left. The virtual machine has no Claude Code login, so a Claude session in the installed build on a Mac that is not the user's has never run, nor have voice, automations running, the Phone page or peers: those are unproven at the launch. The user is still the only daily user, on a checkout, with Claude Code, Bun, Tailscale, Chrome and every macOS permission already in place.

### For the user's judgement (from the licences review; none blocks the work)

- **Is the source complete enough?** The attached file holds zebkit, its patches and the engine's LGPL parts; the rest of Chromium needed to rebuild the engine is pointed to at Chromium's public repository rather than attached. Whether that is the complete source the LGPL asks for is a reading of the licence.
- **Is pointing at another party's server acceptable?** That repository is Google's. If it moved or changed, the part of the source Varnick points to would no longer be where Varnick says.
- **Can a person really swap in their own engine?** The LGPL expects someone to be able to run the app with an engine they built themselves. Varnick is signed and notarized, so a swapped engine means re-signing the whole app on their own Mac. That works in principle and has not been tried by hand.
- **Does Varnick's own licence allow what the LGPL needs?** The LGPL asks that people may change the engine for their own use and take the app apart to debug those changes. Whether Varnick's licence already permits that, or needs a sentence saying so for the engine, is the user's reading.

Loose ends from the same review, neither blocking: the licences script's step that refreshes the notices can't be run the way its docs say (the new guard stops it and no build target runs it; a should-fix from the re-review, which matters at the next engine update), and the CSS tokenizer inside Playwright's bundle carries no attribution (believed public domain; unverified).

### Anthropic's terms

The releasing doc asks for Anthropic's legal agreements to be read before the first release that ships the Agent SDK. The notices file records that the maintainer read them on 2026-10-21, before 2026.10.22 (the commit that recorded it is the one that release was built from). The record says they were read, not what was concluded. Today's text (read 2026-12-01) says third-party developers may not offer Claude.ai login in their own applications "or route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users", and that this does not prevent "an end user from signing in to the unmodified Claude Code binary with their own Claude subscription". Varnick's text helper runs the user's own, unmodified `claude`, under the user's own login, to write Varnick's own text: spoken answers, session summaries and titles (ADRs 0029, 0050, 0051). Its Claude panes are plainly the second case. Whether the helper is too was put to the user with the pick: on a fresh install it has each user's own Claude Code write session summaries and titles in the background, on their plan. The user read the question on 2026-12-01 and judges this default to be within the terms ("it is within terms"); the default stays, for new installs too.

### Related problems

- `runs-only-from-a-checkout`: options 01 and 02 shipped; 04 (Sparkle) accepted on 2026-12-01 as amended by option 01 here and in progress (merged as b6a849c; Settings › Peers driving it is left); 03 proposed.
- `two-browser-panes`, option 02: in progress; what is left is the hand checks (its notarization trial passed on 2026-12-01, and its licences landed with stream 1 here).
- `text-generation-ignores-the-claude-subscription`: option 01 shipped (the text helper).
- `allowed-tools-only-cant-hold-a-run-to-its-list`: left by stream 2; two proposed options, after the launch.
