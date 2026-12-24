"""A Claude that dies with its turn unfinished, in a tab nobody is looking at, leaves a card that says so; one that dies while waiting for the next
prompt leaves a card that only says it ended, and so does one the user ends, mid-turn or with a command left running. In a split, one that died
working is still said when the other ends later. Claude is the stand-in of `claude-standin.sh`; the ways out it tells apart are Claude Code's own
(`SessionEnd`'s reason: `prompt_input_exit` for /exit and ctrl-d, mid-turn too; none for a kill).

    uv run scripts/bed/scenario.py ended_working
"""

import json
import time
from pathlib import Path

from bed import GUEST_APP, wait_for
from first_run import launch
from smoke import app_pids, sessions

STANDIN = Path(__file__).with_name("claude-standin.sh")
PANES = "/Users/admin/Library/Application Support/Varnick/panes"
SAVED = "/Users/admin/Library/Application Support/Varnick/sessions.json"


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


def card(machine, name):
    """The saved ended card of the tab that held the pane of zmx session `name`: True or False for "while working", None with no card."""
    saved = json.loads(machine.ssh(f"cat '{SAVED}'").stdout)
    pane = name.removeprefix("varnick-")
    for tab in saved.get("endedTabs", []):
        if pane in json.dumps(tab).lower():
            return tab.get("endedMidTurn", False)
    return None


def ends(bed, name, mid_turn, what):
    """The pane of `name` has gone, and its tab's card says `mid_turn`."""
    machine = bed.machine
    bed.expect(f"{what}: the pane is gone", lambda: name not in sessions(machine), timeout=30)
    time.sleep(3)
    said = card(machine, name)
    bed.check(f"{what}: the card says {'it ended while working' if mid_turn else 'only that it ended'}", said is mid_turn, f"{said}")


def by_hand(bed):
    machine = bed.machine
    name = open_claude(bed, "serve", "waiting")
    time.sleep(2)
    machine.key("ctrl-d")
    ends(bed, name, False, "ctrl-d with a command left running")
    name = open_claude(bed, "busy", "working")
    time.sleep(2)
    machine.type("/exit\n")
    ends(bed, name, False, "/exit mid-turn")


def split(bed):
    machine = bed.machine
    first = open_claude(bed, "hello left", "waiting")
    before = set(sessions(machine))
    machine.key("alt-shift-e")
    time.sleep(2)
    machine.type("c")
    second, = bed.expect("a second Claude beside it", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(5)
    machine.type("busy\n")
    bed.expect("it is mid-turn", lambda: turn(machine, second) == "working", timeout=30)
    machine.ssh(f"kill -9 {sessions(machine)[second]['pid']}")
    bed.expect("it has died", lambda: second not in sessions(machine), timeout=30)
    time.sleep(3)
    machine.type("/exit\n")
    ends(bed, first, True, "the other of a split ends after one died working")


def again(bed):
    """A pane that was ended by hand and starts Claude again is not still marked: its card is resumed, and that one is killed mid-turn."""
    machine = bed.machine
    name = open_claude(bed, "hello once", "waiting")
    machine.type("/exit\n")
    ends(bed, name, False, "/exit at the prompt")
    machine.key("alt-shift-b")
    time.sleep(3)
    at, = bed.expect("its card is on the board", lambda: (found := machine.find("hello once", label="board"))[0] and found, timeout=30)
    machine.click(*at)
    time.sleep(1)
    machine.key("enter")
    bed.expect("the card resumes it", lambda: name in sessions(machine), timeout=45)
    time.sleep(5)
    machine.type("busy\n")
    bed.expect("it is mid-turn again", lambda: turn(machine, name) == "working", timeout=30)
    machine.ssh(f"kill -9 {sessions(machine)[name]['pid']}")
    ends(bed, name, True, "the resumed one is killed")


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
    machine.key("esc")
    time.sleep(2)
    by_hand(bed)
    split(bed)
    again(bed)
