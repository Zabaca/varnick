"""The card of a terminal another Mac controls, in a narrow split: all of its text is on screen, and `esc` answers its "End this session?".

    uv run scripts/bed/scenario.py controlled_card
"""

import time

from bed import GUEST_ZMX
from first_run import launch
from smoke import sessions


def missing_from_screen(machine, *wanted):
    """The wanted texts not on screen, read with the pointer on another pane: resting on a split's pane it shows that pane's grip, over its top."""
    machine.screen().mouseMove(300, 400)
    time.sleep(0.5)
    return [text for text, at in zip(wanted, machine.find(*wanted)) if not at]


def run(bed):
    machine, problems = bed.machine, []
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    machine.key("alt-shift-t")
    bed.expect("a terminal is open", lambda: len(sessions(machine)) == 1 and machine.find("admin@")[0], timeout=45)
    time.sleep(2)
    for count in (2, 3):
        before = set(sessions(machine))
        machine.key("alt-shift-e")
        bed.expect("⌘⇧E offers a split", lambda: machine.find("Split side by side")[0], timeout=20)
        machine.key("enter")
        bed.expect(f"a split makes {count} terminals", lambda: len(sessions(machine)) == count, timeout=45)
        time.sleep(2)
    narrow, = set(sessions(machine)) - before

    machine.ssh(f"{GUEST_ZMX} set {narrow} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{narrow}'", check=False)
    bed.expect("the narrow pane says another Mac controls it", lambda: machine.find("Last controlled")[0], timeout=30)
    time.sleep(2)
    cut = missing_from_screen(machine, "Last controlled on", "another Mac", "end it", "Take over")
    bed.numbers["cut_on_the_card"] = len(cut)
    if cut:
        problems.append(f"the card is cut: {cut} not on screen")

    machine.key("alt-w")
    bed.expect("⌘W asks before ending it", lambda: machine.find("End this")[0], timeout=20)
    time.sleep(1)
    cut = missing_from_screen(machine, "End this session?", "another Mac", "End session", "Keep running")
    if cut:
        problems.append(f"the question is cut: {cut} not on screen")
    machine.shot("asking")
    machine.key("esc")
    time.sleep(3)
    if machine.find("End this")[0]:
        problems.append("esc did not answer the question")
    elif len(sessions(machine)) != 3 or not machine.find("Take over")[0]:
        problems.append(f"after esc: {len(sessions(machine))} sessions, or no card")
    bed.check("the card of a session controlled elsewhere reads in a narrow split, and esc keeps it", not problems, "; ".join(problems))
