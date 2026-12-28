#!/usr/bin/env python3
"""A made-up model for the real Codex and OpenCode, to try their conversation page without any quota.

usage: fake-openai.py [port] [--slow SECONDS] [--log FILE]
The port is 8941 by default. Give each program folders of its own, never those of the user:
  Codex:    CODEX_HOME=<folder> codex, with this in <folder>/config.toml:
              check_for_update_on_startup = false      # else a message can answer its question, and update it
              model = "made-up"
              model_provider = "fake"
              [model_providers.fake]
              name = "fake"
              base_url = "http://127.0.0.1:8941/v1"
  OpenCode: XDG_DATA_HOME, XDG_CONFIG_HOME, XDG_STATE_HOME and XDG_CACHE_HOME in <folder>, with `settings` below in
            <config folder>/opencode/opencode.json. `opencode service set port <other>` first: the user's has the usual one.
The message of the user chooses the answer, by a word that it holds: see `scenarios`. Any other word gets a short text.
"""

import argparse
import json
import re
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TABLE = """Le remboursement maximal passe à **168 €**.

| Cas | Payé | Plafond |
|---|---|---|
| Simple | 180 € | 168 € |
| Dépassé | 180 € | 0 € |

Les montants négatifs sont refusés dans `refund.ts`.
"""
PATCH = """*** Begin Patch
*** Update File: refund.ts
@@
-  return paid - refunded
+  return Math.max(0, paid - 12 - refunded)
*** End Patch"""


def settings(port):
    """What `opencode.json` holds to use this model."""
    model = {"name": "made-up", "limit": {"context": 100000, "output": 10000}}
    options = {"baseURL": f"http://127.0.0.1:{port}/v1", "apiKey": "made-up"}
    fake = {"npm": "@ai-sdk/openai-compatible", "name": "fake", "options": options, "models": {"made-up": model}}
    return {"model": "fake/made-up", "provider": {"fake": fake}, "permission": {"bash": "ask"}, "autoupdate": False}


def shell(command, **more):
    return ("shell", {"command": command, **more})


def scenarios():
    # Each one is a list of messages, and each message a list of texts and tools.
    return {
        "frais": [
            ["Je vais calculer le plafond à partir du solde net.", shell("cat refund.ts")],
            [("patch", {"patch": PATCH})],
            [shell("sleep 3; echo 3 tests passed")],
            [TABLE],
        ],
        "question": [["Une règle manque au ticket.", ("ask", {})], ["C'est noté."]],
        "permission": [["Je publie le résultat.", shell("touch /tmp/published", asks=True)], ["C'est publié."]],
        "échec": [["Un outil va échouer.", shell("echo '1 failed'; exit 1")], ["Il a échoué, comme prévu."]],
        "long": [["".join(f"Ligne {n} de la réponse.\n\n" for n in range(1, 61))]],
        "attends": [[shell("sleep 60")], ["Fini."]],
    }


def tool_of(kind, given, names):
    """The tool of this program that does it, with its own fields. The names are those of its request."""
    question = "Un remboursement partiel garde-t-il les 12 € de frais ?"
    options = [
        {"label": "Oui, toujours", "description": "Les frais ne sont jamais rendus"},
        {"label": "Non, au prorata", "description": "Une part des frais est rendue"},
    ]
    if kind == "shell":
        if "exec_command" in names:
            more = {"sandbox_permissions": "require_escalated", "justification": "Publier ?"} if given.get("asks") else {}
            return "exec_command", {"cmd": given["command"], **more}
        name = next((name for name in ("shell_command", "shell", "bash") if name in names), "bash")
        return name, {"command": given["command"], "description": "Une commande"}
    if kind == "patch":
        if "apply_patch" in names:
            return "apply_patch", {"input": given["patch"], "patchText": given["patch"]}
        if "exec_command" in names:
            return "exec_command", {"cmd": f"apply_patch <<'EOF'\n{given['patch']}\nEOF"}
        old, new = (re.search(rf"^\{sign}  (.*)$", given["patch"], re.M).group(1) for sign in "-+")
        fields = {"filePath": "refund.ts", "path": "refund.ts", "oldString": old, "newString": new}
        return "edit", fields
    asked = {"id": "frais", "header": "Frais", "question": question, "options": options}
    return ("request_user_input" if "request_user_input" in names else "question"), {"questions": [asked]}


def typed(content):
    texts = [content] if isinstance(content, str) else [b.get("text", "") for b in content or [] if isinstance(b, dict)]
    return "\n".join(texts)


def answer(messages):
    """The next message of the scenario that the last text of the user chose."""
    said, steps = "", 0
    for message in messages:
        kind = message.get("type", "message")
        if kind == "message" and message.get("role") == "user":
            text = typed(message.get("content"))
            if text and not text.lstrip().startswith(("<", "#")):
                said, steps = text, 0
        elif kind in ("function_call_output", "custom_tool_call_output") or message.get("role") == "tool":
            steps += 1
    for word, messages in scenarios().items():
        if word in said:
            return messages[steps] if steps < len(messages) else ["Fini."]
    return [f"Bien reçu : {said[:60]}"]


class Model(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"] or 0))
        request = json.loads(body)
        if arguments.log:
            with open(arguments.log, "a") as log:
                log.write(json.dumps({"path": self.path, "body": request}, ensure_ascii=False) + "\n")
        messages = request.get("input") or request.get("messages") or []
        if isinstance(messages, str):
            messages = [{"role": "user", "content": messages}]
        tools = request.get("tools") or []
        kinds = {(tool.get("function") or tool).get("name"): tool.get("type") for tool in tools}
        # Codex puts some of its tools in a namespace.
        self.spaces = {inner["name"]: tool["name"] for tool in tools for inner in tool.get("tools", [])}
        kinds.update(dict.fromkeys(self.spaces, "function"))
        said = answer(messages) if tools else ["Remboursement partiel"]
        said = [part if isinstance(part, str) else tool_of(*part, kinds) for part in said]
        print([part if isinstance(part, str) else part[0] for part in said], flush=True)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        if self.path.endswith("/responses"):
            self.say_responses(said, kinds)
        else:
            self.say_completions(said)

    def pieces(self, text):
        for piece in re.findall(r"\S+\s*|\s+", text):
            yield piece
            time.sleep(arguments.slow)

    def say_responses(self, said, kinds):
        id, output = f"resp_{uuid.uuid4().hex}", []
        self.event({"type": "response.created", "response": {"id": id}})
        for index, part in enumerate(said):
            if isinstance(part, str):
                item = {"type": "message", "id": f"msg_{uuid.uuid4().hex}", "role": "assistant", "content": []}
                self.event({"type": "response.output_item.added", "output_index": index, "item": item})
                for piece in self.pieces(part):
                    place = {"item_id": item["id"], "output_index": index, "content_index": 0}
                    self.event({"type": "response.output_text.delta", **place, "delta": piece})
                item = {**item, "content": [{"type": "output_text", "text": part}]}
            else:
                name, given = part
                item = {"id": f"fc_{uuid.uuid4().hex}", "call_id": f"call_{uuid.uuid4().hex[:20]}", "name": name}
                if kinds.get(name) == "custom":
                    item |= {"type": "custom_tool_call", "input": given["input"]}
                else:
                    item |= {"type": "function_call", "arguments": json.dumps(given)}
                    if name in self.spaces:
                        item["namespace"] = self.spaces[name]
            self.event({"type": "response.output_item.done", "output_index": index, "item": item})
            output.append(item)
        usage = {"input_tokens": 1000, "output_tokens": 10, "total_tokens": 1010}
        self.event({"type": "response.completed", "response": {"id": id, "output": output, "usage": usage}})

    def say_completions(self, said):
        def chunk(delta, reason=None, **more):
            choice = {"index": 0, "delta": delta, "finish_reason": reason}
            self.event({"id": "c", "object": "chat.completion.chunk", "model": "made-up", "choices": [choice], **more})

        tools = [part for part in said if not isinstance(part, str)]
        for part in said:
            if isinstance(part, str):
                for piece in self.pieces(part):
                    chunk({"role": "assistant", "content": piece})
        for index, (name, given) in enumerate(tools):
            call = {"index": index, "id": f"call_{uuid.uuid4().hex[:20]}", "type": "function"}
            chunk({"tool_calls": [{**call, "function": {"name": name, "arguments": json.dumps(given)}}]})
        usage = {"prompt_tokens": 1000, "completion_tokens": 10, "total_tokens": 1010}
        chunk({}, "tool_calls" if tools else "stop", usage=usage)
        self.wfile.write(b"data: [DONE]\n\n")

    def event(self, value):
        head = f"event: {value['type']}\n" if "type" in value else ""
        self.wfile.write(f"{head}data: {json.dumps(value)}\n\n".encode())
        self.wfile.flush()

    def do_GET(self):
        data = json.dumps({"object": "list", "data": [{"id": "made-up", "object": "model"}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("port", nargs="?", type=int, default=8941)
    parser.add_argument("--slow", type=float, default=0.03)
    parser.add_argument("--log")
    parser.add_argument("--settings", action="store_true", help="print what opencode.json holds, and end")
    arguments = parser.parse_args()
    if arguments.settings:
        print(json.dumps(settings(arguments.port), indent=2))
    else:
        server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Model)
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        server.serve_forever()
