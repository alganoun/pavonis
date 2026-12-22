#!/usr/bin/env python3
"""The made-up project of the tests as a GitLab server on this Mac, to try the real window.

usage: fake-gitlab.py [port] [--tickets N] [--no-epics]
The port is 8929 by default. In Pavonis: 127.0.0.1:8929, atelier/web, any token but "refused".
With --tickets, the project is a big one: the made-up issues come again until there are N.
With --no-epics, it has the free plan of GitLab: Pavonis shows its milestones.
A number on the standard input, such as 429, is the status of every answer from then on. An empty line ends that.
"""

import argparse
import datetime
import json
import pathlib
import re
import sys
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

project = pathlib.Path(__file__).resolve().parent.parent / "Tests/FakeGitLab/Project"
lists = {
    "projects/42/issues": "issues",
    "projects/42/labels": "labels",
    "projects/42/members/all": "members",
    "projects/42/merge_requests": "merge_requests",
    "groups/atelier/epics": "epics",
}
image = "projects/atelier%2Fweb/uploads/0123456789abcdef0123456789abcdef/remboursement.png"
error = None


def repeated(issues, count):
    """The copies have numbers of their own, and were updated up to two months before. FakeGitLab does the same."""
    for index in range(count):
        issue = dict(issues[index % len(issues)])
        if index >= len(issues):
            new = 2000 + index
            updated = datetime.datetime.fromisoformat(issue["updated_at"].replace("Z", "+00:00"))
            updated -= datetime.timedelta(days=index * 7 % 60)
            issue["web_url"] = issue["web_url"].replace(f"/{issue['iid']}", f"/{new}")
            issue.update(id=60000 + index, iid=new, updated_at=updated.isoformat(timespec="milliseconds"))
        yield issue


class GitLab(BaseHTTPRequestHandler):
    def reply(self, status, value, **headers):
        self.send(status, json.dumps(value).encode(), **headers)

    def items(self, name):
        items = json.loads((project / f"{name}.json").read_text())
        if name == "issues" and arguments.tickets is not None:
            items = list(repeated(items, arguments.tickets))
        if arguments.no_epics:
            for item in items:
                item.pop("epic", None)
        return items

    def send(self, status, body, **headers):
        self.send_response(status)
        headers = {name.replace("_", "-"): text for name, text in headers.items()}
        for name, text in {"Content-Type": "application/json", "Content-Length": str(len(body)), **headers}.items():
            self.send_header(name, text)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        path = url.path.removeprefix("/api/v4/")
        query = dict(urllib.parse.parse_qsl(url.query))
        if error:
            return self.reply(error, {"message": str(error)}, **({"Retry_After": "120"} if error == 429 else {}))
        if self.headers.get("PRIVATE-TOKEN", "refused") == "refused":
            return self.reply(401, {"message": "401 Unauthorized"})
        alone = {"projects/atelier%2Fweb": "project", "user": "user"}
        if path in alone:
            return self.reply(200, json.loads((project / f"{alone[path]}.json").read_text()))
        if path == image:
            return self.send(200, (project / "remboursement.png").read_bytes(), Content_Type="image/png")
        one = re.fullmatch(r"projects/atelier%2Fweb/issues/(\d+)", path)
        if one:
            found = next((issue for issue in self.items("issues") if issue["iid"] == int(one[1])), None)
            return self.reply(200, found) if found else self.reply(404, {"message": "404 Not Found"})
        noted = re.fullmatch(r"projects/atelier%2Fweb/issues/(\d+)/notes", path)
        name = "comments" if noted else lists.get(path)
        if name is None or (name == "epics" and arguments.no_epics):
            return self.reply(404, {"message": "404 Not Found"})
        items = self.items(name)
        if noted:
            iid = int(noted[1])
            if all(issue["iid"] != iid for issue in self.items("issues")):
                return self.reply(404, {"message": "404 Not Found"})
            items = [item for item in items if item["noteable_iid"] == iid]
        items = [item for item in items if query.get("state") in (None, item.get("state"))]
        page, size = int(query.get("page", 1)), int(query.get("per_page", 20))
        more = str(page + 1) if page * size < len(items) else ""
        self.reply(200, items[(page - 1) * size : page * size], X_Next_Page=more)


parser = argparse.ArgumentParser()
parser.add_argument("port", nargs="?", type=int, default=8929)
parser.add_argument("--tickets", type=int)
parser.add_argument("--no-epics", action="store_true")
arguments = parser.parse_args()
server = ThreadingHTTPServer(("127.0.0.1", arguments.port), GitLab)
threading.Thread(target=server.serve_forever, daemon=True).start()
print(f"http://127.0.0.1:{server.server_port}/atelier/web", flush=True)
for line in sys.stdin:
    error = int(line) if line.strip() else None
