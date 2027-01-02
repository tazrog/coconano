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

Each can also be installed from here (install(), the card's Install…):

    TNFS    tnfsd built from FujiNet's spectranet repository (git clone,
            make OS=LINUX in tnfs/tnfsd), put in ~/.local/bin, the served
            folder made, and a systemd user unit tnfsd.service written for
            it if there is none, then started
    CoCoAI  the cocoai project, a repository of its own (git clone), or
            the one in a folder the user chooses, copied into
            ~/cocoai (one there already is kept as ~/cocoai.old-DATE), the
            bridge's Python packages in ~/cocoai/.venv if it lists any,
            Ollama downloaded from ollama.com into ~/.local/ollama, the model
            pulled, cmoc built (install_cmoc) for AICHAT.DSK if it is
            missing, and the server started: the whole local AI

Everything goes in the user's own folders: nothing needs sudo.  A server
this program started runs on in the background when the window closes, as a
unit's does; its process id is kept in STATE_DIR so the next run can stop it.
"""

import json
import os
import re
import shutil
import signal
import socket
import subprocess
import hashlib
import tarfile
import tempfile
import time
import urllib.request

STATE_DIR = os.path.join(os.environ.get("XDG_STATE_HOME") or
                         os.path.expanduser("~/.local/state"), "coconano")
TNFS_PORT = 16384
TNFS_PORTS = [(TNFS_PORT, "udp"), (TNFS_PORT, "tcp")]
LOCAL_BIN = os.path.expanduser("~/.local/bin")
SRC_DIR = os.path.join(os.environ.get("XDG_DATA_HOME") or
                       os.path.expanduser("~/.local/share"), "coconano", "src")
UNIT_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or
                        os.path.expanduser("~/.config"), "systemd", "user")
SPECTRANET_GIT = "https://github.com/FujiNetWIFI/spectranet"
OLLAMA_HOME = os.path.expanduser("~/.local/ollama")
LOCAL_PREFIX = os.path.expanduser("~/.local")
# CMOC, the 6809 C compiler AICHAT is built with (Pierre Sarrazin's; its site
# is http only, so the download is checked against this SHA-256)
CMOC_VERSION = "0.1.102"
CMOC_URL = f"http://sarrazip.com/dev/cmoc-{CMOC_VERSION}.tar.gz"
CMOC_SHA256 = "557ad7eb467110969f6de1c2b609271f9f9be133eac1d5f20229a920919630a9"
# lwtools, the 6809 assembler and linker CMOC needs (William Astle's; http
# only too, so checked against this SHA-256)
LWTOOLS_VERSION = "4.26"
LWTOOLS_URL = f"http://www.lwtools.ca/releases/lwtools/lwtools-{LWTOOLS_VERSION}.tar.gz"
LWTOOLS_SHA256 = "1eed7a8ab9e82403badf351c1ac7de9d26aaae126f7acac9ecde906fd6636bff"
# ToolShed, for decb, which puts AICHAT's program on its .DSK
TOOLSHED_GIT = "https://github.com/nitros9project/toolshed"
TOOLSHED_TAG = "v2_5"
TOOLSHED_DIRS = ["libtoolshed", "libnative", "libcecb", "librbf", "libcoco",
                 "libdecb", "libmisc", "libsys", "decb"]
# the cocoai project is a repository of its own, fetched when it is installed;
# CoCo Linux's own copy is used first, if it is there
COCOAI_GIT = "https://github.com/tazrog/cocoai"
COCOAI_BUNDLED = ["/opt/coconano/cocoai"]
OLLAMA_FILES = "https://ollama.com/download"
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


def _stream(argv, progress=None, cwd=None, env=None):
    """Run argv, its output line by line to progress(text); -> (rc, the last
    lines).  127 if the program is missing."""
    try:
        p = subprocess.Popen(argv, cwd=cwd, env=env, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, text=True,
                             errors="replace")
    except OSError as e:
        return 127, f"{argv[0]}: {e}"
    tail = []
    for line in p.stdout:
        line = line.rstrip()
        if line:
            tail = (tail + [line])[-4:]
            if progress:
                progress(line)
    return p.wait(), " / ".join(tail[-2:])


def _which(name):
    """A program on PATH or in ~/.local/bin, else ""."""
    p = shutil.which(name)
    if p:
        return p
    p = os.path.join(LOCAL_BIN, name)
    return p if os.access(p, os.X_OK) else ""


def _missing_tools(names):
    return [n for n in names if not _which(n)]


def _install_file(src, dst, mode=0o755):
    """src copied to dst through dst.partial, so a running dst is never half written."""
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    tmp = dst + ".partial"
    shutil.copyfile(src, tmp)
    os.chmod(tmp, mode)
    os.replace(tmp, dst)


def _unit_quote(arg):
    """One ExecStart argument, quoted for systemd (and its % specifiers)."""
    return '"' + arg.replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%") + '"'


def _git_checkout(url, dest, progress=None):
    """dest a shallow clone of url, brought up to date if it already is one."""
    if os.path.isdir(os.path.join(dest, ".git")):
        rc, out = _stream(["git", "-C", dest, "pull", "--ff-only"], progress)
        if rc == 0:
            return 0, ""
        if progress:
            progress(f"git pull failed ({out}): cloning it again")
        shutil.rmtree(dest, ignore_errors=True)
    elif os.path.exists(dest):
        shutil.rmtree(dest, ignore_errors=True)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    rc, out = _stream(["git", "clone", "--depth", "1", url, dest], progress)
    return rc, out


def install_cmoc(progress=None, force=False):
    """CMOC, the 6809 C compiler AICHAT.DSK is built with, from its source
    release into ~/.local (cmoc in ~/.local/bin): downloaded, its SHA-256
    checked, ./configure --prefix=~/.local, make, make install.  It needs
    lwtools (lwasm, lwlink) to work, and make and a C++ compiler to build.
    Skipped when a cmoc is there already, unless force.  -> (rc, text)."""
    say = progress or (lambda t: None)
    if _which("cmoc") and not force:
        return 0, f"cmoc already installed ({_which('cmoc')})"
    need = (_missing_tools(["make", "tar", "which", "bison", "flex"]) +
            ([] if _which("g++") or _which("c++") else ["g++"]))
    if need:
        return 1, ("building cmoc needs " + ", ".join(need) + " (" +
                   _pkg_hint(need) + ", then try again)")
    lw = _missing_tools(["lwasm", "lwlink"])
    if lw:
        return 1, ("cmoc needs lwtools (" + ", ".join(lw) + " missing or not "
                   "runnable): `coco install lwtools` builds it into ~/.local, then "
                   "install cmoc again")
    os.makedirs(SRC_DIR, exist_ok=True)
    say(f"downloading CMOC {CMOC_VERSION}, {CMOC_URL}")
    try:
        with urllib.request.urlopen(CMOC_URL, timeout=60) as r:
            data = r.read()
    except OSError as e:
        return 1, f"could not download CMOC: {e}"
    got = hashlib.sha256(data).hexdigest()
    if got != CMOC_SHA256:
        return 1, (f"the CMOC download is not the expected file (SHA-256 {got}, "
                   f"not {CMOC_SHA256}): nothing was built")
    top = os.path.join(SRC_DIR, f"cmoc-{CMOC_VERSION}")
    shutil.rmtree(top, ignore_errors=True)
    with tempfile.TemporaryFile() as f:
        f.write(data)
        f.seek(0)
        with tarfile.open(fileobj=f, mode="r:gz") as tf:
            names = tf.getnames()
            if not names or any(not n.startswith(f"cmoc-{CMOC_VERSION}") for n in names):
                return 1, "the CMOC archive is not laid out as expected"
            tf.extractall(SRC_DIR, filter="data")
    env = dict(os.environ, MAKEINFO="true")     # the manual comes built: no texinfo needed
    env["PATH"] = os.path.join(LOCAL_PREFIX, "bin") + os.pathsep + env.get("PATH", "")
    say(f"building CMOC (./configure --prefix={LOCAL_PREFIX}, make): a few minutes")
    for step in (["./configure", f"--prefix={LOCAL_PREFIX}"],
                 ["make", f"-j{os.cpu_count() or 2}", "MAKEINFO=true"],
                 ["make", "install", "MAKEINFO=true"]):
        rc, out = _stream(step, say, cwd=top, env=env)
        if rc != 0:
            return 1, f"CMOC: {' '.join(step)} failed: {out}"
    prog = os.path.join(LOCAL_PREFIX, "bin", "cmoc")
    if not os.access(prog, os.X_OK):
        return 1, f"CMOC built, but there is no {prog}"
    return 0, f"cmoc {CMOC_VERSION} installed in {os.path.dirname(prog)}"


def _pkg_hint(tools):
    """How to install these build tools on this system, as a command."""
    apt = {"g++": "build-essential", "gcc": "build-essential", "make": "build-essential"}
    pac = {"g++": "gcc", "gcc": "gcc", "make": "make"}
    if _which("pacman"):
        pk = sorted({pac.get(t, t) for t in tools})
        return "on Arch: sudo pacman -S --needed " + " ".join(pk)
    if _which("dnf"):
        pk = sorted({{"g++": "gcc-c++"}.get(t, t) for t in tools})
        return "on Fedora: sudo dnf install " + " ".join(pk)
    pk = sorted({apt.get(t, t) for t in tools})
    return "on Ubuntu / Pop!_OS: sudo apt install " + " ".join(pk)


def _download_tgz(url, sha256, top, say):
    """url, a .tar.gz checked against sha256, unpacked into SRC_DIR, where
    every name must start with top (its folder).  -> (rc, text)."""
    os.makedirs(SRC_DIR, exist_ok=True)
    say(f"downloading {url}")
    try:
        with urllib.request.urlopen(url, timeout=60) as r:
            data = r.read()
    except OSError as e:
        return 1, f"could not download {url}: {e}"
    got = hashlib.sha256(data).hexdigest()
    if got != sha256:
        return 1, (f"the download {url} is not the expected file (SHA-256 {got}, "
                   f"not {sha256}): nothing was built")
    shutil.rmtree(os.path.join(SRC_DIR, top), ignore_errors=True)
    with tempfile.TemporaryFile() as f:
        f.write(data)
        f.seek(0)
        with tarfile.open(fileobj=f, mode="r:gz") as tf:
            names = tf.getnames()
            if not names or any(not n.startswith(top) for n in names):
                return 1, f"the archive from {url} is not laid out as expected"
            tf.extractall(SRC_DIR, filter="data")
    return 0, ""


def _broken_on_path(name):
    """A file of that name on PATH that is there but cannot be run (an
    install that lost its execute bits), else ""."""
    for d in os.environ.get("PATH", "").split(os.pathsep):
        p = os.path.join(d, name)
        if os.path.isfile(p) and not os.access(p, os.X_OK):
            return p
    return ""


def install_lwtools(progress=None, force=False):
    """lwtools (lwasm, lwlink, lwar), which CMOC assembles and links with,
    from its source release into ~/.local/bin: downloaded, its SHA-256
    checked, make, make install PREFIX=~/.local.  Needs make and gcc.  Also
    the cure for a system copy that cannot be run (installed without its
    execute bits): ~/.local/bin comes first on PATH.  -> (rc, text)."""
    say = progress or (lambda t: None)
    if not _missing_tools(["lwasm", "lwlink"]) and not force:
        return 0, f"lwtools already installed ({_which('lwasm')})"
    for t in ("lwasm", "lwlink"):
        bad = _broken_on_path(t)
        if bad:
            say(f"{bad} is there but cannot be run (no execute permission): "
                f"building lwtools into {LOCAL_BIN} instead")
    need = _missing_tools(["make", "tar"]) + ([] if _which("gcc") or _which("cc") else ["gcc"])
    if need:
        return 1, ("building lwtools needs " + ", ".join(need) + " (" + _pkg_hint(need) + ")")
    top = f"lwtools-{LWTOOLS_VERSION}"
    rc, out = _download_tgz(LWTOOLS_URL, LWTOOLS_SHA256, top, say)
    if rc != 0:
        return rc, out
    src = os.path.join(SRC_DIR, top)
    say(f"building lwtools {LWTOOLS_VERSION} (make, make install PREFIX={LOCAL_PREFIX})")
    for step in (["make", f"-j{os.cpu_count() or 2}"],
                 ["make", "install", f"PREFIX={LOCAL_PREFIX}"]):
        rc, out = _stream(step, say, cwd=src)
        if rc != 0:
            return 1, f"lwtools: {' '.join(step)} failed: {out}"
    for t in ("lwasm", "lwlink"):
        if not os.access(os.path.join(LOCAL_PREFIX, "bin", t), os.X_OK):
            return 1, f"lwtools built, but there is no {t} in {LOCAL_PREFIX}/bin"
    return 0, f"lwtools {LWTOOLS_VERSION} installed in {os.path.join(LOCAL_PREFIX, 'bin')}"


def install_toolshed(progress=None, force=False):
    """decb, from ToolShed (the NitrOS-9 project's), built from its release
    tag and put in ~/.local/bin: only its libraries and decb are built, so
    FUSE is not needed.  Needs git, make and gcc.  -> (rc, text)."""
    say = progress or (lambda t: None)
    if _which("decb") and not force:
        return 0, f"decb already installed ({_which('decb')})"
    need = _missing_tools(["git", "make"]) + ([] if _which("gcc") or _which("cc") else ["gcc"])
    if need:
        return 1, ("building ToolShed's decb needs " + ", ".join(need) + " (" + _pkg_hint(need) + ")")
    src = os.path.join(SRC_DIR, "toolshed")
    shutil.rmtree(src, ignore_errors=True)
    os.makedirs(SRC_DIR, exist_ok=True)
    say(f"getting ToolShed {TOOLSHED_TAG}: {TOOLSHED_GIT} into {src}")
    rc, out = _stream(["git", "-c", "advice.detachedHead=false", "clone", "--depth", "1",
                       "--branch", TOOLSHED_TAG, TOOLSHED_GIT, src], say)
    if rc != 0:
        return 1, f"could not get ToolShed from {TOOLSHED_GIT}: {out}"
    unix = os.path.join(src, "build", "unix")
    say("building ToolShed's decb")
    for d in TOOLSHED_DIRS:
        rc, out = _stream(["make", "-C", os.path.join(unix, d)], say)
        if rc != 0:
            return 1, f"ToolShed: make in build/unix/{d} failed: {out}"
    made = os.path.join(unix, "decb", "decb")
    if not os.access(made, os.X_OK):
        return 1, "ToolShed built, but there is no decb"
    _install_file(made, os.path.join(LOCAL_BIN, "decb"))
    return 0, f"decb (ToolShed {TOOLSHED_TAG}) installed in {LOCAL_BIN}"


def install_aichat_tools(progress=None):
    """Everything AICHAT.DSK is built with, each only if it is missing:
    lwtools, then CMOC (which needs it), then ToolShed's decb.
    -> (rc, [what was done or found])."""
    said = []
    for step in (install_lwtools, install_cmoc, install_toolshed):
        rc, out = step(progress)
        said.append(out)
        if rc != 0:
            return rc, said
    return 0, said


# --- the firewall ------------------------------------------------------------
UFW_CONF = "/etc/ufw/ufw.conf"
UFW_RULES = "/etc/ufw/user.rules"


def firewall():
    """The firewall that is on, "ufw" or "firewalld", or "" for none found."""
    try:
        with open(UFW_CONF) as f:
            if re.search(r"^\s*ENABLED\s*=\s*yes", f.read(), re.M | re.I) and _which("ufw"):
                return "ufw"
    except OSError:
        pass
    if _which("firewall-cmd"):
        if _run(["firewall-cmd", "--state"], 5)[1].strip() == "running":
            return "firewalld"
        # over SSH polkit refuses even --state ("Authorization failed"):
        # systemd still says whether it runs
        if _run(["systemctl", "is-active", "firewalld.service"], 5)[1].strip() == "active":
            return "firewalld"
    return ""


def port_allowed(port, proto):
    """Whether the firewall lets port/proto in: True, False, or None when it
    cannot be told (no firewall counts as True)."""
    fw = firewall()
    if not fw:
        return True
    if fw == "ufw":
        try:
            rules = open(UFW_RULES).read()
        except OSError:
            return None
        for line in rules.splitlines():
            if "-j ACCEPT" not in line or "ufw-user-input" not in line:
                continue
            m = re.search(r"--dports? (\S+)", line)
            if not m:
                if "--dport" not in line and not re.search(r"\s-p\s", line):
                    return True             # everything allowed from somewhere
                continue
            pm = re.search(r"-p (\w+)", line)
            if pm and pm.group(1) != proto:
                continue
            for part in m.group(1).split(","):
                lo, _, hi = part.partition(":")
                if lo.isdigit() and int(lo) <= port <= int(hi or lo):
                    return True
        return False
    rc, out = _run(["firewall-cmd", f"--query-port={port}/{proto}"], 5)
    return True if out.strip() == "yes" else False if out.strip() == "no" else None


def local_network():
    """This computer's own network, as 192.168.1.0/24, for a firewall rule
    that lets in the local network only; "" if it cannot be told."""
    import ipaddress
    addrs = local_addresses()
    rc, out = _run(["ip", "-4", "-o", "addr", "show"], 3)
    if rc != 0 or not addrs:
        return ""
    for m in re.finditer(r"inet (\d+\.\d+\.\d+\.\d+/\d+)", out):
        iface = ipaddress.ip_interface(m.group(1))
        if str(iface.ip) == addrs[0]:
            return str(iface.network)
    return ""


def _as_root(cmds, say):
    """cmds (each an argv) run as root, asking once: pkexec's dialog in a
    desktop session, else sudo at a terminal.  -> (rc, text)."""
    script = " && ".join(" ".join(_sh_quote(a) for a in c) for c in cmds)
    by_hand = f"run it yourself in a terminal: sudo sh -c {_sh_quote(script)}"
    if _which("sudo") and os.isatty(0) and os.isatty(1):
        argv = ["sudo", "/bin/sh", "-c", script]           # at a terminal: asks there
        stdin = None
    elif (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")) and _which("pkexec"):
        # only a desktop's polkit agent may ask: never pkexec's own prompt on
        # a terminal no one is looking at, which would wait for ever
        argv = ["pkexec", "--disable-internal-agent", "/bin/sh", "-c", script]
        stdin = subprocess.DEVNULL
    else:
        return 1, "no way to ask for the password here: " + by_hand
    say("asking for your password to run: " + script)
    try:
        p = subprocess.run(argv, stdin=stdin, capture_output=argv[0] == "pkexec",
                           text=True, timeout=180)
    except subprocess.TimeoutExpired:
        return 1, "no password was given within 3 minutes: " + by_hand
    except OSError as e:
        return 1, f"{e}: {by_hand}"
    if p.returncode != 0:
        why = ((p.stdout or "") + (p.stderr or "")).strip() or f"exit {p.returncode}"
        if argv[0] == "pkexec" and "authentication agent" in why.lower():
            why = "this desktop has no polkit agent to ask for the password"
        elif argv[0] == "pkexec" and p.returncode in (126, 127):
            why = "the password was not given"
        return 1, f"{why}: {by_hand}"
    return 0, ""


def _sh_quote(a):
    return a if re.fullmatch(r"[\w./:=@%+-]+", a) else "'" + a.replace("'", "'\\''") + "'"


def open_firewall(ports, what, say=None):
    """ports [(port, proto)] let in from the local network if the firewall
    keeps them out, asking for the password once.  -> (rc, text); rc 0 and
    "" when there was nothing to do."""
    say = say or (lambda t: None)
    fw = firewall()
    shut = [(p, pr) for p, pr in ports if port_allowed(p, pr) is not True]
    if not fw or not shut:
        return 0, ""
    net = local_network()
    desc = ", ".join(f"{p}/{pr}" for p, pr in shut)
    if fw == "ufw":
        cmds = [["ufw", "allow", "from", net, "to", "any", "port", str(p), "proto", pr,
                 "comment", f"CoCo Nano {what}"] if net else
                ["ufw", "allow", f"{p}/{pr}", "comment", f"CoCo Nano {what}"]
                for p, pr in shut]
    else:
        cmds = [["firewall-cmd", "--permanent", f"--add-port={p}/{pr}"] for p, pr in shut]
        cmds.append(["firewall-cmd", "--reload"])
    say(f"the firewall ({fw}) keeps {desc} out: opening it" +
        (f" to {net}" if net else ""))
    rc, out = _as_root(cmds, say)
    if rc != 0:
        return 1, (f"the firewall ({fw}) still blocks {desc}, so a FujiNet cannot reach "
                   f"the {what} ({out})")
    return 0, f"firewall ({fw}) opened for {desc}" + (f" from {net}" if net else "")


def firewall_row(ports, what):
    """A (label, text) row for a server's card when the firewall blocks it."""
    shut = [f"{p}/{pr}" for p, pr in ports if port_allowed(p, pr) is False]
    if not shut:
        return None
    return ("Firewall", f"{firewall()} blocks {', '.join(shut)}: a FujiNet cannot reach "
            f"the {what}. Update… opens it")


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
        return _which("tnfsd")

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
        fw = firewall_row(TNFS_PORTS, "TNFS server")
        if fw:
            rows.append(fw)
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

    # --- install -----------------------------------------------------------
    def install(self, folder=None, progress=None):
        """Build tnfsd from FujiNet's spectranet sources and install it in
        ~/.local/bin, make the folder it serves (folder, else the settings'),
        write the user unit tnfsd.service for it if there is none, and start
        it.  Run again, it rebuilds from the latest sources.  -> (rc, text)."""
        say = progress or (lambda t: None)
        if folder:
            self.s["tnfs_folder"] = folder
        folder = os.path.expanduser(self.s["tnfs_folder"])
        need = _missing_tools(["git", "make"]) + ([] if _which("gcc") else ["gcc"])
        if need:
            return 1, ("building tnfsd needs " + ", ".join(need) + " (on Ubuntu / "
                       "Pop!_OS: sudo apt install git make gcc)")
        src = os.path.join(SRC_DIR, "spectranet")
        say(f"getting tnfsd's sources: {SPECTRANET_GIT} into {src}")
        rc, out = _git_checkout(SPECTRANET_GIT, src, say)
        if rc != 0:
            return 1, f"could not get the sources from {SPECTRANET_GIT}: {out}"
        build = os.path.join(src, "tnfs", "tnfsd")
        os.makedirs(os.path.join(build, "bin"), exist_ok=True)
        say("building tnfsd (make OS=LINUX)")
        _stream(["make", "-C", build, "OS=LINUX", "clean"])
        rc, out = _stream(["make", "-C", build, "OS=LINUX"], say)
        made = os.path.join(build, "bin", "tnfsd")
        if rc != 0 or not os.path.isfile(made):
            return 1, f"the tnfsd build failed: {out}"
        prog = os.path.join(LOCAL_BIN, "tnfsd")
        _install_file(made, prog)
        say(f"installed {prog}")
        os.makedirs(folder, exist_ok=True)
        said = [f"tnfsd installed in {LOCAL_BIN}", f"serving {folder}"]

        if self.unit.exists():
            said.append(f"your {self.s['tnfs_unit']} is kept as it is")
            if self.unit.props().get("ActiveState") == "active":
                self.unit._ctl("restart", timeout=90)    # on the new build
        elif shutil.which("systemctl"):
            path = os.path.join(UNIT_DIR, self.s["tnfs_unit"])
            os.makedirs(UNIT_DIR, exist_ok=True)
            with open(path, "w") as f:
                f.write("[Unit]\n"
                        "Description=TNFS server for FujiNet (CoCo Nano)\n"
                        "After=network-online.target\n\n"
                        "[Service]\n"
                        f"ExecStart={_unit_quote(prog)} {_unit_quote(folder)}\n"
                        "Restart=on-failure\n\n"
                        "[Install]\n"
                        "WantedBy=default.target\n")
            _run(["systemctl", "--user", "daemon-reload"])
            say(f"wrote the systemd user unit {path}")
            said.append(f"systemd user unit {self.s['tnfs_unit']}")
        if self.child.pid():
            self.child.stop()                         # the old one, run here
        st = self.status()
        if st.state != "running":
            rc, out = self.start()
            if rc != 0:
                return 1, ", ".join(said) + f"; but it did not start: {out}"
            said.append("started")
        if self.unit.exists() and self.unit.props().get("UnitFileState") != "enabled":
            if self.unit.enable(True)[0] == 0:
                said.append("starts when you log in")
        rc, out = open_firewall(TNFS_PORTS, "TNFS server", say)
        if out:
            said.append(out)
        if rc != 0:
            return 1, ", ".join(said)
        return 0, ", ".join(said)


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
            (p for p in (os.path.join(OLLAMA_HOME, "bin", "ollama"),)
             if os.access(p, os.X_OK)), "")

    def python(self):
        """The bridge's Python: cocoai's own .venv if install() made one."""
        p = os.path.join(os.path.expanduser(self.s["cocoai_dir"]), ".venv", "bin", "python")
        return p if os.access(p, os.X_OK) else "python3"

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
        tools = _missing_tools(["lwasm", "lwlink", "cmoc", "decb"])
        if tools:
            extra.append(("AICHAT.DSK", "needs " + ", ".join(tools) +
                          ": Build AICHAT.DSK or Update… builds them into ~/.local"))
        fw = firewall_row(self.ports(), "CoCoAI server")
        if fw:
            extra.append(fw)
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
            if (unit is None or (rc != 0 and not unit.user)) and self.ollama():
                # no unit, or a system one this user may not start: run it here
                env_argv = ["env", "OLLAMA_HOST=" + self.url.split("//", 1)[-1],
                            self.ollama(), "serve"]
                rc, out = self.ollama_child.start(env_argv, "ollama.log")
            elif unit is None:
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
            [self.python(), self.bridge(), "--port", str(self.port),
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
        if _missing_tools(["lwasm", "lwlink", "cmoc", "decb"]):
            if progress:
                progress("AICHAT.DSK needs lwtools, CMOC and decb: building the "
                         "missing ones into ~/.local first (a few minutes, once)")
            rc, said = install_aichat_tools(progress)
            if rc != 0:
                return 1, said[-1], []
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

    # --- install: the whole local AI ----------------------------------------
    @staticmethod
    def is_cocoai(folder):
        return os.path.isfile(os.path.join(os.path.expanduser(folder), "bridge",
                                           "aichat_bridge.py"))

    @classmethod
    def bundled(cls):
        """The cocoai project that came with CoCo Linux, or ""."""
        return next((d for d in COCOAI_BUNDLED if cls.is_cocoai(d)), "")

    def fetch(self, say):
        """The cocoai project from its repository.  -> (rc, folder or why not)"""
        if _missing_tools(["git"]):
            return 1, "getting cocoai needs git (" + _pkg_hint(["git"]) + ")"
        src = os.path.join(SRC_DIR, "cocoai")
        shutil.rmtree(src, ignore_errors=True)
        os.makedirs(SRC_DIR, exist_ok=True)
        say(f"getting cocoai: {COCOAI_GIT} into {src}")
        rc, out = _stream(["git", "clone", "--depth", "1", COCOAI_GIT, src], say)
        return (0, src) if rc == 0 else (1, f"could not get cocoai from {COCOAI_GIT}: {out}")

    def install(self, src=None, model=None, progress=None):
        """The CoCoAI server, everything it needs, on this computer: the
        cocoai project copied from src (a folder of it; None keeps the one
        installed, or if there is none gets it from GitHub), the bridge's Python packages in cocoai/.venv if it lists
        any, Ollama from ollama.com if there is none, the model pulled, and
        the server started.  -> (rc, text)."""
        say = progress or (lambda t: None)
        said = []
        if not src and not self.bridge():
            src = self.bundled()
            if not src:
                rc, src = self.fetch(say)
                if rc != 0:
                    return rc, src
        if src:
            rc, out = self.copy_cocoai(src, say)
            if rc != 0:
                return rc, out
            said.append(out)
        rc, out = self.bridge_packages(say)
        if rc != 0:
            return rc, out
        if out:
            said.append(out)
        if not self.ollama():
            rc, out = self.download_ollama(say)
            if rc != 0:
                return rc, out
            said.append(out)
        if model:
            self.s["ai_model"] = model
        model = self.s["ai_model"]
        have = self.models() if self.ollama_up() else []
        if model not in have and model + ":latest" not in have:
            say(f"downloading the model {model} (it can take a while)")
            seen = {"pct": -10}

            def pulled(line):
                m = re.search(r"(\d+)%", line)
                if m:
                    pct = int(m.group(1))
                    if pct < seen["pct"] + 10 and pct != 100:
                        return
                    seen["pct"] = pct
                say(f"{model}: {line}")
            rc, out = self.pull(model, pulled)
            if rc != 0:
                return rc, f"the model {model}: {out}"
            said.append(f"model {model} downloaded")
        else:
            said.append(f"model {model} already there")
        tools_rc, tools = install_aichat_tools(say)     # for building AICHAT.DSK
        said.extend(t for t in tools if "already installed" not in t)
        if self.child.pid():                    # on the new copy and model
            self.child.stop()
        rc, out = self.start()
        if rc != 0:
            return rc, ", ".join(said) + f"; but it did not start: {out}"
        said.append("started")
        rc, out = open_firewall(self.ports(), "CoCoAI server", say)
        if out:
            said.append(out)
        if rc != 0:
            return 1, ", ".join(said)
        if tools_rc != 0:
            return 1, ", ".join(said) + "; AICHAT.DSK cannot be built until that is fixed"
        return 0, ", ".join(said)

    def ports(self):
        return [(int(self.s["ai_port"]), "tcp")]

    def copy_cocoai(self, src, say):
        """src, a cocoai project, copied to cocoai_dir; one already there is
        moved aside to cocoai_dir.old-DATE, never deleted."""
        src = os.path.abspath(os.path.expanduser(src))
        if not self.is_cocoai(src):
            return 1, f"{src} is not the cocoai project: it has no bridge/aichat_bridge.py"
        dst = os.path.abspath(os.path.expanduser(self.s["cocoai_dir"]))
        rs, rd = os.path.realpath(src), os.path.realpath(dst)
        if rs == rd:
            return 0, f"cocoai is already in {dst}"
        if rd.startswith(rs + os.sep) or rs.startswith(rd + os.sep):
            return 1, f"{src} and {dst} are inside one another: choose another folder"
        stage = dst + ".partial"
        shutil.rmtree(stage, ignore_errors=True)
        say(f"copying cocoai from {src} to {dst}")
        shutil.copytree(src, stage, symlinks=True,
                        ignore=shutil.ignore_patterns("__pycache__", ".venv", "*.partial"))
        if self.child.pid():
            self.child.stop()
        if os.path.lexists(dst):
            old = f"{dst}.old-{time.strftime('%Y%m%d-%H%M%S')}"
            os.replace(dst, old)
            say(f"the cocoai that was there is kept as {old}")
        os.replace(stage, dst)
        return 0, f"cocoai copied to {dst}"

    def bridge_packages(self, say):
        """cocoai's requirements.txt (its own or the bridge's), if it has
        one, installed into cocoai/.venv.  -> (rc, text or "")."""
        top = os.path.expanduser(self.s["cocoai_dir"])
        reqs = next((r for r in (os.path.join(top, "requirements.txt"),
                                 os.path.join(top, "bridge", "requirements.txt"))
                     if os.path.isfile(r)), None)
        if not reqs:
            return 0, ""
        venv = os.path.join(top, ".venv")
        if not os.access(os.path.join(venv, "bin", "python"), os.X_OK):
            say(f"making the bridge's Python environment, {venv}")
            rc, out = _stream(["python3", "-m", "venv", venv], say)
            if rc != 0:
                return 1, f"python3 -m venv failed ({out}): on Ubuntu, sudo apt install python3-venv"
        say(f"installing the bridge's Python packages ({os.path.relpath(reqs, top)})")
        rc, out = _stream([os.path.join(venv, "bin", "python"), "-m", "pip", "install",
                           "--disable-pip-version-check", "-r", reqs], say)
        if rc != 0:
            return 1, f"pip could not install the bridge's packages: {out}"
        return 0, "the bridge's Python packages installed"

    def download_ollama(self, say):
        """Ollama for Linux from ollama.com, unpacked into ~/.local/ollama
        (its bin/ollama and the libraries beside it).  -> (rc, text)."""
        arch = {"x86_64": "amd64", "amd64": "amd64", "aarch64": "arm64",
                "arm64": "arm64"}.get(os.uname().machine)
        if not arch:
            return 1, f"Ollama has no Linux build for {os.uname().machine}"
        stage = OLLAMA_HOME + ".partial"
        tried = []
        for ext, flag in ((".tar.zst", "--zstd"), (".tgz", "-z")):
            if flag == "--zstd" and not shutil.which("zstd"):
                continue
            url = f"{OLLAMA_FILES}/ollama-linux-{arch}{ext}"
            try:
                r = urllib.request.urlopen(url, timeout=30)
            except OSError as e:
                tried.append(f"{url}: {e}")
                continue
            shutil.rmtree(stage, ignore_errors=True)
            os.makedirs(stage)
            say(f"downloading Ollama, {url}")
            total = int(r.headers.get("Content-Length") or 0)
            err = tempfile.TemporaryFile()
            tar = subprocess.Popen(["tar", flag, "-xf", "-", "-C", stage],
                                   stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=err)
            got, step, broke = 0, 10, ""
            try:
                with r:
                    while True:
                        chunk = r.read(1 << 20)
                        if not chunk:
                            break
                        tar.stdin.write(chunk)
                        got += len(chunk)
                        if total and got * 100 // total >= step:
                            say(f"Ollama: {got * 100 // total}% of {total // (1 << 20)} MB")
                            step += 10
            except OSError as e:
                broke = str(e)
            try:
                tar.stdin.close()
            except OSError:
                pass
            rc = tar.wait()
            err.seek(0)
            said = err.read().decode(errors="replace").strip()   # tar's or zstd's reason,
            why = "; ".join(x for x in (said, broke) if x)        # before our broken pipe
            err.close()
            if rc != 0 or broke or (total and got < total):
                shutil.rmtree(stage, ignore_errors=True)
                return 1, f"the Ollama download failed: {why or 'it was cut short'}"
            break
        else:
            why = "; ".join(tried)
            if not shutil.which("zstd"):      # ollama.com has only the .tar.zst now
                why = ("its download needs zstd to unpack (" + _pkg_hint(["zstd"]) +
                       ", then try again)" + (f"; {why}" if why else ""))
            return 1, "could not download Ollama: " + why
        if not os.access(os.path.join(stage, "bin", "ollama"), os.X_OK):
            shutil.rmtree(stage, ignore_errors=True)
            return 1, "the Ollama download has no bin/ollama in it"
        if os.path.lexists(OLLAMA_HOME):
            old = f"{OLLAMA_HOME}.old-{time.strftime('%Y%m%d-%H%M%S')}"
            os.replace(OLLAMA_HOME, old)
            say(f"the {OLLAMA_HOME} that was there is kept as {old}")
        os.replace(stage, OLLAMA_HOME)
        return 0, f"Ollama installed in {OLLAMA_HOME}"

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


def main(argv=None):
    """coco install tnfs [--serve DIR] | cocoai [FOLDER] [--model M] | cmoc |
    lwtools | toolshed | aichat-tools | firewall:
    install() from a terminal, the settings read from and saved to the
    program's own, as the window's Install… does."""
    import argparse
    import sys
    import sdcore
    ap = argparse.ArgumentParser(prog="coco install",
                                 description="Install a server the Servers tab runs.")
    sub = ap.add_subparsers(dest="what", required=True)
    t = sub.add_parser("tnfs", help="build tnfsd from FujiNet's sources and set it up")
    t.add_argument("--serve", metavar="DIR", help="the folder it serves (remembered; ~/FUJISD)")
    c = sub.add_parser("cocoai", help="the CoCoAI server: cocoai, Ollama and a model")
    c.add_argument("folder", nargs="?",
                   help="the cocoai project's folder, copied to ~/cocoai "
                        "(left out: keep the one installed, else get it "
                        "from GitHub)")
    c.add_argument("--model", help="the model to download and run (remembered)")
    m = sub.add_parser("cmoc", help=f"CMOC {CMOC_VERSION}, the 6809 C compiler, into ~/.local")
    m.add_argument("--force", action="store_true", help="build it again even if there is a cmoc")
    lw = sub.add_parser("lwtools", help=f"lwtools {LWTOOLS_VERSION} (lwasm, lwlink), into ~/.local")
    lw.add_argument("--force", action="store_true", help="build it again even if it is there")
    ts = sub.add_parser("toolshed", help=f"ToolShed's decb ({TOOLSHED_TAG}), into ~/.local/bin")
    ts.add_argument("--force", action="store_true", help="build it again even if it is there")
    sub.add_parser("aichat-tools", help="lwtools, CMOC and decb: what AICHAT.DSK is built with")
    sub.add_parser("firewall", help="let a FujiNet on this network reach the TNFS and CoCoAI servers")
    a = ap.parse_args(argv)
    conf = sdcore.load_config()
    s = settings(conf)
    mine = conf.setdefault("servers", {})

    def say(line):
        print("  " + line, flush=True)
    one = {"cmoc": install_cmoc, "lwtools": install_lwtools, "toolshed": install_toolshed}
    if a.what in one:
        rc, out = one[a.what](say, a.force)
        print(out, file=sys.stdout if rc == 0 else sys.stderr)
        return 0 if rc == 0 else 1
    if a.what == "aichat-tools":
        rc, said = install_aichat_tools(say)
        print("\n".join(said), file=sys.stdout if rc == 0 else sys.stderr)
        return 0 if rc == 0 else 1
    if a.what == "firewall":
        rc, out = open_firewall(TNFS_PORTS + CoCoAIServer(s).ports(), "TNFS and CoCoAI servers", say)
        print(out or (f"the firewall ({firewall()}) already lets them in" if firewall()
                      else "no firewall is on: nothing to open"),
              file=sys.stdout if rc == 0 else sys.stderr)
        return 0 if rc == 0 else 1
    if a.what == "tnfs":
        folder = os.path.abspath(os.path.expanduser(a.serve)) if a.serve else None
        server = TNFSServer(s)
        rc, out = server.install(folder, say)
        # installed and running, if only the firewall was not opened: remembered
        done = rc == 0 or server.status().state == "running"
        if done and folder:
            mine["tnfs_folder"] = folder
    else:
        server = CoCoAIServer(s)
        rc, out = server.install(a.folder, a.model, say)
        have = server.models() if rc != 0 else []
        done = rc == 0 or (server.status().state == "running" and
                           (s["ai_model"] in have or s["ai_model"] + ":latest" in have))
        if done:
            if a.model:
                mine["ai_model"] = a.model
            if a.folder:
                mine["cocoai_src"] = os.path.abspath(os.path.expanduser(a.folder))
    if done:
        sdcore.save_config(conf)
    print(out, file=sys.stdout if rc == 0 else sys.stderr)
    return 0 if rc == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
