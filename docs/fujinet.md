# FujiNet on the CoCo Nano, with an ESP32-DevKitC

This is how to give a CoCo Nano a [FujiNet](https://fujinet.online/). An
ESP32-DevKitC runs FujiNet's own CoCo firmware, unchanged, and talks to the
machine through the CoCo's serial port, the bit-banger, the same way a FujiNet
talks to a real CoCo. The Pico keeps doing the keyboard exactly as it does now.

- **On the REV 7 board (2026-12-10)** the DevKitC plugs straight into the
  board: two 1x19 female headers in the front-left corner, its wiring, its
  power from the Nano's 5 V through D1 (**no USB cable of its own**), and the
  speed jumper JP1 are all on the PCB. Fitting it is in the Build Manual; here
  you need only the firmware (below) and the bench steps. Its micro-USB, for
  flashing and the console, is inside the case: the case has no window for it,
  so open the case, with the board unpowered.
- **On a REV 6 board** the DevKitC is wired on by hand, with no new PCB, and
  runs from its own USB supply: see *Wiring it to the board* below.

What you get: DriveWire disks from TNFS servers on the network and from the
FujiNet's own storage, FujiNet's network device, clock and printer, and WiFi,
all set up from FujiNet's CONFIG program on the CoCo.

The same disks can also go on the SD card, for the machine's own drives
without the FujiNet: the CoCo Nano program's **Sync from TNFS** (Sync tab, or
`coco tnfs --tnfs-host HOST`) copies a TNFS server's `.DSK` disks into your
DISKS folder as `DISKS/TNFS`, one way, and the next transfer puts them on the
card (see [`sdcard/README.md`](../sdcard/README.md#disks-from-a-tnfs-server)).

> **Status.** The REV 7 board is built, tested and working with FujiNet Fast
> (2026-12-26). The FujiNet edition was proved on 2026-12-10 on the CoCo 2,
> with a DevKitC wired by hand to a REV 6 board: FujiDOS boots from the
> FujiNet at 57,600 baud, with the FPGA inverting both lines (see Polarity).
> Not tried on a board: the CoCo 3 at 115,200.

> **FujiDOS and HDB-DOS need Tandy's BASIC:** `/ROMS/COCO3/COCO3.ROM` must
> be Tandy's 32 KB ROM for them. SUPER COCO NANO BASIC (`coco3/basic`) works
> FujiNet by itself instead, on **FujiNet Fast** only: `DOS 4` starts CONFIG and
> FujiNet's slots are drives 4-7 (and 0-3 after `DOS 4` or `DRIVE ON`), without
> F5. Tested in the emulator with
> FujiNet-PC; on the board programs load and run, the network not yet tried.

> **FujiNet Fast** runs the same FujiNet on a Becker port at 1,000,000 baud
> instead of the bit-banger: a firmware edition of its own and a patched
> FujiNet build, the same board. See [FujiNet Fast](#fujinet-fast) below.
> (NanoLink, a bridge from that port to a DriveWire server on the PC, was
> tried and is archived in [`archive/nanolink`](../archive/nanolink).)

## How it fits together

```
  USB keyboard ──► Pico ──── pin 31 (unchanged) ────►┐
                                                     │  Tang Nano 20K
  ESP32-DevKitC  IO21 (TX) ──── pad 37, pin 72 ─────►│  PIA1 PB0  (bit-banger in)
  FujiNet        IO33 (RX) ◄─── pad 38, pin 71 ──────│  PIA1 PA1  (bit-banger out)
                 GND       ──── pad 35, GND ─────────┘
                 SVP / SVN ──── resistors that set the speed (below)
                 5V        ──── the Nano's 5 V through D1 (REV 7), or its own USB (REV 6)
```

- **The CoCo side.** A real CoCo's FujiNet speaks DriveWire through the
  bit-banger: the CPU sends on PIA1 PA1 and receives on PIA1 PB0, timing every
  bit itself. FujiDOS, an HDB-DOS with FujiNet commands, is the ROM that does
  this. Coconano's PIA1 is the same PIA, so the FPGA only has to bring those
  two bits out to header pins.
- **The ESP32 side.** FujiNet's `fujinet-coco-devkitc` build is made for
  exactly this board, the ESP32-DevKitC-VE (WROVER-E, 8 MB flash, 8 MB PSRAM).
  Order it by that exact code: Espressif's
  [DevKitC V4 user guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html)
  lists the variants, and distributor links are in
  [`NETLIST.md`](../hardware/coconano_pcb/NETLIST.md#where-to-buy-the-fujinet-parts-rev-7).
  Its DriveWire port is a 3.3 V UART on the ESP32's UART 2, TX on IO21 and
  RX on IO33 (`include/pinmap/coco_devkitc.h` in the FujiNet firmware), with
  **both lines inverted**, low for mark: see Polarity, below.
- **The speed.** FujiNet reads two input pins once at boot to decide the baud
  rate. Two resistors set them, one way for the CoCo 2 core and the other way
  for the CoCo 3 core. That is the next section.

## The speed resistors

### Why there are resistors at all

FujiNet's CoCo firmware was written for a cartridge, and the same FujiNet
has to work in a CoCo 1, a CoCo 2 and a CoCo 3, which use different serial
speeds. So at boot it reads two pins and picks the speed from them. In the
firmware they are called `PIN_EPROM_A14` and `PIN_EPROM_A15`, after the
address lines on the cartridge's ROM that choose which FujiDOS image the
CoCo runs; on the DevKitC build they are **GPIO 36** and **GPIO 39**.

This is the whole rule, from `readBaudConfig()` in
`lib/bus/drivewire/drivewire.cpp`:

| GPIO 36 (SVP) | GPIO 39 (SVN) | FujiNet picks | For |
|---|---|---|---|
| low | low | 38,400 | CoCo 1 (not used here) |
| **high** | **low** | **57,600** | **the CoCo 2 core** |
| **low** | **high** | **115,200** | **the CoCo 3 core** |
| high | high | 57,600, and Dragon mode | not used here: it changes how FujiNet sends |

On the DevKitC the two pins are printed **SVP** (GPIO 36) and **SVN**
(GPIO 39), on the same side as 3V3 and EN, just below EN. Some boards print
them **VP** and **VN**.

### Why both pins need a resistor, not just one

GPIO 36 and GPIO 39 are **input-only** pins, and they have **no internal
pull-up or pull-down** inside the ESP32. A pin with nothing on it floats: it
picks up whatever is near it, and FujiNet may read it high on one boot and
low on the next. So both pins must be tied to something:

- the pin that should read **high** goes to **3.3 V** through a resistor (a
  pull-up);
- the pin that should read **low** goes to **ground** through a resistor (a
  pull-down).

Leaving the "low" pin unconnected is the easy mistake. It may well work on
the bench and then pick the wrong speed some other day.

The resistors are there instead of plain wires so that a jumper in the wrong
place cannot short 3.3 V to ground. 10 kΩ is a good value: plenty to hold an
input that draws almost nothing, and only 0.33 mA if something is wrong.

### What to fit

Use the **DevKitC's own 3V3 pin** for the pull-up, not the Tang Nano's 3V3.
The board keeps its 3.3 V rails separate on purpose (see
`hardware/coconano_pcb/NETLIST.md`), and two regulators joined together fight
each other.

**For the CoCo 2 core (57,600 baud):**

```
  DevKitC 3V3 ──[ 10k ]── SVP (GPIO 36)      reads high
  DevKitC GND ──[ 10k ]── SVN (GPIO 39)      reads low
```

**For the CoCo 3 core (115,200 baud):**

```
  DevKitC GND ──[ 10k ]── SVP (GPIO 36)      reads low
  DevKitC 3V3 ──[ 10k ]── SVN (GPIO 39)      reads high
```

On a breadboard, each resistor goes from the pin's row to the 3V3 or GND rail.
On the DevKitC itself, the two resistors can be soldered to a pin header or
a short piece of stripboard; nothing else needs them.

### If you switch between the CoCo 2 and the CoCo 3 often

Leave a **10 kΩ pull-down on both pins** permanently, and add one **1 kΩ**
from 3V3 to a small switch or 3-pin jumper that connects it to either SVP or
SVN:

```
  SVP (GPIO 36) ──[ 10k ]── GND
  SVN (GPIO 39) ──[ 10k ]── GND

  3V3 ──[ 1k ]── switch common
                 switch position A ── SVP   (CoCo 2, 57,600)
                 switch position B ── SVN   (CoCo 3, 115,200)
```

The 1 kΩ is much stronger than the 10 kΩ, so the selected pin sits at about
3.0 V, well above the 2.5 V the ESP32 needs to read high, and the other pin
stays low on its pull-down. Never let the switch connect both pins at once;
an ordinary single-pole switch cannot.

### The speed is read only at boot

FujiNet reads these pins once, when it starts. After changing a resistor or
the switch, press the DevKitC's **EN** button (or unplug and replug its USB).

### Checking it

The FujiNet build used here is a debug build, so it prints what it chose on
its USB console. Connect to the DevKitC's USB at **460,800 baud** (see
[Checking what is on your ESP32](#checking-what-is-on-your-esp32)), press EN,
and look for a line that ends with one of these (FujiNet puts the source file
and line number in front):

```
A14 High, A15 Low, 57600 baud        <- CoCo 2, correct
A14 Low, A15 High, 115200 baud       <- CoCo 3, correct
A14 Low, A15 Low, 38400 baud         <- the pull-up is missing or on the wrong pin
A14 and A15 High, (DRAGON) 57600 baud <- both pins read high: a pull-down is missing
```

You can also check with a meter, with the DevKitC powered: the "high" pin
reads about 3.3 V (or 3.0 V with the switch) and the "low" pin reads 0 V.

The speed must match the machine: the CoCo 2 core with the CoCo 2 FujiDOS ROM
at 57,600, the CoCo 3 core with the CoCo 3 ROM at 115,200.

## Checking what is on your ESP32

A DevKitC that was used in a FujiNet cartridge may hold a different FujiNet
build, and the cartridge builds will not work here:

- **The Becker-port cartridge build** (`fujinet-coco-becker`) uses another RX
  pin (GPIO 13), inverts the signals and runs at a fixed 1,000,000 baud.
- **The high-speed cartridge build** (`fujinet-coco-devkitc-centipede`) uses
  the same pins but a fixed 921,600 baud.
- **A DevKitC build from before 18 October 2026** treats GPIO 14 as a reset
  button with no pull-up, so it can reboot by itself (FujiNet #2034).

To see what it has:

1. Plug the DevKitC into a PC with a USB cable, on its own, not wired to
   anything.
2. Open a serial terminal on its port at **460,800 baud**, 8N1. On Windows
   the port is a COM port named for the CP210x USB-to-UART chip; on Linux it
   is usually `/dev/ttyUSB0`; on a Mac, `/dev/tty.usbserial-…` or
   `/dev/tty.SLAB_USBtoUART`. With PlatformIO installed,
   `pio device monitor -b 460800` works too.
3. Press **EN**. FujiNet prints its start-up messages: a line
   `FujiNet <version> Started`, and later one line about the DriveWire speed:
   - `FORCE_UART_BAUD set to 1000000` or `… 921600`: a cartridge build.
     Reflash it.
   - One of the `A14 … A15 … baud` lines above: a DevKitC build. Reflash it
     anyway unless you know it is recent, so you know exactly which version
     you have.
   - Nothing readable: try 115,200 baud. If that shows messages instead, it is
     not a FujiNet debug build; reflash it.

The FujiNet web page (at the address FujiNet shows on its CONFIG screen once
it is on your WiFi) also shows the version it is running.

## Flashing FujiNet

Build and flash it with FujiNet's own `build.sh`, which installs PlatformIO
for you:

```sh
git clone https://github.com/FujiNetWIFI/fujinet-firmware
cd fujinet-firmware
./build.sh -s fujinet-coco-devkitc
```

That writes `platformio.local.ini`. Open it and set the DevKitC's port in the
`[env]` section, for example:

```ini
[env]
upload_port = /dev/ttyUSB0
monitor_port = /dev/ttyUSB0
```

(`COM5` or similar on Windows.) Then, with the DevKitC plugged into the PC
and **not wired to the Coconano board**:

```sh
./build.sh -cbuf      # clean, build, upload the firmware, upload the web UI
./build.sh -m         # serial monitor, to watch it start
```

Both uploads matter: `-u` writes the firmware and `-f` writes the file system
that holds FujiNet's web page. If an upload will not start, hold **BOOT**,
press and release **EN**, then release BOOT.

Write down the FujiNet commit you built (`git log -1 --oneline`), so you know
which version this guide was tried with.

FujiNet also has `fujinet_firmware_uploader.py`, which flashes a published
release without building. Use it only if a release offers the CoCo DevKitC
build; at the time of writing that has not been checked.

## Wiring it to the board

> **PCB REV 7 (2026-12-10) has all of this on the board.** The DevKitC plugs
> into two 1x19 female headers in the south-west corner, its micro-USB toward
> the left edge (the case has no window for it: open the case to reflash);
> IO33 and IO21 are wired to pads 38 and 37, the DevKitC's
> 5V comes from the Nano's 5V through a 1N5817 (so its own USB can still be
> plugged in safely), and the speed resistors are R13-R15 with a jumper, JP1:
> **COCO2** or **COCO3**. Nothing below needs doing on a REV 7 board; see
> [`hardware/coconano_pcb/NETLIST.md`](../hardware/coconano_pcb/NETLIST.md#fujinet-the-esp32-devkitc-rev-7).
> The rest of this section is for a REV 6 board with the DevKitC wired on.


### Where the pins are

The DevKitC's TX and RX go to two Tang Nano pins that nothing on REV 6 uses:
**pin 72** and **pin 71**, which are **pads 37 and 38**. Pads are numbered as
in `NETLIST.md`: header positions counted from the Tang Nano's USB-C end, the
east header 1–20 and the west header 21–40.

The **west header** is the one whose first position, at the USB-C end, is
**5V**, with **GND** next to it. Counting from the USB-C end along that
header:

| Position | Pad | What it is |
|---|---|---|
| 1st | 21 | 5V |
| 2nd | 22 | GND |
| … | … | … |
| 15th | **35** | **GND**: the DevKitC's ground goes here |
| 16th | 36 | 3V3: **leave alone** |
| 17th | **37** | **FPGA pin 72**: from the DevKitC's IO21 (TX) |
| 18th | **38** | **FPGA pin 71**: to the DevKitC's IO33 (RX) |
| 19th | 39 | FPGA pin 53, free |
| 20th | 40 | FPGA pin 52, free |

Pins 71 and 72 carried the old 7x8 keyboard matrix at 3.3 V until
2026-09-28, so they are known to work as ordinary 3.3 V I/O.

**Do not use pins 80 or 85** (pads 24 and 4), even though they are on the
headers: both are shared with the Tang Nano's own microSD slot.

### Getting at pads 37 and 38

The Tang Nano sits in two female headers, so its pads are reached from the
**bottom of the Coconano board**, where each header pin is soldered. Take the
board out of the case and solder a short wire to the back of pad 37, pad 38
and pad 35.

Seen from the bottom, east and west are swapped. Before soldering, check with
a meter, Tang Nano powered: pad 35 reads 0 Ω to ground (the USB-C shell), and
pad 36, right beside the two you want, reads 3.3 V. Pads 37 and 38 are the two
after it, away from the USB-C end.

### Connections

| DevKitC pin | Goes to | Notes |
|---|---|---|
| IO21 (TX) | pad 37, FPGA pin 72 | FujiNet to the CoCo's PB0 |
| IO33 (RX) | pad 38, FPGA pin 71 | the CoCo's PA1 to FujiNet |
| GND | pad 35, GND | **required**: the two boards must share a ground |
| SVP, SVN | resistors only | [the speed resistors](#the-speed-resistors) |
| 5V, 3V3 | **nothing on the Coconano board** | see power, below |

Keep the three wires short, under about 20 cm, and twist the ground with the
other two if you can.

**Polarity.** The wires connect directly, with no inverter, because the FPGA
does the inverting. FujiNet's DevKitC build runs DriveWire on the ESP32's
UART 2 (`PIN_BUS_UART` is set to UART 1 only for the Centipede board), and on
UART 2 `drivewire.cpp` inverts both lines, the sense a real CoCo's bit-banger
has at its DIN socket: **low is mark, high is space**, and both lines idle
low. Checked on the bench on 2026-12-10: sent the PIA's own levels (idle
high), the ESP32 saw a permanent break and logged nothing at all at `DOS`.

### Power

On REV 7 none of this applies: the board feeds the DevKitC's 5V pin from the
Nano's 5 V through D1, so one supply of at least 2 A runs everything, and D1
keeps a USB cable plugged into the DevKitC from back-feeding the board.

On a REV 6 board, power the DevKitC from **its own USB socket**: a phone charger, or the PC
while you watch the console. Connect only GND to the Coconano board, not 5V
or 3V3. This keeps the ESP32's WiFi bursts, a few hundred milliamps at a time,
off the Tang Nano's USB-C, which already feeds the FPGA, the Pico and the
keyboard, and it leaves the console free for checking.

If you later want one supply, the board's 5 V is on pad 21 and can feed the
DevKitC's **5V** pin. Then **never plug the DevKitC's USB in while the board
is powered**: that would join two 5 V supplies, the same rule the Pico has.
Use a 5 V supply of at least 2 A. This has not been measured yet.

## The FPGA build

Each core has a **FujiNet edition**, a separate bitstream beside the standard
one. The standard edition is unchanged. Build and load it from the core's
folder, the same way as the standard one:

```
cd coco2               # or coco3
make fujinet           # impl/pnr/coco2_fujinet.fs (coco3_fujinet.fs)
make sram-fujinet      # try it: load it into the FPGA until power-off
make flash-fujinet     # keep it: write it to the Nano's flash
```



What the edition changes, all in `src/coco2_top.v` (and `src/coco3_top.v`)
under `FUJINET` and `NO_PRINTER`, which `src/edition_fujinet.v` defines:

- **Out, pin 71:** PIA1 PA1, inverted, idling low (mark) whenever PA1
  is not set as an output:
  `assign fuji_tx = ~(pia1_pa_out[1] | ~pia1_pa_ddr[1]);`
- **In, pin 72:** inverted into PIA1 PB0, in place of the virtual printer's
  BUSY, through two flops, because the ESP32's signal comes from its own clock.
- **No virtual printer.** It decodes every byte the CoCo sends on PA1, so
  DriveWire traffic would otherwise be filed on the card as print jobs in
  `/PRINTS`, and on the CoCo 3 the menu has no PRINTS page, as in the 6309
  edition. FujiNet has its own printer. `LLIST` and `PRINT #-2` go to
  FujiNet instead, or nowhere when no DevKitC is plugged in.
- **Constraints:** the two pins are in `constraints/fujinet.cst`. The
  Makefile adds them to the core's own `.cst` for this edition only, so the
  standard edition still has no such ports:

  ```
  IO_LOC  "fuji_tx" 71;
  IO_PORT "fuji_tx" IO_TYPE=LVCMOS33 DRIVE=8;
  IO_LOC  "fuji_rx" 72;
  IO_PORT "fuji_rx" IO_TYPE=LVCMOS33 PULL_MODE=DOWN;
  ```

  The pull-down holds PB0 at idle (mark) when the DevKitC is unplugged.

Both pins are 3.3 V logic, **inverted**: low for mark, high for space. That
is what the DevKitC build of FujiNet sends and expects on its UART 2. Inside
the CoCo nothing changes: PA1 = 1 and PB0 = 1 are still mark, as Color BASIC
and FujiDOS expect, so the inversion is only at the two pins. (A meter on
pin 71 reads about 3.3 V after `POKE 65312,0` and about 0 V after
`POKE 65312,2`.)

## FujiDOS

FujiDOS is HDB-DOS 1.5 with FujiNet commands
([fujidos-coco](https://github.com/RichStephens/fujidos-coco)). It comes as a
serial ROM for each machine, built for that machine's speed: the CoCo 2 ROM
at 57,600 and the CoCo 3 ROM at 115,200. Use the **serial** ROM, not the
Becker one.

Like every ROM, it is yours to supply and is not kept in this repository.
Coconano runs an HDB-DOS as a cartridge, so FujiDOS goes the same way: in
`/CARTS` as a `.CCC`, picked from CARTS -- or, from firmware 20261225, on
**F5**, which loads `/FUJI/FUJI2.CCC` on the CoCo 2 and `/FUJI/FUJI3.CCC` on
the CoCo 3 and cold starts on it. **Update a FujiNet ROM…** on the CoCo Nano
program's Folders tab (`coco fuji FILE`) turns a released FujiDOS 1.2 ROM into
that file, with the fix below on the CoCo 2.

**Double speed on the CoCo 2.** FujiDOS's serial line is timed in CPU cycles,
and FujiDOS 1.2 slows the CPU for a transfer only on a CoCo 3. On a CoCo 2, a
program that sets double speed with `POKE 65497,0` and then loads from a
FujiNet disk gets `?IO ERROR`. That happens on the board, in the emulator and
on a stock CoCo 2: at 1.79 MHz the 57,600-baud loops run at 115,200, and
FujiNet logs `Unhandled opcode`. Every DriveWire command then fails until
`POKE 65496,0` or a reset. CHOMP's loader is the case that found it. The fix
is a patched FujiDOS, built by [`apps/fujidos`](../apps/fujidos/README.md)
(`./build.sh`; it needs lwasm). It always runs each transfer at normal
speed, times two scan lines to learn the program's speed and puts it back
afterwards. Two lines, because the Nano's last scan line in each field is
half length and fooled a one-line timing. It resends a command FujiNet has
not answered within about 10 s, and signs on as `COCO 2 NANO`. It also stops
HDB-DOS turning `POKE 65495,0` off at the first disk access. Put its
`FUJIDOS2.CCC` in CARTS in place of the release's ROM, or let **Update a
FujiNet ROM…** make the same bytes from the release as F5's `FUJI2.CCC`.

## First start

1. Wire the DevKitC, fit the speed resistors for the core you are running,
   and power the DevKitC.
2. Power the Coconano board with the core's FujiNet edition loaded
   (`make sram-fujinet` or `make flash-fujinet`), and press F5 (or pick
   FujiDOS from CARTS).
3. On first boot FujiNet opens its own WiFi access point for setup. Join it
   from a phone and give it your WiFi network; FujiNet's own documentation has
   the details.
4. On the CoCo, type `DOS`. FujiDOS boots FujiNet's CONFIG program, where you
   choose TNFS hosts and mount disks.

If nothing happens at `DOS`, keep the DevKitC's console open while you type it
and look for any sign of DriveWire activity; then go through the bench list
below.

## In the emulator

The CoCo Nano Emulator (`coco2/emu`) has the same line: with SETTINGS >
FUJINET on (or `--fujinet`), PIA1 PA1 and PB0 are a serial line timed in the
CoCo's own cycles, at this page's two speeds, and the bytes go over TCP to
**FujiNet-PC**, FujiNet's firmware built for a PC (`coco2/emu/build_fujinet.sh`
builds it; it waits on port 65504). The CoCo Nano program's Emulator tab
builds it, fetches FujiDOS into CARTS, and starts FujiNet-PC with the
emulator. The same FujiDOS serial ROM runs on it unchanged, from CARTS, with
a cold start. Tried on 2026-12-11 on the CoCo 2: FujiDOS boots CONFIG from
FujiNet-PC, and CONFIG mounts disks from FujiNet-PC's storage and from a
local `tnfsd` (host `127.0.0.1`). Not tried: the CoCo 3 at 115,200. Setting
it up is in [`coco2/emu/README.md`](../coco2/emu/README.md#fujinet) and the
Operator's Manual's FujiNet part.

## FujiNet Fast

FujiNet can also run on the FujiNet Fast edition's **Becker port**, a hardware
UART at **1,000,000 baud** (`src/io/becker_uart.v`), instead of the
bit-banger at 57,600. It is still FujiNet's own firmware, with CONFIG, TNFS,
the network device, clock and printer, on the same DevKitC and the same two
pins. Nothing on the board changes, and JP1 does nothing in this mode.

| | Bit-banger (above) | FujiNet Fast |
|---|---|---|
| The Nano | the FujiNet edition (`make flash-fujinet`) | the FujiNet Fast edition (`make flash-fujifast`) |
| The DevKitC | FujiNet's `fujinet-coco-devkitc` | FujiNet patched for the Becker port: [`esp32/fujinet-fast`](../esp32/fujinet-fast) |
| The line | PIA1 PA1/PB0, the CPU timing each bit, 57,600 | the Becker port, `$FF41`-`$FF42`, 1,000,000, 8N1, a 256-byte FIFO |
| The DOS, as `/FUJI/FUJI2.CCC` for F5 | `FUJIDOS2.CCC` | `FUJIDOSB2.CCC`, FujiDOS's Becker build for the CoCo 2 |
| The printer | off: PA1 carries DriveWire | on, as on the standard firmware |

**The firmware.** [`esp32/fujinet-fast/build.sh`](../esp32/fujinet-fast/build.sh)
fetches FujiNet's source (12 December 2026, `ac4c676`, or `--latest`),
applies `fujinet-fast.patch` and builds it. Nothing goes upstream. The
patch adds a board, `fujinet-coco-nanofast`: the DevKitC's pin map (UART 2,
IO33 in, IO21 out, both inverted, as `becker_uart.v` has them) at `FORCE_UART_BAUD=1000000`, the speed of
FujiNet's own Becker cartridge build. It also leaves two pins REV 7 does not
wire unarmed:

- **GPIO 15**, SD card detect. Floating, it read as a card pulled out, and
  FujiNet rebooted (above).
- **GPIO 34**, the cassette motor. It has no pulls of its own, so it would
  float under an interrupt.

**GPIO 14** is FujiNet's own fix (#2034): its DevKitC pin map gives the
safe-reset button no pin. Flashing it, and going back to the bit-banger,
are in [`esp32/fujinet-fast/README.md`](../esp32/fujinet-fast/README.md).

**FujiDOS for the CoCo 2's Becker port.** FujiDOS's Becker ROM is built for
the CoCo 3 only. `apps/fujidos/build.sh` also builds `FUJIDOSB2.CCC`
(`Level=1`, `BECKER`), which signs on as `FUJI-DOS 1.2 BECKER COCO 2 NANO`.
It takes the speed patch's one change that is not about the bit-banger's
timing: a disk command no longer sets the CoCo to normal speed, so double
speed survives disk access. It needs none of the slow-downs.

**How much faster**, in the emulator: the same FujiNet-PC, the same disk
(CHOMP's, from a TNFS server on the same PC), FujiDOS on each path, timed in
the CoCo's own seconds from the first DriveWire byte to the last
(the emulator's `--nanolink` Becker port, `coco2/emu/test_fujifast.py`):

| | Bit-banger, 57,600 | FujiNet Fast, 1,000,000 | |
|---|---|---|---|
| `DIR` | 0.15 s | 0.03 s | 4.4× |
| `RUN"CHOMP"` (loader and CHOMPD.DAT) | 23.7 s | 4.8 s | 4.9× |
| `DSKI$` of all 630 sectors, normal speed | 40.6 s | 16.7 s | 2.4× |
| the same at double speed | 37.1 s | 10.1 s | 3.7× |

At 57,600 a sector takes about 45 ms on the line alone. At 1,000,000 it
takes 2.6 ms, and the rest is BASIC and the server: the sweep is `DSKI$`
in a BASIC loop, so it gains most at double speed. On the board, FujiNet on
the ESP32 and TNFS over WiFi add their own time to both. These figures are the emulator's.

## FujiNet Fast: a banner but no cursor

The CoCo is waiting for a DevKitC that never answers. To find which side is at
fault, take the DevKitC out (power off), join IO33 (back row, hole 8) to IO21
(front row, hole 6), both counted from the antenna end, power on without F5,
and type:

```
POKE 65346,65:PRINT PEEK(65345);PEEK(65346)
```

| It prints | Meaning |
|---|---|
| `2 65` | the Nano, the board and its joints are good: look at the DevKitC |
| `0` and any number | an open or shorted line: check IO33 to the Nano's pad 38 and IO21 to pad 37, and reflow the joints |
| `255 255` | the Nano is not running the FujiNet Fast edition |

## Checks on the bench

In this order, on the CoCo 2 core first:

1. **The edition builds.** `make fujinet` finishes and `make report-fujinet`
   shows it fits. Load it with `make sram-fujinet`, and with no DevKitC
   plugged in, check that BASIC, disks and the keyboard work as they do on
   the standard edition.
2. **The console shows the right speed** after EN: the `57600 baud` line.
3. **Bytes arrive.** With the console open, type `DOS` on the CoCo and watch
   for DriveWire activity. If there is none, check the GND wire, then swap
   the TX and RX wires, then look at both lines on a scope or logic analyser:
   each should idle low (0 V): the lines are inverted, low for mark.
4. **CONFIG appears.** That proves the bit timing in both directions.
5. **A disk mounts from a TNFS server** and a program loads from it.
6. **Typing still works** during disk traffic, with no stuck or lost keys.
7. Then the CoCo 3 core, with the resistors set for 115,200.

## Sources

- FujiNet firmware: `include/pinmap/coco_devkitc.h`, `coco-common.h` and
  `common.h` (pins), `lib/bus/drivewire/drivewire.cpp` (`readBaudConfig()`),
  `build-platforms/platformio-fujinet-coco-devkitc.ini`, `build-sh.md`.
- [fujidos-coco](https://github.com/RichStephens/fujidos-coco): the FujiDOS
  ROMs.
- This repository: `hardware/coconano_pcb/NETLIST.md` (pads and nets),
  `coco2/constraints/coco2.cst` (pins in use, and why 80 and 85 are avoided),
  `coco2/src/coco2_top.v` (PIA1 and the virtual printer).
