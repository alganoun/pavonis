"""A copy of Pavonis.app with a home folder, settings and a core of its own, for the checks of the real window.

The user's core, files and settings are never touched.
"""

import json
import os
import pathlib
import plistlib
import shutil
import signal
import subprocess
import tempfile


class Alone:
    def __init__(self, given, session, fail):
        self.session, self.fail = session, fail
        # Short: the path of a socket must fit in 103 bytes.
        self.home = pathlib.Path(tempfile.mkdtemp(prefix=f"pavonis-{session}.", dir="/tmp")).resolve()
        # macOS keeps the settings of an app by its identifier, whatever HOME says: see scripts/standalone.sh.
        self.identifier = f"dev.pavonis.{session}.{self.home.suffix[1:]}"
        self.app = self.home / "Pavonis.app"
        self.herdr = self.app / "Contents/Helpers/Herdr Core.app/Contents/MacOS/herdr-core"
        shutil.copytree(given, self.app, symlinks=True)

    def environment(self, side="core"):
        """The window and the core have the same `side`, unless something stands between them."""
        kept = {name: os.environ[name] for name in ("USER", "LOGNAME", "TMPDIR") if name in os.environ}
        return dict(
            kept, HOME=str(self.home), SHELL="/bin/zsh", PATH="/usr/bin:/bin:/usr/sbin:/sbin", HC_SESSION=self.session,
            XDG_STATE_HOME=str(self.home / side),
        )

    def socket_path(self, side="core"):
        return self.home / side / "herdr-core" / self.session / f"{self.session}.sock"

    def core(self, *arguments, told=None):
        done = subprocess.run(
            [self.herdr, *arguments], env=self.environment(), cwd=self.home, input=told, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        if done.returncode:
            self.fail(f"herdr-core {' '.join(arguments)}: {done.stdout}{done.stderr}")
        return done.stdout

    def start(self, spaces):
        info = self.app / "Contents/Info.plist"
        info.write_bytes(plistlib.dumps(dict(plistlib.loads(info.read_bytes()), CFBundleIdentifier=self.identifier)))
        subprocess.run(["codesign", "--force", "--sign", "-", self.app], check=True, stderr=subprocess.DEVNULL)
        self.core("server", "start")
        value = {"spaces": [{"id": name, "name": name, "folder": str(self.home)} for name in spaces]}
        request = {"name": "pavonis-spaces", "value": value, "version": 0}
        self.core("connect", told=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "doc.set", "params": request}) + "\n")

    def run(self, *command, space=None, options=()):
        """Starts a program and returns its address."""
        label = ["--label", f"pavonis.space={space}"] if space else []
        return json.loads(self.core("run", "--bg", "--json", *options, *label, "--", *command))["address"]

    def open(self, *arguments, side="core", errors):
        return subprocess.Popen(
            [self.app / "Contents/MacOS/Pavonis", *arguments], env=self.environment(side), cwd=self.home,
            stdout=subprocess.PIPE, stderr=errors, text=True)

    def clean(self):
        subprocess.run([self.herdr, "server", "stop"], env=self.environment(), stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=60)
        listed = subprocess.run(["ps", "-axo", "pid=,comm="], stdout=subprocess.PIPE, text=True).stdout
        for line in listed.splitlines():
            pid, _, program = line.strip().partition(" ")
            if program.strip().startswith(f"{self.home}/"):
                os.kill(int(pid), signal.SIGKILL)
        subprocess.run(["defaults", "delete", self.identifier], stderr=subprocess.DEVNULL)
        pathlib.Path.home().joinpath(f"Library/Preferences/{self.identifier}.plist").unlink(missing_ok=True)
        shutil.rmtree(self.home, ignore_errors=True)
