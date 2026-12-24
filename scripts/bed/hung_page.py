"""A page stuck in its own script, and the two things a user does about it: a new address and Reload. Served to the pane from the machine
itself. A page that answers is left as it is by both, also one that is still loading, shows a dialog, or has a window that does; so is one whose
process has died, which is loaded again without the wait. Also a custom app's page, and a page loaded again in a tab that isn't on screen. What was
asked for last is where the pane goes, and Reload after an address that became a download is of the page showing.

Not covered, since the machine can't do them: a passkey sheet, a call, and the Mac sleeping and waking.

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
# Its picture never comes, so it is still loading for as long as anyone looks.
HASH = "<title>hash page</title><body><h1>HASH PAGE</h1><img src='/never.png'></body>"
# Busy for a while, then asks: the alert comes up after a Reload or a new address has put its question to the page.
ALERT = ("<title>alert page</title><body><h1>ALERT PAGE</h1><button style='font-size:48px' onclick='setTimeout(function(){"
         "var end = Date.now() + 4000; while (Date.now() < end) {} alert(\"FROM THE PAGE\") }, 100)'>ask later</button></body>")
OPENER = ("<title>opener page</title><body><h1>OPENER PAGE</h1>"
          "<button style='font-size:48px' onclick='window.open(\"popup.html\")'>open window</button></body>")
POPUP = ("<title>popup page</title><body><h1>POPUP PAGE</h1>"
         "<button style='font-size:40px' onclick='alert(\"FROM THE POPUP\")'>ask</button>"
         "<p><button style='font-size:40px' onclick='for(;;){}'>hang now</button>"
         "<script>onkeydown = e => document.querySelector('h1').textContent = 'PRESSED ' + e.key.toUpperCase().repeat(3)</script></body>")
LATER = "<title>later page</title><body><h1>LATER PAGE</h1></body>"
# Never done loading: its two frames are pointed in turn at a picture that never comes, so one of them is always waiting.
FRAMES = ("<title>frames page</title><body><h1>FRAMES PAGE</h1><iframe></iframe><iframe></iframe>"
          "<script>var n = 0; setInterval(function(){ frames[n % 2].location.replace('never.png?' + n++) }, 700)</script></body>")
# Says the # it is at, below where a download's notes are by then.
HASHED = ("<title>hashed page</title><body style='padding-top:150px'><h1></h1><button style='font-size:48px' onclick='for(;;){}'>hang now</button>"
          "<script>function say(){ document.querySelector('h1').textContent = 'AT ' + location.hash.slice(1).toUpperCase().repeat(3) }"
          " say(); onhashchange = say</script></body>")
LINKS = "<title>links page</title><body><h1>LINKS PAGE</h1><a style='font-size:48px' href='later.html'>follow me</a></body>"
APP = """import { appendFileSync } from "node:fs"
Bun.serve({ hostname: "127.0.0.1", port: Number(process.env.PORT), fetch(request) {
  appendFileSync(`${process.env.HOME}/requests`, `app ${new URL(request.url).pathname}\\n`)
  return new Response("<title>app page</title><body><h1>APP PAGE</h1><button style='font-size:48px' onclick='for(;;){}'>hang now</button></body>",
    { headers: { "content-type": "text/html", "cache-control": "no-store" } })
} })
"""
MANIFEST = '{"name": "Counter", "key": "k", "entry": "server.ts"}'
# Perl, which the guest has, since it has no Python.
SERVER = r"""use IO::Socket::INET;
$SIG{CHLD} = 'IGNORE';
my $port = shift // 8000;
my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $port, Listen => 20, ReuseAddr => 1) or die "listen: $!";
while (1) {
    my $client = $server->accept or next;
    if (fork) { close $client; next }
    my $line = <$client> // '';
    while (defined(my $header = <$client>)) { last if $header =~ /^\r?$/ }
    my ($path) = $line =~ m{^GET /([\w.]+)};
    # Closed at once: left to the end of the process, the line for a page that sleeps would be written only when it wakes.
    if (open my $log, '>>', "$ENV{HOME}/requests") { print $log ($path // ''), "\n"; close $log }
    sleep 60 if $path && ($path eq 'slow.html' || $path eq 'never.png');
    sleep 6 if $path && $path eq 'later.html';
    if ($path && $path eq 'redirect.html') { print $client "HTTP/1.1 302 Found\r\nLocation: /file.bin\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"; exit 0 }
    if ($path && $path eq 'file.bin') { print $client "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Disposition: attachment\r\nContent-Length: 3\r\nConnection: close\r\n\r\nbed"; exit 0 }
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
    click(bed, "hang now")
    bed.expect("the page is stuck in its script", lambda: busy(machine), timeout=20)


def restarts(machine):
    """How many pages Varnick has closed and opened again for not answering."""
    return machine.ssh("cat Library/Logs/Varnick.log", check=False).stdout.count("a page didn't answer")


def requests(machine, page):
    """How many times a server was asked for `page`."""
    return machine.ssh("cat requests", check=False).stdout.split("\n").count(page)


def asked_again(bed, page, before, name, timeout=20):
    bed.expect(name, lambda: requests(bed.machine, page) > before, timeout=timeout)


def serve(machine, port):
    machine.ssh(f"nohup perl serve.pl {port} >/tmp/serve-{port}.log 2>&1 </dev/null &")
    wait_for("the pages to be served", lambda: machine.ssh(f"curl -s -o /dev/null -w '%{{http_code}}' http://127.0.0.1:{port}/", check=False).stdout == "200", 20)


def click(bed, what):
    at, = bed.expect(f"{what!r} is there", lambda: (found := bed.machine.find(what, label="page"))[0] and found, timeout=30)
    bed.machine.click(*at)


def reload_after_download(bed):
    """A download is no page to reload, also over a page that is never idle."""
    machine = bed.machine
    go(machine, "frames.html")
    shows(bed, "FRAMES PAGE", "a page that is never done loading")
    time.sleep(3)
    saved = requests(machine, "file.bin")
    go(machine, "redirect.html")
    bed.expect("another address becomes a download", lambda: requests(machine, "file.bin") > saved, timeout=30)
    time.sleep(3)
    before, saved = requests(machine, "frames.html"), requests(machine, "file.bin")
    machine.key("alt-r")
    time.sleep(8)
    bed.check("Reload after it does not save the download again", requests(machine, "file.bin") == saved, f"{saved} -> {requests(machine, 'file.bin')}")
    bed.check("and reloads the page that never finishes", requests(machine, "frames.html") > before, f"{before} -> {requests(machine, 'frames.html')}")


def reload_after_link(bed):
    """A link followed while a typed address is still on its way: Reload is of the page showing, not of the address left behind."""
    machine = bed.machine
    go(machine, "links.html")
    shows(bed, "LINKS PAGE", "a page with a link")
    time.sleep(2)
    before = requests(machine, "slow.html")
    go(machine, "slow.html")
    asked_again(bed, "slow.html", before, "the typed address is asked for")
    click(bed, "follow me")
    time.sleep(1)
    before, typed = requests(machine, "links.html"), requests(machine, "slow.html")
    machine.key("alt-r")
    time.sleep(8)
    bed.check("Reload after a link was followed leaves the typed address", requests(machine, "slow.html") == typed,
              f"{typed} -> {requests(machine, 'slow.html')}")
    bed.check("and reloads the page showing", requests(machine, "links.html") > before, f"{before} -> {requests(machine, 'links.html')}")


def hash_of_a_stuck_page(bed):
    """A stuck page given an address that differs only in its # is opened again at the new one."""
    machine = bed.machine
    go(machine, "hashed.html#one")
    shows(bed, "AT ONEONEONE", "a page at a #")
    time.sleep(2)
    hang(bed)
    stuck = renderers(machine)
    go(machine, "hashed.html#two")
    bed.expect("the stuck page is opened again", lambda: renderers(machine) and not stuck & renderers(machine), timeout=25)
    shows(bed, "AT TWOTWOTWO", "at the # that was typed")


def run(bed):
    machine = bed.machine
    machine.ssh("mkdir -p .varnick/custom-apps/counter")
    for name, text in (("stuck.html", STUCK), ("good.html", GOOD), ("untouched.html", UNTOUCHED), ("hash.html", HASH), ("alert.html", ALERT),
                       ("opener.html", OPENER), ("popup.html", POPUP), ("later.html", LATER), ("serve.pl", SERVER),
                       ("frames.html", FRAMES), ("hashed.html", HASHED), ("links.html", LINKS),
                       (".varnick/custom-apps/counter/varnick.json", MANIFEST), (".varnick/custom-apps/counter/server.ts", APP)):
        machine.ssh(f"printf %s {shlex.quote(text)} > {name}")
    serve(machine, 8000)
    # An app's server is run by the user's own Bun; the machine has only the one inside the app.
    machine.ssh("mkdir -p bin && ln -sf /Applications/Varnick.app/Contents/Helpers/bun bin/bun && echo 'export PATH=$HOME/bin:$PATH' >> .zprofile")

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
    before = requests(machine, "stuck.html")
    machine.key("alt-r")
    asked_again(bed, "stuck.html", before, "Reload of a page that answers asks for it again")
    shows(bed, "STUCK PAGE LOADED", "and shows it")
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
    bed.check("and no page was started again for any of them", not restarts(machine), f"page processes {first} -> {renderers(machine)}")

    # ---- still loading, with a # in its address
    go(machine, "hash.html#part")
    shows(bed, "HASH PAGE", "a page that goes on loading, at an address with a #")
    time.sleep(5)
    before = requests(machine, "hash.html")
    machine.key("alt-r")
    asked_again(bed, "hash.html", before, "Reload of it asks for it again")

    # ---- an address that turns out to be a download: Reload is of the page showing
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a page is showing")
    go(machine, "redirect.html")
    bed.expect("another address becomes a download", lambda: "file" in machine.ssh("ls Downloads", check=False).stdout, timeout=30)
    time.sleep(3)
    before, saved = requests(machine, "good.html"), requests(machine, "file.bin")
    machine.key("alt-r")
    asked_again(bed, "good.html", before, "Reload after it reloads the page")
    time.sleep(3)
    bed.check("and saves nothing again", requests(machine, "file.bin") == saved, f"{saved} -> {requests(machine, 'file.bin')}")

    # ---- a slow address, and Reload pressed twice
    go(machine, "later.html")
    time.sleep(1)
    machine.key("alt-r")
    time.sleep(1)
    machine.key("alt-r")
    shows(bed, "LATER PAGE", "Reload pressed twice on a slow address stays with that address", timeout=30)

    # ---- an address, then the page's alert, then another address: the last one is where the pane goes
    go(machine, "alert.html")
    shows(bed, "ALERT PAGE", "a page that will ask, again")
    time.sleep(2)
    click(bed, "ask later")
    go(machine, "untouched.html")
    shows(bed, "FROM THE PAGE", "its alert opens while an address waits")
    go(machine, "good.html")
    time.sleep(3)
    if machine.find("OK", label="page")[0]:
        click(bed, "OK")
    time.sleep(8)
    found = machine.find("GOOD PAGE", "UNTOUCHED PAGE", label="page")
    bed.check("the pane is on the address typed last", found[0] and not found[1], f"{found}")

    # ---- its own alert, opening while Reload waits for it
    go(machine, "alert.html")
    shows(bed, "ALERT PAGE", "a page that will ask")
    before = requests(machine, "alert.html")
    click(bed, "ask later")
    time.sleep(2.5)
    machine.key("alt-r")
    shows(bed, "FROM THE PAGE", "its alert opens after Reload was pressed")
    time.sleep(8)
    bed.check("a page with an alert up is not taken for stuck", not restarts(machine) and machine.find("FROM THE PAGE", label="page")[0])
    machine.key("enter")
    asked_again(bed, "alert.html", before, "and is reloaded once the alert is answered")

    # ---- a window of the page's with an alert up
    go(machine, "opener.html")
    shows(bed, "OPENER PAGE", "a page that opens a window")
    click(bed, "open window")
    shows(bed, "POPUP PAGE", "the window opens in a pane")
    time.sleep(2)
    click(bed, "ask")
    shows(bed, "FROM THE POPUP", "and asks")
    before = requests(machine, "opener.html")
    # Below its button, clear of the download's notice over its title.
    at, = bed.expect("the opener is beside it", lambda: (found := machine.find("open window", label="page"))[0] and found, timeout=30)
    machine.click(at[0], at[1] + 150)
    time.sleep(1)
    machine.key("alt-r")
    time.sleep(10)
    bed.check("Reload of the opener leaves both", not restarts(machine) and all(machine.find("FROM THE POPUP", "OPENER PAGE", label="page")))
    click(bed, "OK")
    asked_again(bed, "opener.html", before, "and the opener is reloaded once the alert is answered")

    # ---- a stuck window
    time.sleep(5)
    before = requests(machine, "popup.html")
    hang(bed)
    stuck = renderers(machine)
    machine.key("alt-r")
    asked_again(bed, "popup.html", before, "Reload of a stuck window opens it again", timeout=25)
    time.sleep(3)
    machine.type("q")
    shows(bed, "PRESSED QQQ", "and it takes a key")
    before = requests(machine, "opener.html")
    at, = bed.expect("the opener is beside it again", lambda: (found := machine.find("open window", label="page"))[0] and found, timeout=30)
    machine.click(at[0], at[1] + 150)
    time.sleep(1)
    machine.key("alt-r")
    asked_again(bed, "opener.html", before, "Reload of its opener, which ran in the same process, brings that back too", timeout=25)
    bed.expect("and nothing runs flat out any more", lambda: not busy(machine) and not stuck & renderers(machine), timeout=20,
               detail=f"{stuck} -> {renderers(machine)}")
    machine.key("alt-w")
    time.sleep(2)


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
    bed.check("the log says a page was started again", restarts(machine))
    machine.type("q")
    shows(bed, "PRESSED QQQ", "with the keyboard it had: a key typed reaches the new page")

    # ---- its process has died. Twice: after the first kill of a page the engine may load it again by itself.
    for time_it in ("", " a second time"):
        time.sleep(3)
        machine.ssh("pkill -9 -f 'Zebkit Helper.*--type=renderer'", check=False)
        time.sleep(3)
        before, again = requests(machine, "stuck.html"), restarts(machine)
        machine.key("alt-r")
        asked_again(bed, "stuck.html", before, f"Reload of a page whose process died{time_it} asks for it again")
        time.sleep(5)
        bed.check(f"without waiting for the dead page to answer{time_it}", restarts(machine) == again)
    shows(bed, "STUCK PAGE LOADED", "and shows it")

    # ---- stuck, and its server gone when it is opened again
    serve(machine, 8001)
    go(machine, "stuck.html", site="http://localhost:8001")
    time.sleep(3)
    hang(bed)
    machine.ssh("pkill -f 'serve.pl 8001'")
    machine.key("alt-r")
    shows(bed, "Waiting for", "a stuck page whose server has gone says it waits for it", timeout=25)
    serve(machine, 8001)
    shows(bed, "STUCK PAGE LOADED", "and comes up when the server is back")

    # ---- a tab that isn't on screen: a page waiting for its server is loaded again there
    machine.ssh("pkill -f 'serve.pl 8001'")
    go(machine, "good.html", site="http://localhost:8001")
    shows(bed, "Waiting for", "a page waits for its server")
    again = restarts(machine)
    machine.key("alt-shift-t")
    time.sleep(5)
    before = requests(machine, "good.html")
    serve(machine, 8001)
    asked_again(bed, "good.html", before, "it is loaded in the hidden tab")
    time.sleep(8)
    machine.key("alt-1")
    shows(bed, "GOOD PAGE", "and is there when the tab is shown")
    bed.check("without being started again", restarts(machine) == again)

    # ---- a custom app's page
    machine.key("alt-shift-e")
    shows(bed, "Counter", "the split picker offers the app")
    machine.type("k")
    shows(bed, "APP PAGE", "the app's page opens", timeout=60)
    time.sleep(3)
    before, again = requests(machine, "app /"), restarts(machine)
    machine.key("alt-r")
    asked_again(bed, "app /", before, "Reload of an app's page asks for it again")
    time.sleep(8)
    bed.check("and leaves it", restarts(machine) == again)
    hang(bed)
    before = requests(machine, "app /")
    machine.key("alt-r")
    asked_again(bed, "app /", before, "Reload of a stuck app's page opens it again", timeout=25)
    shows(bed, "APP PAGE", "and shows it")

    reload_after_download(bed)
    reload_after_link(bed)
    hash_of_a_stuck_page(bed)

    crashes = machine.ssh("ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -iE '^(Varnick|Zebkit)' || true").stdout.split()
    bed.check("no crash report of Varnick's or its page helpers'", not crashes, f"{crashes}" if crashes else "")
