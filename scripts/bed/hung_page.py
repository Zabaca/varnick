"""A page stuck in its own script, and the two things a user does about it: a new address and Reload. Served to the pane from the machine
itself. A page that answers is left as it is by both, also one that is still loading, shows a dialog, or has a window that does; so is one whose
process has died, which is loaded again without the wait. Also a custom app's page, and a page loaded again in a tab that isn't on screen. What was
asked for last is where the pane goes, and Reload after an address that became a download is of the page showing.

Not covered, since the machine can't do them: a passkey sheet, a call, and the Mac sleeping and waking.

    uv run scripts/bed/scenario.py hung_page
"""

import re
import shlex
import time

from bed import wait_for
from first_run import launch
from smoke import sessions
from standin import install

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
# Pages that go somewhere by themselves, on a timer: every 2 s, every 1.5 s, and once, 8 s in.
REFRESH = "<title>refresh page</title><meta http-equiv=refresh content=2><body><h1>REFRESH PAGE</h1></body>"
SETS = "<title>sets page</title><body><h1>SETS PAGE</h1><script>setInterval(function(){ location.href = 'sets.html' }, 1500)</script></body>"
ONCE = "<title>once page</title><meta http-equiv=refresh content='8;url=good.html'><body><h1>ONCE PAGE</h1></body>"
# Says whether it counts as clicked, and keeps trying to open a window, which a page nobody clicked may not.
CLICKED = ("<title>clicked page</title><body style='padding-top:150px'><h1></h1><h1></h1><script>var came = 0; setInterval(function(){"
           " var w = window.open('good.html', '_blank', 'width=200,height=200'); if (w) { came++; w.close() }"
           " var h = document.querySelectorAll('h1'); h[0].textContent = navigator.userActivation.hasBeenActive ? 'TOUCHEDNOW' : 'CLEANCLEAN';"
           " h[1].textContent = came ? 'POPUPCAME' : 'BLOCKED' }, 700)</script></body>")
# A session's own CDP client taking the page's downloads, as Playwright does.
CLIENT = """const port = process.argv[2]
const { webSocketDebuggerUrl } = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json()
const ws = new WebSocket(webSocketDebuggerUrl)
ws.onopen = () => ws.send(JSON.stringify({ id: 1, method: "Browser.setDownloadBehavior", params: { behavior: "allow", downloadPath: "/Users/admin/cdp", eventsEnabled: true } }))
ws.onmessage = m => console.log(m.data)
setTimeout(() => process.exit(0), 600000)
"""
# Asks before it is left, once clicked, as a page with something unsaved does.
LEAVE = ("<title>leave page</title><body style='padding-top:150px'><h1>LEAVE PAGE</h1><button style='font-size:48px' onclick='this.textContent = \"clicked\"'>click first</button>"
         "<script>onbeforeunload = e => { e.preventDefault(); return 'sure' }</script></body>")
CONFIRM = ("<title>confirm page</title><body style='padding-top:150px'><h1>CONFIRM PAGE</h1><button style='font-size:48px' onclick='setTimeout(function(){"
           " document.querySelector(\"h1\").textContent = confirm(\"SURE OF IT\") ? \"SAIDYES\" : \"SAIDNO\" }, 100)'>ask me</button></body>")
# Gets stuck by itself a while after its button, long enough to type an address in.
SOON = ("<title>soon stuck page</title><body style='padding-top:150px'><h1>SOON STUCK PAGE</h1>"
        "<button style='font-size:48px' onclick='setTimeout(function(){ for(;;){} }, 10000)'>hang soon</button></body>")
# Says whether it counts as having the keyboard.
KEYS = ("<title>keys page</title><body style='padding-top:150px'><h1>KEYS PAGE</h1><h1 id=k></h1><script>"
        "setInterval(function(){ document.getElementById('k').textContent = document.hasFocus() ? 'HASKEYS' : 'NOKEYS' }, 300)</script></body>")
# Alive, but busy for longer than a load is given to arrive.
BUSY = ("<title>busy page</title><body style='padding-top:150px'><h1>BUSY PAGE</h1><button style='font-size:48px' onclick='setTimeout(function(){"
        " var end = Date.now() + 6500; while (Date.now() < end) {} }, 100)'>be busy</button></body>")
# Forms whose results are pages: one the server takes 5 s to send, one that can be busy, one that can get stuck.
FORM = ("<title>form page</title><body style='padding-top:150px'><h1>FORM PAGE</h1>"
        "<form method=post action=result.html><button style='font-size:40px'>send form</button></form>"
        "<form method=post action=busyform.html><button style='font-size:40px'>to a busy page</button></form>"
        "<form method=post action=stuck.html><button style='font-size:40px'>to a stuck page</button></form></body>")
RESULT = "<title>result page</title><body><h1>RESULT PAGE</h1></body>"
# Busy for longer than a load is given to arrive, and free before a question put then would give up.
BUSYFORM = ("<title>busy result</title><body style='padding-top:150px'><h1>BUSY RESULT</h1><button style='font-size:48px' onclick='"
            "var end = Date.now() + 5000; while (Date.now() < end) {} document.querySelector(\"h1\").textContent = \"FREE AGAIN\"'>be busy</button></body>")
FIVE = "<title>five page</title><body><h1>FIVE PAGE</h1></body>"
AUTH = "<title>auth page</title><body><h1>AUTH PAGE</h1></body>"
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
use MIME::Base64;
$SIG{CHLD} = 'IGNORE';
my $port = shift // 8000;
my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $port, Listen => 20, ReuseAddr => 1) or die "listen: $!";
while (1) {
    my $client = $server->accept or next;
    if (fork) { close $client; next }
    my $line = <$client> // '';
    my ($length, $given);
    while (defined(my $header = <$client>)) {
        last if $header =~ /^\r?$/;
        $length = $1 if $header =~ /^Content-Length: (\d+)/i;
        $given = decode_base64($1) if $header =~ /^Authorization: Basic (\S+)/i;
    }
    read $client, my $sent, $length if $length;
    my ($method, $path) = $line =~ m{^(GET|POST) /([\w.]+)};
    my $post = ($method // '') eq 'POST';
    # Closed at once: left to the end of the process, the line for a page that sleeps would be written only when it wakes.
    if (open my $log, '>>', "$ENV{HOME}/requests") { print $log ($post ? 'POST ' : ''), ($path // ''), "\n"; close $log }
    sleep 5 if $path && ($path eq 'five.html' || $post && $path eq 'result.html');
    # Asks for a sign-in until given the password in the file `pass`, so a page can be made to ask again.
    if ($path && $path eq 'auth.html') {
        my $word = '';
        if (open my $file, '<', "$ENV{HOME}/pass") { $word = <$file> // '' }
        if (($given // '') ne "bed:$word") { print $client "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"bed\"\r\nContent-Type: text/html\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"; exit 0 }
    }
    sleep 60 if $path && ($path eq 'slow.html' || $path eq 'never.png');
    sleep 6 if $path && $path eq 'later.html';
    # A form's result that sends the browser on: elsewhere, or back to its own address.
    if ($post && ($path eq 'see.html' || $path eq 'self.html')) { my $to = $path eq 'see.html' ? 'good.html' : $path; print $client "HTTP/1.1 303 See Other\r\nLocation: /$to\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"; exit 0 }
    if ($path && $path eq 'redirect.html') { print $client "HTTP/1.1 302 Found\r\nLocation: /file.bin\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"; exit 0 }
    if ($path && $path eq 'big.bin') { $client->autoflush(1); print $client "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Disposition: attachment\r\nContent-Length: 4099\r\nConnection: close\r\n\r\n", "x" x 4096; sleep 20; print $client "bed"; exit 0 }
    if ($path && $path eq 'file.bin') { print $client "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Disposition: attachment\r\nContent-Length: 3\r\nConnection: close\r\n\r\nbed"; exit 0 }
    my $body = '';
    if ($path && open my $file, '<', "$ENV{HOME}/$path") { local $/; $body = <$file> }
    my $keep = $path && $path =~ /^kept/ ? 'max-age=600' : 'no-store';
    print $client "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: $keep\r\nContent-Length: ", length($body), "\r\nConnection: close\r\n\r\n", $body;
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


def reopened(bed, before, name):
    """A page that didn't answer has been closed and opened again. The server being asked says nothing of it: what is sent goes at once."""
    bed.expect(name, lambda: restarts(bed.machine) > before, timeout=25)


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


def questions(machine):
    """How many times Varnick has had to ask a page whether it answers."""
    return machine.ssh("cat Library/Logs/Varnick.log", check=False).stdout.count("asking whether it answers")


def keyboard_leaves_after_ordinary_loads(bed):
    """After a typed address and after Reload a page knows it when the keyboard goes elsewhere. Four panes, none clicked into before the look,
    since the fault didn't show every time; the last loads three times over."""
    machine, still = bed.machine, []
    other = "a typed address of another origin"
    rounds = (("Reload",), ("a typed address",), (other,), ("Reload", "a typed address", "Reload"))
    for turn, loads in enumerate(rounds, 1):
        go(machine, "keys.html")
        shows(bed, "KEYS PAGE", f"a page that says where the keyboard is ({turn})", timeout=90)
        time.sleep(2)
        for how in loads:
            before = requests(machine, "keys.html")
            machine.key("alt-r") if how == "Reload" else go(machine, "keys.html", site="http://localhost:8000" if how == other else SITE)
            asked_again(bed, "keys.html", before, f"it loads again, by {how}")
            time.sleep(3)
        machine.click(300, 600)  # the pane beside it
        time.sleep(3)
        if not machine.find("NOKEYS", label="page")[0]:
            still.append(loads)
        click(bed, "KEYS PAGE")
        shows(bed, "HASKEYS", f"a click in it gives it the keyboard ({turn})")
        machine.key("alt-w")
        time.sleep(3)
        machine.key("alt-shift-e")
        shows(bed, "Browser", "and another pane is opened for the next")
        machine.type("b")
        time.sleep(2)
    bed.check("after ordinary loads a page loses the keyboard with the rest", not still, f"it still believed it had it after {still}")
    bed.check("and none of those loads had it questioned", not questions(machine), f"{questions(machine)}")


def typed_over_a_moving_page(bed, page, title, what):
    """A page going somewhere by itself doesn't beat an address typed over it."""
    go(bed.machine, page)
    shows(bed, title, what)
    time.sleep(3)
    go(bed.machine, "later.html")
    shows(bed, "LATER PAGE", f"an address typed over {what} arrives", timeout=25)


def untouched(bed, name):
    machine = bed.machine
    time.sleep(3)
    found = machine.find("CLEANCLEAN", "TOUCHEDNOW", "BLOCKED", "POPUPCAME", label="page")
    bed.check(name, found[0] and not found[1] and found[2] and not found[3], f"{found}")


def asked_without_a_click(bed):
    """What Varnick asks a page by itself isn't the user's click."""
    machine = bed.machine
    # From another origin first: a click of this scenario's earlier on this one would carry over.
    go(machine, "good.html", site="http://localhost:8000")
    shows(bed, "GOOD PAGE", "a page of another origin")
    go(machine, "clicked.html")
    shows(bed, "BLOCKED", "a page that keeps trying to open a window")
    untouched(bed, "unclicked, it counts as untouched and opens none")
    go(machine, "slow.html")
    untouched(bed, "while a typed address loads over it, still")
    machine.key("alt-r")
    untouched(bed, "and after Reload pressed meanwhile")
    go(machine, "clicked.html")
    shows(bed, "BLOCKED", "it again, by a typed address")
    untouched(bed, "a page a typed address brought is untouched")
    machine.key("alt-r")
    shows(bed, "BLOCKED", "it again, by Reload")
    untouched(bed, "and so is one Reload brought")


def dialogs_of_an_asked_page(bed):
    """A busy page is asked and kept. A page that has been asked keeps its dialogs for the user, and one that asks before it is left doesn't hold
    the address up."""
    machine = bed.machine
    go(machine, "busy.html")
    shows(bed, "BUSY PAGE", "a page that can be busy")
    time.sleep(2)
    asked, again = questions(machine), restarts(machine)
    click(bed, "be busy")
    go(machine, "confirm.html")
    bed.expect("an address the busy page doesn't take has it questioned", lambda: questions(machine) > asked, timeout=15)
    machine.click(300, 600)  # the pane beside it, while the question is out
    machine.type("WHOLEWORDS")
    bed.expect("what is typed there meanwhile is whole", lambda: machine.find("WHOLEWORDS")[0], timeout=20)
    shows(bed, "CONFIRM PAGE", "and the address arrives")
    bed.check("without the page being taken for stuck", restarts(machine) == again)
    shows(bed, "CONFIRM PAGE", "a page that confirms, in a pane that has been asked")
    time.sleep(2)
    click(bed, "ask me")
    shows(bed, "SURE OF IT", "its question waits for the user")
    time.sleep(5)
    bed.check("and is still waiting", machine.find("SURE OF IT", label="page")[0])
    machine.key("enter")
    shows(bed, "SAIDYES", "and OK is the answer it gets")
    go(machine, "leave.html")
    shows(bed, "LEAVE PAGE", "a page that asks before it is left")
    time.sleep(2)
    click(bed, "click first")
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "an address typed over it arrives", timeout=25)


# Varnick's question before a form is sent again, which `form_resend` checks.
ASKS = "Send the form again"


def squeeze(text):
    return re.sub(r"\s+", "", text).lower()


def up(machine):
    return bool(machine.find(ASKS, label="page")[0])


def asks(bed, name, timeout=10):
    bed.expect(name, lambda: up(bed.machine), timeout=timeout)


def choose(bed, button):
    """A button of the question: the lowest place its words show, since the text above names one of them."""
    lines = bed.machine.read(bed.machine.shot("question"))
    places = [(y, x) for text, x, y in lines if squeeze(button) in squeeze(text)]
    bed.check(f"the question offers {button!r}", bool(places), f"{[text for text, _, _ in lines]}")
    y, x = max(places)
    bed.machine.click(x, y)


def reload_of_a_slow_form_result(bed):
    """A form's result that the server takes 5 s to send is reloaded, once the user says to send it, with one POST."""
    machine = bed.machine
    go(machine, "form.html")
    shows(bed, "FORM PAGE", "a page with forms")
    before, asked = requests(machine, "POST result.html"), questions(machine)
    click(bed, "send form")
    shows(bed, "RESULT PAGE", "a form's result, slow in coming", timeout=25)
    machine.key("alt-r")
    asks(bed, "Reload of it asks first")
    choose(bed, "Send again")
    time.sleep(12)
    sent = requests(machine, "POST result.html") - before
    bed.check("Reload of it sends the form once", sent == 2 and questions(machine) == asked, f"{sent} posts with the first, {questions(machine) - asked} questions")


def reload_of_a_slow_page(bed):
    """A page the server takes 5 s to send is reloaded with one request."""
    machine = bed.machine
    go(machine, "five.html")
    shows(bed, "FIVE PAGE", "a page slow in coming", timeout=25)
    before, asked = requests(machine, "five.html"), questions(machine)
    machine.key("alt-r")
    time.sleep(12)
    sent = requests(machine, "five.html") - before
    bed.check("Reload of it asks the server once", sent == 1 and questions(machine) == asked, f"{sent} requests, {questions(machine) - asked} questions")


def sign_in(machine, password):
    machine.key("tab")
    machine.type(password)
    machine.key("enter")


def reload_to_a_sign_in(bed):
    """A sign-in box a Reload brought up stays while the user types in it: the server hasn't answered."""
    machine = bed.machine
    machine.ssh("printf one > pass")
    go(machine, "auth.html")
    shows(bed, "asks you to sign in", "a page that asks for a sign-in")
    time.sleep(1)
    machine.type("bed")
    sign_in(machine, "one")
    shows(bed, "AUTH PAGE", "signed in")
    machine.ssh("printf two > pass")
    before, asked = requests(machine, "auth.html"), questions(machine)
    machine.key("alt-r")
    shows(bed, "asks you to sign in", "Reload asks to sign in again")
    time.sleep(1)
    machine.type("bed")
    time.sleep(10)  # still at it
    found = machine.find("asks you to sign in", label="page")[0]
    bed.check("the box stays while the user types", bool(found) and requests(machine, "auth.html") == before + 1 and questions(machine) == asked,
              f"{found}, {requests(machine, 'auth.html') - before} requests")
    sign_in(machine, "two")
    shows(bed, "AUTH PAGE", "and takes what was typed")


def reload_of_a_busy_form_result(bed):
    """A busy page isn't sent its form's result again: it takes the answer when it is free."""
    machine = bed.machine
    go(machine, "form.html")
    shows(bed, "FORM PAGE", "a page with forms, again")
    before = requests(machine, "POST busyform.html")
    click(bed, "to a busy page")
    shows(bed, "BUSY RESULT", "a result that can be busy")
    time.sleep(2)
    asked = questions(machine)
    click(bed, "be busy")
    machine.key("alt-r")
    asks(bed, "the question shows over a busy page")
    choose(bed, "Send again")
    time.sleep(12)
    sent = requests(machine, "POST busyform.html") - before
    bed.check("Reload of it while it is busy sends the form once", sent == 2 and questions(machine) == asked, f"{sent} posts with the first")


def stuck_form_result(bed):
    """A form sent again over a stuck page goes once; an address typed then opens the page again, sending nothing."""
    machine = bed.machine
    go(machine, "form.html")
    shows(bed, "FORM PAGE", "a page with forms, once more")
    before = requests(machine, "POST stuck.html")
    click(bed, "to a stuck page")
    shows(bed, "LOADED", "a result that can get stuck")  # an earlier download's toast may cover the rest
    time.sleep(2)
    hang(bed)
    again = restarts(machine)
    machine.key("alt-r")
    asks(bed, "the question shows over a stuck page")
    choose(bed, "Send again")
    time.sleep(12)
    sent = requests(machine, "POST stuck.html") - before
    bed.check("\"Send again\" over a stuck form result sends it once and leaves the page", sent == 2 and restarts(machine) == again, f"{sent} posts with the first")
    go(machine, "keys.html")
    reopened(bed, again, "an address typed then has the page opened again")
    shows(bed, "KEYS PAGE", "at that address")
    bed.check("and the form wasn't sent again", requests(machine, "POST stuck.html") - before == 2)


def download_a_session_takes(bed):
    """A download that a session's CDP client takes is told of in the pane once or twice. The first of those forgets the address, which Reload
    must not ask again; a later one doesn't, or it would drop an address typed since."""
    machine = bed.machine
    before = set(sessions(machine))
    machine.key("alt-n")
    time.sleep(2)
    machine.type(f'tool 1 pane_open {{"kind":"page","url":"{SITE}/frames.html"}}\n')
    bed.expect("a session", lambda: set(sessions(machine)) - before, timeout=45)
    shows(bed, "FRAMES PAGE", "and the page it opens", timeout=60)
    opened = machine.ssh("cat standin/tool.log", check=False).stdout
    pane = (re.findall(r"\bs[0-9a-f]{4,}\b|\bs\d+\b", opened) or [""])[-1]
    machine.click(300, 700)
    time.sleep(1)
    machine.type(f'tool 1 pane_read {{"id":"{pane}"}}\n')

    def served():
        reply = machine.ssh("tail -1 standin/tool.log", check=False).stdout.replace(":8000", "")
        return (re.findall(r"(?:127\.0\.0\.1|localhost):(\d+)", reply) or [""])[0]

    wait_for("the CDP endpoint", served, 60)
    machine.ssh("mkdir -p cdp; cat > client.js", input=CLIENT)
    machine.ssh(f"nohup /Applications/Varnick.app/Contents/Helpers/bun client.js {served()} > client.log 2>&1 </dev/null &")
    time.sleep(4)
    click(bed, "FRAMES PAGE")
    for turn in (1, 2, 3):
        saved = requests(machine, "file.bin")
        go(machine, "file.bin")
        asked_again(bed, "file.bin", saved, f"a quick download the client takes ({turn})")
        time.sleep(5)
        again, own = requests(machine, "file.bin"), requests(machine, "frames.html")
        machine.key("alt-r")
        asked_again(bed, "frames.html", own, f"Reload after it is of the page showing ({turn})")
        time.sleep(3)
        bed.check(f"and doesn't fetch the file again ({turn})", requests(machine, "file.bin") == again)
    bed.check("the client has the files", "" != machine.ssh("ls cdp", check=False).stdout.strip())
    # A stuck page is opened again at the address still on its way: Reload alone would ask for that one however much was forgotten.
    go(machine, "soon.html")
    shows(bed, "SOON STUCK PAGE", "a page that will get stuck")
    time.sleep(2)
    click(bed, "hang soon")
    saved = requests(machine, "big.bin")
    go(machine, "big.bin")
    asked_again(bed, "big.bin", saved, "a long download the client takes")
    shows(bed, "Downloading big", "which the pane says is under way")
    before = requests(machine, "slow.html")
    go(machine, "slow.html")
    asked_again(bed, "slow.html", before, "an address typed while it comes")
    shows(bed, "Saved big", "the download ends after it", timeout=40)
    bed.check("the page got stuck meanwhile", busy(machine))
    before, again = requests(machine, "slow.html"), restarts(machine)
    machine.key("alt-r")
    asked_again(bed, "slow.html", before, "the download's end leaves the address typed since: Reload of the stuck page is of it")
    time.sleep(10)
    bed.check("a stuck page whose server is slow waits for it", restarts(machine) == again)
    bed.expect("and is closed for not answering once the server has", lambda: restarts(machine) > again, timeout=75)
    bed.expect("and opened again at that address", lambda: requests(machine, "slow.html") >= before + 2, timeout=20)
    machine.ssh("pkill -f client.js", check=False)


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
    again = restarts(machine)
    go(machine, "hashed.html#two")
    bed.expect("the stuck page is opened again", lambda: restarts(machine) > again, timeout=25)
    shows(bed, "AT TWOTWOTWO", "at the # that was typed")


def run(bed):
    machine = bed.machine
    machine.ssh("mkdir -p .varnick/custom-apps/counter")
    for name, text in (("stuck.html", STUCK), ("good.html", GOOD), ("untouched.html", UNTOUCHED), ("hash.html", HASH), ("alert.html", ALERT),
                       ("opener.html", OPENER), ("popup.html", POPUP), ("later.html", LATER), ("serve.pl", SERVER),
                       ("frames.html", FRAMES), ("hashed.html", HASHED), ("links.html", LINKS),
                       ("refresh.html", REFRESH), ("sets.html", SETS), ("once.html", ONCE), ("clicked.html", CLICKED),
                       ("leave.html", LEAVE), ("confirm.html", CONFIRM), ("soon.html", SOON), ("keys.html", KEYS), ("busy.html", BUSY),
                       ("form.html", FORM), ("result.html", RESULT), ("busyform.html", BUSYFORM), ("five.html", FIVE), ("auth.html", AUTH),
                       (".varnick/custom-apps/counter/varnick.json", MANIFEST), (".varnick/custom-apps/counter/server.ts", APP)):
        machine.ssh(f"printf %s {shlex.quote(text)} > {name}")
    serve(machine, 8000)
    install(machine)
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
    keyboard_leaves_after_ordinary_loads(bed)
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

    # ---- a slow address that is alive: asked for once, and the page left alone
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a page to leave")
    asked, before, again = questions(machine), requests(machine, "later.html"), restarts(machine)
    go(machine, "later.html")
    shows(bed, "LATER PAGE", "a slow address arrives", timeout=25)
    bed.check("asked for once, with no question to the page", (requests(machine, "later.html"), questions(machine), restarts(machine)) == (before + 1, asked, again),
              f"{requests(machine, 'later.html') - before} requests, {questions(machine) - asked} questions")

    # ---- a Reload the server is slow to answer goes once, and a form's result is never sent a second time by Varnick
    reload_of_a_slow_form_result(bed)
    reload_of_a_slow_page(bed)
    reload_to_a_sign_in(bed)
    reload_of_a_busy_form_result(bed)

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
    stuck, again = renderers(machine), restarts(machine)
    machine.key("alt-r")
    reopened(bed, again, "Reload has the stuck window opened again")
    asked_again(bed, "popup.html", before, "which asks for it again", timeout=25)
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

    # ---- stuck, then two addresses one after the other: the second waits behind the first
    go(machine, "stuck.html")
    shows(bed, "STUCK PAGE LOADED", "on a page to get stuck")
    hang(bed)
    stuck = renderers(machine)
    go(machine, "good.html")
    go(machine, "untouched.html")
    shows(bed, "UNTOUCHED PAGE", "two addresses typed over a stuck page: the pane goes to the last", timeout=25)
    bed.check("and its process has ended", not stuck & renderers(machine), f"{stuck} -> {renderers(machine)}")

    # ---- stuck, then Reload
    go(machine, "stuck.html")
    shows(bed, "STUCK PAGE LOADED", "on the page again")
    hang(bed)
    stuck, again = renderers(machine), restarts(machine)
    machine.key("alt-r")
    reopened(bed, again, "Reload has the stuck page opened again")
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
    # Chromium draws its error page in a process of its own, so this one needs no question: the stuck page is left behind with its process.
    shows(bed, "Waiting for", "a stuck page whose server has gone says it waits for it", timeout=25)
    before = requests(machine, "stuck.html")
    serve(machine, 8001)
    asked_again(bed, "stuck.html", before, "and asks for it when the server is back", timeout=25)
    shows(bed, "STUCK PAGE LOADED", "and shows it")
    time.sleep(3)
    machine.type("q")
    shows(bed, "PRESSED QQQ", "a page that runs: it takes a key")
    bed.expect("and nothing is left running flat out", lambda: not busy(machine), timeout=20)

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
    before, again = requests(machine, "app /"), restarts(machine)
    machine.key("alt-r")
    reopened(bed, again, "Reload has the stuck app's page opened again")
    asked_again(bed, "app /", before, "which asks for it again", timeout=25)
    shows(bed, "APP PAGE", "and shows it")

    reload_after_download(bed)
    reload_after_link(bed)
    hash_of_a_stuck_page(bed)
    stuck_form_result(bed)
    for page, title, what in (("refresh.html", "REFRESH PAGE", "a page that refreshes every 2 s"),
                              ("sets.html", "SETS PAGE", "a page that sets its own address every 1.5 s"),
                              ("once.html", "ONCE PAGE", "a page that refreshes once while the address loads")):
        typed_over_a_moving_page(bed, page, title, what)
    asked_without_a_click(bed)
    dialogs_of_an_asked_page(bed)
    download_a_session_takes(bed)

    crashes = machine.ssh("ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -iE '^(Varnick|Zebkit)' || true").stdout.split()
    bed.check("no crash report of Varnick's or its page helpers'", not crashes, f"{crashes}" if crashes else "")
