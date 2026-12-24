#!/usr/bin/env python3
"""The Cloud Agents API of Cursor on this Mac, with made-up agents, to try the real window without Cursor.

usage: fake-cursor.py [port] [--host HOST]
The port is 8930 by default. The agents work on atelier/web of the host, which is 127.0.0.1:8929 by default: the one of
fake-gitlab.py. Open Pavonis with PAVONIS_CURSOR_API=http://127.0.0.1:8930. Any key but "refused" is taken. The account of
the key in the Keychain is then 127.0.0.1:8930, so the real key is not used.
Every request but the polls is printed. On the standard input:
"add Some title" starts an agent, as from the web. "running", "finished Some text", "error" or "cancelled" is what the
last run of the newest agent comes to, live: finished gives it a branch and a merge request too.
A number, such as 429, is the status of every answer from then on. An empty line ends that.
"""

import argparse
import datetime
import json
import queue
import re
import sys
import threading
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

lock = threading.Lock()
error = None
agents = []
# The queues of those who listen to a run, by its id.
listeners = {}
over = ("FINISHED", "ERROR", "CANCELLED", "EXPIRED")


def now(minutes=0):
    date = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=minutes)
    return date.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def add(name, status="CREATING", result=None, ago=0, identifier=None, url=None):
    agent = {"id": identifier or f"bc-{uuid.uuid4()}", "name": name, "status": "ACTIVE", "env": {"type": "cloud"}}
    agent.update(createdAt=now(ago), updatedAt=now(ago), runs=[], git=None)
    agent["url"] = f"https://cursor.test/agents/{agent['id']}"
    agent["repos"] = [{"url": url or f"https://{arguments.host}/atelier/web"}]
    agents.insert(0, agent)
    run(agent, ago)
    come(agent, status, result, max(0, ago - 20))
    return agent


def run(agent, ago=0):
    one = {"id": f"run-{uuid.uuid4()}", "agentId": agent["id"], "status": "CREATING"}
    one.update(createdAt=now(ago), updatedAt=now(ago))
    agent["runs"].insert(0, one)
    agent.update(latestRunId=one["id"], updatedAt=now(ago))
    return one


def come(agent, status, result=None, ago=0):
    last = agent["runs"][0]
    last.update(status=status, updatedAt=now(ago))
    agent["updatedAt"] = now(ago)
    if status == "FINISHED":
        last["result"] = result or "C’est fait."
        repository = agent["repos"][0]["url"]
        branch = {"repoUrl": repository.removeprefix("https://"), "branch": "cursor/recu-pdf"}
        agent["git"] = {"branches": [{**branch, "prUrl": f"{repository}/-/merge_requests/328"}]}
    for listener in listeners.get(last["id"], []):
        listener.put(status)


def shown(agent, *more):
    keys = ("id", "name", "status", "env", "url", "createdAt", "updatedAt", "latestRunId", *more)
    return {key: agent[key] for key in keys}


def shown_run(agent, one):
    return {**one, "git": agent["git"]} if agent["git"] else one


class Cursor(BaseHTTPRequestHandler):
    def reply(self, status, value, **headers):
        body = json.dumps(value).encode()
        self.send_response(status)
        for name, text in {"Content-Type": "application/json", "Content-Length": str(len(body)), **headers}.items():
            self.send_header(name.replace("_", "-"), text)
        self.end_headers()
        self.wfile.write(body)

    def refuse(self, status, code):
        self.reply(status, {"error": {"code": code, "message": code}}, **({"Retry_After": "120"} if status == 429 else {}))

    def handle_one(self, body):
        path = urllib.parse.urlsplit(self.path).path
        if error:
            return self.refuse(error, "made_up")
        if self.headers.get("Authorization", "Bearer refused") == "Bearer refused":
            return self.refuse(401, "unauthorized")
        if path == "/v1/agents" and body is None:
            return self.reply(200, {"items": [shown(agent) for agent in agents]})
        if path == "/v1/agents":
            if any(agent["id"] == body.get("agentId") for agent in agents):
                return self.refuse(409, "agent_id_conflict")
            agent = add(body.get("name") or "Sans nom", identifier=body.get("agentId"), url=body["repos"][0]["url"])
            return self.reply(200, {"agent": shown(agent, "repos"), "run": agent["runs"][0]})
        found = re.fullmatch(r"/v1/agents/([^/]+)(/runs)?(?:/([^/]+)/stream)?", path)
        agent = found and next((agent for agent in agents if agent["id"] == found[1]), None)
        if not agent:
            return self.refuse(404, "agent_not_found")
        if found[3]:
            return self.stream(agent, found[3])
        if not found[2]:
            return self.reply(200, shown(agent, "repos"))
        if body is None:
            return self.reply(200, {"items": [shown_run(agent, one) for one in agent["runs"]]})
        if agent["runs"][0]["status"] not in over:
            return self.refuse(409, "agent_busy")
        self.reply(200, {"run": run(agent)})

    def stream(self, agent, identifier):
        """Gives what is to be sent once the lock is free."""
        one = next((one for one in agent["runs"] if one["id"] == identifier), None)
        if not one:
            return self.refuse(404, "run_not_found")
        mine = queue.Queue()
        mine.put(one["status"])
        listeners.setdefault(identifier, []).append(mine)
        return mine

    def listen(self, mine):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        status = None
        try:
            while status not in over:
                try:
                    status = mine.get(timeout=30)
                    self.wfile.write(f'event: status\ndata: {json.dumps({"status": status})}\n\n'.encode())
                except queue.Empty:
                    self.wfile.write(b"event: heartbeat\ndata: {}\n\n")
            self.wfile.write(b"event: result\ndata: {}\n\nevent: done\ndata: {}\n\n")
        except OSError:
            print("a listener left", flush=True)

    def do_GET(self):
        with lock:
            mine = self.handle_one(None)
        if mine:
            print("listening to", self.path, flush=True)
            self.listen(mine)

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        print("POST", self.path, body, flush=True)
        with lock:
            self.handle_one(json.loads(body))

    def log_message(self, *_):
        pass


parser = argparse.ArgumentParser(usage=__doc__)
parser.add_argument("port", nargs="?", type=int, default=8930)
parser.add_argument("--host", default="127.0.0.1:8929")
arguments = parser.parse_args()
server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Cursor)
server.daemon_threads = True
print(f"PAVONIS_CURSOR_API=http://127.0.0.1:{server.server_port}", flush=True)
add("Traduire les e-mails de confirmation", "FINISHED", "Les trois e-mails sont traduits. Je garde le vouvoiement ?", 95)
threading.Thread(target=server.serve_forever, daemon=True).start()
for line in sys.stdin:
    word, _, text = line.strip().partition(" ")
    with lock:
        if word == "add":
            add(text or "Ajouter le reçu PDF")
        elif word.upper() in ("RUNNING", *over):
            come(agents[0], word.upper(), text)
        elif not word or word.isdigit():
            error = int(word) if word else None
        else:
            print("not understood:", line.strip(), flush=True)
threading.Event().wait()
