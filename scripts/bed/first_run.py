"""What the first-run scenarios share: a fresh Mac's first launch, the menu bar icon's menu, the dark appearance, and a line's contrast from the pixels."""

import re
import time
from collections import Counter

from bed import GUEST_APP, ocr_tool, run as host

# The least contrast a line of text may have against its ground (WCAG's for text of this size).
LEAST = 4.5
# Control Centre's icon, one of the system's own, on the bed's 1440 by 900 screen.
CONTROL_CENTRE = (1261, 14)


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
    """Picks `item` from the menu bar icon's menu. One click opens it: a menu that needs a second is a fault to see, not to hide."""
    bed.machine.click(*icon)
    where, = bed.expect(f"the menu offers {item}", lambda: (found := bed.machine.find(item, label="menu"))[0] and found, timeout=20)
    bed.machine.click(*where)
    time.sleep(1)


def missing(bed, command):
    """Checks that the guest's login shell, as a pane starts it, finds no `command`."""
    found = bed.machine.ssh(f"zsh -l -i -c 'command -v {command}'", check=False).stdout.strip()
    bed.check(f"the guest's login shell finds no {command}", not found, found)


def squeeze(text):
    return re.sub(r"\s+", "", text).lower()


def luminance(pixel):
    def channel(value):
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    red, green, blue = pixel
    return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)


def contrast(image, box):
    """The ratio of a line's ink to its ground: the ground is the box's commonest colour, the ink the colour a fiftieth of the box is at least as far from it as."""
    pixels = list(image.crop(box).getdata())
    ground = Counter(pixels).most_common(1)[0][0]
    ink = sorted(pixels, key=lambda pixel: abs(luminance(pixel) - luminance(ground)))[int(len(pixels) * 0.98)]
    light, dark = sorted((luminance(ink), luminance(ground)), reverse=True)
    return (light + 0.05) / (dark + 0.05)


def measure(bed, problems, card, needles, timeout=20):
    """Each needle's line on one screenshot: its ratio into the report, and a problem when it isn't there or is under `LEAST`."""
    from PIL import Image

    machine, deadline = bed.machine, time.monotonic() + timeout
    while True:
        path = machine.shot(re.sub(r"\W+", "-", card))
        read = []
        for line in host([str(ocr_tool()), str(path)]).stdout.splitlines():
            box, text = line.split("\t", 1)
            read.append((tuple(map(int, box.split())), squeeze(text)))
        found = {needle: next((box for box, text in read if squeeze(needle) in text), None) for needle in needles}
        if all(found.values()) or time.monotonic() > deadline:
            break
        time.sleep(1)
    image = Image.open(path).convert("RGB")
    for needle, box in found.items():
        if not box:
            problems.append(f"{card}: no line reads {needle!r}")
            continue
        x, y, width, height = box
        ratio = round(contrast(image, (x, y, x + width, y + height)), 2)
        bed.numbers[f"{card}: {needle}"] = ratio
        print(f"      {ratio:5.2f}:1  {card}: {needle}", flush=True)
        if ratio < LEAST:
            problems.append(f"{card}: {needle!r} is {ratio}:1")


def go_dark(bed):
    """Switches the guest to the dark appearance in System Settings, as a person does: the default alone changes nothing until the next login."""
    machine = bed.machine
    machine.ssh('open "x-apple.systempreferences:com.apple.Appearance-Settings.extension"')

    def choice():
        return next(((x, y) for text, x, y in machine.read(machine.shot("appearance")) if text.strip() == "Dark"), None)

    x, y = bed.expect("System Settings offers Dark", choice, timeout=60)
    machine.click(x, y - 25)  # the picture over the word
    bed.expect("the Mac is dark", lambda: machine.ssh("defaults read -g AppleInterfaceStyle", check=False).stdout.strip() == "Dark", timeout=20)
    machine.ssh('pkill -x "System Settings"', check=False)
    bed.expect("System Settings is gone", lambda: machine.ssh('pgrep -x "System Settings"', check=False).returncode != 0, timeout=20)
    menu_bar_takes_clicks(bed)


def menu_bar_takes_clicks(bed):
    """For a moment after the appearance changes macOS takes no click on the menu bar, on its own items either (seen in the bed: 0 of 3 on Control Centre,
    0 of 6 on Varnick's icon). Control Centre is clicked until it opens, so that Varnick's icon can be clicked once."""
    machine = bed.machine

    def opens():
        machine.click(*CONTROL_CENTRE)
        return machine.find("Bluetooth", label="control-centre")[0]

    bed.expect("the menu bar takes clicks again", opens, timeout=90)
    machine.key("esc")
    bed.expect("Control Centre is put away", lambda: not machine.find("Bluetooth", label="control-centre")[0], timeout=20)
