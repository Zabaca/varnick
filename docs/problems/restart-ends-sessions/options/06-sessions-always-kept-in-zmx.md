---
problem: restart-ends-sessions
title: Sessions are always kept in zmx, with no setting
summary: Every Claude and terminal pane runs in its own zmx session on every install, as it does today with Keep sessions running on, and the setting goes. Restarting, updating or crashing Varnick never ends a session and asks nothing about ending one. Quit, while sessions run, asks whether to keep them running or end them (agreed by the owner on 2026-12-02); with none running it quits at once. Automations, voice, peers and the Phone page need nothing turned on. A Claude pane that can't find `claude` still says to install it. A restart or a shutdown of the Mac still ends sessions, and Claude conversations resume; a logout does not end them (seen in the virtual machine, 2026-12-02). Built in five steps, the Quit question last. About 7 to 8 hours of agent time to a release; the release and the owner's restart of his own Varnick are all that wait on him.
status: accepted
---

## Solution

Option 01 built everything this needs, behind a setting off by default "until SwiftTerm's rendering of a reattached Claude Code screen has been checked" (ADR 0004). That check has been the owner's daily setup for about two months: automations, voice, peers and the Phone page all need the setting, and the owner runs all four. This option turns option 01 on for every install and removes the setting with every code path for it being off.

- Every Claude and terminal pane starts inside its zmx session whenever zmx is next to Varnick. In the app it always is: the build copies the pinned zmx into the bundle beside Varnick's binary. A checkout built without `make` has none; its panes run directly, as every pane does today with the setting off, and Settings › Claude says why in one orange line.
- The launch sweep keeps the session of every restored Claude and terminal pane, as it keeps an app pane's today.
- Restart Varnick, an update's relaunch, a crash, `make run` and `launchctl kickstart -k` leave every session running, and each pane reconnects when first shown. None of them asks about ending sessions. The Restart question lists no pane as ending unless zmx is missing.
- Automations, the voice session, a paired Mac's sessions here and the Phone page's sessions need zmx and nothing else.
- Quit asks whether to keep the running sessions or end them, below.

### What Quit does

**The owner's word, 2026-12-02.** The owner agreed to this behaviour: when sessions are running, Quit asks whether to keep them running or end them; with none running it quits at once. Restart, a crash and a self-update always keep them and never ask about ending.

**Which sessions count.** On this Mac: a Claude, terminal or app pane whose zmx session runs, started or restored and not yet shown; a hidden automation run; the voice session; and any of these that a paired Mac or the phone has open. A pane for a session on another machine doesn't count, since quitting here doesn't touch it. The Phone page's server doesn't count either: its own setting ends it. With none of these running, Quit quits at once.

**The card.** The status menu's Quit (a click, or ⌘Q while the menu is open) brings the panel up, in front of every app and not pinned (the first build pinned it, and a click in another app then left the card waiting behind that app's window: seen in the virtual machine on 2026-12-02), with a card over it shaped like the Restart card (a question, a list, notes, buttons), sized and scrolling as that card does:

- The question: "Keep your sessions running after Varnick quits?"
- Under "Running on <this Mac's name>:", one line per counted session: a pane by its label, as the Restart card lists panes; an automation run by its automation's name followed by "(automation)"; the voice session as "Voice session".
- A note in secondary text: "Kept sessions go on working, on your Claude plan, and reconnect when you open Varnick. A restart of the Mac ends them."
- When an update waits to install at the next quit (the person answered Not now), a second note: "The update installs as Varnick quits."
- Three buttons: **Keep Running** (the default), **End Sessions**, **Cancel**.

**The answers.**

- **Keep Running:** Varnick quits and ends nothing. Every pane reconnects the next time Varnick opens.
- **End Sessions:** Varnick ends every counted session and waits until each is gone, as the end of app servers at Quit waits today; records each automation run still going as ended, with the detail "Ended when Varnick quit"; saves; and quits. The tabs come back at the next open as after a restart of the Mac: a Claude pane resumes its conversation when first shown, a terminal starts a fresh shell, an app starts its server again. A pane a paired Mac or the phone had open shows that the session ended.
- **Cancel:** nothing ends and Varnick stays. The panel goes back to how it was, by the rule the update's Not now already follows: a person who was in the panel keeps it, pinned as it was, with the keyboard where it was; otherwise it hides. A click in another app is Cancel too: the panel hides, as an unpinned panel does, unless the person had pinned it before the card, and then it stays up, pinned, with only the card gone.

**Return and Escape** follow the Restart card a person asks for from the menu, which takes ↩ to go ahead and esc to cancel, not the update's question, which comes up by itself while someone may be typing and so takes both keys as Not now. On the Quit card: ↩ and enter give the default, Keep Running, and Varnick quits; esc is Cancel; every other key, and any key with a modifier, is used up and does nothing. End Sessions takes a click and never a key, as the update question's Restart Varnick does, so a reflex never ends work. The panel hiding while the card shows (the hotkey, a click in another app) is Cancel, as it is for the Restart card. A second Quit while the card shows leaves the card as it is, in front.

**Quits that ask nothing.**

- **Restart Varnick, a crash, `make run`, `launchctl kickstart -k`.** None of these goes through the app's quit: a restart is a signal whose handler only closes saved audio and exits (or, for a newer build on disk, a relaunch that exits the same way), and a crash runs nothing. Nothing asks, nothing ends, and every pane reconnects.
- **The system's quit at logout, restart or shutdown** (an Apple event carrying a quit reason). No question: nobody can answer one there, and a card must never hold up a logout. Varnick ends nothing itself and quits at once. A restart or a shutdown of the Mac then ends the zmx sessions, and at the next open the tabs come back as after End Sessions. A logout does not end them. This option first inferred that it would; the virtual machine check of 2026-12-02 (macOS 26) showed the pane's shell and its zmx daemon running on through two logouts and logins, the same processes, with the pane reconnecting. So after a logout the sessions go on working, on the person's Claude plan, until they log in again or the Mac restarts. If the card is up when the system's quit arrives, the card closes unanswered, nothing ends, and the quit goes through.
- **Sparkle's quit for an update.** When the person chooses Install, Sparkle's installer asks Varnick to quit, and Varnick asks the update's question as it does today: "Install the update and restart Varnick on <name>? Only Varnick restarts, not the Mac.", with Restart Varnick taking a click and Not now taking ↩, enter, esc or its button. Its list now reads "No pane ends: every open pane is kept running." with the count that reconnect, so it asks nothing about ending. Restart Varnick quits with nothing ended and no Quit card. Not now leaves the update to install at the next quit; if that quit is the person's own Quit with sessions running, it gets the Quit card with its update note, and either answer quits and installs the update.
- **Any other quit sent as an Apple event** (a script's `quit app "Varnick"`; Activity Monitor's Quit, inferred to arrive as one): Varnick quits at once and keeps sessions, since nobody may be at the panel to answer and keeping loses nothing.

**From a paired Mac or the phone.** No path quits Varnick from another machine, so the Quit card only ever shows at this Mac. What exists:

- A paired Mac's **Restart Varnick on <this Mac>** (Settings › Peers, the peer `restart` request, offered only while a newer build waits here) is a restart: it keeps every session and asks nothing about ending. Its dry run lists the panes that would end, as this Mac's Restart card does, so it now lists none unless zmx is missing. The request's reply shape is frozen and stays as it is.
- The Phone page's **Restart** restarts one Claude session in place, never Varnick.
- A session's panel tools refuse the keys that quit Varnick.

**Passed over.** A, keep them silently at every Quit (today's behaviour with the setting on): a stranger who quits finds Claude still working with no window and no word of it. C, end them at every Quit: nobody is surprised, but a paired Mac or the Phone page loses its sessions here whenever this Mac quits, and the landing page's yes would read "except Quit". D, keep them and say so once (a card at the first Quit only, and an End Sessions and Quit menu item for good), was the planner's recommendation: it keeps the yes whole and tells a stranger the first time, at the cost of one card ever, and leaves a visible way to stop everything, which is also the first step of removing the app. The owner chose to be asked each time instead; switching to D later changes only build step 5 (below).

**What Keep Running gives** the things that use sessions while Varnick is quit:

- **Paired Macs.** A session another Mac drives here keeps working, and that Mac keeps its screen and keys: the relay lists this Mac's tabs from its saved file and attaches through zmx with Varnick not running (only starting, resuming and ending a session need the running app).
- **The Phone page.** Its server is a zmx session of its own that only its own setting ends, so it stays up through a quit, and it lists and attaches through the same relay.
- **Automations.** Nothing fires while Varnick is quit (a slot under 12 hours old runs once when it is back). A run in progress keeps working; its limits (the time limit, 24 hours waiting on the person, 10 minutes after Done) are applied by the running app, so they wait until it is back (inferred).
- **The voice session.** No new request reaches it while Varnick is quit; one in flight finishes, and on return the tick ends an idle unopened session as it does today.

### The first launch of this build, on an install that had the setting off

On an install that never stored the setting, or stored it off, the update to this build is installed by the old build, whose Restart question lists every started Claude, terminal and app pane as ending, truthfully: it quits with those panes as its children, and its quit ends app servers. They end once. When the new build opens, the tabs come back as they always do after a restart, and each pane, when first shown, starts `claude --resume` or a fresh shell in its folder, now inside zmx. From then on they survive. An install that stored the setting on sees no change at all. The release notes of the release that ships this say the first update ends open sessions once on an install that had the setting off.

### What deleting the app leaves

Finder won't move a running app to the Trash (inferred), so the app is quit first, and with sessions running that Quit asks. After End Sessions nothing of Varnick's runs. After Keep Running, nothing of Varnick's is left to end them: each zmx daemon and its Claude or shell keeps running from the deleted file until it exits by itself or the Mac restarts or shuts down (a logout does not end it; confirmed in the virtual machine, 2026-12-02). An idle Claude waits for input until then; a working one finishes its turn. `/tmp/zmx-<uid>` keeps a socket per session and a `logs` folder that grows with each session (old log files were seen to go after a few days; what removes them is unverified). The README's install section gains one line: to remove Varnick, quit it and choose End Sessions, then move it to the Trash.

### Updates and the zmx pin

- **Sparkle replacing the bundle.** zmx daemons started from the old bundle's `zmx` keep running from that file after Sparkle swaps the bundle, and the new build's `zmx`, the same pinned version, reaches them. The launch trial exercised this: with the setting on, a terminal's clock loop ran on across a real update in a clean virtual machine (released-but-not-launched, option 01's record).
- **The update's question** asks what it does now (above); its list of panes that would end is empty unless zmx is missing, so it reads as a confirmation that the panes reconnect.
- **A bump of the zmx pin** now reaches every install. A zmx release that changes its protocol can't reach the daemons the old one started: the new build can neither attach to them nor end them, and their names are taken, so those panes fail to start while the old Claude processes run on unseen until a restart of the Mac. `docs/releasing.md` gains the rule for such a release, built only when a bump happens: the bundle carries the previous zmx under its own name for one release, the first launch after the update ends the old sessions with it (the panes then resume as after a restart of the Mac), and the release notes' first line says the update ends running sessions once. Sparkle shows the notes in its offer before Install, and the question the old build asks can't know. The pin stays at 0.8.1 until a fix needs a bump.

### The landing page, after the release (the lead's, not this build's)

This option changes nothing under `site/`: the page is being edited on another branch. After the release that ships this, one FAQ sentence changes. In "Do my sessions survive a restart or a closed lid?", the restart sentence as edited on 2026-12-02, "A restart: yes, with Keep sessions running turned on, and Claude conversations resume either way.", becomes:

> A restart: yes, Varnick keeps every session running through its own restarts and updates, and Claude conversations resume after the Mac restarts.

The closed-lid sentence after it already points at a paired machine that stays on, and stays as it is. Until the release the old sentence is true of the published build, so it changes only then. If that branch has not merged by the release, the page on main still names the setting in three more places (the automations line, the voice feature and the requirements answer), which that branch removes. The page's made-up peer row reading "Keep sessions running is off" may stay: an older paired Mac still reports it.

### What waits on the owner

- **The release** carrying this. Every install's panes start in zmx from its next update, and the first update ends the panes open on an install that had the setting off, once, as that install's own question says.
- **His restart of his own Varnick**, for the checks only the main checkout can make (Testing Decisions).

Nothing else waits on him. The README and the guide change with the code and are public from the merge; until the release they describe the next build.

## Trade-offs

- **The landing page can say yes** for anything Varnick does, with no setting to find first.
- **Every feature works out of the box.** Automations, voice, peers and the Phone page lose their "needs Keep sessions running" line and refusal.
- **Quit asks while anything runs.** A person who quits often answers the card each time; ↩ keeps, so the habit loses nothing, and ending takes a click.
- **Sessions outlive a quit only by the person's answer.** Keep Running leaves Claude working and spending on the person's plan with no window; the card says so as they choose it.
- **Memory stays used after Keep Running.** Idle Claude sessions keep their memory until closed, ended at a later Quit, or the Mac restarts.
- **Deleting the app after Keep Running leaves running sessions** until the Mac restarts or shuts down.
- **A logout leaves sessions running** with nobody logged in, working on the person's Claude plan. Varnick ends nothing at a logout and shows no card there, so the way to stop them first is Quit with End Sessions.
- **Terminals come back live** for everyone: the same shell, history and running command, not a fresh shell. Option 01's trade-off, now the default.
- **No exit codes from panes.** zmx's client exits 0 however the session ended, so a pane's exit code is unknown. The one place a stranger meets this, Claude Code missing, is handled in step 3; elsewhere a failed start says "code ?" as it does today with the setting on.
- **A pin bump is a release event.** It ends every install's sessions once, and needs the previous zmx carried for one release.
- **Varnick's sessions sit in the user's own zmx folder.** A person who uses zmx themselves sees Varnick's sessions in their `zmx ls`, and their own zmx (another version) may fail to reach them. Already true with the setting on.
- **Going back a version keeps sessions** (the preference is stored on for older builds), at the cost of a preference written at each launch that this build never reads.

## User Stories

1. As a person who just installed Varnick, I want my Claude sessions to keep working when Varnick restarts or updates, so that I never redo work because of the app.
2. As a person whose Varnick crashed, I want my sessions still running when it opens again, so that a bug in Varnick doesn't cost me work.
3. As a person installing an update, I want the update's question to tell me my sessions will reconnect and ask nothing about ending them, so that I install without worry.
4. As a person on an install that had Keep sessions running off, I want the first update to say which panes it ends, and every later one to end none, so that I know the cost once.
5. As a person quitting Varnick with sessions running, I want to be asked whether to keep them or end them, and to see which they are, so that nothing keeps working without my say.
6. As a person quitting with nothing running, I want Varnick to quit at once, so that a quit with nothing at stake asks nothing.
7. As a person who presses ↩ by habit, I want ↩ on the Quit card to keep my sessions, so that a reflex never ends work.
8. As a person who wants everything stopped, I want End Sessions on the Quit card, so that one click ends every session and quits.
9. As a person who chose Quit by mistake, I want esc or Cancel to leave Varnick and every session as they were, so that a slip costs nothing.
10. As a person removing Varnick, I want to know how to end its sessions first, so that nothing keeps running after the app is gone.
11. As a person logging out or shutting down, I want no card to hold it up, so that the system's quit is never stopped by Varnick.
12. As a person with an update waiting for the next quit, I want the Quit card to say the update installs, so that I know what the quit does.
13. As a person on a paired Mac who restarts Varnick on this Mac, I want every session here kept with nothing asked, so that a restart from afar costs nothing.
14. As a person who never opened Settings, I want automations to run, so that I don't hunt for a setting first.
15. As a person turning on Hey Varnick, I want it to answer without a second setting, so that voice works once Listening and Hey Varnick are on.
16. As a person pairing a second Mac, I want it to start and attach to sessions on this Mac without changing a setting here, so that pairing is enough.
17. As a person on the Phone page, I want this Mac's sessions listed and reachable with nothing turned on, so that the page works at once.
18. As a person driving a session on another Mac, I want it to keep running when that Mac's owner quits Varnick there and keeps sessions, so that my work isn't cut off by a quit.
19. As a person whose Mac has no Claude Code installed, I want a new Claude pane to say Claude Code wasn't found and where to get it, so that I know what to install.
20. As a person whose Mac restarted, I want my tabs back and each Claude conversation resumed when I open its tab, so that I am no worse off than today.
21. As a person with a MacBook, I want to be told how to keep work going with the lid closed, so that I know to run it on a paired machine that stays on.
22. As a person who goes back to an earlier Varnick, I want my sessions still running, so that a downgrade doesn't end them.
23. As a developer with a checkout built without `make`, I want Settings to say zmx is missing and that panes end at restart, so that I know why.
24. As the owner, I want agents to restart Varnick without ending their own sessions on every Mac, not only mine, so that the rule leaving restarts to me can be reconsidered.
25. As a person who uses zmx myself, I want Varnick's sessions to keep working beside mine, so that nothing changes for me.

## Implementation Decisions

The build is five steps, in this order, each ending with `make build` clean and the checks named for it in Testing Decisions. After step 4, Quit keeps every session silently (answer A): a complete state in which nothing is lost. Step 5 adds the Quit question and is the only step that changes if the owner switches to D.

**Step 1. The setting goes, and zmx is always used**
- Settings › Claude loses the Keep sessions running row. In its place, only when zmx is missing: an orange line, "zmx is missing next to Varnick, so panes end when it restarts. Build with make."
- The stored `keepSessionsRunning` preference is written as on at every launch and never read. An earlier build reads it absent as off and its launch sweep would end every session; on, going back a version keeps them, as Text generation's stored default does for its own key.
- `Zmx.isEnabled` (the setting and the binary) goes, and every caller asks whether zmx is there: the pane's start in a terminal, the restored pane's start, a peer's restart of a pane, whether a pane owns its zmx session, the check before ending a restored pane, the Restart question's list, whether a pane not yet started has a session, the zmx listing the board and the tab ticker ask for, the five host requests in step 2, an automation run's start and the Automations section's notice.
- The pane start's "always in zmx" flag, which only take over and the app server used, goes: with the setting gone both values mean the same.
- A restored Claude or terminal pane owns its zmx session whenever zmx is there, as an app pane does now, so the launch sweep keeps it and a never-shown pane that closes ends it.
- The end of app servers at Quit, which ran only with the setting off, no longer runs at any quit; step 5 turns it into End Sessions. The Restart question's "via quit" distinction goes with it: no quit ends a pane, so the list is the same for a restart, an update and a paired Mac's dry run.

**Step 2. Each feature's check and message**
- **Automations.** A run refuses to start only when zmx is missing, with "zmx is missing next to Varnick, so a run has no session to keep out of sight." The Automations section's orange line shows only then, with the same words.
- **Voice.** The "needs Keep sessions running" refusal goes, with its spoken line, its menu note, its log kind, Settings' need line beside Hey Varnick, and the "Needs Keep sessions running" clause in Hey Varnick's detail text. "Needs zmx" stays, first after Hey Varnick, in the refusal and in Settings in the same order.
- **Hosting for peers.** The host's start, open tab, resume of a conversation, restart of a pane and reopen of a tab refuse only when zmx is missing: "zmx is missing next to Varnick on <this Mac>, so another machine can't attach to a session there."
- **The relay's tab listing.** The per-pane note naming the setting goes; a pane not running because zmx is missing gets a note saying that.
- **This Mac's hello** always says its sessions are kept, as a headless host's does. The field stays in the peer protocol with no version change: an older Mac reading it sees on, and this build reading an older Mac's hello that says off still shows "Keep sessions running is off" for that Mac in Settings › Peers and the Mac picker, which is still true of that older build. Settings › Peers shows the on/off part only when it is off.
- **The Phone page** has no code that reads the setting; its tests' made-up notes that name it stay.

**Step 3. A Claude pane that can't find claude**
- A Claude pane in zmx that ends within seconds reports no exit code, so "the login shell found no `claude`" can't be read from status 127, and today such a pane shows "Claude exited immediately (code ?)". When a quick exit of a new Claude pane has no code, Varnick asks the login shell whether `claude` is there (the check the not-found line already makes) and shows the not-found line, with the install page, when it isn't. A pane that resumed, restarted or runs on a peer keeps its own lines. The choice of line is a pure rule beside the existing not-found rule in the package, so `make check-open` covers it. The line shows however the pane was opened: on the prompt when the pane was its tab's last (the Ask Claude Code row), and over the pane beside it, for 15 seconds, in light text on a dark box that reads over a terminal or a page in either appearance, when it came from the split picker, where a pane that ended at once used to close without a word (seen in the virtual machine on 2026-12-02, in the published build too). Where it shows is a second pure rule beside the first.

**Step 4. Docs, agents and the demo gif (everything but Quit)**
- `README.md`: the Automations, peers and Phone page, and Ask out loud items lose the setting; Updates says sessions keep running through an update.
- `docs/guide.md`: the out-of-the-box list drops the setting; "Restarting ends sessions that aren't kept in zmx" becomes a short section on sessions surviving restarts, updates and crashes, what a restart of the Mac or a logout does, and the zmx-missing case. The same section says a closed lid sleeps a MacBook and pauses its sessions until it opens, and that work which must go on with the lid closed runs on a paired machine that stays on (another Mac or a headless Linux host), watched or taken over from the laptop, with a link to Peers. The voice and automations lines drop the requirement.
- `docs/privacy-and-security.md`: the voice session's list of needs drops the setting; the update paragraph says the panes reconnect.
- The demo gif's caption "with Keep sessions running on" and its made-up peer row (the hero's timeline and data in the video folder), re-rendered with the video folder's render script, since the launch points at the README.
- `docs/releasing.md`: section 7's update check runs once, not with the setting on and off; the zmx pin-bump rule above.
- `CLAUDE.md`: the Working here line says sessions survive a restart. The rule leaving restarts to the owner is untouched (Out of Scope).
- The orchestrator agent's restarts line and the custom-apps skill's lifetime line drop the setting.
- `docs/agents/where-it-breaks.md`: every entry that names the setting (app panes and their sweep and Quit; take over's "whatever the setting says"; a terminal treated as a Claude pane; the Phone page server's lifetime; the voice refusal order, twice; the update's quit list), plus Saved state for the preference written on at each launch.
- ADR 0004 gains a dated amendment: the setting is gone, restarts, crashes and updates keep every session, and the pin-bump rule. Other ADRs stay as dated records.
- Code comments that name the setting are updated with the code they sit on.
- Nothing under `site/` (the landing page section above).

**Step 5. The Quit question (last; the only step D would change)**
- One pure rule in the package, beside the update's rule for which quit asks the Restart question and reading the quit the same way (whether it is an Apple event, its quit reason, its sender), decides what each quit does: go through and end nothing; ask the update's question; ask the Quit card; or go through and end every counted session. Its inputs are the quit, whether an update waits, whether the card or the update's question was just answered and with what, and whether any counted session runs. In order: a quit following an answer goes through as answered (End Sessions ends, everything else ends nothing); Sparkle's quit while an update waits asks the update's question, as today; a quit that is not an Apple event, with a counted session running, asks the card; every other quit goes through and ends nothing.
- The quit is cancelled and the card asked in the ordinary run loop, as the update's question is, never by holding the quit (where-it-breaks, The installed app). Answering Keep Running or End Sessions quits again, marked answered, as the update's yes does.
- The card's keys are one pure rule beside the Restart card's key rule: ↩ and enter keep, esc cancels, any other key or a key with a modifier is used up.
- "Which sessions count" is one function in the model, used for both whether to ask and the card's list, so the two can't disagree.
- End Sessions runs the end of every counted session where the end of app servers ran at Quit before step 1, waiting for each zmx session to be confirmed gone and recording each going automation run as ended. The Phone page's server stays.
- No menu item is added; the status menu's Quit keeps its title. End Sessions on the card is the one way to end everything at once, and closing a tab ends one.
- Its docs: the guide's section from step 4 gains the Quit card (what counts, Keep Running, End Sessions, ↩ and esc, that a logout never waits on it); the README's install section gains the removal line; where-it-breaks gains an entry for the Quit rule (which quits ask, which end, that the system's quit is never held); ADR 0004's amendment gains the sentence "Quit asks to keep or end while sessions run, the owner's word of 2026-12-02".
- **To switch to D**, only this step changes: the rule asks only until a stored flag says the card was answered once (Cancel doesn't set it); the card reads "Your sessions keep running", says they reconnect and how to stop them, with Quit (the default), End Sessions and Quit, and Cancel; the status menu gains End Sessions and Quit under Quit; and the docs say so.

## Testing Decisions

- There is no test target. A good check here feeds made-up inputs to a pure rule and reads its answer, as `make check-update` does for the update's quit. The builder runs, in a worktree:
  - **Every step:** `make build`.
  - **Step 1:** `make check-update` (the update's existing rules unchanged) and `make check-mcp` (the relay still builds and serves).
  - **Step 2:** `make check-messages` (a hello still decodes both ways) and `make check-voice`.
  - **Step 3:** `make check-open`, with new cases: a quick exit with no status and a shell that finds no `claude` gives the not-found line; with one that finds it, the "code ?" line; a resumed or restarted pane keeps its own lines; a tab's last pane says its line on the prompt and a new pane from the split picker over the pane that takes its place; a pane that ended cleanly, or that the person closed, says nothing.
  - **Step 5:** `make check-update`, with new cases: the menu's Quit with sessions running asks the card; with none it goes through and ends nothing; the quit after Keep Running goes through and ends nothing, after End Sessions it ends; a logout, restart and shutdown go through and end nothing, with the card up or not; Sparkle's quit with an update waiting asks the update's question, and after its yes goes through and ends nothing; a script's quit goes through and ends nothing; ↩ and enter keep, esc cancels, other keys and modified keys are used up.
  - **Before handing over, on the branch merged with main:** `make build` and every check target: `check-apps`, `check-licences`, `check-mcp`, `check-slots`, `check-runs`, `check-voice`, `check-open`, `check-messages`, `check-scratch`, `check-load`, `check-cookies`, `check-engine`, `check-titles`, `check-transcripts`, `check-update`, `check-first-run`, `check-sparkle`, `check-sparkle-delegate`. The Phone page's own tests are unchanged and need not run.
- **In the virtual machine, before the release** (agents; the virtual machine and its runbook from the launch trial, in the main checkout's local notes for released-but-not-launched; check builds and a test feed as `docs/releasing.md` section 7 describes; no Claude Code login there, so terminal panes stand in for sessions):
  - A fresh install of a check build of this change: Settings has no Keep sessions running row; a terminal pane's clock loop runs on, same process, across Restart Varnick, with no question about ending.
  - A new Claude pane with no Claude Code installed shows the not-found line with the install page: on the prompt from the Ask Claude Code row, and over the pane beside it from the split picker.
  - Menu Quit with the loop running: the card lists the terminal by its label; ↩ quits; the loop is still writing; reopen, the pane reconnects. Quit again: the card shows again; esc: Varnick stays and the loop runs. Quit again and click in another app: the card is cancelled, and the next Quit opens it in front of that app. Quit, End Sessions: zmx lists no Varnick session; reopen, the tab comes back with a fresh shell. Close every terminal tab, Quit: Varnick quits at once with no card.
  - A logout with the loop running and no card up, then again with the card up: neither logout is held. Expected when this was written: after login the loop is gone and the tab comes back. Seen on 2026-12-02: the loop ran on through both logouts, the same process, and the pane reconnected; a restart and a shutdown of the virtual machine ended it.
  - The update from a published build with the setting never stored to a check build of this change, through the test feed: the old build's question lists the terminal as ending; after the update the tab comes back with a shell in zmx. Then a second check build of this change: the update's question lists no pane as ending, Restart Varnick shows no Quit card, and the loop runs across the update. Once more with Not now, then menu Quit: the card carries the update note; Keep Running; the update installs and the loop runs on.
  - Back to the previous published build by hand: the loop is still running.
  - Quit with Keep Running, then delete the app: the loop's process still runs; after a restart of the virtual machine it is gone. Recorded, not fixed.
- **On the main checkout, after the merge and the owner's restart of his Varnick:** a Claude pane with a background subagent across a restart and an update; Hey Varnick answering with no other setting; an automation's Run now; the Quit card listing a Claude pane, a run and the voice session by their names; a paired Mac typing into a session here while this Mac's Varnick is quit with Keep Running; a paired Mac's Restart Varnick on this Mac listing no pane as ending; the Phone page listing and opening a session here while it is quit.

## Out of Scope

- Surviving a restart or a shutdown of the Mac. Conversations resume, as today. (A logout turned out to end nothing: the virtual machine check of 2026-12-02.)
- Keeping a closed MacBook awake: closed-lid-pauses-sessions was closed on 2026-12-02 without building. Work that must go on with the lid closed runs on a paired machine that stays on; this option only says so in the guide.
- Any change under `site/`: the FAQ sentence above is the lead's, after the release.
- Relaxing the CLAUDE.md rule that leaves restarts to the owner. ADR 0004 says it can be once the setting is on by default; whether to is the owner's call, raised after this ships.
- The mechanism for carrying the previous zmx across a pin bump; built with the first bump.
- A list of orphaned sessions, or a way to adopt one into a pane.
- The transcript pane, which stays a direct child.

## Further Notes

- **Verified in the code** (2026-12-02, at 395b990 and again at 147691e): the setting's direct readers are Settings (the row, the voice need line, the `Zmx.isEnabled` definition), the voice session's preflight, the Quit step for app servers and the Restart question's list in the model, the relay's tab listing and this Mac's hello. The readers through `Zmx.isEnabled` are the pane (five places), the model (eight), the automation start and the Automations section. The Mac picker, Settings › Peers and the peer record read a paired Mac's hello field, not this Mac's setting. The Phone page runner, the build views and the peer tabs only mention it in comments. The headless host already says its sessions are kept. zmx is copied into the app bundle by the build. A zmx pane's quick exit shows "code ?" because the not-found check needs a status. The update's question takes ↩, enter and esc as Not now and its Restart by click only; the plain Restart card takes ↩ to restart and esc to cancel; a restart by signal, and the relaunch into a newer build, skip the app's quit; the update's quit is cancelled and sent again after its answer; the status menu's Quit is the only quit a person reaches inside Varnick; the voice session is ended 10 minutes after its last turn, so it is not always running. No request quits Varnick from another machine: the peer protocol's `restart` restarts (its reply shape frozen), the Phone page's Restart restarts one Claude session, and the panel tools refuse the quit key.
- **Inferred and found untrue** (the virtual machine check, 2026-12-02, macOS 26): that the system ends zmx sessions at logout. It does not; a restart or a shutdown does.
- **Inferred, not checked:** that Activity Monitor's Quit arrives as an Apple event; that Finder refuses to trash a running app; that a run's limits wait for the app; what removes old zmx log files.
- **The rendering check** ADR 0004 waited on was never written down as a record; the owner's daily use is the evidence, as the brief for this option states it.
- **Assumption:** the owner's Varnick is the main checkout, so the checks that need Claude, peers and the Phone page are made there after his restart.
- **Assumption:** the card's wording above is what is built. Wording is not a decision left to the owner; a change he asks for later is a small follow-up that leaves the behaviour as it is.
- **Size, in agent time:** build about 3 hours (steps 1 to 4 about 2 hours 15 minutes: about 25 code sites in a dozen files, the not-found fix and a dozen docs with the gif; step 5 about 45 minutes), review about 45 minutes, one fix round about 45 minutes, the virtual machine checks about 1.5 hours, the main-checkout checks about 20 minutes after the owner's restart, a release about an hour (build, notarize, publish, the real update in the virtual machine). About 7 to 8 hours in all. Switching step 5 to D later is about an hour with its review.
