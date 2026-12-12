"""TNFS: a client for the Trivial Network File System, and a one-way sync of
a TNFS server's disks into the profile's DISKS folder.

TNFS is the file server FujiNet reads its disks from (the protocol:
https://github.com/FujiNetWIFI/spectranet/blob/master/tnfs/tnfs-protocol.md).
This is the part of it the CoCo Nano program needs -- MOUNT, OPENDIR/READDIR,
STAT, OPEN/READ/WRITE/CLOSE, MKDIR/RMDIR, UNLINK, RENAME, UMOUNT -- over UDP,
the transport every server has, with nothing but the standard library.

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
MKDIR, RMDIR = 0x13, 0x14
OPEN, READ, WRITE, CLOSE, STAT = 0x29, 0x21, 0x22, 0x23, 0x24
UNLINK, RENAME = 0x26, 0x28

# status codes (the ones this client acts on; the rest are only reported)
OK, EOF, EAGAIN = 0x00, 0x21, 0x07
ERRORS = {
    0x01: "not permitted", 0x02: "no such file or folder", 0x03: "I/O error",
    0x05: "argument list too long", 0x06: "bad file handle", 0x07: "try again",
    0x08: "out of memory", 0x09: "access denied", 0x0A: "busy",
    0x0B: "already exists", 0x0C: "not a folder", 0x0D: "is a folder",
    0x0E: "invalid argument", 0x0F: "too many open files", 0x10: "too many open files",
    0x11: "file too large", 0x12: "no space left on the server",
    0x14: "the server is read only", 0x15: "name too long", 0x16: "not supported",
    0x17: "folder not empty", 0x1F: "already in progress",
    0x21: "end of file", 0xFF: "invalid session",
}

O_RDONLY, O_WRONLY = 0x0001, 0x0002
O_CREAT, O_TRUNC, O_EXCL = 0x0100, 0x0200, 0x0400
WRITE_SIZE = 512                    # tnfsd takes 532-byte messages: 4 header + 3 + data
NEW_MODE = 0o644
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

    def entries(self, path):
        """[(name, Stat)] of a folder: its folders first, then its files, each
        A-Z.  A name the server lists but cannot STAT is left out."""
        out = []
        for name in self.listdir(path):
            try:
                out.append((name, self.stat(_join(path, name))))
            except TNFSError:
                pass
        out.sort(key=lambda e: (not e[1].is_dir, e[0].lower()))
        return out

    def exists(self, path):
        """The path's Stat, or None if the server has nothing there."""
        try:
            return self.stat(path)
        except TNFSError as e:
            if e.code == 0x02:
                return None
            raise

    def _simple(self, cmd, what, payload):
        status, _ = self._request(cmd, payload)
        if status != OK:
            raise TNFSError(what, status)

    def mkdir(self, path):
        self._simple(MKDIR, f"making the folder {path}", _cstr(path))

    def makedirs(self, path):
        """mkdir -p: every folder of the path that is not there yet."""
        so_far = ""
        for part in [p for p in path.split("/") if p]:
            so_far += "/" + part
            st = self.exists(so_far)
            if st is None:
                self.mkdir(so_far)
            elif not st.is_dir:
                raise TNFSError(f"{so_far}: a file, not a folder")

    def rmdir(self, path):
        """Removes a folder; the server refuses one that is not empty."""
        self._simple(RMDIR, f"removing the folder {path}", _cstr(path))

    def unlink(self, path):
        self._simple(UNLINK, f"deleting {path}", _cstr(path))

    def rename(self, src, dst):
        self._simple(RENAME, f"renaming {src} to {dst}", _cstr(src) + _cstr(dst))

    def write_file(self, path, data, replace=False, cancel=None, progress=None):
        """Put `data` on the server as `path`.  It is written to a hidden
        .NAME.part beside it, then renamed, so a send cut short never leaves a
        half disk under the real name.  An existing file is an error unless
        `replace`."""
        if not replace and self.exists(path) is not None:
            raise TNFSError(f"{path}", 0x0B)
        folder, _, name = path.rpartition("/")
        tmp = f"{folder}/.{name}.part"
        status, reply = self._request(
            OPEN, struct.pack("<HH", O_WRONLY | O_CREAT | O_TRUNC, NEW_MODE) + _cstr(tmp))
        if status != OK or not reply:
            raise TNFSError(f"creating {path}", status)
        fd = reply[0]
        done = False
        try:
            pos = 0
            while pos < len(data):
                if cancel and cancel():
                    raise TNFSError("cancelled")
                chunk = data[pos:pos + WRITE_SIZE]
                status, reply = self._request(
                    WRITE, struct.pack("<BH", fd, len(chunk)) + chunk)
                if status != OK:
                    raise TNFSError(f"writing {path}", status)
                n = struct.unpack_from("<H", reply, 0)[0] if len(reply) >= 2 else len(chunk)
                if n == 0:
                    raise TNFSError(f"writing {path}: the server took nothing")
                pos += n
                if progress:
                    progress(pos, len(data))
            done = True
        finally:
            self._request(CLOSE, bytes((fd,)))
            if not done:
                try:
                    self.unlink(tmp)
                except TNFSError:
                    pass
        try:
            self.rename(tmp, path)
        except TNFSError as e:
            # a server that cannot rename over a file (one on Windows)
            if not (replace and e.code == 0x0B):
                self._discard(tmp)
                raise
            try:
                self.unlink(path)
                self.rename(tmp, path)
            except TNFSError:
                self._discard(tmp)
                raise

    def _discard(self, path):
        try:
            self.unlink(path)
        except TNFSError:
            pass

    def remove_tree(self, path, cancel=None):
        """A folder and everything in it (for the tests' scratch folders)."""
        for name, st in self.entries(path):
            if cancel and cancel():
                raise TNFSError("cancelled")
            full = _join(path, name)
            if st.is_dir:
                self.remove_tree(full, cancel)
            else:
                self.unlink(full)
        self.rmdir(path)


# --------------------------------------------------------------------------
# The settings
# --------------------------------------------------------------------------
def default_settings():
    """conf["tnfs"]: the server, the folder on it, and where its disks go
    (a folder of that name inside the profile's DISKS folder); and the
    folder the TNFS tab last showed, where it sends to."""
    return {"host": "", "port": DEFAULT_PORT, "mount": "/", "path": "/",
            "user": "", "password": "", "folder": DEFAULT_FOLDER,
            "max_files": MAX_FILES,
            "browse": "/"}                  # the TNFS tab's folder on the server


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


# --------------------------------------------------------------------------
# Sending disks back: the CoCo's saves in DISKS/TNFS to where they came from
# --------------------------------------------------------------------------
class PushResult:
    def __init__(self):
        self.sent = []           # (local path, server path)
        self.same = 0            # not changed here since fetched
        self.kept = []           # (local path, why it was not sent)
        self.problems = []       # (local path, error)

    def summary(self):
        parts = [f"{len(self.sent)} sent", f"{self.same} unchanged"]
        if self.kept:
            parts.append(f"{len(self.kept)} not sent")
        if self.problems:
            parts.append(f"{len(self.problems)} failed")
        return ", ".join(parts)


def push_tnfs(conf_tnfs, disks_dir, log=print, progress=None, cancel=None,
              client_factory=Client):
    """The other way from sync_tnfs: each disk in <disks_dir>/<folder> that
    came from the server and was changed here since (the CoCo saved to it)
    goes back to the server path it came from -- only if the server's copy
    is still the one fetched.  Changed on both sides, deleted on the server,
    or a disk that never came from the server: not sent, and said so.
    Nothing is deleted on the server."""
    s = dict(default_settings(), **(conf_tnfs or {}))
    progress = progress or (lambda f, t="": None)
    cancel = cancel or (lambda: False)
    host = (s.get("host") or "").strip()
    if not host:
        raise TNFSError("no TNFS server is set")
    folder = _safe_name((s.get("folder") or DEFAULT_FOLDER).strip()) or DEFAULT_FOLDER
    dest = os.path.join(disks_dir or "", folder)
    state_path = os.path.join(dest, STATE_FILE)
    try:
        with open(state_path) as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    files = state.get("files") if isinstance(state, dict) else None
    res = PushResult()
    if not files:
        log(f"TNFS: nothing in {dest} came from the server yet; Sync from TNFS first")
        return res
    changed = []
    for key, rec in sorted(files.items()):
        local = os.path.join(dest, *key.split("/"))
        if not os.path.isfile(local):
            continue
        if _sha1(local) == rec.get("sha1"):
            res.same += 1
        else:
            changed.append((key, rec, local))
    log(f"TNFS: {dest} -> {host}: {len(changed)} changed here")
    if not changed:
        progress(1.0, "")
        log(f"TNFS: {res.summary()}")
        return res
    progress(0.0, f"connecting to {host}")
    with client_factory(host, s.get("port") or DEFAULT_PORT, s.get("mount") or "/",
                        s.get("user") or "", s.get("password") or "") as c:
        for i, (key, rec, local) in enumerate(changed):
            if cancel():
                raise TNFSError("cancelled")
            rpath = rec.get("server") or ""
            progress(i / len(changed), key)
            try:
                st = c.exists(rpath) if rpath else None
                if st is None:
                    res.kept.append((local, "no longer on the server"))
                    continue
                if st.size != rec.get("size") or st.mtime != rec.get("mtime"):
                    res.kept.append((local, "changed on the server too since it was "
                                            "fetched: neither is overwritten"))
                    continue
                with open(local, "rb") as f:
                    data = f.read()
                c.write_file(rpath, data, replace=True, cancel=cancel)
                st = c.stat(rpath)
            except TNFSError as e:
                if str(e) == "cancelled":
                    raise
                res.problems.append((local, str(e)))
                continue
            files[key] = dict(rec, size=st.size, mtime=st.mtime,
                              sha1=hashlib.sha1(data).hexdigest())
            res.sent.append((local, rpath))
            _save_state(state_path, state)
    progress(1.0, "")
    for p, r in res.sent:
        log(f"TNFS: sent    {p} -> {r}")
    for p, why in res.kept:
        log(f"TNFS: kept    {p}: {why}")
    for p, why in res.problems:
        log(f"TNFS: FAILED  {p}: {why}")
    log(f"TNFS: {res.summary()}")
    return res


# --------------------------------------------------------------------------
# Moving files by hand (the TNFS tab): look first, then copy
# --------------------------------------------------------------------------
NEW, SAME, DIFFERS, BLOCKED = "new", "same", "differs", "blocked"
GET_MAX = 16 << 20                  # no disk is this big; a wrong file is


class Item:
    """One file to copy: from `src` to `dst`, and what is at `dst` now."""

    def __init__(self, src, dst, state=NEW, why=""):
        self.src, self.dst, self.state, self.why = src, dst, state, why

    def __repr__(self):
        return f"Item({self.src!r} -> {self.dst!r}: {self.state})"


class CopyResult:
    def __init__(self):
        self.done = []           # Items copied
        self.same = []           # Items already there, the same
        self.skipped = []        # Items not copied, as asked or blocked
        self.problems = []       # (Item, error)

    def summary(self):
        parts = [f"{len(self.done)} copied"]
        if self.same:
            parts.append(f"{len(self.same)} already the same")
        if self.skipped:
            parts.append(f"{len(self.skipped)} skipped")
        if self.problems:
            parts.append(f"{len(self.problems)} failed")
        return ", ".join(parts)


def local_files(top):
    """Every file below `top`, as relative paths with "/", A-Z, without
    hidden ones (the sync's .tnfs-sync.json) or half-written ones."""
    out = []
    for d, dirs, names in os.walk(top):
        dirs[:] = sorted(x for x in dirs if not x.startswith("."))
        for n in names:
            if n.startswith(".") or n.endswith((".partial", ".tmp")):
                continue
            out.append(os.path.relpath(os.path.join(d, n), top).replace(os.sep, "/"))
    return sorted(out, key=str.lower)


def plan_send(client, pairs, cancel=None):
    """[(local path, server path)] -> [Item]: NEW, SAME (the same bytes are
    on the server), DIFFERS, or BLOCKED (a folder has the name)."""
    out = []
    for local, remote in pairs:
        if cancel and cancel():
            raise TNFSError("cancelled")
        st = client.exists(remote)
        if st is None:
            out.append(Item(local, remote))
        elif st.is_dir:
            out.append(Item(local, remote, BLOCKED, "a folder of that name is on the server"))
        elif st.size != os.path.getsize(local):
            out.append(Item(local, remote, DIFFERS))
        else:
            with open(local, "rb") as f:
                mine = f.read()
            theirs = client.read_file(remote, limit=len(mine), cancel=cancel)
            out.append(Item(local, remote, SAME if theirs == mine else DIFFERS))
    return out


def send(client, items, replace=(), log=print, progress=None, cancel=None):
    """Copy planned Items to the server: NEW ones, and DIFFERS ones whose
    server path is in `replace`.  Folders on the server are made as needed."""
    res = CopyResult()
    progress = progress or (lambda f, t="": None)
    made = set()
    for i, it in enumerate(items):
        if cancel and cancel():
            raise TNFSError("cancelled")
        if it.state == SAME:
            res.same.append(it)
            continue
        if it.state == BLOCKED or (it.state == DIFFERS and it.dst not in replace):
            res.skipped.append(it)
            continue
        progress(i / max(1, len(items)), os.path.basename(it.src))
        try:
            folder = it.dst.rpartition("/")[0]
            if folder and folder not in made:
                client.makedirs(folder)
                made.add(folder)
            with open(it.src, "rb") as f:
                data = f.read()
            client.write_file(it.dst, data, replace=it.state == DIFFERS, cancel=cancel)
        except (TNFSError, OSError) as e:
            if str(e) == "cancelled":
                raise
            res.problems.append((it, str(e)))
            log(f"TNFS: FAILED  {it.src}: {e}")
            continue
        res.done.append(it)
        log(f"TNFS: sent    {it.src} -> {it.dst}")
    progress(1.0, "")
    return res


def plan_get(client, pairs, cancel=None):
    """[(server path, local path)] -> [Item], as plan_send the other way."""
    out = []
    for remote, local in pairs:
        if cancel and cancel():
            raise TNFSError("cancelled")
        if os.path.isdir(local):
            out.append(Item(remote, local, BLOCKED, "a folder of that name is here"))
        elif not os.path.exists(local):
            out.append(Item(remote, local))
        else:
            st = client.stat(remote)
            if st.size != os.path.getsize(local):
                out.append(Item(remote, local, DIFFERS))
                continue
            theirs = client.read_file(remote, limit=st.size, cancel=cancel)
            with open(local, "rb") as f:
                out.append(Item(remote, local, SAME if f.read() == theirs else DIFFERS))
    return out


def get(client, items, replace=(), log=print, progress=None, cancel=None):
    """Copy planned Items from the server.  A file here that is replaced
    (its path in `replace`) is kept as NAME~ first."""
    res = CopyResult()
    progress = progress or (lambda f, t="": None)
    for i, it in enumerate(items):
        if cancel and cancel():
            raise TNFSError("cancelled")
        if it.state == SAME:
            res.same.append(it)
            continue
        if it.state == BLOCKED or (it.state == DIFFERS and it.dst not in replace):
            res.skipped.append(it)
            continue
        progress(i / max(1, len(items)), os.path.basename(it.src))
        try:
            data = client.read_file(it.src, limit=GET_MAX, cancel=cancel)
            os.makedirs(os.path.dirname(it.dst) or ".", exist_ok=True)
            tmp = it.dst + ".partial"
            with open(tmp, "wb") as f:
                f.write(data)
            if os.path.exists(it.dst):
                os.replace(it.dst, it.dst + "~")
            os.replace(tmp, it.dst)
        except (TNFSError, OSError) as e:
            if str(e) == "cancelled":
                raise
            res.problems.append((it, str(e)))
            log(f"TNFS: FAILED  {it.src}: {e}")
            continue
        res.done.append(it)
        log(f"TNFS: got     {it.src} -> {it.dst}")
    progress(1.0, "")
    return res
