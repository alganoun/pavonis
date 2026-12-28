#!/usr/bin/env python3
"""A made-up Codex for the tests: its server answers as `codex app-server` does, and its terminal does what it is sent.

usage: codex app-server --listen unix://PATH      the server, with one conversation
       codex [--remote unix://PATH]               the terminal, which reads one word per line

The terminal tells the server its words: `ask` asks for a permission, `new` opens another conversation, `change` makes
the server answer as nothing that Pavonis knows. With FAKE_CODEX=broken the server does not start.
"""
import base64
import hashlib
import json
import os
import signal
import socket
import struct
import sys
import threading

lock = threading.Lock()
clients = []
threads = {}
state = {"shown": None, "changed": False, "made": 0, "asked": None}


def frame(text):
    data = text.encode()
    size = len(data)
    head = bytes([0x81, size]) if size < 126 else bytes([0x81, 126]) + struct.pack(">H", size)
    return head + data


def say(message, only=None):
    for client in [only] if only else list(clients):
        try:
            client.sendall(frame(json.dumps(message)))
        except OSError:
            clients.remove(client)


def notify(method, **parameters):
    say({"method": method, "params": parameters})


def described(name):
    return {"id": name, "ephemeral": False, "parentThreadId": None}


def open_thread():
    name = f"thread-{len(threads) + 1}"
    threads[name] = []
    state["shown"] = name
    notify("thread/started", thread=described(name))


def item(kind, **more):
    state["made"] += 1
    return {"type": kind, "id": f"item-{state['made']}", **more}


def begin(thread, text):
    turn = {"id": f"turn-{state['made']}", "status": "inProgress", "startedAt": 1000, "error": None, "items": []}
    threads[thread].append(turn)
    notify("thread/status/changed", threadId=thread, status={"type": "active"})
    notify("turn/started", threadId=thread, turn=turn)
    put(thread, turn, item("userMessage", content=[{"type": "text", "text": text}]))
    return turn


def put(thread, turn, new):
    turn["items"].append(new)
    notify("item/completed", threadId=thread, turnId=turn["id"], item=new)


def end(thread, turn, status="completed"):
    turn.update(status=status, completedAt=1010)
    notify("turn/completed", threadId=thread, turn=turn)
    # Its terminal shows it, so it is read.
    notify("thread/readState/changed", threadId=thread, readState={"firstUnread": None})


def command(words):
    """What the terminal was sent."""
    thread = state["shown"]
    if words == "new":
        open_thread()
    elif words == "change":
        state["changed"] = True
        notify("item/completed", threadId=thread, item={"kind": "message"})
    elif words == "ask":
        turn = begin(thread, "Publie")
        run = item("commandExecution", command="/bin/zsh -lc 'touch x'", commandActions=[], status="inProgress")
        put(thread, turn, run)
        state["asked"] = (thread, turn, run)
        say({
            "id": 0, "method": "item/commandExecution/requestApproval",
            "params": {"threadId": thread, "itemId": run["id"], "command": run["command"],
                       "availableDecisions": ["accept", "cancel"]},
        })
    elif words == "work":
        begin(thread, "Attends")
    else:
        turn = begin(thread, words)
        put(thread, turn, item("agentMessage", text=f"Réponse à **{words}**."))
        end(thread, turn)


def answer(client, message):
    if "method" not in message:
        thread, turn, run = state["asked"]
        decision = message["result"]["decision"]
        notify("serverRequest/resolved", threadId=thread, requestId=message["id"])
        run["status"] = "completed" if decision == "accept" else "declined"
        notify("item/completed", threadId=thread, turnId=turn["id"], item=run)
        end(thread, turn, "completed" if decision == "accept" else "interrupted")
        return
    method, given = message["method"], message.get("params", {})
    if "id" not in message:
        return
    thread = given.get("threadId")
    turns = threads.get(thread, [])
    error = result = None
    if state["changed"]:
        error = {"code": -32601, "message": "unknown method"}
    elif method == "initialize":
        result = {"userAgent": "codex-tui/9.9.9 (made up)"}
    elif method == "thread/loaded/list":
        result = {"data": list(threads)}
    elif method == "thread/read":
        result = {"thread": described(thread)}
    elif method == "thread/resume" and not turns:
        error = {"code": -32600, "message": "no rollout found"}
    elif method == "thread/resume":
        result = {"thread": described(thread)}
    elif method == "thread/turns/list":
        # One at a time, so that a page is not all of it.
        place = int(given.get("cursor") or 0)
        after = str(place + 1) if place + 1 < len(turns) else None
        result = {"data": turns[place:place + 1], "nextCursor": after}
    elif method == "turn/interrupt":
        end(thread, turns[-1], "interrupted")
        result = {}
    elif method in ("turn/start", "turn/steer"):
        command(given["input"][0]["text"])
        result = {}
    elif method == "fake/word":
        command(given["word"])
        result = {}
    else:
        result = {}
    say({"id": message["id"], **({"error": error} if error else {"result": result})}, only=client)


def read(connection):
    def exactly(count):
        data = b""
        while len(data) < count:
            new = connection.recv(count - len(data))
            if not new:
                raise ConnectionError
            data += new
        return data

    first, second = exactly(2)
    size = second & 0x7F
    if size > 125:
        size = struct.unpack(*((">H", exactly(2)) if size == 126 else (">Q", exactly(8))))[0]
    mask = exactly(4) if second & 0x80 else b"\0" * 4
    return first & 15, bytes(byte ^ mask[place % 4] for place, byte in enumerate(exactly(size)))


def serve_one(connection):
    greeting = b""
    while b"\r\n\r\n" not in greeting:
        greeting += connection.recv(1)
    key = [line.split(b": ")[1] for line in greeting.split(b"\r\n") if line.lower().startswith(b"sec-websocket-key")][0]
    accepted = base64.b64encode(hashlib.sha1(key + b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest()).decode()
    connection.sendall(
        f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nSec-WebSocket-Accept: {accepted}\r\n\r\n".encode())
    with lock:
        clients.append(connection)
    try:
        while True:
            kind, data = read(connection)
            if kind == 8:
                break
            with lock:
                answer(connection, json.loads(data))
    except OSError:
        pass
    with lock:
        if connection in clients:
            clients.remove(connection)


def serve(path):
    if os.environ.get("FAKE_CODEX") == "broken":
        sys.exit(1)
    # As Codex does: a path that is too long for a socket is a link to a short one.
    short = f"/tmp/fake-codex-{os.getpid()}"
    listener = socket.socket(socket.AF_UNIX)
    listener.bind(short)
    listener.listen()
    threads["thread-1"] = []
    state["shown"] = "thread-1"
    os.symlink(short, path)
    try:
        while True:
            threading.Thread(target=serve_one, args=(listener.accept()[0],), daemon=True).start()
    finally:
        os.unlink(short)
        os.unlink(path)


def terminal(path):
    link = None
    if path:
        link = socket.socket(socket.AF_UNIX)
        link.connect(os.path.realpath(path))
        link.sendall(b"GET / HTTP/1.1\r\nSec-WebSocket-Key: made-up\r\n\r\n")
        while not link.recv(4096).endswith(b"\r\n\r\n"):
            pass
        threading.Thread(target=lambda: [None for _ in iter(lambda: link.recv(65536), b"")], daemon=True).start()
    print("ready", flush=True)
    for line in sys.stdin:
        words = line.strip()
        if words in ("blocked", "working"):
            print(f"\033]7501;state={words}:app=codex\007", end="", flush=True)
        elif link:
            data = json.dumps({"id": 1, "method": "fake/word", "params": {"word": words}}).encode()
            size = bytes([0x80 | len(data)]) if len(data) < 126 else bytes([0xFE]) + struct.pack(">H", len(data))
            link.sendall(b"\x81" + size + b"\0\0\0\0" + data)
        print(f"[{words}]", flush=True)


if __name__ == "__main__":
    for number in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, lambda *_: sys.exit(0))
    arguments = sys.argv[1:]
    where = [word.removeprefix("unix://") for word in arguments if word.startswith("unix://")]
    if "app-server" in arguments:
        serve(where[0])
    else:
        terminal(where[0] if where else None)
