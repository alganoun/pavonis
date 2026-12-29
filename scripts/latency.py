#!/usr/bin/env python3
"""Records the signposts of Pavonis with Instruments, and prints the time from a key to its echo and from a click to its session.

usage: latency.py [--app Pavonis.app] [--runs 3] [--control]
  The app is build/Pavonis.app by default, made by scripts/bundle.sh. Each run types 200 keys in a session that answers each
  one, then opens 100 sessions with a click.
  --control also makes each run without Instruments, and compares the clock of the window in both.
macOS must let Instruments record: `sudo DevToolsSecurity -enable`, once. The window must stay in sight, as for
scripts/performance.py, which it uses. The table and each recording go in build/latency/: `open` one to see it in Instruments.
"""

import argparse
import json
import os
import pathlib
import shutil
import signal
import statistics
import subprocess
import sys
import xml.etree.ElementTree as ElementTree

import performance
from performance import fail

SIGNPOSTS = '/trace-toc/run[@number="1"]/data/table[@schema="os-signpost"]'


class Wait:
    """What the user waits for: from `start` to the frame that shows it, through signposts that come in this order."""

    def __init__(self, title, target, start, count, steps, clock, in_window=None):
        self.title, self.target, self.start, self.count, self.steps, self.clock = title, target, start, count, steps, clock
        # The signpost that only comes once the window has what was drawn. Without one, it was there before.
        self.in_window = in_window
        self.titles = [*(title for title, _ in steps), "Drawing it", *(["Until the window has it"] if in_window else [])]


# Each step ends at a signpost, by its name and its kind. This one is of SwiftTerm: a frame that reads the terminal after
# the output was decoded shows it. One that ends after that may have read it before.
FRAME = ("Until a frame starts", ("Frame.Refresh", "Begin"))
WAITS = {
    "typing": Wait("Key to its echo", 25, "Key", 200, [
        ("Key to the core", ("Echo", "Begin")), ("Core and program", ("Echo bytes", "Event")),
        ("Until the terminal takes it", ("Decoding", "Begin")), ("Decoding", ("Decoding", "End")), FRAME,
    ], ("keyMedian", "keyP95")),
    "navigation": Wait("Click to its session", 50, "Click", 100, [
        ("Click to the selection", ("Switch", "Begin")), ("Until the first bytes", ("First bytes", "Event")),
        ("Until the terminal takes them", ("Decoding", "Begin")), ("Decoding", ("Decoding", "End")), FRAME,
        # The clock of a new terminal starts when the window has taken it in.
    ], ("switchMedian", "switchP95"), in_window=("Frame.Tick", "Begin")),
}


class Recorded(performance.Runs):
    """The window opens under Instruments, unless `records` is off."""

    records = True

    def launch(self, run, *arguments):
        if not self.records:
            return super().launch(f"{run}-control", *arguments)
        trace, said = self.trace(run), self.proof / f"{run}.json"
        shutil.rmtree(trace, ignore_errors=True)
        said.unlink(missing_ok=True)
        # Given the program itself, Instruments opens the Pavonis of /Applications: it looks for an app by its name. And
        # it would add its own environment, which can name the core of the user.
        environment = [f"{name}={value}" for name, value in dict(self.alone.environment(), SWIFTTERM_PROFILE="1").items()]
        with open(self.proof / f"{run}.log", "w") as log:
            self.window = subprocess.Popen(
                ["xcrun", "xctrace", "record", "--instrument", "os_signpost", "--no-prompt", "--output", trace,
                 "--target-stdout", said, "--launch", "--", "/usr/bin/env", "-i", *environment, self.alone.app / "Contents/MacOS/Pavonis", *arguments],
                stdout=log, stderr=log)
            self.window.wait(timeout=self.seconds + 180)
        return said.read_text() if said.exists() else ""

    def trace(self, run):
        return self.proof / f"{run}.trace"


def signposts(trace):
    """The signposts of Pavonis and SwiftTerm in a recording, in order: their time in ms, name and kind."""
    exported = subprocess.run(
        ["xcrun", "xctrace", "export", "--input", trace, "--xpath", SIGNPOSTS], stdout=subprocess.PIPE, check=True).stdout
    root, known, found = ElementTree.fromstring(exported), {}, []
    # A value is written once, then only its number.
    for element in root.iter():
        if "id" in element.attrib:
            known[element.get("id")] = element
    for row in root.iter("row"):
        cells = {cell.tag: known.get(cell.get("ref"), cell) for cell in row}
        if "subsystem" in cells and cells["subsystem"].get("fmt") in ("dev.pavonis", "org.tirania.SwiftTerm"):
            found.append((int(cells["event-time"].text) / 1e6, cells["signpost-name"].get("fmt"), cells["event-type"].get("fmt")))
    return sorted(found)


def measure(found, wait):
    """The times of each wait, in ms: the total, then each step."""
    starts = [place for place, (_, name, _) in enumerate(found) if name == wait.start]
    if len(starts) != wait.count:
        fail(f"{len(starts)} signposts « {wait.start} », not {wait.count}")
    # The graphics card ends the frames in the order it gets them.
    given = [time for time, *what in found if what == ["Metal.Commit", "Begin"]]
    ended = [time for time, name, _ in found if name == "Frame"]
    if len(given) != len(ended):
        fail(f"{len(given)} frames were given to the graphics card, and {len(ended)} ended")
    times = []
    for place, end in zip(starts, [*starts[1:], len(found)]):
        last, steps = found[place][0], []
        for _, signpost in wait.steps:
            moment = next((time for time, *what in found[place:end] if tuple(what) == signpost and time >= last), None)
            if moment is None:
                fail(f"no signpost « {signpost[0]} » after « {wait.start} » {len(times)}")
            steps.append(moment - last)
            last = moment
        shown = next((after for before, after in zip(given, ended) if before >= last), None)
        if shown is None:
            fail(f"no frame after « {wait.start} » {len(times)}")
        steps.append(shown - last)
        if wait.in_window:
            moment = next((time for time, *what in found[place:end] if tuple(what) == wait.in_window), None)
            if moment is None:
                fail(f"the window did not take what « {wait.start} » {len(times)} shows")
            steps.append(max(0, moment - shown))
        times.append([sum(steps), *steps])
    return times


def part(percent, times):
    return sorted(times)[min(len(times) - 1, len(times) * percent // 100)]


def table(measures):
    count = max(len(runs) for runs in measures.values())
    lines = ["| Wait | Measure | Target | " + " | ".join(f"Run {n + 1}" for n in range(count)) + " |", "|---" * (3 + count) + "|"]
    for name, runs in measures.items():
        wait = WAITS[name]
        rows = [(f"**{wait.title}**", 0)]
        rows += [(title, place + 1) for place, title in enumerate(wait.titles)]
        for title, column in rows:
            for words, percent in (("median", 50), ("p95", 95)):
                goal = f"< {wait.target} ms" if column == 0 and percent == 95 else ""
                cells = [f"{part(percent, [times[column] for times in run]):.1f} ms" for run in runs]
                lines.append(f"| {title if percent == 50 else ''} | {words} | {goal} | " + " | ".join(cells) + " |")
    return "\n".join(lines) + "\n"


def compared(clocks):
    """The same clock, the one of the window, with and without Instruments."""
    lines = ["| Clock of the window | With Instruments | Without |", "|---|---|---|"]
    for name, sides in clocks.items():
        for words, key in zip(("median", "p95"), WAITS[name].clock):
            cells = []
            for side in sides:
                times = [figures[key] for figures in side]
                cells.append(f"{statistics.median(times):.1f} ms ({min(times):.1f} to {max(times):.1f})")
            lines.append(f"| {WAITS[name].title}, {words} | " + " | ".join(cells) + " |")
    return "\n".join(lines) + "\n"


def main():
    asked = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    asked.add_argument("--app", type=pathlib.Path, default="build/Pavonis.app")
    asked.add_argument("--runs", type=int, default=3)
    asked.add_argument("--control", action="store_true")
    asked = asked.parse_args()
    app = performance.built(asked.app)
    runs = Recorded(app, 0, "build/latency")
    with performance.awake(runs):
        about = runs.about()
        print(f"latency: {about}", flush=True)
        measures, clocks = {name: [] for name in WAITS}, {name: ([], []) for name in WAITS}
        for number in range(1, asked.runs + 1):
            for name, wait in WAITS.items():
                # In turn, and each side first half of the time.
                for records in ((True, False) if number % 2 else (False, True)) if asked.control else (True,):
                    runs.records = records
                    figures = runs.run(name, number)
                    clocks[name][0 if records else 1].append(figures)
                    if records:
                        found = signposts(runs.trace(f"{name}-{number}"))
                        measures[name].append(measure(found, wait))
                    print(f"latency: {name} {number}{'' if records else ' without Instruments'}, "
                          f"{json.dumps(figures, sort_keys=True)}", flush=True)
            report = f"{about}\n\n{table(measures)}"
            if asked.control:
                report += f"\n{compared(clocks)}"
            (runs.proof / "table.md").write_text(report)
        print(report)


if __name__ == "__main__":
    for end in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(end, lambda *_: sys.exit(1))
    os.chdir(pathlib.Path(__file__).resolve().parent.parent)
    main()
