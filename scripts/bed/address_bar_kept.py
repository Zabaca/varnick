"""An open address bar is built again when the pane beside it goes. What is typed in it stays, it has the keyboard when its pane takes over, and it
takes the keyboard from no field. Each case several times over, since two of the faults came and went. A server logs every address asked for.

    uv run scripts/bed/scenario.py address_bar_kept
"""

import time

from bed import GUEST_ZMX, wait_for
from first_run import launch
from smoke import sessions
from typed_after_end import ADDRESS, SERVER, SITE, press, split, tab, type_through


def asked(machine):
    return machine.ssh("cat requests", check=False).stdout.split()


def reached(bed, what, path, timeout=20):
    """The server was asked for `path`, exactly: the bar held it and ↩ opened it."""
    try:
        wait_for(path, lambda: path in asked(bed.machine), timeout)
    except Exception:
        pass
    bed.check(what, path in asked(bed.machine), f"asked for {asked(bed.machine)[-4:]}")


def browser_beside_terminal(bed):
    """The tab's one pane is a browser: a terminal is split off beside it, and the keyboard goes back to the browser. Returns the terminal's session."""
    name = split(bed)
    bed.machine.key("alt-shift-h")
    time.sleep(1.5)
    return name


def open_bar(machine, path):
    """⌘L, which selects what the bar holds, and `path` typed over it."""
    machine.key("alt-l")
    time.sleep(1)
    machine.type(f"{SITE}/{path}")
    time.sleep(0.5)


def typing_in_the_bar(bed, n):
    """The terminal beside ends by itself under typing in the bar."""
    machine = bed.machine
    name = browser_beside_terminal(bed)
    open_bar(machine, "")
    word = f"beforetheend{n}zz"
    end = lambda: machine.ssh(f"{GUEST_ZMX} kill {name}", check=False)
    type_through(bed, end, len(word), after=3, keys=list(word))
    wait_for("the terminal gone", lambda: name not in sessions(machine), 30)
    time.sleep(1.5)
    press(machine, "enter")
    reached(bed, f"typing in the bar as the pane beside it ends, try {n}: all of it is kept", word)


def takes_over(bed, n):
    """The terminal being typed into ends, and the browser, its bar open with something in it, takes over."""
    machine = bed.machine
    name = browser_beside_terminal(bed)
    open_bar(machine, f"draft{n}")
    machine.key("alt-shift-l")
    time.sleep(1.5)
    mine = f"/tmp/dying-bar-{n}"
    machine.type(f"stty raw -echo; dd bs=1 of={mine} 2>/dev/null; exit\n")
    time.sleep(1.5)
    type_through(bed, lambda: machine.ssh(f"pkill -f 'of={mine}$'", check=False), 16, keys=list("abcdefgh"))
    wait_for("the terminal gone", lambda: name not in sessions(machine), 30)
    time.sleep(3)
    machine.type("zzqq")
    time.sleep(1)
    bed.check(f"the browser takes over, try {n}: after a pause the typing is in its bar", bool(machine.find("zzqq", label="bar")[0]))
    press(machine, "enter")
    reached(bed, f"the browser takes over, try {n}: the bar kept what it held, and the typing went after it", f"draft{n}zzqq", timeout=10)


def takes_over_from_the_left(bed, n):
    """The same with the browser on the right of the terminal, and nothing but the typing after the pause in its bar."""
    machine = bed.machine
    name = tab(bed)
    machine.key("alt-shift-e")
    bed.expect("the picker offers a browser", lambda: machine.find("Browser")[0], timeout=20)
    machine.type("b")
    bed.expect("its address bar is open", lambda: machine.find(ADDRESS)[0], timeout=20)
    machine.key("alt-shift-h")
    time.sleep(1.5)
    mine = f"/tmp/dying-right-{n}"
    machine.type(f"stty raw -echo; dd bs=1 of={mine} 2>/dev/null; exit\n")
    time.sleep(1.5)
    type_through(bed, lambda: machine.ssh(f"pkill -f 'of={mine}$'", check=False), 16, keys=list("abcdefgh"))
    wait_for("the terminal gone", lambda: name not in sessions(machine), 30)
    time.sleep(3)
    machine.type(f"{SITE}/right{n}")
    time.sleep(1)
    press(machine, "enter")
    reached(bed, f"the browser on the right takes over, try {n}: after a pause the typing is in its bar", f"right{n}", timeout=10)
    machine.key("alt-w")
    time.sleep(2)


def renaming(bed, n):
    """The terminal beside ends while the tab's name is being typed."""
    machine = bed.machine
    # A word, since a digit in a name is misread on screen.
    word = ("alpha", "bravo", "delta")[n]
    name = browser_beside_terminal(bed)
    open_bar(machine, f"held{n}")
    before = asked(machine)
    machine.key("alt-shift-r")
    time.sleep(1.5)
    machine.type(word)
    machine.ssh(f"{GUEST_ZMX} kill {name}", check=False)
    wait_for("the terminal gone", lambda: name not in sessions(machine), 30)
    time.sleep(2)
    machine.type("name\n")
    time.sleep(3)
    named, held = machine.find(f"{word}name", f"held{n}", label="renamed")
    bed.check(f"renaming as the pane beside the bar ends, try {n}: the whole name is the tab's", bool(named))
    bed.check(f"renaming as the pane beside the bar ends, try {n}: the bar is left as it was, and nothing is opened",
              bool(held) and asked(machine) == before, f"asked for {asked(machine)[len(before):]}")
    # The bar is opened so that the next try starts from a page again.
    machine.key("alt-l")
    time.sleep(1)
    machine.type(f"{SITE}/again{n}\n")
    wait_for("the page", lambda: f"again{n}" in asked(machine), 20)


def empty_bar_closed_while_renaming(bed):
    """⌘W on a browser with no address yet, while the tab's name is being typed: the name field is not taken for its bar."""
    machine = bed.machine
    tab(bed)
    machine.key("alt-shift-e")
    bed.expect("the picker offers a browser", lambda: machine.find("Browser")[0], timeout=20)
    machine.type("b")
    bed.expect("its address bar is open", lambda: machine.find(ADDRESS)[0], timeout=20)
    machine.key("alt-shift-r")
    time.sleep(1.5)
    machine.type("echo")
    machine.key("alt-w")
    time.sleep(2)
    machine.type("name\n")
    time.sleep(2)
    bed.check("⌘W on an empty browser during a rename: the whole name is the tab's", bool(machine.find("echoname", label="renamed")[0]))


def ordinary(bed):
    """The bar in ordinary use: a new browser's takes the typing at once, a click on the address opens it all selected, ⌘V pastes, esc puts it back."""
    machine = bed.machine
    tab(bed)
    machine.key("alt-shift-e")
    bed.expect("the picker offers a browser", lambda: machine.find("Browser")[0], timeout=20)
    machine.type("b")
    bed.expect("its address bar is open", lambda: machine.find(ADDRESS)[0], timeout=20)
    time.sleep(1)
    machine.type(f"{SITE}/fresh\n")
    reached(bed, "a new browser's bar takes the typing at once", "fresh")
    at, = bed.expect("its address is shown", lambda: (found := machine.find("/fresh", label="bar"))[0] and found, timeout=20)
    machine.click(*at)
    time.sleep(1)
    machine.type(f"{SITE}/clicked\n")
    reached(bed, "a click on the address opens the bar with all of it selected", "clicked")
    machine.key("alt-l")
    time.sleep(1)
    machine.type("junk")
    machine.key("esc")
    time.sleep(1)
    shown, junk = machine.find("/clicked", "junk", label="bar")
    bed.check("esc puts the address back", bool(shown) and not junk)
    machine.ssh(f"printf %s {SITE}/pasted | pbcopy")
    machine.key("alt-l")
    time.sleep(1)
    machine.key("alt-v")
    time.sleep(1)
    press(machine, "enter")
    reached(bed, "⌘V pastes into the bar", "pasted")


def run(bed):
    machine = bed.machine
    machine.ssh("cat > serve.pl", input=SERVER)
    machine.ssh("nohup perl serve.pl >/tmp/serve.log 2>&1 </dev/null &")
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    # A tab of one browser with a page in it.
    tab(bed)
    machine.key("alt-shift-e")
    bed.expect("the picker offers a browser", lambda: machine.find("Browser")[0], timeout=20)
    machine.type("b")
    bed.expect("its address bar is open", lambda: machine.find(ADDRESS)[0], timeout=20)
    machine.key("alt-shift-h")
    time.sleep(1.5)
    machine.key("alt-w")
    time.sleep(2)
    open_bar(machine, "start")
    press(machine, "enter")
    reached(bed, "a page is up in the browser", "start")
    for n in range(4):
        typing_in_the_bar(bed, n)
    for n in range(5):
        takes_over(bed, n)
    for n in range(5):
        takes_over_from_the_left(bed, n)
    for n in range(3):
        renaming(bed, n)
    ordinary(bed)
    empty_bar_closed_while_renaming(bed)
