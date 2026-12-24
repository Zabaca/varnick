"""What the scenarios with Claude panes share: the stand-in of `claude-standin.sh` put in the machine, and a Claude tab opened on it."""

import time
from pathlib import Path

from smoke import sessions

STANDIN = Path(__file__).with_name("claude-standin.sh")
PANES = "/Users/admin/Library/Application Support/Varnick/panes"


def install(machine):
    """Before the first launch: the pane's login shell then finds the stand-in as `claude`."""
    machine.ssh("mkdir -p ~/.local/bin && cat > ~/.local/bin/claude && chmod +x ~/.local/bin/claude && echo 'export PATH=$HOME/.local/bin:$PATH' >> ~/.zshrc",
                input=STANDIN.read_text())


def turn(machine, name):
    """The turn file of the pane whose zmx session is `name`."""
    return machine.ssh(f"cat '{PANES}/{name.removeprefix('varnick-')}/.varnick-turn'", check=False).stdout.strip()


def open_claude(bed, prompt, expected, key=True):
    """A Claude tab started with `prompt`, once its turn file says `expected`. Returns its zmx session's name. `key` False: the box is open already."""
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


def kill_claude(machine, name):
    """SIGKILL to the stand-in of the pane whose zmx session is `name`, so no hook runs. Killing the zmx session instead hangs up its terminal,
    which the stand-in can read as ctrl-d."""
    pid = machine.ssh(f"grep -i ' {name.removeprefix('varnick-')} ' ~/standin/starts.log | tail -1 | awk '{{print $NF}}'").stdout.strip()
    machine.ssh(f"kill -9 {pid}")


def starts(machine):
    """The stand-in's log, one line per start: (pane, "startup" or "resume", conversation)."""
    lines = machine.ssh("cat ~/standin/starts.log", check=False).stdout.splitlines()
    return [tuple(line.split()[1:4]) for line in lines]
