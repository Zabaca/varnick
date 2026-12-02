---
problem: released-but-not-launched
title: Launch on a release that says when a newer one is out, and add self-update after
summary: Option 01 without Sparkle before the launch. Its stream 3 becomes a small notice instead: once a day the installed app asks GitHub which release is latest and, when that is newer than itself, says so with a Download button. One quiet release, tried by a stranger's first run as in option 01, then the launch. Sparkle (option 01's stream 3 and its two-release proof) follows right after. About 10 to 13 hours of agent wall-clock to launch-ready, two sittings of the user's, one release before the launch; launch-week installs learn of every fix but replace the app by hand, at least once more to reach the self-updating build.
status: rejected
reason: The user chose option 01 on 2026-12-01: launch-week installs get updates by themselves, and the update path is proved before anyone relies on it.
---

## Solution

Everything in option 01 except its stream 3 and step 9, which move to after the launch.

### The path

Four streams at once, after the notarization trial has passed:

1. **The engine's licences and source,** as option 01 (2 to 3 hours; untried: up to 4 more).
2. **The two first-hour faults,** as option 01 (about 3 hours).
3. **The newer-build notice** (2 to 3 hours with review).
4. **The launch kit,** as option 01, except that the README and the site say a new build is announced in the app and installed by hand (5 to 6 hours across two or three agents).

Then a candidate, a stranger's first run (the user, about 45 minutes), fixes and a short re-run (the user, about 15 minutes), **release N**, and the launch. The critical path is now the kit or the licences, not self-update: about 10 to 13 hours from acceptance to launch-ready.

After the launch, option 01's stream 3 is built and proved the same way (N+1 carrying Sparkle, N+2 to prove it): about 8 to 9 more hours and two more releases.

### What needs the user's word

As option 01, with one release before the launch instead of two, and the two Sparkle releases after it, which accepting this option also covers.

## Trade-offs

- **Launch-ready a few hours sooner** than option 01, and Sparkle isn't rushed ahead of the launch.
- **New users hear of every fix but install it by hand:** quit, download, drag, as with 2026.10.22. Every launch-week install does that at least once more, to reach the build that updates itself. Some won't, and stay behind.
- **Built twice.** The notice is replaced by Sparkle a few days later; its check, its Settings line and its privacy text are thrown away then.
- **A daily request to GitHub** from launch day, as in option 01, but without Sparkle's question first: the switch is in Settings, on by default.
- **The update path is proved after people depend on it,** on the Sparkle build, rather than before.

## User Stories

Option 01's, except 6 to 9 and 17, and:

1. As a new user, I want Varnick to tell me when a newer build is out, with a button that downloads it, so that I don't miss fixes.
2. As a new user, I want to turn that check off in Settings.
3. As a user who has downloaded the newer build, I want the same install steps as the first time.

## Implementation Decisions

Option 01's for the licences, the two faults, the candidate and the trial, release N and the kit, and:

- **The check:** only in the installed app, once at launch and once a day while it runs, it follows GitHub's latest-release address to learn the latest tag, with no token and no API rate limit, and compares that version with its own. A failed check is silent and tried again at the next interval.
- **What the user sees:** a notice once per new version ("Varnick 2026.12.x is out") and a line in Settings › Peers' This Mac row in place of "update it by downloading the newest build", each with Download, which opens the disk image's link in the default browser. Nothing downloads or installs by itself.
- **The switch:** in Settings, on by default, stored like the other notice switches.
- **Docs:** the README's and the guide's update lines, and the privacy page (the check is one request to GitHub that carries nothing of the user's; GitHub sees the address it comes from).
- **Then Sparkle,** as option 01's stream 3; when it ships, the notice's code is removed in the same change.

## Testing Decisions

Option 01's, without the update from N to N+1 before the launch, and:

- **The comparison** of two versions (the tag's form, with and without a `-2` suffix) is a pure function checked in a harness compiled alone.
- **By hand, in the trial account:** with a test address that names a newer tag, the notice shows once and Download opens the link; with the switch off, no request is made (the log line says so).

## Out of Scope

Option 01's, and Sparkle before the launch.

## Further Notes

- **Recommended against** in favour of option 01: it saves a few hours before the launch and costs every launch-week user at least one more update by hand, and the code is built twice.
- **Assumptions:** option 01's, except those about Sparkle before the launch.
