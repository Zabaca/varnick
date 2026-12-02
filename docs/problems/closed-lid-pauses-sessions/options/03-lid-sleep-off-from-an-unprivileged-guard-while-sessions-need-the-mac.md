---
problem: closed-lid-pauses-sessions
title: Turn lid sleep off from an unprivileged guard while a session needs the Mac, on power
summary: No setting. While the Mac is on power, isn't running hot, Varnick is running and a session on it is working or open on another Mac or the phone (and for 10 minutes after), a small guard process of Varnick's, running as the person and not as root, sets the kernel's clamshell sleep bit through the root power domain's set-clamshell-sleep-state call, which Apple's published kernel source lets any process make. With the lid closed the Mac stays awake; otherwise it sleeps on lid close as it does now. The bit outlives whoever set it, so the guard clears it whenever a condition stops holding, when Varnick ends in any way, and at every start. Rejected on 2026-12-02, before its spike was run.
status: rejected
reason: On 2026-12-02 the owner decided a closed lid needs no engineering in Varnick ("use an always on paired machine", relayed by the lead), before this option's spike was run. A session that must outlast a closed lid runs on a paired machine that stays on, another Mac or a headless Linux host, and the laptop watches it or takes it over. The research here stays as the record of why.
---

**Rejected on 2026-12-02, before anything was run** (see the reason above). What follows stays as written, as the record of what could keep a closed MacBook awake without root and what that would have cost. The spike, the hand test, the owner's checks and the open questions it names were never run or asked, and nothing waits on them.

## Solution

The owner's target (2026-12-02): the landing page answers yes to "Do my sessions survive a closed lid?", with no setting. Options 01 and 02 were written for a setting, off by default, on the owner's Air alone. For a public app on every MacBook, by default, the problem's three constraints still hold: only on power, let go when hot, nothing left awake after a quit or crash.

### What can keep a closed MacBook awake with no display, without root

Read on this Mac (macOS 26.5.1, its SDK headers and man pages) and in Apple's published sources (the kernel's root power domain and its user client, powerd's assertion code in the PowerManagement project, IOKit's private power header), 2026-12-02:

- **PreventUserIdleSystemSleep** (what each claude holds while it works): no. The SDK header says the system "may still sleep for lid close".
- **PreventSystemSleep** (what `caffeinate -s` takes; option 01): any process may take it, but the SDK marks it deprecated and "not supported in any OS X releases", and caffeinate's man page says it holds only on AC. In powerd's published source, on Apple Silicon a PreventSystemSleep assertion turns lid sleep off only when it carries an "applies on lid close" property, or WindowServer's hot-plug property, and setting the first needs a private Apple entitlement. So a plain one, as Varnick or `caffeinate -s` would take, very likely does not keep a closed Air awake (inferred from source; untested on hardware; the spike's second phase tests it).
- **NetworkClientActive** (option 01's fallback): any process may take it, and the header says it keeps the system awake "as long as the system is on AC power", but powerd's lid logic doesn't count it, and the header allows it to be ignored "under battery, thermal, or user circumstances" (inferred no; not in the spike).
- **The clamshell sleep state call** (selector 12 on the root power domain's user client, declared in the SDK and documented nowhere): in the published kernel source the call has no privilege or entitlement check, and the user client asks for no entitlement, so a process running as the person can make it. It sets one bit the kernel reads at lid close: while it is set, closing the lid doesn't sleep the Mac. Three things about that bit, all read in the source:
  - it outlives the process that set it: closing the connection doesn't clear it, and only another call or a restart of the Mac does;
  - once set, the lid decision ignores AC, so on battery the Mac also stays awake;
  - it is the same bit powerd sets for its own reasons (an external display, WindowServer while it handles a display being plugged in), so powerd can clear it, and a clear from us clears powerd's too.
  An open source agent tool's wake helper uses this call from an unprivileged login agent and records one reported pass on a macOS 26 MacBook with the lid closed; a popular keep-awake app's open source closed-display helper calls it to switch lid sleep back on. Whether it works on the owner's Air is untested: the spike's first phase.
- **`pmset disablesleep`** (option 02): needs root, is not in pmset's man page on this Mac, and is system-wide.
- **macOS's own clamshell mode:** AC plus an external display; not how a MacBook in a bag or on a desk is used.

So the one way without root is the clamshell call, and its cost is that the bit fails open: Varnick has to make sure it is cleared.

### What a default-on behaviour can safely be

The bit is held exactly while all of these are true, and cleared the moment any stops:

- **The Mac is on power** (the providing power source is AC). The kernel won't check this once the bit is set, so the guard does.
- **It isn't running hot:** the thermal state is nominal or fair; serious or critical clears it.
- **Varnick is running.** After a quit (under every answer to the restart option's Quit question), a crash or a restart, a closed Mac sleeps as it does today and kept sessions pause until it wakes.
- **A session needs the Mac:** a Claude session on this Mac is working or has background tasks, a hidden automation run or the voice session is going, or another Mac or the phone has one of this Mac's sessions open; and for 10 minutes after the last of these, so a gap between turns doesn't sleep a closed Mac mid-conversation.

The second choice for the owner is the last condition:

- **While a session needs the Mac** (recommended): a closed MacBook on a charger with idle sessions still sleeps, overnight included, as every MacBook does today. A paired Mac can't start a new session on a closed Air that has gone to sleep.
- **Whenever Varnick runs on power:** a paired Mac can always reach a closed Air on a charger, but every MacBook with Varnick open never sleeps on its charger with the lid closed, a change in how a laptop behaves that a stranger never asked for.

With the lid closed, the internal display has to be off, both for heat and so that the screen lock (macOS's own "require password after the display turns off") applies. Whether macOS turns it off by itself with the bit set is unverified; the other project asks for it with `pmset displaysleepnow` at each lid close. The spike reads the display's state; if it stays on, the guard asks for display sleep at lid close (that pmset verb needs no root, unverified).

There is no setting and no switch, as the owner asked. While the bit is held, the status menu shows one line, "Awake with the lid closed: on power, 2 sessions working"; nothing else changes on screen. A person who wants a closed Mac to sleep regardless can quit Varnick.

### The guard

The bit can't be left to Varnick's own process, since a crash or a kill would leave it set. A guard is Varnick's own binary run in a mode of its own (as the relay is), started by Varnick at launch on a Mac that has a lid (the clamshell state is in the registry) and never by the relay, the headless host or any other command-line mode:

- **It owns the bit.** Varnick sends it one line when the need starts or stops; the guard combines that with its own reading of AC and thermal state, so a hung Varnick can't hold the bit on battery or when hot. It writes its state back on each change (holding, on battery, hot, refused with the call's code), and each change is one line in Varnick's log.
- **It clears the bit at its start,** before anything else, which covers a guard that was killed with the bit set.
- **It follows Varnick's life by its process id,** not only by a pipe: a pane's terminal inherits descriptors (the reason the SIGTERM pipe is close-on-exec), and an inherited write end would keep a pipe open after Varnick died. When Varnick's process ends in any way, a kill included, the guard clears the bit and exits.
- **It clears and exits on SIGTERM and SIGINT.** Restarts match only the bare binary path, so `make run` and `scripts/restart.sh` don't signal it; it sees Varnick end instead.
- **It sets the bit again** on each power-source change and every 30 seconds while holding, since powerd may clear it.
- **Varnick watches the guard.** If the guard ends, Varnick clears the bit itself (the call needs no privilege) and starts it again; at its own launch, Varnick clears the bit before starting the guard.

What is left: Varnick and its guard both killed at the same instant with SIGKILL leaves lid sleep off until Varnick next opens or the Mac restarts. A Mac in that state sleeps on low battery and on thermal emergency as the kernel always does.

### The hand test it would have needed (never run)

A spike, written by a builder as one small program (about 30 minutes), run on the owner's MacBook Air as the signed-in person, never with sudo:

1. It refuses to start on battery or with an external display connected, and prints the power source, the thermal state, the number of displays and the registry's "clamshell causes sleep" value.
2. **Phase A, the clamshell call:** it sets the bit and prints the call's return code, then says aloud and prints "Close the lid now", and waits for the lid to read closed.
3. Every 5 seconds it appends a line to a file: the wall clock, the time since boot, the thermal state, whether the internal display is asleep, and the lid state. A gap of more than 20 seconds between lines means the Mac slept.
4. **Phase B, PreventSystemSleep alone:** six minutes after the lid closed it takes the assertion `caffeinate -s` takes, then clears the bit. If the assertion doesn't keep a closed Mac awake, the Mac sleeps at that moment, which also shows that clearing the bit with the lid closed sleeps the Mac at once.
5. When the lid opens after phase B, or at a hard limit of 20 minutes, it releases everything, clears the bit, and prints the verdict: phase A awake for how many of its 360 seconds and whether the display slept; phase B awake, or asleep after how many seconds; the highest thermal state; and the sleep and wake lines `pmset -g log` has for those minutes.
6. It clears the bit on Ctrl-C, on SIGTERM and at the limit. Run with one argument it only clears the bit, for after a force quit; a restart of the Mac also clears it.

**What the owner would have done:** with the Air on its charger and no display attached, the spike is started (an agent starts it over the pairing link, or he runs one command in a terminal on the Air); when it says "Close the lid now" he closes the lid and leaves it shut for 13 minutes; then he opens it and reads the verdict lines, or an agent reads the file.

**What the verdict would have decided:**
- Phase A awake and phase B asleep: build this option.
- Phase B awake as well: option 01's assertion is enough, and better, since macOS drops an assertion when its process dies. Option 01 is then rewritten to this option's conditions with no setting, and this one is set aside.
- Phase A asleep: nothing without root keeps the Air awake. The only way left is option 02's root helper, which needs an administrator password once on every MacBook; that can't be a default, so the landing page keeps "a closed lid pauses them".

### What it would have needed from the owner

- **The spike's 13 minutes at his Air** (above). Nothing here can be tried on a Mac without a lid, and the virtual machine has none.
- **No setting, and the condition** (while a session needs the Mac, or whenever Varnick runs on power): it changes how every MacBook with Varnick behaves when its lid closes.
- **His checks at the Air** after the build (Testing Decisions), and **the release** that ships it, with the landing page's sentence.

## Trade-offs

- **The landing page can say yes for a closed lid on power,** with no setting and no administrator password.
- **Rests on an undocumented call.** The selector is declared in the SDK but documented nowhere. If a later macOS adds a check, the call returns an error, the guard reports it, nothing is held and the Mac sleeps on lid close as before: it fails asleep, never awake.
- **The bit fails open.** Unlike an assertion it outlives its owner, so the guard and its rules above are what keep a quit or crash from leaving a Mac awake. The one gap is both processes killed at once.
- **Shared with powerd.** powerd may clear the bit (Varnick sets it again within 30 seconds), and Varnick's clear also clears powerd's hold, for example while an external display is plugged in. The kernel keeps a docked Mac on power awake through its separate desktop-mode test, so the effect should be small; on Apple Silicon this is unverified.
- **A bag with a power bank counts as power.** A MacBook in a bag on a battery pack, with a session working, stays awake until it runs hot (serious clears the bit) or the work ends and the 10 minutes pass.
- **A second process.** One small guard per Mac with a lid while Varnick runs.
- **Restarts aren't bridged.** A restart of Varnick with the lid closed (a paired Mac's upgrade request, say) lets the Mac sleep until the lid opens; sessions pause, they don't end.
- **Varnick's own sleep rule only while it runs.** Sessions kept through a quit pause when a closed Mac sleeps.

## User Stories

1. As a person with a MacBook on its charger, I want to close the lid while a Claude session works and find the work done when I open it, so that a laptop can be shut on the desk.
2. As a person who unplugs and closes the lid, I want the Mac to sleep as it always has, so that it doesn't drain the battery or heat up in a bag.
3. As a person whose closed Mac runs hot, I want it to sleep, so that a fanless MacBook doesn't overheat.
4. As a person whose Varnick crashes or is force quit, I want the Mac to sleep on lid close again, so that Varnick never leaves it awake.
5. As a person who quits Varnick, I want a closed Mac to sleep as it does without Varnick, so that quitting gives the Mac back.
6. As a person with idle sessions and a closed Mac on its charger overnight, I want it to sleep, so that Varnick doesn't change my laptop for nothing.
7. As a person driving a session on a MacBook from another Mac, I want that MacBook to stay awake with its lid closed while I work there, so that my session isn't cut off.
8. As a person on the Phone page, I want a closed MacBook on power to stay reachable while I use one of its sessions, so that the page keeps working.
9. As a person, I want the menu to say when Varnick is keeping a closed Mac awake and why, so that I know before I close it.
10. As a person, I want the display off and the screen locked by macOS's own rule while the closed Mac stays awake, so that the Mac is as safe as when it sleeps.
11. As a person with an external display, I want macOS's own clamshell mode to work as always, so that Varnick doesn't change a docked Mac.
12. As a person on a Mac with no lid, I want nothing of this to run, so that a desktop Mac carries no extra process.
13. As a person on a later macOS that refuses the call, I want the Mac to sleep on lid close as before, so that a change in macOS never leaves it awake.
14. As an automation's owner, I want a run in progress to finish with the lid closed on power, so that scheduled work isn't paused by closing the laptop.

## Implementation Decisions

- **The decision** is one pure function in the package: from the need (and when it last held), AC, the thermal state and whether Varnick is alive, it gives hold or release and the reason (on battery, hot, nothing needs the Mac, Varnick gone). The guard and Varnick's menu line both use it.
- **The need** is worked out in Varnick every 30 seconds and on each turn change it already sees: any Claude pane on this Mac whose session runs, opened or not, with its turn working or with background tasks (from the turn files the board reads); a hidden run or the voice session going; or a session here controlled or watched from another machine or the phone (its zmx session has a client that isn't this Mac's pane, or its control label names another machine). It holds for 10 minutes after the last of these.
- **AC** is the providing power source type in IOKit's power source snapshot, read at start and on the power-source notification, as option 01 planned. **Thermal** is the process's thermal state and its change notification.
- **The call** opens the root power domain's user client and makes selector 12 with one input, 1 to set and 0 to clear, checking the return code. It is made by the guard, and by Varnick only to clear (at launch and when the guard has ended).
- **The guard** is a mode of Varnick's binary, started only from the app's launch and only on a Mac with a lid; its rules are in The guard, above. It is named in the log on each change ("Varnick: lid: holding (on power, 2 sessions working)", "released: on battery").
- **The display:** if the spike shows the internal display staying on with the bit set, the guard asks for display sleep once at each lid close while holding.
- **The menu line** shows while the guard reports holding. No icon change, no setting, no menu switch.
- **Docs:** the guide's sleep paragraph; the privacy page names the call, the guard and what is left if both are killed; the README and the landing page's restart-or-lid answer; where-it-breaks gets an entry for the guard (the bit outlives its owner; clear at every start; process-id watch, not a pipe alone; restarts don't reach the guard; powerd shares the bit); an ADR records the call and why not an assertion or a root helper.

## Testing Decisions

- No test target. **One seam:** the decision function, over a table of made-up cases, in a new check program built the way `make check-slots` is: on power and not, each thermal state, need held and lapsed at 9 and 11 minutes, Varnick gone.
- **The spike** (above) first, as the gate.
- **After the build, on the owner's Air** (about 30 minutes of his, with an agent): a Claude session working, lid closed on power for 10 minutes, the session's clock loop has no gap and the menu line showed before closing; unplugged with the lid closed, the Mac sleeps within seconds; idle sessions, lid closed on power, the Mac sleeps after the 10 minutes; Quit with the lid open, then close it: it sleeps; `kill -9` of Varnick with the bit held: the guard clears it (the registry's value and a sleep on lid close); `kill -9` of the guard: Varnick clears it and starts another; an external display attached: macOS's clamshell mode works as before.
- **On a Mac with no lid** (any agent, a worktree build): no guard process runs, and nothing is logged about the lid.
- `make build` and every `make check-*` target clean on the merged result.

## Out of Scope

- A setting or a switch (the owner's word of 2026-12-02).
- Keeping a Mac awake while Varnick isn't running.
- Bridging a restart of Varnick.
- Telling paired Macs whether a MacBook will stay awake.
- A root helper; option 02 stays on record for the case the spike rules this out.
- Macs on battery, under any condition.

## Further Notes

- **Verified** by reading: the SDK headers on this Mac (the two assertions' text, selector 12 declared with no documentation); caffeinate's man page (`-s` only on AC); pmset's man page (no `disablesleep`); the published kernel source (no check on selector 12, the bit kept after the client closes, the lid decision ignoring AC once the bit is set, the bit cleared only at boot or by a call, the desktop-mode test); powerd's published source (a PreventSystemSleep assertion counts against lid sleep on Apple Silicon only with the lid-close property or the hot-plug one; the lid-close property needs a private entitlement). Published sources may lag the shipped macOS.
- **Not verified:** that the call works unprivileged on macOS 26 on the owner's Air; that the display sleeps by itself with the bit set; that `pmset displaysleepnow` needs no root; how desktop mode behaves on Apple Silicon when the bit is cleared.
- **No result of the `caffeinate -s` lid test the problem's evidence mentions was ever recorded:** nothing in this repository, its history, the local problem notes or the owner's records that could be read. The spike's phase B would have made that test.
- **Assumption:** 10 minutes of grace, 30 seconds between need readings, and serious as the thermal limit (option 01's choice).
- **Left open at rejection:** while a session needs the Mac, or whenever Varnick runs on power. The recommendation was while a session needs the Mac.
- **Left open at rejection:** a menu line only, or also an icon change while holding (option 01's cup). The recommendation was the menu line only; the icon already carries the notices' dot.
- **Size, had it gone ahead, in agent time:** the spike about 30 minutes, then about 15 minutes of the owner's. After a pass: build about 3 hours (the guard mode, the decision function and its check, the need, the menu line, docs and an ADR), review about 45 minutes, one fix round about 45 minutes, the checks at the Air about 30 minutes of the owner's with an agent, and a release about an hour, or none if it rides with the restart option's. About 6 hours of agent time and 45 minutes of the owner at the Air.
