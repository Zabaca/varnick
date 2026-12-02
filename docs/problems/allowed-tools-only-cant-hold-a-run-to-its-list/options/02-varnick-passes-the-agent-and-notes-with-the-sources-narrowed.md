---
problem: allowed-tools-only-cant-hold-a-run-to-its-list
title: The setting sources are narrowed, and Varnick passes the run the agent, the project notes and the user's deny rules itself
summary: A run set to Allowed tools only starts with no setting sources but Varnick's own, so only its list's allow rules apply, matched by Claude Code itself. What the probe of 2026-12-01 saw the narrowing drop, Varnick hands over itself: the agent's definition read from its file, the folder's and the user's project notes, and the deny rules of the user's and the folder's settings. The user's own hooks and plugins are not carried. Untried: a probe decides it first. About 6 to 8 hours of agent wall-clock with review, after the launch, and an ongoing cost each time Claude Code changes what it loads.
status: proposed
---

## Solution

An automation set to Allowed tools only starts Claude Code with every settings file left out but Varnick's own, as the probe tried, so the only allow rules in the run are the list's and Claude Code matches them itself. The narrowing's losses are carried over by Varnick: it reads the named agent's file and passes its definition on the command line, passes the folder's and the user's project notes, and copies the deny rules from the user's and the folder's settings into its own, so a deny still wins.

The editor, the phone's form, the automation tool's description, the guide and the privacy page then say that the run is held to its list, and which of the user's own settings a run does not get (their hooks and plugins).

## Trade-offs

- **Claude Code does the matching.** No second reading of the rules: a rule means in a run exactly what it means at the keyboard, every form included.
- **Varnick copies Claude Code's loading.** Agents, project notes (with their imports and rules folders) and deny rules are read by Varnick and handed over; each thing Claude Code loads that Varnick doesn't copy is missing in runs, and each change Claude Code makes to how it loads them has to be followed. That is a standing cost, paid at every Claude Code update that touches it.
- **Some of the user's setup is lost in runs.** Their own hooks and plugins (with the plugins' skills, agents and servers) don't load, nor do the folder's and the user's other settings (model, environment, tool server approvals); which of these matter to a given automation is the user's to find out.
- **Untried.** Whether Claude Code takes an agent defined on the command line, and project notes named another way, with every setting source narrowed, was not part of the probe.

## User Stories

1. As a user who sets an automation to Allowed tools only, I want its run to use only the rules I listed, so that an unattended run can't do what I never gave it.
2. As a user whose own Claude Code settings allow broad commands at the keyboard, I want those rules to stay out of my automations' runs, so that a comfortable keyboard doesn't loosen an automation.
3. As a user pointing an automation at a shared repository, I want the folder's shared settings not to widen the run, so that a teammate's allow rules don't reach it.
4. As a user, I want a rule in my list to mean in a run exactly what it means at the keyboard, so that I write it once, the way I know.
5. As a user, I want my own deny rules, and the folder's, to keep winning in a run, so that a careless list can't run what is forbidden.
6. As a user whose automation names an agent, from the folder or my own agents folder, I want the run to start as that agent, so that holding it to its list doesn't break it.
7. As a user, I want the folder's and my own project notes in the run, so that it works the way a session I start there does.
8. As a user with my own hooks and plugins, I want to be told they don't run in a held run, so that I don't build an automation on them.
9. As a user who opens an ended run to carry on, I want it held the same way, so that opening it doesn't widen it.
10. As a user with automations on a headless host, I want them held the same way, so that where a run happens doesn't change what it may do.
11. As a user who sets Ask, Skip or Varnick's setting, I want nothing to change.
12. As a user reading the editor, the phone's form, the guide or the privacy page, I want them to say the run is held to its list and what it doesn't get, so that I know what an unattended run is.

## Implementation Decisions

- **The probe first** (about an hour): the probe of 2026-12-01 with setting sources narrowed to none, adding an agent defined on the command line under the folder agent's name, the folder's and the user's project notes passed to the run, and a deny rule copied into Varnick's own settings. It passes when only the list's command runs, the agent answers, the notes are seen, and the copied deny wins. It also runs as an interactive session in zmx, tries one plugin of the user's and one tool server of the folder's, and keeps its exact commands in the problem's local scratch folder.
- **Narrowed only for Allowed tools only.** Ask, Skip and Varnick's setting keep every source. The command-line check's pin turns into: the narrowing appears with Allowed tools only and never otherwise.
- **The agent, from its file.** Varnick already lists the folder's and the user's agents, folder first; for a run it reads the named agent's file (its description, prompt, tools and model) and passes the definition on the command line under the same name, which Claude Code 2.1.334's help offers (read on 2026-12-01; untried with sources narrowed).
- **The project notes.** Either Claude Code loads the folder's notes when the folder is named as an added directory (its help says so for its minimal mode; untried here), or Varnick reads the folder's notes, and the user's, and appends them to the run's system prompt, following their imports. The probe chooses; the first is preferred, since it leaves the reading to Claude Code.
- **The deny rules.** Varnick reads the deny rules from the user's settings and the folder's shared and local settings and puts them in its own settings for the run, where a deny beats the list's allow.
- **Built at each start from the record.** All of it is read fresh when the run starts or is reopened, from the mark already stored, so no saved state changes and an edited agent file reaches the next run.
- **Headless hosts alike.** A headless host builds the command from the shared package and reads the same files in its own account.
- **The words.** The editor, the phone's form, the automation tool, the guide and the privacy page say the run uses only its list, that the user's deny rules apply, and that the user's own hooks and plugins don't run in it. The review's wording loose ends are settled in the same rewrite.

## Testing Decisions

- A good test gives the command builder an automation's mark and a folder and checks the command and settings it produces; none reaches into how files are parsed.
- **The command line, in the slot check** (prior art: its Allowed tools only cases): the narrowing, the agent's definition, the notes and the copied deny rules appear only with Allowed tools only, and a resumed run gets the same.
- **Reading the files, in a check harness at the shared package** (prior art: the voice check's cases on files that are there, missing or not JSON): an agent file with and without each field, notes with an import, settings with and without deny rules.
- **By hand after a restart,** on a Mac and on a headless host: an automation set to Allowed tools only, naming the folder's agent, whose list leaves out a command the account's settings allow and includes one the account's settings deny; Run now, and both are refused, a listed command runs, and the agent answers with the notes' knowledge.

## Out of Scope

- Carrying the user's own hooks and plugins into a run.
- Copying settings other than deny rules (model, environment, tool server approvals).
- Changing Ask, Skip or Varnick's setting.

## Further Notes

- **Assumption: the agent's file is all Claude Code needs to run it.** An agent that relies on a plugin's or the user's own hooks, skills or servers loses them in a held run.
- **Assumption: restricted mode is no better.** Claude Code's restricted mode leaves out the same settings files and also removes the shell tool unless named (from its help, not tried); it would add a limit without saving any of the work above.
- **Open question: carry the user's own hooks?** Recommended: no; copying hooks would rebuild the very layer being narrowed, and option 01 keeps them without copying.
- **Estimate:** probe about 1 hour; agent, notes and deny rules with their harness 3 to 4 hours; wiring on both hosts and the words 1 hour; review and a fix round 1 to 2 hours. About 6 to 8 hours of agent wall-clock, after the launch, then upkeep at Claude Code updates.
