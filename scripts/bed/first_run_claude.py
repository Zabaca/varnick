"""A Mac with no Claude Code: the welcome's two buttons that start it say so on the click, with nothing typed.

    uv run scripts/bed/scenario.py first_run_claude
"""

import time

from first_run import choose, launch, missing


def says_why(bed, step):
    """On screen with no key pressed: what is missing and where to get it."""
    bed.expect(f"{step} says Claude Code wasn't found, and where to get it",
               lambda: all(bed.machine.find("Claude Code wasn't found", "claude.com/claude-code", label="why")), timeout=30)


def run(bed):
    machine = bed.machine
    missing(bed, "claude")
    icon = launch(bed)

    card, = machine.find("Open a Claude pane")
    machine.click(*card)
    says_why(bed, "Open a Claude pane")

    machine.key("esc")
    time.sleep(1)
    machine.key("alt-w")
    time.sleep(1)
    choose(bed, icon, "Welcome to Varnick")
    split, = bed.expect("the welcome is back", lambda: (found := machine.find("Split it"))[0] and found, timeout=20)
    machine.click(*split)
    says_why(bed, "Split it")
