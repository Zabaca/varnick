"""The smoke scenario (bed.py smoke): launch, a terminal pane, typed and read back, a second pane, Restart Varnick, the sessions still there.

A check reads the guest's own facts (processes, zmx's listing, files the typed commands write) and the screen's text, never the app's insides.
"""

import re
import time

from bed import GUEST_APP, GUEST_ZMX, SCREEN

TICKS = "/tmp/bed-ticks"


def app_pids(machine):
    return machine.ssh(f"pgrep -f '^{GUEST_APP}/Contents/MacOS/Varnick$'", check=False).stdout.split()


def sessions(machine):
    """zmx's sessions as Varnick's panes started them: name -> fields."""
    listing = machine.ssh(f"{GUEST_ZMX} list", check=False).stdout
    rows = [dict(field.split("=", 1) for field in line.strip().split("\t") if "=" in field) for line in listing.splitlines()]
    return {row["name"]: row for row in rows if row.get("name", "").startswith("varnick-") and "ended" not in row}


def file_says(machine, path, text):
    return machine.ssh(f"cat {path}", check=False).stdout.strip() == text


def footprint_mb(machine, pid):
    out = machine.ssh(f"footprint -p {pid}", check=False, timeout=60).stdout
    match = re.search(r"Footprint:\s+([\d.]+)\s+(KB|MB|GB)", out)
    if not match:
        return None
    return round(float(match.group(1)) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[match.group(2)])


def status_item(path):
    """The x of the leftmost thing drawn among the menu bar's status items on a screenshot, or None. A column is drawn when it has contrast of its
    own from top to bottom, which the wallpaper behind the bar, drawn yet or not, does not give it: two shots compared read as changed all over
    when the wallpaper came between them, and the click went to the middle of nothing."""
    from PIL import Image

    # Right of the app's own menus, left of the clock.
    left = SCREEN[0] - 440
    bar = Image.open(path).convert("L").crop((left, 4, SCREEN[0] - 170, 24))
    ranges = [bar.crop((x, 0, x + 1, bar.height)).getextrema() for x in range(bar.width)]
    drawn = [x for x, (low, high) in enumerate(ranges) if high - low > 60]
    if not drawn:
        return None
    end = next((a for a, b in zip(drawn, drawn[1:]) if b - a > 8), drawn[-1])
    return left + (drawn[0] + end) // 2


def menu_icon(machine, before):
    """Where Varnick's menu bar icon is: an app's item goes left of the system's own, so it is the leftmost now, left of the leftmost before."""
    now, had = status_item(machine.shot("menu-bar")), status_item(before)
    return (now, 14) if now and (had is None or now < had - 10) else None


def run(bed):
    machine, nonce = bed.machine, bed.nonce

    # ---- launch
    bare = machine.shot("before-launch")
    started = time.monotonic()
    opened = machine.ssh(f"open {GUEST_APP}", check=False)
    bed.check("macOS opens the app", opened.returncode == 0, opened.stderr.strip())

    def all_shown(*wanted, label="find"):
        """Where the texts show, or None until all do: `find` answers a list, which counts as true with nothing found."""
        found = machine.find(*wanted, label=label)
        return found if all(found) else None

    got_it, _ = bed.expect("launches, and a first run shows the welcome", lambda: all_shown("Got it", "Welcome to Varnick", label="welcome"), timeout=90)
    bed.timed("launch_to_welcome", started)
    pids = app_pids(machine)
    bed.check("exactly one Varnick runs", len(pids) == 1, f"pids {pids}")
    icon = bed.expect("its menu bar icon is there", lambda: menu_icon(machine, bare), timeout=20)
    bed.numbers["menu_bar_icon_x"] = icon[0]

    # ---- a terminal pane. A fresh Mac has no Claude Code, and the search alone takes no ⌘⇧T, so the first tab is today's transcript.
    machine.click(*got_it)
    time.sleep(1)
    machine.type("!transcript")
    time.sleep(1)
    machine.key("enter")
    bed.expect("a first tab opens from the search", lambda: machine.find("Welcome to Varnick")[0] is None and machine.find("Transcript")[0], timeout=30)
    started = time.monotonic()
    machine.key("alt-shift-t")
    first = bed.expect("⌘⇧T opens a terminal pane with a shell", lambda: len(sessions(machine)) == 1 and sessions(machine), timeout=45)
    bed.expect("its prompt is on screen", lambda: machine.find("admin@")[0], timeout=30)
    bed.timed("terminal_open", started)
    first_name = next(iter(first))

    # ---- typed, and read back both from the disk and from the screen
    machine.type(f"echo bed-{nonce}-$((6*7)) | tee /tmp/bed-one\n")
    bed.expect("what is typed reaches the shell", lambda: file_says(machine, "/tmp/bed-one", f"bed-{nonce}-42"), timeout=30)
    bed.expect("its output is on screen", lambda: machine.find(f"bed-{nonce}-42")[0], timeout=30)
    # A clock that only a session that never stopped keeps without a hole.
    machine.type(f"while :; do date +%s >> {TICKS}; sleep 1; done\n")
    bed.expect("a loop runs in the first pane", lambda: machine.ssh(f"test -s {TICKS}", check=False).returncode == 0, timeout=20)

    # ---- a second pane beside it
    machine.key("alt-shift-e")
    bed.expect("⌘⇧E offers a split", lambda: machine.find("Split side by side")[0], timeout=20)
    machine.key("enter")
    both = bed.expect("the split opens a second terminal", lambda: len(sessions(machine)) == 2 and sessions(machine), timeout=45)
    time.sleep(2)
    machine.type(f"echo bed-{nonce}-$((8*9)) | tee /tmp/bed-two\n")
    bed.expect("typing reaches the second pane", lambda: file_says(machine, "/tmp/bed-two", f"bed-{nonce}-72"), timeout=30)
    bed.expect("both panes show their output at once", lambda: all(machine.find(f"bed-{nonce}-42", f"bed-{nonce}-72")), timeout=30)

    # ---- Restart Varnick, from its menu, as a person does it
    shells = {name: row["pid"] for name, row in sessions(machine).items()}
    old = app_pids(machine)
    bed.check("Varnick is still running", len(old) == 1, f"pids {old}")
    bed.numbers["varnick_footprint_mb_before_restart"] = footprint_mb(machine, old[0])
    machine.click(*icon)
    entry, _ = bed.expect("the menu offers Restart Varnick", lambda: all_shown("Restart Varnick", "Quit"), timeout=20)
    machine.click(*entry)
    bed.expect("the Restart card asks", lambda: all(machine.find("Restart Varnick", "Cancel")), timeout=20)
    started = time.monotonic()
    machine.key("enter")
    new = bed.expect("Varnick restarts as a new process", lambda: (p := app_pids(machine)) and len(p) == 1 and p != old and p, timeout=60)
    bed.timed("restart_new_process", started)

    # ---- the sessions lived through it
    after = sessions(machine)
    bed.check("both zmx sessions are still listed", set(after) == set(shells), f"before {sorted(shells)}, after {sorted(after)}")
    now = {name: row["pid"] for name, row in after.items()}
    bed.check("their shells are the same processes", now == shells, f"before {shells}, after {now}")
    bed.expect("both panes are back on screen with what they showed", lambda: all(machine.find(f"bed-{nonce}-42", f"bed-{nonce}-72")), timeout=60)
    bed.timed("restart_to_panes", started)
    bed.expect("Varnick is attached to both again", lambda: [row.get("clients") for row in sessions(machine).values()] == ["1", "1"], timeout=30)
    time.sleep(3)
    ticks = [int(line) for line in machine.ssh(f"cat {TICKS}").stdout.split()]
    gap = max((b - a for a, b in zip(ticks, ticks[1:])), default=999)
    age = int(machine.ssh("date +%s").stdout) - ticks[-1]
    bed.check("the loop never stopped", gap <= 3 and age <= 3, f"{len(ticks)} ticks, widest gap {gap} s, last {age} s ago")
    machine.type(f"echo bed-{nonce}-$((9*9)) | tee /tmp/bed-three\n")
    bed.expect("the keyboard is back in the pane that had it", lambda: file_says(machine, "/tmp/bed-three", f"bed-{nonce}-81"), timeout=30)
    bed.expect("and its output shows", lambda: machine.find(f"bed-{nonce}-81")[0], timeout=30)
    bed.numbers["varnick_footprint_mb_after_restart"] = footprint_mb(machine, new[0])

    crashes = machine.ssh("ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -iE '^(Varnick|zmx|bun)' || true").stdout.split()
    bed.check("no crash report of Varnick's, zmx's or bun's", not crashes, f"{crashes}" if crashes else "")
