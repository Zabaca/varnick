"""A Mac with no Claude Code: the welcome's two buttons that start it say so on the click, with nothing typed, in a line that is 4.5:1 or more against its
ground in the light appearance and the dark one, under the empty field and under a typed one, measured from the screenshot's pixels.

    uv run scripts/bed/scenario.py first_run_claude
"""

import time

from first_run import choose, go_dark, launch, measure, missing


def says_why(bed, step):
    """On screen with no key pressed: what is missing and where to get it."""
    bed.expect(f"{step} says Claude Code wasn't found, and where to get it",
               lambda: all(bed.machine.find("Claude Code wasn't found", "claude.com/claude-code", label="why")), timeout=30)


def close_all(machine):
    """The search box, then the empty window it was over."""
    machine.key("esc")
    time.sleep(1)
    machine.key("alt-w")
    time.sleep(1)


def welcome_step(bed, icon, button):
    choose(bed, icon, "Welcome to Varnick")
    where, = bed.expect("the welcome is back", lambda: (found := bed.machine.find(button))[0] and found, timeout=20)
    bed.machine.click(*where)


def read_line(bed, problems, appearance):
    """The line under the empty field, then on the highlighted prompt line once a letter is typed (which then goes back)."""
    measure(bed, problems, f"{appearance}, empty field", ["Claude Code wasn't found"])
    bed.machine.type("x")
    bed.expect(f"{appearance}: a typed letter keeps the line, with Start", lambda: all(bed.machine.find("Claude Code wasn't found", "Start")), timeout=20)
    measure(bed, problems, f"{appearance}, typed prompt", ["Claude Code wasn't found"])


def run(bed):
    machine, problems = bed.machine, []
    missing(bed, "claude")
    icon = launch(bed)

    card, = machine.find("Open a Claude pane")
    machine.click(*card)
    says_why(bed, "Open a Claude pane")
    read_line(bed, problems, "light")

    close_all(machine)
    welcome_step(bed, icon, "Split it")
    says_why(bed, "Split it")

    close_all(machine)
    go_dark(bed)
    welcome_step(bed, icon, "Open a Claude pane")
    says_why(bed, "dark: Open a Claude pane")
    read_line(bed, problems, "dark")

    bed.check("the line reads at 4.5:1 or more in both appearances", not problems, "; ".join(problems))
