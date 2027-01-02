#!/usr/bin/env python3
"""Runs the program of sync.lyr as the app does, on the Mac that pretend_mac.c plays.

sync.sh builds that and calls this. Each test has a Mac of its own, and they run side by side.
Usage: tests/sync.py PROGRAM [NAME...]
"""
import ctypes
import json
import mmap
import os
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor

program, names = os.path.abspath(sys.argv[1]), sys.argv[2:]
# The real one would change the real displays. pretend_build.sh makes one that cannot reach them.
needs = subprocess.run(["nm", "-u", program], capture_output=True, text=True, check=True).stdout
if "IOAVService" in needs or "DisplayServices" in needs:
    sys.exit("sync.py: this program could reach a real display")


class Sent(ctypes.Structure):  # as in pretend_mac.h
    _fields_ = [("at", ctypes.c_double), ("value", ctypes.c_uint32), ("replies", ctypes.c_uint32)]


class Monitor(ctypes.Structure):
    _fields_ = [(name, ctypes.c_uint32) for name in "is_there answers takes hangs value max reads sends era serial".split()]
    _fields_ += [("name", ctypes.c_char * 32), ("sent", Sent * 4096)]


class Mac(ctypes.Structure):
    _fields_ = [(name, ctypes.c_double) for name in "nits headroom slider".split()]
    _fields_ += [(name, ctypes.c_uint32) for name in "slides is_lid_open is_restless wrong".split()] + [("monitors", Monitor * 8)]


class Run:
    """The program and its Mac, which has a Dell at 30 and 200 nits, so the Dell should get 50."""

    def __init__(self, *arguments, settings="nits 0 0 0 0", wrapper=()):
        self.file = tempfile.NamedTemporaryFile()
        self.file.truncate(ctypes.sizeof(Mac))
        self.mac = Mac.from_buffer(mmap.mmap(self.file.fileno(), ctypes.sizeof(Mac)))
        self.mac.headroom, self.mac.is_lid_open = 2, 1
        self.shines(0.5)
        self.monitors = self.mac.monitors[:]
        self.dell, self.other = self.monitors[:2]
        self.plug(self.dell, b"DELL U2723QX", 30)
        self.settings, self.status, self.ended = settings, {}, threading.Event()
        self.asked, self.answers, self.said = [], True, 0
        self.process = subprocess.Popen(
            [*wrapper, program, *arguments], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
            env={**os.environ, "PRETEND_MAC": self.file.name})
        threading.Thread(target=self.read, daemon=True).start()

    def plug(self, monitor, name, value, serial=None):
        monitor.name, monitor.value, monitor.max = name, value, 100
        monitor.serial = serial if serial is not None else 4711 + sum(one.is_there for one in self.monitors)
        monitor.is_there = monitor.answers = monitor.takes = 1

    def read(self):
        for line in self.process.stdout:
            what, _, rest = line.decode().rstrip("\n").partition(" ")
            if what == "status":
                self.status = json.loads(rest)
                self.said += 1
            elif what == "settings":
                self.key = rest.split(" ")[0]
                self.asked.append(self.key)
                if self.answers:
                    self.say(f"settings {self.key} {self.settings}")
        self.ended.set()

    def say(self, *lines):
        self.process.stdin.write("".join(line + "\n" for line in lines).encode())

    def set(self, settings, key=None):
        """Bright and Dark by nits, then by percentage, after the one that counts."""
        self.say(f"settings {key or self.key} {settings}")

    def shines(self, slider):
        """The built-in display is moved by something else than the program."""
        self.mac.slider, self.mac.nits = slider, slider * 400

    def slide(self, value, who=None):
        who = who or self.status["monitors"][0]["id"]
        self.say(f"slide monitor {value} {who}")

    def until(self, what, is_true):
        end = time.monotonic() + 60  # Only for a program that never does it.
        while not is_true():
            assert time.monotonic() < end and self.process.poll() is None, \
                f"waited until {what}: {self.status}, ended {self.process.poll()}, it has {self.dell.value}"
            time.sleep(0.01)

    def shows(self, value, monitor=None):
        monitor = monitor or self.dell
        self.until(f"{monitor.name} shows {value}", lambda: monitor.value == value)

    def of(self, monitor):
        """What the status says about this monitor."""
        port = f"@dispext{1 + 9 * self.monitors.index(monitor)}"
        return next((one for one in self.status.get("monitors", []) if one["id"].endswith(port)), {})

    def says(self, monitor, **what):
        """The status says this about it. None is for what it does not say."""
        self.until(f"{monitor.name} has {what}",
                   lambda: self.of(monitor) and all(self.of(monitor).get(name) == value for name, value in what.items()))

    @property
    def values(self):
        """All that was sent to the Dell so far."""
        return self.sent_to(self.dell)

    def sent_to(self, monitor):
        return [sent.value for sent in monitor.sent[:monitor.sends // 2]]

    def settles(self, value):
        """It shows the value, and the request came twice and was read back."""
        self.shows(value)
        time.sleep(1)

    def tells(self, what, is_true):
        self.until(what, lambda: bool(self.status.get("monitors")) and is_true(self.status["monitors"][0]))

    def problem(self, name):
        self.tells(name or "no problem", lambda monitor: monitor.get("problem") == name)

    def quiet(self, seconds):
        """Nothing is asked and nothing is sent for that long."""
        before = [(m.reads, m.sends) for m in self.monitors]
        time.sleep(seconds)
        assert before == [(m.reads, m.sends) for m in self.monitors], "it asks or sends"

    def ends(self, status):
        found = self.process.wait(60)
        assert found == status, f"it ends with {found}"


def follows():
    run = Run()
    run.quiet(0.5)  # Before the app says anything.
    run.say("sync on", "panel on")
    run.shows(50)
    run.mac.nits = 100
    run.shows(25)
    run.tells("its status", lambda monitor: monitor["value"] == 25)
    assert run.status["syncOn"] and run.status["nits"] == 100 and run.status["monitors"][0]["maxValue"] == 100
    run.set("nits 0.000000 20.000000 0.000000 0.000000")  # as the app writes it
    run.shows(40)  # 25 % and three quarters of the 20 at the dark end.
    run.set("nits 0 -20 0 0")
    run.shows(10)
    return run


def numbers_only_while_somebody_looks():
    run = Run()
    run.say("sync on")
    run.settles(50)
    said = run.said
    for n in range(10):
        run.shines(0.52 + n / 50)
        time.sleep(0.1)
    run.settles(70)
    assert run.said == said, "it tells each brightness while the panel is closed"
    run.say("sync on")  # The app takes no status from before that.
    run.until("it has read that", lambda: run.status["lines"] == 3)
    assert run.status["nits"] == 280
    run.settles(70)
    run.say("panel on")
    run.shines(0.25)
    run.tells("its value", lambda monitor: monitor.get("value") == 25 and run.status["nits"] == 100)
    run.say("panel off")
    run.until("it has read that", lambda: run.status["lines"] == 5)
    said = run.said
    run.shines(0.5)
    run.settles(50)
    assert run.said == said
    run.mac.is_lid_open = 0  # That is more than a number.
    run.until("it is off", lambda: run.status.get("problem") == "builtInOff")
    return run


def other_maximum():
    run = Run()
    run.dell.max = 600
    run.say("sync on")
    run.shows(300)
    run.mac.nits = 198.4  # 49.6 %, which would be 300 too if it was rounded before.
    run.shows(298)
    run.mac.nits = 400
    run.shows(600)
    return run


def by_percentage():
    """It goes by the slider, with the other Bright and Dark, and the nits alone change nothing."""
    run = Run(settings="percent -20 0 0 10")
    run.dell.max, run.dell.value = 255, 83
    run.mac.slider = 0.25  # 32.5 %, so 83.
    run.say("sync on")
    run.until("its status", lambda: run.status.get("nits") == 200 and "value" in run.status["monitors"][0])
    run.mac.nits = 100
    time.sleep(1)
    assert run.values == []
    run.mac.slider = 0.5
    run.settles(140)
    assert run.values == [140]
    run.set("nits -20 0 0 10")  # 25 % less a quarter of the 20.
    run.settles(51)
    run.set("percent -20 0 0 25")
    run.mac.slider = 0
    run.shows(64)  # Dark, with its light still on.
    run.mac.slider = 1
    run.shows(255)
    return run


def unknown_model():
    """It goes by percentage, whatever its settings say."""
    run = Run(settings="nits -20 0 0 10")
    run.plug(run.dell, b"LG ULTRAFINE", 83)
    run.dell.max = 255
    run.mac.slider = 0.25
    run.say("sync on")
    run.until("its status", lambda: run.status.get("nits") == 200 and "value" in run.status["monitors"][0])
    run.mac.nits = 100
    run.set("nits 40 20 0 10")
    time.sleep(1)
    assert run.values == [] and "problem" not in run.status["monitors"][0]
    run.mac.slider = 0.5
    run.settles(140)
    assert run.values == [140]
    return run


def no_slider():
    """The display is on and does not say where its slider is. Only what goes by that has to wait."""
    run = Run()
    run.say("sync on", "panel on")
    run.settles(50)
    run.mac.slider = -1
    run.until("its slider is gone", lambda: "builtInPercent" not in run.status)
    run.mac.nits = 100
    run.shows(25)
    assert "problem" not in run.status
    run.set("percent 0 0 0 0")
    run.until("it is off", lambda: run.status.get("problem") == "builtInOff")
    before = run.values
    run.mac.nits = 300
    time.sleep(1.5)  # What was sent last is no longer on its way.
    run.dell.value = 40  # With its buttons, so it is read before something is sent.
    time.sleep(0.5)
    assert run.values == before
    reads = run.dell.reads
    run.say("panel off")
    run.mac.slider = 0.4
    run.until("it is back", lambda: "problem" not in run.status)
    time.sleep(0.5)
    assert run.values == before and run.dell.reads > reads
    run.mac.slider = 0.6
    run.shows(60)
    return run


def unreadable_settings():
    """A monitor is left alone then, and the app is not asked again and again."""
    run = Run(settings="nits 10 bad 0 0")
    run.say("sync on", "panel on")
    run.until("it is there", lambda: run.status.get("monitors"))
    for settings in "nits 0 0", "percent", "other 0 0 0 0", "percent 0 0 0", "percent 0 0 0 x":
        run.set(settings)
        run.quiet(0.3)
    run.say(f"settings {run.key}")
    run.quiet(0.3)
    assert len(run.asked) == 1 and "value" not in run.status["monitors"][0] and run.dell.reads == 0
    run.set("nits 0 0 0 0")
    run.shows(50)
    run.problem(None)
    return run


def only_reads():
    """Without sync, and with no-write."""
    run = Run()
    run.say("panel on")
    run.tells("its value", lambda monitor: monitor.get("value") == 30)
    run.dell.value = 31
    run.tells("its new value", lambda monitor: monitor["value"] == 31)
    run.say("panel off")
    time.sleep(0.5)
    run.quiet(1)
    run.dell.answers = 2
    run.say("panel on")
    run.problem("noAnswer")
    run.say("panel off")
    time.sleep(0.5)
    run.quiet(2.5)  # It would be asked again after 2 s.
    assert run.dell.sends == 0
    return run


def no_write():
    run = Run("no-write")
    run.say("sync on", "panel on")
    run.tells("its value", lambda monitor: monitor.get("value") == 30)
    run.mac.nits = 300
    run.until("its nits", lambda: run.status["nits"] == 300)
    time.sleep(1)
    assert run.dell.sends == 0
    return run


def hangs():
    run = Run()
    run.say("sync on")
    run.shows(50)
    run.dell.hangs = 1
    run.mac.nits = 100
    run.ends(-14)  # SIGALRM
    return run


def lines_in_parts():
    run = Run()
    run.say("panel on")
    run.tells("its value", lambda monitor: monitor.get("value") == 30)
    for part in ("sy", "nc o", "ff\npanel off\nsync", " on\npan"):
        run.process.stdin.write(part.encode())
        time.sleep(0.1)
    run.shows(50)
    run.until("it has read them", lambda: run.status["lines"] == 5)  # With the one that has the settings.
    return run


def comes_and_goes():
    run = Run()
    run.say("sync on")
    run.shows(50)
    run.dell.is_there = 0
    run.say("displays")
    run.until("it is gone", lambda: run.status.get("problem") == "notConnected")
    run.plug(run.dell, b"DELL U2723QX", 10)
    run.say("displays")
    run.shows(50)
    run.dell.answers = 0
    run.mac.nits = 100
    run.problem("noAnswer")
    run.dell.answers = 1
    run.shows(25)
    run.problem(None)
    return run


def every_other_reply():
    """One broken reply is no trouble, since it is asked again."""
    run = Run()
    run.dell.answers = 3
    run.say("sync on")
    run.says(run.dell, value=50, problem=None)
    run.mac.nits = 100
    run.settles(25)
    assert run.values == [50, 25] and run.said <= 2
    return run


def connects_again():
    """macOS has made a new connection, and the display is the same."""
    run = Run()
    run.say("sync on")
    run.settles(50)
    run.dell.era += 1
    run.mac.nits = 100
    run.shows(25)
    run.problem(None)
    return run


def swapped():
    """Another monitor on the same port, and macOS has not said so yet."""
    run = Run()
    run.say("sync on")
    run.settles(50)
    run.answers = False
    before = run.dell.sends, run.dell.reads
    run.dell.name = b"LG ULTRAFINE"
    run.mac.nits = 100
    run.until("it asks for the settings", lambda: len(run.asked) > 1)
    time.sleep(0.5)
    assert before == (run.dell.sends, run.dell.reads), "it asks or sets the other one"
    run.set("nits 0 0 0 -20")
    run.shows(40)
    return run


def all_lines_first():
    """It does not act on an old line while newer ones wait, also if there are many."""
    run = Run()
    run.say("panel on")
    run.tells("its value", lambda monitor: monitor.get("value") == 30)
    run.say("sync on", *[f"settings {run.key} nits {n % 40} 0 0 0" for n in range(1000)], "sync off")
    run.until("it has read them", lambda: run.status["lines"] == 1004)
    assert run.dell.sends == 0
    return run


# In place of the app, so that it can be killed without an end of the program's input.
stand_in = [sys.executable, "-c", "import subprocess, sys; subprocess.Popen(sys.argv[1:]).wait()"]


def app_dies():
    """The app is killed, and the program has not noticed the end of its input yet."""
    run = Run(wrapper=stand_in)
    run.say("sync on")
    run.settles(50)
    run.process.kill()
    run.process.wait()
    sends = run.dell.sends
    run.mac.nits = 100
    assert run.ended.wait(60), "it goes on without the app"
    assert run.dell.sends == sends, "it sends without the app"
    return run


def app_dies_while_it_asks():
    run = Run(wrapper=stand_in)
    run.dell.answers = 2
    run.say("sync on")
    run.problem("noAnswer")
    reads = run.dell.reads
    run.until("it asks again", lambda: run.dell.reads > reads)
    run.process.kill()
    run.process.wait()
    reads = run.dell.reads
    assert run.ended.wait(60), "it goes on without the app"
    assert run.dell.reads <= reads + 1, "it asks without the app"
    return run


def sleeps():
    run = Run()
    run.say("sync on")
    run.shows(50)
    run.say("sleep")
    time.sleep(1)
    run.mac.nits = 100
    run.quiet(1)
    run.say("wake")
    run.quiet(1)  # Monitors need a moment.
    run.shows(25)
    return run


def lid_closed():
    run = Run()
    run.say("sync on")
    run.shows(50)
    run.mac.is_lid_open = 0
    run.until("it is off", lambda: run.status.get("problem") == "builtInOff")
    sends = run.dell.sends
    run.mac.nits = 100
    time.sleep(1)
    assert run.dell.sends == sends
    run.mac.is_lid_open = 1
    run.shows(25)
    return run


def gives_way():
    run = Run()
    run.say("sync on", "panel on")
    run.shows(50)
    time.sleep(1.5)
    run.dell.value = 80
    run.shows(50)  # It may have been the buttons of the monitor.
    time.sleep(1.5)
    run.dell.value = 80
    run.problem("conflict")
    run.until("sync is off", lambda: not run.status["syncOn"])
    sends = run.dell.sends
    run.mac.nits = 100
    time.sleep(1)
    assert run.dell.sends == sends and run.dell.value == run.status["monitors"][0]["value"] == 80
    run.say("sync on")
    run.shows(25)
    run.problem(None)
    return run


def two_at_once():
    """Each by its own mode, with its own settings. Only the one by percentage needs the slider."""
    run = Run()
    run.plug(run.other, b"LG ULTRAFINE", 10)  # By percentage, since this model is not known.
    run.mac.slider = 0.6
    run.say("sync on", "panel on")
    run.shows(50)
    run.says(run.other, value=60)
    run.set("nits 20 0 -20 0", run.of(run.other)["settingsKey"])
    run.shows(48, run.other)  # Of the 20, as much as it is bright.
    run.mac.slider = 0.5
    run.shows(40, run.other)
    run.mac.nits = 100
    run.shows(25)
    run.says(run.dell, value=25, problem=None)
    run.says(run.other, value=40, problem=None)
    assert run.values == [50, 25] and run.sent_to(run.other) == [60, 48, 40]
    run.mac.slider = -1
    run.until("something is missing", lambda: run.status.get("problem") == "builtInOff")
    run.mac.nits = 200
    run.settles(50)
    assert run.other.value == 40
    run.other.is_there = 0
    run.say("displays")
    run.until("nothing is missing", lambda: len(run.status["monitors"]) == 1 and "problem" not in run.status)
    run.plug(run.other, b"LG ULTRAFINE", 10)
    run.dell.is_there = 0
    run.mac.slider = 0.8
    run.say("displays")
    run.shows(64, run.other)
    return run


def one_is_silent():
    """It does not hold up the other one, which gets each new value while the silent one is asked."""
    run = Run()
    run.plug(run.other, b"DELL U2723QE", 40)
    run.other.answers = 2
    run.mac.is_restless = 1
    run.say("sync on", "panel on")
    run.says(run.other, problem="noAnswer")
    run.until("it was asked three times, with four tries each", lambda: run.other.reads >= 12)
    run.mac.is_restless = 0
    sent = run.dell.sent[:run.dell.sends // 2]
    most = max(b.replies - a.replies for a, b in zip(sent, sent[1:]))
    assert len(sent) > 20 and most <= 3, f"{len(sent)} values, and up to {most} replies from one to the next"
    assert run.status["syncOn"] and "problem" not in run.of(run.dell) and run.other.sends == 0
    run.mac.nits = 100
    run.shows(25)
    run.other.answers = 1
    run.shows(25, run.other)
    run.says(run.other, value=25, problem=None)
    return run


def one_gives_way():
    """Only that one is left alone. Sync goes off once all that are there are. The app hears of it with the panel closed too."""
    run = Run()
    run.plug(run.other, b"DELL U2723QE", 40)

    def changes(monitor, until):
        for value in 80, 81:
            time.sleep(1.5)
            monitor.value = value
            if value == 80:
                run.shows(until, monitor)
        run.says(monitor, problem="conflict", value=81)

    run.say("sync on")
    run.shows(50)
    run.shows(50, run.other)
    changes(run.other, 50)
    before = run.other.sends
    run.mac.nits = 100
    run.shows(25)
    run.dell.is_there = 0  # The only one that is left is that one. But nothing has happened to it now.
    run.say("displays")
    run.until("it is gone", lambda: len(run.status["monitors"]) == 1)
    time.sleep(0.5)
    run.plug(run.dell, b"DELL U2723QX", 10, serial=4711)
    run.say("displays")
    run.shows(25)
    run.says(run.other, problem="conflict", value=81)
    assert run.status["syncOn"] and run.other.sends == before
    run.say("sync on")
    run.shows(25, run.other)
    run.says(run.other, problem=None)
    changes(run.dell, 25)
    assert run.status["syncOn"]
    changes(run.other, 25)
    run.until("sync is off", lambda: not run.status["syncOn"])
    assert run.of(run.dell)["problem"] == run.of(run.other)["problem"] == "conflict"
    return run


def stays_left_alone():
    """The app says after a restart which one it was. It may not have been found yet."""
    run = Run()
    run.plug(run.other, b"DELL U2723QE", 40)
    run.say("panel on")
    run.says(run.other, value=40)
    other = run.of(run.other)["id"]
    run.say("sync on", f"left {other}")
    run.shows(50)
    run.says(run.other, problem="conflict", value=40)
    next = Run()
    next.plug(next.other, b"DELL U2723QE", 40)
    next.say("sync on", f"left {other}", "left another")
    next.shows(50)
    next.says(next.other, problem="conflict", value=40)
    assert run.other.sends == next.other.sends == 0 and next.status["syncOn"]
    next.say("sync on")
    next.shows(50, next.other)
    last = Run()  # It was the only one, so sync had gone off.
    last.plug(last.other, b"DELL U2723QE", 40)
    last.say(f"left {other}", "panel on")
    last.says(last.other, problem="conflict", value=40)
    return next


def two_of_one_model():
    """Without a serial number they share their settings, and each is still one of its own."""
    run = Run()
    run.plug(run.dell, b"DELL U2723QX", 30, serial=0)
    run.plug(run.other, b"DELL U2723QX", 40, serial=0)
    run.say("panel on")
    run.says(run.dell, value=30)
    run.says(run.other, value=40)
    assert len(run.asked) == 1 and run.of(run.dell)["settingsKey"] == run.of(run.other)["settingsKey"]
    run.slide(70, run.of(run.other)["id"])
    run.shows(70, run.other)
    time.sleep(0.5)
    assert run.dell.sends == 0
    run.say("sync on")
    run.shows(50)
    run.shows(50, run.other)
    run.set("nits 0 20 0 0")
    run.shows(60)
    run.shows(60, run.other)
    return run


def another_place():
    """A monitor goes to another port, while another one comes to its old one."""
    run = Run()
    run.say("sync on", "panel on")
    run.shows(50)
    run.set("nits 0 20 0 0")
    run.shows(60)
    run.dell.is_there = 0
    third = run.monitors[2]
    run.plug(third, b"DELL U2723QX", 10, serial=4711)
    run.plug(run.dell, b"DELL U2723QX", 20, serial=4712)
    run.say("displays")
    run.says(third, value=60)
    run.says(run.dell, value=50)
    assert len(set(run.asked)) == 2 and run.of(third)["settingsKey"] != run.of(run.dell)["settingsKey"]
    return run


def eight():
    run = Run()
    for n, monitor in enumerate(run.monitors):
        run.plug(monitor, b"DELL U2723QE" if n % 2 else b"LG ULTRAFINE", 5 + n)
    run.mac.slider = 0.7
    run.say("sync on", "panel on")
    for nits, slider in (200, 0.7), (100, 0.3):
        run.mac.nits, run.mac.slider = nits, slider
        for n, monitor in enumerate(run.monitors):
            run.says(monitor, value=nits // 4 if n % 2 else round(slider * 100), problem=None)
    assert len(run.status["monitors"]) == 8 and all(len(run.sent_to(one)) == 2 for one in run.monitors)
    return run


def two_sliders():
    """Each monitor follows its own, and one of them has to be asked twice each time."""
    run = Run()
    run.dell.answers = 3
    run.plug(run.other, b"LG ULTRAFINE", 90)
    run.say("panel on")
    run.says(run.dell, value=30)
    run.says(run.other, value=90)
    dell, other = run.of(run.dell)["id"], run.of(run.other)["id"]
    for n in range(40):
        run.slide(n, dell)
        run.slide(100 - n, other)
        time.sleep(0.02)
    run.shows(39)
    run.shows(61, run.other)
    time.sleep(0.2)  # The request comes twice.
    for values in run.values, [100 - value for value in run.sent_to(run.other)]:
        assert len(values) > 2 and values == sorted(values) and values[-1] == 39, f"it does not follow its slider: {values}"
    # Right after the panel opens, before they were asked again. It still shows them where they were.
    run.say("panel off")
    time.sleep(1.5)  # What was sent last is no longer on its way.
    run.dell.value = 45
    run.say("panel on", f"slide monitor 45 {dell}", f"slide monitor 46 {other}")
    sends = run.dell.sends
    run.shows(46, run.other)
    time.sleep(0.5)
    assert run.dell.value == 45 and run.dell.sends == sends, "it sends what the monitor shows already"
    # Without sync they count at once, also after it was on.
    run.say("sync on")
    run.shows(50)
    run.shows(50, run.other)
    run.say("sync off", f"slide monitor 10 {dell}", f"slide monitor 11 {other}")
    run.shows(10)
    run.shows(11, run.other)
    return run


def newcomer():
    """One that comes before the other in the list, whose settings come late. The other one does not wait for it."""
    run = Run()
    run.say("sync on")
    run.settles(50)
    run.answers = False
    run.plug(run.other, b"DELL U2723QE", 40)
    run.say("displays")
    run.until("it asks for the settings", lambda: len(run.asked) > 1)
    run.mac.nits = 100
    run.settles(25)
    assert run.other.reads == 0
    run.set("nits 0 0 0 0", run.asked[1])
    run.shows(25, run.other)
    assert run.values == [50, 25]
    return run


def starts_with_the_lid_closed():
    run = Run()
    run.mac.is_lid_open = 0
    run.say("sync on", "panel on")
    run.says(run.dell, value=30)
    assert run.status["problem"] == "builtInOff" and run.dell.sends == 0
    run.mac.is_lid_open = 1
    run.shows(50)
    return run


def slides_built_in():
    run = Run()
    run.say("sync on")
    run.settles(50)
    assert "builtInPercent" not in run.status  # Nobody looks at it, and reading it costs.
    run.say("panel on", "slide built-in 2500")
    run.shows(25)
    run.until("its percentage", lambda: run.status.get("builtInPercent") == 25)
    assert run.mac.slides == 1 and run.mac.slider == 0.25
    run.say(*[f"slide built-in {n}" for n in range(2500, 7500, 50)], "slide built-in 7530")
    run.shows(75)
    run.until("its percentage", lambda: run.status["builtInPercent"] == 75)
    run.say("slide built-in 0")  # Dark, but not off.
    run.until("it is dark", lambda: run.status["builtInPercent"] == 0 and run.status["problem"] == "builtInOff")
    run.say("slide built-in 5000", "slide built-in 10001", "slide built-in -1", "slide built-in", "slide built-in x")
    run.shows(50)
    assert run.mac.slider == 0.5
    return run


def slides_nothing_that_is_off():
    run = Run()
    run.say("sync on", "panel on")
    run.settles(50)
    run.mac.is_lid_open = 0
    run.say("slide built-in 2500")
    run.until("it is off", lambda: run.status.get("problem") == "builtInOff" and "builtInPercent" not in run.status)
    run.mac.is_lid_open = 1
    run.until("it is back", lambda: run.status.get("builtInPercent") == 50)
    run.say("sleep", "slide built-in 2500", "wake")
    run.until("it has read them", lambda: run.status["lines"] == 7)
    assert run.mac.slides == 0 and run.mac.slider == 0.5
    return run


def no_write_slides():
    run = Run("no-write")
    run.say("panel on")
    run.tells("its value", lambda monitor: monitor.get("value") == 30)
    run.slide(60)
    run.say("slide built-in 2500")
    run.until("it has read them", lambda: run.status["lines"] == 4)
    time.sleep(0.5)
    assert run.dell.sends == run.mac.slides == 0 and run.status["monitors"][0]["value"] == 30
    return run


def slides_monitor():
    run = Run()
    run.say("panel on")
    run.tells("its value", lambda monitor: monitor.get("value") == 30)
    run.slide(60)
    run.shows(60)
    for value in range(51, 91):  # A drag, and the panel closes before its end is sent.
        run.slide(value)
        time.sleep(0.02)
    run.say("panel off")
    run.shows(90)
    values = run.values
    assert len(values) > 3 and values[1:] == sorted(values[1:]), f"the monitor does not follow the slider: {values}"
    time.sleep(0.3)
    run.quiet(1)
    run.say("panel on")
    run.dell.value = 20  # With its buttons, which is no conflict.
    run.tells("its new value", lambda monitor: monitor["value"] == 20 and "problem" not in monitor)
    run.slide(300)
    run.settles(100)
    before = run.dell.sends
    lines = run.status["lines"]
    run.slide(40, "another")
    run.say("slide monitor 40", "slide monitor x y", "slide monitor", "slide")
    run.until("it has read them", lambda: run.status["lines"] == lines + 5)
    time.sleep(0.5)
    assert run.dell.sends == before
    run.say("sync on")
    run.shows(50)
    run.slide(40)  # With sync on, sync would undo it.
    time.sleep(1)
    assert run.dell.sends == before + 2 and run.dell.value == 50 and run.status["syncOn"]
    return run


def no_slider_above_its_maximum():
    run = Run()
    run.dell.value = 120
    run.say("panel on")
    run.problem("aboveMaximum")
    assert run.status["monitors"][0]["value"] == 120
    run.slide(40)
    time.sleep(0.5)
    assert run.dell.sends == 0
    return run


def owner_only():
    """Without the light sensor, only what the owner does counts."""
    run = Run()
    run.say("sensor off", "sync on", "panel on")
    run.settles(50)
    for n in range(20):  # The sensor, and macOS reports that.
        run.shines(0.5 + n / 100)
        run.say("reported")
        time.sleep(0.15)
    assert run.dell.value == 50 and run.status["nits"] > 250
    run.say("owner moves")
    run.shines(0.25)
    run.shows(25)
    run.say("reported", "owner done")
    time.sleep(0.6)
    run.shines(0.3)
    run.say("reported")
    time.sleep(1)
    assert run.dell.value == 25
    run.say("slide built-in 4000")
    run.shows(40)
    run.say("sensor on")
    run.shines(0.6)
    run.shows(60)
    assert run.status["canTellUserChanges"]
    return run


def owner_only_by_percentage():
    """What the owner did last counts also for a mode that comes later."""
    run = Run(settings="nits 0 0 0 -10")
    run.say("sensor off", "sync on")
    run.settles(50)
    run.say("owner moves")
    run.shines(0.4)
    run.shows(40)
    run.say("reported", "owner done")
    time.sleep(0.6)
    run.shines(0.7)
    run.say("reported")
    time.sleep(0.6)
    run.set("percent 0 0 0 -10")
    run.settles(34)
    run.say("owner moves")
    run.shines(0.8)
    run.settles(78)
    assert run.values == [50, 40, 34, 78]
    return run


def macos_keeps_quiet():
    """It changes the brightness and does not say so, so all of it is followed."""
    run = Run()
    run.say("sensor off", "sync on")
    run.settles(50)
    run.shines(0.6)
    time.sleep(3)
    assert run.dell.value == 50 and run.status["canTellUserChanges"]
    run.shines(0.7)
    run.shows(70)
    run.until("it says so", lambda: not run.status["canTellUserChanges"])
    run.say("sensor off")
    run.shines(0.2)
    run.shows(20)
    return run


def comes_back():
    """After wake it waits until the brightness of the built-in display stands still."""
    run = Run()
    run.say("sensor off", "sync on")
    run.settles(50)
    run.say("sleep", "wake")
    for n in range(8):
        run.shines(0.1 + n / 20)
        run.say("reported")
        time.sleep(0.5)
    assert run.dell.value == 50
    run.shows(45)
    return run


def nobody_reads():
    run = Run()
    run.say("sync on")
    run.shows(50)
    other = Run()
    other.process.stdout.close()
    other.say("sync on")
    other.ends(1)
    return run


def check(test):
    try:
        run = test()
        if run.process.poll() is None:
            run.process.stdin.close()  # The app is gone.
            run.ends(0)
        assert run.mac.wrong == 0, "it sent something that is no request for the brightness"
        for monitor in run.mac.monitors:
            times = [sent.at for sent in monitor.sent[:monitor.sends // 2]]
            assert all(b - a >= 0.15 for a, b in zip(times, times[1:])), "less than 150 ms between two values"
        return True
    except Exception as error:
        print(f"FAIL {test.__name__}: {type(error).__name__}: {error}")
        return False


tests = [follows, numbers_only_while_somebody_looks, other_maximum, by_percentage, unknown_model, no_slider, unreadable_settings, only_reads, no_write, hangs, lines_in_parts, all_lines_first, comes_and_goes,
         connects_again, swapped, sleeps, lid_closed, starts_with_the_lid_closed, gives_way, two_at_once, one_is_silent, one_gives_way, stays_left_alone,
         two_of_one_model, another_place, eight, two_sliders, newcomer, every_other_reply, nobody_reads, app_dies,
         app_dies_while_it_asks, slides_built_in, slides_nothing_that_is_off, no_write_slides, slides_monitor,
         no_slider_above_its_maximum, owner_only, owner_only_by_percentage, macos_keeps_quiet, comes_back]
tests = [test for test in tests if not names or test.__name__ in names]
with ThreadPoolExecutor(len(tests)) as pool:
    fine = list(pool.map(check, tests))
print(f"{sum(fine)} of {len(fine)} runs are as they should be")
sys.exit(not all(fine))
