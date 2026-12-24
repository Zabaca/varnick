"""A paste of 400 KB arrives in a terminal pane whole, byte for byte.

    uv run scripts/bed/scenario.py big_paste
"""

import hashlib
import time

from first_run import launch
from smoke import sessions

# Lines, not one long one: the terminal's line discipline holds no more than 1024 bytes of a line.
TEXT = "".join(f"line {n:05d} of a long paste, with enough words on it to fill most of the eighty\n" for n in range(5000))


def run(bed):
    machine = bed.machine
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    machine.key("alt-shift-t")
    bed.expect("a terminal tab opens", lambda: sessions(machine), timeout=45)
    time.sleep(3)
    machine.type("cat > /tmp/pasted\n")
    bed.expect("cat waits for it", lambda: machine.ssh("pgrep -x cat", check=False).stdout.strip(), timeout=30)
    machine.ssh("pbcopy", input=TEXT)
    machine.key("alt-v")

    def size():
        return machine.ssh("wc -c < /tmp/pasted", check=False).stdout.strip()

    bed.expect(f"all {len(TEXT)} bytes arrive", lambda: size() == str(len(TEXT)), timeout=120)
    time.sleep(2)
    machine.key("ctrl-d")
    got = machine.ssh("shasum < /tmp/pasted").stdout.split()[0]
    bed.check("byte for byte", got == hashlib.sha1(TEXT.encode()).hexdigest(), f"{size()} bytes")
