"""A `claude` that ends at once, and keys that reach the search box as it comes back. With no Claude Code and a login shell slow to say so, "wasn't found"
still comes after a letter typed and taken back, never over a newer refusal or in a box opened later. With a `claude` that just exits, the line about it
stays through a letter and goes once the field is emptied.

    uv run scripts/bed/scenario.py quick_exit
"""

import shlex
import time

from first_run import close_all, launch, missing, welcome_step

# Late with the answer to Varnick's own question and on time for a Claude pane, so keys can arrive between the pane's end and the answer. Under the
# 5 s after which Varnick gives the shell up.
SLOW_ANSWER = "[[ -n $ZSH_EXECUTION_STRING && $ZSH_EXECUTION_STRING != *'exec claude'* ]] && sleep 4.5"
# Seconds by which that late answer is in.
ANSWERED = 7


def shows(machine, shot, wanted):
    """`wanted` is on the saved screen `shot`, spaces and case ignored, as `find` reads the screen now."""
    squeeze = lambda text: "".join(text.split()).lower()
    return any(squeeze(wanted) in squeeze(line) for line, _, _ in machine.read(shot))


def box_is_back(bed):
    """The box over the pane that just ended, with the first line: the shell has not answered yet."""
    bed.expect("the box comes back saying claude exited, before the shell has answered", lambda: bed.machine.find("exited immediately")[0], timeout=15)


def run(bed):
    machine = bed.machine
    missing(bed, "claude")
    icon = launch(bed)
    machine.ssh(f"echo {shlex.quote(SLOW_ANSWER)} >> ~/.zshrc")

    card, = machine.find("Open a Claude pane")
    machine.click(*card)
    box_is_back(bed)
    # Both screens are taken in the few seconds before the answer, and read after it: reading one takes a good part of that.
    machine.type("x")
    time.sleep(0.3)
    typed = machine.shot("typed")
    machine.key("bsp")
    time.sleep(0.3)
    emptied = machine.shot("emptied")
    # The empty field's placeholder has "commands" in it, so without it the letter is in the field. A backspace sent with its letter can reach the box as no
    # change and empty nothing, so the letter is seen first.
    bed.check("the typed letter reaches the field", not shows(machine, typed, "commands"), f"the placeholder is still there on {typed.name}")
    # The first line gone and the second not yet there: the answer is still out, or what follows proves nothing.
    late = shows(machine, emptied, "wasn't found")
    bed.check("the field emptied, the first line goes before the answer",
              shows(machine, emptied, "commands") and not shows(machine, emptied, "exited immediately") and not late,
              f"the answer was in before {emptied.name} was taken: run it again" if late else f"see {emptied.name}")
    bed.expect("a letter typed and taken back before the answer still gets \"wasn't found\"", lambda: machine.find("Claude Code wasn't found")[0], timeout=20)

    close_all(machine)
    welcome_step(bed, icon, "Open a Claude pane")
    box_is_back(bed)
    machine.type("^nosuch hi\n")
    bed.expect("a newer refusal shows", lambda: machine.find("No paired peer answers")[0], timeout=20)
    time.sleep(ANSWERED)
    bed.check("the late answer leaves the newer refusal", machine.find("No paired peer answers")[0] and not machine.find("Claude Code wasn't found")[0])
    machine.key("alt-a")
    machine.key("bsp")

    close_all(machine)
    welcome_step(bed, icon, "Open a Claude pane")
    box_is_back(bed)
    machine.key("esc")
    time.sleep(1)
    machine.key("alt-n")
    bed.expect("the box is open again", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    time.sleep(ANSWERED)
    bed.check("the late answer doesn't come to a box opened later", not machine.find("Claude Code wasn't found")[0])

    close_all(machine)
    machine.ssh("mkdir -p ~/bed-bin && printf '#!/bin/sh\\nexit 1\\n' > ~/bed-bin/claude && chmod +x ~/bed-bin/claude && "
                "echo 'export PATH=$HOME/bed-bin:$PATH' >> ~/.zshrc")
    welcome_step(bed, icon, "Open a Claude pane")
    box_is_back(bed)
    machine.type("x")
    # The empty field's placeholder ("commands" is a word of it) tells the typed screen from the one before the key arrived.
    bed.expect("a typed letter keeps how the run ended", lambda: (f := machine.find("exited immediately", "commands"))[0] and not f[1], timeout=20)
    machine.key("bsp")
    bed.expect("emptying the field takes it away", lambda: (f := machine.find("commands", "exited immediately"))[0] and not f[1], timeout=20)
