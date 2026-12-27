#!/usr/bin/env python3
"""A made-up model for the real Claude Code, to try the conversation page without any quota.

usage: fake-claude.py [port] [--slow SECONDS]
The port is 8940 by default. Start Claude Code with settings of its own, never those of the user:
  CLAUDE_CONFIG_DIR=<empty folder> ANTHROPIC_BASE_URL=http://127.0.0.1:8940 ANTHROPIC_API_KEY=made-up claude
The message of the user chooses the answer, by a word that it holds: see `scenarios`. Any other word gets a short text.
`--slow` is the wait between two pieces of text.
"""

import argparse
import json
import re
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BEFORE = """export function maximum(paid: number, refunded: number) {
  return paid - refunded
}
"""
AFTER = """export const FEE = 12

export function maximum(paid: number, refunded: number) {
  return Math.max(0, paid - FEE - refunded)
}
"""
TABLE = """Le remboursement maximal passe à **168 €**. Si les remboursements précédents dépassent déjà le solde net, le plafond reste à zéro.

| Cas | Payé | Plafond |
|---|---|---|
| Simple | 180 € | 168 € |
| Dépassé | 180 € | 0 € |

Les montants négatifs sont refusés à l'entrée, dans `refund.ts`.
"""
QUESTION = {
    "question": "Un remboursement partiel garde-t-il les 12 € de frais ?",
    "header": "Frais",
    "multiSelect": False,
    "options": [
        {"label": "Oui, toujours", "description": "Les frais ne sont jamais rendus"},
        {"label": "Non, au prorata", "description": "Une part des frais est rendue"},
    ],
}


def tool(name, **given):
    return {"type": "tool_use", "id": f"toolu_{uuid.uuid4().hex[:24]}", "name": name, "input": given}


def scenarios(folder):
    file = f"{folder}/refund.ts"
    read = tool("Read", file_path=file)
    # Each one is a list of messages, and each message a list of texts and tools.
    return {
        "frais": [
            ["Je vais calculer le plafond à partir du solde net et ajouter trois tests de non-régression.", read],
            [tool("Edit", file_path=file, old_string=BEFORE, new_string=AFTER)],
            [tool("Bash", command="sleep 6; echo 3 tests passed", description="Exécuter les tests ciblés")],
            [TABLE],
        ],
        "question": [["Une règle manque au ticket.", tool("AskUserQuestion", questions=[QUESTION])], ["C'est noté."]],
        "permission": [
            ["Je publie le résultat.", tool("Bash", command="touch published", description="Publier le résultat")],
            ["C'est publié."],
        ],
        "échec": [
            [
                "Deux outils vont échouer.",
                tool("Bash", command="echo 'refund.test.ts: 1 failed'; exit 1", description="Lancer les tests"),
                tool("Read", file_path=f"{folder}/missing.ts"),
            ],
            ["Les deux ont échoué, comme prévu."],
        ],
        "image": [[tool("Read", file_path=f"{folder}/picture.png")], ["L'image montre un reçu."]],
        "délègue": [
            [
                "Je confie la recherche à un sous-agent.",
                tool("Agent", description="Chercher les appels", prompt="cherche les appels", subagent_type="Explore"),
            ],
            ["Le sous-agent a trouvé un appel."],
        ],
        "cherche": [["Je lis le fichier.", read], ["Un seul appel, dans refund.ts."]],
        # The API says no.
        "panne": [["panne"]],
        "long": [["".join(f"Ligne {n} de la réponse.\n\n" for n in range(1, 61))]],
        "plan": [[tool("ExitPlanMode", plan="# Plan\n\n1. Lire\n2. Corriger")], ["Je commence."]],
        "outils": [[f"Étape {n}.", read] for n in range(1, 41)] + [["Quarante lectures."]],
    }


def text_of(message):
    """What the user typed last in it. Claude Code adds reminders, and joins messages that follow each other."""
    content = message["content"]
    texts = [content] if isinstance(content, str) else [block["text"] for block in content if block["type"] == "text"]
    added = r"<system-reminder>.*?</system-reminder>|\[Request interrupted[^\]]*\]"
    typed = [text for text in (re.sub(added, "", text, flags=re.S).strip() for text in texts) if text]
    return typed[-1] if typed else ""


def answer(request):
    """The next message of the scenario that the last text of the user chose."""
    if not request.get("tools"):
        return ["Remboursement partiel"]
    said, steps = "", 0
    for message in request["messages"]:
        if message["role"] == "assistant":
            steps += 1
        elif message["role"] == "user" and (text := text_of(message)):
            said, steps = text, 0
    if "summary" in said and "conversation" in said:
        return ["<summary>Le plafond a été corrigé.</summary>"]
    known = re.search(r"working directory: (.+)", json.dumps(request, ensure_ascii=False).replace("\\n", "\n"))
    folder = known.group(1).strip() if known else "/tmp"
    for word, messages in scenarios(folder).items():
        if word in said:
            return messages[steps] if steps < len(messages) else ["Fini."]
    return [f"Bien reçu : {said[:60]}"]


class Model(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if "count_tokens" in self.path:
            return self.whole({"input_tokens": 1000})
        if "/messages" not in self.path:
            return self.whole({})
        said = answer(request)
        if said == ["panne"]:
            error = {"type": "invalid_request_error", "message": "Made-up error"}
            return self.whole({"type": "error", "error": error}, status=400)
        blocks = [{"type": "text", "text": block} if isinstance(block, str) else block for block in said]
        print([block.get("name") or block["text"][:50] for block in blocks], flush=True)
        reason = "tool_use" if blocks[-1]["type"] == "tool_use" else "end_turn"
        message = {"id": f"msg_{uuid.uuid4().hex[:24]}", "type": "message", "role": "assistant"}
        message |= {"model": request["model"], "usage": {"input_tokens": 1000, "output_tokens": 1}}
        if not request.get("stream"):
            return self.whole({**message, "content": blocks, "stop_reason": reason, "stop_sequence": None})
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        self.event("message_start", message={**message, "content": [], "stop_reason": None, "stop_sequence": None})
        for index, block in enumerate(blocks):
            if block["type"] == "text":
                self.event("content_block_start", index=index, content_block={"type": "text", "text": ""})
                for piece in re.findall(r"\S+\s*|\s+", block["text"]):
                    self.event("content_block_delta", index=index, delta={"type": "text_delta", "text": piece})
                    time.sleep(arguments.slow)
            else:
                self.event("content_block_start", index=index, content_block={**block, "input": {}})
                given = {"type": "input_json_delta", "partial_json": json.dumps(block["input"])}
                self.event("content_block_delta", index=index, delta=given)
            self.event("content_block_stop", index=index)
        ended = {"stop_reason": reason, "stop_sequence": None}
        self.event("message_delta", delta=ended, usage={"output_tokens": 100})
        self.event("message_stop")

    def event(self, kind, **fields):
        self.wfile.write(f"event: {kind}\ndata: {json.dumps({'type': kind, **fields})}\n\n".encode())
        self.wfile.flush()

    def do_GET(self):
        self.whole({"data": []})

    def do_HEAD(self):
        self.whole({})

    def whole(self, value, status=200):
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("port", nargs="?", type=int, default=8940)
    parser.add_argument("--slow", type=float, default=0.03)
    arguments = parser.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Model)
    print(f"http://127.0.0.1:{server.server_port}", flush=True)
    server.serve_forever()
