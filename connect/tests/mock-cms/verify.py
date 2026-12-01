"""
Asserts what the addon did against the mock site (GET /test/state).
usage: verify.py <mock-url> <timeout-seconds>
"""

import hashlib
import hmac
import json
import sys
import time
import urllib.error
import urllib.request

from server import KEY, KEY_ID, request_signature

MOCK_URL = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8888"
TIMEOUT = int(sys.argv[2]) if len(sys.argv) > 2 else 60


def get_state():
    with urllib.request.urlopen(f"{MOCK_URL}/test/state", timeout=5) as resp:
        return json.loads(resp.read())


def acks_for(st, cid):
    return [a for a in st["acks"] if a.get("id") == cid]


def forged_status(sign_nonce, sent_nonce):
    ts = str(int(time.time() * 1000))
    target = "/api/v1/link/sync"
    if sign_nonce is None:
        message = f"{ts}\nPOST\n{target}\n{hashlib.sha256(b'{}').hexdigest()}".encode()
        sig = "sha256=" + hmac.new(KEY, message, hashlib.sha256).hexdigest()
    else:
        sig = request_signature(KEY, ts, "POST", target, b"{}", sign_nonce)
    req = urllib.request.Request(MOCK_URL + target, data=b"{}", method="POST", headers={
        "X-Flute-Key": KEY_ID, "X-Flute-Timestamp": ts, "X-Flute-Signature": sig, "X-Flute-Nonce": sent_nonce})
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            return resp.status
    except urllib.error.HTTPError as e:
        return e.code


def main():
    deadline = time.time() + TIMEOUT
    st = None
    while time.time() < deadline:
        try:
            st = get_state()
            if len(acks_for(st, 1)) >= 2 and st["syncs_after_rate_limit"] >= 1 and st["menu_actions"]:
                break
        except OSError:
            pass
        time.sleep(1)
    if st is None:
        print("FAIL: could not reach the mock site", flush=True)
        sys.exit(1)

    body = st.get("last_sync_body") or {}
    platform = body.get("platform") or {}
    caps = platform.get("capabilities") or {}
    actions = caps.get("actions") or []
    first = {a["id"]: a for a in st["acks"][::-1]}
    events = [e for e in st["events"] if e.get("type") == "player.join"]
    checks = [
        ("platform.game = gmod", platform.get("game") == "gmod", platform.get("game")),
        ("platform.plugin names the addon", str(platform.get("plugin", "")).startswith("FluteGModConnect/"), platform.get("plugin")),
        ("capabilities.actions has raw and group.add", "raw" in actions and "group.add" in actions, actions),
        ("no unsupported actions announced", "admin.reload" not in actions and "economy.deposit" not in actions, actions),
        ("capabilities.menu is the Derma renderer", (caps.get("menu") or {}).get("images") is True, caps.get("menu")),
        ("full player list with the test player", body.get("full") is True and any(
            p.get("identity", {}).get("value") == "76561198000000001" for p in body.get("players", [])), body.get("players")),
        ("the token never went over the wire", st["bearer_requests"] == 0, st["bearer_requests"]),
        ("every request signed, none refused", st["signed_requests"] > 0 and st["bad_signatures"] == 0,
         (st["signed_requests"], st["bad_signatures"])),
        ("every request asked for a signed answer", st["nonces"] == st["signed_requests"], (st["nonces"], st["signed_requests"])),
        ("raw command acked done with its claim token", first.get(1, {}).get("status") == "done"
         and first.get(1, {}).get("claim_token") == "c1", first.get(1)),
        ("re-delivered command acked done again", len(acks_for(st, 1)) >= 2
         and all(a["status"] == "done" for a in acks_for(st, 1)), acks_for(st, 1)),
        ("action acked done", first.get(2, {}).get("status") == "done", first.get(2)),
        ("unknown action acked failed: unsupported_action", first.get(3, {}).get("reason") == "unsupported_action", first.get(3)),
        ("raw with ; refused as invalid_args", first.get(4, {}).get("reason") == "invalid_args", first.get(4)),
        ("group.add acked done", first.get(5, {}).get("status") == "done", first.get(5)),
        ("notify.player acked done", first.get(6, {}).get("status") == "done", first.get(6)),
        ("player.join with an id", bool(events) and bool(events[0].get("id")), events[:1]),
        ("sync resumed after 429", st["rate_limited"] == 1 and st["syncs_after_rate_limit"] >= 1,
         (st["rate_limited"], st["syncs_after_rate_limit"])),
        ("!link sent the code", any(r.get("code") == "VALID123" for r in st["link_requests"]), st["link_requests"]),
        ("menu click posted with a request_id", any((m.get("payload") or {}).get("request_id")
                                                    for m in st["menu_actions"]), st["menu_actions"]),
    ]
    moved, unlined = forged_status("a" * 32, "b" * 32), forged_status(None, "b" * 32)
    checks += [
        ("a signature over another nonce is refused", moved == 401, moved),
        ("a signature without the nonce line is refused", unlined == 401, unlined),
    ]
    ok = True
    for name, passed, detail in checks:
        print(f"[{'PASS' if passed else 'FAIL'}] {name} — {detail}", flush=True)
        ok = ok and passed
    if not ok:
        print(json.dumps(st, indent=2, default=str), flush=True)
        sys.exit(1)
    print("All checks passed!", flush=True)


if __name__ == "__main__":
    main()
