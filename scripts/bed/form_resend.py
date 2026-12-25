"""A form is not sent again without the user's word: Reload on a form's result asks first, however it is asked for, on a healthy page and on a
stuck one. The server counts the POSTs.

`CASE=a,b` runs only those, each from the form (the names are the functions under `CASES`)."""

import os
import re
import shlex
import time

from bed import wait_for
from first_run import launch
from hung_page import ASKS, GOOD, SERVER, SITE, asks, busy, choose, click, go, hang, requests, restarts, serve, shows, squeeze, up
from standin import install, sessions

FORM = ("<title>form page</title><body style='padding-top:40px'><h1>FORM PAGE</h1>"
        + "".join(f"<form method=post action={action}{window}><button style='font-size:32px'>{name}</button></form>" for action, name, window in (
            ("result.html", "send form", ""), ("see.html", "send and be sent on", ""), ("self.html", "send and come back", ""),
            ("wizard.html", "first step", ""), ("kept.html", "send a kept one", ""), ("result.html", "send to a window", " target=_blank")))
        + "</body>")
RESULT = ("<title>result page</title><body><h1>RESULT PAGE</h1>"
          "<button style='font-size:32px' onclick='document.querySelector(\"h1\").textContent = \"TOUCHEDNOW\"'>touch me</button><p>CHOOSEME</p><p>"
          "<button style='font-size:32px' onclick='location.reload()'>do it itself</button><p>"
          "<button style='font-size:32px' onclick='for(;;){}'>hang now</button></body>")
WIZARD = ("<title>wizard page</title><body><h1>WIZARD PAGE</h1>"
          "<form method=post action=wizard.html><button style='font-size:32px'>next step</button></form></body>")
KEPT = "<title>kept page</title><body><h1>KEPT PAGE</h1><p><a href=good.html style='font-size:32px'>go on</a></p></body>"
SELF = "<title>self page</title><body><h1>SELF PAGE</h1></body>"
# Reloads the result as a session's own CDP client does (Playwright's `page.reload`).
CLIENT = """const port = process.argv[2]
const { webSocketDebuggerUrl } = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json()
const ws = new WebSocket(webSocketDebuggerUrl)
let id = 0
const send = (method, params, sessionId) => ws.send(JSON.stringify({ id: ++id, method, params, sessionId }))
ws.onopen = () => send("Target.getTargets", {})
ws.onmessage = m => {
  const d = JSON.parse(m.data)
  if (d.id === 1) send("Target.attachToTarget", { targetId: d.result.targetInfos.find(t => t.type === "page" && t.url.includes("result.html")).targetId, flatten: true })
  if (d.id === 2) send("Page.reload", {}, d.result.sessionId)
}
setTimeout(() => process.exit(0), 8000)
"""
# The address bar's Reload and the page, in a pane that fills the right half.
RELOAD_BUTTON = (1397, 85)
IN_PAGE = (1100, 600)


def posts(machine, page="result.html"):
    return requests(machine, f"POST {page}")


def gone(bed, name):
    bed.expect(name, lambda: not up(bed.machine), timeout=10)


def menu(bed, item):
    """An item of the page's right-click menu."""
    machine = bed.machine
    screen = machine.screen()
    screen.mouseMove(*IN_PAGE)
    time.sleep(0.3)
    screen.mousePress(3)
    time.sleep(1.5)
    places = [(x, y) for text, x, y in machine.read(machine.shot("menu")) if squeeze(text) == squeeze(item) and x > 1000 and y > 500]
    bed.check(f"the page's menu offers {item!r}", bool(places))
    machine.click(*places[0])


def nothing(bed, name, before, wait=6):
    """No question and not one POST more."""
    time.sleep(wait)
    now = posts(bed.machine)
    bed.check(name, now == before and not up(bed.machine), f"{before} -> {now} posts, question {up(bed.machine)}")


def held(bed, name, before, page="result.html", wait=7):
    """The question is up and not one POST more has gone."""
    asks(bed, name)
    time.sleep(wait)
    now = posts(bed.machine, page)
    bed.check(f"and nothing is sent while it is up ({name})", now == before and up(bed.machine), f"{before} -> {now}")


def form(bed):
    go(bed.machine, "form.html")
    shows(bed, "FORM PAGE", "the page with forms", timeout=60)


def submit(bed, what="send form", title="RESULT PAGE"):
    form(bed)
    click(bed, what)
    shows(bed, title, f"the result of {what!r}")
    time.sleep(2)


def keys_cancel(bed):
    """Cmd-R asks; Return and Esc leave the page exactly as it was; asked again while up, there is still one question."""
    machine = bed.machine
    submit(bed)
    click(bed, "touch me")
    shows(bed, "TOUCHEDNOW", "a page the user has changed")
    before = posts(machine)
    machine.key("alt-r")
    held(bed, "Cmd-R on a form's result asks first", before)
    machine.key("alt-r")
    time.sleep(3)
    titles = [text for text, _, _ in machine.read(machine.shot("twice")) if squeeze(ASKS) in squeeze(text)]
    bed.check("Cmd-R again stacks no second question and sends nothing", len(titles) == 1 and posts(machine) == before, f"{titles}")
    machine.key("enter")
    gone(bed, "Return closes it")
    nothing(bed, "and sends nothing", before)
    shows(bed, "TOUCHEDNOW", "the page is as it was")
    machine.key("alt-r")
    asks(bed, "it asks again")
    machine.key("esc")
    gone(bed, "Esc closes it")
    nothing(bed, "and sends nothing either", before)


def send_again(bed):
    """The address bar's Reload asks too; Cancel sends nothing and "Send again" sends the form once."""
    machine = bed.machine
    submit(bed)
    click(bed, "touch me")
    shows(bed, "TOUCHEDNOW", "a page to tell from a reloaded one")
    before = posts(machine)
    machine.click(*RELOAD_BUTTON)
    held(bed, "the Reload button asks first", before, wait=3)
    choose(bed, "Cancel")
    gone(bed, "Cancel closes it")
    nothing(bed, "and nothing is sent", before)
    machine.key("alt-r")
    asks(bed, "it asks once more")
    choose(bed, "Send again")
    shows(bed, "RESULT PAGE", "the form is sent and its result shows")
    time.sleep(4)
    bed.check("\"Send again\" sends the form once", posts(machine) == before + 1 and not up(machine), f"{before} -> {posts(machine)}")


def context_menu(bed):
    """The page's right-click Reload asks too (the engine's own did nothing on a form's result)."""
    submit(bed)
    before = posts(bed.machine)
    menu(bed, "Reload")
    held(bed, "the menu's Reload asks first", before, wait=3)
    choose(bed, "Cancel")
    nothing(bed, "and Cancel sends nothing", before)
    # The rest of that menu is the engine's still.
    machine = bed.machine
    machine.ssh("printf none | pbcopy")
    (x, y), = machine.find("CHOOSEME", label="page")
    screen = machine.screen()
    screen.mouseMove(x, y)
    for _ in range(2):
        screen.mousePress(1)
        time.sleep(0.05)
    time.sleep(0.5)
    screen.mousePress(3)
    time.sleep(1.5)
    copy, = [(x, y) for text, x, y in machine.read(machine.shot("menu")) if squeeze(text) == "copy"]
    machine.click(*copy)
    time.sleep(1)
    got = machine.ssh("pbpaste", check=False).stdout.strip()
    bed.check("and its Copy still copies on a form's result", got == "CHOOSEME", repr(got))


def without_sending(bed):
    """The way out that sends nothing: the same address opened afresh with a GET."""
    machine = bed.machine
    submit(bed)
    before, got = posts(machine), requests(machine, "result.html")
    machine.key("alt-r")
    asks(bed, "it asks")
    choose(bed, "Open without sending")
    bed.expect("the address is asked for with a GET", lambda: requests(machine, "result.html") > got, timeout=20)
    nothing(bed, "and the form is not sent", before)
    shows(bed, "RESULT PAGE", "and the page shows")
    got = requests(machine, "result.html")
    machine.key("alt-r")
    bed.expect("Reload of that page asks nothing, being no form's result", lambda: requests(machine, "result.html") > got and not up(machine), timeout=20)


def typed_address(bed):
    """An address typed while the question is up takes its place."""
    machine = bed.machine
    submit(bed)
    before = posts(machine)
    machine.key("alt-r")
    asks(bed, "it asks")
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "a typed address arrives over the question")
    nothing(bed, "the question goes and nothing is sent", before)


def back_and_forward(bed):
    """The menu's Back and Forward send nothing and ask nothing, and Reload of what Back found no copy of asks."""
    machine = bed.machine
    submit(bed)
    before = posts(machine)
    menu(bed, "Back")
    shows(bed, "FORM PAGE", "Back goes to the form")
    nothing(bed, "Back asks nothing and sends nothing", before, wait=3)
    menu(bed, "Forward")
    shows(bed, "Could not load", "Forward has no copy of the result to show")
    nothing(bed, "Forward asks nothing and sends nothing", before, wait=3)
    machine.key("alt-r")
    held(bed, "Reload of that page asks first", before, wait=3)
    machine.key("esc")
    # Two results of forms at one address: Back between them looks like a Reload but is none.
    submit(bed, "first step", "WIZARD PAGE")
    click(bed, "next step")
    time.sleep(3)
    before = posts(machine, "wizard.html")
    menu(bed, "Back")
    time.sleep(6)
    bed.check("Back between two results at one address asks nothing and sends nothing", posts(machine, "wizard.html") == before and not up(machine),
              f"{before} -> {posts(machine, 'wizard.html')}")


def back_to_a_kept_result(bed):
    """A result the browser kept a copy of shows again on Back, and is still a form's result."""
    machine = bed.machine
    submit(bed, "send a kept one", "KEPT PAGE")
    before = posts(machine, "kept.html")
    click(bed, "go on")
    shows(bed, "GOOD PAGE", "a link from it")
    time.sleep(2)
    menu(bed, "Back")
    shows(bed, "KEPT PAGE", "Back shows the kept result")
    time.sleep(2)
    bed.check("with nothing sent", posts(machine, "kept.html") == before and not up(machine))
    machine.key("alt-r")
    held(bed, "and Reload of it asks first", before, page="kept.html", wait=3)
    machine.key("esc")


def no_question(bed):
    """Pages that are no form's result reload as before, and a page's own reload is left as the engine has it (where-it-breaks)."""
    machine = bed.machine
    go(machine, "good.html")
    shows(bed, "GOOD PAGE", "an ordinary page")
    time.sleep(2)
    got = requests(machine, "good.html")
    machine.key("alt-r")
    time.sleep(5)
    bed.check("an ordinary page reloads with no question", requests(machine, "good.html") == got + 1 and not up(machine), f"{got} -> {requests(machine, 'good.html')}")
    for what, title, page in (("send and be sent on", "GOOD PAGE", "good.html"), ("send and come back", "SELF PAGE", "self.html")):
        submit(bed, what, title)
        got, before = requests(machine, page), posts(machine, "self.html") + posts(machine, "see.html")
        machine.key("alt-r")
        time.sleep(5)
        bed.check(f"a form that sends the browser on leaves a page that reloads with no question ({what})",
                  requests(machine, page) == got + 1 and posts(machine, "self.html") + posts(machine, "see.html") == before and not up(machine))
    submit(bed)
    before = posts(machine)
    click(bed, "do it itself")
    time.sleep(6)
    bed.check("a result's own reload is the page's: left to the engine, which sends the form, with no question",
              posts(machine) == before + 1 and not up(machine), f"{before} -> {posts(machine)}")


def a_window_of_its_own(bed):
    """A result that opened in a window of its own asks too."""
    machine = bed.machine
    form(bed)
    click(bed, "send to a window")
    shows(bed, "RESULT PAGE", "the result in a pane of its own")
    time.sleep(3)
    before = posts(machine)
    machine.key("alt-r")
    held(bed, "Reload there asks first", before, wait=3)
    machine.key("esc")
    nothing(bed, "and Esc sends nothing", before)
    menu(bed, "Reload")
    held(bed, "and so does the menu's Reload there", before, wait=3)
    machine.key("esc")
    nothing(bed, "with nothing sent", before)
    machine.key("alt-w")
    time.sleep(3)
    click(bed, "FORM PAGE")


def a_client_of_a_session(bed):
    """A session's CDP client reloading a form's result sends nothing: the user is asked in the pane."""
    machine = bed.machine
    submit(bed)
    before = posts(machine)
    machine.click(300, 700)
    time.sleep(1)
    machine.type(f'tool 1 pane_read {{"id":"{bed.pane}"}}\n')

    def served():
        reply = machine.ssh("tail -1 standin/tool.log", check=False).stdout.replace(":8000", "")
        return (re.findall(r"(?:127\.0\.0\.1|localhost):(\d+)", reply) or [""])[0]

    wait_for("the CDP endpoint", served, 60)
    machine.ssh(f"nohup /Applications/Varnick.app/Contents/Helpers/bun client.js {served()} > client.log 2>&1 </dev/null &")
    held(bed, "a client's Page.reload asks first", before)
    choose(bed, "Cancel")
    nothing(bed, "and Cancel sends nothing", before)


def crashed_page(bed):
    """After the page's process dies, Reload still asks."""
    machine = bed.machine
    submit(bed)
    before = posts(machine)
    machine.ssh("pkill -9 -f 'Helper (Renderer)'", check=False)
    nothing(bed, "a crash by itself sends nothing", before)
    machine.key("alt-r")
    held(bed, "Reload after a crash asks first", before, wait=3)
    choose(bed, "Send again")
    shows(bed, "RESULT PAGE", "\"Send again\" brings the page back")
    bed.check("with the form sent once", posts(machine) == before + 1, f"{before} -> {posts(machine)}")


def stuck_page(bed):
    """Over a stuck page the question shows at once. "Send again" sends once and the page stays stuck; "Open without sending" gets it out."""
    machine = bed.machine
    submit(bed)
    before = posts(machine)
    hang(bed)
    again = restarts(machine)
    machine.key("alt-r")
    asks(bed, "the question shows at once over a stuck page", timeout=4)
    machine.key("esc")
    nothing(bed, "Esc sends nothing and leaves the page", before)
    bed.check("which is still stuck and was not closed", busy(machine) and restarts(machine) == again)
    machine.key("alt-r")
    asks(bed, "it asks again", timeout=4)
    choose(bed, "Send again")
    time.sleep(8)
    bed.check("\"Send again\" sends once and the page is left", posts(machine) == before + 1 and restarts(machine) == again, f"{before} -> {posts(machine)}")
    machine.key("alt-r")
    asks(bed, "and Reload asks again", timeout=4)
    got = requests(machine, "result.html")
    choose(bed, "Open without sending")
    bed.expect("the stuck page is closed and opened again", lambda: restarts(machine) > again, timeout=25)
    bed.expect("at its address, with a GET", lambda: requests(machine, "result.html") > got, timeout=20)
    shows(bed, "RESULT PAGE", "and it shows")
    bed.check("with nothing more sent", posts(machine) == before + 1, f"{before} -> {posts(machine)}")


def restarted_app(bed):
    """Varnick started again opens the page at its address, sending nothing."""
    machine = bed.machine
    submit(bed)
    before, got = posts(machine), requests(machine, "result.html")
    time.sleep(3)
    machine.ssh("pkill -x Varnick", check=False)
    time.sleep(3)
    machine.ssh("open /Applications/Varnick.app")
    bed.expect("the pane's page is asked for again", lambda: requests(machine, "result.html") > got, timeout=60)
    time.sleep(5)
    bed.check("with a GET, and the form is not sent", posts(machine) == before, f"{before} -> {posts(machine)}")


def closed_pane(bed):
    """Closing the pane dismisses the question and sends nothing."""
    machine = bed.machine
    submit(bed)
    before = posts(machine)
    machine.key("alt-r")
    asks(bed, "it asks")
    machine.key("alt-w")
    nothing(bed, "closing the pane sends nothing", before)


CASES = (keys_cancel, send_again, context_menu, without_sending, typed_address, back_and_forward, back_to_a_kept_result, no_question,
         a_window_of_its_own, a_client_of_a_session, crashed_page, stuck_page, restarted_app, closed_pane)


def run(bed):
    machine = bed.machine
    for name, text in (("serve.pl", SERVER), ("good.html", GOOD), ("form.html", FORM), ("result.html", RESULT), ("see.html", RESULT),
                       ("self.html", SELF), ("wizard.html", WIZARD), ("kept.html", KEPT), ("client.js", CLIENT)):
        machine.ssh(f"printf %s {shlex.quote(text)} > {name}")
    serve(machine, 8000)
    install(machine)
    launch(bed)
    got_it, = machine.find("Got it")
    machine.click(*got_it)
    time.sleep(1)
    machine.type("!transcript")
    time.sleep(1)
    machine.key("enter")
    shows(bed, "Transcript", "a first tab opens")
    before = set(sessions(machine))
    machine.key("alt-n")
    time.sleep(2)
    machine.type(f'tool 1 pane_open {{"kind":"page","url":"{SITE}/form.html"}}\n')
    bed.expect("a session", lambda: set(sessions(machine)) - before, timeout=45)
    shows(bed, "FORM PAGE", "which opens a page beside it", timeout=90)
    bed.pane = (re.findall(r"\bs[0-9a-f]{4,}\b|\bs\d+\b", machine.ssh("cat standin/tool.log", check=False).stdout) or [""])[-1]
    click(bed, "FORM PAGE")
    wanted = os.environ.get("CASE", "")
    for case in CASES:
        if not wanted or case.__name__ in wanted.split(","):
            case(bed)
