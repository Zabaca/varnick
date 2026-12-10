---
problem: only-releases-add-to-the-launcher
title: A plugin is a manifest with no code, whose `!` commands start things Varnick already runs, such as a Task, a Claude prompt, a web search, an app or a terminal command
summary: The cheapest way in, and a fair first step whatever comes after. A plugin is a folder with a `varnick.json` and, optionally, Task files; nothing of the plugin's runs in or beside Varnick. Each command it declares is listed under `!` with the plugin's name, and does one thing Varnick already does, on the user's ↩. It can start one of the plugin's Tasks with the typed text as its input, or with `!task`'s form (ADR 0041); start a Claude prompt in a project with an agent; open a URL built from the typed text (`!gh foo` opens a search); open a custom app in a new tab; or run a command line in a new terminal pane, shown on the row before ↩. The first four can't do more than the user could by typing. The terminal kind is arbitrary code, but visible, run only on ↩ and written out in the manifest the user reads. There are no live lists, no data from the network and no views. It needs option 05 to install from a link, and option 01 can carry the same declarative kinds next to its own. Amends ADR 0041 (Tasks get `!` entries of their own). Rough effort is three days.
status: proposed
---

## Solution

A **plugin** is a folder in `~/.varnick/plugins/<name>/` with a `varnick.json` and, if it wants, a `tasks` folder of Task files (ADR 0041). It holds no code that Varnick runs.

Each command in the manifest is listed under `!` after Varnick's own, marked with the plugin's name. Each is one of five kinds:

- **task:** starts one of the plugin's own Tasks. The typed text after the command's word is its input when the Task takes one text field; otherwise ↩ opens `!task`'s form for it. The Task is checked as every Task file is, and an invalid one is listed with its problems.
- **prompt:** starts a Claude session as a typed Prompt would. The manifest gives the message, with the typed text put in where it says, and optionally a project and an agent. Skip permissions follows Settings › Claude.
- **url:** opens an `https` address built from a template with the typed text, encoded, put in, the way ↩ opens a History page.
- **app:** opens one of the user's custom apps in a new tab, by name.
- **terminal:** runs a command line in a new terminal pane, in a project or Home, with the typed text passed as one argument, never spliced into the command. The row shows the command line before ↩.

Settings › Plugins lists each plugin with its commands written out in full: the prompt, the address, the command line. Each plugin has a switch, off until the user turns it on, and a changed manifest turns it off, as in option 01.

## Trade-offs

- **Nothing new runs.** Every kind is something Varnick already does on the user's word, so a review, or the user, reads a few lines and knows everything the plugin can do.
- **Except the terminal kind,** which runs any program. It is as risky as pasting a command into a terminal, and as visible: it opens a pane, runs only on ↩, and is written out on the row and in Settings. Leaving it out keeps the option safe by construction, and costs the most useful kind.
- **Tasks make it more than shortcuts.** A Task can chain Claude, Website, Judge and Notify steps with a typed result, so `!invoice acme` can run a whole saved piece of work.
- **No live data.** A command can't list issues, show a result as rows or draw anything. That is option 01's whole point.
- **Small and stable.** There is no runtime, protocol or process, and the manifest's kinds change only when Varnick adds one.

## User Stories

1. As a person, I want `!gh foo` to open GitHub's search for "foo".
2. As a person, I want `!review` to start a Claude session in my main project with my reviewer agent and a fixed first message.
3. As a person, I want `!deploy staging` to open a terminal pane that runs my team's deploy script with "staging", after I've seen the command line.
4. As a person, I want `!invoice acme` to run my team's Task with "acme" as its input.
5. As an author, I want to share a set of commands as a folder with no code in it.

## Implementation Decisions

- **The folder, the switch, consent and the experimental switch** are option 01's, so a later option 01 reuses them unchanged.
- **Task files in a plugin** are read where `TaskFiles` reads the user's and a project's. They are listed in `!task` and to sessions under the plugin's name, which hides neither the user's nor a project's Task of the same name.
- **The typed text** reaches a prompt as text, an address URL-encoded, and a terminal command as one quoted argument after the command line. A command line that would need the text spliced into it is refused by the loader.
- **Terminal commands run in the user's login shell,** as a terminal pane's do, in zmx by the pane's rules.
- **Panel access:** `show` doesn't run plugin commands, as in option 01.
- **Saved state:** option 01's consent key, and nothing in `sessions.json`.
- **ADRs.** A new ADR. It amends ADR 0041: a plugin's Tasks are found as the user's are, and a Task can have a `!` entry of its own.
- **Effort:** the folder, the Settings section and consent, a day and a half; the five kinds, a day; the docs, half a day. Three days.

## Testing Decisions

- `make build`, and a harness for the manifest reader: each kind, a refused splice, an invalid Task.
- By hand, after a restart: each kind from a test plugin, the switch and consent, and a changed manifest turning it off.

## Out of Scope

- Live lists, views and search sources (option 01).
- Installing from a link (option 05).

## Further Notes

These five kinds are worth keeping however plugins grow. Option 01's manifest can accept them beside its `run` and `list` kinds, so a plugin that only needs a shortcut never needs code. Built first, this option is a small, safe step that exercises the folder, consent and Settings › Plugins before any process runs.
