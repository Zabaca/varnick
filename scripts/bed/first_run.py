"""What the first-run scenarios share: a fresh Mac's first launch, and the menu bar icon's menu."""

import time
from collections import Counter

from bed import GUEST_APP


def menu_icon(machine):
    """Where Varnick's menu bar icon is: the leftmost thing drawn among the status items. Read from one screenshot: comparing with one from before the launch
    (the smoke scenario's way) reads the whole bar as changed when the wallpaper was drawn in between."""
    from PIL import Image

    left = 1000
    bar = Image.open(machine.shot("menu-bar")).convert("L").crop((left, 4, 1270, 24))
    ground = Counter(bar.getdata()).most_common(1)[0][0]
    drawn = [x for x in range(bar.width) if any(abs(bar.getpixel((x, y)) - ground) > 60 for y in range(bar.height))]
    if not drawn:
        return None
    end = next((a for a, b in zip(drawn, drawn[1:]) if b - a > 8), drawn[-1])
    return (left + (drawn[0] + end) // 2, 14)


def launch(bed):
    """Opens the app and waits for the welcome. Returns where the menu bar icon is."""
    machine = bed.machine
    machine.ssh(f"open {GUEST_APP}")
    bed.expect("a first run shows the welcome", lambda: all(machine.find("Welcome to Varnick", "Got it", label="welcome")), timeout=90)
    icon = bed.expect("its menu bar icon is there", lambda: menu_icon(machine), timeout=20)
    return icon


def choose(bed, icon, item):
    """Picks `item` from the menu bar icon's menu."""
    bed.machine.click(*icon)
    where, = bed.expect(f"the menu offers {item}", lambda: (found := bed.machine.find(item, label="menu"))[0] and found, timeout=20)
    bed.machine.click(*where)
    time.sleep(1)


def missing(bed, command):
    """Checks that the guest's login shell, as a pane starts it, finds no `command`."""
    found = bed.machine.ssh(f"zsh -l -i -c 'command -v {command}'", check=False).stdout.strip()
    bed.check(f"the guest's login shell finds no {command}", not found, found)
