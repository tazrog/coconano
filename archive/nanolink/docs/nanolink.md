# NanoLink: DriveWire over WiFi, with the board's ESP32

NanoLink turns the REV 7 board's ESP32-DevKitC into a plain wireless link
between the CoCo Nano and a **DriveWire server on your PC**. The CoCo sees a
Becker port, the same one XRoar, VCC and the CoCo3FPGA give DriveWire, so
HDB-DOS's and NitrOS-9's Becker drivers work as they are. The PC runs
pyDriveWire, and your disks stay in your DISKS folder on the PC.

It is an alternative to [FujiNet](fujinet.md), on the same DevKitC and the
same two pins, and **instead of it**: while the DevKitC runs the NanoLink
bridge it is not a FujiNet. No TNFS, no CONFIG, no FujiNet network device,
clock or printer. You can go back at any time (below).

Nothing on the board changes. NanoLink uses only what REV 7 already wires:
FPGA pins 71 and 72 to the DevKitC's IO33 and IO21, and its power. No
jumper, resistor or wire is added, and JP1, IO15 and IO14 are not used.

```
  CoCo Nano (NanoLink edition)          ESP32-DevKitC (NanoLink bridge)         PC
  Becker port $FF41/$FF42                                                     
  UART 1,000,000 baud ── pin 71 ─────►  IO33  ┐
                      ◄─ pin 72 ──────  IO21  ┴─ WiFi, TCP ──────────────►  pyDriveWire
                                                 (or its USB port, 921,600)   --hdbdos
                                                                              DISKS/*.dsk
```

> **Status (12 December 2026).** Working on the board with the CoCo 2:
> the NanoLink edition, the bridge on the DevKitC over WiFi, and pyDriveWire
> from the SD card program's **DriveWire** tab. HDB-DOS 1.4's Becker build
> lists a disk and runs CHOMP from it. The CoCo 3 NanoLink edition builds and
> meets timing, and the Becker port passes its test bench
> (`coco2/sim/rtl/tb_becker.v`), but the CoCo 3 has not been run on the board
> yet, nor NitrOS-9 or the USB transport.

## What each part does

| Part | What it is | Where |
|---|---|---|
| The firmware | The **NanoLink edition** of each machine: a Becker port at `$FF41`-`$FF42` on a UART on pins 71/72. The bit-banger and the virtual printer are as on the standard firmware | `make nanolink` in `coco2/` or `coco3/` |
| The bridge | Firmware for the DevKitC in FujiNet's place: the UART to WiFi (TCP), or to its USB port | [`esp32/nanolink`](../esp32/nanolink) |
| The server | DriveWire on the PC: pyDriveWire, serving disk images from DISKS | the SD card program's **DriveWire** tab, or [`esp32/nanolink/pc/nanolink-server.sh`](../esp32/nanolink/pc/nanolink-server.sh) |
| The DOS | A Becker DriveWire DOS in CARTS: **HDB-DOS 1.4 BECKER COCO 2** for the CoCo 2, **FujiDOS's Becker build** for the CoCo 3. Not in this repository: Tandy's and Microsoft's code is in them | your CARTS folder |

NanoLink is the link: the edition's Becker port and the bridge. DriveWire is
what goes over it, the CoCo's disk protocol, and the SD card program's
**DriveWire** tab is its server. TNFS, on the program's TNFS tab, is
something else: FujiNet's file server.

### The Becker port

| Address | Read | Write |
|---|---|---|
| `$FF41` | status: bit 1 set while a byte is waiting, the other bits 0 | ignored |
| `$FF42` | the next byte (reading takes it) | a byte for the server |

The disk controller decodes only `$FF40` and `$FF48`-`$FF4B`, so the
machine's own drives work beside it.

**1,000,000 baud.** It is 27 MHz / 27, an exact divisor of the Nano's pixel
clock, so every bit is the same 27 clocks. 921,600, the other common fast
rate, would be 29.3 clocks a bit. FujiNet's own Becker builds use
1,000,000 as well. The ESP32's UART divides it exactly too (80 MHz / 80).

**The FIFOs.** A byte is 10 µs on the line, and HDB-DOS takes about 22 µs to
read one at normal speed, so a 256-byte sector piles up about 140 bytes
behind it. The receive FIFO holds 256, a whole sector, and the send FIFO 64.
Both are in the FPGA's distributed RAM: the block RAM is all used. A byte
that arrives with 256 unread is dropped, the newest first; DriveWire's
checksum then asks again. A CoCo reset empties both.

**The pins** are inverted, low for mark, as the FujiNet edition's are, so the
pull-down on pin 72 holds the line idle with no DevKitC, and the bridge
inverts its UART to match.

## Setting it up

In this order, the first time; after that, only steps 3 and 6.

1. **Load the NanoLink edition** of the machine's firmware. In the SD card
   program, **Flash Nano…** offers it as the NanoLink edition
   (`coco2nano-nanolink-firmware-<version>.zip`, `coco3nano-…`); from the
   source, `make nanolink`, then `make flash-nanolink` (or `make
   sram-nanolink` to try it until power-off), in `coco2/` or `coco3/`.
2. **Flash the bridge** to the DevKitC (below), with the board unpowered.
3. **Start the server**: the SD card program's **DriveWire** tab (below).
   **Install pyDriveWire** once, put a disk in **drive 0**, and **Start
   server**. The line under it gives this PC's address and the port, 65504.
4. **Tell the bridge** your WiFi and that address. The first time, on its
   own setup network (below); once it is on your WiFi, from the DriveWire
   tab: **Find**, then **Set the bridge's WiFi, server and transport**. Its
   page should then say **Server: connected**.
5. **Put the DOS in CARTS**: for the CoCo 2, **HDB-DOS 1.4 BECKER COCO 2**
   (HDB-DOS's DriveWire Becker build for the CoCo 1/2); for the CoCo 3,
   FujiDOS's Becker build (below). It is a cartridge image; the next
   transfer puts it in `/CARTS` as a `.CCC`.
6. **Start it.** Pick it in **CARTS**, then **hold the reset button** for a
   cold start, so that Disk BASIC finds the new DOS. Its banner names it,
   `DIR` lists drive 0, and `RUN"CHOMP"` runs a program from it. HDB-DOS's
   `DRIVE 1` is the DriveWire tab's drive 1.

### Flashing the bridge

The DevKitC is inside the case, and the case has no window for its USB.
Open the case with the board **unpowered**, as for FujiNet
([`fujinet.md`](fujinet.md#flashing-fujinet)), or lift the DevKitC out of
its headers. With PlatformIO (the same install that builds FujiNet):

```sh
cd esp32/nanolink
pio run                              # build
pio run -t upload --upload-port /dev/ttyUSB0
pio device monitor -p /dev/ttyUSB0   # its log, at 115,200: the WiFi and the server
```

If an upload will not start, hold **BOOT**, press and release **EN**, then
release BOOT.

The bridge writes its own partition table and program from 0x10000 to
0x190000. FujiNet's file system (from 0x570000) is left where it is, but the
DevKitC is not a FujiNet until FujiNet is flashed again.

### The DriveWire tab in the SD card program

The PC end, in one place (`sdcard/drivewire_page.py`, `sdcard/nanolink.py`):

- **DriveWire server.** **Install pyDriveWire** (once: the same install and
  commit as `nanolink-server.sh`), then **Start server**. pyDriveWire runs as
  a child of the program, `--hdbdos`, and stops when the program closes. The
  line under it gives this PC's address and the **Port** (65504) for the
  bridge's page, and says whether the bridge is connected, from where, since
  when, and the bytes each way.
- **Drives.** DISKS on the left, the drive slots on the right (0-3, **Add a
  drive** for more). **← Put in drive** (or a double-click), **Eject**, **New
  blank disk…** (an empty Disk BASIC disk in DISKS). While the server runs,
  each change goes to it at once through its console (`dw disk insert N
  PATH`, `dw disk eject N`), so disks swap with the CoCo running. **Save as
  default** keeps the slots (`"nanolink"` in the settings) for the next start.
- **The bridge.** **Find** looks for it: the address the server last saw it
  at, then every address of this PC's networks, then `192.168.4.1`, its own
  setup network. Its state is read from its page (network, address, server,
  bytes); **Open its page** opens it. **Set the bridge's WiFi, server and
  transport** fills in from its page, and **Save to the bridge and restart
  it** posts its `/save` form. **The WiFi password goes to the bridge only**:
  it is not kept in the program's settings, and the field empties after
  saving. Blank, the bridge keeps the one it has.

**Drive 0 first.** pyDriveWire's `--hdbdos` reaches every drive through
drive 0's slot (sector N×630 of drive 0 is drive N), so with drive 0 empty,
`DRIVE 1`-`DRIVE 3` are not ready either. The tab warns in red.

**A bridge that restarts.** When the Nano is switched off and on, EN is
pressed, or its WiFi drops, the bridge opens a new TCP connection, and the old
one is never closed. pyDriveWire listening on its own goes on reading the dead
connection and leaves the new one unread, until it is restarted. The tab puts
a relay in front of it: the bridge connects to the relay on 65504, and
pyDriveWire listens on a private port of its own on this PC. Each new bridge
connection replaces the one before: the relay closes the old one and its
pyDriveWire connection, which pyDriveWire sees end, so it starts afresh and
takes the new one. Nothing to restart, and pyDriveWire is not changed.
`sdcard/tests/test_nanolink.py` checks it, with the real pyDriveWire too
when it is installed: sectors read through the relay before and after a
"reboot", and a disk swapped while it runs.

Only one server can have the port: stop a `nanolink-server.sh` before
**Start server**, or the tab says the port is in use. The tab serves the WiFi
transport; for the USB transport, use `nanolink-server.sh --usb` (below).

### The server from a terminal: pyDriveWire

```sh
esp32/nanolink/pc/nanolink-server.sh install           # once: fetches pyDriveWire
esp32/nanolink/pc/nanolink-server.sh list              # the disks in DISKS
esp32/nanolink/pc/nanolink-server.sh GAMES.DSK Games/C/chomp.dsk
```

The disks are names in `~/CoCo Nano profiles/DISKS` (`--profiles` or
`$COCONANO_PROFILES` for another folder), in any case, or paths. The first
is drive 0, the next drive 1, and so on. It prints the PC's address for the
bridge's page, and then stays at pyDriveWire's prompt, where
`dw disk insert 1 /path/to.dsk`, `dw disk show` and `dw disk eject 1` change
the drives while it runs.

What the script does, so that you can do it by hand (or on Windows or a Mac):

- pyDriveWire's `master` branch is Python 2. Its `develop` branch runs on
  Python 3, and the script installs that, at the commit NanoLink was tested
  with, into `~/.local/share/coconano/nanolink`, with its own Python venv
  holding `pyserial` and, for Python 3.13 and later, `legacy-cgi`.
- It runs `pyDriveWire.py --hdbdos --accept --port 65504 DISK0 DISK1 …`.
  `--accept --port` listens for the bridge on TCP; `--hdbdos` is needed
  because HDB-DOS asks for drive N as drive 0, sectors N×630 on, and
  `--hdbdos` sends those to the Nth disk. Without it, drive 1 writes into
  drive 0's file, past its end.
- `--usb /dev/ttyUSB0` runs it on the bridge's USB transport instead
  (`--port /dev/ttyUSB0 --speed 921600`); `--ui-port 6800` adds pyDriveWire's
  own web page.

Writes go straight into the disk files in DISKS. Keep copies of disks you
care about.

pyDriveWire listens on every network interface, and anything that reaches
the port can read and write the disks. Keep it to a home network, or
firewall port 65504 to the bridge's address.

DriveWire 4 (the Java server) works too: give the bridge its TCP port, and
set its HDB-DOS translation on.

### The bridge's setup page

With no WiFi saved, the bridge opens a WiFi network of its own,
**NanoLink-XXXX**, password **nanolink**. Join it from a phone or the PC and
open **http://192.168.4.1**:

| Field | What to put |
|---|---|
| WiFi network, password | your WiFi |
| DriveWire server | the PC's name or address, as the DriveWire tab (or `nanolink-server.sh`) shows it |
| Port | 65504, unless you started the server on another |
| Transport | **WiFi**, or **USB** for a server on a PC plugged into the DevKitC |

**Save and restart.** It then joins your WiFi, connects to the server, and
connects again by itself whenever the server or the WiFi goes away. The same
page, with what it is doing and how many bytes have gone each way, is on its
address on your network. If it cannot join your WiFi in 30 seconds, its own
network comes up beside, so a wrong password can be put right. Holding
**BOOT** while it starts opens it too (the case has to be open for that).

**USB transport.** The DevKitC's USB serial port carries DriveWire at
921,600 baud, for pyDriveWire on the PC it is plugged into
(`nanolink-server.sh --usb /dev/ttyUSB0`). It needs the case open for the
cable. The bridge's log is off in this mode, since it would land in
DriveWire. Put it back to WiFi from the setup page.

## The CoCo software

- **HDB-DOS**, its Becker DriveWire build, from the HDB-DOS release of the
  Toolshed project: take the DriveWire Becker builds, not the serial
  (bit-banger) or floppy ones. **HDB-DOS 1.4 BECKER COCO 2** is the CoCo 2's,
  run on the board. Put it in CARTS and cold-start; its banner names it.
- **NitrOS-9** has Becker builds: boot disks whose DriveWire driver
  (`dwio`) polls `$FF41`/`$FF42`. Boot one from HDB-DOS with `DOS`, from a
  disk on the server. The Becker port is the CoCo 3's NitrOS-9's fastest way
  to DriveWire, as on the CoCo3FPGA.
- **FujiDOS**'s Becker build is the **CoCo 3**'s DOS here (`fujidos.rom`;
  built `-DLevel=1 -DBECKER` for the CoCo 2). It speaks DriveWire to any
  server, pyDriveWire included, but its FujiNet commands need a FujiNet.

## Going back to FujiNet

1. Flash FujiNet to the DevKitC again, with both uploads
   (`./build.sh -cbuf`, [`fujinet.md`](fujinet.md#flashing-fujinet)). If
   FujiNet asks for your WiFi again, give it.
2. Load the FujiNet edition of the machine's firmware (`make flash-fujinet`),
   or the standard one.
3. Put FujiDOS's serial ROM back in CARTS.

The editions have to match what is on the DevKitC. The FujiNet edition with
the bridge, or the NanoLink edition with FujiNet, damages nothing, but the
two ends run at different speeds and nothing useful gets through: the bridge
would pass line noise to the server. Stop the server until they match.

## FujiNet over NanoLink

The NanoLink edition's Becker port also takes **FujiNet** itself: FujiNet's
firmware patched for it ([`esp32/fujinet-nanolink`](../esp32/fujinet-nanolink))
on the DevKitC, in the bridge's place, and FujiDOS's Becker build for the
CoCo 2 (`FUJIDOSB2.CCC`, from `apps/fujidos/build.sh`) in CARTS. The Nano
stays on the NanoLink edition, so switching between the bridge and FujiNet is
the DevKitC's firmware and the DOS in CARTS, nothing else. It is about 2.4 to
5 times as fast as FujiNet on the bit-banger, in the emulator. See
[`fujinet.md`](fujinet.md#fujinet-over-nanolink).

HDB-DOS's Becker build sets a CoCo 2 to normal speed at every disk command
(it writes `$FFD6`, as HDB-DOS always has), so a program's double speed does
not survive its first disk access. FujiDOS's Becker build here keeps it.

## In the emulator

```sh
cd coco2/emu
./build_pydrivewire.sh                         # once
build/pydw-venv/bin/python build/pydrivewire/pyDriveWire.py \
    --accept --port 65504 --hdbdos DISK0.DSK DISK1.DSK &
build/coconano-emu --coco2 --nanolink          # or --nanolink=HOST:PORT
```

`--nanolink` gives the emulated CoCo 2 the NanoLink edition's Becker port,
straight onto TCP: the same 256-byte receive FIFO and 1,000,000-baud pacing
as the board, so a CoCo too slow for the line shows here as it would there
(`COCONANO_NANOLINK_TRACE=1` prints every byte, and any lost). The CoCo 3
in the emulator has no Becker port yet. `test_nanolink.py` runs the checks
above:

```sh
COCO_ROMS=... NANOLINK_ROM=<a Becker DriveWire ROM> CHOMP_DSK=chomp.dsk \
    python3 test_nanolink.py
```

## When it does not work

Look at the **bridge's page** first (its address on your WiFi; the DriveWire
tab's **Find** and **Open its page** get there). It says whether it has the
server and counts the bytes each way, and those two numbers say which end is
wrong:

| What you see | What it means, and what to do |
|---|---|
| The page does not open | The bridge is not on your WiFi. Look for its own network, **NanoLink-XXXX**, and set the WiFi again there (a wrong password brings it up after 30 seconds) |
| **Server: not connected** or **connecting** | It cannot reach the server: is the DriveWire tab's server running, on the address and port the page shows? A firewall on the PC must let TCP 65504 in. The tab's line says **Waiting for the bridge** from its side |
| **Server: connected**, and **0 to the server** after a `DIR` | Nothing comes from the Nano. The firmware is not the NanoLink edition (the FujiNet or standard one has no Becker port), or the DOS is not a Becker build, or the DevKitC is not seated in its headers (on a hand-wired board, a loose wire on pin 71 or 72: one wire off gives 0 bytes one way) |
| Bytes **to** the server but **0 from it** | The server answers nothing: no disk in drive 0 (with `--hdbdos` every drive goes through drive 0's slot, so the others fail too: the tab shows it in red), or the bytes are garbled: the DevKitC runs FujiNet's firmware, or the edition is the FujiNet one. Both ends must be NanoLink |
| Both counts climb, but `DIR` gives an I/O error | The DOS asks for a drive that is empty, or the disk is not a Disk BASIC disk. The DriveWire tab shows each drive |
| It worked, then stopped after the Nano was switched off and on | The bridge connected again; the DriveWire tab takes the new connection by itself. With `nanolink-server.sh` instead, restart the server: pyDriveWire on its own keeps waiting on the old connection |

**The USB transport as a wire test.** To tell the wiring from the WiFi, set
the bridge to **USB** on its page, plug the DevKitC's USB into the PC (case
open), and run `esp32/nanolink/pc/nanolink-server.sh --usb /dev/ttyUSB0
DISK.DSK`. If `DIR` works that way, the Nano, the edition, the DevKitC and
its pins are right, and the trouble is the WiFi or the server's address. Set
it back to WiFi from its page afterwards: on USB it still joins your WiFi, and
its page stays there.

The bridge's log (`pio device monitor -p /dev/ttyUSB0`, 115,200, WiFi
transport only) says when it joins the WiFi and connects to the server.

## Still to be tried on the board

- The CoCo 3 NanoLink edition, with FujiDOS's Becker build.
- `SAVE` and double speed on the board; how long a sector takes over WiFi.
- NitrOS-9 from a Becker boot disk.
- The USB transport at 921,600.
