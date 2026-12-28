#!/usr/bin/env python3
"""aichat_bridge.py - LAN bridge between AICHAT (CoCo + FujiNet) and Ollama.

The CoCo talks plain HTTP to this bridge; the bridge talks to a local Ollama.
Free, no key, no rate limits: the model runs on this PC.

FujiNet's ESP32 HTTP client gives up on a request after about 15 s, and a CPU
model can take longer than that to write an answer. So no request here waits
for a whole answer:

  POST /ask              body: {"messages":[{"role":..,"content":..},..]}
                         -> plain-text job id, at once; generation starts
  GET  /r/<id>/<offset>  -> the answer's UTF-8 bytes from <offset> on that
                         exist so far, waiting up to POLL_WAIT s for new
                         ones. A final 0x04 (EOT) byte means "finished".
  GET  /                 -> "AICHAT bridge OK ..." (health check)

The CoCo polls /r until it sees EOT, showing text as it arrives. Nothing
times out on the CoCo side: it can wait as long as the model needs.

Standard library only.  Run:   python3 aichat_bridge.py
Options: --port 8642 --model llama3.1:8b --ollama http://127.0.0.1:11434
         --facts coco_facts.txt  (fact sheet added to every chat; edit freely)
"""

import argparse
import itertools
import json
import os
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

EOT = b"\x04"
POLL_WAIT = 5.0          # seconds a poll may wait for new text (< FujiNet's 15 s)
GATHER_WAIT = 1.0        # once text appears, wait this long for more ...
GATHER_BYTES = 48        # ... or until this many new bytes
JOB_TTL = 600            # forget finished jobs after 10 minutes
MAX_BODY = 64 * 1024

SYSTEM_PROMPT = (
    "You are a friendly assistant chatting through a FujiNet on a 1980s Tandy "
    "Color Computer 2 with a 42-column screen. Reply in plain text only: no "
    "markdown, tables, code fences or emoji. Keep answers short unless the "
    "user asks for detail."
)

args = None
jobs = {}
jobs_lock = threading.Lock()
job_ids = itertools.count(1)


class Job:
    def __init__(self):
        self.buf = bytearray()
        self.done = False
        self.created = time.time()
        self.cond = threading.Condition()

    def add(self, data: bytes, done=False):
        with self.cond:
            self.buf += data
            if done:
                self.done = True
            self.cond.notify_all()


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


def system_prompt():
    """Our prompt plus the CoCo fact sheet (re-read each time, so edits to
    coco_facts.txt take effect without restarting the bridge)."""
    try:
        with open(args.facts, encoding="utf-8") as f:
            facts = f.read().strip()
    except OSError:
        facts = ""
    return SYSTEM_PROMPT + ("\n\n" + facts if facts else "")


def clean_messages(raw):
    """Keep only user/assistant text turns; put our system prompt first."""
    out = [{"role": "system", "content": system_prompt()}]
    for m in raw if isinstance(raw, list) else []:
        if not isinstance(m, dict):
            continue
        role, content = m.get("role"), m.get("content")
        if role in ("user", "assistant") and isinstance(content, str):
            out.append({"role": role, "content": content})
    return out


def generate(job: Job, messages):
    """Stream the answer from Ollama into the job's buffer."""
    req = urllib.request.Request(
        args.ollama.rstrip("/") + "/api/chat",
        data=json.dumps({
            "model": args.model,
            "messages": messages,
            "stream": True,
            "keep_alive": "30m",
            "options": {"num_predict": args.max_tokens},
        }).encode(),
        headers={"Content-Type": "application/json"},
    )
    t0 = time.time()
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            for line in resp:
                if not line.strip():
                    continue
                chunk = json.loads(line)
                if "error" in chunk:
                    raise RuntimeError(chunk["error"])
                text = chunk.get("message", {}).get("content", "")
                if text:
                    job.add(text.encode("utf-8"))
                if chunk.get("done"):
                    break
        log(f"answered {len(job.buf)} bytes in {time.time() - t0:.1f} s")
        job.add(b"", done=True)
    except urllib.error.HTTPError as e:     # it answered: a model it has not got, ...
        try:
            why = json.loads(e.read()).get("error") or str(e)
        except (ValueError, AttributeError, OSError):
            why = str(e)
        if e.code == 404:
            why = f"model {args.model} is not downloaded"
        log(f"Ollama error: {why}")
        job.add(f"\n[Bridge: Ollama error: {why}]".encode("utf-8", "replace"),
                done=True)
    except (urllib.error.URLError, OSError) as e:
        log(f"Ollama unreachable: {e}")
        job.add(b"\n[Bridge: cannot reach Ollama at " + args.ollama.encode()
                + b". Is it running?]", done=True)
    except Exception as e:  # bad model name, out of memory, ...
        log(f"Ollama error: {e}")
        job.add(f"\n[Bridge: Ollama error: {e}]".encode("utf-8", "replace"),
                done=True)


def expire_jobs():
    now = time.time()
    with jobs_lock:
        for jid in [j for j, job in jobs.items() if now - job.created > JOB_TTL]:
            del jobs[jid]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "AICHAT-bridge/1.0"

    def log_message(self, fmt, *a):
        pass  # quiet; we log what matters ourselves

    def reply(self, code, body: bytes):
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def do_POST(self):
        if self.path.rstrip("/") != "/ask":
            return self.reply(404, b"not found")
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0 or n > MAX_BODY:
            return self.reply(400, b"bad length")
        try:
            body = json.loads(self.rfile.read(n).decode("utf-8", "replace"))
        except ValueError:
            return self.reply(400, b"bad json")
        messages = clean_messages(body.get("messages"))
        if len(messages) < 2:
            return self.reply(400, b"no question")
        expire_jobs()
        job = Job()
        with jobs_lock:
            jid = next(job_ids)
            jobs[jid] = job
        question = messages[-1]["content"]
        log(f"job {jid} from {self.client_address[0]}: {question[:60]!r}"
            f" ({len(messages) - 2} earlier turns)")
        threading.Thread(target=generate, args=(job, messages), daemon=True).start()
        self.reply(200, str(jid).encode())

    def do_GET(self):
        parts = self.path.strip("/").split("/")
        if parts == [""]:
            return self.reply(200, f"AICHAT bridge OK, model {args.model}\n".encode())
        if len(parts) != 3 or parts[0] != "r":
            return self.reply(404, b"not found")
        try:
            jid, offset = int(parts[1]), int(parts[2])
        except ValueError:
            return self.reply(400, b"bad request")
        with jobs_lock:
            job = jobs.get(jid)
        if job is None:
            return self.reply(404, b"no such job")
        deadline = time.time() + POLL_WAIT
        with job.cond:
            # wait for the first new text ...
            while len(job.buf) <= offset and not job.done:
                left = deadline - time.time()
                if left <= 0:
                    break
                job.cond.wait(left)
            # ... then gather a little more, so the CoCo makes fewer polls
            gather = min(deadline, time.time() + GATHER_WAIT)
            while (len(job.buf) - offset < GATHER_BYTES and not job.done
                   and len(job.buf) > offset):
                left = gather - time.time()
                if left <= 0:
                    break
                job.cond.wait(left)
            data = bytes(job.buf[offset:])
            if job.done:
                data += EOT
        self.reply(200, data)


def main():
    global args
    p = argparse.ArgumentParser(description="AICHAT <-> Ollama bridge")
    p.add_argument("--port", type=int, default=8642)
    p.add_argument("--host", default="0.0.0.0", help="address to listen on")
    p.add_argument("--model", default="llama3.1:8b")
    p.add_argument("--ollama", default="http://127.0.0.1:11434")
    p.add_argument("--max-tokens", type=int, default=600,
                   help="longest answer, in tokens")
    p.add_argument("--facts", default=os.path.join(os.path.dirname(
                       os.path.abspath(__file__)), "coco_facts.txt"),
                   help="fact sheet added to the system prompt ('' for none)")
    args = p.parse_args()

    try:
        with urllib.request.urlopen(args.ollama.rstrip("/") + "/api/tags", timeout=5) as r:
            names = [m["name"] for m in json.load(r).get("models", [])]
        if args.model not in names and args.model + ":latest" not in names:
            log(f"warning: model {args.model} not pulled yet "
                f"(run: ollama pull {args.model}); have: {', '.join(names) or 'none'}")
    except (urllib.error.URLError, OSError) as e:
        log(f"warning: Ollama not reachable at {args.ollama} ({e}); start it with: ollama serve")

    srv = ThreadingHTTPServer((args.host, args.port), Handler)
    srv.daemon_threads = True
    log(f"AICHAT bridge on port {args.port}, model {args.model}, Ollama {args.ollama}")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
