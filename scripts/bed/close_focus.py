"""⌘W hands the keyboard on at once: what is typed straight after it reaches the pane that takes over, four quick presses close four panes, a held key
closes one, a close that asks still asks, and after a tab's last pane the tab that shows gets the keys. A pane that ends by itself takes no keys from
where they are going: the launcher or the board open over its tab, the field naming its tab, or another window. A tab that goes while it is being
named takes the rest of the name with it, and a window a page opens then takes nothing.

    uv run scripts/bed/scenario.py close_focus
"""

import time

from bed import GUEST_ZMX
from first_run import launch
from smoke import file_says, sessions

TRIES = 5


def press(machine, combo):
    """A key with nothing waited for after it."""
    machine.screen().keyPress(combo)


def press_button(machine, at):
    """A press with next to nothing waited for after it, where `machine.click` waits half a second. The 30 ms are the button's own: keys sent in the
    same instant as the press can be read before it has acted."""
    screen = machine.screen()
    screen.mouseMove(*at)
    time.sleep(0.2)
    screen.mousePress(1)
    time.sleep(0.03)


def split(bed, count):
    """A new terminal beside the focused one, which is focused; `count` sessions then run. Returns its session's name."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.key("alt-shift-e")
    bed.expect("⌘⇧E offers a split", lambda: machine.find("Split side by side")[0], timeout=20)
    machine.key("enter")
    bed.expect(f"a split makes {count} terminals", lambda: len(sessions(machine)) == count, timeout=45)
    time.sleep(2)
    name, = set(sessions(machine)) - before
    return name


def typed(bed, label, name):
    """Types a command at once; true when the shell ran exactly it."""
    machine = bed.machine
    word = f"{label}-{bed.nonce}-abcdefghij"
    machine.type(f"echo {word} > /tmp/bed-{name}\n")
    time.sleep(3)
    got = machine.ssh(f"cat /tmp/bed-{name}", check=False).stdout.strip()
    return got == word, got


def ran(machine, command, name):
    """Types `command > /tmp/bed-<name>` and returns what the file holds: empty when the line the shell got was not that."""
    machine.ssh(f"rm -f /tmp/bed-{name}")
    machine.type(f"{command} > /tmp/bed-{name}\n")
    time.sleep(3)
    return machine.ssh(f"cat /tmp/bed-{name}", check=False).stdout.strip()


def ends_by_itself(bed, seconds=8):
    """A split whose new, focused pane exits `seconds` from now. Returns a wait for that."""
    split(bed, 2)
    bed.machine.type(f"sleep {seconds}; exit\n")
    return lambda: bed.expect("the focused pane ends by itself", lambda: len(sessions(bed.machine)) == 1 + extra[0], timeout=40)


# Sessions of other windows, beyond the pane that stays.
extra = [0]


def keys_stay(bed):
    """A pane that ends by itself while the keyboard is elsewhere: nothing typed goes to the pane that takes its place."""
    machine, problems = bed.machine, []
    for name, combo, up in (("launcher", "alt-n", "Ask Claude Code"), ("board", "alt-shift-b", "Home")):
        ended = ends_by_itself(bed)
        machine.key(combo)
        bed.expect(f"the {name} is up over the tab", lambda: machine.find(up)[0], timeout=15)
        ended()
        time.sleep(1)
        machine.type("zzzz")
        time.sleep(1)
        if name == "launcher" and not machine.find("zzzz")[0]:
            problems.append("launcher: the typed letters are not on screen")
        machine.key("esc")
        time.sleep(1)
        got = ran(machine, "echo clean", name)
        if got != "clean":
            problems.append(f"{name}: keys went to the shell beneath (a command after it gave {got!r})")
            machine.key("ctrl-c")

    # A tab's name being typed: the pane that ends is one of its own, and the field is in the same window.
    ended = ends_by_itself(bed)
    machine.key("alt-shift-r")
    time.sleep(1)
    machine.type("ab")
    ended()
    time.sleep(1)
    machine.type("zzzz")
    time.sleep(1)
    if not machine.find("abzzzz")[0]:
        problems.append("rename: what was typed is not all in the name field")
    machine.key("esc")
    time.sleep(1)
    got = ran(machine, "echo clean", "rename")
    if got != "clean":
        problems.append(f"rename: keys went to the shell beside it (a command after it gave {got!r})")
        machine.key("ctrl-c")

    # A second window, with its own terminal; which shell a line reaches is told by its tty.
    ended = ends_by_itself(bed, 30)
    before = set(sessions(machine))
    machine.key("alt-shift-n")
    time.sleep(2)
    machine.key("alt-shift-t")
    bed.expect("a second window has a terminal", lambda: len(sessions(machine)) == len(before) + 1, timeout=45)
    time.sleep(3)
    mine = ran(machine, "tty", "window")
    extra[0] = 1
    ended()
    time.sleep(1)
    got = ran(machine, "tty", "window")
    if not mine.startswith("/dev/") or got != mine:
        problems.append(f"second window: typed on {mine!r}, ran on {got!r}")
    machine.key("alt-w")
    bed.expect("the second window's pane closes", lambda: len(sessions(machine)) == 1, timeout=30)
    extra[0] = 0
    time.sleep(1)
    machine.key("alt-w")  # the empty window it leaves
    time.sleep(2)
    bed.check("a pane ending by itself takes no keys from the launcher, the board, a tab's name or another window", not problems, "; ".join(problems))


def named_tab_goes(bed):
    """A one-pane tab whose shell exits while its name is still being typed. Returns how many sessions are left; typing is still going on."""
    machine = bed.machine
    count = len(sessions(machine))
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to name", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    machine.type("sleep 8; exit\n")
    machine.key("alt-shift-r")
    time.sleep(1)
    until = time.monotonic() + 13
    while time.monotonic() < until:
        machine.type("q")
        time.sleep(0.3)
    return count


def name_outlives_its_tab(bed):
    """The rest of a name typed after its tab has gone reaches no shell, and the keyboard comes back: with Return, by a pause, with a click, or when
    Varnick is hidden and shown. A Return held down gives the shell nothing."""
    machine, problems = bed.machine, []

    def typed_at_once(name):
        """A command typed with nothing waited for first: within the pause that would end the swallow by itself."""
        machine.type(f"echo {name} > /tmp/bed-{name}\n")

    def landed(name, how):
        time.sleep(3)
        got = machine.ssh(f"cat /tmp/bed-{name}", check=False).stdout.strip()
        if got != name:
            problems.append(f"{how}: a command typed after it gave {got!r}")
            machine.key("ctrl-c")

    machine.ssh("rm -f /tmp/bed-leak /tmp/bed-after-return /tmp/bed-after-pause /tmp/bed-after-click /tmp/bed-after-hide")
    count = named_tab_goes(bed)
    machine.type("; touch /tmp/bed-leak\n")
    typed_at_once("after-return")
    landed("after-return", "Return")
    if len(sessions(machine)) != count:
        problems.append("Return: the tab had not gone")
    if machine.ssh("test -e /tmp/bed-leak", check=False).returncode == 0:
        problems.append("Return: a shell ran the rest of the name")

    named_tab_goes(bed)
    time.sleep(4)
    typed_at_once("after-pause")
    landed("after-pause", "pause")

    named_tab_goes(bed)
    machine.click(1000, 500)
    typed_at_once("after-click")
    landed("after-click", "click")

    # ↩ held down: the pane that shows counts the lines it is given.
    machine.type("rm -f /tmp/bed-lines; while read x; do echo . >> /tmp/bed-lines; done\n")
    time.sleep(2)
    named_tab_goes(bed)
    screen = machine.screen()
    screen.keyDown("enter")
    time.sleep(2)
    screen.keyUp("enter")
    machine.type("x\n")
    time.sleep(2)
    lines = len(machine.ssh("cat /tmp/bed-lines", check=False).stdout.split())
    machine.key("ctrl-d")
    time.sleep(1)
    if lines != 1:
        problems.append(f"held Return: the shell was given {lines} lines for one typed after it")

    named_tab_goes(bed)
    machine.key("ctrl-space")
    time.sleep(0.5)
    machine.key("ctrl-space")
    time.sleep(0.5)
    typed_at_once("after-hide")
    landed("after-hide", "hidden and shown")
    bed.check("the rest of a name whose tab has gone reaches no shell, and the keyboard comes back", not problems, "; ".join(problems))


# A window is allowed for about 5 s after a click; this one comes late enough to start naming the tab first, as a sign-in popup can.
LATE_WINDOW = ('<h1>opener page</h1><script>document.body.onclick=function(){setTimeout(function(){window.open("about:blank")},3500)}</script>')


def page_window_leaves_the_name(bed):
    """A web page opens a window from the focused pane while the tab is being named: the name keeps the keyboard."""
    machine = bed.machine
    machine.key("alt-shift-t")
    time.sleep(3)
    machine.ssh(f"echo '{LATE_WINDOW}' > /tmp/pop.html")
    machine.key("alt-shift-e")
    browser, = bed.expect("the split picker offers Browser", lambda: (f := machine.find("Browser"))[0] and f, timeout=20)
    machine.click(*browser)
    bed.expect("a web pane asks for an address", lambda: machine.find("localhost:3000")[0], timeout=30)
    time.sleep(2)
    machine.type("file:///tmp/pop.html\n")
    heading, = bed.expect("the page loads", lambda: (f := machine.find("opener page"))[0] and f, timeout=60)
    machine.click(*heading)
    machine.key("alt-shift-r")
    time.sleep(0.5)
    machine.type("ab")
    time.sleep(8)  # past the page's delay
    machine.type("zzzz")
    time.sleep(2)
    machine.shot("popped")
    named = machine.find("abzzzz")[0]
    machine.key("esc")
    bed.expect("the page opened its window: the tab has three panes", lambda: machine.find("Web 3")[0] or machine.find("Terminal 3")[0], timeout=30)
    bed.check("a window a page opens while the tab is being named leaves the keyboard with the name", named, "see popped")


def run(bed):
    machine, problems = bed.machine, []
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    machine.key("alt-shift-t")
    bed.expect("a terminal is open", lambda: len(sessions(machine)) == 1 and machine.find("admin@")[0], timeout=45)
    time.sleep(2)

    keys_stay(bed)

    # ---- typed straight after ⌘W
    lost = []
    for n in range(1, TRIES + 1):
        split(bed, 2)
        press(machine, "alt-w")
        ok, got = typed(bed, "after", f"after-{n}")
        if not ok:
            lost.append(f"try {n}: {got!r}")
            machine.key("ctrl-c")
        bed.expect("the closed pane's session ends", lambda: len(sessions(machine)) == 1, timeout=30)
    bed.numbers["tries_with_keys_lost"] = len(lost)
    bed.check(f"{TRIES} tries: everything typed after ⌘W reaches the pane that takes over", not lost, "; ".join(lost))

    # ---- four presses, four panes
    for count in range(2, 6):
        split(bed, count)
    for _ in range(4):
        press(machine, "alt-w")
        time.sleep(0.05)
    ok, got = typed(bed, "four", "four")
    time.sleep(3)
    left = len(sessions(machine))
    bed.numbers["panes_left_after_four_presses"] = left
    bed.check("four quick presses close four panes", left == 1, f"{left} left")
    bed.check("and what follows reaches the one left", ok, repr(got))

    # ---- a held key closes one
    split(bed, 2)
    split(bed, 3)
    screen = machine.screen()
    screen.keyDown("alt")
    screen.keyDown("w")
    time.sleep(3)
    screen.keyUp("w")
    screen.keyUp("alt")
    time.sleep(3)
    bed.numbers["panes_closed_by_a_held_key"] = 3 - len(sessions(machine))
    bed.check("⌘W held for 3 s closes one pane", len(sessions(machine)) == 2, f"{3 - len(sessions(machine))} closed")

    # ---- a maximized pane: the one behind it is not on screen until the maximized one goes
    split(bed, len(sessions(machine)) + 1)
    count = len(sessions(machine))
    machine.key("alt-shift-enter")
    time.sleep(2)
    press(machine, "alt-w")
    ok, got = typed(bed, "max", "max")
    bed.check("typed after a maximized pane closes, it reaches the pane that shows", ok, repr(got))
    bed.expect("the maximized pane's session ends", lambda: len(sessions(machine)) == count - 1, timeout=30)

    # ---- ⌘W while a tab's name is typed: the pane closes, the name field keeps the keyboard and every letter
    split(bed, len(sessions(machine)) + 1)
    count = len(sessions(machine))
    machine.key("alt-shift-r")
    time.sleep(1)
    machine.type("ab")
    press(machine, "alt-w")
    machine.type("zzzz")
    time.sleep(2)
    named = machine.find("abzzzz")[0]
    bed.check("⌘W during a rename closes the pane and loses no letter of the name", named and len(sessions(machine)) == count - 1,
              f"{'all' if named else 'not all'} in the field, {len(sessions(machine))} of {count} sessions")
    machine.key("esc")
    time.sleep(1)
    ok, got = typed(bed, "renamed", "renamed")
    bed.check("and esc gives the keyboard back to the pane", ok, repr(got))

    # ---- a web pane closed while its address is being typed: the field goes with it, so the pane that takes over gets the keys
    count = len(sessions(machine))
    machine.key("alt-shift-e")
    browser, = bed.expect("the split picker offers Browser", lambda: (f := machine.find("Browser"))[0] and f, timeout=20)
    machine.click(*browser)
    bed.expect("a web pane asks for an address", lambda: machine.find("localhost:3000")[0], timeout=30)
    time.sleep(2)
    press(machine, "alt-w")
    time.sleep(2)
    ok, got = typed(bed, "web", "web")
    bed.check("typed after closing a web pane in its address field, it reaches the pane that shows", ok and len(sessions(machine)) == count, repr(got))

    # ---- the last pane of a tab: the tab that shows next gets the keys
    count = len(sessions(machine))
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a second tab", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    press(machine, "alt-w")
    ok, got = typed(bed, "tab", "tab")
    bed.check("typed after a tab's last pane closes, it reaches the tab that shows", ok, repr(got))
    bed.expect("the closed tab's session ends", lambda: len(sessions(machine)) == count, timeout=30)

    # ---- a tab that ends while its own name is being typed: the field goes with it, so the tab that shows gets the keys
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to name", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    machine.key("alt-shift-r")
    time.sleep(1)
    machine.type("ab")
    press(machine, "alt-w")
    ok, got = typed(bed, "named", "named")
    bed.check("typed straight after ⌘W on a tab being named, it reaches the tab that shows", ok, repr(got))
    bed.expect("the named tab's session ends", lambda: len(sessions(machine)) == count, timeout=30)

    # ---- and after the pane's ×
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to name", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    machine.key("alt-shift-r")
    time.sleep(1)
    machine.type("ab")
    machine.screen().mouseMove(1423, 110)
    time.sleep(1)
    machine.click(1423, 83)
    ok, got = typed(bed, "closed", "closed")
    bed.check("typed straight after the × on a tab being named, it reaches the tab that shows", ok, repr(got))
    bed.expect("the named tab's session ends", lambda: len(sessions(machine)) == count, timeout=30)

    # ---- and when that tab's shell exits by itself
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to name", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    machine.type("sleep 8; exit\n")
    machine.key("alt-shift-r")
    time.sleep(1)
    machine.type("ab")
    bed.expect("the named tab ends by itself", lambda: len(sessions(machine)) == count, timeout=40)
    time.sleep(3)
    ok, got = typed(bed, "gone", "gone")
    bed.check("after a tab exits during its own rename, typing reaches the tab that shows", ok, repr(got))

    name_outlives_its_tab(bed)

    # ---- a close that asks still asks: a terminal another Mac controls
    # A tab of its own: in a split the card's text is cut short.
    before = set(sessions(machine))
    machine.key("alt-shift-t")
    other, = bed.expect("⌘⇧T opens a terminal for it", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(2)
    count = len(sessions(machine))
    machine.ssh(f"{GUEST_ZMX} set {other} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{other}'", check=False)
    bed.expect("the pane says another Mac controls it", lambda: machine.find("Last controlled on")[0], timeout=30)
    press(machine, "alt-w")
    bed.expect("⌘W asks before ending it", lambda: machine.find("End this session?")[0], timeout=20)
    time.sleep(2)
    bed.check("and ends nothing meanwhile", len(sessions(machine)) == count, f"{len(sessions(machine))} of {count}")
    keep, = machine.find("Keep running")
    machine.click(*keep)
    bed.expect("kept, it stays", lambda: machine.find("Last controlled on")[0] and len(sessions(machine)) == count, timeout=20)

    # ---- a pane showing a card holds the keyboard in the card's screen: ending it hands the keys to the pane beside it
    count = len(sessions(machine))
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to split", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    other = split(bed, count + 2)
    machine.ssh(f"{GUEST_ZMX} set {other} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{other}'", check=False)
    bed.expect("the split's pane says another Mac controls it", lambda: machine.find("controlled on")[0], timeout=30)
    time.sleep(2)
    press(machine, "alt-w")
    end, = bed.expect("⌘W asks in the split", lambda: (f := machine.find("End session"))[0] and f, timeout=20)
    press_button(machine, end)
    ok, got = typed(bed, "card", "card")
    bed.check("what is typed as a card's pane ends reaches the pane beside it", ok and len(sessions(machine)) == count + 1, repr(got))

    # The same with the card alone in its tab: the tab that shows next gets the keys.
    count = len(sessions(machine))
    before = set(sessions(machine))
    machine.key("alt-shift-t")
    bed.expect("⌘⇧T opens a tab to hand over", lambda: len(sessions(machine)) == count + 1, timeout=45)
    time.sleep(2)
    alone, = set(sessions(machine)) - before
    machine.ssh(f"{GUEST_ZMX} set {alone} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{alone}'", check=False)
    bed.expect("the tab's pane says another Mac controls it", lambda: machine.find("controlled on")[0], timeout=30)
    time.sleep(2)
    press(machine, "alt-w")
    end, = bed.expect("⌘W asks in the tab", lambda: (f := machine.find("End session"))[0] and f, timeout=20)
    press_button(machine, end)
    ok, got = typed(bed, "card-tab", "card-tab")
    bed.check("what is typed as a card's tab goes reaches the tab that shows", ok and len(sessions(machine)) == count, repr(got))

    page_window_leaves_the_name(bed)
