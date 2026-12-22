"""Local HTTP regression tests for the Swift relay. No public peers or VLC required."""
import http.client
import http.server
import socket
import subprocess
import threading
import time
from collections import Counter

host = "127.0.0.1"
a, b, retry, fail = [ch * 40 for ch in "abcd"]
calls = Counter()
packet = b"G" * 188


class Source(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        key = self.path[1:]
        calls[key] += 1
        if key == fail or (key == retry and calls[key] == 2):
            self.send_error(503)
            return
        if key == retry and calls[key] == 1:
            self.send_response(200)
            self.send_header("Content-Type", "video/MP2T; profile=test")
            self.end_headers()
            self.wfile.write(packet + b"junk")
            self.wfile.flush()
            time.sleep(16)
            return
        body = packet if key == retry else key.encode()
        if self.headers.get("Range") == "bytes=2-4":
            self.send_response(206)
            self.send_header("Content-Range", "bytes 2-4/40")
            body = body[2:5]
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    do_HEAD = do_GET


def request(path, method="GET", headers=None):
    conn = http.client.HTTPConnection(host, port, timeout=45)
    conn.request(method, path, headers=headers or {})
    return conn.getresponse()


def channel(key):
    return "/live?id=" + key


with http.server.ThreadingHTTPServer((host, 0), Source) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with socket.socket() as sock:
        sock.bind((host, 0))
        port = sock.getsockname()[1]
    source = f"http://{host}:{server.server_port}/{{id}}"
    relay = subprocess.Popen(["builds/relay-test", str(port), source])
    try:
        for _ in range(100):
            try:
                assert request("/clients").status == 204
                break
            except ConnectionRefusedError:
                time.sleep(.05)
        else:
            raise RuntimeError("relay unavailable")
        assert request("/live").status == 404
        assert request(channel("bad")).status == 404
        assert request(channel(a)).read() == a.encode() and calls[a] == 1
        assert request(channel(b), "HEAD").read() == b""
        assert request("/live").read() == a.encode()
        partial = request(channel(b), headers={"Range": "bytes=2-4"})
        assert partial.status == 206 and partial.getheader("Content-Range") == "bytes 2-4/40"
        assert partial.read() == b"bbb" and calls[b] == 2
        assert request("/live").read() == b.encode()
        print("PASS current channel, HEAD, validation, finite source, range")
        failed = request(channel(fail))
        assert failed.status == 503 and calls[fail] == 7
        print("PASS six retries then 503")
        video = request(channel(retry))
        assert video.read(188) == packet
        assert request("/clients").status == 200
        assert video.read() == packet and calls[retry] == 3
        assert request("/clients").status == 204
        print("PASS stalled source, incomplete TS packet, retry, client count")
    finally:
        relay.terminate()
        relay.wait(timeout=5)
        server.shutdown()
