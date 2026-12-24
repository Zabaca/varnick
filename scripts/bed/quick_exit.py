"""A `claude` that ends at once, and keys that reach the search box as it comes back. With no Claude Code and a login shell slow to say so, "wasn't found"
still comes after a letter typed and taken back, never over a newer refusal or in a box opened later. With a `claude` that just exits, the line about it
stays through a letter and goes once the field is emptied. A `claude` that never gets going says so however late it ends, as on a slow or stalled Mac;
one that was up (its `SessionStart` hook, or with no hooks its transcript) and ends later than that brings nothing back.

    uv run scripts/bed/scenario.py quick_exit
"""

import shlex
import time

from first_run import close_all, launch, missing, welcome_step
from bed import GUEST_ZMX, wait_for
from smoke import app_pids, sessions
from standin import install

# Late with the answer to Varnick's own question and on time for a Claude pane, so keys can arrive between the pane's end and the answer. Under the
# 5 s after which Varnick gives the shell up.
SLOW_ANSWER = "[[ -n $ZSH_EXECUTION_STRING && $ZSH_EXECUTION_STRING != *'exec claude'* ]] && sleep 4.5"
# Seconds by which that late answer is in.
ANSWERED = 7
# Later than the seconds in which an end counts as quick.
SLOW_DEATH = 6
# A claude whose hooks don't run: it keeps its conversation where Claude Code does and says nothing to Varnick.
UNHOOKED = r"""#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = --session-id ] && id=$2; shift; done
folder=$HOME/.claude/projects/$(pwd | sed 's/[^a-zA-Z0-9]/-/g')
mkdir -p "$folder" && echo '{}' > "$folder/$id.jsonl"
sleep %d
exit 1
""" % SLOW_DEATH


def shows(machine, shot, wanted):
    """`wanted` is on the saved screen `shot`, spaces and case ignored, as `find` reads the screen now."""
    squeeze = lambda text: "".join(text.split()).lower()
    return any(squeeze(wanted) in squeeze(line) for line, _, _ in machine.read(shot))


def box_is_back(bed):
    """The box over the pane that just ended, with the first line: the shell has not answered yet."""
    bed.expect("the box comes back saying claude exited, before the shell has answered", lambda: bed.machine.find("before it got going")[0], timeout=15)


def open_slow_pane(bed, icon):
    """The welcome's Claude pane, once it runs and then has ended."""
    machine = bed.machine
    before = set(sessions(machine))
    welcome_step(bed, icon, "Open a Claude pane")
    name, = bed.expect("a Claude pane starts", lambda: set(sessions(machine)) - before, timeout=45)
    bed.expect("and ends", lambda: name not in sessions(machine), timeout=45)
    time.sleep(3)


def typed_and_taken_back(bed):
    """A letter typed and taken back before the shell has answered: whether the line went with the empty field and the answer came all the same, what
    was on screen if not, and whether the shell's answer came first, so that nothing was tried."""
    machine = bed.machine
    machine.type("x")
    # A pause in the app holds a key back without losing it, so the letter is waited for. The backspace goes only once it is there, since one sent
    # with its letter can reach the box as no change and empty nothing.
    bed.expect("the typed letter reaches the field",
               lambda: (f := machine.find("Ask Claude Code", "commands", label="typed"))[0] and not f[1], timeout=10)
    machine.key("bsp")
    # The empty field's placeholder has "commands" in it. The lines are judged on the screen that first shows it: a later one may have the answer.
    _, first, late = bed.expect("the field empties again",
                                lambda: (f := machine.find("commands", "before it got going", "wasn't found", label="emptied"))[0] and f, timeout=10)
    # The first line gone and the second not yet there: the answer is still out, or what follows proves nothing.
    if late:
        return False, "the answer was in before the field was seen empty", True
    if first:
        return False, "the first line stayed with the field empty", False
    try:
        wait_for("answer", lambda: machine.find("Claude Code wasn't found")[0], 20)
    except Exception:
        return False, "the answer never came to the emptied box", False
    return True, "", False


def killed_after_a_restart(bed, icon):
    """A used session killed the moment a restarted Varnick attaches to it: seconds old to this run of the app, not to the person."""
    machine = bed.machine
    close_all(machine)
    before = set(sessions(machine))
    welcome_step(bed, icon, "Open a Claude pane")
    name, = bed.expect("a Claude pane starts", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(SLOW_DEATH)
    machine.ssh("pkill -x Varnick")
    time.sleep(3)
    pid = machine.ssh(f"grep -i ' {name.removeprefix('varnick-')} ' ~/standin/starts.log | tail -1 | awk '{{print $NF}}'").stdout.strip()
    # Watched from inside the machine, so that the kill comes half a second after the attach.
    machine.ssh(f"rm -f ~/killed; nohup sh -c 'until {GUEST_ZMX} list | grep {name} | grep -q clients=1; do sleep 0.1; done; "
                f"sleep 0.5; kill -9 {pid} && touch ~/killed' > /dev/null 2>&1 &")
    machine.ssh("open /Applications/Varnick.app")
    bed.expect("Varnick is up again", lambda: app_pids(machine), timeout=60)
    time.sleep(5)
    if machine.ssh("test -e ~/killed", check=False).returncode:
        machine.key("ctrl-space")
    bed.expect("its claude is killed as the pane attaches", lambda: machine.ssh("test -e ~/killed", check=False).returncode == 0, timeout=45)
    bed.expect("and the session ends", lambda: name not in sessions(machine), timeout=45)
    time.sleep(3)
    bed.check("a used session that ends right after a Varnick restart brings nothing back", not machine.find("before it got going")[0])


def taken_over_and_refused(bed, icon):
    """The same question, answered "no" after Take over: another Mac had the session when Varnick came back, so the pane showed the card first."""
    machine = bed.machine
    close_all(machine)
    before = set(sessions(machine))
    welcome_step(bed, icon, "Open a Claude pane")
    name, = bed.expect("a claude that asks first, again", lambda: set(sessions(machine)) - before, timeout=45)
    bed.expect("is asking", lambda: machine.find("trust this folder")[0], timeout=30)
    machine.ssh("pkill -x Varnick")
    time.sleep(3)
    machine.ssh(f"{GUEST_ZMX} set {name} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh("open /Applications/Varnick.app")
    bed.expect("Varnick is up again", lambda: app_pids(machine), timeout=60)
    time.sleep(5)
    if not machine.find("Take over")[0]:
        machine.key("ctrl-space")
    at, = bed.expect("its pane shows the card", lambda: (found := machine.find("Take over"))[0] and found, timeout=30)
    machine.click(*at)
    # The card's frozen screen shows the question too, and drops the keys: the card has to be gone and a client attached.
    bed.expect("Take over brings the pane back", lambda: not machine.find("Take over")[0] and machine.ssh(
        f"{GUEST_ZMX} list | grep {name} | grep -q clients=1", check=False).returncode == 0, timeout=30)
    time.sleep(2)
    machine.type("n\n")
    bed.expect("and it ends", lambda: name not in sessions(machine), timeout=45)
    time.sleep(3)
    bed.check("taken over from its card, it is not called a failed resume either", machine.find("got going")[0] and not machine.find("resume")[0])


def run(bed):
    machine = bed.machine
    missing(bed, "claude")
    icon = launch(bed)
    machine.ssh(f"echo {shlex.quote(SLOW_ANSWER)} >> ~/.zshrc")

    card, = machine.find("Open a Claude pane")
    machine.click(*card)
    box_is_back(bed)
    # The shell's answer can overtake the keys on a slow Mac, and then nothing was tried: that go, and no other, is made again.
    for attempt in range(3):
        if attempt:
            close_all(machine)
            welcome_step(bed, icon, "Open a Claude pane")
            box_is_back(bed)
        ok, detail, answered_first = typed_and_taken_back(bed)
        if ok or not answered_first:
            break
        print(f"retry: the shell's answer came first on go {attempt + 1} of 3 ({detail})", flush=True)
    bed.check("a letter typed and taken back before the answer still gets \"wasn't found\"", ok, detail)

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
    bed.expect("a typed letter keeps how the run ended", lambda: (f := machine.find("before it got going", "commands"))[0] and not f[1], timeout=20)
    machine.key("bsp")
    bed.expect("emptying the field takes it away", lambda: (f := machine.find("commands", "before it got going"))[0] and not f[1], timeout=20)

    # ---- never got going, and seen to have ended long after it started
    close_all(machine)
    machine.ssh(f"printf '#!/bin/sh\\nsleep {SLOW_DEATH}\\nexit 1\\n' > ~/bed-bin/claude")
    open_slow_pane(bed, icon)
    bed.check("a claude that never got going says so, however late", machine.find("before it got going")[0])

    # ---- no hooks, but it was up and kept its conversation
    close_all(machine)
    machine.ssh("cat > ~/bed-bin/claude", input=UNHOOKED)
    open_slow_pane(bed, icon)
    bed.check("one with no hooks that kept a conversation brings nothing back", not machine.find("before it got going")[0])

    # ---- hooks switched off, and quit with nothing sent: no hook and no transcript to show that it was up
    close_all(machine)
    machine.ssh("mkdir -p ~/.claude && echo '{\"disableAllHooks\": true}' > ~/.claude/settings.json && "
                "printf '#!/bin/sh\\nsleep 9\\nexit 0\\n' > ~/bed-bin/claude")
    open_slow_pane(bed, icon)
    bed.check("with hooks off, one quit after its first seconds brings nothing back", not machine.find("got going")[0])
    machine.ssh("rm ~/.claude/settings.json")

    # ---- started, used, and quit
    close_all(machine)
    install(machine)
    before = set(sessions(machine))
    welcome_step(bed, icon, "Open a Claude pane")
    name, = bed.expect("a Claude pane starts on a claude that reports its start", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(SLOW_DEATH)
    machine.type("die\n")
    bed.expect("and ends", lambda: name not in sessions(machine), timeout=45)
    time.sleep(3)
    bed.check("a session that was used and then ended brings nothing back", not machine.find("before it got going")[0])

    killed_after_a_restart(bed, icon)

    # ---- Varnick restarted while claude still asks something before its start, then "no": the pane it comes back to resumed nothing
    close_all(machine)
    machine.ssh("cat > ~/.local/bin/claude", input="#!/bin/sh\necho 'do you trust this folder'\nread answer\nexit 1\n")
    before = set(sessions(machine))
    welcome_step(bed, icon, "Open a Claude pane")
    name, = bed.expect("a claude that asks first", lambda: set(sessions(machine)) - before, timeout=45)
    bed.expect("is asking", lambda: machine.find("trust this folder")[0], timeout=30)
    machine.ssh("pkill -x Varnick")
    time.sleep(3)
    machine.ssh("open /Applications/Varnick.app")
    bed.expect("Varnick is up again", lambda: app_pids(machine), timeout=60)
    time.sleep(5)
    if not machine.find("trust this folder")[0]:
        machine.key("ctrl-space")
    bed.expect("the question is back", lambda: machine.find("trust this folder")[0], timeout=30)
    machine.type("n\n")
    bed.expect("and it ends", lambda: name not in sessions(machine), timeout=45)
    time.sleep(3)
    bed.check("which is not called a failed resume", machine.find("got going")[0] and not machine.find("resume")[0])

    taken_over_and_refused(bed, icon)
