"""A pane on a paired Mac whose session the host has lost, and whose resumed claude dies as it starts, says "Couldn't resume" however long after the pane
opened: with the host slow to answer a restored pane, and after a lost link. The paired Mac is `fake-host.sh`, reached by ssh inside the one guest.

    uv run scripts/bed/scenario.py paired_exit
"""

import json
import time
from pathlib import Path

from first_run import launch
from smoke import app_pids

FAKE_HOST = Path(__file__).with_name("fake-host.sh")
PEERS = [{"id": "66666666-6666-4666-8666-666666666666", "name": "fakehost", "address": "admin@fakehost"}]
# Longer than the seconds in which an end counts as quick.
LONG = 6
ON_THE_HOST = "fake claude on the other Mac"


def install(machine):
    """Before the first launch: a paired Mac `fakehost`, which is this guest answering with the script."""
    machine.ssh("mkdir -p ~/fakehost ~/.ssh && cat > ~/fakehost/relay && chmod +x ~/fakehost/relay", input=FAKE_HOST.read_text())
    machine.ssh("ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/fakehost && "
                "printf '\\ncommand=\"/Users/admin/fakehost/relay\" %s\\n' \"$(cat ~/.ssh/fakehost.pub)\" >> ~/.ssh/authorized_keys && "
                "printf 'Host fakehost\\n  HostName 127.0.0.1\\n  IdentityFile ~/.ssh/fakehost\\n  IdentitiesOnly yes\\n' >> ~/.ssh/config")
    machine.ssh(f"defaults write com.zabaca.varnick peers -data {json.dumps(PEERS).encode().hex()}")


def asked(machine, what):
    """How many of the host's requests so far were `what`."""
    return sum(line.split(" ", 1)[1] == what for line in machine.ssh("cat ~/fakehost/log", check=False).stdout.splitlines())


def open_on_host(bed, prompt, key=True):
    """A tab on the paired Mac, started from the box, once its client shows the host's screen. `key` False: the box is open already."""
    machine = bed.machine
    if key:
        machine.key("alt-n")
    bed.expect("the box is open", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    machine.type(f"^fakehost {prompt}")
    time.sleep(2)
    machine.key("enter")
    bed.expect(f"a pane on the paired Mac shows its screen (\"{prompt}\")", lambda: machine.find(ON_THE_HOST)[0], timeout=45)


def says_it_could_not_resume(bed, resumes, name):
    """The host's claude was asked to resume once more, died, and the pane's end is said."""
    machine = bed.machine
    bed.expect("the host is asked to resume it", lambda: asked(machine, "start resume") > resumes, timeout=45)
    bed.expect("its claude dies and the pane goes", lambda: not machine.ssh("test -e ~/fakehost/lives", check=False).returncode == 0, timeout=45)
    time.sleep(4)
    machine.shot(name)
    bed.check(f"{name}: the failed resume is said", machine.find("t resume")[0])


def run(bed):
    machine = bed.machine
    install(machine)
    launch(bed)

    # ---- restored, and the host takes its time to say the session is gone
    open_on_host(bed, "first words")
    machine.ssh("pkill -x Varnick")
    time.sleep(3)
    machine.ssh(f"cd ~/fakehost && rm -f running log && echo 1 > lives && echo {LONG} > slow")
    machine.ssh("open /Applications/Varnick.app")
    bed.expect("Varnick is up again", lambda: app_pids(machine), timeout=60)
    time.sleep(2 * LONG)
    # Its pane starts when it is first on screen.
    if not asked(machine, "start resume"):
        machine.key("ctrl-space")
    says_it_could_not_resume(bed, 0, "restored")

    # ---- started from the box with a message, long up, the link lost, and the session gone when it is back
    # The box is up with the line, and a second ⌥N would close it.
    open_on_host(bed, "second words", key=not machine.find("Ask Claude Code")[0])
    time.sleep(LONG)
    machine.ssh("cd ~/fakehost && touch mute drop")
    bed.expect("the link is lost", lambda: machine.find("Lost connection")[0], timeout=45)
    resumes = asked(machine, "start resume")
    machine.ssh("cd ~/fakehost && rm -f running drop && echo 1 > lives && rm mute")
    says_it_could_not_resume(bed, resumes, "after the lost link")
    # The empty field's placeholder has "commands" in it; a message offered again would be in its place.
    bed.check("and the message sent long ago is not offered again", machine.find("commands")[0])
