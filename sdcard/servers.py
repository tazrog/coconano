"""servers.py -- the local servers the Servers tab shows and starts or stops:
the TNFS server that FujiNet reads disks from, and the CoCoAI server that
the CoCo's AICHAT program asks through FujiNet.

Each one is a Server: status() says whether it runs (and what it serves),
start() and stop() change that, and every call returns quickly or times
out, so the window can poll them from a thread.

    TNFS    tnfsd, as the systemd user unit tnfsd.service when there is one
            (systemctl --user), else the tnfsd program started here and
            stopped here, serving the folder in the settings
    CoCoAI  AICHAT's bridge, ~/cocoai/bridge/aichat_bridge.py on port 8642
            (up when it answers "AICHAT bridge OK"), started here, and the
            Ollama it asks (~/.local/ollama/bin/ollama, or on PATH): its
            systemd unit if it has one, else `ollama serve` started here, up
            when http://127.0.0.1:11434/api/version answers

Nothing here installs a server or writes a systemd unit.  A server this
program started runs on in the background when the window closes, as a
unit's does; its process id is kept in STATE_DIR so the next run can stop it.
"""

import json
import os
import re
import shutil
import signal
import socket
import subprocess
import time
import urllib.request

STATE_DIR = os.path.join(os.environ.get("XDG_STATE_HOME") or
                         os.path.expanduser("~/.local/state"), "coconano")
TNFS_PORT = 16384
OLLAMA_URL = "http://127.0.0.1:11434"
OLLAMA_DOWNLOAD = "https://ollama.com/download/linux"
# models to offer for download, with about how much they take: small ones
# answer sooner on a CPU, bigger ones know more (any name from
# ollama.com/library can be typed in too)
SUGGESTED_MODELS = [("llama3.2:1b", "1.3 GB, the fastest"),
                    ("llama3.2:3b", "2.0 GB, fast"),
                    ("gemma2:2b", "1.6 GB, fast"),
                    ("qwen2.5:3b", "1.9 GB, fast"),
                    ("phi3.5", "2.2 GB"),
                    ("mistral:7b", "4.1 GB, slower"),
                    ("qwen2.5:7b", "4.7 GB, slower"),
                    ("llama3.1:8b", "4.9 GB, slower, knows the most")]


def default_settings():
    return {"tnfs_folder": os.path.expanduser("~/FUJISD"),
            "tnfs_unit": "tnfsd.service",
            "ollama_unit": "ollama.service",
            "ollama_url": OLLAMA_URL,
            "cocoai_dir": os.path.expanduser("~/cocoai"),
            "ai_port": 8642,
            "ai_model": "llama3.1:8b"}


def settings(conf):
    """The "servers" settings in the program's settings, defaults filled in."""
    s = dict(default_settings())
    s.update(conf.get("servers") or {})
    return s


def _run(argv, timeout=10):
    """(returncode, stdout+stderr text) of a short command; 127 if missing."""
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL)
        return p.returncode, (p.stdout + p.stderr).strip()
    except FileNotFoundError:
        return 127, f"{argv[0]} is not installed"
    except subprocess.TimeoutExpired:
        return 124, f"{' '.join(argv)} took more than {timeout} s"


class Unit:
    """A systemd unit, the user's own (user=True) or the system's."""

    def __init__(self, name, user=True):
        self.name, self.user = name, user

    def _ctl(self, *args, timeout=10):
        return _run(["systemctl"] + (["--user"] if self.user else []) +
                    list(args) + [self.name], timeout)

    def props(self):
        rc, out = _run(["systemctl"] + (["--user"] if self.user else []) +
                       ["show", self.name, "--no-pager", "-p", "LoadState",
                        "-p", "ActiveState", "-p", "UnitFileState", "-p", "ExecStart",
                        "-p", "MainPID"])
        if rc != 0:
            return {}
        p = {}
        for line in out.splitlines():
            k, _, v = line.partition("=")
            p[k] = v
        return p

    def exists(self):
        return self.props().get("LoadState") == "loaded"

    def start(self):
        return self._ctl("start", timeout=90)

    def stop(self):
        return self._ctl("stop", timeout=90)

    def enable(self, on):
        return self._ctl("enable" if on else "disable")


def _exec_argv(execstart):
    """The argv[] out of systemctl show's ExecStart={ ... argv[]=... ; ... }."""
    i = execstart.find("argv[]=")
    if i < 0:
        return []
    return execstart[i + 7:].split(" ; ")[0].split()


def _pid_alive(pid, needle):
    """pid runs, and its command line has needle in it (not a reused pid)."""
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return needle.encode() in f.read()
    except OSError:
        return False


class _Child:
    """A server program started here, remembered by its pid in STATE_DIR."""

    def __init__(self, name, needle):
        self.path = os.path.join(STATE_DIR, name + ".pid")
        self.needle = needle

    def pid(self):
        try:
            pid = int(open(self.path).read().split()[0])
        except (OSError, ValueError, IndexError):
            return 0
        return pid if _pid_alive(pid, self.needle) else 0

    def start(self, argv, logname):
        os.makedirs(STATE_DIR, exist_ok=True)
        log = open(os.path.join(STATE_DIR, logname), "ab")
        p = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                             start_new_session=True, close_fds=True)
        log.close()
        with open(self.path, "w") as f:
            f.write(f"{p.pid}\n")
        time.sleep(0.5)
        if p.poll() is not None:
            return 1, f"it stopped at once (exit {p.returncode}): see {log.name}"
        return 0, f"started, process {p.pid}"

    def stop(self):
        pid = self.pid()
        if not pid:
            return 0, "it was not running"
        os.kill(pid, signal.SIGTERM)
        for _ in range(50):
            if not _pid_alive(pid, self.needle):
                break
            time.sleep(0.1)
        else:
            os.kill(pid, signal.SIGKILL)
        try:
            os.remove(self.path)
        except OSError:
            pass
        return 0, "stopped"


def local_addresses():
    """This computer's IPv4 addresses other than 127.x, for the FujiNet."""
    found = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("192.0.2.1", 9))          # no packet is sent
        found.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    rc, out = _run(["hostname", "-I"], 3)
    if rc == 0:
        for a in out.split():
            if "." in a and not a.startswith("127.") and a not in found:
                found.append(a)
    return found


class Status:
    """What a server is doing: state is "running", "stopped", "starting",
    or "missing" (not installed); how is "unit", "child" or "" ."""

    def __init__(self, state, text, how="", detail="", enabled=None, extra=None):
        self.state, self.text, self.how = state, text, how
        self.detail, self.enabled, self.extra = detail, enabled, extra or []
        self.models, self.ours = None, False     # the CoCoAI server's

    def __repr__(self):
        return f"Status({self.state!r}, {self.text!r}, how={self.how!r})"


class TNFSServer:
    title = "TNFS server"
    blurb = ("The disks FujiNet mounts: CONFIG lists this computer's folder as a "
             "TNFS host. tnfsd serves it on UDP and TCP port 16384.")

    def __init__(self, conf_settings):
        self.s = conf_settings
        self.unit = Unit(self.s["tnfs_unit"], user=True)
        self.child = _Child("tnfsd", "tnfsd")

    def program(self):
        return shutil.which("tnfsd") or next(
            (p for p in (os.path.expanduser("~/.local/bin/tnfsd"),) if os.access(p, os.X_OK)), "")

    def status(self):
        p = self.unit.props()
        if p.get("LoadState") == "loaded":
            argv = _exec_argv(p.get("ExecStart", ""))
            folder = argv[-1] if len(argv) > 1 else self.s["tnfs_folder"]
            st = p.get("ActiveState", "")
            enabled = p.get("UnitFileState") == "enabled"
            state = ("running" if st == "active" else
                     "starting" if st in ("activating", "reloading") else "stopped")
            text = {"running": "Running", "starting": "Starting…"}.get(
                state, "Stopped" if st != "failed" else "Stopped (it failed)")
            return Status(state, text, "unit", folder, enabled,
                          self._extra(folder, state))
        folder = self.s["tnfs_folder"]
        if not self.program():
            return Status("missing", "Not installed", "", folder)
        if self.child.pid():
            return Status("running", "Running", "child", folder, None,
                          self._extra(folder, "running"))
        if _run(["pgrep", "-x", "tnfsd"], 3)[0] == 0:
            return Status("running", "Running (started elsewhere)", "", folder, None,
                          self._extra(folder, "running"))
        return Status("stopped", "Stopped", "child", folder, None,
                      self._extra(folder, "stopped"))

    def _extra(self, folder, state):
        rows = [("Folder", folder)]
        if state == "running":
            addrs = local_addresses()
            rows.append(("Address for CONFIG",
                         ", ".join(addrs) if addrs else "this computer's address"))
        try:
            n = sum(len(f) for _, _, f in os.walk(folder))
            rows.append(("Files", f"{n} in the folder"))
        except OSError:
            pass
        return rows

    def start(self):
        if self.unit.exists():
            return self.unit.start()
        prog = self.program()
        if not prog:
            return 1, "tnfsd is not installed"
        folder = self.s["tnfs_folder"]
        if not os.path.isdir(folder):
            return 1, f"{folder} is not a folder"
        return self.child.start([prog, folder], "tnfsd.log")

    def stop(self):
        if self.unit.exists():
            return self.unit.stop()
        if not self.child.pid():
            return 1, "this tnfsd was not started here: stop it where it was started"
        return self.child.stop()

    def enable(self, on):
        return self.unit.enable(on)


class CoCoAIServer:
    """The CoCoAI server: AICHAT's bridge (~/cocoai/bridge/aichat_bridge.py,
    port 8642), which the CoCo's AICHAT program reaches through FujiNet, and
    the Ollama it asks.  Start brings Ollama up first if it is not answering
    (its systemd unit if it has one, else `ollama serve` here), then the
    bridge; Stop ends the bridge, and Ollama too if this program started it."""
    title = "CoCoAI server"
    blurb = ("AICHAT's bridge, which the CoCo's AICHAT program talks to through "
             "FujiNet, and Ollama, which runs the AI model on this computer.")

    def __init__(self, conf_settings):
        self.s = conf_settings
        self.url = self.s["ollama_url"].rstrip("/")
        self.port = int(self.s["ai_port"])
        self.child = _Child("aichat_bridge", "aichat_bridge.py")
        self.ollama_child = _Child("ollama", "ollama")

    # --- the pieces -------------------------------------------------------
    def bridge(self):
        p = os.path.join(os.path.expanduser(self.s["cocoai_dir"]), "bridge",
                         "aichat_bridge.py")
        return p if os.path.isfile(p) else ""

    def ollama(self):
        return shutil.which("ollama") or next(
            (p for p in (os.path.expanduser("~/.local/ollama/bin/ollama"),)
             if os.access(p, os.X_OK)), "")

    def unit(self):
        """Ollama's unit: the user's own first, then the installer's system one."""
        for user in (True, False):
            u = Unit(self.s["ollama_unit"], user=user)
            if u.props().get("LoadState") == "loaded":
                return u
        return None

    def _get(self, url, timeout=1.5):
        try:
            with urllib.request.urlopen(url, timeout=timeout) as r:
                return r.read().decode(errors="replace")
        except OSError:
            return None

    def ollama_up(self):
        t = self._get(self.url + "/api/version")
        try:
            return json.loads(t).get("version", "?") if t is not None else None
        except ValueError:
            return None

    def models(self):
        """The models Ollama has pulled (asked of Ollama, else its folder)."""
        t = self._get(self.url + "/api/tags")
        if t:
            try:
                return [m.get("name", "?") for m in json.loads(t).get("models", [])]
            except ValueError:
                pass
        lib = os.path.expanduser("~/.ollama/models/manifests/registry.ollama.ai/library")
        try:
            return sorted(f"{m}:{t}" for m in os.listdir(lib)
                          for t in os.listdir(os.path.join(lib, m)))
        except OSError:
            return []

    def bridge_up(self):
        """The bridge's own line ("AICHAT bridge OK, model ..."), or None."""
        t = self._get(f"http://127.0.0.1:{self.port}/")
        return t.strip() if t and t.startswith("AICHAT bridge") else None

    # --- what the card shows ---------------------------------------------
    def status(self):
        if not self.bridge():
            return Status("missing", "Not installed", "", self.s["cocoai_dir"], None,
                          [("Looked for", os.path.join(self.s["cocoai_dir"], "bridge",
                                                         "aichat_bridge.py"))])
        line = self.bridge_up()
        ver = self.ollama_up()
        addrs = local_addresses()
        where = ", ".join(f"{a}:{self.port}" for a in addrs) or f"this computer, port {self.port}"
        extra = [("Address for AICHAT", where)]
        model = line.split("model", 1)[1].strip() if line and "model" in line else self.s["ai_model"]
        extra.append(("Model", model))
        extra.append(("Ollama", f"running, version {ver}" if ver else
                      ("stopped" if self.ollama() or self.unit() else "not installed")))
        if line and ver:
            st = Status("running", "Running", "child", where, None, extra)
        elif line:
            st = Status("starting", "Bridge up, Ollama stopped", "child", where, None, extra)
        elif self.child.pid():
            st = Status("starting", "Starting…", "child", where, None, extra)
        else:
            st = Status("stopped", "Stopped", "child", where, None, extra)
        st.models = self.models()
        st.ours = bool(self.child.pid())
        return st

    # --- start and stop ----------------------------------------------------
    def start(self):
        if not self.bridge():
            return 1, "AICHAT's bridge is not there (cocoai/bridge/aichat_bridge.py)"
        said = []
        rc, out = self.ensure_ollama()
        if rc != 0:
            return rc, out
        if out:
            said.append(out)
        if self.bridge_up():
            return 0, ", ".join(said + ["the bridge was already running"])
        return self.start_bridge(said)

    def ensure_ollama(self):
        """Ollama answering: (0, "Ollama started"), (0, "") if it already
        was, or (rc, why not)."""
        if self.ollama_up() is None:
            unit = self.unit()
            if unit:
                rc, out = unit.start()
            elif self.ollama():
                env_argv = ["env", "OLLAMA_HOST=" + self.url.split("//", 1)[-1],
                            self.ollama(), "serve"]
                rc, out = self.ollama_child.start(env_argv, "ollama.log")
            else:
                return 1, "Ollama is not installed (~/.local/ollama, or on PATH)"
            if rc != 0:
                return rc, "Ollama: " + out
            for _ in range(60):
                if self.ollama_up() is not None:
                    break
                time.sleep(0.5)
            else:
                return 1, "Ollama started but does not answer on " + self.url
            return 0, "Ollama started"
        return 0, ""

    def start_bridge(self, said):
        rc, out = self.child.start(
            ["python3", self.bridge(), "--port", str(self.port),
             "--model", self.s["ai_model"], "--ollama", self.url], "aichat_bridge.log")
        if rc != 0:
            return rc, "the bridge: " + out
        for _ in range(20):
            if self.bridge_up():
                break
            time.sleep(0.25)
        return 0, ", ".join(said + [f"the bridge on port {self.port}, model {self.s['ai_model']}"])

    def switch_model(self, model):
        """The bridge on another model: restarted at once if this program
        runs it, else (stopped) only remembered for the next Start."""
        self.s["ai_model"] = model
        if not self.child.pid():
            if self.bridge_up():
                return 1, ("the bridge was started somewhere else: it keeps its "
                           "model until it is stopped there and started here")
            return 0, f"{model} from the next Start"
        self.child.stop()
        for _ in range(20):
            if not self.bridge_up():
                break
            time.sleep(0.1)
        return self.start_bridge([f"switched to {model}"])

    def pull(self, model, progress=None):
        """`ollama pull MODEL`, with Ollama started first if need be;
        progress(text) gets its progress lines.  -> (rc, text)."""
        if not self.ollama():
            return 1, "Ollama is not installed"
        rc, out = self.ensure_ollama()
        if rc != 0:
            return rc, out
        env = dict(os.environ, OLLAMA_HOST=self.url.split("//", 1)[-1])
        try:
            p = subprocess.Popen([self.ollama(), "pull", model], env=env,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                 stdin=subprocess.DEVNULL)
        except OSError as e:
            return 1, str(e)
        last, buf = "", b""
        while True:
            ch = p.stdout.read(1)
            if not ch:
                break
            if ch in (b"\r", b"\n"):
                line = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", buf.decode(errors="replace")).strip()
                buf = b""
                if line and line != last:
                    last = line
                    if progress:
                        progress(line)
            else:
                buf += ch
        p.wait()
        return (0, f"{model} downloaded") if p.returncode == 0 else (p.returncode, last or "it failed")

    # --- the AICHAT disk -----------------------------------------------------
    def bridge_addresses(self):
        """What the AICHAT disk can be built to call: this computer's
        addresses on the bridge's port."""
        return [f"{a}:{self.port}" for a in local_addresses()]

    @staticmethod
    def check_bridge(addr):
        """"" (no bridge: Pollinations), or host:port that fits AICHAT's
        40-character HOST_MAX -> None, else what is wrong with it."""
        if addr == "":
            return None
        host, _, port = addr.rpartition(":")
        if not host or not port.isdigit() or not 0 < int(port) < 65536:
            return "the address must be host:port, as 192.168.1.20:8642"
        if len(addr) > 40 or any(c in addr for c in " \"'\\$`"):
            return "the address is too long, or has a space or quote in it"
        return None

    def build_disk(self, addr, dests, progress=None):
        """Build cocoai's aichat.dsk with the bridge at addr (make
        BRIDGE=addr), check the address is in the program, and copy the disk
        into each folder in dests as AICHAT.DSK (one there that differs is
        kept as AICHAT.DSK~).  -> (rc, text, [paths written])."""
        why = self.check_bridge(addr)
        if why:
            return 1, why, []
        top = os.path.expanduser(self.s["cocoai_dir"])
        if not os.path.isfile(os.path.join(top, "Makefile")):
            return 1, f"there is no cocoai project in {top}", []
        env = dict(os.environ)
        env["PATH"] = os.path.expanduser("~/.local/bin") + os.pathsep + env.get("PATH", "")
        try:
            p = subprocess.Popen(["make", "BRIDGE=" + addr, "aichat.dsk"], cwd=top, env=env,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                 stdin=subprocess.DEVNULL, text=True)
        except OSError as e:
            return 1, f"make: {e}", []
        tail = []
        for line in p.stdout:
            line = line.rstrip()
            tail = (tail + [line])[-6:]
            if progress and line:
                progress(line)
        if p.wait() != 0:
            return 1, "the build failed: " + " / ".join(tail[-3:]), []
        dsk, binf = os.path.join(top, "aichat.dsk"), os.path.join(top, "aichat.bin")
        if not os.path.isfile(dsk):
            return 1, "the build made no aichat.dsk", []
        prog = open(binf, "rb").read() if os.path.isfile(binf) else b""
        if addr and addr.encode() not in prog:
            return 1, f"aichat.bin does not hold {addr}: the build did not take it", []
        data = open(dsk, "rb").read()
        written = []
        for d in dests:
            os.makedirs(d, exist_ok=True)
            out = os.path.join(d, "AICHAT.DSK")
            if os.path.isfile(out):
                if open(out, "rb").read() == data:
                    written.append(out)
                    continue
                os.replace(out, out + "~")
            tmp = out + ".partial"
            with open(tmp, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, out)
            written.append(out)
        to = addr or "Pollinations (no bridge)"
        return 0, f"AICHAT.DSK built for {to}" + (
            ": " + ", ".join(written) if written else f" (in {top})"), written

    def stop(self):
        said = []
        if self.child.pid():
            self.child.stop()
            said.append("the bridge stopped")
        elif self.bridge_up():
            return 1, ("this bridge was started somewhere else (bridge/start.sh in a "
                       "terminal?): stop it there, with Ctrl-C")
        if self.ollama_child.pid():
            self.ollama_child.stop()
            said.append("Ollama stopped")
        elif self.ollama_up() is not None:
            said.append("Ollama left running (not started here)")
        return 0, ", ".join(said) or "it was not running"

    def enable(self, on):
        return 1, "the CoCoAI server has no systemd unit"


def all_servers(conf):
    s = settings(conf)
    return [TNFSServer(s), CoCoAIServer(s)]
