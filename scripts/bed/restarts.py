"""Varnick killed in the middle of a turn and of a split, the Mac restarted, and a damaged saved file, with Claude panes (the stand-in of
`claude-standin.sh`). A kill loses no session and starts none again; after a restart of the Mac each tab resumes its own conversation without its
prompt being sent again; a saved file that can't be read is said, kept, and ends no session at that launch.

    uv run scripts/bed/scenario.py restarts
"""

import time

from bed import GUEST_APP, wait_for
from first_run import launch
from smoke import app_pids, sessions
from standin import install, open_claude, starts, turn

SUPPORT = "/Users/admin/Library/Application Support/Varnick"
SAVED = f"'{SUPPORT}/sessions.json'"


def kill(bed, signal="KILL", then=None):
    machine = bed.machine
    old, = app_pids(machine)
    machine.ssh(f"kill -{signal} {old}")
    wait_for("Varnick to end", lambda: not app_pids(machine), 30)
    if then:
        machine.ssh(then)
    machine.ssh(f"open {GUEST_APP}")
    bed.expect("Varnick starts again", lambda: (now := app_pids(machine)) and now != [old], timeout=60)
    time.sleep(8)   # the launch cleanup runs off the main thread


def saved(machine, name):
    return machine.ssh(f"jq -c .tabs {SAVED} | grep -qi {name.removeprefix('varnick-')}", check=False).returncode == 0


def untouched(bed, panes, when):
    machine = bed.machine
    now = sessions(machine)
    for name, pid in panes.items():
        bed.check(f"{when}: the pane's program is the same process", now.get(name, {}).get("pid") == pid, f"{pid} -> {now.get(name, {}).get('pid')}")
        bed.check(f"{when}: and it has a saved tab", saved(machine, name))
        bed.check(f"{when}: and it is still working", turn(machine, name) == "working", turn(machine, name))
    again = [line for line in starts(machine) if f"varnick-{line[0].lower()}" in panes]
    bed.check(f"{when}: neither was started again", len(again) == len(panes), f"{again}")


def guest_reboot(bed):
    machine = bed.machine
    machine.ssh("echo admin | sudo -S shutdown -r now", check=False)
    time.sleep(40)

    def back():
        try:
            return machine.ssh("pgrep -x Dock", check=False, timeout=10).stdout.strip()
        except Exception:   # not answering yet
            return None

    wait_for("the machine to be back", back, 300)
    time.sleep(20)


def run(bed):
    machine = bed.machine
    install(machine)
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    first = open_claude(bed, "work 900 alpha", "working", key=False)
    second = open_claude(bed, "work 900 bravo", "working")
    panes = {name: sessions(machine)[name]["pid"] for name in (first, second)}

    time.sleep(3)
    kill(bed)
    untouched(bed, panes, "killed mid-turn")

    # A terminal from the split picker. One kill lands before its shell has started, one after.
    for delay in (0.0, 1.5):
        begun = len(sessions(machine))
        machine.key("alt-1")
        time.sleep(1)
        machine.key("alt-shift-e")
        time.sleep(1)
        machine.screen().keyPress("t")
        time.sleep(delay)
        kill(bed)
        untouched(bed, panes, f"killed {delay} s into a split")
        if delay:
            bed.check("the split had begun when it was killed", len(sessions(machine)) > begun, f"{begun} -> {len(sessions(machine))} sessions")

    # A turn long enough to outlast the kills; the restart of the Mac ends it.
    conversations = {line[0]: line[2] for line in starts(machine) if f"varnick-{line[0].lower()}" in panes}
    guest_reboot(bed)
    bed.check("after the Mac's restart no session is left", not set(panes) & set(sessions(machine)))
    machine.ssh(f"open {GUEST_APP}")
    time.sleep(10)
    for key in ("alt-1", "alt-2"):
        machine.key(key)
        time.sleep(5)

    def resumed():
        return {line[0]: line[2] for line in starts(machine) if line[1] == "resume" and line[0] in conversations}

    bed.expect("each tab resumes its own conversation", lambda: resumed() == conversations, timeout=45)
    prompts = machine.ssh("cat ~/.claude/projects/*/*.jsonl | jq -r 'select(.type == \"user\") | .message.content' | grep -c '^work 900'", check=False).stdout.strip()
    bed.check("and neither prompt was sent again", prompts == "2", prompts)

    # ---- the saved file is damaged
    before = sessions(machine)
    kill(bed, "TERM", then=f"head -c 300 {SAVED} > /tmp/cut && cp /tmp/cut {SAVED}")
    bed.expect("the launch says it couldn't read its saved tabs", lambda: machine.find("couldn't read", label="notice")[0], timeout=30)
    machine.key("enter")
    bed.check("and ends no session", set(before) <= set(sessions(machine)), f"{sorted(set(before) - set(sessions(machine)))} ended")
    kept = machine.ssh(f"cmp /tmp/cut '{SUPPORT}'/sessions.unreadable-*.json", check=False).returncode
    bed.check("and keeps the file as it was", kept == 0)
    crashes = machine.ssh("ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -iE '^(Varnick|zmx|bun)' || true").stdout.split()
    bed.check("no crash report of Varnick's, zmx's or bun's", not crashes, f"{crashes}" if crashes else "")
