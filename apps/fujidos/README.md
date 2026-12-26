# FujiDOS with the CoCo 2 speed fix

[FujiDOS](https://github.com/RichStephens/fujidos-coco) is HDB-DOS with
FujiNet's commands: the disk ROM the CoCo Nano's FujiNet edition runs, from
CARTS (`docs/fujinet.md`). This folder builds it with one fix.

**The problem.** The CoCo 1 and 2 serial ROMs time the bit-banger's bits with
CPU loops, and they leave the CPU's speed as it is. A program that sets
double speed, `POKE 65497,0` (the SAM's R1), and then loads from a FujiNet
disk sends its DriveWire commands at twice the baud rate: `?IO ERROR`, and
nothing reaches FujiNet until `POKE 65496,0` or a reset. CHOMP's loader,
`10 POKE 65497,0:CLEAR 200,&H2FFF:LOADM"CHOMPG":EXEC`, is the case that found
it. This happens on the board, in the emulator and on a stock CoCo 2 alike.
FujiDOS 1.2 already handles it on a CoCo 3.

**The fix**, `coco2-speed.patch`, against FujiDOS 1.2 (`d45e4f9`). Before
the first DriveWire **write** of a transaction, it times two scan lines,
from HSYNC to HSYNC, as FujiDOS's CoCo 3 code (`FDXIN`) times one: about 10
passes of the loop at normal speed, about 19 at double. The line is quiet at
that point, because FujiNet only speaks when asked. If the CPU is fast, the
patch turns R1 off and times again; if it is still fast, R0 was on. It keeps
the address that puts the speed back in `VEXT`, which only the SCSI build
uses. Then, whatever the counts said, it turns **both R1 and R0 off** and
waits for one HSYNC before sending, so a wrong count can only leave a program
slow afterwards, never send a command at double speed.

Two lines, because one misled on the board. HSYNC falls at every other HDMI
line (`mc6847.v`) and a field has 525 of them, so each field ends with half a
VDG line. A one-line count at double speed that landed on it came out as
normal speed, and the command went out at twice the baud rate: in the
ESP32's log, `D2 00 00 00 C3` (read LSN 195) arrived as "Unhandled opcode:
0f" and `08 fd`, which is exactly that command at 2.05 times the speed. Once
a field, two timed writes a sector: about one sector in 130, and CHOMP's
loader stops at the first error. Over two lines normal speed counts at most
about 10, half line or not, and double speed at least about 14. The emulator
now has the half line, and with it the build before failed CHOMP and a
double-speed `DSKI$` sweep as the board did; this one passes both.

The CPU then stays slow until the **read** that ends the exchange is over,
and only then gets its speed back. Nothing changes speed between a command
and its answer. That matters on the board: its SAM locks the CPU clock to the
scan line at normal speed, counting 57 cycles a line. Coming down from double
speed part way along a line, the first slow cycle can wait for most of a line,
up to about 64 µs, which is nearly four bits at 57,600 baud. Timing a line
after each slow-down soaks that wait up before anything is sent. A slow-down
at the start of a read, as an earlier version of this patch did, put it
where FujiNet's answer may already be arriving. That version read the board's
disk at double speed for a few dozen sectors and then gave `?IO ERROR`, and
read every sector at normal speed. The emulator models the wait (in
`tick()`), but with FujiNet-PC's reply times it could not make that version
fail.

The speed also comes back at the end of each disk call (`EXECMD`, and
FujiDOS's own FujiNet calls), so a write with no read after it does not leave
the CPU slow. A transaction costs up to three timed lines, about 200 µs. If a
program set both R0 and R1, only R0 comes back.

The patch also masks interrupts for a whole sector transaction on the CoCo 1
and 2, in `EXECMD`. HDB-DOS left them on between the command and `DWRead`,
and the serial port has no buffer. If Color BASIC's 60 Hz interrupt lands
there, its handler can run past the start of FujiNet's answer, and the
resulting timeout is a disk error, with no retry. The CoCo 3 and Becker builds
come out byte for byte as released.

**Slow answers, and none.** `DWRead` alone gives up after about 1.4 s at
normal speed, and HDB-DOS treats a timeout as a disk error with no retry. A
FujiNet serving the disk from TNFS over WiFi re-sends a lost packet after 2 s
(`TNFS_TIMEOUT` in its firmware), so one lost packet was enough. On a CoCo 1
or 2 the patch gives the first byte of a sector about 10 s (`FDWAIT`, room
for four such retries). If nothing at all has come by then, FujiNet never
took the command as one: when its opcode byte is lost, FujiNet reads the
bytes after it as unknown opcodes, throws them away (`op_unhandled`) and
answers nothing. So the command is sent again, up to the retry count.
A write's acknowledgement gets the long wait FujiDOS already uses for its
own FujiNet calls (`XSLOW`, about 30 s), and is not sent again.

CHOMP found both: its loader reads CHOMPD.DAT's 386 sectors through
`DSKCON` and stops at the first error, while the same disk worked from the
Nano's own SD card drive. On the board, the build that only waited longer
gave a long pause and then CHOMP's disk error, after which `DIR` worked at
once: one command lost, FujiNet fine. In the emulator, with a server that
holds one answer back (2.5 s or 12 s) or ignores one command, the builds
before give CHOMP's "A DISK ERROR READING CHOMPD.DAT" and this one loads it.
The wait and the resend use `VEXT+2`. With no FujiNet answering at all, a
read takes about a minute to give `?IO ERROR`.

**The banner.** The CoCo 2 build signs on as `FUJI-DOS 1.2 DW3 COCO 2 NANO`
(28 columns). The CoCo 1, CoCo 3 and Becker builds keep theirs.

HDB-DOS also wrote `$FFD6` before every sector on a CoCo 1 or 2, so
`POKE 65495,0` (R0) was quietly undone by the first disk access. With the
transfers slowed and restored, that write is not needed, so the patch takes it
out of the CoCo 1 and 2 builds and R0 now survives disk access too. The CoCo 3
build is unchanged. The lower 8K had 72 bytes free, and the patch leaves about
one.

**The Becker port on a CoCo 2**, `FUJIDOSB2.CCC`, for FujiNet Fast
(`esp32/fujinet-fast`): FujiDOS's Makefile builds its Becker ROM
(`fujidos.rom`, `FUJIDOSB.CCC` here) only for the CoCo 3, with `Level=2`.
`build.sh` also builds it with `Level=1` and `BECKER`. The two differ only in
the banner and in `SEND`, which on a CoCo 3 sets double speed and on a CoCo 1
or 2 wrote `$FFD6`, so a program's double speed was undone by its first disk
access. The patch's `SEND` change applies here too, so double speed survives.
The rest of the patch is for the bit-banger only: the conditions in its added
code are `IFEQ Level-1+BECKER`, true for the Level 1 serial builds alone (they
come out byte for byte as before), since the Becker port has a FIFO, needs no
slow-down and waits on nothing. It signs on as
`FUJI-DOS 1.2 BECKER COCO 2 NANO`.

Tested in the CoCo Nano emulator (`coco2/emu`, the FujiNet edition), which
delivers FujiNet's bytes when they arrive rather than when the CoCo looks, with
a 500 µs turnaround. Timing a BASIC loop shows the speed after `DIR`: normal
stays normal, R1 stays double and R0 stays on. `DIR`, `SAVE` and `LOAD` work at
both speeds. CHOMP, mounted through CONFIG from FujiNet-PC, loads at double
speed. It reads all 386 sectors of CHOMP.DAT with no checksum errors and no
stray bytes at FujiNet, and reaches its title screen. Not tried yet: the
board, and the CoCo 1 build.

**Building it** needs git, make and lwasm ([lwtools](http://www.lwtools.ca)),
as `apps/finance` does:

```bash
./build.sh                                    # build/FUJIDOS2.CCC, FUJIDOS1.CCC, FUJIDOSB.CCC, FUJIDOSB2.CCC
./build.sh "$HOME/CoCo Nano profiles/CARTS"   # ... and FUJIDOS2.CCC into CARTS
```

An unpatched build there is byte for byte FujiDOS 1.2's release ROM. It
clones FujiDOS into `build/`, applies the patch at the pinned commit and
runs FujiDOS's own Makefile. Put `FUJIDOS2.CCC` in your CARTS folder in place
of the release's ROM. (The Emulator tab's **Get FujiDOS** downloads the
unpatched release, so build this one afterwards.) The SD card program copies it to the card, and the
emulator's simulated card gets it too. Then pick it in CARTS and hold the reset
button, as for any FujiDOS. The banner reads `FUJI-DOS 1.2 DW3 COCO 2 NANO`.

**For F5**, the card wants it as `/FUJI/FUJI2.CCC`: **Update a FujiNet ROM…**
on the SD card program's Folders tab (or `coco fuji FILE`) puts it in the FUJI
folder. Given the released CoCo 2 serial ROM instead, it applies this patch as
a table of changes (`sdcard/fujirom_deltas.json`) and gives the same bytes as
this build. **If the patch changes, run `../hdbdos/make_deltas.py` again**, or
the program goes on making the ROM from before.

**Not in this repository:** the built ROM. It holds Tandy's and Microsoft's
Disk Extended BASIC, and FujiDOS has no licence file, so it is built on your
computer, like every other ROM the Nano runs.
