"""A pane that goes without the person closing it takes what they are still typing with it: none of it reaches another pane, until they pause or choose
one. For a card whose session ends, a terminal whose shell exits, a window a page closes and a paired Mac's pane (`fake-host.sh`), with a pane beside it
and with the next tab taking over, and with a browser whose open address bar is handed the keyboard. Each pane records what it is given. Also the ends
of a Claude pane that are the person's own though no hook says so.

    uv run scripts/bed/scenario.py typed_after_end
"""

import time

import paired_exit
from bed import GUEST_ZMX, wait_for
from first_run import launch
from quick_exit import shows
from smoke import sessions
from standin import PANES, install

# What is typed while the pane goes: letters, and the keys that do something in a shell. ↩ is among them, and never the first.
STREAM = ["a", "b", "c", "d", "enter", "e", "tab", "f", "up", "g", "ctrl-u", "h", "enter", "i", "j", "k"]
# For a pane that cannot say why it ended (a terminal, a paired Mac's): a ↩ just before its end counts as the person's own `exit`, so the one ↩ here
# comes long after the pane has gone.
UNTOLD = [*"abcd", "tab", "e", "up", "f", "ctrl-u", *"ghijklmnopqrs", "enter", "t"]
SITE = "http://127.0.0.1:8000"
SAID = "your typing went"
ADDRESS = "localhost:3000 or a URL"
# A claude still asking something before it starts, as at the trust question: "no" ends it, and no hook has run.
ASKS = "#!/bin/sh\necho 'do you trust this folder'\nread answer\nexit 1\n"
# The opening page and the window it opens say every key they are given to the server. The window closes itself soon after its first letter.
OPENER = ("<title>opener page</title><body style='padding-top:100px'><h1>OPENER PAGE</h1>"
          "<button style='font-size:40px' onclick='window.open(\"popup.html\")'>open window</button>"
          "<script>onkeydown = e => fetch('got.' + e.key)</script></body>")
POPUP = ("<title>popup page</title><body style='padding-top:100px'><h1>POPUP PAGE</h1><input style='font-size:40px'>"
         "<script>var t; onkeydown = e => { fetch('pop.' + e.key); if (!t && e.key.length == 1 && !e.metaKey) t = setTimeout(function(){ window.close() }, 1500) }</script></body>")
SERVER = r"""use IO::Socket::INET;
$SIG{CHLD} = 'IGNORE';
my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 8000, Listen => 20, ReuseAddr => 1) or die "listen: $!";
while (1) {
    my $client = $server->accept or next;
    if (fork) { close $client; next }
    my $line = <$client> // '';
    while (defined(my $header = <$client>)) { last if $header =~ /^\r?$/ }
    my ($path) = $line =~ m{^GET /([\w.]+)};
    if (open my $log, '>>', "$ENV{HOME}/requests") { print $log ($path // ''), "\n"; close $log }
    my $body = '';
    if ($path && open my $file, '<', "$ENV{HOME}/$path") { local $/; $body = <$file> }
    print $client "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nContent-Length: ", length($body), "\r\nConnection: close\r\n\r\n", $body;
    exit 0;
}
"""


class Recorder:
    """The focused terminal, taking raw bytes into a file until `stop`."""

    count = 0

    def __init__(self, bed):
        Recorder.count += 1
        self.bed, self.path = bed, f"/tmp/got-{Recorder.count}"
        bed.machine.type(f"stty raw -echo; dd bs=1 of={self.path} 2>/dev/null; stty sane\n")
        bed.expect("the pane is recording", lambda: bed.machine.ssh(f"pgrep -f 'of={self.path}$'", check=False).returncode == 0, timeout=20)
        time.sleep(0.5)

    def got(self):
        return self.bed.machine.ssh(f"cat {self.path}", check=False).stdout

    def stop(self):
        self.bed.machine.ssh(f"pkill -f 'of={self.path}$'", check=False)
        time.sleep(1)


def press(machine, key):
    machine.screen().keyPress(key)


def type_through(bed, end, count, after=3, keys=STREAM):
    """Keys of `keys`, round and round, one every 0.2 s; `end` is called after `after` of them, and the typing goes on to `count`. Returns
    screenshots taken on the way, for what shows only for a while."""
    shots = []
    for n in range(count):
        if n == after:
            end()
        press(bed.machine, keys[n % len(keys)])
        time.sleep(0.2)
        if n > after and n % 5 == 4:
            shots.append(bed.machine.shot("typing"))
    return shots


def said(machine, shots):
    """The note was up. It goes after 8 s, which the typing can outlast, so it is looked for on what was on screen while typing, and now."""
    return any(shows(machine, shot, SAID) for shot in reversed(shots)) or bool(machine.find(SAID, label="said")[0])


def new_pane(bed, combo, offer=None):
    """A terminal in a split (`offer`, the picker's row) or a tab of its own. Returns its session's name."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.key(combo)
    if offer:
        bed.expect("a split is offered", lambda: machine.find(offer)[0], timeout=20)
        machine.key("enter")
    bed.expect("a new terminal runs", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(3)
    name, = set(sessions(machine)) - before
    return name


def split(bed):
    return new_pane(bed, "alt-shift-e", "Split side by side")


def tab(bed):
    return new_pane(bed, "alt-shift-t")


def a_card(bed, name):
    """Another Mac takes the session over: its pane shows the card."""
    machine = bed.machine
    machine.ssh(f"{GUEST_ZMX} set {name} varnick-control=55555555-5555-4555-8555-555555555555")
    machine.ssh(f"pkill -P $(pgrep -x Varnick) -f 'attach.*{name}'", check=False)
    bed.expect("another Mac controls it", lambda: machine.find("controlled on")[0], timeout=30)
    time.sleep(2)


def judged(bed, what, neighbour, shots):
    """After the pane has gone under the typing: the neighbour got nothing, the line says so, and after a pause the neighbour is typed into again."""
    machine = bed.machine
    noted = said(machine, shots)
    time.sleep(2.5)
    got = neighbour.got()
    bed.check(f"{what}: nothing typed reaches the pane that shows next", got == "", f"got {got!r}")
    bed.check(f"{what}: it is said", noted)
    machine.type("zz")
    time.sleep(1)
    got = neighbour.got()
    bed.check(f"{what}: after a pause the typing goes there", got.endswith("zz"), repr(got))


def card_ends(bed, where, open_pane):
    machine = bed.machine
    neighbour = Recorder(bed)
    name = open_pane(bed)
    a_card(bed, name)
    # A card asks after its session every 5 s.
    shots = type_through(bed, lambda: machine.ssh(f"{GUEST_ZMX} kill {name}", check=False), 40)
    bed.expect(f"the card {where} has gone", lambda: not machine.find("controlled on")[0], timeout=20)
    judged(bed, f"a card {where}", neighbour, shots)
    neighbour.stop()


def shell_exits(bed, where, open_pane):
    machine = bed.machine
    neighbour = Recorder(bed)
    name = open_pane(bed)
    mine = f"/tmp/dying-{Recorder.count}"
    machine.type(f"stty raw -echo; dd bs=1 of={mine} 2>/dev/null; exit\n")
    time.sleep(1.5)
    shots = type_through(bed, lambda: machine.ssh(f"pkill -f 'of={mine}$'", check=False), 30, keys=UNTOLD)
    bed.expect(f"the terminal {where} has gone", lambda: name not in sessions(machine), timeout=30)
    typed = machine.ssh(f"cat {mine}", check=False).stdout
    bed.check(f"a terminal {where}: the typing was its own until it went", typed.startswith("abc"), repr(typed))
    judged(bed, f"a terminal {where}", neighbour, shots)
    neighbour.stop()


def chooses(bed):
    """What ends the dropping, and what never starts it."""
    machine = bed.machine

    def going(key):
        """A split's terminal that exits under three letters of typing. Returns once it has gone and one more key has been pressed."""
        name = split(bed)
        mine = f"/tmp/dying-{name}"
        machine.type(f"stty raw -echo; dd bs=1 of={mine} 2>/dev/null; exit\n")
        time.sleep(1.5)
        for letter in "abc":
            press(machine, letter)
            time.sleep(0.2)
        machine.ssh(f"pkill -f 'of={mine}$'", check=False)
        wait_for("gone", lambda: name not in sessions(machine), 30)
        press(machine, key)

    neighbour = Recorder(bed)
    going("x")
    # A ⌘ shortcut in the run: ⌘⇧T opens its tab, and what is typed then, well inside the pause, is for that tab.
    before = set(sessions(machine))
    machine.key("alt-shift-t")
    time.sleep(0.5)
    machine.type("echo clean > /tmp/bed-shortcut\n")
    bed.expect("a new terminal runs", lambda: set(sessions(machine)) - before, timeout=45)
    name, = set(sessions(machine)) - before
    time.sleep(3)
    got = machine.ssh("cat /tmp/bed-shortcut", check=False).stdout.strip()
    bed.check("a shortcut in the run acts, and what follows it is typed", got == "clean" and neighbour.got() == "", f"{got!r}, beside {neighbour.got()!r}")
    machine.type("exit\n")
    bed.expect("that tab's shell is exited", lambda: name not in sessions(machine), timeout=30)
    time.sleep(1)

    going("x")
    machine.click(200, 450)
    machine.type("zz")
    time.sleep(1)
    bed.check("a click says where the typing goes", neighbour.got() == "zz", repr(neighbour.got()))
    neighbour.stop()

    # `exit` typed into it is the person closing it: what they type next is for the pane that shows.
    neighbour = Recorder(bed)
    name = split(bed)
    machine.type("exit\n")
    wait_for("gone", lambda: name not in sessions(machine), 30)
    machine.type("zz")
    time.sleep(1)
    bed.check("after `exit` typed in it, the typing goes on to the pane that shows", neighbour.got() == "zz", repr(neighbour.got()))
    neighbour.stop()

    # Typed into, then left alone for longer than the pause: its end takes nothing.
    neighbour = Recorder(bed)
    name = split(bed)
    press(machine, "q")
    time.sleep(3)
    machine.ssh(f"{GUEST_ZMX} kill {name}", check=False)
    wait_for("gone", lambda: name not in sessions(machine), 30)
    time.sleep(0.5)
    machine.type("zz")
    time.sleep(1)
    bed.check("a pane that goes while nothing is being typed takes nothing", neighbour.got() == "zz", repr(neighbour.got()))
    neighbour.stop()


def claude_ends(bed, what, end, theirs, script=None, older=False):
    """A Claude pane beside a recording terminal, ended by `end`, and two letters typed at once after. `theirs`: the person ended it, so the letters
    are for the terminal. `script` stands in for claude; `older`: a session started by a Varnick that gave no SessionEnd hook."""
    machine = bed.machine
    neighbour = Recorder(bed)
    if older:
        machine.ssh("sed -i '' 's/hook SessionEnd prompt_input_exit/true/' ~/.local/bin/claude")
    if script:
        machine.ssh("cat > ~/.local/bin/claude", input=script)
    before = set(sessions(machine))
    machine.key("alt-shift-e")
    time.sleep(2)
    machine.type("c")
    name, = bed.expect(f"{what}: a Claude pane beside it", lambda: set(sessions(machine)) - before, timeout=45)
    time.sleep(5)
    if older:
        # What a Varnick from before the hook left: no word of it in the pane's folder.
        machine.ssh(f"rm -f '{PANES}/{name.removeprefix('varnick-')}/.varnick-quit-hook'")
    end()
    # Well inside the pause, and after the pane has gone.
    time.sleep(0.8)
    machine.type("zz")
    bed.expect(f"{what}: it has ended", lambda: name not in sessions(machine), timeout=30)
    time.sleep(1)
    got = neighbour.got()
    if theirs:
        bed.check(f"{what}: what is typed next goes to the pane that shows", got == "zz", repr(got))
    else:
        bed.check(f"{what}: what is typed next goes nowhere", got == "", repr(got))
    neighbour.stop()
    install(machine)


def claude_exits(bed):
    machine = bed.machine
    time.sleep(2.5)
    claude_ends(bed, "a claude that dies just after a ↩", lambda: machine.type("die\n"), False)
    time.sleep(2.5)
    claude_ends(bed, "/exit with no hook to say so", lambda: machine.type("/exit\n"), True, older=True)
    claude_ends(bed, "ctrl-d with no hook to say so", lambda: machine.key("ctrl-d"), True, older=True)
    claude_ends(bed, "\"no\" at the question before it starts", lambda: machine.type("n\n"), True, script=ASKS)


def address_bar(bed):
    """A tab of one browser, its address bar open, takes over from the tab being typed in, and its bar is handed the keyboard: what was being
    typed stays out of it, ↩ with it."""
    machine = bed.machine
    tab(bed)
    machine.key("alt-shift-e")
    bed.expect("the picker offers a browser", lambda: machine.find("Browser")[0], timeout=20)
    machine.type("b")
    bed.expect("its address bar is open", lambda: machine.find(ADDRESS)[0], timeout=20)
    # The terminal beside it is closed, which leaves the browser alone in its tab.
    machine.key("alt-shift-h")
    time.sleep(1.5)
    machine.key("alt-w")
    time.sleep(2)
    name = tab(bed)
    mine = "/tmp/dying-address"
    machine.type(f"stty raw -echo; dd bs=1 of={mine} 2>/dev/null; exit\n")
    time.sleep(1.5)
    # One ↩, at the end: with it the bar would open what it was given.
    shots = type_through(bed, lambda: machine.ssh(f"pkill -f 'of={mine}$'", check=False), 31, keys=[*"secretword" * 3, "enter"])
    bed.expect("the terminal beside a browser has gone", lambda: name not in sessions(machine), timeout=30)
    typed = machine.ssh(f"cat {mine}", check=False).stdout
    bed.check("a terminal before a browser's tab: the typing was its own until it went", typed.startswith("sec"), repr(typed))
    noted = said(machine, shots)
    time.sleep(2.5)
    empty, typed_there = machine.find(ADDRESS, "secret", label="bar")
    bed.check("a terminal before a browser's tab: nothing typed reaches its address bar", bool(empty) and not typed_there)
    bed.check("a terminal before a browser's tab: it is said", noted)
    machine.type("afterpause")
    bed.expect("a terminal before a browser's tab: after a pause the typing goes to the bar", lambda: machine.find("afterpause")[0], timeout=15)


def page_window(bed):
    machine = bed.machine
    neighbour = Recorder(bed)
    machine.key("alt-shift-e")
    bed.expect("the picker offers a browser", lambda: machine.find("Browser")[0], timeout=20)
    machine.type("b")
    time.sleep(3)
    machine.key("alt-l")
    time.sleep(1)
    machine.type(f"{SITE}/opener.html\n")
    at, = bed.expect("the opening page is up", lambda: (f := machine.find("open window", label="page"))[0] and f, timeout=60)
    machine.click(*at)
    bed.expect("its window is beside it", lambda: machine.find("POPUP PAGE", label="page")[0], timeout=45)
    # The window has the keyboard as it opens. It is not clicked: in the bed a click in it gave the keyboard to the terminal (before this change too).
    time.sleep(5)
    machine.ssh(": > requests")
    type_through(bed, lambda: None, 24)
    bed.expect("the window has closed itself", lambda: not machine.find("POPUP PAGE", label="page")[0], timeout=20)

    def keys(page):
        """The keys a page was given, less the modifiers, which do nothing alone and are no key press of the app's."""
        seen = [line.split(".", 1) for line in machine.ssh("cat requests", check=False).stdout.split()]
        return [key for name, key in seen if name == page and key not in ("Meta", "Shift", "Control", "Alt")]

    time.sleep(2.5)
    bed.check("a page's window: the typing was its own until it went", keys("pop")[:3] == ["a", "b", "c"], f"{keys('pop')} {keys('got')}")
    others, terminal = keys("got"), neighbour.got()
    bed.check("a page's window: nothing typed reaches the page beside it or the terminal", not others and terminal == "", f"{others} {terminal!r}")
    machine.type("zz")
    time.sleep(2)
    bed.check("a page's window: after a pause the typing goes to the pane that shows", "z" in keys("got") or neighbour.got().endswith("zz"),
              f"{keys('got')} {neighbour.got()!r}")
    neighbour.stop()


def paired_pane(bed):
    """The paired Mac's session ends under the typing, and the tab under it takes over."""
    machine = bed.machine
    neighbour = Recorder(bed)
    paired_exit.open_on_host(bed, "typed words")
    time.sleep(2)
    shots = type_through(bed, lambda: machine.ssh("rm -f ~/fakehost/running"), 24, keys=UNTOLD)
    bed.expect("the paired Mac's pane has gone", lambda: not machine.find(paired_exit.ON_THE_HOST)[0], timeout=30)
    typed = machine.ssh("cat ~/fakehost/keys", check=False).stdout
    bed.check("a paired Mac's pane: the typing was its own until it went", typed.startswith("abc"), repr(typed))
    judged(bed, "a paired Mac's pane", neighbour, shots)
    neighbour.stop()


def run(bed):
    machine = bed.machine
    paired_exit.install(machine)
    install(machine)
    for name, text in (("opener.html", OPENER), ("popup.html", POPUP), ("serve.pl", SERVER)):
        machine.ssh(f"cat > {name}", input=text)
    machine.ssh("nohup perl serve.pl >/tmp/serve.log 2>&1 </dev/null &")
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    bed.expect("the search box is up with no tab", lambda: machine.find("Ask Claude Code")[0], timeout=20)
    tab(bed)
    card_ends(bed, "beside a terminal", split)
    card_ends(bed, "alone in its tab", tab)
    # The tab that card was alone in is gone: the first one shows.
    shell_exits(bed, "beside another", split)
    shell_exits(bed, "alone in its tab", tab)
    chooses(bed)
    claude_exits(bed)
    paired_pane(bed)
    page_window(bed)
    address_bar(bed)
