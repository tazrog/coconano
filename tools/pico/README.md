# Keyboard bridge on a Raspberry Pi Pico

A USB keyboard host for the CoCo 2 core. The Pico reads a USB keyboard and
sends the CoCo's key matrix to the FPGA over one wire.

## One firmware for every machine on the board

The same `coco_kbd.uf2` serves the CoCo 2, the CoCo 3 and Nano09, so changing
the board's machine never means reflashing the Pico. The link only goes from
the Pico to the FPGA, so the Pico cannot tell which machine it is talking to.
Instead it sends what each machine needs, each in a place the others never
read:

| Frame | Byte | Read by |
|---|---|---|
| `0xA5` / `0xA6` | the key matrix, natural and modern | CoCo 2, CoCo 3 |
| `0xA7` | gamepad axes; byte 4 bits 0/1 fire | all three |
| `0xA7` | byte 4 bits 2-5, byte 6: the second button | CoCo 3 |
| `0xA8` | byte 0: volume and folder shortcuts | CoCo 2, CoCo 3 |
| `0xA8` | byte 1: F8, Page Up, Page Down | CoCo 2 |
| `0xA8` | byte 2: ALT, CTRL, F1, F2, F5, F6 | CoCo 3 |
| `0xA9` | the keyboard's HID report as it is | Nano09 |

The CoCo 3's keys moved from byte 1 to byte 2 on 2026-10-20 when the three
firmwares were made one (its FPGA reads byte 2 from build 20261020.01b).
**This folder is the one source.** `coco3/tools/pico/` and `nano09/pico/`
hold copies of `coco_kbd.c`, so each project still builds on its own; change
it here and copy it there.

## Why a bridge at all

The CoCo steps through all eight keyboard columns in about 15 us. Nothing
running a USB stack can answer that. So the FPGA holds the matrix and answers
the PIA instantly, and the bridge sends the state whenever it changes and every
10 ms regardless. Nothing on the Pico has a real-time deadline.

## Typing, and the quick Shift

A CoCo is not told which character was typed; it scans the switches and works
it out. Color BASIC, measured on its own ROM in `sim/coco_tb.py`, needs a key
down for about 10 ms before it takes it, and then reads SHIFT separately a few
milliseconds later. The bridge used to send whatever was held at each 10 ms
tick, so a fast typist's quick Shift -- let go a few milliseconds after the
key -- reached the CoCo as the unshifted key: Shift-2 gave `2`, not `"`.

A PC decides Shift once, when the key goes down, and so does this now (from
build of 2026-09-26):

- Each key press is a **stroke** with the Shift state of the USB report the key
  first appeared in -- exactly what a PC would use.
- Each stroke is shown to the CoCo for **at least 40 ms**, even a key only
  tapped, and SHIFT follows the stroke's own Shift while it is new. After that
  SHIFT follows the Shift key again, so a game that reads Shift held with an
  arrow still sees it.
- A stroke that needs the opposite Shift waits until the one before has had its
  40 ms; the same key pressed twice is let up for 20 ms in between, so a
  doubled letter is two presses. That is the only lag, and only when typing is
  fast enough to overlap.
- A keyboard's ErrorRollOver report (too many keys at once) no longer reads as
  every key let go.

`./run_tests.sh` checks all of it against the firmware's own code, and
`python3 ../typing_sim.py` types a line with a sloppy fast Shift into the real
ROM through the old bridge and the new one: the old one typed the closing
quote as `2`; the new one types what a PC would every time.

## Wiring

Three connections. The Pico has to *supply* 5 V to the keyboard, which is the
one part that differs from wiring up the Pi.

| Pico | | |
|---|---|---|
| pin 1 — GP0 / UART0 TX | → | Tang Nano **pin 31** |
| pin 3 — GND | → | Tang Nano GND |
| pin 40 — VBUS | ← | 5 V supply |

The keyboard plugs into the Pico's micro-USB socket through an OTG adapter
(micro-B male → USB-A female). On a stock Pico, pin 40 (VBUS) is wired straight
to that socket's VBUS, so feeding 5 V in there is what powers the keyboard.
Grounds must be common. Nothing is sent back from the FPGA, so there is no RX
wire.

If you power the Pico from its own USB port instead, it is a *device*, not a
host, and no keyboard will be seen.

## Building

Two one-off downloads, neither needing root.

**1. The Pico SDK**, with the TinyUSB submodule — the USB host stack lives
there, so a plain clone is not enough:

```bash
git clone --depth 1 https://github.com/raspberrypi/pico-sdk.git ~/pico-sdk
cd ~/pico-sdk && git submodule update --init --depth 1 lib/tinyusb
```

**2. An ARM cross-compiler.** `sudo apt install gcc-arm-none-eabi` works if you
would rather; this unpacks one into your home directory instead:

```bash
curl -L -o /tmp/arm.tar.xz https://developer.arm.com/-/media/Files/downloads/gnu/13.2.rel1/binrel/arm-gnu-toolchain-13.2.rel1-x86_64-arm-none-eabi.tar.xz
tar xf /tmp/arm.tar.xz -C ~ && mv ~/arm-gnu-toolchain-13.2.Rel1-x86_64-arm-none-eabi ~/arm-none-eabi
```

Then build:

```bash
./build.sh
```

or by hand:

```bash
export PICO_SDK_PATH=~/pico-sdk
export PATH=~/arm-none-eabi/bin:$PATH
cmake -B build -S . -DPICO_BOARD=pico
cmake --build build -j4
```

That produces `build/coco_kbd.uf2`. `build/` is disposable — delete it and
rebuild any time.

## Flashing

Hold BOOTSEL, plug the Pico into your PC, release. It appears as a USB drive:

```bash
cp build/coco_kbd.uf2 /media/$USER/RPI-RP2/
```

**The drive vanishing mid-copy is how you know it worked.** `RPI-RP2` is not a
real filesystem — the Pico writes the image to flash and reboots at once, so
the window closes and the file never appears on the drive. A `.uf2` it could
not use would leave the drive sitting there instead.

Flash first, then rewire for host mode; the same socket does both jobs. To get
back to the bootloader later, hold BOOTSEL while plugging it in.

## Is it running?

The on-board LED is the only sign, because in host mode the USB socket belongs
to the keyboard and the Pico never appears on a PC at all.

| LED | meaning |
|---|---|
| fast blink, ~3/s | firmware running, no keyboard or pad found |
| slow blink, ~1 every 2 s | keyboard or gamepad attached and being read |
| dark | firmware not running, or no power |

A fast blink with a keyboard plugged in almost always means VBUS: the Pico has
to *supply* 5 V to the keyboard through pin 40, and a Pico powered from its own
USB port is a device, not a host.

## Wireless and NKRO keyboards

Keyboards are read as a PC reads them: in report protocol, through each
one's own report descriptor, so a key array, an NKRO bitmap and report IDs
all work, and a keyboard spread over two interfaces types as one. Every HID
interface is polled, the ones nothing here uses included, because a 2.4 GHz
receiver can hold up its radio link waiting for one that is never read. Up
to eight interfaces, and descriptors up to 1 KB. A boot keyboard whose
descriptor cannot be followed is put into boot protocol instead.

Before 2026-10-24 only the boot keyboard interface was read, switched to
boot protocol, and the rest left unpolled. It was changed for a Kisnt KN85,
whose 2.4 GHz receiver linked for about a second the old way and then
dropped.

## Protocol

Ten bytes per frame at 115200 8N1, idle high:

```
sync | 8 payload bytes | XOR of those 8
```

| sync | carries |
|---|---|
| `0xA5` | natural CoCo layout — the key does what the CoCo key in that position does, so SHIFT-2 is a quote mark |
| `0xA6` | modern PC layout — the key does what is printed on it, so SHIFT-2 is `@` |
| `0xA7` | gamepad axes and buttons — sent only while a pad is attached |
| `0xA8` | payload byte 0: bits 0-2 the volume keys (F9 mute, F10 down, F11 up), 3-5 CARTS/DISKS/TAPES (F1-F3, left Ctrl, Super, left Alt), 6 SETTINGS (F4), 7 Tab — SETTINGS only in the natural layout; in the modern one the FPGA ignores it and Tab types the right arrow |

For `0xA5`/`0xA6` the payload is seven bytes of the 7x8 matrix — bit *n* is
matrix position `row*8+column` — then one byte of menu keys (F12, Up, Down,
Enter, Esc, Left, Right). Both layouts are sent on every change and every
10 ms, and the FPGA picks whichever the Settings menu asks for. A frame with a bad checksum is
dropped rather than applied, so a glitch on the wire cannot jam a key down.

The menu byte is separate because F12 has no place in the CoCo matrix, and
because Escape means either "leave the menu" or BREAK depending on whether the
menu is open — which the FPGA decides.

The volume keys get a frame of their own rather than the menu byte's one spare
bit, because there are three of them. Payload **byte 0**, not byte 7: the
bridge shifts the first byte it receives into the bottom of its register, and
that is where `extra_keys` is taken from, whereas the menu byte is the eighth.
Seven of the eight payload bytes are spare, which keeps every frame the same
ten-byte shape and the receiver's length handling unchanged.

If the FPGA hears nothing for 0.5 s it releases every key, so an unplugged or
crashed bridge cannot leave a key stuck.

## Gamepads

Plug a USB gamepad in and it drives the CoCo's joystick ports. No extra
hardware, and **no bitstream change** — `kbd_bridge.v` has always accepted
`0xA7` frames; this firmware just did not send them until now.

| Pads | Drives |
|---|---|
| one | joystick 0/1, the RIGHT port that nearly every game uses. Its second stick, if it has one, covers 2/3 |
| two | one per port |

Any button on the pad is that port's fire button. A hat switch takes over from
the analogue stick only while it is actually pushed, so a pad with both keeps
its stick usable.

Check it from BASIC with `10 PRINT JOYSTK(0);JOYSTK(1);JOYSTK(2);JOYSTK(3):GOTO 10`:
each pair moves 0 to 63 as that port's stick does, centred on 32.

### The report descriptor parser

Raw TinyUSB hands over the bytes the pad sends and nothing else, so the descriptor has to be walked to find where the axes and
buttons live. `parse_pad_descriptor` does that — tracking HID global and local
item state and recording bit offsets for X, Y, a second stick, the hat and the
button block.

A pad is recognised by its **top-level application usage** being Joystick or
Gamepad, not by having axes. A mouse has axes and buttons too, and one that
started steering the joystick port would be a nasty surprise.

Anything the parser cannot find is simply absent, and that axis reads centred
rather than reading garbage.

Run the tests with `./run_tests.sh` — they compile the real parser out of
`coco_kbd.c` on the host and check it against a generic joystick, a mouse
(which must be rejected) and a report-ID'd pad with signed 16-bit sticks.

### Two ports, one socket

The Pico has **one** USB port in host mode, so a keyboard *and* a gamepad need
a **hub**. `tusb_config.h` already allows for it (`CFG_TUH_HUB 1`,
`CFG_TUH_HID 4`).

Remember the Pico has to *supply* 5 V on pin 40 — a Pico powered from its own
USB port is a device, not a host, and will see nothing.

## Real CoCo joysticks

Genuine Tandy sticks are potentiometers and need an **MCP3008** on the FPGA's
own SPI pins (`joystick_adc.v`, wired per `../../docs/joysticks.md`). That is
independent of this firmware and is not required: with no MCP3008 fitted the
FPGA falls back to whatever the bridge sends. When one *is* fitted it takes
priority, so the two can coexist.
