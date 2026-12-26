# Varnick

## Agent skills

### Issue tracker

Work starts from a problem in `docs/problems/<slug>/` (committed); each option file there is the spec. Tickets live as local markdown under `.scratch/<feature>/issues/` (gitignored). See `docs/agents/issue-tracker.md`.

### Triage labels

The five default triage roles, each label string equal to its name. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `CONTEXT.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Writing docs, agents and skills

Each meaning lives in one place; everywhere else points to it. Agents in `.claude/agents/` say only their role, the skills they load and what differs for Varnick, and point to `docs/agents/`, `CODING_STANDARDS.md` and the rest for everything else. Leave to the environment what it already answers (the source tree, the `Makefile`, `git log`); write down only what looking can't find: conventions, reasons, gotchas. When creating or editing any of these, load `mattpocock-skills:writing-for-agents`.

## Working here

- Build and run through the `Makefile` (`make build`, `make run`): it also codesigns and fetches the prebuilt `mlx.metallib` that plain `swift build` lacks.
- Restarts are the user's call unless they ask for one. Restart with `make run` (builds first) or `scripts/restart.sh`: both start Varnick through launchd, so it holds its own macOS permissions rather than the terminal's (`docs/agents/where-it-breaks.md`, Signing). Claude sessions survive a restart and reconnect (they run in zmx, with no setting); only a checkout built without `make`, which has no zmx, loses them. Quit asks whether to keep or end them (`docs/agents/where-it-breaks.md`, Quit).
- No test target yet: verification is `make build`, then `make bed`, which runs the build in a virtual machine and touches no Varnick on this Mac. Read `docs/test-bed.md` to test or drive the app; a hand check after a restart is for what it lists as out of reach. A fix adds no test-bed scenario: prove it once in a held machine and keep nothing (`docs/test-bed.md`). A test of any kind is kept only for someone acting as the user, a secret leaking, lost work, or a bad update (the user's rule, 2026-12-26): a small breakage gets none, and a review never holds a change for a missing one.
- CI (`.github/workflows/ci.yml`) runs on a PR or push that touches its paths: the Bun tests, `make check-peer` on macOS and the Linux relay build. It does not build the app, so `make build` stays a local step.
- The user is never a blocker in a merge. When the `reviewer` agent's verdict on a change is merge and `make build` and the `make check-*` targets are clean on the merged result, merge it into `main`, push `main` to `origin` and delete the merged branch and its worktree without asking. Hold, and say why, when the review holds. Still the user's word: restarts (above), force pushes, releases, and anything that spends money. Delete only branches and worktrees you made or that your merge made redundant, never another session's.

## Coding standards

How code here is wired and styled: see `CODING_STANDARDS.md`. What a change can break even when it follows them: see `docs/agents/where-it-breaks.md`.
