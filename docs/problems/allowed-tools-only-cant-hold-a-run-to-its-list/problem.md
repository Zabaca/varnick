---
title: Allowed tools only cannot hold a run to its list
description: An automation set to Allowed tools only is meant to run only what its list allows, with nobody there to ask. Claude Code also applies the allow rules in the user's own settings and in the folder's shared and local settings, so a run can do whatever any of those allow. Narrowing Claude Code's setting sources to stop that was probed on 2026-12-01 and costs the folder's agent, the project notes and the user's own deny rules, so Varnick now says plainly that those rules apply. Nothing yet holds a run to its list.
impact: A user whose own settings allow broad commands, or who points an automation at a folder whose shared settings do, gets an unattended run that may run commands and make edits its list leaves out, as their account, while they are away. The editor and the docs now say so, but the only way to hold a run to its list today is to keep broad allow rules out of every settings file the run reads, which works against how people use Claude Code at the keyboard. The October release, which a launch-week download gets, says only that anything not allowed is refused, and that the list adds to the rules the user has. The launch puts unattended runs in front of people whose settings Varnick can't see.
severity: mid
evidence: The probe of 2026-12-01 on Claude Code 2.1.334, recorded in the where-it-breaks notes under Automations (one-turn print runs in a throwaway folder and a throwaway home; the exact commands were not kept). The review of 7c7f5c7 (stream 2 of option 01 of released-but-not-launched), merged as d3e5ccd. Code and docs read at d3e5ccd; the October release's wording read at 9b540da. Claude Code 2.1.334's own help, read on 2026-12-01.
status: open
---

## What happens today

An automation's permissions are Varnick's setting, Ask, Allowed tools only or Skip. Allowed tools only starts Claude Code in its "don't ask" permission mode, with the automation's list in the settings Varnick passes, and names no setting sources. In that mode anything not allowed is refused with no dialog; but "allowed" is every allow rule Claude Code reads, from the user's own settings and the folder's shared and local settings as well as Varnick's list. The user's own deny rules still win over all of them. The same holds on a headless host, which builds the command from the shared package, and for an ended run that is opened again, which resumes with the permissions stored on its record (verified in the code).

Since d3e5ccd the automation editor, the phone's form, the automation tool's description, the guide and the privacy page all say that Claude Code's own allow rules apply as well as the list, and the command-line check pins that no mode names setting sources. Before it, the October release among them, the editor said the list adds to "the ones you have" and that anything not allowed is refused.

## What the probe found (2026-12-01, Claude Code 2.1.334)

One-turn print runs in "don't ask" mode, in a throwaway git folder trusted in a throwaway home, with a stand-in for Varnick's tool server and Varnick's kind of settings (one hook and an allow list). Four commands were each allowed by one layer only (Varnick's list, the user's settings, the folder's shared settings, its local settings), and a fifth was denied by the user's settings and allowed by the list.

- **No setting sources named (the command as it stands):** all four ran, and the user's deny won.
- **Setting sources narrowed to none:** only the list's command ran, and Varnick's hook and tool still worked. But naming the folder's agent ended the run with "not found", a run with no agent started with neither the folder's project notes (CLAUDE.md) nor the user's, the user's own hook did not run, and the user's deny no longer applied: the list's allow ran the command it denied.
- **Setting sources narrowed to the project only:** the folder's agent and project notes loaded and the user's and local rules were refused, but the folder's shared allow rule still ran, and an agent from the user's own agents folder was "not found".

Narrowing would therefore end every Allowed tools only run that names an agent (the editor offers the user's agents as well as the folder's), drop the user's deny rules, and narrowing to the project alone still leaves one of the three layers open. Claude Code's restricted mode ignores the same settings files, so it costs the same (from its help, not tried).

**What the probe did not cover:**

- Plugins: the user's own (with their hooks, skills, agents and servers) and Varnick's channel plugin. A run does not load the channel plugin today (verified in the code), so that matters only if runs ever receive messages.
- The exact commands, which were not kept: a re-run starts from the description above.
- An interactive session in zmx, which is how a run is started; the probe used print runs (what decided it happens at startup in both).
- The user's and the folder's own tool servers, skills, a headless host and a resumed run (not tried).
- Any way to keep what narrowing loses: the agent passed by Varnick, the notes named another way, or a hook that refuses calls with every source kept.

## Done when

- An automation set to Allowed tools only uses only its list, plus the reading and searching tools Claude Code needs no permission for, whatever the user's or the folder's own settings allow, on a Mac and on a headless host, and when an ended run is opened again.
- The run still starts as the agent the automation names, from the folder or the user's own agents, with the folder's and the user's project notes, and the user's own deny rules still win.
- Ask, Skip and Varnick's setting are unchanged.
- The editor, the phone's form, the automation tool's description, the guide and the privacy page say that the run is held to its list.

## Loose ends from the review of 7c7f5c7

Should-fix findings and nits from the review of stream 2 of released-but-not-launched, none blocking, recorded here because this repository's tracker keeps no separate list of review follow-ups. The last three are wording this problem's fix rewrites anyway; the first is a small fix on its own.

- **The voice check's lookup of the user's settings file repeats the shared one.** Voice mode's skip-permissions check finds Claude Code's user settings file with code of its own, beside the shared settings editor's lookup of the same file (the coding standards' "match the surrounding code"). Use the shared one.
- **The editor says "your own Claude Code settings" for every automation.** For an automation kept by a headless host, the host account's settings apply, not the user's on the Mac. The phone's form says "the Mac's own" the same way (read at d3e5ccd).
- **The privacy page says Varnick "passes no setting sources".** That is Claude Code's term, not something a user can act on; say what applies and how to narrow it in the user's words.
- **The guide's "a rule you have allowed everywhere" is vague.** Say which rules: the ones in the user's own Claude Code settings and in the folder's settings files.

## Related problems

- **released-but-not-launched:** stream 2 of its option 01 probed the narrowing and, on its "Otherwise" branch, left holding a run to its list to this problem.
- **prompts-cant-run-on-a-schedule:** where automations and their permissions began.
