"""A first message typed in the search box, whose Claude ends with it, comes back to the box: at once or when the box is next opened, each kept
one in turn, in the order their ends were read. The one whose pane dies in front is in the box then, ahead of those waiting. Not one a session
wrote, not one a turn has ended on wherever its transcript is, not after /exit or a close by the user, and not by a restart that fails unless the
message was really lost. The menu's Welcome to Varnick shows its card and leaves a waiting message for the next opening. A terminal whose shell
ends as it starts says so, unless the user typed in it. Claude is the stand-in of `claude-standin.sh`.

    uv run scripts/bed/scenario.py lost_prompt
"""

import re
import shlex
import time

from first_run import choose, launch
from smoke import sessions
from standin import install, kill_claude, turn

LINE = "exited before answering"
# A claude that has stopped working: it says it was started, and fails six seconds on.
DIES_LATE = "#!/bin/sh\necho x >> ~/restarted\nsleep 6\nexit 1\n"
# Only a plain terminal's shell gives up: a Claude pane's is given its command line.
SHELL_GIVES_UP = "[[ -z $ZSH_EXECUTION_STRING ]] && exit 1"


def start(bed, prompt):
    """A Claude tab started with `prompt` from the box, which is open. Returns its zmx session's name."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.type(prompt)
    time.sleep(1)
    machine.key("enter")
    name, = bed.expect(f"a Claude pane starts on \"{prompt}\"", lambda: set(sessions(machine)) - before, timeout=45)
    return name


def gone(bed, name, timeout=45):
    bed.expect("its Claude has ended", lambda: name not in sessions(bed.machine), timeout=timeout)
    time.sleep(3)


def box(bed):
    bed.machine.key("alt-n")
    time.sleep(2)


def on_screen(machine, *words):
    return all(machine.find(*words, label="screen"))


def field(machine):
    """The message in the box's field, "" if none: the highest line on the screen with one of this scenario's messages on it."""
    lines = [(y, text) for text, _, y in machine.read(machine.shot("field")) if re.search(r"lost \d", text)]
    return min(lines)[1] if lines else ""


def waits(bed, name, word):
    bed.expect(f"its turn is {word}", lambda: turn(bed.machine, name) == word, timeout=30)


def kill(bed, name):
    kill_claude(bed.machine, name)
    gone(bed, name)
    # The app's reading of the exit can trail the session on a loaded Mac, and "nothing came back" must not be said before it.
    time.sleep(3)


def nothing_kept(bed, what):
    bed.check(f"{what}: no box comes up with it", not bed.machine.find(LINE, label="screen")[0])
    box(bed)
    bed.check(f"{what}: the box has nothing", not bed.machine.find(LINE, label="screen")[0])
    bed.machine.key("esc")
    time.sleep(1)


def restart_fails(bed, name, asks=False):
    """The pane in front restarted onto a claude that fails six seconds on. `asks`: it is working, so a second press is needed."""
    machine = bed.machine
    machine.ssh("cp ~/.local/bin/claude ~/claude.kept && rm -f ~/restarted && cat > ~/.local/bin/claude", input=DIES_LATE)
    for _ in range(2 if asks else 1):
        machine.key("alt-meta-r")
        time.sleep(1)
    bed.expect("the pane restarts", lambda: machine.ssh("cat ~/restarted", check=False).stdout.strip(), timeout=30)
    bed.expect("the box says the restart failed", lambda: on_screen(machine, "got going"), timeout=45)
    machine.ssh("cp ~/claude.kept ~/.local/bin/claude")


def failed_restart(bed):
    machine = bed.machine
    box(bed)
    name = start(bed, "say hello")
    waits(bed, name, "waiting")
    time.sleep(2)
    restart_fails(bed, name)
    # The placeholder of an empty field has "commands" in it. The session's title is under Recent either way.
    bed.check("an answered message is not offered again: the field is empty", machine.find("commands")[0])
    machine.key("esc")
    time.sleep(1)
    box(bed)
    name = start(bed, "lost 600")
    time.sleep(5)
    restart_fails(bed, name, asks=True)
    shown = field(machine)
    bed.check("one the restart lost is back", "lost 600" in shown, shown)
    machine.key("esc")
    time.sleep(1)


def front_gets_its_own(bed):
    """Three from the box end, the one in front last: the box has that one's message under the line, and the others wait their turns."""
    machine = bed.machine
    names = []
    for prompt in ("lost 60", "lost 61", "lost 120"):
        box(bed)
        names.append(start(bed, prompt))
    for name in names:
        gone(bed, name, timeout=180)
    bed.expect("the box comes up saying why", lambda: on_screen(machine, LINE), timeout=15)
    shown = field(machine)
    bed.check("with the message of the pane that was in front", "lost 120" in shown, shown)
    for prompt in ("lost 60", "lost 61"):
        machine.key("esc")
        time.sleep(1)
        box(bed)
        bed.expect(f"the box has \"{prompt}\" at the next opening", lambda: on_screen(machine, prompt, LINE), timeout=10)
    machine.key("esc")
    time.sleep(1)
    nothing_kept(bed, "after all three")


def another_sessions_prompt(bed):
    """A session opens a Claude pane with a prompt of its own; the user clicks the pane, and its Claude ends with it."""
    machine = bed.machine
    box(bed)
    opener = start(bed, 'tool 4 pane_open {"kind":"claude","prompt":"lost 25"}')
    before = set(sessions(machine))
    name, = bed.expect("the session opens a Claude pane beside itself", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(5)
    machine.click(1080, 450)
    gone(bed, name)
    bed.check("the other session stays", opener in sessions(machine))
    nothing_kept(bed, "another session's prompt, its pane clicked")


def two_at_once(bed):
    machine = bed.machine
    box(bed)
    first = start(bed, "lost 30")
    box(bed)
    second = start(bed, "lost 31")
    machine.key("alt-shift-t")
    gone(bed, first, timeout=90)
    gone(bed, second, timeout=90)
    for prompt in ("lost 30", "lost 31"):
        box(bed)
        bed.expect(f"the box has \"{prompt}\" at this opening", lambda: on_screen(machine, prompt, LINE), timeout=10)
        machine.key("esc")
        time.sleep(1)
    nothing_kept(bed, "after both")


def answered(bed):
    """A turn has ended on the first message, or claude's transcript of it is somewhere else: a later death returns nothing."""
    machine = bed.machine
    box(bed)
    name = start(bed, "forget hello")
    waits(bed, name, "waiting")
    machine.type("busy\n")
    waits(bed, name, "working")
    kill(bed, name)
    nothing_kept(bed, "answered, with no transcript, and killed in a later turn")
    box(bed)
    name = start(bed, "away busy")
    waits(bed, name, "working")
    time.sleep(3)
    kill(bed, name)
    nothing_kept(bed, "a transcript outside ~/.claude, killed in its first turn")


def shell_gives_up(bed):
    """A terminal whose shell ends as it starts, while another pane's message waits: its box has nothing of that one's."""
    machine = bed.machine
    box(bed)
    name = start(bed, "lost 15")
    machine.key("alt-shift-t")
    gone(bed, name, timeout=90)
    machine.ssh(f"echo {shlex.quote(SHELL_GIVES_UP)} >> ~/.zshrc")
    machine.key("alt-shift-t")
    bed.expect("a new terminal's shell ending at once is said", lambda: on_screen(machine, "ended as it started"), timeout=30)
    shown = field(machine)
    bed.check("with nothing of another pane's under that line", not shown, shown)
    machine.key("esc")
    time.sleep(1)
    box(bed)
    bed.expect("which waits for the next opening", lambda: on_screen(machine, "lost 15", LINE), timeout=10)
    machine.key("esc")
    time.sleep(1)


def run(bed):
    machine = bed.machine
    install(machine)
    icon = launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)

    failed_restart(bed)
    box(bed)

    # ---- ends after its first seconds, in front
    name = start(bed, "lost 8")
    gone(bed, name)
    bed.expect("the box comes back with the message and why", lambda: on_screen(machine, "lost 8", LINE), timeout=15)
    machine.key("esc")
    time.sleep(1)
    machine.key("alt-shift-b")
    time.sleep(3)
    bed.check("and no card says it ended while working", not machine.find("while working", label="board")[0])
    machine.key("esc")
    time.sleep(1)

    # ---- ends while another tab is in front
    box(bed)
    name = start(bed, "lost 12")
    machine.key("alt-shift-t")
    gone(bed, name)
    bed.check("nothing comes up over the tab in front", not on_screen(machine, LINE))
    choose(bed, icon, "Welcome to Varnick")
    bed.expect("the menu brings the welcome card", lambda: machine.find("Open a Claude pane")[0], timeout=15)
    bed.check("with nothing in the field", not field(machine))
    machine.key("esc")
    time.sleep(1)
    box(bed)
    bed.expect("the box has the message the next time it opens", lambda: on_screen(machine, "lost 12", LINE), timeout=10)
    machine.key("esc")
    time.sleep(1)
    box(bed)
    bed.check("and only that time", not machine.find(LINE, label="screen")[0])

    # ---- the person's own /exit
    name = start(bed, "sit")
    time.sleep(6)
    machine.type("/exit\n")
    gone(bed, name)
    bed.check("/exit brings nothing back", not on_screen(machine, LINE))
    box(bed)
    bed.check("nor later", not machine.find(LINE, label="screen")[0])

    # ---- the person's own close
    name = start(bed, "sit")
    time.sleep(6)
    machine.key("alt-w")
    gone(bed, name)
    bed.check("closing the pane brings nothing back", not on_screen(machine, LINE))
    box(bed)
    bed.check("nor later", not machine.find(LINE, label="screen")[0])
    machine.key("esc")
    time.sleep(1)

    front_gets_its_own(bed)
    another_sessions_prompt(bed)
    two_at_once(bed)
    answered(bed)

    # ---- the person's own `exit` in a terminal that has just opened
    machine.key("alt-shift-t")
    time.sleep(1)
    machine.type("exit\n")
    time.sleep(4)
    bed.check("`exit` typed in a new terminal is not said to be the shell failing", not on_screen(machine, "ended as it started"))
    machine.key("esc")
    time.sleep(1)

    shell_gives_up(bed)
