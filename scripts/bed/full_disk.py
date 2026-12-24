"""A full disk, and what a restart makes of the panes opened on it. Varnick's data folder is on a small volume of its own, filled while it
runs: the tabs then can't be saved, which each tab window says. A pane opened meanwhile keeps its zmx session and its process through a restart,
whether the space came back first or the disk is still full, and has a tab after it. A session that is older than the saved tabs and in none of
them is still ended at launch. The same for Claude panes (the stand-in of `claude-standin.sh`) that have written no transcript, as on a full
disk, one of them with a prompt longer than a zmx label takes; and for saved tabs that are there and can't be read.

    uv run scripts/bed/scenario.py full_disk
"""

import time
import uuid
from pathlib import Path

from bed import GUEST_APP, GUEST_ZMX, wait_for
from first_run import launch
from smoke import app_pids, sessions

SUPPORT = "/Users/admin/Library/Application Support/Varnick"
SAVED = f"'{SUPPORT}/sessions.json'"
FILLS = f"'{SUPPORT}'/fill*"
STANDIN = Path(__file__).with_name("claude-standin.sh")
# The stand-in's terminal title, left out here: until Claude Code sets one, the title Varnick saves is the whole prompt.
TITLE_LINE = 'print -n "\\e]0;✳ ${text[1,40]}\\a"'
# Past what one zmx label holds once encoded, and past what `zmx get` gives back of a line of them.
LONG_PROMPT = "count these words " + "word " * 560 + "LONGEND"


def fill(machine):
    """Every byte of the volume: in megabytes, then in what is left, down to single ones."""
    machine.ssh("; ".join(f"dd if=/dev/zero of='{SUPPORT}/fill{size}' bs={size} 2>/dev/null" for size in ("1m", "1k", "1")), check=False, timeout=300)


def free(machine):
    machine.ssh(f"chflags nouchg {SAVED}; rm -f {FILLS}")


def saved_tabs(machine):
    return int(machine.ssh(f"jq '.tabs | length' {SAVED}").stdout.strip() or 0)


def saved(machine, name):
    """Whether an open tab in the saved tabs holds the pane of the zmx session `name`."""
    return machine.ssh(f"jq -c .tabs {SAVED} | grep -qi {name.removeprefix('varnick-')}", check=False).returncode == 0


def running(machine, seconds):
    return machine.ssh(f"pgrep -f '^sleep {seconds}$'", check=False).stdout.split()


def warned(machine):
    return machine.find("being saved", label="warning")[0]


def untitled(standin):
    assert TITLE_LINE in standin, "the stand-in no longer sets its title as this scenario expects"
    return standin.replace(TITLE_LINE, ":")


def open_claude(bed, prompt, paste=False):
    """A new Claude tab started with `prompt`, its transcript then removed (on a full disk Claude Code writes none). Returns the name of its
    zmx session and the pid of what runs in it."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.key("alt-n")
    time.sleep(2)
    if paste:
        machine.ssh("pbcopy", input=prompt)
        machine.key("alt-v")
        time.sleep(2)
    else:
        machine.type(prompt)
    machine.key("enter")
    name, = bed.expect(f"a Claude pane starts ({len(prompt)} characters of prompt)", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(8)
    pid = sessions(machine)[name]["pid"]
    machine.ssh("rm -rf ~/.claude/projects")
    return name, pid


def still_run(bed, claudes, when):
    now = sessions(bed.machine)
    for label, (name, pid) in claudes.items():
        bed.check(f"{when}: the Claude pane with {label} runs on", name in now and now[name]["pid"] == pid,
                  f"{pid} -> {now.get(name, {}).get('pid')}")


def restart(bed, unwritable=False, unreadable=False):
    """As a crash or an update leaves it: the app's process ends, its zmx sessions stay. `unwritable`: the saved tabs still can't be written
    when it starts again. Filling can't hold that: a launch gives bytes back (the database's log) before its first save, so the file is made
    immutable, which fails the same write."""
    machine = bed.machine
    old, = app_pids(machine)
    machine.ssh(f"kill {old}")
    wait_for("Varnick to end", lambda: not app_pids(machine), 30)
    if unwritable:
        machine.ssh(f"chflags uchg {SAVED}")
    if unreadable:
        machine.ssh(f"chmod 000 {SAVED}")
    machine.ssh(f"open {GUEST_APP}")
    bed.expect("Varnick starts again", lambda: (now := app_pids(machine)) and now != [old], timeout=60)
    time.sleep(6)   # the launch cleanup runs off the main thread


def open_terminal(bed, seconds):
    """A new terminal tab with a program of its own running in it. Returns its zmx session's name."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.key("alt-shift-t")
    name, = bed.expect(f"a terminal tab opens for sleep {seconds}", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(3)
    machine.type(f"sleep {seconds}\n")
    bed.expect(f"sleep {seconds} runs in it", lambda: running(machine, seconds), timeout=30)
    return name


def survives(bed, name, seconds, pid, when):
    machine = bed.machine
    bed.check(f"{when}: the session opened on the full disk is still there", name in sessions(machine))
    bed.check(f"{when}: its program is the same process", running(machine, seconds) == pid, f"{pid} -> {running(machine, seconds)}")


def run(bed):
    machine = bed.machine
    machine.ssh(f"hdiutil create -size 40m -fs HFS+ -volname vdata ~/data.dmg >/dev/null && mkdir -p '{SUPPORT}' && "
                f"hdiutil attach ~/data.dmg -nobrowse -mountpoint '{SUPPORT}' >/dev/null", timeout=180)
    machine.ssh("mkdir -p ~/.local/bin && cat > ~/.local/bin/claude && chmod +x ~/.local/bin/claude && echo 'export PATH=$HOME/.local/bin:$PATH' >> ~/.zshrc",
                input=untitled(STANDIN.read_text()))
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    machine.type("!transcript")
    time.sleep(1)
    machine.key("enter")
    bed.expect("a first tab opens from the search", lambda: machine.find("Transcript")[0], timeout=30)
    first = open_terminal(bed, 5000)
    bed.expect("with room on the disk, its tab is saved", lambda: saved(machine, first), timeout=20)
    bed.check("and nothing warns", not warned(machine))

    # ---- space back before the restart
    fill(machine)
    second = open_terminal(bed, 5001)
    bed.expect("the tab window says the tabs aren't being saved", lambda: warned(machine), timeout=30)
    bed.check("the saved tabs don't have the new pane", not saved(machine, second))
    bed.check("the log says so too", machine.ssh("grep -c 'save the tabs' Library/Logs/Varnick.log", check=False).returncode == 0)
    free(machine)
    bed.expect("with room again the pane is saved, with nothing done in Varnick", lambda: saved(machine, second), timeout=30)
    bed.expect("and the warning goes", lambda: not warned(machine), timeout=30)
    pid = running(machine, 5001)
    restart(bed)
    survives(bed, second, 5001, pid, "space back, then restart")

    # ---- still full at the restart
    fill(machine)
    third = open_terminal(bed, 5002)
    bed.expect("the warning is back", lambda: warned(machine), timeout=30)
    claudes = {"a short prompt": open_claude(bed, "hello there")}
    claudes["a long prompt"] = open_claude(bed, LONG_PROMPT, paste=True)
    time.sleep(8)   # longer than one try after the pane's session started
    pid = running(machine, 5002)
    restart(bed, unwritable=True)
    bed.expect("the launch says a session came back", lambda: machine.find("brought back", label="notice")[0], timeout=30)
    machine.key("enter")
    survives(bed, third, 5002, pid, "full at the restart")
    still_run(bed, claudes, "full at the restart")
    bed.expect("the tab window still says the tabs aren't being saved", lambda: warned(machine), timeout=30)
    bed.check("the saved tabs still don't have it", not saved(machine, third))
    restart(bed, unwritable=True)
    bed.expect("a second restart on the full disk brings it back again", lambda: machine.find("brought back", label="notice")[0], timeout=30)
    machine.key("enter")
    survives(bed, third, 5002, pid, "full at a second restart")
    free(machine)
    bed.expect("with room again its tab is saved", lambda: saved(machine, third), timeout=30)
    bed.check("and the others still are", saved(machine, first) and saved(machine, second), f"{saved_tabs(machine)} tabs")
    restart(bed)
    survives(bed, third, 5002, pid, "after a restart with room")
    still_run(bed, claudes, "after a restart with room")
    bed.check("that restart brings nothing back, having lost nothing", not machine.find("brought back", label="notice")[0])
    bed.check("and the saved tabs hold both Claude panes", all(saved(machine, name) for name, _ in claudes.values()))
    restart(bed)
    still_run(bed, claudes, "after one more")

    # ---- the saved tabs are there and can't be read
    everything = set(sessions(machine))
    as_it_was = machine.ssh(f"shasum {SAVED}").stdout
    restart(bed, unreadable=True)
    bed.check("unreadable: every session still runs", everything <= set(sessions(machine)), f"{sorted(everything - set(sessions(machine)))} ended")
    bed.expect("the launch says it couldn't read the saved tabs", lambda: machine.find("couldn't read", label="notice")[0], timeout=30)
    machine.key("enter")
    fourth = open_terminal(bed, 5004)
    bed.expect("a tab window says the tabs aren't being saved", lambda: warned(machine), timeout=30)
    time.sleep(8)
    pid_fourth = running(machine, 5004)
    machine.ssh(f"chmod 600 {SAVED}")
    time.sleep(8)   # tries go on: none may write over it
    bed.check("and the file is left as it was", machine.ssh(f"shasum {SAVED}").stdout == as_it_was)
    restart(bed)
    bed.expect("read again, the tab opened meanwhile comes back", lambda: machine.find("brought back", label="notice")[0], timeout=30)
    machine.key("enter")
    bed.check("with every session it had", everything | {fourth} <= set(sessions(machine)) and running(machine, 5004) == pid_fourth)
    bed.expect("and all of them saved", lambda: all(saved(machine, name) for name in everything | {fourth}), timeout=30)

    # ---- the ordinary cleanup: a session no saved tab has, older than the saved tabs
    orphan = f"varnick-{uuid.uuid4()}"
    # Made as a pane's is, attached and labelled in one call. (`zmx run -d` over ssh leaves a crash report of zmx's own.)
    machine.ssh(f"ZMX_DIR=/tmp/zmx-$(id -u) TERM=xterm nohup expect -c 'spawn {GUEST_APP}/Contents/MacOS/zmx attach --labels varnick=1 {orphan} sleep 5003; sleep 600' "
                "</dev/null >/dev/null 2>&1 &")
    bed.expect("a session with no pane runs", lambda: orphan in sessions(machine) and running(machine, 5003), timeout=20)
    time.sleep(2)
    count = saved_tabs(machine)
    machine.key("alt-shift-t")
    bed.expect("a tab is opened", lambda: saved_tabs(machine) == count + 1, timeout=45)
    time.sleep(3)
    machine.key("alt-w")
    bed.expect("and closed, which saves", lambda: saved_tabs(machine) == count, timeout=30)
    restart(bed)
    bed.expect("the launch ends the session no pane has", lambda: orphan not in sessions(machine) and not running(machine, 5003), timeout=30)
    bed.check("and none of the panes' sessions", all(name in sessions(machine) for name in (first, second, third)))

    crashes = machine.ssh("ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -iE '^(Varnick|zmx|bun)' || true").stdout.split()
    bed.check("no crash report of Varnick's, zmx's or bun's", not crashes, f"{crashes}" if crashes else "")
