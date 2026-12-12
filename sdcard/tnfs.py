"""TNFS: a client for the Trivial Network File System, and a one-way sync of
a TNFS server's disks into the profile's DISKS folder.

TNFS is the file server FujiNet reads its disks from (the protocol:
https://github.com/FujiNetWIFI/spectranet/blob/master/tnfs/tnfs-protocol.md).
This is the part of it the CoCo Nano program needs -- MOUNT, OPENDIR/READDIR,
STAT, OPEN/READ/CLOSE, UMOUNT -- over UDP, the transport every server has,
with nothing but the standard library.

Every message starts with a 4-byte header: the session id (16 bits, little
endian; 0 for MOUNT, whose reply gives it), a sequence number the reply
echoes, and the command.  A reply then has its status byte (0 = done, 0x21 =
end of file or directory, 0x07 = try again after the 16-bit milliseconds that
follow) and the command's data.  One request is in flight at a time; one that
gets no reply is sent again, with the same sequence number, so the server can
tell it is a repeat.

The sync (sync_tnfs) only ever brings files IN, and never deletes:

  * a .DSK the server has and the folder has not      fetched
  * one fetched before, changed on the server,
    and not changed here since                        fetched again
  * one fetched before and changed here since
    (the CoCo saved to it, synced back off the card)  kept: the server's is not fetched
  * one fetched before and deleted here               left deleted
  * a file of the same name that did not come from
    the server                                        kept: never overwritten
  * a disk too big for the FPGA (over 256 KB)         left on the server

What it fetched, and the server's size and time for each, is kept in
.tnfs-sync.json in the folder, which no transfer copies.  The server's own
folders are kept one level deep -- DISKS/TNFS/GAMES -- because the CoCo's
menu opens folders two levels below /DISKS; a disk deeper on the server goes
into its top folder.
"""

import hashlib
import json
import os
import socket
import struct
import time

DEFAULT_PORT = 16384
VERSION = (1, 2)                    # major, minor: what this client speaks
READ_SIZE = 512                     # fits one datagram on every server

# commands
MOUNT, UMOUNT = 0x00, 0x01
OPENDIR, READDIR, CLOSEDIR = 0x10, 0x11, 0x12
OPEN, READ, CLOSE, STAT = 0x29, 0x21, 0x23, 0x24

# status codes (the ones this client acts on; the rest are only reported)
OK, EOF, EAGAIN = 0x00, 0x21, 0x07
ERRORS = {
    0x01: "not permitted", 0x02: "no such file or folder", 0x03: "I/O error",
    0x05: "argument list too long", 0x06: "bad file handle", 0x07: "try again",
    0x08: "out of memory", 0x09: "access denied", 0x0A: "busy",
    0x0B: "already exists", 0x0C: "not a folder", 0x0D: "is a folder",
    0x0E: "invalid argument", 0x0F: "too many open files", 0x10: "too many open files",
    0x15: "name too long", 0x16: "not supported", 0x1F: "already in progress",
    0x21: "end of file", 0xFF: "invalid session",
}

O_RDONLY = 0x0001
S_IFMT, S_IFDIR = 0o170000, 0o040000

DISK_MAX = 512 * 512 + 255          # the FPGA's 512-sector disk table, + a JVC header
STATE_FILE = ".tnfs-sync.json"
DEFAULT_FOLDER = "TNFS"             # below the profile's DISKS folder
MAX_FILES = 1000                    # a public server can hold tens of thousands
MAX_DEPTH = 4                       # how deep the server's folders are walked


class TNFSError(Exception):
    def __init__(self, what, code=None):
        if code is not None:
            what = f"{what}: {ERRORS.get(code, f'error 0x{code:02X}')}"
        super().__init__(what)
        self.code = code


class Stat:
    def __init__(self, mode, size, mtime):
        self.mode, self.size, self.mtime = mode, size, mtime

    @property
    def is_dir(self):
        return (self.mode & S_IFMT) == S_IFDIR


def _cstr(s):
    b = s.encode("utf-8")
    if b"\0" in b:
        raise TNFSError(f"{s!r}: a NUL in a name")
    return b + b"\0"


class Client:
    """One session with a TNFS server, over UDP.

        with Client("tnfs.example.org") as c:
            for name in c.listdir("/coco"): ...
            data = c.read_file("/coco/zork.dsk")
    """

    def __init__(self, host, port=DEFAULT_PORT, mount="/", user="", password="",
                 timeout=2.0, retries=5):
        self.host, self.port = host, int(port or DEFAULT_PORT)
        self.mount_path = mount or "/"
        self.user, self.password = user or "", password or ""
        self.timeout, self.retries = timeout, retries
        self.sid = 0
        self.seq = 0
        self.sock = None
        self.server_version = None
        self.retry_ms = 0

    # --- the wire ---------------------------------------------------------
    def _addresses(self):
        """Every address the host name has, IPv4 first: "localhost" is ::1
        first on most systems, and many TNFS servers (tnfsd among them)
        listen on IPv4 only."""
        try:
            info = socket.getaddrinfo(self.host, self.port, 0, socket.SOCK_DGRAM)
        except socket.gaierror as e:
            raise TNFSError(f"{self.host}: {e.strerror or e}")
        info.sort(key=lambda i: i[0] != socket.AF_INET)
        out = []
        for i in info:
            if i not in out:
                out.append(i)
        return out

    def _open_socket(self, info=None):
        if self.sock is not None:
            self.sock.close()
        fam, kind, proto, _, addr = info or self._addresses()[0]
        self.sock = socket.socket(fam, kind, proto)
        self.addr = addr

    def _request(self, cmd, payload=b""):
        """Send one command and return (status, data) of its reply.  EAGAIN
        is waited out and sent again; no reply is sent again, then fails."""
        if self.sock is None:
            self._open_socket()
        self.seq = (self.seq + 1) & 0xFF
        msg = struct.pack("<HBB", self.sid, self.seq, cmd) + payload
        # never sooner than the server asked for at MOUNT
        wait = max(self.timeout, self.retry_ms / 1000.0)
        tries = 0
        while True:
            self.sock.sendto(msg, self.addr)
            deadline = time.monotonic() + wait
            reply = None
            while reply is None:
                left = deadline - time.monotonic()
                if left <= 0:
                    break
                self.sock.settimeout(left)
                try:
                    data, _ = self.sock.recvfrom(65536)
                except socket.timeout:
                    break
                except OSError as e:            # ICMP port unreachable, say
                    raise TNFSError(f"{self.host}:{self.port}: {e.strerror or e}")
                # a late reply to an earlier try, or to something else: not ours
                if len(data) >= 4 and data[2] == self.seq and data[3] == cmd:
                    reply = data
            if reply is None:
                tries += 1
                if tries > self.retries:
                    raise TNFSError(f"{self.host}:{self.port}: no reply from the server")
                continue
            if len(reply) < 5:
                return OK, b""
            status, data = reply[4], reply[5:]
            if cmd == MOUNT:
                self.sid = struct.unpack_from("<H", reply, 0)[0]
            if status == EAGAIN and len(data) >= 2:
                time.sleep(struct.unpack_from("<H", data, 0)[0] / 1000.0)
                tries += 1
                if tries > self.retries:
                    raise TNFSError("the server stayed busy", EAGAIN)
                continue
            return status, data

    # --- the session ------------------------------------------------------
    def mount(self):
        self.sid = 0
        payload = (bytes((VERSION[1], VERSION[0])) + _cstr(self.mount_path)
                   + _cstr(self.user) + _cstr(self.password))
        # the first address that answers is the one the session stays on
        addrs = self._addresses()
        for n, info in enumerate(addrs):
            self._open_socket(info)
            try:
                status, data = self._request(MOUNT, payload)
                break
            except TNFSError:
                if n + 1 == len(addrs):
                    raise
        if status != OK:
            self.sid = 0
            raise TNFSError(f"mounting {self.mount_path} on {self.host}", status)
        if len(data) >= 2:
            self.server_version = (data[1], data[0])
        if len(data) >= 4:
            self.retry_ms = struct.unpack_from("<H", data, 2)[0]
        return self

    def umount(self):
        if self.sid and self.sock is not None:
            try:
                self._request(UMOUNT)
            except TNFSError:
                pass
        self.sid = 0

    def close(self):
        self.umount()
        if self.sock is not None:
            self.sock.close()
            self.sock = None

    def __enter__(self):
        return self.mount()

    def __exit__(self, *exc):
        self.close()
        return False

    # --- files and folders ------------------------------------------------
    def listdir(self, path):
        """Names in a folder on the server, without . and .."""
        status, data = self._request(OPENDIR, _cstr(path))
        if status != OK or not data:
            raise TNFSError(f"opening the folder {path}", status)
        handle = data[0]
        names = []
        try:
            while True:
                status, data = self._request(READDIR, bytes((handle,)))
                if status == EOF:
                    break
                if status != OK:
                    raise TNFSError(f"reading the folder {path}", status)
                name = data.split(b"\0", 1)[0].decode("utf-8", "replace")
                if name not in (".", "..", ""):
                    names.append(name)
        finally:
            self._request(CLOSEDIR, bytes((handle,)))
        return names

    def stat(self, path):
        status, data = self._request(STAT, _cstr(path))
        if status != OK:
            raise TNFSError(path, status)
        if len(data) < 22:
            raise TNFSError(f"{path}: a short STAT reply")
        mode, _uid, _gid, size, _atime, mtime = struct.unpack_from("<HHHIII", data, 0)
        return Stat(mode, size, mtime)

    def read_file(self, path, limit=None, cancel=None):
        """The whole of a file, read READ_SIZE bytes a request.  More than
        `limit` bytes is an error, so a wrong file cannot fill memory."""
        status, data = self._request(OPEN, struct.pack("<HH", O_RDONLY, 0) + _cstr(path))
        if status != OK or not data:
            raise TNFSError(f"opening {path}", status)
        fd = data[0]
        out = bytearray()
        try:
            while True:
                if cancel and cancel():
                    raise TNFSError("cancelled")
                status, data = self._request(READ, struct.pack("<BH", fd, READ_SIZE))
                if status == EOF:
                    break
                if status != OK:
                    raise TNFSError(f"reading {path}", status)
                if len(data) < 2:
                    raise TNFSError(f"{path}: a short READ reply")
                n = struct.unpack_from("<H", data, 0)[0]
                chunk = data[2:2 + n]
                if not chunk:
                    break
                out += chunk
                if limit is not None and len(out) > limit:
                    raise TNFSError(f"{path}: larger than {limit} bytes")
        finally:
            self._request(CLOSE, bytes((fd,)))
        return bytes(out)


# --------------------------------------------------------------------------
# The settings
# --------------------------------------------------------------------------
def default_settings():
    """conf["tnfs"]: the server, the folder on it, and where its disks go
    (a folder of that name inside the profile's DISKS folder)."""
    return {"host": "", "port": DEFAULT_PORT, "mount": "/", "path": "/",
            "user": "", "password": "", "folder": DEFAULT_FOLDER,
            "max_files": MAX_FILES}


def settings(conf):
    s = default_settings()
    s.update({k: v for k, v in (conf.get("tnfs") or {}).items() if k in s})
    return s


# --------------------------------------------------------------------------
# The sync
# --------------------------------------------------------------------------
class SyncResult:
    def __init__(self):
        self.fetched = []        # local paths of disks new here
        self.updated = []        # local paths fetched again: changed on the server
        self.same = 0            # unchanged since the last sync
        self.kept = []           # (local path, why the server's was not fetched)
        self.skipped = []        # (server path, why)
        self.problems = []       # (server path, error)
        self.truncated = False   # stopped at max_files

    def summary(self):
        parts = [f"{len(self.fetched)} new", f"{len(self.updated)} updated",
                 f"{self.same} unchanged"]
        if self.kept:
            parts.append(f"{len(self.kept)} kept as they are here")
        if self.skipped:
            parts.append(f"{len(self.skipped)} left on the server")
        if self.problems:
            parts.append(f"{len(self.problems)} failed")
        return ", ".join(parts)


def _safe_name(name):
    """A server's file or folder name as a name on this computer, or None
    for one that could reach outside the folder (or a hidden one)."""
    if (not name or name.startswith(".") or "/" in name or "\\" in name
            or "\0" in name or name in (".", "..")):
        return None
    return name


def _sha1(path):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def _join(*parts):
    out = "/".join(p.strip("/") for p in parts if p.strip("/"))
    return "/" + out


def remote_disks(client, top, max_files=MAX_FILES, max_depth=MAX_DEPTH,
                 log=print, cancel=None):
    """[(server path, local relative path, Stat)] of the .DSK files at and
    below `top` on the server, and whether the walk stopped at max_files.
    The local path keeps the server's top-level folder only."""
    out = []
    fit = 0
    stack = [(top, "", 0)]
    while stack:
        if cancel and cancel():
            raise TNFSError("cancelled")
        path, local_dir, depth = stack.pop(0)
        try:
            names = sorted(client.listdir(path), key=str.lower)
        except TNFSError as e:
            log(f"TNFS: {e}")
            continue
        for name in names:
            safe = _safe_name(name)
            if safe is None:
                continue
            full = _join(path, name)
            if name.lower().endswith(".dsk"):
                try:
                    st = client.stat(full)
                except TNFSError as e:
                    log(f"TNFS: {e}")
                    continue
                if st.is_dir:
                    continue
                out.append((full, os.path.join(local_dir, safe) if local_dir else safe, st))
                # only a disk the FPGA can take counts towards the limit
                if 0 < st.size <= DISK_MAX:
                    fit += 1
                    if fit >= max_files:
                        return out, True
            elif depth + 1 <= max_depth:
                # a folder?  A name with a file's extension (GAME.ATR) is
                # taken for a file and not asked about, which saves a round
                # trip for each of the other machines' files on a big server
                stem, dot, ext = name.rpartition(".")
                if dot and stem and 1 <= len(ext) <= 4 and ext.isalnum():
                    continue
                try:
                    st = client.stat(full)
                except TNFSError:
                    continue
                if st.is_dir:
                    stack.append((full, local_dir or safe, depth + 1))
    return out, False


def sync_tnfs(conf_tnfs, disks_dir, log=print, progress=None, cancel=None,
              client_factory=Client):
    """Bring the server's disks into <disks_dir>/<folder>.  One way, never
    deleting, never overwriting a disk changed here: see the module's
    docstring.  Returns a SyncResult."""
    s = dict(default_settings(), **(conf_tnfs or {}))
    progress = progress or (lambda f, t="": None)
    cancel = cancel or (lambda: False)
    host = (s.get("host") or "").strip()
    if not host:
        raise TNFSError("no TNFS server is set")
    if not disks_dir:
        raise TNFSError("the profile has no DISKS folder")
    folder = _safe_name((s.get("folder") or DEFAULT_FOLDER).strip()) or DEFAULT_FOLDER
    dest = os.path.join(disks_dir, folder)
    os.makedirs(dest, exist_ok=True)
    state_path = os.path.join(dest, STATE_FILE)
    try:
        with open(state_path) as f:
            state = json.load(f)
        if not isinstance(state, dict):
            state = {}
    except (OSError, ValueError):
        state = {}
    files = state.setdefault("files", {})
    state["server"] = f"{host}:{s.get('port') or DEFAULT_PORT}{s.get('mount') or '/'}"

    res = SyncResult()
    log(f"TNFS: {host}, {s.get('path') or '/'} -> {dest}")
    progress(0.0, f"connecting to {host}")
    with client_factory(host, s.get("port") or DEFAULT_PORT, s.get("mount") or "/",
                        s.get("user") or "", s.get("password") or "") as c:
        found, res.truncated = remote_disks(c, s.get("path") or "/",
                                            int(s.get("max_files") or MAX_FILES),
                                            log=log, cancel=cancel)
        if res.truncated:
            log(f"TNFS: stopped at {len(found)} disks; choose a folder further "
                "down on the server to sync the rest")
        for i, (rpath, rel, st) in enumerate(found):
            if cancel():
                raise TNFSError("cancelled")
            progress(i / max(1, len(found)), rel)
            key = rel.replace(os.sep, "/")
            local = os.path.join(dest, rel)
            rec = files.get(key)
            if st.size == 0:
                res.skipped.append((rpath, "empty"))
                continue
            if st.size > DISK_MAX:
                res.skipped.append((rpath, f"{st.size // 1024} KB, more than the "
                                           "FPGA's 256 KB disk table"))
                continue
            here = os.path.isfile(local)
            if not here and rec:
                res.kept.append((local, "deleted here since it was fetched"))
                continue
            if here and not rec:
                res.kept.append((local, "a disk of the same name that did not come "
                                        "from the server"))
                continue
            if here and rec:
                if rec.get("size") == st.size and rec.get("mtime") == st.mtime:
                    res.same += 1
                    continue
                if _sha1(local) != rec.get("sha1"):
                    res.kept.append((local, "changed here (saved to on the CoCo) and "
                                            "on the server: yours is kept"))
                    continue
            try:
                data = c.read_file(rpath, limit=DISK_MAX, cancel=cancel)
            except TNFSError as e:
                if str(e) == "cancelled":
                    raise
                res.problems.append((rpath, str(e)))
                continue
            if len(data) != st.size:
                res.problems.append((rpath, f"read {len(data)} bytes of {st.size}"))
                continue
            os.makedirs(os.path.dirname(local), exist_ok=True)
            tmp = local + ".partial"
            with open(tmp, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, local)
            files[key] = {"size": st.size, "mtime": st.mtime,
                          "sha1": hashlib.sha1(data).hexdigest(), "server": rpath}
            (res.updated if here else res.fetched).append(local)
            # written as it goes, so a sync cut short still knows what it fetched
            _save_state(state_path, state)
    _save_state(state_path, state)
    progress(1.0, "")
    for p in res.fetched:
        log(f"TNFS: new     {p}")
    for p in res.updated:
        log(f"TNFS: updated {p}")
    for p, why in res.kept:
        log(f"TNFS: kept    {p}: {why}")
    for p, why in res.skipped:
        log(f"TNFS: left    {p}: {why}")
    for p, why in res.problems:
        log(f"TNFS: FAILED  {p}: {why}")
    log(f"TNFS: {res.summary()}")
    return res


def _save_state(path, state):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f, indent=1, sort_keys=True)
    os.replace(tmp, path)
