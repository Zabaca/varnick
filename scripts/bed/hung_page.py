"""A page stuck in its own script, and the two things a user does about it: a new address and Reload. Served to the pane from the machine
itself. A page that answers is left as it is by both.

    uv run scripts/bed/scenario.py hung_page
"""

import shlex
import time

from bed import wait_for
from first_run import launch

SITE = "http://127.0.0.1:8000"
STUCK = ("<title>stuck page</title><body><h1>STUCK PAGE LOADED</h1>"
         "<button style='font-size:48px' onclick='for(;;){}'>hang now</button>"
         "<script>onkeydown = e => document.querySelector('h1').textContent = 'PRESSED ' + e.key.toUpperCase().repeat(3)</script></body>")
GOOD = "<title>good page</title><body><h1>GOOD PAGE</h1></body>"
# Asks to be asked before it is left, which the browser heeds only once the user has touched the page.
UNTOUCHED = ("<title>untouched page</title><body><h1>UNTOUCHED PAGE</h1>"
             "<script>onbeforeunload = e => { e.preventDefault(); return 'sure?' }</script></body>")
# Perl, which the guest has, since it has no Python.
SERVER = r"""use IO::Socket::INET;
$SIG{CHLD} = 'IGNORE';
my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 8000, Listen => 20, ReuseAddr => 1) or die "listen: $!";
while (1) {
    my $client = $server->accept or next;
    if (fork) { close $client; next }
    my $line = <$client> // '';
    while (defined(my $header = <$client>)) { last if $header =~ /^\r?$/ }
    my ($path) = $line =~ m{^GET /([\w.]+)};
    sleep 60 if $path && $path eq 'slow.html';
    my $body = '';
    if ($path && open my $file, '<', "$ENV{HOME}/$path") { local $/; $body = <$file> }
    print $client "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nContent-Length: ", length($body), "\r\nConnection: close\r\n\r\n", $body;
    exit 0;
}
"""


def renderers(machine):
    """The page processes: their pids."""
    return set(machine.ssh("pgrep -f 'Zebkit Helper.*--type=renderer'", check=False).stdout.split())


def busy(machine):
    """Whether a page process is running flat out."""
    return any(float(line) > 50 for line in machine.ssh("ps -axo pcpu=,command= | awk '/[-]-type=renderer/ {print $1}'", check=False).stdout.split())


def shows(bed, what, name, timeout=30):
    bed.expect(name, lambda: bed.machine.find(what, label="page")[0], timeout=timeout)


def go(machine, page, site=SITE):
    machine.key("alt-l")
    time.sleep(1)
    machine.type(f"{site}/{page}\n")


def hang(bed):
    machine = bed.machine
    where, = bed.expect("the button is there", lambda: (at := machine.find("hang now", label="page"))[0] and at, timeout=30)
    machine.click(*where)
    bed.expect("the page is stuck in its script", lambda: busy(machine), timeout=20)


def restarted(machine):
    return "a page didn't answer" in machine.ssh("cat Library/Logs/Varnick.log", check=False).stdout


def run(bed):
    machine = bed.machine
    for name, text in (("stuck.html", STUCK), ("good.html", GOOD), ("untouched.html", UNTOUCHED), ("serve.pl", SERVER)):
        machine.ssh(f"printf %s {shlex.quote(text)} > {name}")
    machine.ssh("nohup perl serve.pl >/tmp/serve.log 2>&1 </dev/null &")
    wait_for("the pages to be served", lambda: "GOOD PAGE" in machine.ssh(f"curl -s {SITE}/good.html", check=False).stdout, 20)

    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    machine.type("!transcript")
    time.sleep(1)
    machine.key("enter")
    shows(bed, "Transcript", "a first tab opens")
    machine.key("alt-shift-e")
    shows(bed, "Browser", "the split picker offers a browser")
    machine.type("b")
    time.sleep(2)
    # A first page whose server says nothing: the pane has no document of its own yet.
    go(machine, "slow.html")
    time.sleep(20)
    go(machine, "stuck.html")
    shows(bed, "STUCK PAGE LOADED", "a page opens in a pane, after one that never came", timeout=90)

    # ---- a page that answers: neither does more than it did
    first = renderers(machine)
    machine.key("alt-r")
    time.sleep(8)
    shows(bed, "STUCK PAGE LOADED", "Reload of a page that answers")
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a new address on a page that answers")
    go(machine, "slow.html")
    time.sleep(5)
    go(machine, "stuck.html")
    shows(bed, "STUCK PAGE LOADED", "a new address while another is still loading")
    go(machine, "slow.html")
    time.sleep(5)
    machine.key("alt-r")
    time.sleep(8)
    go(machine, "untouched.html")
    shows(bed, "UNTOUCHED PAGE", "Reload while an address is loading, and then another address")
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a page nobody touched is left without a question, as before")
    go(machine, "", site="http://127.0.0.1:1")
    time.sleep(5)
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a new address from a page that failed to load")
    time.sleep(5)
    bed.check("and no page was started again for any of them", not restarted(machine), f"page processes {first} -> {renderers(machine)}")

    # ---- stuck, then a new address
    go(machine, "stuck.html")
    shows(bed, "STUCK PAGE LOADED", "back on the page")
    hang(bed)
    stuck = renderers(machine)
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a new address leaves a stuck page", timeout=25)
    bed.check("the stuck page's process has ended", not stuck & renderers(machine), f"{stuck} -> {renderers(machine)}")
    bed.check("and nothing runs flat out", not busy(machine))

    # ---- stuck, then Reload
    go(machine, "stuck.html")
    shows(bed, "STUCK PAGE LOADED", "on the page again")
    hang(bed)
    stuck = renderers(machine)
    machine.key("alt-r")
    bed.expect("Reload ends a stuck page's process", lambda: renderers(machine) and not stuck & renderers(machine), timeout=25)
    shows(bed, "STUCK PAGE LOADED", "and the page is back")
    bed.check("the log says a page was started again", restarted(machine))
    machine.type("q")
    shows(bed, "PRESSED QQQ", "with the keyboard it had: a key typed reaches the new page")

    crashes = machine.ssh("ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -iE '^(Varnick|Zebkit)' || true").stdout.split()
    bed.check("no crash report of Varnick's or its page helpers'", not crashes, f"{crashes}" if crashes else "")
