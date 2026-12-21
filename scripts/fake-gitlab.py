#!/usr/bin/env python3
"""The made-up project of the tests as a GitLab server on this Mac, to try the real window.

usage: fake-gitlab.py [port]        default: 8929. In Pavonis: 127.0.0.1:8929, atelier/web, any token but "refused".
A number on the standard input, such as 429, is the status of every answer from then on. An empty line ends that.
"""

import json
import pathlib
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
    "projects/atelier%2Fweb/issues/1842/notes": "comments",
}
error = None


class GitLab(BaseHTTPRequestHandler):
    def reply(self, status, value, **headers):
        body = json.dumps(value).encode()
        self.send_response(status)
        for name, text in {"Content-Type": "application/json", "Content-Length": str(len(body)), **headers}.items():
            self.send_header(name.replace("_", "-"), text)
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
        if path == "projects/atelier%2Fweb":
            return self.reply(200, json.loads((project / "project.json").read_text()))
        if path not in lists:
            return self.reply(404, {"message": "404 Not Found"})
        items = json.loads((project / f"{lists[path]}.json").read_text())
        items = [item for item in items if query.get("state") in (None, item.get("state"))]
        page, size = int(query.get("page", 1)), int(query.get("per_page", 20))
        more = str(page + 1) if page * size < len(items) else ""
        self.reply(200, items[(page - 1) * size : page * size], X_Next_Page=more)


server = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 8929), GitLab)
threading.Thread(target=server.serve_forever, daemon=True).start()
print(f"http://127.0.0.1:{server.server_port}/atelier/web", flush=True)
for line in sys.stdin:
    error = int(line) if line.strip() else None
