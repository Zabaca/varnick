"""A first message whose Claude ends with it comes back to the search box, at once or when the box is next opened; not after /exit or a close by the
user. A terminal whose shell ends as it starts says so. Claude is the stand-in of `claude-standin.sh`.

    uv run scripts/bed/scenario.py lost_prompt
"""

import shlex
import time

from first_run import launch
from smoke import sessions
from standin import install

LINE = "exited before answering"
# Only a plain terminal's shell gives up: a Claude pane's is given its command line.
SHELL_GIVES_UP = "[[ -z $ZSH_EXECUTION_STRING ]] && exit 1"


def start(bed, prompt):
    """A Claude tab started with `prompt` from the box, which is open. Returns its zmx session's name."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.type(prompt)
    time.sleep(1)
    machine.key("enter")
    name, = bed.expect(f"a Claude pane starts on \"{prompt}\"", lambda: set(sessions(machine)) - before, timeout=45)
    return name


def gone(bed, name, timeout=45):
    bed.expect("its Claude has ended", lambda: name not in sessions(bed.machine), timeout=timeout)
    time.sleep(3)


def box(bed):
    bed.machine.key("alt-n")
    time.sleep(2)


def on_screen(machine, *words):
    return all(machine.find(*words, label="screen"))


def run(bed):
    machine = bed.machine
    install(machine)
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)

    # ---- ends after its first seconds, in front
    name = start(bed, "lost 8")
    gone(bed, name)
    bed.expect("the box comes back with the message and why", lambda: on_screen(machine, "lost 8", LINE), timeout=15)
    machine.key("esc")
    time.sleep(1)
    machine.key("alt-shift-b")
    time.sleep(3)
    bed.check("and no card says it ended while working", not machine.find("while working", label="board")[0])
    machine.key("esc")
    time.sleep(1)

    # ---- ends while another tab is in front
    box(bed)
    name = start(bed, "lost 12")
    machine.key("alt-shift-t")
    gone(bed, name)
    bed.check("nothing comes up over the tab in front", not on_screen(machine, LINE))
    box(bed)
    bed.expect("the box has the message the next time it opens", lambda: on_screen(machine, "lost 12", LINE), timeout=10)
    machine.key("esc")
    time.sleep(1)
    box(bed)
    bed.check("and only that time", not machine.find(LINE, label="screen")[0])

    # ---- the person's own /exit
    name = start(bed, "sit")
    time.sleep(6)
    machine.type("/exit\n")
    gone(bed, name)
    bed.check("/exit brings nothing back", not on_screen(machine, LINE))
    box(bed)
    bed.check("nor later", not machine.find(LINE, label="screen")[0])

    # ---- the person's own close
    name = start(bed, "sit")
    time.sleep(6)
    machine.key("alt-w")
    gone(bed, name)
    bed.check("closing the pane brings nothing back", not on_screen(machine, LINE))
    box(bed)
    bed.check("nor later", not machine.find(LINE, label="screen")[0])
    machine.key("esc")
    time.sleep(1)

    # ---- a terminal whose shell ends as it starts
    machine.ssh(f"echo {shlex.quote(SHELL_GIVES_UP)} >> ~/.zshrc")
    machine.key("alt-shift-t")
    bed.expect("a new terminal's shell ending at once is said", lambda: on_screen(machine, "ended as it started"), timeout=30)
