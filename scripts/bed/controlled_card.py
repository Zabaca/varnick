"""The card of a terminal another Mac controls, in a narrow split: all of its text is on screen, and `esc` answers its "End this session?". In a very
small pane its buttons are on screen, whatever is cut of its text. A ⌘W that the other Mac overtakes by letting go is not a close: the rest of that
tab's name, typed after its shell has ended later, reaches no other shell.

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


def tiny_pane(bed):
    """A tab split down to a column of panes about 170 by 180 points. Returns the session of the middle one, which has a pane under it."""
    machine = bed.machine
    count = len(sessions(machine))
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to split small", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    splits = [("alt-shift-e", "Split side by side")] * 3 + [("alt-shift-o", "Split top and")] * 2
    made = []
    for combo, offer in splits:
        count, before = len(sessions(machine)), set(sessions(machine))
        machine.key(combo)
        bed.expect("a split is offered", lambda: machine.find(offer)[0], timeout=20)
        machine.key("enter")
        bed.expect("the split makes a terminal", lambda: len(sessions(machine)) == count + 1, timeout=45)
        time.sleep(2)
        made += set(sessions(machine)) - before
    return made[-2]


def take_control(bed, name):
    """Another Mac takes the session over: its pane shows the card."""
    machine = bed.machine
    machine.ssh(f"{GUEST_ZMX} set {name} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{name}'", check=False)


def let_go_before_the_answer(bed):
    """⌘W on a one-pane tab another Mac controls, which lets go before the question is answered; later the tab's shell ends while it is named."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab of one pane", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(2)
    name, = set(sessions(machine)) - before
    count = len(sessions(machine))
    take_control(bed, name)
    bed.expect("another Mac controls it", lambda: machine.find("Last controlled")[0], timeout=30)
    time.sleep(1)
    machine.key("alt-w")
    bed.expect("⌘W asks before ending it", lambda: machine.find("End this")[0], timeout=20)
    machine.ssh(f"{GUEST_ZMX} set {name} varnick-control=")
    bed.expect("the other Mac lets go, and the pane is live again", lambda: not any(machine.find("End this", "Take over", "Last controlled")), timeout=45)
    time.sleep(5)
    machine.click(700, 450)
    time.sleep(1)
    machine.ssh("rm -f /tmp/bed-leak")
    machine.type("sleep 8; exit\n")
    bed.expect("the live pane takes what is typed", lambda: machine.find("sleep 8")[0], timeout=10)
    machine.key("alt-shift-r")
    time.sleep(1)
    until = time.monotonic() + 13
    while time.monotonic() < until:
        machine.type("q")
        time.sleep(0.3)
    machine.type("; touch /tmp/bed-leak\n")
    time.sleep(3)
    bed.check("its shell has ended", len(sessions(machine)) == count - 1, f"{len(sessions(machine))} of {count}")
    bed.check("a close that was overtaken leaves the rest of a name reaching no shell", machine.ssh("test -e /tmp/bed-leak", check=False).returncode != 0)


def small(bed):
    machine, problems = bed.machine, []
    take_control(bed, tiny_pane(bed))
    time.sleep(10)
    machine.screen().mouseMove(300, 400)
    time.sleep(1)
    machine.shot("small")
    at, = machine.find("Take over")
    if not at:
        problems.append("Take over is not on screen")
    else:
        machine.click(at[0], at[1] + 35)  # under the button: the pane takes focus
        time.sleep(1)
        count = len(sessions(machine))
        machine.key("alt-w")
        time.sleep(3)
        cut = missing_from_screen(machine, "End this", "End session", "Keep running")
        machine.shot("small-asking")
        if cut:
            problems.append(f"asked to end: {cut} not on screen")
        machine.key("esc")
        time.sleep(3)
        if len(sessions(machine)) != count or not machine.find("Take over")[0]:
            problems.append(f"after esc: {len(sessions(machine))} of {count} sessions, or no card")
    bed.check("in a very small pane the card's buttons are on screen", not problems, "; ".join(problems))


def run(bed):
    machine, problems = bed.machine, []
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    machine.key("alt-shift-t")
    bed.expect("a terminal is open", lambda: len(sessions(machine)) == 1 and machine.find("admin@")[0], timeout=45)
    time.sleep(2)
    let_go_before_the_answer(bed)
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

    small(bed)
