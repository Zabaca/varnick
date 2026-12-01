---
problem: allowed-tools-only-cant-hold-a-run-to-its-list
title: A hook in Varnick's own settings refuses any call not on the list, with every setting source kept
summary: A run set to Allowed tools only gets one more hook in the settings Varnick already passes, run before every tool call, that refuses a call of any tool needing permission unless the automation's list covers it. Every setting source stays, so the folder's or the user's agent, the project notes, the user's own hooks and plugins and the user's deny rules all still apply; the hook can only narrow what Claude Code would allow, never widen it. Untried: a probe like the one of 2026-12-01 decides it first. About 4 to 6 hours of agent wall-clock with review, after the launch. Recommended.
status: proposed
---

## Solution

An automation set to Allowed tools only is held to its list by a gate Varnick adds to the run, instead of by changing what Claude Code reads. Claude Code still loads everything it loads at the keyboard; before each tool call, the gate checks the call against the automation's list and refuses it when the list doesn't cover it. A call Claude Code would refuse anyway stays refused. A refused call is answered with a reason that names the list, so Claude goes on or ends and the run's result says what was refused.

The editor, the phone's form, the automation tool's description, the guide and the privacy page then say that the run is held to its list, and the user's own deny rules still win.

## Trade-offs

- **Keeps everything narrowing lost.** The agent, from the folder or the user's own agents folder; the folder's and the user's project notes; the user's own hooks and plugins; the user's deny rules. Nothing about how the run starts changes but one more hook entry.
- **A second matcher.** The gate reads the list's rules itself, so it reads them more crudely than Claude Code does. Since it can only refuse, the cost of a crude reading is a call refused that the list meant to allow, never a call allowed that it didn't. A run that needs an unusual rule form gets refusals until the rule is written in a form the gate reads.
- **One process per checked call.** The gate runs as a short process before each call of a tool needing permission. For an unattended run that is acceptable; it is a cost per call, not per run.
- **Untried.** That a hook in the session's own settings refuses a call another layer allows, with every source kept, is Claude Code's documented hook behaviour but was not part of the probe. The probe below decides it before anything is built.

## User Stories

1. As a user who sets an automation to Allowed tools only, I want its run to use only the rules I listed, so that an unattended run can't do what I never gave it.
2. As a user whose own Claude Code settings allow broad commands at the keyboard, I want those rules to stay out of my automations' runs, so that I don't have to choose between a comfortable keyboard and a tight automation.
3. As a user pointing an automation at a shared repository, I want the folder's shared settings not to widen the run, so that a teammate's allow rules don't reach my unattended run.
4. As a user, I want my own deny rules to keep winning in a run, so that a list I write carelessly can't run what I have forbidden.
5. As a user whose automation names an agent, from the folder or my own agents folder, I want the run to start as that agent, so that holding the run to its list doesn't break it.
6. As a user, I want the folder's and my own project notes to load in the run, so that it works the way a session I start there does.
7. As a user with my own hooks and plugins, I want them to keep working in a run, so that what I rely on at the keyboard is there unattended too.
8. As a user, I want Claude Code's reading and searching tools to keep working without being listed, so that a list only has to name what changes things.
9. As a user, I want a refused call to say it wasn't on the automation's list, so that I can tell from the run what to add.
10. As a user who opens an ended run to carry on, I want it held to the same list, so that opening it doesn't widen what it may do.
11. As a user with automations on a headless host, I want them held the same way, so that where a run happens doesn't change what it may do.
12. As a user who sets Ask, Skip or Varnick's setting, I want nothing to change, so that this fix touches only the mode it is for.
13. As a user reading the editor, the phone's form, the guide or the privacy page, I want them to say the run is held to its list and my deny rules still apply, so that I know what an unattended run can do.
14. As a session creating an automation through the automation tool, I want its description to say the same, so that what I tell the user is true.
15. As a user who wrote a rule in a form the gate doesn't read, I want to be told when I save it, so that I don't learn it from a run's refusals.

## Implementation Decisions

- **The probe first** (about half an hour), the probe of 2026-12-01 re-run with the gate: in "don't ask" mode, with no setting sources named, a hook entry in Varnick's own settings that refuses any call its list doesn't cover. It passes when the command allowed only by the user's settings, the one allowed only by the folder's shared settings and the one allowed only by its local settings are all refused; the list's command runs; the user's deny still wins over the list; the folder's agent and a user's own agent both start; the folder's and the user's project notes load; and the user's own hook runs. This time the probe also runs as an interactive session in zmx, tries one plugin of the user's and one tool server of the folder's, and keeps its exact commands in the problem's local scratch folder. If the gate's refusal does not hold against another layer's allow, this option is set aside and option 02 is next.
- **The gate is one more hook entry, only for Allowed tools only.** It goes into the settings Varnick already builds for every session, beside the hooks it already adds, and only when the record says Allowed tools only. Ask, Skip and Varnick's setting get no new entry. No setting sources are named in any mode, so the command-line check's pin stays as it is.
- **The gate runs Varnick's own binary.** The same link a session's tool server already runs, on a Mac, and the headless host's own copy there, given a mode of its own: it reads the hook's input, checks the call and answers with a refusal or with nothing. Varnick's hooks are otherwise plain shell with no JSON tools, and reading rule syntax there would be fragile.
- **The list travels in the hook entry.** The entry is built from the record's stored list at each start, as the allow list already is, so a resumed or reopened run gets the same gate and no saved state changes.
- **What the gate checks.** Calls of the tools Claude Code asks permission for: shell commands, edits and writes, notebook edits, web fetches and searches, and every tool server's tools. Varnick's own notify, which every session may call, always passes. Everything else (reading, searching files, starting a subagent, the to-do list) passes to Claude Code's own rules untouched. A subagent's calls are checked the same way, since the hook fires for them too.
- **How the gate reads a rule.** It reads the common forms: a bare tool name and a tool with an exact argument (the editor's own examples), a shell rule ending in a wildcard, and a tool server's tool or whole server (the form the guide gives for the Outline tool). A shell command made of several commands joined by the shell's operators passes only when every part is covered; one it can't split with confidence (substitutions, subshells, here-documents) passes only under a bare shell rule. A rule in any other form covers nothing.
- **A refusal names the list.** The reason the gate gives says the call isn't on the automation's list, so Claude can report it and the run's result shows it.
- **A rule the gate can't read is flagged when saved.** The editor, the phone's form and the automation tool say so at save time and keep the rule; it simply covers nothing in a run.
- **The words change back to "held to its list".** The editor's mode description and field note, the phone's form, the automation tool's description, the guide and the privacy page say the run uses only its list and Claude Code's reading and searching tools, and that the user's own deny rules still apply. The review's wording loose ends (the headless host's account, the privacy page's jargon, the guide's vague rule) are settled in the same rewrite.
- **Headless hosts alike.** A headless host builds the run's command from the shared package, so it gets the same entry; its gate is its own copy of the binary.

## Testing Decisions

- A good test drives the gate from outside: a hook input and a list in, a refusal or nothing out. No test reaches into how a rule is parsed.
- **The gate, at the shared package,** in a check harness of its own that runs without the app (prior art: the voice check's cases on files that say yes, no or can't be read). Cases: each rule form covering and not covering a call; joined shell commands with one part not covered; a command it can't split; notify always passing; reading and searching tools passing; a subagent's call; an empty list; a rule in an unknown form covering nothing.
- **The command line, in the slot check** (prior art: its Allowed tools only cases): the gate's entry appears only with Allowed tools only, never with Ask, Skip or Varnick's setting, carries the stored list, and no mode names setting sources.
- **By hand after a restart,** on a Mac and on a headless host: an automation set to Allowed tools only whose list leaves out a command the account's own settings allow; Run now, and the command is refused with the list named, while a listed command runs and the folder's agent answers. Then open the ended run and try the refused command again.

## Out of Scope

- Changing Ask, Skip or Varnick's setting.
- Reading rule forms beyond those, or matching Claude Code's own reading of every form.
- Holding an ordinary session (not a run) to a list.
- The voice check's repeated settings-file lookup, a small fix of its own (the problem's loose ends).

## Further Notes

- **Assumption: refusal wins between hooks and rules.** That a hook's refusal stops a call that a settings layer allows, and that the user's own hook allowing a call can't overturn it, is how Claude Code documents hook decisions; not tried here. The probe decides it.
- **Assumption: a shell command needs the list even when it only reads.** Claude Code lets some read-only shell commands run without a rule; the gate does not copy that list, so in a run a shell command runs only when the list covers it. The reading and searching tools still need no rule. The editor's mode description says so.
- **Assumption: one process per checked call is fast enough.** Starting Varnick's binary in a small mode for each checked call is untried for speed; a run that makes hundreds of calls pays it each time.
- **Open question: should the gate also check reading outside the folder?** Recommended: no; Claude Code's own rules already govern reading, and a list of reading rules would make every automation longer.
- **Estimate:** probe about 0.5 hour; the gate and its check harness 2 to 3 hours; wiring on both hosts and the words 1 hour; review and a fix round about 1 to 1.5 hours. About 4 to 6 hours of agent wall-clock, after the launch.
