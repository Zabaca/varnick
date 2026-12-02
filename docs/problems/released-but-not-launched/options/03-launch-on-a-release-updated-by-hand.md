---
problem: released-but-not-launched
title: Launch on a release updated by hand, as today, and add self-update after
summary: Option 01 without its stream 3 or step 9, and with nothing in their place. One quiet release with the licences and the two first-hour faults fixed, tried by a stranger's first run, then the launch; the app updates by hand as 2026.10.22 does, and Sparkle follows after. About 9 to 12 hours of agent wall-clock to launch-ready, two sittings of the user's, one release before the launch. Launch-week installs never hear of a newer build unless they come back to GitHub, and after the next protocol bump they stop pairing with newer ones.
status: rejected
reason: The user chose option 01 on 2026-12-01: launch-week installs get updates by themselves, and the update path is proved before anyone relies on it.
---

## Solution

Everything in option 01 except its stream 3 and step 9.

### The path

Three streams at once, after the notarization trial has passed: the engine's licences and source, the two first-hour faults, and the launch kit, whose README and site keep today's update-by-hand wording. Then a candidate, a stranger's first run (the user, about 45 minutes), fixes and a short re-run (the user, about 15 minutes), **release N**, and the launch. About 9 to 12 hours from acceptance to launch-ready; the kit or the licences set the pace.

After the launch, option 01's stream 3 is built and proved (N+1 carrying Sparkle, N+2 to prove it): about 8 to 9 more hours and two more releases.

### What needs the user's word

As option 01, with one release before the launch instead of two, and the two Sparkle releases after it, which accepting this option also covers.

## Trade-offs

- **The soonest launch,** a few hours before option 01's, with the least new code in the release people first meet.
- **Launch-week installs are left behind.** Nothing in the app says a newer build exists. A user learns of one only by coming back to GitHub or the site, and installs it by hand. The fixes for what strangers' Macs find in the first days reach only those who look.
- **Pairing breaks quietly.** The next protocol bump makes a launch-week install refuse to pair with any newer Varnick, saying only that the protocols differ.
- **The Sparkle build reaches only those who come back** for it; everyone else stays on N.

## User Stories

Option 01's, except 6 to 9 and 17, and:

1. As a new user, I want the README and the site to say plainly that I update by downloading the newest build, so that I know to look.

## Implementation Decisions

Option 01's for the licences, the two faults, the candidate and the trial, release N and the kit; the README, the guide and the site keep today's update instructions.

## Testing Decisions

Option 01's, without the self-update checks.

## Out of Scope

Option 01's, and any update path before the launch.

## Further Notes

- **Recommended against** in favour of option 01: about four to five hours sooner, at the cost of every launch-week user's fixes.
- **Assumptions:** option 01's, except those about Sparkle.
