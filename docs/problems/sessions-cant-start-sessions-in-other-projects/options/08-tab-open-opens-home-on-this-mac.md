---
problem: sessions-cant-start-sessions-in-other-projects
title: "`tab_open` opens a session in Home on this Mac, by the word `Home`"
summary: One more place `tab_open` opens. Its `project` also takes `Home`, or Home's absolute path, and opens the new tab in Varnick's Home folder on this Mac exactly as it opens one in a Project (at the end of the strip, not brought up, under `pane_open`'s permission rule, the new session told who opened it, `tab_done` able to end it). This reverses, for Home alone, the user's decision of 2026-11-06 that `tab_open` starts only in a Project (problem.md, decision 2; option 01, Only a Project), at the user's prompting after a session in Home was refused on 2026-12-11. The bare word `Home` always means Home, so a Project whose folder is named home is `group/home`. `project_search` on this Mac ends with a line for Home. Home on another machine stays refused, by this Mac before anything is sent. No saved field, no protocol change.
status: proposed
---

## Solution

Everything in options 01, 04 and 06 holds for a tab in Home; only what `project` may name changes.

**This reverses a decision of the user's.** Option 01 says "Only a Project (the user's decision) ... A worktree, a folder inside a project, Home and any other folder are refused", lists Home under Out of Scope, and ADR 0031's amendment of 2026-11-06 says a session "cannot start one anywhere else". This option lifts that for Home and for nothing else. Worktrees, folders inside a project and any other folder stay refused.

**The word.**

| `project` | Opens |
|---|---|
| `Home`, in any case, with or without `#` | Varnick's Home folder on this Mac |
| Home's absolute path (as given, with `~`, a trailing slash or through a link) | the same |
| a Project's word or path | that Project, as today |

- **`Home` is reserved in `tab_open`.** A Project whose folder is named home (any case) is named `group/home` or by its path, and `project_search` and the close-match suggestions give it that way, so the bare word never reaches it. The launcher's `#home` is unchanged: the launcher has no word for Home, since a prompt with no `#project` starts there.
- **Home's path is accepted** because a session in Home knows its own folder, and a session that passes it means Home.

**Home is this Mac's only.** With `machine` naming another machine, `Home` is refused by this Mac before anything is sent, whatever messages allow: "tab_open opens Home on this Mac only: another machine's Home is another folder, with its own files. Leave `machine` out to open Home here. A project there whose folder is named home is group/home; project_search lists them." With `machine` naming this Mac, Home opens here.

**The checks, in option 01's order.** The arguments; the word (Home needs no scan); Home made and marked trusted, as every start in Home is (the launcher's prompt with no project, the voice session, automations); the agent, found in Home as `@name` finds it in a prompt with no project, so Home's own agents run; the trust, refused with option 01's words should Claude Code still not trust Home (Varnick's own mark was skipped); then the opener.

**What the user and the sessions see.**

- **The tab** is option 01's: at the end of the strip of the caller's window, not brought up, started at once, an ordinary tab in Home that comes back after a restart.
- **The reply** is option 01's with Home as the project: "Opened a new tab in Home, not brought up: s7, a Claude session as @analyst. ..." (made-up values).
- **The opener note** is unchanged. A caller in Home is already named "in Home"; a caller in a project is named by its project.
- **`tab_done`** is unchanged: the opened-by mark is set as for any tab `tab_open` opens, and its reply names Home.
- **Permissions** are `pane_open`'s rule, unchanged.

**`project_search` lists Home on this Mac.** One last line, after the projects and after any "more matches" line, whatever the search word, never counted among the projects, and never in another machine's answer:

> Home · Varnick's Home folder, where a session with no project starts · /Users/someone/Library/Application Support/Varnick/Home

(made-up path). Its first word is `tab_open`'s `project`, as on every line. It has no last use and no trust word: `tab_open` marks Home trusted itself.

**Refusals point to it.** On this Mac, a word that names no Project and a folder that is not one end with "Varnick's Home folder (its path, abbreviated) is opened with `Home`." The folder refusal drops "the home folder" from what is refused (CONTEXT.md avoids the term, and Home is no longer refused here).

## Trade-offs

- **Why the old rule doesn't reach Home.** The record gives no reason specific to Home: it was left out as a consequence of "only a Project", whose reasons were "the same rule the panel's `#project` new session follows" and "so that a session can't start Claude in any folder it likes". Home is one fixed folder, Varnick's own, which Varnick marks trusted, not a folder of the caller's choosing; and the launcher's own new session starts there whenever no `#project` is typed, so the launcher's rule for a new session includes Home and only its `#` word doesn't.
- **Home's settings and agents apply to the helper,** as a project's do to a helper opened there (option 01's case, and its review's nit that a project's own settings reach every project). Home's allow list is the user's own and already applies to every session they start in Home.
- **A session in any project can now start a session among the user's Home files,** which go to Anthropic with what that session reads. A caller could already read them with its own tools under its own permissions; the helper never skips more than the caller.
- **Home may be chosen where a Project fits.** Home is listed last in `project_search`, and the description sends a repository's work to its Project.
- **Two sessions in one folder.** A caller in Home and its helper share Home's files, and its git working tree when Home is one, as a `pane_open` helper shares its caller's project.
- **One word means two things in two places.** `#home` in the launcher still names a project called home; in `tab_open`, `home` is Home and that project is `group/home`.
- **An older asker** (option 07's build) that sends a bare `home` to a machine of this build, meaning a project named home there, is refused. It needs both a mixed build and a project named home.
- **Not on another machine.** A lead can't open the desktop's or the host's Home; it asks the user to type `^machine` with a prompt in the launcher.
- **Small.** One more case in the pure choice, one branch in the open, one line in a list, the descriptions and the docs. No saved field, no request, no protocol change, and no other machine needs the build.

## User Stories

1. As the user, I want a session in Home that I ask to start a new tab session for the work in hand to open it in Home when the work needs Home's own files and agents, so that the work doesn't start in the wrong repository.
2. As a session, I want `tab_open` to take `Home`, the name Varnick gives the folder everywhere else, so that I don't guess.
3. As a session in Home, I want my own folder's path to be accepted, so that passing where I am works.
4. As a session, I want `project_search` to list Home on this Mac, so that I find it when I look for where to open.
5. As a session, I want a refused name to tell me Home's word and path, so that I can call again correctly.
6. As the user, I want a project of mine named home to stay reachable as `group/home`, so that reserving the word costs me nothing.
7. As the user, I want Home opened only on this Mac, so that no session takes another machine's Home for this one's.
8. As the user, I want a tab in Home to be like any tab `tab_open` opens (behind my work, never skipping more than its opener, told who opened it, ended by its opener only until I use it), so that nothing about it is special.

## Implementation Decisions

- **The sibling** is option 01's open of a Project on this Mac, unchanged but for where the folder comes from. Home's folder comes as for the launcher's prompt with no project: `HomeFolder.madeAndTrusted()` for the start, `HomeFolder.path` for code that only looks (where-it-breaks, Sessions and tabs, Home).
- **The pure part** (`TabOpen`, `ProjectSearch` and `RemoteTabOpen` in the shared package, checked by `make check-open`):
  - `TabOpen.Choice` gains `home`.
  - `TabOpen.choose` takes Home's path as an optional argument. The bare word `home` (any case, `#` dropped) is `home` whether or not it is given. A path whose forms (as given, and with links resolved) meet Home's is `home` when it is given, checked before the projects. Without it, as on a host, a path to any Home is `notAProject` as today.
  - `TabOpen.token` gives `group/name` for a project named home (any case), so `project_search`'s first word and the close-match suggestions never say a bare `home`.
  - `ProjectSearch.answer` takes Home's path as an optional argument and, when given, adds Home's line last, in every form of the answer (a list, a capped list, no match, no projects).
  - `RemoteTabOpen.decide` reads `home` as `notAProject`, with its words unchanged. Hosts never pass Home's path, so a host never opens its Home.
- **The open on this Mac** (`tabOpen`):
  - With `machine` naming another machine, the word is checked first (`choose` with no projects and no Home path): `home` is refused with the words above, before `askerRefusal`, before the host's `SentHosts` mark and before the request.
  - Here, `choose` is given `HomeFolder.path`. On `home`, the folder is `HomeFolder.madeAndTrusted()` run off the main actor, the calling pane is checked again (as after the fresh scan), and the project is that folder; the agent, the trust, the record, the note, the mark, the start and the reply follow unchanged.
  - The `unknown` and `notAProject` refusals here end with Home's word and its abbreviated path.
  - **The log** adds `home` when the tab opened in Home: never a path, a project, a prompt, an agent or a name.
- **`project_search`** on this Mac passes `HomeFolder.path`, never `madeAndTrusted` (it only reads); on another machine, nothing.
- **Descriptions:** `tab_open`'s first sentence names Home and its word; its list of what is refused drops the home folder; its `machine` part says Home is this Mac's only. The `project` property names `Home` and `group/home`. `project_search`'s says its last line on this Mac is Home.
- **Saved state:** none new. The record is a session in Home with option 04's note and option 06's mark, both of which older builds since those options read. The saved sessions file's shape is unchanged.
- **Docs:**
  - an amendment of ADR 0031: a session can start a session in Home on this Mac, as well as in a Project;
  - where-it-breaks, Panel access: the `tab_open` bullet (a path is accepted when it is a listed Project's folder or Home's; the word `Home`; Home made and trusted at the open), its log line, its hand check (Home flips from refused to opened), and the `project_search` bullet (Home's line, this Mac only);
  - the guide's `tab_open` paragraph (it ends "never in a worktree, a folder inside a project or Home") and its `project_search` sentence;
  - the privacy doc's `tab_open` bullet ("in any of your projects", "a repository under Settings › Claude › Project folders");
  - CONTEXT.md's Panel access entry ("in one of the user's **Project**s").
  - `problem.md` is the user's and is not edited; this option, once accepted, amends its decision 2 for Home.

## Testing Decisions

- **`make check-open`.**
  - Renamed, outcome unchanged: "Home is not a project", whose path is a made-up account home folder, becomes "the account's home folder is not a project" (still `notAProject`, with and without Home's path given).
  - `Home`, `home`, `#Home` and ` HOME ` are `home`, with and without Home's path given.
  - Home's path, with a trailing slash, is `home` when given and `notAProject` when not; a folder inside Home is `notAProject`.
  - With a project named home among the projects: `home` is `home`; `zabaca/home` and its path find it; its token is `zabaca/home`; `hom` suggests `zabaca/home`.
  - Home's path checked before a listed project with the same path is `home`.
  - `ProjectSearch.answer` with Home: the last line exactly as above; the header's count unchanged; after a "more matches" line; after a no-match line; with no projects; absent without Home and on another machine (every existing case passes no Home, so stays as it is).
  - `RemoteTabOpen.decide`: `home` is `notAProject`, also with a project named home there; `group/home` finds it.
- **`make check-mcp`:** `tab_open`'s and `project_search`'s descriptions say `Home`; `tab_open`'s no longer says "home folder"; the schema is unchanged.
- **Build:** `make build`.
- **By hand, after the user restarts Varnick,** in sessions restarted after the build:
  - from a session in Home, `tab_open` `Home` with a prompt: a tab at the end of the strip runs in Home, not brought up, and nothing else on screen changes, also with Varnick hidden; the same with Home's absolute path and with `#home`;
  - an agent of Home's runs; an agent Home lacks is refused with Home's list;
  - from a session in a project, `tab_open` `Home` opens one, and the new session says it was opened from that project;
  - the helper reaches its opener with `send` to `opener`; `tab_done` marks the Home tab Done, and is refused after a click in it;
  - with Skip permissions off, or from a caller that doesn't skip, the Home helper asks before its tools;
  - `project_search` on this Mac, with no word and with a word that matches nothing, ends with Home's line; on the paired Mac or the host it has none;
  - `tab_open` `Home` with `machine` naming the paired Mac is refused at once, and nothing appears on that machine or on the board;
  - an unknown name is refused, naming Home's word and path;
  - after a restart of Varnick the Home tab comes back;
  - the log's `tab_open` line says `home` and holds no path.

## Out of Scope

- Worktrees, folders inside a project, and any folder of the caller's choosing (still refused).
- Home on a paired Mac or the headless host.
- `pane_open` into Home from a session in a project (it holds to the caller's project).
- The launcher's `#home`, and a launcher word for Home.
- Varnick's rule for marking Home trusted (unchanged; `tab_open` is one more caller of it, not a new writer).

## Further Notes

- **The request (2026-12-11),** relayed by the coordinator: a session in Home, asked by the user to start a new Varnick tab session for the work in hand, which needed Home's own files and agents, called `tab_open` and was refused. It looked Home up by another name, which `project_search` couldn't find since Home is under no project folder, was refused again, and the work was started in another repository. The user sent the refusal to the coordinator, who read it as: make this work.
- **The reason recorded for leaving Home out** is the user's decision 2 of 2026-11-06 (the folder must be a Project, the same rule as the launcher's `#project`) and option 01's user story 3 (so that a session can't start Claude in any folder it likes); option 01 names Home only as a consequence and under Out of Scope. Trade-offs says why neither reaches Home. Inferred: the problem as asked (a session in Home can't start one in a repository) never considered a session needing another in Home; nothing in the problem or its options mentions that need.
- **Verified in the code at main 026b8ae:**
  - `TabOpen.choose` returns a Project only from the listed ones and refuses any other path; its doc comment says Home is not in the list;
  - `tab_open`'s folder refusal names "the home folder" among what is refused, and its description says the same;
  - the hosts' open (a Mac's and the headless host's) calls `RemoteTabOpen.decide`, which calls `TabOpen.choose` with that machine's scan and nothing else;
  - `TabOpen.Choice` is switched on in `tabOpen` (twice) and in `RemoteTabOpen.decide`, nowhere else;
  - `TabOpen.token` is used only by `project_search`'s lines and the close-match suggestions; the launcher has its own;
  - the launcher's new session with no project starts in `HomeFolder.madeAndTrusted()` and finds `@name` among Home's agents; the voice session, automations and the messages tests start in Home the same way;
  - the opener note names a caller in Home "Home", and `tab_done`'s reply names the tab's folder the same way;
  - `make check-mcp` pins `tab_open`'s schema (a required string `project`, optional `machine`, `agent`, `prompt`), unchanged here;
  - a peer's `start` with no folder starts in Home on a Mac, and on the headless host in its own Home, which a `defaultFolder` in its config replaces for a session: each machine's Home is its own.
- **Read on the user's Mac, 2026-12-11:** Home there is a git working tree with its own agents. Not built on: Home is matched by its path, not scanned.
- **Assumptions, each open to overturning:**
  - the word is `Home`, reserved in `tab_open`;
  - Home's path is accepted;
  - `project_search` lists Home last on this Mac, whatever the word, with no last use or trust;
  - Home on another machine is refused at the asker;
  - the opener note is unchanged;
  - the log gains `home`.
- **Considered:**
  - A separate `home: true` argument: no clash with any project's name, but a session tries `project: "Home"` first (as on 2026-12-11), and `project` would stop being required. Not chosen.
  - `project` left out meaning Home, as the launcher's prompt with no `#project` and a peer's `start` with no folder mean: a call that forgets the argument would open Home, which the phone page refuses a missing folder to avoid. Not chosen.
  - Home on other machines: each machine's Home is a different folder (on the host, possibly another folder altogether), so a lead could easily take one for another; it needs the host's build and a cross-machine hand check for a case nobody asked for; and an older host would refuse it as an unknown project. Not chosen; the hosts' decision refuses it as `notAProject` should an older asker send it.
  - Worktrees: not asked for, and nothing here needs them.
- **Size, in agent time:** about 2.5 hours of building (the pure part and its cases about 1 hour, the open, `project_search` and descriptions about 0.5 hour, the docs and the ADR amendment about 1 hour), and about 1 hour of review. The user's part: a restart and about 15 minutes of hand checks. Only this Mac needs the build.
- **Combines with** options 01, 04, 06 and 07 (shipped; it changes 01's rule for Home and 07's `project_search`), and with options 03 and 05, which would apply to a Home tab as to any.
- **The problem is closed.** Accepting this option reopens it, as accepting options 06 and 07 did.
