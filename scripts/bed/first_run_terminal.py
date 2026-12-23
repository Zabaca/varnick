"""⌘⇧T from the search box: with no tab open it starts a plain terminal, and over a tab it starts another in that window.

    uv run scripts/bed/scenario.py first_run_terminal
"""

import time

from first_run import launch
from smoke import file_says, sessions


def shell(bed, count):
    """⌘⇧T, then: `count` sessions, the launcher gone, and typing reaching the new shell."""
    machine = bed.machine
    machine.key("alt-shift-t")
    bed.expect(f"⌘⇧T in the search box opens terminal {count}", lambda: len(sessions(machine)) == count, timeout=45)
    bed.expect("the search box is gone and the prompt is on screen", lambda: machine.find("admin@")[0] and not machine.find("Ask Claude Code")[0], timeout=30)
    machine.type(f"echo bed-{bed.nonce}-{count} > /tmp/bed-{count}\n")
    bed.expect("what is typed reaches it", lambda: file_says(machine, f"/tmp/bed-{count}", f"bed-{bed.nonce}-{count}"), timeout=30)


def run(bed):
    machine = bed.machine
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0] and not sessions(machine), timeout=20)
    shell(bed, 1)

    machine.key("alt-n")
    bed.expect("⌘N brings the search box over the tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    time.sleep(1)
    shell(bed, 2)
