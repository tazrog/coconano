"""nanolink.py -- the PC end of NanoLink (docs/nanolink.md): pyDriveWire,
serving disks from the profile's DISKS folder to the NanoLink bridge on the
board's ESP32, which carries the NanoLink edition's Becker port over WiFi.

Three parts, none of them needing GTK, so the tests and the window share them:

  Relay    The bridge connects here (TCP 65504).  pyDriveWire listens on a
           private port of its own, and the relay joins the two.  A bridge
           that reboots (the Nano power-cycled, EN pressed) opens a NEW
           connection without the old one ever being closed; pyDriveWire,
           listening itself, would go on serving the dead one and leave the
           new one waiting unread.  The relay always takes the newest: it
           closes the old bridge connection and its pyDriveWire connection
           (which pyDriveWire sees end, so it starts afresh and accepts the
           next), and joins the new one.  No action by the user, and no
           change to pyDriveWire.

  Server   pyDriveWire as a child process (installed by
           esp32/nanolink/pc/nanolink-server.sh, at the commit NanoLink was
           tested with), run --hdbdos so HDB-DOS's drive N is the Nth disk.
           Drives change while it runs through its own console, on its
           standard input: "dw disk insert N PATH", "dw disk eject N",
           "dw disk show".

  Bridge   The bridge's web page: its state (read from the page itself), and
           its WiFi, server and transport set through its /save form.  The
           WiFi password is sent to the bridge and nowhere else: it is never
           kept here.
"""

import html
import ipaddress
import os
import re
import select
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.normpath(os.path.join(HERE, "..", "esp32", "nanolink", "pc",
                                       "nanolink-server.sh"))
HOME_DIR = os.environ.get("NANOLINK_HOME") or os.path.join(
    os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"),
    "coconano", "nanolink")
PYDW = os.path.join(HOME_DIR, "pyDriveWire")
VENV_PY = os.path.join(HOME_DIR, "venv", "bin", "python")

DEFAULT_PORT = 65504
DRIVES = 4                      # the slots shown; HDB-DOS's DRIVE 0-3
PROMPT = "pyDriveWire> "
DISK_EXT = (".dsk", ".vdk", ".os9", ".img")


class NanoLinkError(Exception):
    pass


# --------------------------------------------------------------------------
# Settings: conf["nanolink"].  Never the WiFi password.
# --------------------------------------------------------------------------
def default_settings():
    return {"port": DEFAULT_PORT, "drives": [""] * DRIVES, "bridge": ""}


def settings(conf):
    s = default_settings()
    s.update({k: v for k, v in (conf.get("nanolink") or {}).items() if k in s})
    d = list(s.get("drives") or [])
    s["drives"] = (d + [""] * DRIVES)[:max(DRIVES, len(d))]
    return s


def installed():
    return os.path.isfile(VENV_PY) and os.path.isfile(os.path.join(PYDW, "pyDriveWire.py"))


def install(log=print):
    """Fetch pyDriveWire and its Python, as nanolink-server.sh does."""
    if not os.path.isfile(SCRIPT):
        raise NanoLinkError(f"no {SCRIPT}: the program's folder is not a whole checkout")
    p = subprocess.Popen(["bash", SCRIPT, "install"], stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True)
    for line in p.stdout:
        log(line.rstrip())
    if p.wait() != 0 or not installed():
        raise NanoLinkError("installing pyDriveWire failed (see the log)")


def disk_files(top):
    """The disk images below `top`, as relative paths with "/", A-Z."""
    out = []
    for d, dirs, names in os.walk(top):
        dirs[:] = sorted(x for x in dirs if not x.startswith("."))
        for n in names:
            if n.lower().endswith(DISK_EXT) and not n.startswith("."):
                out.append(os.path.relpath(os.path.join(d, n), top).replace(os.sep, "/"))
    return sorted(out, key=str.lower)


def local_addresses():
    """This PC's IPv4 addresses on its networks (not 127.x), the one with
    the default route first."""
    out = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("192.0.2.1", 9))         # no packet is sent: it picks the route
        out.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    try:
        r = subprocess.run(["hostname", "-I"], capture_output=True, text=True, timeout=3)
        out += r.stdout.split()
    except (OSError, subprocess.SubprocessError):
        pass
    seen = []
    for a in out:
        try:
            ip = ipaddress.ip_address(a)
        except ValueError:
            continue
        if ip.version == 4 and not ip.is_loopback and a not in seen:
            seen.append(a)
    return seen


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


# --------------------------------------------------------------------------
# The relay
# --------------------------------------------------------------------------
class _Session:
    """One bridge connection and the pyDriveWire connection joined to it."""

    def __init__(self, bridge, addr):
        self.bridge, self.addr = bridge, addr
        self.up = None
        self.since = time.time()
        self.closed = False
        self.lock = threading.Lock()

    def close(self):
        with self.lock:
            if self.closed:
                return False
            self.closed = True
        for s in (self.bridge, self.up):
            if s is None:
                continue
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                s.close()
            except OSError:
                pass
        return True


class Relay:
    """Listens for the bridge on `port` and joins the newest bridge
    connection to pyDriveWire on 127.0.0.1:`upstream`."""

    def __init__(self, port, upstream, host="0.0.0.0", log=None, connect_wait=10.0):
        self.port, self.upstream, self.host = int(port), int(upstream), host
        self.log = log or (lambda t: None)
        self.connect_wait = connect_wait
        self.sock = None
        self.session = None
        self.lock = threading.Lock()
        self.stopping = False
        self.to_server = self.from_server = 0      # bytes, over every session
        self.connections = 0                       # bridge connections taken
        self.last_addr = None                      # the bridge's address, last seen
        self.thread = None

    def start(self):
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind((self.host, self.port))
        except OSError as e:
            s.close()
            if e.errno == 98:
                raise NanoLinkError(
                    f"port {self.port} is in use: another DriveWire server is running "
                    "(stop it, or choose another port and give it to the bridge)")
            raise NanoLinkError(f"port {self.port}: {e.strerror or e}")
        s.listen(4)
        self.sock = s
        if self.port == 0:
            self.port = s.getsockname()[1]
        self.thread = threading.Thread(target=self._accept, daemon=True)
        self.thread.start()
        return self

    def stop(self):
        self.stopping = True
        if self.sock:
            try:
                self.sock.close()
            except OSError:
                pass
        with self.lock:
            sess, self.session = self.session, None
        if sess:
            sess.close()
        if self.thread:
            self.thread.join(2)

    @property
    def connected(self):
        s = self.session
        return s is not None and not s.closed and s.up is not None

    def status(self):
        s = self.session
        return {"connected": self.connected, "bridge": self.last_addr,
                "since": s.since if s and not s.closed else None,
                "to_server": self.to_server, "from_server": self.from_server,
                "connections": self.connections}

    def _accept(self):
        while not self.stopping:
            try:
                r, _, _ = select.select([self.sock], [], [], 0.5)
            except (OSError, ValueError):
                return
            if not r:
                continue
            try:
                conn, addr = self.sock.accept()
            except OSError:
                if self.stopping:
                    return
                continue
            conn.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
            conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            new = _Session(conn, addr)
            with self.lock:
                old, self.session = self.session, new
            self.connections += 1
            self.last_addr = addr[0]
            if old and old.close():
                self.log(f"NanoLink: the bridge connected again from {addr[0]}: "
                         "the old connection is dropped")
            else:
                self.log(f"NanoLink: the bridge connected from {addr[0]}")
            threading.Thread(target=self._join, args=(new,), daemon=True).start()

    def _join(self, sess):
        # pyDriveWire takes the next connection once it has seen the old one
        # end, which can take it a moment: try for a while
        deadline = time.monotonic() + self.connect_wait
        up = None
        while not sess.closed and not self.stopping:
            try:
                up = socket.create_connection(("127.0.0.1", self.upstream), timeout=2)
                break
            except OSError:
                if time.monotonic() > deadline:
                    break
                time.sleep(0.2)
        if up is None:
            if not sess.closed:
                self.log("NanoLink: pyDriveWire is not answering; the bridge will try again")
            sess.close()
            return
        up.settimeout(None)
        up.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        with sess.lock:
            if sess.closed:
                up.close()
                return
            sess.up = up
        threading.Thread(target=self._pump, args=(sess, sess.bridge, up, True),
                         daemon=True).start()
        self._pump(sess, up, sess.bridge, False)

    def _pump(self, sess, src, dst, to_server):
        try:
            while not sess.closed:
                data = src.recv(4096)
                if not data:
                    break
                dst.sendall(data)
                if to_server:
                    self.to_server += len(data)
                else:
                    self.from_server += len(data)
        except OSError:
            pass
        if sess.close() and not self.stopping and self.session is sess:
            self.log("NanoLink: " + ("the bridge disconnected" if to_server
                                     else "pyDriveWire closed the connection"))


# --------------------------------------------------------------------------
# pyDriveWire
# --------------------------------------------------------------------------
class Server:
    """pyDriveWire as a child process, behind a Relay on `port`."""

    def __init__(self, port=DEFAULT_PORT, log=None, python=None, pydw=None,
                 bind="0.0.0.0"):
        self.port = DEFAULT_PORT if port is None else int(port)   # 0: any free port
        self.log = log or (lambda t: None)
        self.python = python or VENV_PY
        self.pydw = pydw or PYDW
        self.bind = bind
        self.proc = None
        self.relay = None
        self.inner = None
        self.drives = {}              # drive -> path, as inserted here
        self.buf = ""                 # pyDriveWire's output, not yet handed out
        self.cond = threading.Condition()
        self.cmd_lock = threading.Lock()
        self.reader = None

    @property
    def running(self):
        return self.proc is not None and self.proc.poll() is None

    def start(self, drives=()):
        if self.running:
            return
        if not (os.path.isfile(self.python)
                and os.path.isfile(os.path.join(self.pydw, "pyDriveWire.py"))):
            raise NanoLinkError("pyDriveWire is not installed yet (Install pyDriveWire)")
        self.inner = free_port()
        # the bridge's port first: if another server has it, nothing starts
        self.relay = Relay(self.port, self.inner, host=self.bind, log=self.log).start()
        self.port = self.relay.port
        args = [self.python, "-u", os.path.join(self.pydw, "pyDriveWire.py"),
                "--hdbdos", "--accept", "--port", str(self.inner)]
        try:
            self.proc = subprocess.Popen(
                args, cwd=self.pydw, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, start_new_session=True,
                env=dict(os.environ, PYTHONUNBUFFERED="1"))
        except OSError as e:
            self.relay.stop()
            raise NanoLinkError(f"pyDriveWire: {e}")
        self.buf = ""
        self.drives = {}
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()
        # its prompt says it is ready for commands
        if not self._wait_for(PROMPT, 15):
            out = self.buf.strip()
            self.stop()
            raise NanoLinkError("pyDriveWire did not start" + (f": {out[-400:]}" if out else ""))
        self.log(f"DriveWire: pyDriveWire is serving; the bridge connects to port {self.port}")
        for n, path in enumerate(drives):
            if path:
                ok, msg = self.insert(n, path)
                if not ok:
                    self.log(f"DriveWire: drive {n}: {msg}")

    def stop(self):
        p, self.proc = self.proc, None
        if p is not None and p.poll() is None:
            try:
                p.stdin.write(b"exit\n")
                p.stdin.flush()
            except OSError:
                pass
            try:
                p.wait(3)
            except subprocess.TimeoutExpired:
                p.terminate()
                try:
                    p.wait(3)
                except subprocess.TimeoutExpired:
                    p.kill()
                    p.wait()
        if self.relay:
            self.relay.stop()
            self.relay = None
        self.drives = {}

    def _read(self):
        p = self.proc
        out = p.stdout
        pending = ""
        while True:
            try:
                chunk = os.read(out.fileno(), 4096)
            except OSError:
                chunk = b""
            if not chunk:
                break
            text = chunk.decode("utf-8", "replace").replace("\r", "")
            with self.cond:
                self.buf += text
                self.cond.notify_all()
            pending += text
            # the log: whole lines, without the prompts
            *lines, pending = pending.split("\n")
            for line in lines:
                line = line.replace(PROMPT, "").rstrip()
                if line.strip():
                    self.log(f"pyDriveWire: {line}")
        with self.cond:
            self.cond.notify_all()
        if self.proc is p:
            self.log(f"DriveWire: pyDriveWire stopped (exit {p.poll()})")

    def _wait_for(self, token, timeout, start=0):
        """Wait until `token` is in the output after `start`; True if it came."""
        end = time.monotonic() + timeout
        with self.cond:
            while token not in self.buf[start:]:
                left = end - time.monotonic()
                if left <= 0 or not self.running:
                    return token in self.buf[start:]
                self.cond.wait(left)
            return True

    def command(self, cmd, timeout=5):
        """One console command; its answer is what it prints before the next
        prompt."""
        if not self.running:
            raise NanoLinkError("pyDriveWire is not running")
        if "\n" in cmd or "\r" in cmd:
            raise NanoLinkError("a command is one line")
        with self.cmd_lock:
            with self.cond:
                # what came before is not this answer
                self.buf = self.buf[self.buf.rfind(PROMPT) + len(PROMPT):] \
                    if PROMPT in self.buf else ""
                start = len(self.buf)
            try:
                self.proc.stdin.write(cmd.encode() + b"\n")
                self.proc.stdin.flush()
            except OSError as e:
                raise NanoLinkError(f"pyDriveWire: {e}")
            if not self._wait_for(PROMPT, timeout, start):
                raise NanoLinkError(f"pyDriveWire did not answer {cmd!r}")
            with self.cond:
                ans = self.buf[start:]
                cut = ans.find(PROMPT)
                self.buf = self.buf[start + cut + len(PROMPT):]
            return ans[:cut].strip()

    def insert(self, drive, path):
        """(ok, message)."""
        path = os.path.abspath(path)
        if not os.path.isfile(path):
            return False, f"no file {path}"
        ans = self.command(f"dw disk insert {int(drive)} {path}")
        # its answer is the last line; a server log line may come before it
        if any(line.startswith(f"open({int(drive)},") for line in ans.splitlines()):
            self.drives[int(drive)] = path
            return True, ans
        return False, ans or "no answer"

    def eject(self, drive):
        ans = self.command(f"dw disk eject {int(drive)}")
        self.drives.pop(int(drive), None)
        return True, ans

    def show(self):
        """{drive: name} of what pyDriveWire has in its drives."""
        return parse_show(self.command("dw disk show"))

    def status(self):
        st = self.relay.status() if self.relay else {
            "connected": False, "bridge": None, "since": None,
            "to_server": 0, "from_server": 0, "connections": 0}
        st["running"] = self.running
        st["port"] = self.port
        return st


def parse_show(text):
    out = {}
    for line in text.splitlines():
        m = re.match(r"^(\d+)\s{2,}(.*)$", line.strip("\n"))
        if m and m.group(2).strip() != "None":
            out[int(m.group(1))] = m.group(2).strip()
    return out


# --------------------------------------------------------------------------
# The bridge's web page
# --------------------------------------------------------------------------
def _get(url, timeout):
    req = urllib.request.Request(url, headers={"User-Agent": "coconano"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read(16384).decode("utf-8", "replace")


def _url(addr, path="/"):
    addr = addr.strip()
    if not addr.startswith(("http://", "https://")):
        addr = "http://" + addr
    return addr.rstrip("/") + path


def parse_page(text):
    """The bridge's state and settings from its page, or None if the page
    is not a NanoLink bridge's."""
    if "<title>NanoLink</title>" not in text:
        return None
    st = {}
    for k, v in re.findall(r"<tr><td>([^<]*)</td><td>([^<]*)</td></tr>", text):
        st[html.unescape(k).strip().lower()] = html.unescape(v).strip()
    m = re.search(r"(\d+) to the server, (\d+) from it", st.get("bytes", ""))
    out = {"network": st.get("network", ""), "address": st.get("address", ""),
           "server": st.get("server", ""),
           "to_server": int(m.group(1)) if m else None,
           "from_server": int(m.group(2)) if m else None}
    for name in ("ssid", "host", "port"):
        m = re.search(r'name=%s[^>]*value="?([^">]*)"?' % name, text)
        out[name] = html.unescape(m.group(1)) if m else ""
    m = re.search(r"<option value=(\d) selected", text)
    out["transport"] = int(m.group(1)) if m else 0
    return out


def bridge_status(addr, timeout=3):
    try:
        page = parse_page(_get(_url(addr), timeout))
    except (OSError, urllib.error.URLError, ValueError) as e:
        raise NanoLinkError(f"{addr}: {getattr(e, 'reason', None) or e}")
    if page is None:
        raise NanoLinkError(f"{addr} is not a NanoLink bridge")
    return page


def bridge_save(addr, ssid, password, host, port, transport, timeout=5):
    """Send the bridge its settings; it restarts with them.  A blank password
    keeps the one it has."""
    body = urllib.parse.urlencode({"ssid": ssid, "pass": password or "", "host": host,
                                   "port": str(int(port)),
                                   "transport": str(int(transport))}).encode()
    req = urllib.request.Request(_url(addr, "/save"), data=body, method="POST",
                                 headers={"User-Agent": "coconano",
                                          "Content-Type": "application/x-www-form-urlencoded"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            text = r.read(4096).decode("utf-8", "replace")
    except (OSError, urllib.error.URLError) as e:
        raise NanoLinkError(f"{addr}: {getattr(e, 'reason', None) or e}")
    if "Saved" not in text:
        raise NanoLinkError(f"the bridge did not save: {re.sub('<[^>]+>', '', text)[:200]}")
    return True


def find_bridges(hints=(), cancel=None, timeout=0.7, workers=64):
    """Addresses whose web page is a NanoLink bridge's: the hints first (the
    address the relay last saw, the one remembered), then every address of
    this PC's /24 networks, and the bridge's own setup network."""
    from concurrent.futures import ThreadPoolExecutor
    cand = [h for h in hints if h]
    for a in local_addresses():
        net = ipaddress.ip_network(a + "/24", strict=False)
        cand += [str(h) for h in net.hosts() if str(h) != a]
    cand.append("192.168.4.1")
    seen, order = set(), []
    for c in cand:
        if c not in seen:
            seen.add(c)
            order.append(c)

    def probe(a):
        if cancel and cancel():
            return None
        try:
            with socket.create_connection((a, 80), timeout=timeout):
                pass
            return a if parse_page(_get(_url(a), 2)) is not None else None
        except (OSError, urllib.error.URLError, ValueError):
            return None
    with ThreadPoolExecutor(workers) as ex:
        return [a for a in ex.map(probe, order) if a]
