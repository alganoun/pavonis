#!/usr/bin/env python3
"""Loses the core 20 times under a real window: 10 cut connections, 5 restarts of the core, 5 stops and starts.

usage: losses.py [Pavonis.app]      default: build/Pavonis.app, made by scripts/bundle.sh
The core and the home folder are its own: the user's core, files and settings are never touched.
Between the window and the core, a relay cuts the connection, counts the channels left open and reads every key sent.
A picture of the window after the last round and the measures of each round are kept in build/losses/.
"""

import json
import os
import pathlib
import plistlib
import re
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

ROUNDS = ["cut"] * 10 + ["restart"] * 5 + ["stop"] * 5
SESSION = "losses"
# Kinds of frames, as in Sources/HerdrCore/Frame.swift.
DATA, CLOSE, AUTOMATIC_INPUT = 0, 2, 6
# What the window has open to type in a session: the events, the screen and the keys.
CHANNELS = 3
OBJECTS = ("CoreConnection", "StreamChannel", "TerminalEngine", "PavonisTerminalView", "SessionItem")
# Rounds after which the window is in the same state, so that what it has allocated can be compared.
ALIKE = ((1, 15), (16, 20))
# In megabytes, for what is allocated between two such rounds.
MEMORY_LIMIT = 1


def fail(what):
    sys.exit(f"losses: FAIL {what}")


def expect(found, wanted, what):
    if found != wanted:
        fail(f"{what}: {found}, not {wanted}")


def wait_for(what, condition, seconds=30):
    deadline = time.monotonic() + seconds
    while not condition():
        if time.monotonic() > deadline:
            fail(what)
        time.sleep(0.02)


class Link:
    """One connection of the window. After a first line each way, both sides send frames."""

    def __init__(self, relay, window, core):
        self.relay, self.window, self.core = relay, window, core
        self.channels = set()
        self.is_open = True
        for source, target, read in ((window, core, self.from_window), (core, window, self.from_core)):
            threading.Thread(target=self.carry, args=(source, target, read), daemon=True).start()

    def carry(self, source, target, read):
        data, in_frames = b"", False
        try:
            while piece := source.recv(1 << 16):
                data += piece
                if not in_frames and b"\n" in data:
                    data, in_frames = data.split(b"\n", 1)[1], True
                while in_frames and len(data) >= 9:
                    channel, kind, length = struct.unpack("<IBI", data[:9])
                    if len(data) < 9 + length:
                        break
                    with self.relay.lock:
                        read(channel, kind, data[9 : 9 + length])
                    data = data[9 + length :]
                # After reading: a channel is counted before the window can use it.
                target.sendall(piece)
        except OSError:
            pass
        self.cut()

    def from_window(self, channel, kind, payload):
        if channel and kind in (DATA, AUTOMATIC_INPUT):
            self.relay.keys.append(payload)
        elif channel and kind == CLOSE:
            self.channels.discard(channel)

    def from_core(self, channel, kind, payload):
        if channel == 0 and kind == DATA:
            result = json.loads(payload).get("result")
            if isinstance(result, dict) and "channel" in result:
                self.channels.add(result["channel"])
        elif kind == CLOSE:
            self.channels.discard(channel)

    def cut(self):
        self.is_open = False
        for end in (self.window, self.core):
            try:
                end.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


class Relay:
    def __init__(self, path, core_path):
        self.core_path = core_path
        self.links, self.keys, self.lock = [], [], threading.Lock()
        path.parent.mkdir(parents=True)
        self.listener = socket.socket(socket.AF_UNIX)
        self.listener.bind(str(path))
        self.listener.listen()
        threading.Thread(target=self.accept, daemon=True).start()

    def accept(self):
        while True:
            window, _ = self.listener.accept()
            core = socket.socket(socket.AF_UNIX)
            try:
                core.connect(str(self.core_path))
            except OSError:
                # As when nothing listens: the window tries again later.
                core.close()
                window.close()
                continue
            self.links.append(Link(self, window, core))

    def open_links(self):
        return [link for link in self.links if link.is_open]

    def take_keys(self):
        with self.lock:
            keys, self.keys = self.keys, []
        return keys


class Check:
    def __init__(self, given):
        self.proof = pathlib.Path("build/losses").resolve()
        shutil.rmtree(self.proof, ignore_errors=True)
        self.proof.mkdir(parents=True)
        # Short: the path of a socket must fit in 103 bytes.
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="pavonis-losses.", dir="/tmp")).resolve()
        # macOS keeps the settings of an app by its identifier, whatever HOME says: see scripts/standalone.sh.
        self.identifier = f"dev.pavonis.losses.{self.home.suffix[1:]}"
        self.app = self.home / "Pavonis.app"
        self.herdr = self.app / "Contents/Helpers/Herdr Core.app/Contents/MacOS/herdr-core"
        self.window = None
        shutil.copytree(given, self.app, symlinks=True)

    def environment(self, side):
        kept = {name: os.environ[name] for name in ("USER", "LOGNAME", "TMPDIR") if name in os.environ}
        return dict(
            kept, HOME=str(self.home), SHELL="/bin/zsh", PATH="/usr/bin:/bin:/usr/sbin:/sbin", HC_SESSION=SESSION,
            XDG_STATE_HOME=str(self.home / side),
        )

    def socket_path(self, side):
        return self.home / side / "herdr-core" / SESSION / f"{SESSION}.sock"

    def core(self, *arguments, told=None):
        done = subprocess.run(
            [self.herdr, *arguments], env=self.environment("core"), cwd=self.home, input=told, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        if done.returncode:
            fail(f"herdr-core {' '.join(arguments)}: {done.stdout}{done.stderr}")
        return done.stdout

    def core_pid(self):
        return json.loads(self.core("server", "status", "--json"))["pid"]

    def sessions(self):
        return {one["address"]: one for one in json.loads(self.core("ls", "--all", "--json"))["terminals"]}

    def start(self):
        info = self.app / "Contents/Info.plist"
        info.write_bytes(plistlib.dumps(dict(plistlib.loads(info.read_bytes()), CFBundleIdentifier=self.identifier)))
        subprocess.run(["codesign", "--force", "--sign", "-", self.app], check=True, stderr=subprocess.DEVNULL)
        self.core("server", "start")
        spaces = {"spaces": [{"id": name, "name": name, "folder": str(self.home)} for name in ("Un", "Deux")]}
        request = {"name": "pavonis-spaces", "value": spaces, "version": 0}
        self.core("connect", told=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "doc.set", "params": request}) + "\n")
        # The shown one writes all along, so that a cut can fall anywhere in its output.
        writes = "i=0; while :; do i=$((i+1)); echo line $i; sleep 0.05; done"
        self.rows = {"Un": [], "Deux": [], "outside": []}
        for space, script, options in (
            ("Un", writes, ["--keep"]), ("Un", "exec sleep 3600", ["--keep"]),
            ("Deux", "exec sleep 3600", []), ("outside", "exec sleep 3600", []),
        ):
            label = [] if space == "outside" else ["--label", f"pavonis.space={space}"]
            answer = self.core("run", "--bg", "--json", *options, *label, "--", "/bin/sh", "-c", script)
            self.rows[space].append(json.loads(answer)["address"])
        self.shown = self.rows["Un"][0]
        self.relay = Relay(self.socket_path("window"), self.socket_path("core"))
        errors = open(self.proof / "window.log", "w")
        self.window = subprocess.Popen(
            [self.app / "Contents/MacOS/Pavonis", "--select", self.shown, "--losses", self.proof / "window.png"],
            env=self.environment("window"), cwd=self.home, stdout=subprocess.PIPE, stderr=errors, text=True)

    def heard(self):
        """What the window says once it is back, has typed one letter and has settled."""
        watchdog = threading.Timer(60, self.window.kill)
        watchdog.start()
        line = self.window.stdout.readline()
        watchdog.cancel()
        if not line.startswith("{"):
            fail(f"the window said {line!r}, see {self.proof}/window.log")
        return json.loads(line)

    def lose(self, how):
        if how == "cut":
            for link in self.relay.open_links():
                link.cut()
        elif how == "restart":
            self.core("server", "restart")
        else:
            self.core("server", "stop")
            self.core("server", "start")

    def descriptors(self, pid):
        """The sockets that a process has open."""
        listed = subprocess.run(["lsof", "-n", "-P", "-a", "-U", "-p", str(pid)], stdout=subprocess.PIPE, text=True)
        return len(listed.stdout.splitlines()[1:])

    def allocated(self):
        """The objects of a connection that are alive, and all the memory allocated, in megabytes."""
        listed = subprocess.run(
            ["heap", str(self.window.pid)], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout
        (self.proof / "heap.txt").write_text(listed)
        total = re.search(r"^All zones: \d+ nodes \((\d+) bytes\)", listed, re.M)
        counts = {name: re.search(rf"^ *(\d+) +\d+ +[\d.]+ +{name} +Swift", listed, re.M) for name in OBJECTS}
        if not total or not all(counts.values()):
            fail(f"heap does not see the objects of the window, see {self.proof}/heap.txt")
        return {name: int(count[1]) for name, count in counts.items()}, round(int(total[1]) / 1_048_576, 2)

    def look(self, access):
        """Checks one state of the window against the core, and returns what is measured."""
        said, sessions = self.heard(), self.sessions()
        expect(said["access"], access, "access")
        expect(said["selection"], self.shown, "selection")
        expect(said["rows"], self.rows, "rows")
        ended = sorted(address for address, one in sessions.items() if one["state"] != "live")
        expect(said["ended"], ended, "ended sessions")
        # One letter once back proves that a key would be seen here. The one typed during the loss must not be.
        expect(self.relay.take_keys(), [b"a"], "keys sent")
        links = self.relay.open_links()
        expect(len(links), 1, "connections")
        expect(len(links[0].channels), CHANNELS, "channels")
        return {
            "memory": round(said["memory"], 1), "window": self.descriptors(self.window.pid),
            "core": self.descriptors(self.core_pid()),
            "pid": json.loads(self.core("get", self.shown, "--json"))["pid"],
        }

    def run(self):
        self.start()
        first = self.look("watching")
        print(f"losses: open, {first}", flush=True)
        measures, before, heaps = [], first, {}
        for number, how in enumerate(ROUNDS, 1):
            self.lose(how)
            now = self.look("watching" if how == "stop" else "typing")
            expect(now["pid"] == before["pid"], how != "stop", "the shown program is the same one")
            expect(now["window"], first["window"], "sockets of the window")
            if how == "cut":
                expect(now["core"], first["core"], "sockets of the core")
            print(f"losses: {number} {how}, {now}", flush=True)
            if any(number in pair for pair in ALIKE):
                heaps[number] = self.allocated()
                print(f"losses: after {number}, {heaps[number][0]}, {heaps[number][1]} MB allocated", flush=True)
            measures.append(dict(now, how=how))
            before = now
        (self.proof / "rounds.json").write_text(json.dumps([dict(first, how="open"), *measures], indent=1))
        grown = []
        for start, end in ALIKE:
            expect(heaps[end][0], heaps[start][0], f"objects after {end} rounds")
            grown.append(round(heaps[end][1] - heaps[start][1], 2))
        if max(grown) > MEMORY_LIMIT:
            fail(f"the memory grew by {grown} MB")
        print(f"losses: ok, {len(ROUNDS)} rounds, memory grown by {grown} MB, picture {self.proof}/window.png")

    def clean(self):
        if self.window and self.window.poll() is None:
            self.window.kill()
            self.window.wait()
        subprocess.run([self.herdr, "server", "stop"], env=self.environment("core"), stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=60)
        listed = subprocess.run(["ps", "-axo", "pid=,comm="], stdout=subprocess.PIPE, text=True).stdout
        for line in listed.splitlines():
            pid, _, program = line.strip().partition(" ")
            if program.strip().startswith(f"{self.home}/"):
                os.kill(int(pid), signal.SIGKILL)
        subprocess.run(["defaults", "delete", self.identifier], stderr=subprocess.DEVNULL)
        pathlib.Path.home().joinpath(f"Library/Preferences/{self.identifier}.plist").unlink(missing_ok=True)
        shutil.rmtree(self.home, ignore_errors=True)


if __name__ == "__main__":
    os.chdir(pathlib.Path(__file__).resolve().parent.parent)
    given = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/Pavonis.app").resolve()
    if not (given / "Contents/MacOS/Pavonis").exists():
        fail(f"no app at {given}: run scripts/bundle.sh")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    check = Check(given)
    try:
        check.run()
    finally:
        check.clean()
