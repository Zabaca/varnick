"""A Mac with no Claude Code: the welcome's two buttons that start it say so on the click, with nothing typed, in a line that is 4.5:1 or more against its
ground in the light appearance and the dark one, under the empty field and under a typed one, measured from the screenshot's pixels. It stays through an edit
of the field; a refusal of what was typed does not, and reads at 4.5:1 or more over a dark terminal too.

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
    # The empty field's placeholder ("commands" is a word of it) tells the typed screen from the one before the key arrived.
    bed.expect(f"{appearance}: a typed letter keeps the line", lambda: (f := bed.machine.find("Claude Code wasn't found", "commands"))[0] and not f[1], timeout=20)
    measure(bed, problems, f"{appearance}, typed prompt", ["Claude Code wasn't found"])
    bed.machine.key("bsp")
    bed.expect(f"{appearance}: with the field emptied again the line is still there",
               lambda: all(bed.machine.find("Claude Code wasn't found", "commands")), timeout=20)


def refusal_over_a_terminal(bed, icon, problems):
    """A refusal on the highlighted prompt line over a dark terminal, which is the darkest ground the light box gets, and gone once the field is emptied."""
    machine = bed.machine
    welcome_step(bed, icon, "Got it")
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    machine.key("alt-shift-t")
    bed.expect("a terminal is open", lambda: machine.find("admin@")[0] and not machine.find("Ask Claude Code")[0], timeout=45)
    machine.key("alt-n")
    bed.expect("the search box is over the terminal", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    time.sleep(1)
    machine.type("^nosuch hi\n")
    bed.expect("a peer's name that fits none is refused on the prompt line", lambda: machine.find("No paired peer answers")[0], timeout=20)
    measure(bed, problems, "light, over a dark terminal", ["No paired peer answers"])
    machine.key("alt-a")
    machine.key("bsp")
    bed.expect("the field is empty", lambda: machine.find("commands")[0], timeout=20)
    bed.expect("emptying the field takes the refusal away", lambda: not machine.find("No paired peer answers")[0], timeout=20)
    close_all(machine)  # the box, then the terminal's tab
    machine.key("alt-w")  # and the window that leaves empty, which would stand over System Settings
    bed.expect("the terminal's window is closed", lambda: not machine.find("No tabs in this window")[0], timeout=20)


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
    refusal_over_a_terminal(bed, icon, problems)
    go_dark(bed)
    welcome_step(bed, icon, "Open a Claude pane")
    says_why(bed, "dark: Open a Claude pane")
    read_line(bed, problems, "dark")

    bed.check("the lines read at 4.5:1 or more", not problems, "; ".join(problems))
