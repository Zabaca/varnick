#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["vncdotool==2.0.0", "pillow==13.0.0"]
# [tool.uv]
# exclude-newer = "2026-12-23T00:00:00Z"
# ///
"""The test bed: a build of Varnick, run and driven in a throwaway macOS virtual machine (docs/test-bed.md).

    uv run scripts/bed/bed.py setup [--again]        make the base machine (once)
    uv run scripts/bed/bed.py smoke [--app <path>]   run the smoke scenario on a fresh machine, then delete it
    uv run scripts/bed/bed.py up    [--app <path>]   hold a fresh machine with the app open, to explore (run it in the background)
    uv run scripts/bed/bed.py do <action> ...        act on the machine `up` holds: shot, read, key, type, click, ssh, down

Exit status of `smoke`: 0 every check passed, 1 a check failed (the build's fault), 2 the bed itself failed.
"""

import argparse
import collections
import datetime
import json
import os
import plistlib
import re
import secrets
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".build" / "bed"
# Pinned by digest: the machine a result was measured on is the one the next run makes.
IMAGE = "ghcr.io/cirruslabs/macos-tahoe-vanilla@sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640"
BASE = os.environ.get("BED_BASE", "varnick-bed-base")
# The key is made by `setup` for these machines only and lives outside the checkout, so every worktree shares one base machine and one key.
KEY = Path(os.environ.get("BED_KEY", Path.home() / ".tart" / "varnick-bed" / "key"))
# A clone with little disk free would otherwise make room by deleting other images tart keeps for this account.
os.environ.setdefault("TART_NO_AUTO_PRUNE", "1")
# The guest's display, which the coordinates of a parked pointer and of the menu bar are read against.
SCREEN = (1440, 900)
CPUS = os.environ.get("BED_CPUS", "4")
MEMORY = os.environ.get("BED_MEMORY", "8192")
# How long to wait for one of macOS's two guest slots (Apple's limit on one Mac).
SLOT_WAIT = int(os.environ.get("BED_WAIT", "900"))
GUEST_APP = "/Applications/Varnick.app"
GUEST_ZMX = f"ZMX_DIR=/tmp/zmx-$(id -u) {GUEST_APP}/Contents/MacOS/zmx"
SHIFTED = dict(zip('~!@#$%^&*()_+{}|:"<>?', "`1234567890-=[]\\;',./"))


class BedError(Exception):
    """The bed could not do its own part (a machine, a connection): says nothing about the build."""


class CheckFailed(Exception):
    """The build did not do what the scenario expects."""


def run(args, *, check=True, timeout=600, **kwargs):
    done = subprocess.run(args, capture_output=True, text=True, timeout=timeout, **kwargs)
    if check and done.returncode != 0:
        raise BedError(f"{shlex.join(map(str, args))} failed ({done.returncode}): {(done.stderr or done.stdout).strip()[-600:]}")
    return done


def wait_for(what, probe, timeout, every=1.0, error=CheckFailed):
    """The first truthy answer of `probe` within `timeout` seconds."""
    deadline = time.monotonic() + timeout
    while True:
        value = probe()
        if value:
            return value
        if time.monotonic() > deadline:
            raise error(f"{what}: not within {timeout:.0f} s")
        time.sleep(every)


def ssh_options():
    # The guest's address is reused from clone to clone, on tart's own NAT network, so host keys are not kept. Nothing of this account's
    # (ssh config, agent, keys) is offered.
    return ["-F", "/dev/null", "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none", "-o", "ForwardAgent=no", "-o", "UserKnownHostsFile=/dev/null",
            "-o", "StrictHostKeyChecking=no", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=10"]


def vms():
    return {vm["Name"]: vm for vm in json.loads(run(["tart", "list", "--source", "local", "--format", "json"]).stdout)}


def tart(*args, limit):
    """A tart command whose failure must not cut a clean-up short: None when it ran over `limit` seconds."""
    try:
        return run(["tart", *args], check=False, timeout=limit)
    except subprocess.TimeoutExpired:
        return None


def delete_vm(name, process=None):
    """Stops and deletes a machine, waiting for `process` (its `tart run`) in between. Says so when the machine is still there."""
    tart("stop", name, limit=60)
    if process:
        try:
            process.wait(timeout=60)
        except subprocess.TimeoutExpired:
            process.kill()
    deleted = tart("delete", name, limit=120)
    if (deleted is None or deleted.returncode != 0) and name in vms():
        print(f"bed: could not delete the machine {name}, which holds a guest slot while it runs: tart delete {name}", flush=True)


def sweep_stale():
    """Deletes machines whose run died without cleaning up (a kill -9): the owner's pid is in the name."""
    for name in vms():
        match = re.fullmatch(r"varnick-bed-(?:run|building)-(\d+)", name)
        if not match:
            continue
        try:
            os.kill(int(match.group(1)), 0)
        except ProcessLookupError:
            print(f"bed: deleting {name}, left by a run that is gone")
            delete_vm(name)
        except PermissionError:
            pass


class Machine:
    """One running guest, held as a child of this process: commands over SSH, the screen and keyboard over VNC."""

    def __init__(self, name, folder):
        self.name, self.folder = name, Path(folder)
        self.process = self.ip = self.vnc_url = self.client = None
        self.shots = 0

    def boot(self):
        log = self.folder / "tart-run.log"
        deadline = time.monotonic() + SLOT_WAIT
        while True:
            with open(log, "w") as out:
                self.process = subprocess.Popen(["tart", "run", "--no-graphics", "--no-audio", "--no-clipboard", "--vnc-experimental", self.name],
                                                stdout=out, stderr=subprocess.STDOUT)

            def started():
                if self.process.poll() is not None:
                    return "exited"
                return re.search(r"vnc://:[^@]*@127\.0\.0\.1:\d+", log.read_text())

            found = wait_for("tart run", started, 60, error=BedError)
            if found != "exited":
                self.vnc_url = found.group(0)
                break
            said = log.read_text().strip()
            # macOS runs two macOS guests at once; a third is refused. Wait for a slot.
            if not re.search(r"limit|maximum|exceed", said, re.I) or time.monotonic() > deadline:
                raise BedError(f"the machine did not start: {said[-400:]}")
            print("bed: both of this Mac's guest slots are taken; waiting")
            time.sleep(20)
        self.ip = run(["tart", "ip", "--wait", "240", self.name], timeout=260).stdout.strip()

    def ssh(self, command, *, check=True, timeout=120, input=None):
        return run(["ssh", *ssh_options(), "-i", str(KEY), f"admin@{self.ip}", command], check=check, timeout=timeout, input=input)

    def judged(self, command, *, timeout=120):
        """A command whose failure is the build's doing. Ssh's own failure (255) is still the bed's."""
        done = self.ssh(command, check=False, timeout=timeout)
        if done.returncode == 255:
            raise BedError(f"ssh failed: {done.stderr.strip()[-300:]}")
        return done

    def copy_in(self, local, remote):
        run(["scp", *ssh_options(), "-i", str(KEY), str(local), f"admin@{self.ip}:{remote}"], timeout=600)

    def copy_out(self, remote, local):
        run(["scp", *ssh_options(), "-i", str(KEY), f"admin@{self.ip}:{remote}", str(local)], check=False, timeout=120)

    def wait_desktop(self):
        # SSH answers before the desktop is there.
        wait_for("SSH", lambda: self.ssh("true", check=False, timeout=20).returncode == 0, 240, error=BedError)
        wait_for("the desktop", lambda: self.ssh("pgrep -x Dock && pgrep -x Finder", check=False).returncode == 0, 240, error=BedError)

    def settle(self):
        """The desktop a run starts from: no Terminal window over it, and the menu bar drawn, which can come well after the Dock."""
        def menu_bar():
            self.ssh("pkill -x Terminal; open -a Finder", check=False)
            return all(self.find("Finder", "Help", label="desktop"))

        wait_for("the menu bar", menu_bar, 120, every=3, error=BedError)
        # `open -a Finder` brings a window with it.
        self.key("alt-w")

    def screen(self):
        if not self.client:
            from vncdotool import api
            match = re.fullmatch(r"vnc://:([^@]*)@127\.0\.0\.1:(\d+)", self.vnc_url)
            self.client = api.connect(f"127.0.0.1::{match.group(2)}", password=match.group(1), timeout=90)
        return self.client

    def key(self, combo):
        """`alt-shift-t`, `enter`, `ctrl-space`. Command is `alt` to this server."""
        self.screen().keyPress(combo)
        time.sleep(0.15)

    def type(self, text):
        screen = self.screen()
        for ch in text:
            if ch == "\n":
                screen.keyPress("enter")
            elif ch == " ":
                screen.keyPress("space")
            elif ch in SHIFTED or ch.isupper():
                # vncdotool's own `type` loses Shift on this server.
                screen.keyDown("shift")
                screen.keyPress(SHIFTED.get(ch, ch.lower()))
                screen.keyUp("shift")
            else:
                screen.keyPress(ch)
            time.sleep(0.02)

    def click(self, x, y):
        screen = self.screen()
        screen.mouseMove(x, y)
        time.sleep(0.2)
        screen.mousePress(1)
        time.sleep(0.3)
        # Parked out of the way: a pointer resting on a button hides its word from `read`, and a click where the pointer already rests is not
        # taken as one. A menu just opened stays open.
        screen.mouseMove(SCREEN[0] - 4, SCREEN[1] // 2)
        time.sleep(0.2)

    def shot(self, label="shot"):
        self.shots += 1
        path = self.folder / f"{self.shots:02d}-{label}.png"
        self.screen().captureScreen(str(path))
        return path

    def read(self, path):
        """The text on a screenshot: (text, centre x, centre y)."""
        lines = []
        for line in run([str(ocr_tool()), str(path)]).stdout.splitlines():
            box, text = line.split("\t", 1)
            x, y, w, h = map(int, box.split())
            x, y = x + w // 2, y + h // 2
            # The reader's quarters read a line again, sometimes only a part of it.
            if not any(abs(y - b) <= 6 and abs(x - a) <= 200 and text in seen for seen, a, b in lines):
                lines.append((text, x, y))
        return lines

    def find(self, *wanted, label="find"):
        """Where each wanted text shows on the screen now, else None. Spaces and case are ignored."""
        def squeeze(text):
            return re.sub(r"\s+", "", text.replace("\u2013", "-").replace("\u2014", "-")).lower()

        lines = self.read(self.shot(label))
        found = []
        for text in wanted:
            found.append(next(((x, y) for line, x, y in lines if squeeze(text) in squeeze(line)), None))
        return found

    def stop(self):
        if self.client:
            try:
                from vncdotool import api
                self.client.disconnect()
                api.shutdown()
            except Exception:
                pass
            self.client = None
        delete_vm(self.name, self.process)


def menu_icon(machine):
    """Where Varnick's menu bar icon is: the leftmost thing drawn among the status items. Read from one screenshot: comparing with one from before the
    launch reads the whole bar as changed when the wallpaper was drawn in between, and the click then lands on empty bar."""
    from PIL import Image

    # Right of the app's own menus, left of the clock.
    left = SCREEN[0] - 440
    bar = Image.open(machine.shot("menu-bar")).convert("L").crop((left, 4, SCREEN[0] - 170, 24))
    ground = collections.Counter(bar.getdata()).most_common(1)[0][0]
    drawn = [x for x in range(bar.width) if any(abs(bar.getpixel((x, y)) - ground) > 60 for y in range(bar.height))]
    if not drawn:
        return None
    end = next((a for a, b in zip(drawn, drawn[1:]) if b - a > 8), drawn[-1])
    return (left + (drawn[0] + end) // 2, 14)


def ocr_tool():
    source, binary = ROOT / "scripts" / "bed" / "ocr.swift", OUT / "ocr"
    if not binary.exists() or binary.stat().st_mtime < source.stat().st_mtime:
        OUT.mkdir(parents=True, exist_ok=True)
        run(["swiftc", "-O", str(source), "-o", str(binary)], timeout=900)
    return binary


# ---- the host: what `ps` and `lsof` showed of the Varnick in use, before and after -------------------------------------------------------
# Reported, never part of the result: the user may restart their Varnick or end a pane while a run goes on, and a pid and start time say
# nothing of what a process holds.

def host_snapshot():
    """This Mac's Varnick processes and zmx sessions, each by pid and start time. Reads `ps` and `lsof` only: nothing of them is touched or asked."""
    started, apps, sessions = {}, {}, {}
    for line in run(["ps", "-axo", "pid=,lstart=,command="]).stdout.splitlines():
        parts = line.split()
        if len(parts) < 7:
            continue
        pid, started[parts[0]], command = parts[0], " ".join(parts[1:6]), " ".join(parts[6:])
        if re.search(r"/Varnick$", command):
            apps[pid] = f"{started[pid]} {command}"
    # A session is the zmx process that holds its named socket. The clients that come and go, under the same names, hold none.
    listing = run(["lsof", "-n", "-P", "-a", "-u", str(os.getuid()), "-U", "-c", "zmx", "-F", "pn"], check=False, timeout=60).stdout
    pid = ""
    for line in listing.splitlines():
        if line.startswith("p"):
            pid = line[1:]
        elif re.match(r"n(/private)?/tmp/zmx-\d+/", line) and pid in started:
            sessions[f"{pid} {started[pid]}"] = line.split()[0].rsplit("/", 1)[1]
    return {"apps": apps, "sessions": sessions}


def host_report(before, after):
    gone = {name for key, name in before["sessions"].items() if key not in after["sessions"]}
    return {
        "varnick_before": before["apps"],
        "varnick_same_process": before["apps"] == after["apps"],
        "sessions_before": len(before["sessions"]),
        "sessions_after": len(after["sessions"]),
        "sessions_gone": sorted(gone),
    }


# ---- what a run costs -----------------------------------------------------------------------------------------------------------------

class Cost(threading.Thread):
    """Samples the host processes that are this machine: the Virtualization process holding its disk, and `tart run`."""

    def __init__(self, machine):
        super().__init__(daemon=True)
        self.machine, self.done = machine, threading.Event()
        self.peak_rss_mb = self.cpu_s = 0.0

    def run(self):
        disk = Path.home() / ".tart" / "vms" / self.machine.name / "disk.img"
        pids = []
        while not self.done.wait(5):
            try:
                if not pids:
                    pids = subprocess.run(["lsof", "-t", str(disk)], capture_output=True, text=True, timeout=30).stdout.split()
                    continue
                rows = subprocess.run(["ps", "-o", "rss=,time=", "-p", ",".join([*pids, str(self.machine.process.pid)])],
                                      capture_output=True, text=True, timeout=30).stdout.split("\n")
                rss = cpu = 0.0
                for row in filter(None, rows):
                    size, spent = row.split()
                    rss += int(size) / 1024
                    seconds = 0.0
                    for part in spent.split(":"):
                        seconds = seconds * 60 + float(part)
                    cpu += seconds
                self.peak_rss_mb, self.cpu_s = max(self.peak_rss_mb, rss), max(self.cpu_s, cpu)
            except (subprocess.SubprocessError, ValueError):
                pass


# ---- the base machine -----------------------------------------------------------------------------------------------------------------

def setup(again=False):
    """The base every run is cloned from: the pinned image, booted once, given the bed's key and quieted. Nothing of this account's goes in
    (no login, no key, no clipboard); the guest's password is the image's public one, so it stays on tart's NAT network."""
    sweep_stale()
    if BASE in vms() and KEY.exists() and not again:
        return
    KEY.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not KEY.exists():
        run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "varnick-bed", "-f", str(KEY)])
    name = f"varnick-bed-building-{os.getpid()}"
    print(f"bed: making the base machine {BASE} (the first time on a Mac, tart downloads about 28 GB)")
    run(["tart", "clone", IMAGE, name], timeout=7200)
    run(["tart", "set", name, "--cpu", CPUS, "--memory", MEMORY, "--display", f"{SCREEN[0]}x{SCREEN[1]}"])
    with tempfile.TemporaryDirectory() as folder:
        machine = Machine(name, folder)
        try:
            machine.boot()
            askpass = Path(folder) / "askpass"
            askpass.write_text("#!/bin/sh\necho admin\n")
            askpass.chmod(0o700)
            environment = {**os.environ, "SSH_ASKPASS": str(askpass), "SSH_ASKPASS_REQUIRE": "force"}
            public = KEY.with_suffix(".pub").read_text()
            install = ["ssh", *ssh_options(), "-o", "PubkeyAuthentication=no", f"admin@{machine.ip}",
                       "mkdir -p .ssh && chmod 700 .ssh && cat >> .ssh/authorized_keys"]
            wait_for("password SSH", lambda: run(install, check=False, env=environment, input=public, timeout=30).returncode == 0, 240, every=3,
                     error=BedError)
            machine.wait_desktop()
            # Spotlight's first index and update checks would share the guest with the app being measured; a saved Terminal window would open over it.
            machine.ssh("sudo mdutil -a -i off; sudo softwareupdate --schedule off; "
                        "defaults write com.apple.loginwindow TALLogoutSavesState -bool false; pkill -x Terminal; "
                        "rm -rf ~/Library/Saved\\ Application\\ State/com.apple.Terminal.savedState; sync", check=False)
            machine.ssh("sudo shutdown -h now", check=False)
            machine.process.wait(timeout=180)
            if BASE in vms():
                run(["tart", "delete", BASE])
            run(["tart", "rename", name, BASE])
        finally:
            machine.stop()
    print(f"bed: {BASE} is ready")


# ---- a run ----------------------------------------------------------------------------------------------------------------------------

class Bed:
    """A fresh machine with the given build in /Applications, the checks made against it, and what was measured."""

    def __init__(self, app):
        self.app = Path(app).resolve()
        if not (self.app / "Contents" / "MacOS" / "Varnick").exists():
            raise BedError(f"no app at {self.app}: make bed-app")
        self.nonce = "".join(secrets.choice("23456789") for _ in range(6))
        stamp = datetime.datetime.now().strftime("%m%d-%H%M%S")
        self.folder = OUT / "runs" / f"{stamp}-{os.getpid()}"
        self.folder.mkdir(parents=True)
        self.machine = Machine(f"varnick-bed-run-{os.getpid()}", self.folder)
        self.checks, self.times, self.numbers = [], {}, {}

    def check(self, name, ok, detail=""):
        self.checks.append({"check": name, "ok": bool(ok), "detail": detail})
        print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""), flush=True)
        if not ok:
            raise CheckFailed(name)

    def expect(self, name, probe, timeout=30, detail=""):
        """A check that waits for `probe` to answer truthy; a `CheckFailed` or timeout inside it is that check failing."""
        try:
            value = wait_for(name, probe, timeout)
        except CheckFailed as failure:
            self.check(name, False, str(failure))
        self.check(name, True, detail)
        return value

    def timed(self, name, started):
        self.times[name] = round(time.monotonic() - started, 1)

    def start(self):
        setup()
        ocr_tool()
        if shutil.disk_usage(Path.home()).free < 15e9:
            raise BedError("less than 15 GB free on the disk")
        started = time.monotonic()
        run(["tart", "clone", BASE, self.machine.name], timeout=600)
        run(["tart", "set", self.machine.name, "--cpu", CPUS, "--memory", MEMORY])
        self.timed("clone", started)
        started = time.monotonic()
        self.machine.boot()
        self.cost = Cost(self.machine)
        self.cost.start()
        self.machine.wait_desktop()
        self.timed("boot", started)
        started = time.monotonic()
        with tempfile.TemporaryDirectory() as folder:
            archive = Path(folder) / "Varnick.zip"
            # ditto: a plain zip breaks the signature.
            run(["ditto", "-c", "-k", "--keepParent", str(self.app), str(archive)])
            self.machine.copy_in(archive, "Varnick.zip")
        self.machine.ssh("ditto -x -k Varnick.zip /Applications/ && rm Varnick.zip", timeout=300)
        signed = self.machine.judged(f"codesign --verify --strict --deep {GUEST_APP}", timeout=300)
        self.check("its signature verifies", signed.returncode == 0, signed.stderr.strip()[-300:])
        self.timed("install", started)
        started = time.monotonic()
        self.machine.settle()
        self.timed("settle", started)

    def finish(self):
        machine = self.machine
        if machine.ip:
            try:
                machine.shot("end")
                machine.copy_out("Library/Logs/Varnick.log", self.folder / "Varnick.log")
                crashes = machine.ssh("cd ~/Library/Logs/DiagnosticReports 2>/dev/null && ls | grep -iE '^(Varnick|zmx|bun)' || true", check=False).stdout.split()
                self.numbers["crash_reports"] = crashes
                for crash in crashes:
                    machine.copy_out(f"Library/Logs/DiagnosticReports/{crash}", self.folder / crash)
            except Exception as error:
                print(f"bed: could not collect the guest's logs: {error}")
        if hasattr(self, "cost"):
            self.cost.done.set()
            self.numbers["host_vm_peak_rss_mb"] = round(self.cost.peak_rss_mb)
            self.numbers["host_vm_cpu_s"] = round(self.cost.cpu_s)
        machine.stop()


def built_from(app):
    """The commit the bundle says it was built from, and what in this checkout is newer than it: `smoke` runs whatever build is there."""
    info = app / "Contents" / "Info.plist"
    commit = plistlib.loads(info.read_bytes()).get("VarnickCommit", "")
    head = run(["git", "-C", str(ROOT), "rev-parse", "HEAD"]).stdout.strip()
    built = info.stat().st_mtime
    # -z: a path with a space or a quote comes as it is. A rename's old path follows its own entry and names no file.
    status = run(["git", "-C", str(ROOT), "status", "--porcelain", "-z", "--untracked-files=all", "--",
                  "Sources", "Packages", "PhonePage", "TextHelper", "apps", "Package.swift", "Info.plist", "Makefile"]).stdout
    edited = [path for path in (entry[3:] for entry in status.split("\0") if len(entry) > 3) if (ROOT / path).exists() and (ROOT / path).stat().st_mtime > built]
    stale = []
    if commit != head:
        stale.append(f"this checkout is at {head[:9]}")
    if edited:
        stale.append(f"changed since the build: {', '.join(edited[:3])}" + (f" and {len(edited) - 3} more" if len(edited) > 3 else ""))
    stamp = app / "Contents" / "Resources" / "build-stamp"
    dirty = stamp.exists() and "dirty=1" in stamp.read_text().split()
    return {"commit": commit, "uncommitted_changes": dirty, "built": datetime.datetime.fromtimestamp(built).isoformat(timespec="seconds"),
            "not_this_checkout": "; ".join(stale)}


def smoke(args):
    sys.dont_write_bytecode = True  # no __pycache__ beside the scripts
    import smoke as scenario

    before, started = host_snapshot(), time.monotonic()
    load = os.getloadavg()[0]
    bed = Bed(args.app)
    build = built_from(bed.app)

    def say_build():
        print(f"app: built {build['built']} from {build['commit'][:9] or 'an unknown commit'}" + (" with uncommitted changes" if build["uncommitted_changes"] else "")
              + (f". NOT this checkout as it is ({build['not_this_checkout']}): `make bed` builds first" if build["not_this_checkout"] else ""))

    say_build()
    status, reason = 0, ""
    try:
        bed.start()
        scenario.run(bed)
    except CheckFailed as failure:
        status, reason = 1, str(failure)
    except (BedError, subprocess.TimeoutExpired, KeyboardInterrupt, Exception) as error:  # noqa: B014 - every other failure is the bed's
        status, reason = 2, f"{type(error).__name__}: {error}"
        print(f"BED ERROR  {reason}")
    finally:
        bed.finish()
    host = host_report(before, host_snapshot())
    bed.times["total"] = round(time.monotonic() - started, 1)
    report = {
        "result": ["pass", "fail", "bed error"][status], "reason": reason, "app": str(bed.app), "build": build, "checks": bed.checks, "seconds": bed.times,
        "numbers": {**bed.numbers, "guest_cpus": int(CPUS), "guest_memory_mb": int(MEMORY), "host_load_before": round(load, 1)}, "host": host,
    }
    (bed.folder / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"\n{report['result'].upper()}  in {bed.times['total']} s; screenshots, logs and report.json in {bed.folder}")
    say_build()
    print(f"seconds: {json.dumps(bed.times)}")
    print(f"numbers: {json.dumps(report['numbers'])}")
    varnick = ("none was running" if not host["varnick_before"] else "the same process" if host["varnick_same_process"] else "NOT the same process")
    print(f"host (from ps and lsof, not part of the result): Varnick {varnick} {json.dumps(host['varnick_before'])}; "
          f"zmx sessions {host['sessions_before']} before, {host['sessions_after']} after, not there any more: {host['sessions_gone'] or 'none'}")
    return status


# ---- an open machine, to explore ------------------------------------------------------------------------------------------------------

UP = OUT / "up.json"


def up(args):
    if UP.exists():
        owner = int(json.loads(UP.read_text())["name"].rsplit("-", 1)[1])
        try:
            os.kill(owner, 0)
        except ProcessLookupError:
            UP.unlink()  # its holder died without cleaning up; `setup` deletes its machine
        else:
            raise BedError(f"a machine is already held ({UP}); `do down` ends it")
    bed = Bed(args.app)
    try:
        bed.start()
        bed.machine.ssh(f"open {GUEST_APP}")
        UP.write_text(json.dumps({"name": bed.machine.name, "ip": bed.machine.ip, "vnc": bed.machine.vnc_url, "folder": str(bed.folder)}))
        print("bed: ready. uv run scripts/bed/bed.py do shot | read | key <combo> | type <text> | click <x> <y> | ssh <command> | down", flush=True)
        while UP.exists() and bed.machine.process.poll() is None:
            time.sleep(1)
    finally:
        UP.unlink(missing_ok=True)
        bed.finish()


def do(args):
    if not UP.exists():
        raise BedError("no machine is held: run `bed.py up` in the background first")
    held = json.loads(UP.read_text())
    if args.action == "down":
        UP.unlink()
        return
    machine = Machine(held["name"], held["folder"])
    machine.ip, machine.vnc_url = held["ip"], held["vnc"]
    machine.shots = len(list(Path(held["folder"]).glob("*.png")))
    words = args.words
    try:
        if args.action == "shot":
            print(machine.shot("do"))
        elif args.action == "read":
            path = machine.shot("do")
            print(path)
            for text, x, y in machine.read(path):
                print(f"{x:5d} {y:4d}  {text}")
        elif args.action == "key":
            for combo in words:
                machine.key(combo)
        elif args.action == "type":
            machine.type(" ".join(words).replace("\\n", "\n"))
        elif args.action == "click":
            machine.click(int(words[0]), int(words[1]))
        elif args.action == "ssh":
            done = machine.ssh(" ".join(words), check=False)
            print(done.stdout + done.stderr, end="")
    finally:
        if machine.client:
            from vncdotool import api
            machine.client.disconnect()
            api.shutdown()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("setup").add_argument("--again", action="store_true")
    for name in ("smoke", "up"):
        commands.add_parser(name).add_argument("--app", default=str(ROOT / ".build" / "app" / "Varnick.app"))
    acting = commands.add_parser("do")
    acting.add_argument("action", choices=["shot", "read", "key", "type", "click", "ssh", "down"])
    acting.add_argument("words", nargs=argparse.REMAINDER)
    args = parser.parse_args()

    # A TERM or a hangup unwinds as ^C does, so the machine is deleted.
    for number in (signal.SIGTERM, signal.SIGHUP):
        # One the caller set to be ignored stays ignored: `nohup` keeps a held machine up past its terminal.
        if signal.getsignal(number) != signal.SIG_IGN:
            signal.signal(number, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()))
    try:
        if args.command == "setup":
            setup(args.again)
        elif args.command == "smoke":
            return smoke(args)
        elif args.command == "up":
            up(args)
        else:
            do(args)
    except (BedError, subprocess.TimeoutExpired) as error:
        print(f"error: bed: {error}", file=sys.stderr)
        return 2
    except CheckFailed:
        return 1  # the check has printed itself
    return 0


if __name__ == "__main__":
    # `smoke` imports the scenario, which imports this file by name: run as a script it is `__main__`, so name it too.
    sys.modules.setdefault("bed", sys.modules[__name__])
    sys.exit(main())
