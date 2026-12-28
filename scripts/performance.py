#!/usr/bin/env python3
"""Runs the performance scenarios of docs/plan.md in the real window, three times each, and prints their table.

usage: performance.py [--app Pavonis.app] [--runs 3] [--seconds 60] [scenario ...]
  The app is build/Pavonis.app by default, made by scripts/bundle.sh. The scenarios are the names below, all by default.
The core, the home folder and the settings are its own: the user's are never touched. The window must stay in sight,
so a run that another window covered is done again. The table, each run and a picture of it go in build/performance/.
"""

import argparse
import contextlib
import json
import os
import pathlib
import re
import signal
import subprocess
import sys
import time

from alone import Alone

# What each session runs. It writes its name, then one line every `pause` seconds and one at once for each key it gets,
# or nothing when `pause` is 0. No busy loop: it sleeps between two lines.
PROGRAM = r"""
my ($name, $pause) = @ARGV;
$| = 1;
# Whatever happens to the script, it ends by itself.
alarm 1200;
system("stty -echo -icanon min 1 time 0");
print "\e]0;$name\a$name\n";
my ($line, $keys) = (0, 0);
while (1) {
    my $ready = "";
    vec($ready, 0, 1) = 1;
    if (select($ready, undef, undef, $pause || undef)) {
        sysread(STDIN, my $typed, 64) or exit;
        $keys += length $typed;
    }
    $line++;
    my $color = $line % 256;
    print "\e[38;5;${color}m$line\e[0m src/module/file.swift \e[1mwarning\e[0m d\303\251j\303\240 vu keys=$keys\n";
}
"""
# The shown session writes faster than the display refreshes, so that each frame has something new to show. The hidden
# ones write as often as a busy agent.
SHOWN_PAUSE, HIDDEN_PAUSE = 0.004, 1 / 60


class Scenario:
    def __init__(self, title, measure, sessions, writes, rows):
        self.title, self.measure, self.sessions, self.writes, self.rows = title, measure, sessions, writes, rows


# Name in the output of the window, words, unit, decimals, target.
USE = [("cpu", "CPU", "%", 2, None), ("memory", "Memory", "MB", 0, 100), ("wakeUps", "Wake-ups", "/s", 1, None)]
AT_REST = [("cpu", "CPU", "%", 2, 0.5), *USE[1:], ("frames", "Frames drawn", "/s", 2, None)]
KEYS = [
    ("keyTakenP95", "Key to its echo in the terminal, p95", "ms", 1, None), ("keyMedian", "Key to a frame sure to show it, median", "ms", 1, None), ("keyP95", "Key to a frame sure to show it, p95", "ms", 1, 25),
    ("keyMax", "Key to a frame sure to show it, slowest", "ms", 1, None),
]
WRITING = [
    *KEYS, ("dropped", "Dropped frames", "%", 2, None),
    ("gapP95", "Between two frames, p95", "ms", 2, None), ("gapMax", "Between two frames, longest", "ms", 1, None),
    *USE,
]
HIDDEN = [
    ("cpu", "CPU", "%", 2, 0.5), ("memory", "Memory", "MB", 0, 100), ("gpu", "GPU", "%", 2, None), ("framesHidden", "Frames drawn while hidden", "", 0, 0),
    ("shownAgain", "Until it is in sight again", "ms", 0, None), ("firstFrame", "Until its first new frame", "ms", 0, None),
]
SWITCHES = [
    ("openedP95", "Click to its text in the terminal, p95", "ms", 1, None), ("switchMedian", "Click to a frame sure to show it, median", "ms", 1, None), ("switchP95", "Click to a frame sure to show it, p95", "ms", 1, 50),
    ("switchMax", "Click to a frame sure to show it, slowest", "ms", 1, None), ("wrong", "Wrong selections of 100", "", 0, 0),
    ("memory", "Memory", "MB", 0, 100),
]
SCENARIOS = {
    "rest-1": Scenario("Rest, 1 session", "rest", 1, False, AT_REST),
    "rest-10": Scenario("Rest, 10 sessions", "rest", 10, False, AT_REST),
    "rest-30": Scenario("Rest, 30 sessions", "rest", 30, False, AT_REST),
    "output-1": Scenario("Output, the shown session", "output", 1, True, WRITING),
    "output-10": Scenario("Output, and 9 hidden ones", "output", 10, True, WRITING),
    "output-30": Scenario("Output, and 29 hidden ones", "output", 30, True, WRITING),
    "typing": Scenario("Typing, 1 silent session", "typing", 1, False, KEYS),
    "navigation": Scenario("Navigation, 30 sessions", "navigation", 30, False, SWITCHES),
    "background-silent": Scenario("Hidden window, 30 silent sessions", "background", 30, False, HIDDEN),
    "background-output": Scenario("Hidden window, 30 sessions write", "background", 30, True, [("cpu", "CPU", "%", 2, None), *HIDDEN[1:]]),
}


def fail(what):
    sys.exit(f"performance: FAIL {what}")


def said(*command):
    return subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout.strip()


class Runs:
    def __init__(self, app, seconds, proof="build/performance"):
        self.seconds = seconds
        self.proof = pathlib.Path(proof).resolve()
        self.proof.mkdir(parents=True, exist_ok=True)
        self.window = None
        self.alone = Alone(app, "performance", fail)

    def start(self):
        self.alone.start(["Un"])
        self.program = self.alone.home / "session.pl"
        self.program.write_text(PROGRAM)

    def about(self):
        """What the figures depend on."""
        resolved = json.loads(pathlib.Path("Package.resolved").read_text())
        versions = {pin["identity"]: pin["state"].get("version") for pin in resolved["pins"]}
        changed = " with changes" if said("git", "status", "--porcelain", "Sources", "Package.resolved") else ""
        return ", ".join([
            time.strftime("%d %B %Y"), said("sysctl", "-n", "machdep.cpu.brand_string"),
            f"macOS {said('sw_vers', '-productVersion')}", f"commit {said('git', 'rev-parse', '--short', 'HEAD')}{changed}",
            f"core {self.alone.core('--version').split()[-1]}", f"SwiftTerm {versions.get('swiftterm')}",
            re.sub(r".*'(.*)'.*", r"\1", said("pmset", "-g", "batt").splitlines()[0]),
        ])

    def run(self, name, number):
        scenario = SCENARIOS[name]
        addresses = [
            self.alone.run(
                "/usr/bin/perl", self.program, f"session-{place:02}",
                str(0 if not scenario.writes else HIDDEN_PAUSE if place else SHOWN_PAUSE), space="Un")
            for place in range(scenario.sessions)
        ]
        for _ in range(12):
            line = self.launch(
                f"{name}-{number}", "--select", addresses[0], "--measure", scenario.measure, "--seconds", str(self.seconds),
                "--image", str(self.proof / f"{name}-{number}.png"))
            if "covered by another window" not in line:
                break
            print(f"performance: {name} {number}, the window was covered: again", flush=True)
            # The user, or another check, is on something else for a while.
            time.sleep(10)
        live = {one["address"] for one in json.loads(self.alone.core("ls", "--json"))["terminals"]}
        if not live.issuperset(addresses):
            fail(f"{name} {number}: {len(set(addresses) - live)} sessions ended during the measure")
        for address in addresses:
            self.alone.core("kill", address)
            self.alone.core("rm", address)
        if self.window.returncode or not line.startswith("{"):
            fail(f"{name} {number}: {line.strip()!r}, see {self.proof}/{name}-{number}.log")
        figures = dict(json.loads(line), load=round(os.getloadavg()[0], 1))
        if figures["sessions"] != scenario.sessions:
            fail(f"{name} {number}: the window has {figures['sessions']:.0f} sessions")
        return figures

    def launch(self, run, *arguments):
        """Opens the window for one run and returns what it says when it quits."""
        with open(self.proof / f"{run}.log", "w") as errors:
            self.window = self.alone.open(*arguments, errors=errors)
            return self.window.communicate(timeout=self.seconds + 120)[0]

    def clean(self):
        if self.window and self.window.poll() is None:
            self.window.kill()
            self.window.wait()
        self.alone.clean()


def built(app):
    """The app to measure, when it is the one of the code."""
    app = app.resolve()
    if not (app / "Contents/MacOS/Pavonis").exists():
        fail(f"no app at {app}: run scripts/bundle.sh")
    sources = [path for path in pathlib.Path("Sources").rglob("*") if path.is_file()]
    if max(path.stat().st_mtime for path in sources) > (app / "Contents/MacOS/Pavonis").stat().st_mtime:
        fail(f"{app} is older than the code: run scripts/bundle.sh")
    return app


@contextlib.contextmanager
def awake(runs):
    """The core of the runs, for as long as they last."""
    # The display must stay on: a window that nobody can see is not drawn.
    awake = subprocess.Popen(["caffeinate", "-di", "-w", str(os.getpid())])
    try:
        runs.start()
        yield
    finally:
        runs.clean()
        awake.terminate()


def table(measures):
    count = max(len(runs) for runs in measures.values())
    lines = ["| Scenario | Measure | Target | " + " | ".join(f"Run {n + 1}" for n in range(count)) + " |"]
    lines.append("|---" * (3 + count) + "|")
    for name, runs in measures.items():
        title = SCENARIOS[name].title
        for key, words, unit, decimals, target in SCENARIOS[name].rows:
            if not any(key in run for run in runs):
                continue
            unit = f" {unit}" if unit and unit != "/s" else unit
            goal = "" if target is None else f"0{unit}" if target == 0 else f"< {target}{unit}"
            cells = [f"{run[key]:.{decimals}f}{unit}" if key in run else "none" for run in runs]
            lines.append(f"| {title} | {words} | {goal} | " + " | ".join(cells) + " |")
            title = ""
    return "\n".join(lines) + "\n"


def main():
    asked = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    asked.add_argument("--app", type=pathlib.Path, default="build/Pavonis.app")
    asked.add_argument("--runs", type=int, default=3)
    asked.add_argument("--seconds", type=int, default=60)
    asked.add_argument("scenarios", nargs="*", metavar="scenario")
    asked = asked.parse_args()
    names = asked.scenarios or list(SCENARIOS)
    if unknown := set(names) - set(SCENARIOS):
        fail(f"no scenario {', '.join(unknown)} in {', '.join(SCENARIOS)}")
    runs = Runs(built(asked.app), asked.seconds)
    with awake(runs):
        about, measures = runs.about(), {name: [] for name in names}
        print(f"performance: {about}", flush=True)
        # In turn, so that something else going on in the Mac does not fall on the three runs of one scenario.
        for number in range(1, asked.runs + 1):
            for name in names:
                figures = runs.run(name, number)
                measures[name].append(figures)
                print(f"performance: {name} {number}, {json.dumps(figures, sort_keys=True)}", flush=True)
                (runs.proof / "runs.json").write_text(json.dumps({"about": about, "runs": measures}, indent=1))
                (runs.proof / "table.md").write_text(f"{about}\n\n{table(measures)}")
        print(table(measures))


if __name__ == "__main__":
    for end in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(end, lambda *_: sys.exit(1))
    os.chdir(pathlib.Path(__file__).resolve().parent.parent)
    main()
