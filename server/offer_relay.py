"""Short-lived, bounded mailboxes for encrypted browser offer transfers."""
import base64
import binascii
from dataclasses import dataclass, field
import hashlib
import hmac
import json
import re
from threading import Lock
from time import monotonic

MAILBOX = re.compile(r"/offer-sync/([0-9a-f]{32})/(push|pull|ack)")
LINKED = re.compile(r"/offer-sync/linked/([0-9a-f]{32})/(push|pull|ack|status)")
HEX_ID = re.compile(r"[0-9a-f]{32}")
DIGEST = re.compile(r"[0-9a-f]{64}")
BEARER = re.compile(r"Bearer ([A-Za-z0-9_-]{43})")
MAX_PACKET = 512_000
TTL = 30 * 60
LINKED_TTL = 24 * 60 * 60


@dataclass
class Mailbox:
    read: str
    write: str
    expires: float
    pending: dict = field(default_factory=dict)


@dataclass
class LinkedMailbox:
    expires: float
    pending: dict = field(default_factory=dict)
    received: dict = field(default_factory=dict)


class OfferRelay:
    def __init__(self, secret):
        self.mailboxes = {}
        self.linked = {}
        self.secret = secret
        self.lock = Lock()

    def capability(self, name, scope):
        digest = hmac.digest(self.secret, f"perkfolio-linked-v1:{scope}:{name}".encode(), "sha256")
        return base64.urlsafe_b64encode(digest).decode().rstrip("=")

    def linked_request(self, name, action, auth, payload, now):
        token = BEARER.fullmatch(auth)
        scope = "write" if action in ("push", "status") else "read"
        if not token or not hmac.compare_digest(token[1], self.capability(name, scope)):
            return 401, {"error": "Chrome link rejected. Link your iPhone again in Perkfolio."}
        box = self.linked.get(name)
        if action == "pull":
            pending = box.pending if box else {}
            return 200, {"packets": [{"id": key, "data": data} for key, data in pending.items()]}
        packet_id = payload.get("id")
        if not isinstance(packet_id, str) or not HEX_ID.fullmatch(packet_id):
            return 400, {"error": "Invalid transfer ID."}
        if action == "status":
            status = "received" if box and packet_id in box.received else (
                "pending" if box and packet_id in box.pending else "missing"
            )
            return 200, {"status": status}
        if action == "ack":
            if box and packet_id in box.pending:
                del box.pending[packet_id]
                box.received[packet_id] = now
                if len(box.received) > 48:
                    del box.received[next(iter(box.received))]
            return 200, {"ok": True}

        data = payload.get("data")
        error = invalid_packet(data)
        if error:
            return 400, {"error": error}
        if not box:
            if len(self.linked) >= 16:
                return 429, {"error": "The transfer service is busy. Chrome will retry."}
            box = self.linked[name] = LinkedMailbox(expires=now + LINKED_TTL)
        if packet_id in box.received:
            return 200, {"status": "received"}
        if packet_id in box.pending and box.pending[packet_id] != data:
            return 409, {"error": "Transfer ID already used."}
        if packet_id not in box.pending and len(box.pending) >= 6:
            return 409, {"error": "Review waiting offers in Perkfolio. Chrome will retry."}
        box.pending[packet_id] = data
        return 200, {"status": "pending"}

    def __call__(self, path, auth, payload, ios_auth):
        now = monotonic()
        with self.lock:
            for key in [key for key, box in self.mailboxes.items() if box.expires <= now]:
                del self.mailboxes[key]
            for key in [key for key, box in self.linked.items() if box.expires <= now]:
                del self.linked[key]
            if path == "/offer-sync/link":
                if not ios_auth:
                    return 401, {"error": "Pair Ask AI in Perkfolio before starting browser sync."}
                name = payload.get("id")
                if not isinstance(name, str) or not HEX_ID.fullmatch(name):
                    return 400, {"error": "Invalid Chrome link."}
                return 200, {"readToken": self.capability(name, "read"), "uploadToken": self.capability(name, "write")}
            linked = LINKED.fullmatch(path)
            if linked:
                return self.linked_request(*linked.groups(), auth, payload, now)
            if path == "/offer-sync/new":
                if not ios_auth:
                    return 401, {"error": "Pair Ask AI in Perkfolio before starting browser sync."}
                name, read, write = (payload.get(key, "") for key in ("id", "readHash", "writeHash"))
                if not all(isinstance(value, str) for value in (name, read, write)) or (
                    not HEX_ID.fullmatch(name) or not DIGEST.fullmatch(read) or not DIGEST.fullmatch(write) or read == write
                ):
                    return 400, {"error": "Invalid browser sync session."}
                if name in self.mailboxes or len(self.mailboxes) >= 16:
                    return 409, {"error": "Browser sync is busy. Try again later."}
                self.mailboxes[name] = Mailbox(read=read, write=write, expires=now + TTL)
                return 200, {"ok": True}

            route = MAILBOX.fullmatch(path)
            if not route:
                return 404, {"error": "Endpoint not found."}
            name, action = route.groups()
            box = self.mailboxes.get(name)
            if box is None:
                return 404, {"error": "This browser sync session expired. Make a new code in Perkfolio."}
            token = BEARER.fullmatch(auth)
            expected = box.write if action == "push" else box.read
            if not token or not hmac.compare_digest(hashlib.sha256(token[1].encode()).hexdigest(), expected):
                return 401, {"error": "This browser sync code is invalid."}
            if action == "pull":
                return 200, {"packets": [{"id": key, "data": data} for key, data in box.pending.items()]}
            packet_id = payload.get("id")
            if not isinstance(packet_id, str) or not HEX_ID.fullmatch(packet_id):
                return 400, {"error": "Invalid transfer ID."}
            if action == "ack":
                box.pending.pop(packet_id, None)
                return 200, {"ok": True}

            packet = payload.get("data")
            error = invalid_packet(packet)
            if error:
                return 400, {"error": error}
            if packet_id in box.pending:
                if box.pending[packet_id] != packet:
                    return 409, {"error": "Transfer ID already used."}
            elif len(box.pending) >= 3:
                return 409, {"error": "Open Perkfolio and receive the waiting transfers first."}
            else:
                box.pending[packet_id] = packet
            return 200, {"ok": True}


def invalid_packet(value):
    if not isinstance(value, str) or not 40 <= len(value) <= MAX_PACKET:
        return "Invalid transfer size."
    try:
        base64.b64decode(value, validate=True)
    except (ValueError, binascii.Error):
        return "Invalid encrypted transfer."
    return None


def handle_offer_relay(handler):
    try:
        size = int(handler.headers.get("Content-Length", "0"))
        limit = MAX_PACKET + 100 if handler.path.endswith("/push") else 512
        if not 0 < size <= limit or handler.headers.get_content_type() != "application/json":
            return handler.reply(400, {"error": "Invalid browser sync request."})
        body = json.loads(handler.rfile.read(size))
    except (UnicodeError, ValueError):
        return handler.reply(400, {"error": "Invalid browser sync request."})
    if not isinstance(body, dict):
        return handler.reply(400, {"error": "Invalid browser sync request."})
    auth = handler.headers.get("Authorization", "")
    ios_auth = hmac.compare_digest(auth.encode(), handler.server.token)
    return handler.reply(*handler.server.offer_relay(handler.path, auth, body, ios_auth))
