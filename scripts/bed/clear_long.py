"""/clear and /resume on a long conversation. Typing in the pane beside it goes on, and the conversation left gets Claude's own title, which only its
transcript holds and which is read behind: after a second /clear too, after its tab has closed, and never over a title given meanwhile.

    uv run scripts/bed/scenario.py clear_long
"""

import json
import re
import time
from pathlib import Path

from first_run import launch
from smoke import app_pids

# The most a key may wait for the pane it is typed in, in ms.
LONGEST = 500
STATE = "~/Library/Application\\ Support/Varnick/sessions.json"
KEYS = "/tmp/bed-keys"
# Every key the neighbour pane is given, with the time it got it.
LOGGER = f"zmodload zsh/datetime; : > {KEYS}; while read -sk1 c; do print -r -- $EPOCHREALTIME >> {KEYS}; done\n"
# Where the panes are on the bed's 1440 by 900 screen, split side by side.
CLAUDE, NEIGHBOUR = (350, 500), (1080, 500)
READ = "title of a conversation a pane left"


def install_claude(bed):
    machine = bed.machine
    machine.copy_in(Path(__file__).parent / "claude-standin.sh", "/tmp/claude")
    machine.ssh("mkdir -p ~/.local/bin && install /tmp/claude ~/.local/bin/claude && echo 'export PATH=$HOME/.local/bin:$PATH' >> ~/.zshrc")


def transcript(machine, conversation):
    return machine.ssh(f"ls ~/.claude/projects/*/{conversation}.jsonl").stdout.strip()


def newest(machine):
    """The id of the conversation whose transcript was written last."""
    path = machine.ssh("ls -t ~/.claude/projects/*/*.jsonl | head -1").stdout.strip()
    return Path(path).stem


def lengthen(machine, identifier, title, megabytes, line):
    """Gives a conversation Claude's title and then `megabytes` of later entries, so the title is as far from the end as that."""
    path = transcript(machine, identifier)
    entry = json.dumps({"type": "ai-title", "aiTitle": title, "sessionId": identifier})
    machine.ssh(f"print -r -- '{entry}' >> {path} && yes '{line}' | head -c 1048576 > /tmp/bed-mb && print >> /tmp/bed-mb && "
                f"for i in {{1..{megabytes}}}; do cat /tmp/bed-mb; done >> {path}", timeout=600)


def held(machine, identifier, of=None):
    """What the saved tabs hold as the conversation's title, one for each history that has it: every tab, open or closed, or those under `of`."""
    found = []

    def walk(node):
        if isinstance(node, dict):
            for key, value in node.items():
                if key == "history" and isinstance(value, list):
                    found.extend(entry.get("title") for entry in value if entry.get("conversation") == identifier)
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)

    state = json.loads(machine.ssh(f"cat {STATE}").stdout)
    walk(state.get(of) if of else state)
    return found


def reads(machine):
    """Each read of a left conversation's title as the app's log has it, in the order they ended: found or not, and how long it took."""
    log = machine.ssh("cat ~/Library/Logs/Varnick.log", check=False).stdout
    return [(word == "read", float(seconds)) for word, seconds in re.findall(READ + r" (read|not found) \[([\d.]+) s\]", log)]


def peak_mb(machine):
    out = machine.ssh(f"vmmap -summary {app_pids(machine)[0]}", check=False, timeout=120).stdout
    match = re.search(r"Physical footprint \(peak\):\s+([\d.]+)([KMG])", out)
    return match and round(float(match.group(1)) * {"K": 1 / 1024, "M": 1, "G": 1024}[match.group(2)])


def longest_wait(bed, seconds):
    """Types a key into the neighbour pane every 0.15 s for `seconds`; how long each took to arrive, beyond the quickest."""
    machine = bed.machine
    machine.ssh(f": > {KEYS}")
    sent = []
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        sent.append(time.time())
        machine.screen().keyPress("x")
        time.sleep(0.15)
    bed.expect("every key reaches the neighbour pane", lambda: len(machine.ssh(f"cat {KEYS}").stdout.split()) >= len(sent), timeout=90)
    got = [float(line) for line in machine.ssh(f"cat {KEYS}").stdout.split()]
    # The two clocks differ by one amount all along, which the quickest key shows.
    lags = [arrived - left for left, arrived in zip(sent, got)]
    return round((max(lags) - min(lags)) * 1000)


def say(machine, text):
    """A line typed to the stand-in in the Claude pane."""
    machine.click(*CLAUDE)
    machine.type(text + "\n")


def run(bed):
    machine = bed.machine
    install_claude(bed)
    launch(bed)
    card, = machine.find("Open a Claude pane")
    machine.click(*card)
    bed.expect("a Claude pane starts", lambda: machine.find("Stand-in Claude Code")[0], timeout=45)
    machine.type("hello\n")
    bed.expect("it has a conversation", lambda: machine.find("reply to: hello")[0], timeout=30)
    first = newest(machine)
    lengthen(machine, first, "Bed title first", 200, '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"' + "x" * 900 + '"}]}}')
    bed.numbers["transcript_mb"] = 200

    machine.key("alt-shift-e")
    bed.expect("⌘⇧E offers a split", lambda: machine.find("Split side by side")[0], timeout=20)
    machine.key("enter")
    bed.expect("a second pane opens beside it", lambda: machine.find("admin@")[0], timeout=45)
    machine.type(LOGGER)
    time.sleep(5)

    # ---- /clear while keys go to the pane beside
    bed.numbers["peak_footprint_mb_before"] = peak_mb(machine)
    say(machine, "clear 5")
    machine.click(*NEIGHBOUR)
    wait = longest_wait(bed, 25)
    bed.numbers["longest_wait_ms"] = wait
    bed.numbers["peak_footprint_mb_after"] = peak_mb(machine)
    bed.expect("the conversation is cleared", lambda: machine.find("conversation cleared")[0], timeout=60)
    bed.check(f"no key waits {LONGEST} ms for the pane beside", wait < LONGEST, f"longest {wait} ms")
    bed.expect("the conversation left has Claude's title", lambda: held(machine, first) == ["Bed title first"], timeout=60,
               detail="from 200 MB before the end")

    # ---- a second /clear at once: both conversations left get theirs
    say(machine, "hello again")
    bed.expect("the next conversation has a reply", lambda: machine.find("reply to: hello again")[0], timeout=30)
    second = newest(machine)
    lengthen(machine, second, "Bed title second", 200, '{"type":"assistant","message":{"role":"assistant","content":[]}}')
    say(machine, "twice")
    bed.expect("a conversation left just before another has its title", lambda: held(machine, second) == ["Bed title second"], timeout=90)
    bed.expect("and so has the other", lambda: machine.ssh("grep -l 'Bed title between' ~/.claude/projects/*/*.jsonl").stdout.strip()
               and held(machine, Path(machine.ssh("grep -l 'Bed title between' ~/.claude/projects/*/*.jsonl").stdout.strip()).stem) == ["Bed title between"],
               timeout=60)

    # ---- resumed, renamed and left again before the read ends: the late title doesn't take the name's place
    say(machine, "hello once more")
    bed.expect("another conversation has a reply", lambda: machine.find("reply to: hello once more")[0], timeout=30)
    third = newest(machine)
    # Lines of three bytes, so the read is long enough to be overtaken.
    lengthen(machine, third, "Bed title third", 400, "{}")
    before = len(reads(machine))
    say(machine, "back Renamed meanwhile")
    bed.expect("the conversation left again keeps its name", lambda: held(machine, third) == ["Renamed meanwhile"], timeout=60)
    # So far only the read of the empty conversation the resume left, which found nothing.
    bed.check("the long read was still out, or this proves nothing", [found for found, _ in reads(machine)[before:]] == [False], str(reads(machine)[before:]))
    ended = bed.expect("the long read ends", lambda: len(r := reads(machine)[before:]) >= 2 and r, timeout=120)
    bed.numbers["slow_read_s"] = max(seconds for _, seconds in ended)
    time.sleep(2)
    bed.check("the newer title stands", held(machine, third) == ["Renamed meanwhile"], str(held(machine, third)))

    # ---- the tab closes before the read ends: the title still lands, on the tab in Recent
    machine.click(*NEIGHBOUR)
    machine.key("ctrl-c")
    time.sleep(1)
    machine.key("alt-w")
    bed.expect("the pane beside is closed", lambda: not machine.find("admin@")[0], timeout=30)
    machine.click(720, 500)
    machine.type("hello at last\n")
    bed.expect("a last conversation has a reply", lambda: machine.find("reply to: hello at last")[0], timeout=30)
    fourth = newest(machine)
    lengthen(machine, fourth, "Bed title fourth", 400, "{}")
    machine.type("renew\n")  # with something in the new conversation, so the closed tab is listed in Recent
    time.sleep(1.5)  # the pane's next look at its files
    machine.key("alt-w")
    bed.expect("the closed tab is in Recent before the read ends, or this proves nothing", lambda: held(machine, fourth, "recentTabs") == [None], timeout=1.5)
    bed.expect("the tab closes", lambda: machine.find("No tabs in this window")[0] or machine.find("Ask Claude Code")[0], timeout=30)
    bed.expect("the closed tab has Claude's title", lambda: held(machine, fourth, "recentTabs") == ["Bed title fourth"], timeout=120)
