# AICHAT: FujiNet AI chat for the CoCo 2

A CMOC program for a Tandy Color Computer 2 with FujiNet. You type a question and
the AI's answer streams onto a 42×24 **hi-res text** screen (hirestxt on PMODE 4,
with true lowercase). It also remembers the last few exchanges, so follow-up
questions work.

```
 FujiNet AI Chat - CoCo 2         FREE
YOU what cpu does the coco 2 use?
AI  The Motorola 6809E.
YOU how fast is it clocked?
AI  About 0.89 MHz ...
```

## The AI: your own PC, through a small bridge (free, no limits)

AICHAT normally talks to **`bridge/aichat_bridge.py`**, a small Python program
(standard library only) on a PC on your LAN. The bridge runs each question
through **[Ollama](https://ollama.com)** on that PC. It needs no key, has no
rate limit, and never times out: the model is yours.

```
CoCo 2 --DriveWire--> FujiNet --HTTP (LAN)--> aichat_bridge.py --> Ollama (llama3.1:8b)
```

Your ESP32 FujiNet gives up on an HTTP request after about 15 s, and a CPU model
can take longer than that to write an answer. So no single request waits for
the whole answer:

1. `POST /ask` sends the chat (JSON) and gets back a job number at once.
2. `GET /r/<job>/<offset>` returns whatever text the model has written since
   `offset`. Each poll waits at most about 5 s on the bridge. When the answer
   is complete, a final `0x04` byte marks the end.

The CoCo keeps polling and shows the text as it arrives, so any model works,
however slowly it runs. **BREAK** cancels.

### Starting the bridge (on the PC)

```bash
bridge/start.sh                       # starts Ollama if needed, then the bridge
bridge/start.sh --model llama3.2:3b   # the faster, smaller model
```

It listens on port **8642** and prints the address the CoCo should use. Leave
it running while you chat. Ollama is installed in `~/.local/ollama` (use
`~/.local/ollama/bin/ollama pull <model>` to add models). If FujiNet can't
connect, check that the PC's firewall allows TCP port 8642 from the LAN.

The model is **`llama3.1:8b`** (4.9 GB). On this PC's CPU the first question
after starting takes about 15-25 s while the model loads. After that, text
starts in about 2 s and a 200-word answer takes about 45 s. The CoCo shows it
as it arrives. Ollama unloads the model after 30 idle minutes.
`bridge/start.sh --model llama3.2:3b` is about twice as fast but less capable.

Small local models don't know CoCo trivia: without help, both models said the
CoCo 2 has a Z80 or a TMS9995 running at 1.79 MHz. So the bridge adds
**`bridge/coco_facts.txt`** to every chat. It is a short, accurate CoCo fact
sheet (CPU, video, RAM, BASIC, well-known games) plus two BASIC idioms. It is
re-read on every question, so edit it freely without restarting the bridge.
With it, llama3.1:8b answered the CPU, clock speed, games, MC6847 and simple
FOR/NEXT programs correctly. It still makes things up when it goes beyond the
sheet; for example, it claimed the CoCo 2 was faster than the CoCo 1.

### Fallback: Pollinations (no PC needed)

Build with `make BRIDGE=` to use [Pollinations](https://pollinations.ai)'
keyless text service over HTTPS instead. It is free, but it allows only about
one reply every 45 s per IP (tested 2026-12-12); asking sooner shows *"Free
anonymous limit reached"*. A paid `sk_` key (`make BRIDGE= KEY=sk_...`) removes
the wait; Pollinations does not list a free daily allowance.

## Using it

```basic
RUN"AUTOEXEC"          (or LOADM"AICHAT":EXEC)
```

With the disk in FujiNet's drive 0, FujiDOS runs `AUTOEXEC.BAS` by itself on a
cold start. From a disk on the CoCo Nano's SD card, type `DRIVE OFF` first:
with FujiDOS running, drives 0-3 are the FujiNet's until then.

| Key / command | Action |
|---|---|
| ENTER | send the question |
| LEFT ARROW | backspace |
| CLEAR or SHIFT+LEFT | erase the line |
| UP ARROW | recall the last question (to retry) |
| SHIFT+letter | capitals (typing is lowercase by default) |
| BREAK | cancel a request; at the prompt, quit |
| `/new` | forget the conversation |
| `/host ip:port` | use the bridge at another address (until you quit); `/host` alone shows it |
| `/help`, `/quit` | |

Long answers pause with `-- more --` (BREAK there skips the rest).

## Requirements

- CoCo 2 (also CoCo 1/3), 32K or 64K, Disk Extended Color BASIC
- FujiNet with WiFi set up
- A PC on the same network running `bridge/start.sh` (Ollama + the bridge)
- A DriveWire-capable disk ROM, such as **FujiDOS** or HDB-DOS DW. The FujiNet
  library talks through the ROM's `DWRead`/`DWWrite` vectors at `$D93F`/`$D941`,
  so the bit-banger or the Becker port both work, whichever the ROM drives.

Memory: the hi-res screen is at `$0E00-$25FF` (BASIC's default 4 graphics
pages). The program loads at `$2800` and ends around `$7300`.

## Building

You need `cmoc` (0.1.98 tested), `lwtools`, and Toolshed `decb` on your PATH.

```bash
make                            # bridge = this PC's LAN address, port 8642
make BRIDGE=192.168.1.50:8642   # a bridge on another machine (or bridge.txt)
make BRIDGE=                    # no bridge: Pollinations instead
make clean
```

Layout:

- `src/aichat.c`: the program
- `src/fujinet.h`: declarations for the prebuilt FujiNet library
- `lib/libfujinet-coco.a`: fujinet-lib for the CoCo (prebuilt)
- `hirestxt/`: Pierre Sarrazin's hirestxt 0.5.1 (public domain), built by `make`
- `autoexec.bas`: `LOADM"AICHAT":EXEC`
- `bridge/aichat_bridge.py`, `bridge/start.sh`: the PC side

`aichat-debug.dsk` (built with `-DDEBUG_STATUS`) prints each FujiNet status
reply as `[bw c e]` (bytes waiting, connected, error) before the answer text,
for diagnosing on real hardware.

## Notes on FujiNet behavior

- FujiNet sends the HTTP request when it gets the first **status** command and
  stays busy until the AI has answered (5-20 s). fujinet-lib's status and read
  calls re-send a "ready?" probe (`E2 00`) every DWRead timeout (about 1/4 s), so
  dozens pile up, and FujiNet then answers them all in one burst. On the
  bit-banger, which has no receive buffer, part of that burst is lost while the
  CoCo transmits, and every later reply is misaligned. On real hardware this
  showed up as a blank answer. AICHAT therefore does N1: status and read itself:
  it sends one probe, waits patiently (re-probing only every ~2 s), drains the
  line after a slow wait, then sends `E3 01 'S'|'R' lenH lenL` and the response
  request `E3 01 01 lenH lenL`. Open, headers, POST data and close still use
  fujinet-lib, because they answer quickly.
- HTTP errors arrive as FujiNet status codes: 212 = 401/402/403 (no key or limit
  reached), 214 = 4xx such as 429, 215 = 5xx, 207 = no network.

Bridge mode was tested end to end in the CoCo Nano emulator: FujiNet-PC
reached the bridge at 192.168.1.246:8642 on Ollama 0.40.22. With llama3.2:3b,
two questions streamed in, the follow-up used the context, and each answer
took 2-4 s. With llama3.1:8b, a 1,028-byte answer that took 44.5 s streamed in
over 32 polls, all HTTP 200, and paged with `-- more --`. It has not yet been tried on the real Nano.

The Pollinations mode was tested in the CoCo Nano emulator (CoCo 2, FujiDOS 1.2 over the bit-banger)
against FujiNet-PC built from the local firmware source. Tested there: anonymous
mode, multi-turn context, paging a reply of about 850 characters, the rate-limit
message, and `/quit`. Keyed mode was not tested, because no key was available.
