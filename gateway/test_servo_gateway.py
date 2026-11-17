import contextlib
from dataclasses import replace
import http.client
import json
import socketserver
import struct
from threading import Thread
import unittest

from servo_gateway import Gateway, Profile, listener_tls, read_block


@contextlib.contextmanager
def running(server):
    worker = Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01})
    worker.start()
    try:
        yield server
    finally:
        server.shutdown()
        worker.join()
        server.server_close()


class ControllerFixture(socketserver.StreamRequestHandler):
    def handle(self):
        request = self.rfile.read(12)
        self.server.requests.append(struct.unpack(">HHHBBHH", request))
        transaction, _, _, unit, function, _, _ = self.server.requests[-1]
        if self.server.reject:
            payload = bytes((function | 0x80, 2))
        else:
            payload = bytes((function, 6)) + struct.pack(">3H", 65524, 0x0000, 0x4148)
        reply = struct.pack(">HHHB", transaction, 0, len(payload) + 1, unit) + payload
        self.wfile.write(reply[:5])
        self.wfile.write(reply[5:])


def profile(port):
    return Profile.read({
        "name": "Test controller", "host": "127.0.0.1", "port": port, "unit_id": 4,
        "function": 4, "address": 120, "count": 3,
        "signals": [
            {"key": "test", "offset": 0, "kind": "i16", "scale": 0.1, "unit": "rpm"},
            {"key": "float", "offset": 1, "kind": "f32", "word_order": "low_first"},
        ],
    })


class GatewayTests(unittest.TestCase):
    def test_http_to_controller_and_error(self):
        token = "a" * 32
        with running(socketserver.TCPServer(("127.0.0.1", 0), ControllerFixture)) as upstream:
            upstream.requests = []
            upstream.reject = False
            with running(Gateway(("127.0.0.1", 0), profile(upstream.server_address[1]), token)) as gateway:
                def query(method, path, authorization=None):
                    connection = http.client.HTTPConnection("127.0.0.1", gateway.server_port, timeout=3)
                    try:
                        connection.request(method, path, headers=authorization or {})
                        response = connection.getresponse()
                        return response.status, response.read()
                    finally:
                        connection.close()

                auth = {"Authorization": f"Bearer {token}"}
                self.assertEqual(query("GET", "/v1/snapshot")[0], 401)
                self.assertEqual(query("POST", "/v1/snapshot", auth)[0], 501)
                self.assertEqual(query("GET", "/v1/snapshot?address=0", auth)[0], 404)
                self.assertEqual(upstream.requests, [])
                status, body = query("GET", "/v1/snapshot", auth)
                self.assertEqual(status, 200)
                self.assertEqual(upstream.requests[0][1:], (0, 6, 4, 4, 120, 3))
                response = json.loads(body)
                self.assertEqual(response["source"], "controller_modbus_tcp")
                self.assertAlmostEqual(response["signals"][0]["value"], -1.2)
                self.assertEqual(response["signals"][1]["value"], 12.5)
                self.assertEqual(response["signals"][1]["words"], [0, 0x4148])
                upstream.reject = True
                self.assertEqual(query("GET", "/v1/snapshot", auth)[0], 502)

    def test_refuses_write_functions_and_remote_plaintext(self):
        with self.assertRaisesRegex(ValueError, "read"):
            read_block(replace(profile(502), function=6))
        with self.assertRaisesRegex(ValueError, "certificate"):
            listener_tls("0.0.0.0", None, None)
        self.assertIsNone(listener_tls("127.0.0.1", None, None))


if __name__ == "__main__":
    unittest.main()
