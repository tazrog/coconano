#!/usr/bin/env python3
"""NanoLink's PC end (nanolink.py): the relay that always takes the newest
bridge connection, the pyDriveWire console, the bridge's page.

    python3 tests/test_nanolink.py

With pyDriveWire installed (nanolink-server.sh install, or the NanoLink tab's
Install), it also runs the real one on a free port and reads sectors through
the relay as the bridge would, before and after a bridge "reboot".  It never
touches port 65504.
"""
import os
import socket
import sys
import tempfile
import textwrap
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import nanolink  # noqa: E402

fails = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        fails.append(what)


def recv_exactly(s, n, timeout=5):
    s.settimeout(timeout)
    out = b""
    while len(out) < n:
        d = s.recv(n - len(out))
        if not d:
            break
        out += d
    return out


class Upstream:
    """A stand-in for pyDriveWire's listening socket: each connection it
    takes gets "<n>:" in front of every echo, and its end is noted."""

    def __init__(self):
        self.sock = socket.socket()
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(4)
        self.port = self.sock.getsockname()[1]
        self.accepted, self.ended = 0, []
        threading.Thread(target=self.run, daemon=True).start()

    def run(self):
        while True:
            try:
                c, _ = self.sock.accept()
            except OSError:
                return
            self.accepted += 1
            threading.Thread(target=self.echo, args=(c, self.accepted), daemon=True).start()

    def echo(self, c, n):
        while True:
            try:
                d = c.recv(4096)
            except OSError:
                d = b""
            if not d:
                self.ended.append(n)
                c.close()
                return
            c.sendall(b"%d:" % n + d)


# --- the relay ------------------------------------------------------------------
up = Upstream()
logs = []
relay = nanolink.Relay(0, up.port, host="127.0.0.1", log=logs.append).start()
a = socket.create_connection(("127.0.0.1", relay.port))
a.sendall(b"hello")
check(recv_exactly(a, 7) == b"1:hello", "bytes go to the server and back through the relay")
big = bytes(range(256)) * 400
a.sendall(big)
got = b""
a.settimeout(5)
while len(got.replace(b"1:", b"")) < len(big):
    d = a.recv(65536)
    if not d:
        break
    got += d
check(got.replace(b"1:", b"") == big, "100 KB both ways, intact")
check(relay.status()["connected"] and relay.status()["to_server"] == 5 + len(big),
      "the relay counts the bytes and says it is connected")

# the bridge reboots: a new connection, the old one never closed
b = socket.create_connection(("127.0.0.1", relay.port))
b.sendall(b"again")
check(recv_exactly(b, 7) == b"2:again", "a new bridge connection is joined to a new server connection")
time.sleep(0.3)
check(1 in up.ended, "the server sees the old connection end, so it can start afresh")
a.settimeout(2)
try:
    dead = a.recv(10) == b""
except OSError:
    dead = True
check(dead, "the old bridge connection is closed")
check(any("connected again" in t for t in logs), "the log says the bridge came back")

# the bridge goes away cleanly; then comes back
b.close()
time.sleep(0.3)
check(not relay.status()["connected"] and 2 in up.ended,
      "the bridge closing ends its server connection too")
c = socket.create_connection(("127.0.0.1", relay.port))
c.sendall(b"x")
check(recv_exactly(c, 3) == b"3:x", "and a later connection works")
c.close()
relay.stop()

# the port already taken
s = socket.socket()
s.bind(("127.0.0.1", 0))
s.listen(1)
try:
    nanolink.Relay(s.getsockname()[1], up.port, host="127.0.0.1").start()
    check(False, "a port in use is refused")
except nanolink.NanoLinkError as e:
    check("in use" in str(e), "a port in use is refused: " + str(e)[:50] + "…")
s.close()

# --- the console, against a stand-in pyDriveWire -----------------------------------
FAKE = textwrap.dedent('''
    import sys, time
    drives = {}
    print("banner"); time.sleep(0.2)
    while True:
        print("pyDriveWire> ", end="", flush=True)
        try:
            line = input()
        except EOFError:
            break
        if line == "exit":
            print("Bye!"); break
        w = line.split(" ")
        if w[:3] == ["dw", "disk", "insert"]:
            n = int(w[3]); path = line.split(" ", 4)[4]
            drives[n] = path
            print("server log line")
            print("open(%d, %s)" % (n, path))
        elif w[:3] == ["dw", "disk", "eject"]:
            drives.pop(int(w[3]), None); print("close(%s)" % w[3])
        elif w[:3] == ["dw", "disk", "show"]:
            print("\\n\\rDrive  File\\n\\r-----  ----")
            for i in range(4):
                print("%-3d    %s" % (i, drives.get(i)))
        else:
            print("ERROR:: no")
''')
with tempfile.TemporaryDirectory() as d:
    with open(os.path.join(d, "pyDriveWire.py"), "w") as f:
        f.write(FAKE)
    disk = os.path.join(d, "MY DISK.DSK")
    with open(disk, "wb") as f:
        f.write(b"\xff" * 161280)
    log = []
    srv = nanolink.Server(port=0, log=log.append, python=sys.executable, pydw=d,
                          bind="127.0.0.1")
    srv.start(drives=["", disk])
    check(srv.running and srv.drives == {1: disk},
          "started with drive 1 from the saved setup (a name with a space)")
    ok, msg = srv.insert(0, disk)
    check(ok and msg.endswith(disk + ")"), "insert answers open(0, …)")
    check(srv.show() == {0: disk, 1: disk}, "dw disk show is read back")
    srv.eject(1)
    check(srv.show() == {0: disk} and srv.drives == {0: disk}, "eject")
    ok, msg = srv.insert(2, os.path.join(d, "nope.dsk"))
    check(not ok and "no file" in msg, "a missing file is not sent")
    check(any("server log line" in t for t in log), "its output goes to the log")
    try:
        srv.command("dw disk show\nexit")
        check(False, "a command with a newline is refused")
    except nanolink.NanoLinkError:
        check(True, "a command with a newline is refused")
    srv.stop()
    check(not srv.running, "stopped")

# --- the bridge's page ------------------------------------------------------------
PAGE = ("<!DOCTYPE html><html><head><title>NanoLink</title></head><body>"
        "<table><tr><td>Network</td><td>home&amp;net</td></tr><tr><td>Address</td>"
        "<td>192.168.1.228</td></tr><tr><td>Server</td><td>connected</td></tr>"
        "<tr><td>Bytes</td><td>1234 to the server, 56789 from it</td></tr></table>"
        "<form method=post action=/save><input name=ssid maxlength=32 value=\"home&amp;net\">"
        "<input name=pass type=password maxlength=64>"
        "<input name=host maxlength=63 value=\"192.168.1.20\">"
        "<input name=port type=number min=1 max=65535 value=65504>"
        "<select name=transport><option value=0 selected>WiFi</option>"
        "<option value=1>USB</option></select></form></body></html>")
p = nanolink.parse_page(PAGE)
check(p and p["server"] == "connected" and p["to_server"] == 1234 and p["from_server"] == 56789,
      "the bridge's state is read from its page")
check(p["ssid"] == "home&net" and p["host"] == "192.168.1.20" and p["port"] == "65504"
      and p["transport"] == 0, "and its settings")
check(nanolink.parse_page("<title>Router</title>") is None, "another device's page is not a bridge")

# a bridge's /save, served here
import http.server  # noqa: E402

posted = []


class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(PAGE.encode())

    def do_POST(self):
        posted.append(self.rfile.read(int(self.headers["Content-Length"])).decode())
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"<p>Saved. NanoLink is restarting with the new settings.</p>")

    def log_message(self, *a):
        pass


hs = http.server.HTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=hs.serve_forever, daemon=True).start()
addr = f"127.0.0.1:{hs.server_port}"
check(nanolink.bridge_status(addr)["address"] == "192.168.1.228", "the page is fetched over HTTP")
nanolink.bridge_save(addr, "my wifi", "", "10.0.0.2", 65504, 0)
check(posted and "ssid=my+wifi" in posted[0] and "pass=&" in posted[0] and "host=10.0.0.2" in posted[0],
      "/save gets the form; a blank password keeps the bridge's own")
hs.shutdown()

# --- the settings never hold a password ----------------------------------------------
conf = {"nanolink": {"port": 65504, "drives": ["a"], "pass": "secret", "ssid": "x"}}
st = nanolink.settings(conf)
check("pass" not in st and "ssid" not in st and st["drives"] == ["a", "", "", ""],
      "the settings keep the port, drives and bridge only")

# --- the real pyDriveWire, if it is installed ---------------------------------------
OP_READEX = 0xD2


def read_sector(s, drive, lsn):
    s.sendall(bytes((OP_READEX, drive, lsn >> 16 & 255, lsn >> 8 & 255, lsn & 255)))
    data = recv_exactly(s, 256, 10)
    if len(data) != 256:
        return None
    ck = sum(data) & 0xFFFF
    s.sendall(bytes((ck >> 8, ck & 255)))
    err = recv_exactly(s, 1, 10)
    return data if err == b"\x00" else None


if nanolink.installed():
    with tempfile.TemporaryDirectory() as d:
        disks = []
        for n in range(2):
            p = os.path.join(d, f"disk {n}.dsk")
            with open(p, "wb") as f:
                f.write(bytes([0x40 + n]) * 161280)
            disks.append(p)
        log = []
        srv = nanolink.Server(port=0, log=log.append, bind="127.0.0.1")
        srv.start(drives=disks)
        port = srv.relay.port
        check(srv.show() == {0: disks[0], 1: disks[1]}, "real pyDriveWire: both drives in")
        s1 = socket.create_connection(("127.0.0.1", port))
        check(read_sector(s1, 0, 0) == b"\x40" * 256, "real pyDriveWire: a sector of drive 0 through the relay")
        check(read_sector(s1, 0, 630) == b"\x41" * 256, "and --hdbdos: drive 1 is the second disk")
        # the bridge reboots: s1 is left open, unread, as a dead WiFi link is
        s2 = socket.create_connection(("127.0.0.1", port))
        r = read_sector(s2, 0, 5)
        check(r == b"\x40" * 256, "real pyDriveWire: after a bridge reboot, the new connection is served")
        ok, _ = srv.insert(0, disks[1])
        check(ok and read_sector(s2, 0, 0) == b"\x41" * 256, "a disk swapped while it runs is read")
        srv.eject(1)
        check(1 not in srv.show(), "eject while it runs")
        s3 = socket.create_connection(("127.0.0.1", port))
        check(read_sector(s3, 0, 0) == b"\x41" * 256, "a third connection, the same")
        # pyDriveWire's --hdbdos reaches every drive through drive 0's slot:
        # with drive 0 empty, the others do not answer either (the tab says so)
        srv.insert(1, disks[0])
        srv.eject(0)
        check(read_sector(s3, 0, 630) is None, "with drive 0 empty, drive 1 is not ready (pyDriveWire)")
        for s in (s1, s2, s3):
            s.close()
        srv.stop()
        check(not srv.running, "real pyDriveWire stopped")
else:
    print("  (pyDriveWire is not installed: the real-server checks are skipped)")

print("\n" + ("ALL PASSED" if not fails else f"{len(fails)} FAILED"))
sys.exit(1 if fails else 0)
