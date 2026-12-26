"""Local HTTP regression tests for the Swift relay. No public peers or VLC required."""
import http.client
import http.server
import select
import socket
import subprocess
import threading
import time
from collections import Counter

host = "127.0.0.1"
a, b, retry, fail = [ch * 40 for ch in "abcd"]
shared, slow, local, remote = [ch * 40 for ch in "ef01"]
empty, bad, unsupported, temporary = [ch * 40 for ch in "2345"]
started, resume = threading.Event(), threading.Event()
finish = {key: threading.Event() for key in (local, remote)}
release = [threading.Event(), threading.Event()]
chunk = b"x" * 65536
calls = Counter()
packet = b"G" * 188


class Source(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        key = self.path[1:]
        calls[key] += 1
        if key == empty:
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if key in (bad, unsupported):
            self.send_error(400 if key == bad else 422)
            return
        if key == temporary and calls[key] == 1:
            self.send_error(503)
            return
        if key == slow:
            started.set()
            assert resume.wait(10)
        if key == shared or key in finish:
            done = release[calls[key] - 1] if key == shared else finish[key]
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(len(chunk) + 1))
            self.end_headers()
            self.wfile.write(chunk)
            self.wfile.flush()
            assert done.wait(15), "test client did not release stream"
            self.wfile.write(b"y")
            return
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
    source = f"http://{host}:{server.server_port}"
    relay = subprocess.Popen(["builds/relay-test", str(port), source], stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def viewer_state(command="status"):
        relay.stdin.write(command.encode() + b"\n")
        relay.stdin.flush()
        assert select.select([relay.stdout], [], [], 3)[0], "relay queue did not respond"
        return relay.stdout.readline().strip()

    try:
        for _ in range(100):
            try:
                assert request("/clients").status == 404
                break
            except ConnectionRefusedError:
                time.sleep(.05)
        else:
            raise RuntimeError("relay unavailable")
        assert viewer_state() == b"idle"
        assert request("/live").status == 404
        assert request(channel("acestream://" + a)).status == 404
        assert request(channel("bad")).status == 404
        assert request(channel(a)).read() == a.encode() and calls[a] == 1
        assert request(channel(b), "HEAD").read() == b""
        assert request("/live").read() == a.encode()
        partial = request(channel(b), headers={"Range": "bytes=2-4"})
        assert partial.status == 206 and partial.getheader("Content-Range") == "bytes 2-4/40"
        assert partial.read() == b"bbb" and calls[b] == 2
        assert request("/live").read() == b.encode()
        print("PASS current channel, HEAD, validation, finite source, range")
        assert request(channel(empty)).read() == b""
        assert request("/live").read() == b.encode()
        print("PASS empty response preserves current stream")
        for key, code in [(bad, 400), (unsupported, 422)]:
            assert request(channel(key)).status == code and calls[key] == 1
        assert request("/live").read() == b.encode()
        assert request(channel(temporary)).read() == temporary.encode() and calls[temporary] == 2
        print("PASS permanent errors fail immediately, temporary errors retry")
        mac = request(channel(shared))
        tv = request("/live")
        assert mac.read(len(chunk)) == tv.read(len(chunk)) == chunk
        assert viewer_state() == b"active"
        release[0].set()
        assert mac.read() == b"y"
        assert viewer_state() == b"active"
        release[1].set()
        assert tv.read() == b"y"
        for _ in range(50):
            if viewer_state() == b"idle":
                break
            time.sleep(.02)
        assert viewer_state() == b"idle"
        print("PASS TV stays active after Mac disconnects, idle after both leave")
        assert request(channel(a)).read() == a.encode()
        older = http.client.HTTPConnection(host, port, timeout=10)
        older.request("GET", channel(slow))
        assert started.wait(5)
        assert request(channel(b)).read() == b.encode()
        resume.set()
        assert older.getresponse().read() == slow.encode()
        assert request("/live").read() == b.encode()
        print("PASS delayed success cannot replace a newer channel")

        mac = request(channel(local))
        tv = request(channel(remote))
        assert mac.read(len(chunk)) == tv.read(len(chunk)) == chunk
        assert viewer_state(local) == local.encode()
        assert viewer_state(a) == remote.encode(), "newest stream wins when local player is absent"
        finish[local].set()
        assert mac.read() == b"y"
        for _ in range(50):
            if viewer_state(local) == remote.encode():
                break
            time.sleep(.02)
        assert viewer_state(local) == remote.encode()
        finish[remote].set()
        assert tv.read() == b"y"
        print("PASS independent channels, menu follows TV after Mac disconnects")
        assert request(channel(a)).read() == a.encode()
        failed = request(channel(fail))
        assert failed.status == 503 and calls[fail] == 7
        assert viewer_state(a) == b"none"
        assert request("/live").read() == a.encode()
        print("PASS six retries then 503")
        video = request(channel(retry))
        assert video.read(188) == packet
        assert viewer_state() == b"active"
        assert video.read() == packet and calls[retry] == 3
        assert request("/clients").status == 404
        assert viewer_state() == b"idle"
        print("PASS stalled source, incomplete TS packet, retry, client count")
    finally:
        relay.terminate()
        relay.wait(timeout=5)
        server.shutdown()
