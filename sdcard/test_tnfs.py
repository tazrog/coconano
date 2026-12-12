#!/usr/bin/env python3
"""Tests for tnfs.py: the client against a small TNFS server made here (UDP,
on localhost, serving a temporary folder), and the sync's rules.

    python3 test_tnfs.py
"""

import os
import shutil
import socket
import struct
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tnfs  # noqa: E402


class FakeServer:
    """Enough of a TNFS server for the client: one session, read only.
    drop_first drops every first copy of a request, to exercise the retries."""

    def __init__(self, root, drop_first=False, busy_once=False):
        self.root = root
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.port = self.sock.getsockname()[1]
        self.dirs, self.fds = {}, {}
        self.drop_first, self.busy_once = drop_first, busy_once
        self.seen = set()
        self.stop = False
        self.mounted = None
        self.requests = 0
        self.t = threading.Thread(target=self.run, daemon=True)
        self.t.start()

    def local(self, path):
        return os.path.join(self.root, path.lstrip("/"))

    def run(self):
        self.sock.settimeout(0.1)
        while not self.stop:
            try:
                msg, addr = self.sock.recvfrom(2048)
            except socket.timeout:
                continue
            except OSError:
                return
            sid, seq, cmd = struct.unpack_from("<HBB", msg, 0)
            body = msg[4:]
            self.requests += 1
            if self.drop_first and (seq, cmd) not in self.seen:
                self.seen.add((seq, cmd))
                continue
            if self.busy_once and cmd == tnfs.READ:
                self.busy_once = False
                self.sock.sendto(struct.pack("<HBBBH", sid, seq, cmd, tnfs.EAGAIN, 10), addr)
                continue
            status, data, sid = self.handle(sid, cmd, body)
            self.sock.sendto(struct.pack("<HBBB", sid, seq, cmd, status) + data, addr)

    def handle(self, sid, cmd, body):
        def cstr(b, i=0):
            j = b.index(b"\0", i)
            return b[i:j].decode(), j + 1
        if cmd == tnfs.MOUNT:
            path, i = cstr(body, 2)
            self.mounted = path
            return 0, bytes((6, 2)) + struct.pack("<H", 100), 0xBEEF
        if sid != 0xBEEF:
            return 0xFF, b"", sid
        if cmd == tnfs.UMOUNT:
            return 0, b"", sid
        if cmd == tnfs.OPENDIR:
            p = self.local(cstr(body)[0])
            if not os.path.isdir(p):
                return 0x02, b"", sid
            h = len(self.dirs) + 1
            self.dirs[h] = [".", ".."] + sorted(os.listdir(p))
            return 0, bytes((h,)), sid
        if cmd == tnfs.READDIR:
            left = self.dirs.get(body[0])
            if not left:
                return tnfs.EOF, b"", sid
            return 0, left.pop(0).encode() + b"\0", sid
        if cmd == tnfs.CLOSEDIR:
            self.dirs.pop(body[0], None)
            return 0, b"", sid
        if cmd == tnfs.STAT:
            p = self.local(cstr(body)[0])
            if not os.path.exists(p):
                return 0x02, b"", sid
            st = os.stat(p)
            mode = 0o040755 if os.path.isdir(p) else 0o100644
            return 0, struct.pack("<HHHIIII", mode, 0, 0, st.st_size if not
                                  os.path.isdir(p) else 0, 0, int(st.st_mtime), 0) + b"\0\0", sid
        if cmd == tnfs.OPEN:
            p = self.local(cstr(body, 4)[0])
            if not os.path.isfile(p):
                return 0x02, b"", sid
            fd = len(self.fds) + 3
            self.fds[fd] = open(p, "rb")
            return 0, bytes((fd,)), sid
        if cmd == tnfs.READ:
            fd, n = struct.unpack_from("<BH", body, 0)
            data = self.fds[fd].read(n)
            if not data:
                return tnfs.EOF, b"", sid
            return 0, struct.pack("<H", len(data)) + data, sid
        if cmd == tnfs.CLOSE:
            f = self.fds.pop(body[0], None)
            if f:
                f.close()
            return 0, b"", sid
        return 0x16, b"", sid

    def close(self):
        self.stop = True
        self.t.join()
        self.sock.close()


class TNFSTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.srv = os.path.join(self.tmp, "server")
        self.disks = os.path.join(self.tmp, "DISKS")
        os.makedirs(os.path.join(self.srv, "coco", "games", "deep"))
        os.makedirs(self.disks)
        self.put("coco/zork.dsk", b"Z" * 161280)
        self.put("coco/README.TXT", b"not a disk")
        self.put("coco/games/pac.DSK", b"P" * 1000)
        self.put("coco/games/deep/dig.dsk", b"D" * 2000)
        self.put("coco/huge.dsk", b"H" * (tnfs.DISK_MAX + 1))
        self.put("coco/.hidden.dsk", b"x")
        self.server = None

    def tearDown(self):
        if self.server:
            self.server.close()
        shutil.rmtree(self.tmp)

    def put(self, rel, data, mtime=None):
        p = os.path.join(self.srv, rel)
        with open(p, "wb") as f:
            f.write(data)
        if mtime:
            os.utime(p, (mtime, mtime))

    def start(self, **kw):
        if self.server:
            self.server.close()
        self.server = FakeServer(self.srv, **kw)
        return {"host": "127.0.0.1", "port": self.server.port, "path": "/coco"}

    def client(self, conf):
        return tnfs.Client(conf["host"], conf["port"], timeout=0.3)

    def sync(self, conf):
        return tnfs.sync_tnfs(conf, self.disks, log=lambda t: None,
                              client_factory=lambda *a: tnfs.Client(*a, timeout=0.3))

    def test_client(self):
        conf = self.start()
        with self.client(conf) as c:
            self.assertEqual(c.server_version, (2, 6))
            self.assertIn("zork.dsk", c.listdir("/coco"))
            self.assertTrue(c.stat("/coco/games").is_dir)
            self.assertEqual(c.stat("/coco/zork.dsk").size, 161280)
            self.assertEqual(c.read_file("/coco/zork.dsk"), b"Z" * 161280)
            with self.assertRaises(tnfs.TNFSError):
                c.listdir("/nope")

    def test_retries_and_busy(self):
        conf = self.start(drop_first=True, busy_once=True)
        with self.client(conf) as c:
            self.assertEqual(c.read_file("/coco/games/pac.DSK"), b"P" * 1000)

    def test_no_server(self):
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
        try:
            c = tnfs.Client("127.0.0.1", port, timeout=0.05, retries=1)
            with self.assertRaises(tnfs.TNFSError):
                c.mount()
            c.close()
        finally:
            s.close()

    def test_sync_rules(self):
        conf = self.start()
        dest = os.path.join(self.disks, "TNFS")
        r = self.sync(conf)
        got = sorted(os.path.relpath(p, dest) for p in r.fetched)
        # the server's folders one level deep; deeper ones go in their top folder
        self.assertEqual(got, ["games/dig.dsk", "games/pac.DSK", "zork.dsk"])
        self.assertEqual(len(r.skipped), 1)                  # huge.dsk
        self.assertFalse(os.path.exists(os.path.join(dest, ".hidden.dsk")))

        # again: nothing changed
        r = self.sync(conf)
        self.assertEqual((r.fetched, r.updated, r.same), ([], [], 3))

        # changed on the server only: fetched again
        self.put("coco/zork.dsk", b"Y" * 161280, mtime=1)
        r = self.sync(conf)
        self.assertEqual([os.path.basename(p) for p in r.updated], ["zork.dsk"])
        with open(os.path.join(dest, "zork.dsk"), "rb") as f:
            self.assertEqual(f.read(1), b"Y")

        # changed here (the CoCo saved to it) and on the server: kept
        with open(os.path.join(dest, "zork.dsk"), "r+b") as f:
            f.write(b"SAVED")
        self.put("coco/zork.dsk", b"X" * 161280, mtime=2)
        r = self.sync(conf)
        self.assertEqual(r.updated, [])
        with open(os.path.join(dest, "zork.dsk"), "rb") as f:
            self.assertEqual(f.read(5), b"SAVED")

        # deleted here: stays deleted; nothing is ever deleted here
        os.remove(os.path.join(dest, "games", "pac.DSK"))
        os.remove(os.path.join(self.srv, "coco", "games", "deep", "dig.dsk"))
        r = self.sync(conf)
        self.assertFalse(os.path.exists(os.path.join(dest, "games", "pac.DSK")))
        self.assertTrue(os.path.exists(os.path.join(dest, "games", "dig.dsk")))

    def test_own_file_never_overwritten(self):
        conf = self.start()
        dest = os.path.join(self.disks, "TNFS")
        os.makedirs(dest)
        with open(os.path.join(dest, "zork.dsk"), "wb") as f:
            f.write(b"MINE")
        r = self.sync(conf)
        with open(os.path.join(dest, "zork.dsk"), "rb") as f:
            self.assertEqual(f.read(), b"MINE")
        self.assertTrue(any(p.endswith("zork.dsk") for p, _ in r.kept))

    def test_max_files(self):
        conf = dict(self.start(), max_files=1)
        r = self.sync(conf)
        self.assertTrue(r.truncated)
        self.assertEqual(len(r.fetched), 1)


if __name__ == "__main__":
    unittest.main()
