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
HEX_ID = re.compile(r"[0-9a-f]{32}")
DIGEST = re.compile(r"[0-9a-f]{64}")
BEARER = re.compile(r"Bearer ([A-Za-z0-9_-]{43})")
MAX_PACKET = 512_000
TTL = 30 * 60


@dataclass
class Mailbox:
    read: str
    write: str
    expires: float
    pending: dict = field(default_factory=dict)


class OfferRelay:
    def __init__(self):
        self.mailboxes = {}
        self.lock = Lock()

    def __call__(self, path, auth, payload, ios_auth):
        now = monotonic()
        with self.lock:
            for key in [key for key, box in self.mailboxes.items() if box.expires <= now]:
                del self.mailboxes[key]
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
            if not isinstance(packet, str) or not 40 <= len(packet) <= MAX_PACKET:
                return 400, {"error": "Invalid transfer size."}
            try:
                base64.b64decode(packet, validate=True)
            except (ValueError, binascii.Error):
                return 400, {"error": "Invalid encrypted transfer."}
            if packet_id in box.pending:
                if box.pending[packet_id] != packet:
                    return 409, {"error": "Transfer ID already used."}
            elif len(box.pending) >= 3:
                return 409, {"error": "Open Perkfolio and receive the waiting transfers first."}
            else:
                box.pending[packet_id] = packet
            return 200, {"ok": True}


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
