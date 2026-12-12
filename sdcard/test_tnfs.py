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
    """Enough of a TNFS server for the client: one session, reads and writes.
    drop_first drops every first copy of a request, to exercise the retries."""

    def __init__(self, root, drop_first=False, busy_once=False, short_writes=False):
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
        self.writes = 0
        self.short_writes = short_writes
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
            flags, _mode = struct.unpack_from("<HH", body, 0)
            p = self.local(cstr(body, 4)[0])
            if os.path.isdir(p):
                return 0x0D, b"", sid
            if flags & 3 == tnfs.O_RDONLY:
                if not os.path.isfile(p):
                    return 0x02, b"", sid
                f = open(p, "rb")
            else:
                if not os.path.isdir(os.path.dirname(p)):
                    return 0x02, b"", sid
                if os.path.exists(p) and flags & tnfs.O_EXCL:
                    return 0x0B, b"", sid
                if not os.path.exists(p) and not flags & tnfs.O_CREAT:
                    return 0x02, b"", sid
                f = open(p, "wb" if flags & tnfs.O_TRUNC or not os.path.exists(p) else "r+b")
            fd = max(self.fds, default=2) + 1
            self.fds[fd] = f
            return 0, bytes((fd,)), sid
        if cmd == tnfs.WRITE:
            fd, n = struct.unpack_from("<BH", body, 0)
            if fd not in self.fds:
                return 0x06, b"", sid
            data = body[3:3 + n]
            self.writes += 1
            if self.short_writes:
                data = data[:100]              # a server that takes part of it
            self.fds[fd].write(data)
            return 0, struct.pack("<H", len(data)), sid
        if cmd in (tnfs.MKDIR, tnfs.RMDIR, tnfs.UNLINK):
            p = self.local(cstr(body)[0])
            try:
                (os.mkdir if cmd == tnfs.MKDIR else
                 os.rmdir if cmd == tnfs.RMDIR else os.remove)(p)
            except FileExistsError:
                return 0x0B, b"", sid
            except FileNotFoundError:
                return 0x02, b"", sid
            except OSError as e:
                return {39: 0x17, 21: 0x0D, 20: 0x0C}.get(e.errno, 0x03), b"", sid
            return 0, b"", sid
        if cmd == tnfs.RENAME:
            a, i = cstr(body)
            b, _ = cstr(body, i)
            try:
                os.replace(self.local(a), self.local(b))
            except FileNotFoundError:
                return 0x02, b"", sid
            return 0, b"", sid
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

    def read(self, rel):
        with open(os.path.join(self.srv, rel), "rb") as f:
            return f.read()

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


    # --- writing ---------------------------------------------------------------
    def test_write_and_folders(self):
        conf = self.start(drop_first=True)
        data = bytes(range(256)) * 20                # ten WRITEs, each sent twice
        with self.client(conf) as c:
            c.mkdir("/new")
            with self.assertRaises(tnfs.TNFSError) as e:
                c.mkdir("/new")
            self.assertEqual(e.exception.code, 0x0B)
            c.makedirs("/new/a/b")
            self.assertTrue(c.stat("/new/a/b").is_dir)
            c.write_file("/new/a/disk.dsk", data)
            self.assertEqual(c.read_file("/new/a/disk.dsk"), data)
            # no half disk left behind under any name
            self.assertEqual(c.listdir("/new/a"), ["b", "disk.dsk"])
            with self.assertRaises(tnfs.TNFSError):
                c.write_file("/new/a/disk.dsk", b"other")      # not without replace
            c.write_file("/new/a/disk.dsk", b"other", replace=True)
            self.assertEqual(self.read("new/a/disk.dsk"), b"other")
            c.rename("/new/a/disk.dsk", "/new/renamed.dsk")
            self.assertIsNone(c.exists("/new/a/disk.dsk"))
            with self.assertRaises(tnfs.TNFSError) as e:
                c.rmdir("/new")                                 # not empty
            self.assertEqual(e.exception.code, 0x17)
            c.unlink("/new/renamed.dsk")
            names = [n for n, st in c.entries("/new")]
            self.assertEqual(names, ["a"])
            c.remove_tree("/new")
            self.assertIsNone(c.exists("/new"))
            c.write_file("/empty.dsk", b"")
            self.assertEqual(c.stat("/empty.dsk").size, 0)

    def test_short_writes(self):
        conf = self.start(short_writes=True)
        with self.client(conf) as c:
            c.write_file("/x.dsk", b"Q" * 1500)
        self.assertEqual(self.read("x.dsk"), b"Q" * 1500)
        self.assertGreaterEqual(self.server.writes, 15)

    def test_send_and_get(self):
        conf = self.start()
        mine = os.path.join(self.disks, "GAMES")
        os.makedirs(mine)
        for n, d in (("zork.dsk", b"Z" * 161280), ("new.dsk", b"N" * 300),
                     ("pac.DSK", b"mine")):
            with open(os.path.join(mine, n), "wb") as f:
                f.write(d)
        self.assertEqual(tnfs.local_files(self.disks),
                         ["GAMES/new.dsk", "GAMES/pac.DSK", "GAMES/zork.dsk"])
        os.makedirs(os.path.join(self.srv, "coco", "new.dsk"))      # a folder there
        with self.client(conf) as c:
            pairs = [(os.path.join(mine, n), "/coco/" + n) for n in ("zork.dsk", "new.dsk")]
            pairs.append((os.path.join(mine, "pac.DSK"), "/coco/games/pac.DSK"))
            pairs.append((os.path.join(mine, "new.dsk"), "/up/deep/new.dsk"))
            plan = tnfs.plan_send(c, pairs)
            self.assertEqual([i.state for i in plan],
                             [tnfs.SAME, tnfs.BLOCKED, tnfs.DIFFERS, tnfs.NEW])
            r = tnfs.send(c, plan, log=lambda t: None)
            self.assertEqual([i.dst for i in r.done], ["/up/deep/new.dsk"])
            self.assertEqual(len(r.skipped), 2)
            self.assertEqual(self.read("coco/games/pac.DSK"), b"P" * 1000)
            r = tnfs.send(c, plan, replace={"/coco/games/pac.DSK"}, log=lambda t: None)
            self.assertEqual(self.read("coco/games/pac.DSK"), b"mine")
            self.assertEqual(self.read("up/deep/new.dsk"), b"N" * 300)

            # and back: the one here that differs is kept as NAME~
            pairs = [("/coco/zork.dsk", os.path.join(mine, "zork.dsk")),
                     ("/coco/games/deep/dig.dsk", os.path.join(mine, "pac.DSK")),
                     ("/coco/games/deep/dig.dsk", os.path.join(self.disks, "x", "dig.dsk"))]
            plan = tnfs.plan_get(c, pairs)
            self.assertEqual([i.state for i in plan], [tnfs.SAME, tnfs.DIFFERS, tnfs.NEW])
            r = tnfs.get(c, plan, replace={os.path.join(mine, "pac.DSK")}, log=lambda t: None)
            self.assertEqual(len(r.done), 2)
        with open(os.path.join(mine, "pac.DSK"), "rb") as f:
            self.assertEqual(f.read(), b"D" * 2000)
        with open(os.path.join(mine, "pac.DSK~"), "rb") as f:
            self.assertEqual(f.read(), b"mine")
        self.assertTrue(os.path.isfile(os.path.join(self.disks, "x", "dig.dsk")))

    def test_push(self):
        conf = self.start()
        dest = os.path.join(self.disks, "TNFS")
        self.sync(conf)
        push = lambda: tnfs.push_tnfs(conf, self.disks, log=lambda t: None,  # noqa: E731
                                      client_factory=lambda *a: tnfs.Client(*a, timeout=0.3))
        r = push()
        self.assertEqual((r.sent, r.same), ([], 3))
        # the CoCo saved to two disks; one changed on the server too
        for rel in ("zork.dsk", os.path.join("games", "pac.DSK"), os.path.join("games", "dig.dsk")):
            with open(os.path.join(dest, rel), "r+b") as f:
                f.write(b"SAVED")
        self.put("coco/zork.dsk", b"X" * 161280, mtime=5)
        os.remove(os.path.join(self.srv, "coco", "games", "deep", "dig.dsk"))
        r = push()
        self.assertEqual([s for _, s in r.sent], ["/coco/games/pac.DSK"])
        self.assertEqual(len(r.kept), 2)
        self.assertEqual(self.read("coco/games/pac.DSK")[:5], b"SAVED")
        self.assertEqual(self.read("coco/zork.dsk")[:1], b"X")
        # what was sent is now the server's copy: a pull leaves it, a push has nothing new
        r = self.sync(conf)
        self.assertEqual(r.updated, [])
        r = push()
        self.assertEqual(r.sent, [])


if __name__ == "__main__":
    unittest.main()
