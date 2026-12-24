"""What the board says of a Claude pane that waits on you or stopped on an API error (the stand-in of `claude-standin.sh`, which runs Varnick's
hooks and writes the transcript's error entry as Claude Code does): "Needs permission", "Question" and "API error", and a prompt answered clears it.

    uv run scripts/bed/scenario.py board_marks
"""

import time

from first_run import launch
from standin import install, open_claude, turn


def on_screen(bed, words):
    return bed.machine.find(words, label="board")[0]


def run(bed):
    machine = bed.machine
    install(machine)
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    open_claude(bed, "apierror", "working", key=False)
    time.sleep(5)
    open_claude(bed, "question", "question")
    asking = open_claude(bed, "ask", "permission")

    machine.key("alt-shift-b")
    for words in ("Needs permission", "Question", "API error"):
        bed.expect(f"the board says \"{words}\"", lambda: on_screen(bed, words), timeout=30)
    machine.key("esc")
    time.sleep(1)

    # The permission pane is the one in front: answered, its mark goes.
    machine.type("y")
    machine.key("enter")
    bed.expect("answered, its turn is waiting", lambda: turn(machine, asking) == "waiting", timeout=30)
    machine.key("alt-shift-b")
    bed.expect("the board still has the question", lambda: on_screen(bed, "Question"), timeout=30)
    time.sleep(3)
    bed.check("and no permission is asked for", not on_screen(bed, "Needs permission"))
