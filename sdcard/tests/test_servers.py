#!/usr/bin/env python3
"""The Servers tab's servers (servers.py), against stand-ins only: a fake
systemctl on PATH that keeps a unit's state in a file, a fake tnfsd and a
fake ollama (a script whose `serve` answers /api/version on a free port).
Nothing here starts, stops or asks systemd about a real server.

    python3 tests/test_servers.py
"""
import json
import os
import socket
import stat
import sys
import tempfile
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

fails = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        fails.append(what)


tmp = tempfile.mkdtemp(prefix="test_servers_")
bin_ = os.path.join(tmp, "bin")
os.makedirs(bin_)
os.environ["XDG_STATE_HOME"] = os.path.join(tmp, "state")
os.environ["PATH"] = bin_ + os.pathsep + "/usr/bin:/bin"


def script(name, text):
    p = os.path.join(bin_, name)
    with open(p, "w") as f:
        f.write(text)
    os.chmod(p, os.stat(p).st_mode | stat.S_IEXEC)


# systemctl [--user] VERB UNIT, the units in $UNITS (a folder): a unit is
# there when UNITS/NAME exists, holding "active" or "inactive", and
# UNITS/NAME.enabled says it starts at login.  Every call is logged.
units = os.path.join(tmp, "units")
os.makedirs(units)
script("systemctl", f"""#!/bin/sh
U={units}
echo "$@" >> $U/calls
[ "$1" = "--user" ] && shift && scope=user || scope=system
verb=$1; shift
if [ "$verb" = show ]; then unit=$1; else unit=$1; fi
f=$U/$scope.$unit
case $verb in
  show)
    if [ -f $f ]; then
      echo LoadState=loaded
      st=$(cat $f); echo ActiveState=$st
      [ -f $f.enabled ] && echo UnitFileState=enabled || echo UnitFileState=disabled
      echo "ExecStart={{ path=/x/tnfsd ; argv[]=/x/tnfsd {tmp}/served ; ignore_errors=no }}"
      echo MainPID=0
    else
      echo LoadState=not-found; echo ActiveState=inactive
    fi ;;
  start) [ -f $f ] && echo active > $f || {{ echo "Unit $unit not found." >&2; exit 5; }} ;;
  stop) [ -f $f ] && echo inactive > $f ;;
  enable) touch $f.enabled ;;
  disable) rm -f $f.enabled ;;
esac
""")
script("pgrep", "#!/bin/sh\nexit 1\n")
os.makedirs(os.path.join(tmp, "served"))
open(os.path.join(tmp, "served", "LEDGER.DSK"), "wb").write(b"\0" * 10)

import servers  # noqa: E402
# never the real firewall: no ufw.conf (so "no firewall") unless a test makes one
servers.UFW_CONF = os.path.join(tmp, "ufw", "ufw.conf")
servers.UFW_RULES = os.path.join(tmp, "ufw", "user.rules")
# nor the real ~/.local: every install here goes into tmp
servers.LOCAL_BIN = os.path.join(tmp, "localbin")
servers.LOCAL_PREFIX = os.path.join(tmp, "localprefix")
servers.SRC_DIR = os.path.join(tmp, "src")

conf = {"servers": {"tnfs_folder": os.path.join(tmp, "served")}}

# --- tnfsd, not installed and no unit ---------------------------------------
t = servers.TNFSServer(servers.settings(conf))
t.program = lambda: ""
check(t.status().state == "missing", "no unit and no tnfsd: Not installed")

# --- tnfsd as a user unit ----------------------------------------------------
open(os.path.join(units, "user.tnfsd.service"), "w").write("inactive")
t = servers.TNFSServer(servers.settings(conf))
st = t.status()
check(st.state == "stopped" and st.how == "unit" and st.enabled is False,
      "a stopped user unit: Stopped, run by systemd, not at login")
check(st.detail == os.path.join(tmp, "served"), "its folder is read from the unit's ExecStart")
rc, _ = t.start()
st = t.status()
check(rc == 0 and st.state == "running", "Start starts the unit (systemctl --user start)")
check(("Files", "1 in the folder") in st.extra, "and it counts the folder's files")
check(any(k == "Address for CONFIG" for k, _ in st.extra), "and gives an address for CONFIG")
t.enable(True)
check(t.status().enabled is True, "Start when I log in: systemctl --user enable")
t.enable(False)
check(t.status().enabled is False, "and disable")
rc, _ = t.stop()
check(rc == 0 and t.status().state == "stopped", "Stop stops the unit")
calls = open(os.path.join(units, "calls")).read().split("\n")
check(all(c.startswith("--user") for c in calls if c),
      "tnfsd's unit is only ever the user's own (--user)")
os.remove(os.path.join(units, "user.tnfsd.service"))

# --- tnfsd started here, with no unit ---------------------------------------
script("tnfsd", "#!/usr/bin/env python3\nimport time\ntime.sleep(60)\n")
t = servers.TNFSServer(servers.settings(conf))
check(t.status().state == "stopped" and t.status().how == "child",
      "no unit but a tnfsd: Stopped, to be started here")
rc, out = t.start()
pid = t.child.pid()
check(rc == 0 and pid and t.status().state == "running", f"Start runs tnfsd FOLDER here ({out})")
rc, _ = t.stop()
time.sleep(0.2)
check(rc == 0 and t.status().state == "stopped" and not servers._pid_alive(pid, "tnfsd"),
      "Stop ends that process")
check(t.stop()[0] == 1, "Stop with nothing started here says so")
bad = servers.TNFSServer(servers.settings({"servers": {"tnfs_folder": "/no/such/folder"}}))
check(bad.start()[0] == 1, "a folder that is not there is not served")

# --- the CoCoAI server: AICHAT's bridge and Ollama ---------------------------
def free():
    with socket.socket() as so:
        so.bind(("127.0.0.1", 0))
        return so.getsockname()[1]


oport, bport = free(), free()
ourl = f"http://127.0.0.1:{oport}"
cocoai = os.path.join(tmp, "cocoai")
aconf = {"servers": {"ollama_url": ourl, "cocoai_dir": cocoai, "ai_port": bport,
                     "ai_model": "llama3.2:3b"}}
a = servers.CoCoAIServer(servers.settings(aconf))
a.ollama = lambda: ""
check(a.status().state == "missing", "no ~/cocoai bridge: Not installed")

# a fake bridge: answers / as aichat_bridge.py does, with its model
os.makedirs(os.path.join(cocoai, "bridge"))
with open(os.path.join(cocoai, "bridge", "aichat_bridge.py"), "w") as f:
    f.write("""import argparse, http.server
p = argparse.ArgumentParser(); p.add_argument("--port", type=int)
p.add_argument("--model"); p.add_argument("--ollama"); a = p.parse_args()
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.end_headers()
        self.wfile.write(("AICHAT bridge OK, model %s\\n" % a.model).encode())
    def log_message(self, *x): pass
http.server.HTTPServer(("127.0.0.1", a.port), H).serve_forever()
""")
# a fake `ollama serve`: answers /api/version and /api/tags
script("ollama", f"""#!/usr/bin/env python3
import http.server, json, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = {{"/api/version": {{"version": "0.9.9"}},
                "/api/tags": {{"models": [{{"name": "llama3.1:8b"}}, {{"name": "llama3.2:3b"}}]}}}}.get(self.path)
        self.send_response(200 if body else 404); self.end_headers()
        self.wfile.write(json.dumps(body or {{}}).encode())
    def log_message(self, *a): pass
if sys.argv[1:2] == ["pull"]:
    for pct in (0, 5, 50, 100):
        sys.stdout.write("\\x1b[?25lpulling abc123... %d%% \\r" % pct); sys.stdout.flush()
    sys.stdout.write("\\nsuccess\\n")
    open({os.path.join(tmp, "pulled")!r}, "w").write(sys.argv[2])
    sys.exit(0 if sys.argv[2] != "no-such-model" else 1)
assert sys.argv[1:] == ["serve"]
http.server.HTTPServer(("127.0.0.1", {oport}), H).serve_forever()
""")
a = servers.CoCoAIServer(servers.settings(aconf))
st = a.status()
check(st.state == "stopped", "bridge and Ollama installed, neither running: Stopped")
check(any(k == "Address for AICHAT" and v.endswith(f":{bport}") for k, v in st.extra),
      "the card gives AICHAT's address, this computer's on the bridge's port")
rc, out = a.start()
st = a.status()
check(rc == 0 and st.state == "running", f"Start brings up Ollama, then the bridge ({out})")
check(("Model", "llama3.2:3b") in st.extra, "the bridge runs the model in the settings")
check(a.models() == ["llama3.1:8b", "llama3.2:3b"], "the models Ollama has are listed")
check(("Ollama", "running, version 0.9.9") in st.extra, "and Ollama's version")
rc, out = a.switch_model("llama3.1:8b")
st = a.status()
check(rc == 0 and st.state == "running" and ("Model", "llama3.1:8b") in st.extra,
      f"choosing another model while it runs restarts the bridge on it ({out})")
check(st.models == ["llama3.1:8b", "llama3.2:3b"] and st.ours, "the status carries the models")
lines = []
rc, out = a.pull("gemma2:2b", lines.append)
check(rc == 0 and open(os.path.join(tmp, "pulled")).read() == "gemma2:2b",
      f"Download another model: ollama pull NAME ({out})")
check(lines and lines[-1] == "success" and any("50%" in l for l in lines)
      and not any("\x1b" in l for l in lines), "its progress comes line by line, without escapes")
check(a.pull("no-such-model")[0] != 0, "a model Ollama cannot find is a failure")
bpid, opid = a.child.pid(), a.ollama_child.pid()
rc, out = a.stop()
time.sleep(0.3)
check(a.switch_model("llama3.2:3b")[0] == 0 and a.s["ai_model"] == "llama3.2:3b",
      "chosen while stopped, it is kept for the next Start")
check(rc == 0 and a.status().state == "stopped" and not servers._pid_alive(bpid, "aichat")
      and not servers._pid_alive(opid, "ollama"),
      f"Stop ends the bridge, and Ollama, which it started ({out})")

# Ollama already running (started elsewhere): Start leaves it, Stop leaves it
import subprocess  # noqa: E402
other = subprocess.Popen([os.path.join(bin_, "ollama"), "serve"])
for _ in range(50):
    if a.ollama_up():
        break
    time.sleep(0.1)
rc, out = a.start()
check(rc == 0 and "Ollama started" not in out and a.status().state == "running",
      "an Ollama already running is used as it is")
rc, out = a.stop()
check(other.poll() is None and "left running" in out,
      "and Stop leaves it running: only the bridge stops")
other.terminate()
other.wait()

# a bridge started in a terminal (bridge/start.sh) is not this program's to stop
term = subprocess.Popen(["python3", os.path.join(cocoai, "bridge", "aichat_bridge.py"),
                         "--port", str(bport), "--model", "x"])
for _ in range(50):
    if a.bridge_up():
        break
    time.sleep(0.1)
check(a.stop()[0] == 1, "a bridge started elsewhere: Stop says to stop it there")
term.terminate()
term.wait()

# --- the AICHAT disk, from a stand-in cocoai project ------------------------
for t in ("lwasm", "lwlink", "cmoc", "decb"):     # the tools it is built with
    script(t, "#!/bin/sh\n")
with open(os.path.join(cocoai, "Makefile"), "w") as f:
    f.write("BRIDGE ?= 1.1.1.1:8642\n"
            "aichat.dsk: FORCE\n"
            "\t@echo Bridge: $(BRIDGE)\n"
            "\t@[ \"$(BRIDGE)\" != 6.6.6.6:1 ] || exit 2\n"
            "\tprintf 'PROG %s' '$(BRIDGE)' > aichat.bin\n"
            "\tprintf 'DISK %s' '$(BRIDGE)' > aichat.dsk\n"
            "FORCE:\n")
a = servers.CoCoAIServer(servers.settings(aconf))
check(a.check_bridge("") is None and a.check_bridge("192.168.1.20:8642") is None,
      "an address is host:port, or none (Pollinations)")
check(a.check_bridge("192.168.1.20") and a.check_bridge("h:99999") and
      a.check_bridge("x" * 40 + ":1") and a.check_bridge("a b:1"),
      "no port, a bad port, too long for AICHAT, or a space: refused")
d1, d2 = os.path.join(tmp, "DISKS"), os.path.join(tmp, "FUJISD")
os.makedirs(d2)
open(os.path.join(d2, "AICHAT.DSK"), "w").write("an older one")
lines = []
rc, out, written = a.build_disk("192.168.1.20:8642", [d1, d2], lines.append)
check(rc == 0 and open(os.path.join(d1, "AICHAT.DSK")).read() == "DISK 192.168.1.20:8642",
      f"make BRIDGE=address, and the disk into DISKS ({out})")
check(open(os.path.join(d2, "AICHAT.DSK")).read() == "DISK 192.168.1.20:8642" and
      open(os.path.join(d2, "AICHAT.DSK~")).read() == "an older one",
      "and into the TNFS folder, the older one kept as AICHAT.DSK~")
check("Bridge: 192.168.1.20:8642" in lines, "make's output comes line by line")
rc, out, _ = a.build_disk("6.6.6.6:1", [d1])
check(rc != 0 and open(os.path.join(d1, "AICHAT.DSK")).read() == "DISK 192.168.1.20:8642",
      "a failed build copies nothing")
check(a.build_disk("", [d1])[0] == 0 and open(os.path.join(d1, "AICHAT.DSK")).read() == "DISK ",
      "no address: built for Pollinations")
nocoai = servers.CoCoAIServer(servers.settings({"servers": {"cocoai_dir": os.path.join(tmp, "none")}}))
check(nocoai.build_disk("1.2.3.4:5", [d1])[0] == 1, "no cocoai project: nothing built")

import shutil  # noqa: E402
import tarfile  # noqa: E402

# --- Install…: tnfsd built from (stand-in) spectranet sources ----------------
servers.LOCAL_BIN = os.path.join(tmp, "localbin")
servers.SRC_DIR = os.path.join(tmp, "src")
servers.UNIT_DIR = os.path.join(tmp, "systemd-user")
# git clone URL DEST: a tnfs/tnfsd whose make makes bin/tnfsd; git pull: fine
script("git", f"""#!/bin/sh
echo "$@" >> {tmp}/git.calls
[ "$1" = -C ] && exit 0
for d; do :; done
mkdir -p "$d/tnfs/tnfsd" "$d/.git"
printf 'all:\\n\\t@[ "$(OS)" = LINUX ] || exit 3\\n\\tprintf "#!/bin/sh\\\\nsleep 60\\\\n" > bin/tnfsd\\nclean:\\n\\trm -f bin/tnfsd\\n' > "$d/tnfs/tnfsd/Makefile"
""")
os.remove(os.path.join(bin_, "tnfsd"))          # not on PATH: the build is what puts it there
served = os.path.join(tmp, "new served")
t = servers.TNFSServer(servers.settings(conf))
check(t.status().state == "missing", "before Install…: Not installed")
lines = []
rc, out = t.install(served, lines.append)
prog = os.path.join(servers.LOCAL_BIN, "tnfsd")
check(rc == 0 and os.access(prog, os.X_OK), f"Install… builds tnfsd into ~/.local/bin ({out})")
check(os.path.isdir(served), "and makes the folder it serves")
unit = open(os.path.join(servers.UNIT_DIR, "tnfsd.service")).read()
check(f'ExecStart="{prog}" "{served}"' in unit and "WantedBy=default.target" in unit,
      "and writes a user unit serving it, quoted for a space")
check("clone --depth 1 " + servers.SPECTRANET_GIT in open(os.path.join(tmp, "git.calls")).read(),
      "from FujiNet's spectranet repository")
check(t.status().state == "running", "and starts it")
rc, out = t.install(None, lines.append)
check(rc == 0 and "-C" in open(os.path.join(tmp, "git.calls")).read().split("\n")[-2],
      f"run again it pulls and rebuilds ({out})")
t.stop()
nogit = dict(os.environ)
os.environ["PATH"] = os.path.join(tmp, "empty")
check(t.install()[0] == 1 and "git" in t.install()[1], "with no git or make it says what is missing")
os.environ["PATH"] = nogit["PATH"]

# --- Install…: the CoCoAI server, the whole local AI ------------------------
servers.OLLAMA_HOME = os.path.join(tmp, "ollama-home")
dl = os.path.join(tmp, "download")
os.makedirs(os.path.join(dl, "pkg", "bin"))
shutil.move(os.path.join(bin_, "ollama"), os.path.join(dl, "pkg", "bin", "ollama"))
arch = {"x86_64": "amd64", "aarch64": "arm64"}.get(os.uname().machine, "amd64")
with tarfile.open(os.path.join(dl, f"ollama-linux-{arch}.tgz"), "w:gz") as tf:
    tf.add(os.path.join(dl, "pkg", "bin"), "bin")
servers.OLLAMA_FILES = "file://" + dl           # no .tar.zst there: the .tgz is used
src = os.path.join(tmp, "cocoai-src")
shutil.copytree(cocoai, src)
newhome = os.path.join(tmp, "home-cocoai")
os.makedirs(newhome)
open(os.path.join(newhome, "mine.txt"), "w").write("keep me")
iconf = {"servers": dict(aconf["servers"], cocoai_dir=newhome)}
# an Ollama installed on this computer is not the one under test
real_which = shutil.which
servers.shutil.which = lambda n, *k, **kw: None if n == "ollama" else real_which(n, *k, **kw)
a = servers.CoCoAIServer(servers.settings(iconf))
check(not a.ollama(), "before Install…: no Ollama")
check(a.install(os.path.join(tmp, "DISKS"))[0] == 1, "a folder that is not cocoai is refused")
lines = []
rc, out = a.install(src, "gemma2:2b", lines.append)
check(rc == 0 and a.is_cocoai(newhome), f"Install… copies cocoai in ({out})")
olds = [d for d in os.listdir(tmp) if d.startswith("home-cocoai.old-")]
check(olds and open(os.path.join(tmp, olds[0], "mine.txt")).read() == "keep me",
      "the one there before is kept as .old-DATE")
check(os.access(os.path.join(servers.OLLAMA_HOME, "bin", "ollama"), os.X_OK),
      "Ollama is downloaded and unpacked into ~/.local/ollama")
check(open(os.path.join(tmp, "pulled")).read() == "gemma2:2b", "the model is pulled")
st = a.status()
check(st.state == "running" and ("Model", "gemma2:2b") in st.extra,
      "and the server runs on it")
rc, out = a.install(None, "llama3.2:3b", lines.append)
check(rc == 0 and "already there" in out and a.status().state == "running",
      f"run again with a model Ollama has: nothing downloaded, restarted on it ({out})")
a.stop()

# with no folder chosen, CoCo Linux's own cocoai is used if there is one
servers.COCOAI_BUNDLED = [os.path.join(tmp, "none"), src]
b = servers.CoCoAIServer(servers.settings({"servers": dict(
    aconf["servers"], cocoai_dir=os.path.join(tmp, "fresh-cocoai"))}))
rc, out = b.install(None, "llama3.2:3b", lines.append)
check(rc == 0 and b.bridge() and b.status().state == "running",
      f"Install… with no folder uses the bundled cocoai ({out})")
b.stop()


# a system ollama.service this user may not start: Ollama is run here instead
class Denied:
    user = False

    def props(self):
        return {"LoadState": "loaded"}

    def start(self):
        return 1, "Access denied"


b.unit = Denied
rc, out = b.start()
check(rc == 0 and b.ollama_child.pid(), f"a system unit that may not be started: run here ({out})")
b.stop()
servers.shutil.which = real_which

# --- CMOC, from a stand-in source release -----------------------------------
for t in ("cmoc", "decb"):
    os.remove(os.path.join(bin_, t))
for t in ("which", "bison", "flex"):                # what CMOC's configure needs
    script(t, "#!/bin/sh\n")
import hashlib  # noqa: E402
import io  # noqa: E402
servers.LOCAL_PREFIX = os.path.join(tmp, "prefix")
rel = os.path.join(tmp, "cmocrel", f"cmoc-{servers.CMOC_VERSION}")
os.makedirs(rel)
with open(os.path.join(rel, "configure"), "w") as f:
    f.write("#!/bin/sh\necho \"$1\" > prefix.txt\n")
os.chmod(os.path.join(rel, "configure"), 0o755)
with open(os.path.join(rel, "Makefile"), "w") as f:
    f.write("all:\n\tprintf '#!/bin/sh\\necho cmoc\\n' > cmoc\n"
            "install:\n\tP=$$(sed 's/--prefix=//' prefix.txt); mkdir -p $$P/bin; "
            "cp cmoc $$P/bin/cmoc; chmod +x $$P/bin/cmoc\n")
buf = io.BytesIO()
with tarfile.open(fileobj=buf, mode="w:gz") as tf:
    tf.add(rel, os.path.basename(rel))
tgz = os.path.join(tmp, "cmoc.tgz")
open(tgz, "wb").write(buf.getvalue())
servers.CMOC_URL = "file://" + tgz
for t in ("lwasm", "lwlink"):
    script(t, "#!/bin/sh\n")
real_sha = servers.CMOC_SHA256
servers.CMOC_SHA256 = "0" * 64
rc, out = servers.install_cmoc()
check(rc == 1 and "SHA-256" in out and not os.path.exists(os.path.join(servers.SRC_DIR,
      f"cmoc-{servers.CMOC_VERSION}")), "a CMOC download that is not the expected file: nothing built")
servers.CMOC_SHA256 = hashlib.sha256(buf.getvalue()).hexdigest()
lines = []
rc, out = servers.install_cmoc(lines.append)
check(rc == 0 and os.access(os.path.join(servers.LOCAL_PREFIX, "bin", "cmoc"), os.X_OK),
      f"CMOC: configure --prefix=~/.local, make, make install ({out})")
servers.LOCAL_BIN = os.path.join(servers.LOCAL_PREFIX, "bin")
check(servers.install_cmoc()[1].startswith("cmoc already installed"), "a cmoc there already: skipped")
os.remove(os.path.join(bin_, "lwlink"))
check("lwtools" in servers.install_cmoc(force=True)[1], "with no lwtools it says so")
servers.CMOC_SHA256 = real_sha

# --- lwtools and ToolShed, from stand-ins -------------------------------------
servers.LOCAL_BIN = os.path.join(tmp, "prefix2", "bin")
servers.LOCAL_PREFIX = os.path.join(tmp, "prefix2")
for t in ("lwasm", "lwlink"):
    if os.path.exists(os.path.join(bin_, t)):
        os.remove(os.path.join(bin_, t))
noexec = os.path.join(tmp, "noexec")
os.makedirs(noexec)
open(os.path.join(noexec, "lwasm"), "w").write("#!/bin/sh\n")      # mode 644, as found
os.environ["PATH"] = bin_ + os.pathsep + noexec + os.pathsep + "/usr/bin:/bin"
check(servers._broken_on_path("lwasm") == os.path.join(noexec, "lwasm"),
      "an lwasm on PATH that cannot be run is seen")
check("lwasm" in servers._missing_tools(["lwasm"]), "... and counts as missing")
rel = os.path.join(tmp, "lwrel", f"lwtools-{servers.LWTOOLS_VERSION}")
os.makedirs(rel)
with open(os.path.join(rel, "Makefile"), "w") as f:
    f.write("all:\n\tprintf '#!/bin/sh\\n' > lwasm; cp lwasm lwlink\n"
            "install:\n\tmkdir -p $(PREFIX)/bin; cp lwasm lwlink $(PREFIX)/bin; "
            "chmod +x $(PREFIX)/bin/lwasm $(PREFIX)/bin/lwlink\n")
buf = io.BytesIO()
with tarfile.open(fileobj=buf, mode="w:gz") as tf:
    tf.add(rel, os.path.basename(rel))
open(os.path.join(tmp, "lw.tgz"), "wb").write(buf.getvalue())
servers.LWTOOLS_URL = "file://" + os.path.join(tmp, "lw.tgz")
real_lw = servers.LWTOOLS_SHA256
servers.LWTOOLS_SHA256 = "0" * 64
check("SHA-256" in servers.install_lwtools()[1], "an lwtools download that is not the expected file: refused")
servers.LWTOOLS_SHA256 = hashlib.sha256(buf.getvalue()).hexdigest()
lines = []
rc, out = servers.install_lwtools(lines.append)
check(rc == 0 and os.access(os.path.join(servers.LOCAL_BIN, "lwasm"), os.X_OK),
      f"lwtools: make, make install PREFIX=~/.local ({out})")
check(any("cannot be run" in x for x in lines), "... and it said why the system one would not do")
check(servers.install_lwtools()[1].startswith("lwtools already installed"), "lwtools there: skipped")
servers.LWTOOLS_SHA256 = real_lw

ts = os.path.join(tmp, "toolshed-src")
for d in servers.TOOLSHED_DIRS:
    os.makedirs(os.path.join(ts, "build", "unix", d))
    mk = "all:\n\ttrue\n"
    if d == "decb":
        mk = "all:\n\tprintf '#!/bin/sh\\necho decb\\n' > decb; chmod +x decb\n"
    open(os.path.join(ts, "build", "unix", d, "Makefile"), "w").write(mk)
os.remove(os.path.join(bin_, "git"))              # the real git now: a real clone
subprocess.run(["git", "init", "-q", ts], check=True)
subprocess.run(["git", "-C", ts, "add", "-f", "."], check=True)
subprocess.run(["git", "-C", ts, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "t"],
               check=True)
subprocess.run(["git", "-C", ts, "tag", servers.TOOLSHED_TAG], check=True)
servers.TOOLSHED_GIT = ts
rc, out = servers.install_toolshed()
check(rc == 0 and os.access(os.path.join(servers.LOCAL_BIN, "decb"), os.X_OK),
      f"ToolShed: its libraries and decb built, decb in ~/.local/bin ({out})")
check(servers.install_toolshed()[1].startswith("decb already installed"), "decb there: skipped")

# --- the firewall, against a stand-in ufw -------------------------------------
os.makedirs(os.path.dirname(servers.UFW_CONF))
check(servers.firewall() == "" and servers.port_allowed(16384, "udp") is True,
      "no ufw.conf: no firewall, every port counts as open")
script("ufw", "#!/bin/sh\n")
open(servers.UFW_CONF, "w").write("ENABLED=no\n")
check(servers.firewall() == "", "ufw installed but off: no firewall")
open(servers.UFW_CONF, "w").write("ENABLED=yes\nLOGLEVEL=low\n")
open(servers.UFW_RULES, "w").write("*filter\n### RULES ###\n### END RULES ###\nCOMMIT\n")
check(servers.firewall() == "ufw", "ufw on")
check(servers.port_allowed(16384, "udp") is False, "ufw with no rules keeps 16384/udp out")
row = servers.firewall_row(servers.TNFS_PORTS, "TNFS server")
check(row and "16384/udp" in row[1] and "16384/tcp" in row[1], f"the card says so ({row})")
open(servers.UFW_RULES, "w").write(
    "-A ufw-user-input -p udp --dport 16384 -s 192.168.1.0/24 -j ACCEPT\n"
    "-A ufw-user-input -p tcp -m multiport --dports 8000:8700 -j ACCEPT\n")
check(servers.port_allowed(16384, "udp") is True and servers.port_allowed(16384, "tcp") is False,
      "a udp rule lets udp in, not tcp")
check(servers.port_allowed(8642, "tcp") is True, "a port range counts")
open(servers.UFW_RULES, "w").write("")
log = os.path.join(tmp, "pkexec.log")
script("pkexec", f"#!/bin/sh\necho \"$@\" >> {log}\n")
os.environ["DISPLAY"] = ":99"
os.isatty = lambda fd: False                      # as in the window: never the real sudo
rc, out = servers.open_firewall(servers.TNFS_PORTS, "TNFS server")
ran = open(log).read() if os.path.exists(log) else ""
check(rc == 0 and ran.count("ufw allow") == 2 and "port 16384 proto udp" in ran
      and "port 16384 proto tcp" in ran, f"open_firewall asks once, through pkexec, for both ({ran.strip()})")
script("pkexec", "#!/bin/sh\nexit 126\n")
rc, out = servers.open_firewall(servers.TNFS_PORTS, "TNFS server")
check(rc == 1 and "still blocks" in out, "a refused password: it says the port is still shut")
script("pkexec", "#!/bin/sh\n[ \"$1\" = --disable-internal-agent ] || sleep 600\n"
       "echo 'Error executing command as another user: No authentication agent found.' >&2\nexit 127\n")
t0 = time.time()
rc, out = servers.open_firewall(servers.TNFS_PORTS, "TNFS server")
check(rc == 1 and "no polkit agent" in out and "sudo sh -c" in out and time.time() - t0 < 10,
      f"no polkit agent: it says so at once, with the command to run by hand ({out[:90]}…)")
open(servers.UFW_CONF, "w").write("ENABLED=no\n")

# --- firewalld over SSH: polkit refuses firewall-cmd, systemd still tells -----
script("firewall-cmd", "#!/bin/sh\necho 'Authorization failed.' >&2\nexit 253\n")
real_run = servers._run
fw_state = "active"
servers._run = lambda argv, timeout=10: (
    (0 if fw_state == "active" else 3, fw_state) if argv[:2] == ["systemctl", "is-active"]
    else real_run(argv, timeout))
check(servers.firewall() == "firewalld", "firewall-cmd refused, the unit active: firewalld is on")
check(servers.port_allowed(8642, "tcp") is None, "and whether a port is open cannot be told")
fw_state = "inactive"
check(servers.firewall() == "", "firewall-cmd there, the unit inactive: no firewall")
servers._run = real_run
os.remove(os.path.join(bin_, "firewall-cmd"))

# --- Ollama with no zstd: says so ---------------------------------------------
real_which, real_files = shutil.which, servers.OLLAMA_FILES
servers.OLLAMA_FILES = "file://" + os.path.join(tmp, "nothing-here")
shutil.which = lambda n, *a, **k: None if n == "zstd" else real_which(n, *a, **k)
rc, out = servers.CoCoAIServer(servers.default_settings()).download_ollama(lambda t: None)
shutil.which, servers.OLLAMA_FILES = real_which, real_files
check(rc == 1 and "needs zstd" in out, f"no zstd: named, with how to install it ({out[:90]}…)")

# a download zstd cannot unpack: its own words, not just "Broken pipe"
dl2 = os.path.join(tmp, "dl2")
os.makedirs(dl2)
open(os.path.join(dl2, f"ollama-linux-{arch}.tar.zst"), "wb").write(b"\0" * (8 << 20))
servers.OLLAMA_FILES = "file://" + dl2
rc, out = servers.CoCoAIServer(servers.default_settings()).download_ollama(lambda t: None)
servers.OLLAMA_FILES = real_files
check(rc == 1 and "zstd" in out, f"zstd fails: its reason is shown ({out[:110]})")

# --- the Servers tab's settings survive a restart -----------------------------
import sdcore
kept = sdcore.CONFIG_PATH, sdcore.PROFILE_HOME
sdcore.CONFIG_PATH = os.path.join(tmp, "conf", "config.json")
sdcore.PROFILE_HOME = os.path.join(tmp, "no-profiles")
conf = sdcore.load_config()
conf["servers"] = {"ai_model": "tiny:1b", "tnfs_folder": "/srv/disks"}
sdcore.save_config(conf)
got = servers.settings(sdcore.load_config())
check(got["ai_model"] == "tiny:1b" and got["tnfs_folder"] == "/srv/disks",
      "the model and the TNFS folder are still chosen after the settings are loaded again")


# coco install cocoai: the model kept when only the firewall was not opened,
# not when the model itself is missing
class Stub(servers.CoCoAIServer):
    have = []

    def install(self, src=None, model=None, progress=None):
        self.s["ai_model"] = model
        return 1, "the firewall still blocks it"

    def models(self):
        return self.have

    def status(self):
        return servers.Status("running", "Running")


real_server, servers.CoCoAIServer = servers.CoCoAIServer, Stub
servers.main(["cocoai", "--model", "absent:1b"])
check(sdcore.load_config()["servers"]["ai_model"] == "tiny:1b", "a model that did not download is not remembered")
Stub.have = ["other:2b"]
rc = servers.main(["cocoai", "--model", "other:2b"])
check(rc == 1 and sdcore.load_config()["servers"]["ai_model"] == "other:2b",
      "the firewall refused: still an error, but the model is remembered")
servers.CoCoAIServer = real_server
sdcore.CONFIG_PATH, sdcore.PROFILE_HOME = kept

# cocoai from its repository, when there is no copy here
subprocess.run(["git", "init", "-q", src], check=True)
subprocess.run(["git", "-C", src, "add", "-f", "."], check=True)
subprocess.run(["git", "-C", src, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "t"], check=True)
servers.COCOAI_BUNDLED, servers.COCOAI_GIT = [], "file://" + src
g = servers.CoCoAIServer(servers.settings({"servers": {"cocoai_dir": os.path.join(tmp, "cloned-cocoai")}}))
rc, got = g.fetch(lines.append)
check(rc == 0 and g.copy_cocoai(got, lines.append)[0] == 0 and g.bridge(), f"cocoai is cloned from its repository ({got})")
servers.COCOAI_GIT = "file://" + os.path.join(tmp, "nowhere")
rc, out = servers.CoCoAIServer(servers.settings({"servers": {"cocoai_dir": os.path.join(tmp, "none2")}})).install()
check(rc == 1 and "could not get cocoai" in out, f"and if it cannot be, that is said ({out[:60]})")

# --- the real bridge, its model missing from an Ollama that runs --------------
import importlib.util
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from types import SimpleNamespace


class NoModel(BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        body = b'{"error":"model \\"gone:1b\\" not found"}'
        self.send_response(404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


# cocoai is a repository of its own: the copy beside this one, or $COCOAI
REAL = os.path.join(os.environ.get("COCOAI") or os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(HERE))), "cocoai"), "bridge", "aichat_bridge.py")
if os.path.isfile(REAL):
    httpd = HTTPServer(("127.0.0.1", 0), NoModel)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    spec = importlib.util.spec_from_file_location("aichat_bridge", REAL)
    bridge = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bridge)
    bridge.args = SimpleNamespace(ollama=f"http://127.0.0.1:{httpd.server_port}", model="gone:1b", max_tokens=5)
    job = bridge.Job()
    bridge.generate(job, [])
    check(b"gone:1b is not downloaded" in job.buf and b"cannot reach" not in job.buf,
          f"the bridge names the missing model ({bytes(job.buf).decode().strip()})")
    httpd.shutdown()
    httpd.server_close()
    job = bridge.Job()
    bridge.generate(job, [])
    check(b"cannot reach Ollama" in job.buf, "and still says when Ollama is not running")
else:
    print("  --   the real bridge not tried: no cocoai beside this repository (or set COCOAI)")

shutil.rmtree(tmp, ignore_errors=True)
print("\nALL PASSED" if not fails else f"\n{len(fails)} FAILED")
sys.exit(1 if fails else 0)
