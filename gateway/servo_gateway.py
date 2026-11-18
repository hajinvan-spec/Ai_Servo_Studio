"""Read telemetry exposed by an installed Modbus/TCP controller mapping."""

import argparse
from dataclasses import dataclass
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
import hmac
import ipaddress
import json
import math
import os
from pathlib import Path
import re
import secrets
import socket
import ssl
import struct
import time


_FORMATS = {"u16": ">H", "i16": ">h", "u32": ">I", "i32": ">i", "f32": ">f"}
_KEY = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}\Z")
_TOKEN = re.compile(r"[A-Za-z0-9_-]{32,128}\Z")


@dataclass(frozen=True)
class Signal:
    key: str
    label: str
    unit: str
    offset: int
    kind: str
    word_order: str
    scale: float

    def from_registers(self, data: bytes):
        fmt = _FORMATS[self.kind]
        start = self.offset * 2
        size = struct.calcsize(fmt)
        raw = data[start:start + size]
        if size == 4 and self.word_order == "low_first":
            raw = raw[2:] + raw[:2]
        numeric, = struct.unpack(fmt, raw)
        value = numeric * self.scale
        if not math.isfinite(value):
            raise ValueError("Nonfinite register value")
        return {"key": self.key, "label": self.label, "unit": self.unit,
                "value": value, "words": list(struct.unpack(f">{size // 2}H", data[start:start + size]))}


@dataclass(frozen=True)
class Profile:
    name: str
    host: str
    port: int
    unit_id: int
    function: int
    address: int
    count: int
    signals: tuple[Signal, ...]

    @classmethod
    def read(cls, data):
        def integer(value, first, last, name):
            if type(value) is not int or not first <= value <= last:
                raise ValueError(f"Invalid {name}")
            return value

        def label(value, limit, name, empty=False):
            if not isinstance(value, str) or len(value) > limit or (not empty and not value.strip()):
                raise ValueError(f"Invalid {name}")
            if any(ord(char) < 32 for char in value):
                raise ValueError(f"Invalid {name}")
            return value

        if not isinstance(data, dict):
            raise ValueError("Profile must be a JSON object")
        count = integer(data.get("count"), 1, 125, "count")
        address = integer(data.get("address"), 0, 65536 - count, "address")
        function = integer(data.get("function"), 3, 4, "function")
        entries = data.get("signals")
        if not isinstance(entries, list) or not 1 <= len(entries) <= 64:
            raise ValueError("Specify 1–64 signal definitions")
        signals = []
        keys = set()
        for entry in entries:
            if not isinstance(entry, dict):
                raise ValueError("Signal definition must be an object")
            key = label(entry.get("key"), 64, "signal key")
            if not _KEY.fullmatch(key) or key in keys:
                raise ValueError("Invalid or duplicate signal key")
            keys.add(key)
            kind = entry.get("kind")
            if not isinstance(kind, str) or kind not in _FORMATS:
                raise ValueError("Unknown signal kind")
            order = entry.get("word_order", "high_first")
            if order not in ("low_first", "high_first"):
                raise ValueError("Unknown word order")
            width = struct.calcsize(_FORMATS[kind]) // 2
            offset = integer(entry.get("offset"), 0, count - width, "signal offset")
            scale = entry.get("scale", 1)
            if type(scale) not in (int, float) or not math.isfinite(scale) or scale == 0:
                raise ValueError("Invalid signal scale")
            signals.append(Signal(key, label(entry.get("label", key), 100, "signal label"),
                                  label(entry.get("unit", ""), 24, "signal unit", empty=True),
                                  offset, kind, order, scale))
        return cls(
            label(data.get("name"), 100, "controller name"),
            label(data.get("host"), 253, "controller host"),
            integer(data.get("port", 502), 1, 65535, "port"),
            integer(data.get("unit_id"), 0, 255, "unit ID"),
            function, address, count, tuple(signals),
        )


def read_block(profile: Profile, timeout: float = 2.5) -> bytes:
    if profile.function not in (3, 4):
        raise ValueError("Only Modbus read functions are permitted")
    transaction = secrets.randbelow(65536)
    request = struct.pack(">HHHBBHH", transaction, 0, 6, profile.unit_id,
                          profile.function, profile.address, profile.count)
    deadline = time.monotonic() + timeout
    with socket.create_connection((profile.host, profile.port), timeout=timeout) as peer:
        peer.sendall(request)

        def receive(size):
            data = bytearray()
            while len(data) < size:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("Controller response deadline exceeded")
                peer.settimeout(remaining)
                chunk = peer.recv(size - len(data))
                if not chunk:
                    raise OSError("Controller closed the connection")
                data.extend(chunk)
            return bytes(data)

        reply_transaction, protocol, length, unit_id = struct.unpack(">HHHB", receive(7))
        if (reply_transaction != transaction or protocol != 0 or unit_id != profile.unit_id
                or not 3 <= length <= 253):
            raise ValueError("Invalid Modbus response header")
        pdu = receive(length - 1)
    if pdu[0] == (profile.function | 0x80) and len(pdu) == 2:
        raise ValueError(f"Modbus exception {pdu[1]}")
    expected = profile.count * 2
    if len(pdu) != expected + 2 or pdu[:2] != bytes((profile.function, expected)):
        raise ValueError("Invalid Modbus register payload")
    return pdu[2:]


class Gateway(HTTPServer):
    def __init__(self, address, profile, token, tls=None):
        self.profile = profile
        self.token = f"Bearer {token}".encode("ascii")
        self.tls = tls
        super().__init__(address, Handler)

    def get_request(self):
        request, peer = super().get_request()
        request.settimeout(4)
        if self.tls is not None:
            try:
                request = self.tls.wrap_socket(request, server_side=True)
            except OSError:
                request.close()
                raise
        return request, peer


class Handler(BaseHTTPRequestHandler):
    server_version = "ServoStudioGateway"

    def do_GET(self):
        if not hmac.compare_digest(
            self.headers.get("Authorization", "").encode("utf-8"), self.server.token
        ):
            return self.send_json(401, {"error": "unauthorized"})
        if self.path != "/v1/snapshot":
            return self.send_json(404, {"error": "not_found"})
        profile = self.server.profile
        try:
            data = read_block(profile)
            signals = [signal.from_registers(data) for signal in profile.signals]
        except (OSError, ValueError, struct.error):
            return self.send_json(502, {"error": "controller_read_failed"})
        self.send_json(200, {
            "schema": 1, "source": "controller_modbus_tcp", "controller": profile.name,
            "sampled_at": datetime.now(timezone.utc).isoformat(), "signals": signals,
        })

    def send_json(self, status, body):
        data = json.dumps(body, allow_nan=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


def listener_tls(listen, cert, key):
    loopback = ipaddress.IPv4Address(listen).is_loopback
    if bool(cert) != bool(key) or (not loopback and not cert):
        raise ValueError("A certificate and key are required for non-loopback listeners")
    if not cert:
        return None
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain(cert, key)
    return tls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", type=Path, required=True, help="Approved controller register mapping")
    parser.add_argument("--listen", default="127.0.0.1", help="IPv4 listen address")
    parser.add_argument("--port", default=8765, type=int)
    parser.add_argument("--cert", type=Path)
    parser.add_argument("--key", type=Path)
    parser.add_argument(
        "--generate-token", action="store_true",
        help="Generate and display a new token for this gateway session",
    )
    args = parser.parse_args()
    token = secrets.token_urlsafe(32) if args.generate_token else os.environ.get("SERVO_GATEWAY_TOKEN", "")
    if not _TOKEN.fullmatch(token):
        parser.error("Use --generate-token or set SERVO_GATEWAY_TOKEN to 32–128 URL-safe ASCII characters")
    try:
        data = json.loads(args.profile.read_text(encoding="utf-8-sig"))
        profile = Profile.read(data)
        tls = listener_tls(args.listen, args.cert, args.key)
        with Gateway((args.listen, args.port), profile, token, tls) as gateway:
            print(f"Gateway listening on {args.listen}:{gateway.server_port}", flush=True)
            if args.listen == "127.0.0.1" and tls is None:
                print(f"Gateway address: http://127.0.0.1:{gateway.server_port}", flush=True)
            elif tls is not None:
                print(f"Gateway address: use the TLS certificate's hostname or IP on port {gateway.server_port}", flush=True)
            if args.generate_token:
                print(f"Gateway token: {token}", flush=True)
            gateway.serve_forever()
    except FileNotFoundError as error:
        if error.filename == str(args.profile):
            parser.exit(
                2, f"Gateway profile missing: {args.profile}\n"
                "Create a profile with your Modbus/TCP controller settings. "
                "A SERVOPACK connected by USB cannot use this gateway.\n",
            )
        parser.exit(2, f"Gateway setup failed: {error}\n")
    except (AttributeError, TypeError, OSError, ValueError, OverflowError) as error:
        parser.exit(2, f"Gateway setup failed: {error}\n")
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
