#!/usr/bin/env python3
"""The made-up project of the tests as a GitLab server on this Mac, to try the real window.

usage: fake-gitlab.py [port] [--tickets N] [--no-epics] [--writes] [--agents]
The port is 8929 by default. In Pavonis: 127.0.0.1:8929, atelier/web, any token but "refused".
With --tickets, the project is a big one: the made-up issues come again until there are N.
With --no-epics, it has the free plan of GitLab: Pavonis shows its milestones.
With --writes, it takes the changes that Pavonis sends and keeps them in memory, never in the JSON files. Without it,
they get a 403. FakeGitLab does the same.
With --agents, cloud agents work on some issues, as agents.json says. FakeGitLab does the same.
"agent 1830 agent::working" on the standard input then replaces the "agent::" labels of that issue with this one, as a
bot does: its label events say so. What follows the label, if anything, is a comment that the bot writes.
A number on the standard input, such as 429, is the status of every answer from then on. An empty line ends that.
With names after it, such as "500 todos events", only these lists get it.
"running", "failed" or "success" there is what the pipeline of the merge request !328 becomes.
"ready" there makes !328 open, approved, no draft and mergeable, "draft" puts it back, and "push" gives it a new commit.
With --writes, it can then be merged.
The dates of the to-dos, the events and the pipelines of the inbox move so that the newest is 2 min old at start.
"notify Some text" there is a new comment of Jules on #1842.
"""

import argparse
import datetime
import json
import pathlib
import re
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

project = pathlib.Path(__file__).resolve().parent.parent / "Tests/FakeGitLab/Project"
lists = {
    "projects/42/issues": "issues",
    "projects/42/labels": "labels",
    "projects/42/members/all": "members",
    "projects/42/merge_requests": "merge_requests",
    "groups/atelier/epics": "epics",
    "todos": "todos",
    "projects/42/events": "events",
    "projects/42/pipelines": "pipelines",
}
inbox = ("todos", "events", "pipelines")
image = "projects/atelier%2Fweb/uploads/0123456789abcdef0123456789abcdef/remboursement.png"
error = None
# The lists that get the error. Empty for every answer.
failing = []
pipeline = "success"
# With --writes, and with --agents for the issues, the lists by their name, as they were first read and then written to.
kept = {}
# What became of the merge requests since the files, by their number.
changed = {}
# What the standard input has the bot do on an issue, by its number: the label, the comment or None, and when.
relabelled = {}
# The label events since the files, by the number of their issue.
moved = {}
# The comments of the bot since the files.
said = []
# Those that "notify" added.
notified = []
bot = {"id": 99, "username": "atelier-bot", "name": "Bot GitLab"}
words = {
    "ready": dict(state="opened", draft=False, detailed_merge_status="mergeable"),
    "draft": dict(state="opened", draft=True, detailed_merge_status="draft_status"),
}
lock = threading.Lock()


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def numbered(items, key):
    return max((item[key] for item in items if isinstance(item.get(key), int)), default=0) + 1


def one_of(name):
    return json.loads((project / f"{name}.json").read_text())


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


def recent():
    """The inbox of the files, as it would be now: the newest of it is 2 min old."""
    lists = {name: one_of(name) for name in inbox}
    dated = [(item, key) for items in lists.values() for item in items for key in ("created_at", "updated_at")]
    dated += [(item["note"], key) for item in lists["events"] for key in ("created_at", "updated_at")]
    dated = [(item, key, datetime.datetime.fromisoformat(item[key].replace("Z", "+00:00")))
             for item, key in dated if key in item]
    shift = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=2) - max(at for *_, at in dated)
    for item, key, at in dated:
        item[key] = (at + shift).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    return lists


def notify(text):
    """A new comment of Jules on #1842: the ticket has it, and so does the inbox."""
    jules = next(member for member in one_of("members") if member["username"] == "jules")
    number, date = 2000000 + len(notified), now()
    note = dict(id=number, body=text, author=jules, created_at=date, system=False, noteable_iid=1842)
    notified.append(note)
    event = dict(id=number, project_id=42, action_name="commented on", target_type="Note", author=jules,
                 created_at=date, note={**note, "noteable_type": "Issue"})
    kept["events"] = [event, *kept["events"]]


def expected(item, query):
    """The filters of what the inbox asks. FakeGitLab does the same."""
    if "project_id" in query and str(item.get("project", {}).get("id")) != query["project_id"]:
        return False
    if query.get("action") == "commented" and item.get("action_name") != "commented on":
        return False
    if query.get("target_type") == "note" and not str(item.get("target_type")).endswith("Note"):
        return False
    if "after" in query and item.get("created_at", "")[:10] <= query["after"]:
        return False
    if query.get("status") not in (None, item.get("status")):
        return False
    # Every pipeline of the made-up project is one of Alex's.
    if query.get("username") not in (None, "alex"):
        return False
    return "updated_after" not in query or item.get("updated_at", "~") > query["updated_after"]


def agent(iid):
    """What cloud agents add to one issue. FakeGitLab does the same."""
    return one_of("agents").get(str(iid), {}) if arguments.agents else {}


def move(iid, before, after, date, user):
    """What the label events say once the labels of the issue went from `before` to `after`."""
    changes = [(name, "remove") for name in before if name not in after]
    changes += [(name, "add") for name in after if name not in before]
    for name, action in changes:
        number = 100000 + sum(map(len, moved.values()))
        event = dict(id=number, user=user, created_at=date, resource_type="Issue", action=action)
        moved.setdefault(iid, []).append({**event, "label": {"id": number, "name": name}})


def relabel(issues):
    """As "agent" on the standard input asked. The issues are kept, so a change is made once."""
    for issue in issues:
        change = relabelled.pop(issue["iid"], None)
        if change:
            label, text, date = change
            labels = [one for one in issue["labels"] if not one.startswith("agent::")] + [label]
            move(issue["iid"], issue["labels"], labels, date, bot)
            if text:
                note = dict(id=200000 + len(said), body=text, author=bot, created_at=date, system=False)
                said.append({**note, "noteable_iid": issue["iid"]})
            issue.update(labels=labels, updated_at=date)
    return issues


def in_pipeline(item):
    """What it is while the pipeline is as asked: "when" holds what differs. FakeGitLab does the same."""
    item = dict(item)
    return {**item, **item.pop("when", {}).get(pipeline, {})}


def approved(people):
    """Once it is no draft, its reviewers have approved it. FakeGitLab does the same."""
    return dict(approved=True, approvals_required=1, approvals_left=0, approved_by=[{"user": one} for one in people])


class GitLab(BaseHTTPRequestHandler):
    def reply(self, status, value, **headers):
        self.send(status, json.dumps(value).encode(), **headers)

    def items(self, name):
        if name in kept:
            return relabel(kept[name]) if name == "issues" else kept[name]
        items = one_of(name)
        if name == "merge_requests":
            return [{**item, **changed.get(item["iid"], {})} for item in items]
        if name == "issues" and arguments.tickets is not None:
            items = list(repeated(items, arguments.tickets))
        if name == "issues":
            for item in items:
                item["labels"] = item["labels"] + agent(item["iid"]).get("labels", [])
            relabel(items)
        if arguments.no_epics:
            for item in items:
                item.pop("epic", None)
        if arguments.writes or (arguments.agents and name == "issues"):
            kept[name] = items
        return items

    def issue(self, iid):
        return next((issue for issue in self.items("issues") if issue["iid"] == iid), None)

    def not_found(self):
        self.reply(404, {"message": "404 Not Found"})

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
        if error and (not failing or lists.get(path) in failing):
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
            found = self.issue(int(one[1]))
            return self.reply(200, found) if found else self.not_found()
        request = re.fullmatch(r"projects/atelier%2Fweb/merge_requests/(\d+)(?:/(approvals|diffs))?", path)
        piped = re.fullmatch(r"projects/42/pipelines/(\d+)/(jobs|bridges)", path)
        if request or piped:
            return self.merge_request(request, piped, query)
        more = re.fullmatch(r"projects/atelier%2Fweb/issues/(\d+)/(resource_label_events|related_merge_requests)", path)
        if more and arguments.agents:
            iid, key = int(more[1]), "label_events" if more[2] == "resource_label_events" else more[2]
            if not self.issue(iid):
                return self.not_found()
            found = agent(iid).get(key, []) + (moved.get(iid, []) if key == "label_events" else [])
            return self.paged(found, query)
        noted = re.fullmatch(r"projects/atelier%2Fweb/issues/(\d+)/notes", path)
        of_agents = arguments.agents and path == "projects/atelier%2Fweb/issues"
        name = "comments" if noted else "issues" if of_agents else lists.get(path)
        if name is None or (name == "epics" and arguments.no_epics):
            return self.reply(404, {"message": "404 Not Found"})
        items = self.items(name)
        if noted:
            iid = int(noted[1])
            if all(issue["iid"] != iid for issue in self.items("issues")):
                return self.reply(404, {"message": "404 Not Found"})
            items = [item for item in items + notified if item["noteable_iid"] == iid]
            if arguments.agents:
                items = items + agent(iid).get("notes", []) + [note for note in said if note["noteable_iid"] == iid]
                items.sort(key=lambda item: item["created_at"], reverse=query.get("sort") == "desc")
        labels = set(filter(None, query.get("labels", "").split(",")))
        matching = [item for item in items if query.get("state") in (None, item.get("state"))]
        if name in inbox:
            matching = [item for item in matching if expected(item, query)]
        self.paged([item for item in matching if labels <= set(item.get("labels", []))], query)

    def one_request(self, iid):
        """As GitLab gives it alone. What was changed wins over the file of the details. FakeGitLab does the same."""
        found = next((one for one in self.items("merge_requests") if one["iid"] == iid), None)
        if not found:
            return None
        more = one_of("merge_request_details")[str(iid)]["more"]
        found = {**more, **found}
        head = found["head_pipeline"]
        return {**found, "head_pipeline": head and in_pipeline(head)}

    def merge(self, iid, fields):
        """Only the commit that is named, and only what can be merged."""
        found = self.one_request(iid)
        if not found:
            return self.not_found()
        if fields.get("sha") != found["sha"]:
            return self.reply(409, {"message": "SHA does not match HEAD of source branch"})
        if (found["state"], found["detailed_merge_status"], found["draft"]) != ("opened", "mergeable", False):
            return self.reply(405, {"message": "405 Method Not Allowed"})
        change_request(iid, state="merged", detailed_merge_status="not_open")
        self.reply(200, self.one_request(iid))

    def merge_request(self, request, piped, query):
        details = one_of("merge_request_details")
        if piped:
            pipelines = [(one["more"]["head_pipeline"] or {}).get("id") for one in details.values()]
            if int(piped[1]) not in pipelines:
                return self.not_found()
            jobs = list(details.values())[pipelines.index(int(piped[1]))]["jobs"] if piped[2] == "jobs" else []
            return self.paged([in_pipeline(job) for job in jobs], query)
        found = self.one_request(int(request[1]))
        if not found:
            return self.not_found()
        more = details[request[1]]
        if request[2] == "diffs":
            return self.paged(more["diffs"], query)
        if request[2]:
            return self.reply(200, more["approvals"] if found["draft"] else approved(found["reviewers"]))
        self.reply(200, found)

    def paged(self, items, query):
        page, size = int(query.get("page", 1)), int(query.get("per_page", 20))
        more = str(page + 1) if page * size < len(items) else ""
        self.reply(200, items[(page - 1) * size : page * size], X_Next_Page=more)

    def do_PUT(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if error and not failing:
            return self.reply(error, {"message": str(error)}, **({"Retry_After": "120"} if error == 429 else {}))
        if self.headers.get("PRIVATE-TOKEN", "refused") == "refused":
            return self.reply(401, {"message": "401 Unauthorized"})
        if not arguments.writes:
            return self.reply(403, {"message": "403 Forbidden"})
        if body and self.headers.get("Content-Type") != "application/json":
            return self.reply(415, {"message": "415 Unsupported Media Type"})
        try:
            fields = json.loads(body or b"{}")
        except ValueError:
            return self.reply(400, {"message": "400 Bad request"})
        path = urllib.parse.urlsplit(self.path).path.removeprefix("/api/v4/")
        merging = re.fullmatch(r"projects/atelier%2Fweb/merge_requests/(\d+)/merge", path)
        if merging and self.command == "PUT":
            with lock:
                return self.merge(int(merging[1]), fields)
        match = re.fullmatch(r"projects/atelier%2Fweb/issues(?:/(\d+)(/notes(?:/(\d+))?)?)?", path)
        if not match:
            return self.not_found()
        iid, notes, note = int(match[1]) if match[1] else None, bool(match[2]), int(match[3]) if match[3] else None
        route = (self.command, iid is not None, notes, note is not None)
        with lock:
            if route == ("POST", False, False, False):
                return self.create(fields)
            if iid is not None and not self.issue(iid):
                return self.not_found()
            if route == ("PUT", True, False, False):
                return self.reply(200, self.change(iid, fields))
            if route == ("POST", True, True, False):
                return self.comment(iid, fields)
            if route == ("DELETE", True, True, True):
                return self.remove(iid, note)
        self.reply(405, {"message": "405 Method Not Allowed"})

    do_POST = do_DELETE = do_PUT

    def apply(self, issue, fields):
        """With --agents, of the labels of one scope the last one stays, and the label events say what changed."""
        issue.update({key: fields[key] for key in ("title", "description") if key in fields})
        removed = fields.get("remove_labels", "").split(",")
        labels = [label for label in issue["labels"] if label not in removed]
        added = fields.get("add_labels", fields.get("labels", ""))
        added = [label for label in added.split(",") if label and label not in labels]
        if arguments.agents:
            scopes = {label.rpartition("::")[0] for label in added} - {""}
            labels = [label for label in labels if label.rpartition("::")[0] not in scopes]
            move(issue["iid"], issue["labels"], labels + added, issue["updated_at"], one_of("user"))
        issue["labels"] = labels + added
        if "assignee_ids" in fields:
            members = {member["id"]: member for member in self.items("members")}
            # Zero is nobody.
            issue["assignees"] = [members[id] for id in fields["assignee_ids"] if id in members]
        if fields.get("state_event") == "close":
            issue.update(state="closed", closed_at=issue["updated_at"])
        elif fields.get("state_event") == "reopen":
            issue.update(state="opened", closed_at=None)

    def change(self, iid, fields):
        issue = self.issue(iid)
        issue["updated_at"] = now()
        self.apply(issue, fields)
        return issue

    def create(self, fields):
        if not fields.get("title"):
            return self.reply(400, {"message": "400 Bad request"})
        issues = self.items("issues")
        iid, date = numbered(issues, "iid"), now()
        issue = dict(
            id=numbered(issues, "id"), iid=iid, project_id=42, title="", description=None, state="opened",
            labels=[], assignees=[], author=one_of("user"), due_date=None, created_at=date, updated_at=date,
            closed_at=None, web_url=f"https://gitlab.example/atelier/web/-/issues/{iid}", user_notes_count=0,
            merge_requests_count=0,
        )
        self.apply(issue, fields)
        milestones = [other["milestone"] for other in issues if other.get("milestone")]
        epics = [] if arguments.no_epics else self.items("epics")
        for key, items in (("milestone", milestones), ("epic", epics)):
            found = next((item for item in items if item["id"] == fields.get(f"{key}_id")), None)
            if found:
                issue[key] = found
        issues.append(issue)
        self.reply(201, issue)

    def comment(self, iid, fields):
        if not fields.get("body"):
            return self.reply(400, {"message": "400 Bad request"})
        comments = self.items("comments")
        note = dict(
            id=numbered(comments, "id"), body=fields["body"], author=one_of("user"), created_at=now(), system=False,
            noteable_iid=iid,
        )
        comments.append(note)
        self.change(iid, {})
        self.issue(iid)["user_notes_count"] += 1
        self.reply(201, note)

    def remove(self, iid, id):
        comments = self.items("comments")
        found = next((note for note in comments if note.get("id") == id and note.get("noteable_iid") == iid), None)
        if not found:
            return self.not_found()
        comments.remove(found)
        self.change(iid, {})
        self.issue(iid)["user_notes_count"] -= 1
        self.send_response(204)
        self.end_headers()


def change_request(iid, **fields):
    changed[iid] = {**changed.get(iid, {}), **fields, "updated_at": now()}


def push():
    """A commit that nobody has seen."""
    sha = f"{time.time_ns():040x}"
    refs = one_of("merge_request_details")["328"]["more"]["diff_refs"]
    change_request(328, sha=sha, diff_refs={**refs, "head_sha": sha})


parser = argparse.ArgumentParser()
parser.add_argument("port", nargs="?", type=int, default=8929)
parser.add_argument("--tickets", type=int)
parser.add_argument("--no-epics", action="store_true")
parser.add_argument("--writes", action="store_true")
parser.add_argument("--agents", action="store_true")
arguments = parser.parse_args()
kept.update(recent())
server = ThreadingHTTPServer(("127.0.0.1", arguments.port), GitLab)
threading.Thread(target=server.serve_forever, daemon=True).start()
print(f"http://127.0.0.1:{server.server_port}/atelier/web", flush=True)
for line in sys.stdin:
    if line.strip() in ("running", "failed", "success"):
        pipeline = line.strip()
    elif line.strip() in words:
        change_request(328, **words[line.strip()])
    elif line.strip() == "push":
        push()
    elif line.startswith("notify "):
        notify(line.strip().removeprefix("notify "))
    elif line.startswith("agent "):
        _, iid, label, *text = line.strip().split(maxsplit=3)
        relabelled[int(iid)] = (label, text[0] if text else None, now())
    else:
        status, *failing = line.split() or [None]
        error = int(status) if status else None
