"""The cards a pane shows in place of its terminal, read in the light appearance and the dark one: an app pane with no Bun, a paired Mac's host that
isn't reachable, a pane that stays on its host, and a session another Mac controls. Every line must be 4.5:1 or more against its ground, measured from
the screenshot's pixels, and the app pane must say what to install.

    uv run scripts/bed/scenario.py dark_panes

The other Mac is made up, since the bed has none: two panes of a saved tab name a host that isn't paired, and a terminal's zmx session is labelled as
another Mac's before its client is ended.
"""

import base64
import json
import re
import time
from collections import Counter

from bed import GUEST_APP, GUEST_ZMX, ocr_tool, run as host
from first_run import launch, missing
from smoke import app_pids, sessions

LEAST = 4.5
NOWHERE = "33333333-3333-4333-8333-333333333333"
STATE = "~/Library/Application\\ Support/Varnick/sessions.json"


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


def saved_tab():
    """A tab of two panes on a host this Mac isn't paired with: a Claude session and the Transcript."""
    def pane(identifier, title, **extra):
        return {"leaf": {"_0": {"id": identifier, "directory": "/Users/admin", "prompt": "", "title": title, "host": NOWHERE,
                                "startedAt": "2026-01-01T00:00:00Z", "lastUsed": "2026-01-01T00:00:00Z", **extra}}}

    first, second = "22222222-2222-4222-8222-222222222222", "44444444-4444-4444-8444-444444444444"
    split = {"axis": "sideBySide", "fraction": 0.5, "first": pane(first, "Away session"), "second": pane(second, "Transcript", liveTranscript=True)}
    return {"tabs": [{"id": "11111111-1111-4111-8111-111111111111", "focused": first, "layout": {"split": split}}]}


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


def relaunch(bed, appearance):
    machine = bed.machine
    machine.ssh("pkill -x Varnick; sleep 2", check=False)
    if appearance == "dark":
        go_dark(bed)
    state = base64.b64encode(json.dumps(saved_tab()).encode()).decode()
    machine.ssh(f"echo {state} | base64 -d > {STATE} && open {GUEST_APP}")
    bed.expect(f"{appearance}: Varnick is back", lambda: app_pids(machine), timeout=60)


def appearance_is(bed, appearance):
    """The tab strip's ground, which follows the appearance."""
    from PIL import Image

    pixels = list(Image.open(bed.machine.shot("strip")).convert("L").crop((400, 40, 1000, 60)).getdata())
    level = Counter(pixels).most_common(1)[0][0]
    bed.check(f"{appearance}: the window is in the {appearance} appearance", level < 100 if appearance == "dark" else level > 150, f"strip at {level}")


def turn_scratch_on(bed):
    machine = bed.machine
    tile, = machine.find("Try Scratch")
    machine.click(*tile)

    def title():
        if not machine.find("Apps need Bun", label="apps")[0]:
            return None
        return next(((x, y) for text, x, y in machine.read(machine.shot("apps")) if text.strip() == "Scratch"), None)

    _, y = bed.expect("Try Scratch opens Settings at Scratch's switch", title, timeout=30)
    machine.click(1040, y)
    time.sleep(2)
    machine.key("esc")


def run(bed):
    machine, problems = bed.machine, []
    missing(bed, "bun")
    launch(bed)
    turn_scratch_on(bed)

    for appearance in ("light", "dark"):
        relaunch(bed, appearance)
        bed.expect(f"{appearance}: the saved tab is back", lambda: machine.find("Transcript stays on")[0], timeout=60)
        appearance_is(bed, appearance)
        measure(bed, problems, f"{appearance}, host not reachable", ["isn't reachable", "isn't paired", "Nothing was ended", "Retry"])
        measure(bed, problems, f"{appearance}, stays on its host", ["Transcript stays on", "never leaves that Mac"])

        before = set(sessions(machine))
        machine.key("alt-shift-t")
        new = bed.expect(f"{appearance}: a terminal opens", lambda: set(sessions(machine)) - before, timeout=45)
        terminal = next(iter(new))
        bed.expect(f"{appearance}: its prompt is on screen", lambda: machine.find("admin@")[0], timeout=30)
        machine.key("alt-shift-e")
        scratch, = bed.expect(f"{appearance}: the split picker offers Scratch", lambda: (f := machine.find("Scratch"))[0] and machine.find("Split side by side")[0] and f,
                              timeout=20)
        machine.click(*scratch)
        # Not by its name: the pane can be named after the browser's error page ("Error exited") by the time the server is gone.
        bed.expect(f"{appearance}: Scratch exits", lambda: machine.find("exited. Reload")[0], timeout=60)
        measure(bed, problems, f"{appearance}, app with no Bun", ["exited. Reload", "command not found: bun", "Bun wasn't found", "Install it from bun.sh"], timeout=5)

        machine.ssh(f"{GUEST_ZMX} set {terminal} varnick-control=55555555-5555-4555-8555-555555555555")
        machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{terminal}'", check=False)
        bed.expect(f"{appearance}: the terminal shows another Mac in control", lambda: machine.find("Last controlled on")[0], timeout=30)
        measure(bed, problems, f"{appearance}, controlled elsewhere", ["Last controlled on", "The session runs", "Take over"])

    bed.check("every card reads at 4.5:1 or more in both appearances, and says to install Bun", not problems, "; ".join(problems))
