# The test bed

A build of your checkout, run and driven by real keys and clicks in a throwaway macOS virtual machine on this Mac. Varnick is one per account, so this
is how a second one runs: the guest has its own account, settings, zmx sessions and permissions, and nothing shows on the host's screen or takes its
keyboard.

```sh
make bed                                                   # build, run the smoke scenario, delete the machine
uv run scripts/bed/bed.py smoke --app <Varnick.app>        # the scenario on a build already made (about 90 s)
```

Run it from a worktree: `make bed-app` refuses in a checkout a Varnick is running from. It sees only a running one, so never run it in the checkout
you start Varnick from: the next start there would be an ad hoc build without its macOS permissions. It needs tart (`brew install openai/tools/tart`) and uv; the
first run downloads the pinned macOS image (about 28 GB) and makes `varnick-bed-base` and the bed's own SSH key (`~/.tart/varnick-bed/`).

`bed.py smoke` exits 0 (pass), 1 (a check failed: the build) or 2 (the bed failed: says nothing about the build); `make` flattens the last two. It
builds nothing: it says which commit the app came from, and when this checkout is no longer that. Each run leaves its screenshots, the guest's
`Varnick.log`, any crash report and `report.json` (the build, checks, seconds, memory, and what `ps` and `lsof` showed of the host's Varnick and zmx sessions
before and after, which is reported and not judged) in `.build/bed/runs/`. Read the last screenshot of a failed run before anything else.

The bed's app is laid out as the release is and signed otherwise: Varnick, zmx and the Chromium helper are ad hoc with no hardened runtime and none
of the release's entitlements, and bun keeps its publisher's signature. A fault that only the hardened runtime or an entitlement causes does not
show here.

## Explore, or prove a fix

```sh
uv run scripts/bed/bed.py up                               # in the background: holds a machine with the app open
uv run scripts/bed/bed.py do read                          # screenshot, and every text on it with where to click
uv run scripts/bed/bed.py do key alt-shift-t               # also: type <text>, click <x> <y>, ssh <command>, shot, down
```

**The smoke scenario (`scripts/bed/smoke.py`) is the only one kept.** To prove a fix, drive a held machine with `do`, or write a throwaway script and
delete it when the change merges: 19 scenarios written fix by fix came to about 4,500 lines with their helpers, and hours a run, before they were removed
(2026-12-26; they are in git at 27400a1f). Add to the smoke scenario only what loses a person's work or sessions, in place of something it checks now, and
keep it under two minutes. Act through keys and clicks as a person would, and check the guest's own facts (processes, `zmx list`, files the typed commands
write) and the screen's text. A check earns its place by failing: break the behaviour in a build and watch it go red. (A restart that lost every zmx session
recreated them under the same names; only comparing the shells' pids caught it.)

## Gotchas

- Command is `alt` to the VNC server.
- The guest has no Claude Code and no login. Nothing of the host's goes in: no Claude credentials, no key, no clipboard.
- A screenshot is not the truth of a pane: the text reader can miss or misread a line, so prove input and output by a file, and the screen as well.
- macOS runs two guests at once (Apple's limit); a third run waits for a slot (`BED_WAIT` seconds, 900).
- A guest is 4 CPUs and 8 GB (`BED_CPUS`, `BED_MEMORY`), about 10 GB resident on the host.

## Out of the bed's reach

Anything needing a Claude Code login, a microphone or system audio, a camera, Tailscale, a paired Mac or a phone, Chrome's history, Apple
notarization and Gatekeeper on a downloaded build (the bed's app is ad hoc and unquarantined; `docs/releasing.md` has that check), or Metal speed as on
real hardware. Times measured in the guest compare builds with each other, not with a real Mac.
