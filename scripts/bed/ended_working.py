"""A Claude that dies with its turn unfinished, in a tab nobody is looking at, leaves a card that says so; one that dies while waiting for the next
prompt leaves a card that only says it ended. Claude is the stand-in of `claude-standin.sh`, killed with no chance to run a hook.

    uv run scripts/bed/scenario.py ended_working
"""

import time
from pathlib import Path

from bed import GUEST_APP, wait_for
from first_run import launch
from smoke import app_pids, sessions

STANDIN = Path(__file__).with_name("claude-standin.sh")
PANES = "/Users/admin/Library/Application Support/Varnick/panes"


def turn(machine, name):
    return machine.ssh(f"cat '{PANES}/{name.removeprefix('varnick-')}/.varnick-turn'", check=False).stdout.strip()


def open_claude(bed, prompt, expected, key=True):
    """A Claude tab started with `prompt`, once its turn file says `expected`. Returns its zmx session's name."""
    machine = bed.machine
    before = set(sessions(machine))
    if key:
        machine.key("alt-n")
        time.sleep(2)
    machine.type(prompt)
    time.sleep(1)
    machine.key("enter")
    name, = bed.expect(f"a Claude pane starts on \"{prompt}\"", lambda: set(sessions(machine)) - before, timeout=45)
    bed.expect(f"its turn is {expected}", lambda: turn(machine, name) == expected, timeout=30)
    return name


def seen(bed, words):
    """The lines on screen holding `words`."""
    machine = bed.machine
    return [line for line, _, _ in machine.read(machine.shot("board")) if words.lower() in line.lower()]


def run(bed):
    machine = bed.machine
    machine.ssh("mkdir -p ~/.local/bin && cat > ~/.local/bin/claude && chmod +x ~/.local/bin/claude && echo 'export PATH=$HOME/.local/bin:$PATH' >> ~/.zshrc",
                input=STANDIN.read_text())
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    waiting = open_claude(bed, "hello there", "waiting", key=False)
    working = open_claude(bed, "work 600", "working")
    # A terminal in front, so both Claude tabs are behind.
    machine.key("alt-shift-t")
    time.sleep(5)
    for name in (waiting, working):
        machine.ssh(f"kill -9 {sessions(machine)[name]['pid']}")
    bed.expect("both Claude panes are gone", lambda: not {waiting, working} & set(sessions(machine)), timeout=30)
    time.sleep(3)
    bed.check("no banner comes up", not seen(bed, "while working"))
    machine.key("alt-shift-b")
    def both():
        lines = seen(bed, "Ended")   # the reader may give a line twice, the second time cut short
        return lines if any("while working" in line for line in lines) and any("while" not in line for line in lines) else None

    lines = bed.expect("one card says it ended while working, the other only that it ended", both, timeout=30)
    bed.check("no third card", len({line.split(" just")[0].split(" ago")[0][:18] for line in lines}) == 2, f"{lines}")
    # The card is saved: a Varnick started again says the same.
    old, = app_pids(machine)
    machine.ssh(f"kill {old}")
    wait_for("Varnick to end", lambda: not app_pids(machine), 30)
    machine.ssh(f"open {GUEST_APP}")
    bed.expect("Varnick starts again", lambda: (now := app_pids(machine)) and now != [old], timeout=60)
    time.sleep(8)
    machine.key("alt-shift-b")
    bed.expect("the card still says it ended while working", lambda: seen(bed, "Ended while working"), timeout=30)
