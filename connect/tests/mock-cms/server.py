"""
Mock Flute site for FluteGModConnect: the GameLink v1 endpoints the addon calls
(app/Core/Api/GameLink/PROTOCOL.md in the Flute CMS repository).

Accepts only X-Flute-Key + timestamp + nonce + signature (a bearer gets 401), signs every answer, answers one sync with 429 + Retry-After, re-delivers command 1 to
prove the addon's 24 h dedupe. Everything it saw is at GET /test/state.
"""

import hashlib
import hmac
import json
import sys
import time
from http.server import HTTPServer, BaseHTTPRequestHandler
from threading import Lock
from urllib.parse import urlsplit, parse_qs

TOKEN = "flute_srv_" + "0123456789abcdef" * 3
KEY = hashlib.sha256(TOKEN.encode()).hexdigest().encode()
KEY_ID = hashlib.sha256(KEY).hexdigest()[:32]
BASE = "/api/v1/link"
PLAYER = {"identity": {"type": "steam", "value": "76561198000000001"}, "name": "Alice"}


def command(cid, kind, command=None, action=None, args=None, player=None):
    return {"id": cid, "claim_token": f"c{cid}", "kind": kind, "command": command, "action": action,
            "args": args or {}, "player": player, "require_online": False, "delay": 0,
            "expires_at": None, "attempt": 1}


FIRST = [
    command(1, "raw", "say FluteGModConnect sync test passed"),
    command(2, "action", action="message.broadcast", args={"text": "Command queue works"}),
    command(3, "action", action="teleport.somewhere"),
    command(4, "raw", "say one; quit"),
    command(5, "action", action="group.add", args={"group": "vip"}, player=PLAYER),
    command(6, "action", action="notify.player", args={"title": "Store", "text": "Thanks!"}, player=PLAYER),
]
SECOND = [command(1, "raw", "say FluteGModConnect sync test passed")]

MENU = {"id": "root", "type": "page", "label": "Menu", "label_short": "Menu", "items": [
    {"id": "core.profile", "type": "page", "label": "Profile", "label_short": "Profile", "icon": "user", "items": [
        {"id": "core.profile.login", "type": "button", "label": "Sign in", "label_short": "Sign in",
         "icon": "key", "disabled": False, "action": {"type": "link_action"}}]},
]}

lock = Lock()
state = {
    "sync_count": 0, "last_sync_body": None, "acks": [], "events": [], "link_requests": [],
    "menu_actions": [], "signed_requests": 0, "bad_signatures": 0, "nonces": 0, "rate_limited": 0,
    "syncs_after_rate_limit": 0, "bearer_requests": 0,
}


def envelope(data):
    return {"data": data, "meta": {}, "errors": []}


def error(code, message):
    return {"data": None, "meta": {}, "errors": [{"code": code, "message": message}]}


def request_signature(key, ts, method, target, body, nonce):
    message = f"{ts}\n{method}\n{target}\n{hashlib.sha256(body).hexdigest()}\n{nonce}".encode()
    return "sha256=" + hmac.new(key, message, hashlib.sha256).hexdigest()


ZERO_KEY = hashlib.sha256(("flute_srv_" + "0" * 48).encode()).hexdigest().encode()
assert request_signature(ZERO_KEY, "1790000000000", "POST", "/api/v1/link/sync", b"{}", "0123456789abcdef0123456789abcdef") \
    == "sha256=509dbb33cb45c3632c295cbc3d9aed2784d5184729aa4210a11be4aa8aa88a29"


def signature_ok(method, target, headers, body):
    ts, sig = headers.get("X-Flute-Timestamp"), headers.get("X-Flute-Signature")
    nonce = headers.get("X-Flute-Nonce")
    if not ts or not sig or not nonce or abs(int(time.time() * 1000) - int(ts)) > 60_000:
        return False
    expected = request_signature(KEY, ts, method, target, body, nonce)
    return hmac.compare_digest(expected, sig)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print(f"[mock-cms] {fmt % args}", flush=True)

    def do_GET(self):
        if self.path == "/test/state":
            with lock:
                return self.reply(200, state, plain=True)
        if self.path == "/test/health":
            return self.reply(200, {"status": "ok"}, plain=True)
        self.route("GET", b"")

    def do_POST(self):
        self.route("POST", self.rfile.read(int(self.headers.get("Content-Length", 0))))

    def route(self, method, raw):
        self.nonce = self.headers.get("X-Flute-Nonce")
        if self.headers.get("Authorization") is not None:
            with lock:
                state["bearer_requests"] += 1
            return self.reply(401, error("unauthorized", "Unknown token."), plain=True)
        if self.headers.get("X-Flute-Key") != KEY_ID:
            return self.reply(401, error("unauthorized", "Unknown token."), plain=True)
        if not signature_ok(method, self.path, self.headers, raw):
            with lock:
                state["bad_signatures"] += 1
            return self.reply(401, error("invalid_signature", "Bad signature."))
        with lock:
            state["signed_requests"] += 1
            state["nonces"] += 1 if self.nonce else 0
        body = json.loads(raw) if raw else {}
        url = urlsplit(self.path)
        path = url.path[len(BASE):] if url.path.startswith(BASE) else None

        if method == "POST" and path == "/sync":
            return self.sync(body)
        if method == "POST" and path == "/commands/ack":
            with lock:
                state["acks"].extend(body.get("acks", []))
            return self.reply(200, envelope({"results": []}))
        if method == "POST" and path == "/events":
            with lock:
                state["events"].extend(body.get("events", []))
            return self.reply(200, envelope({"accepted": len(body.get("events", [])), "duplicates": 0, "rejected": []}))
        if method == "POST" and path == "/accounts/link":
            with lock:
                state["link_requests"].append(body)
            if body.get("code", "").upper() == "VALID123":
                return self.reply(200, envelope({"user_id": 5, "name": "alice", "linked": False, "pending": True,
                                                 "message": "Almost done! Confirm the link on the website."}))
            return self.reply(422, error("link_code_invalid", "Code unknown or expired."))
        if method == "POST" and path == "/accounts/login-url":
            return self.reply(200, envelope({"url": "http://mock/link/login/abc", "expires_at": "2030-01-01T00:00:00+00:00"}))
        if method == "GET" and path and path.startswith("/players/"):
            return self.reply(200, envelope({"linked": True, "user_id": 5, "balance": 12.5, "currency": "FC"}))
        if method == "GET" and path == "/menu":
            q = parse_qs(url.query)
            return self.reply(200, envelope({"enabled": True, "version": "v1", "root": MENU,
                                             "identity": q.get("identity", [""])[0]}))
        if method == "POST" and path == "/menu/action":
            with lock:
                state["menu_actions"].append(body)
            return self.reply(200, envelope({"result": "ok", "message": "Done", "refresh": False,
                                             "open_url": {"url": "http://mock/link/login/abc", "mode": "hint"}}))
        self.reply(404, error("not_found", "No such endpoint."))

    def sync(self, body):
        with lock:
            state["sync_count"] += 1
            n = state["sync_count"]
            if n == 3:
                state["rate_limited"] += 1
                return self.reply(429, error("too_many_requests", "Slow down."), headers={"Retry-After": "1"})
            if state["rate_limited"]:
                state["syncs_after_rate_limit"] += 1
            state["last_sync_body"] = body
            state["acks"].extend(body.get("acks", []))
            state["events"].extend(body.get("events", []))
            cmds = FIRST if n == 1 else SECOND if n == 2 else []
        self.reply(200, envelope({
            "server_id": 1, "server_time": time.strftime("%Y-%m-%dT%H:%M:%S+00:00", time.gmtime()),
            "next_sync": 5, "maintenance": False, "commands": cmds, "data": {},
            "events": {"accepted": len(body.get("events", [])), "duplicates": 0, "rejected": []},
            "menu_enabled": True, "menu_version": "v1",
        }))

    def reply(self, code, data, plain=False, headers=None):
        payload = json.dumps(data)
        if self.__dict__.get("nonce") and not plain:
            digest = hashlib.sha256(payload.encode()).hexdigest()
            message = f"response\n{self.nonce}\n{code}\n{digest}".encode()
            sig = "sha256=" + hmac.new(KEY, message, hashlib.sha256).hexdigest()
            payload = json.dumps({"signed": payload, "signature": sig})
        raw = payload.encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(raw)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8888
    print(f"[mock-cms] listening on :{port}", flush=True)
    HTTPServer(("0.0.0.0", port), Handler).serve_forever()
