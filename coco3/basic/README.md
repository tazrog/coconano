# SUPER COCO NANO BASIC

An original BASIC for the CoCo 3 Nano (or any CoCo 3), in **one 32 KB ROM**,
in place of Tandy's Super Extended Color BASIC *and* Disk Extended Color
BASIC. MIT licence. None of Microsoft's or Tandy's code is in it: it is built on
this project's own [COCO2 NANO BASIC](../../coco2/basic/README.md) and NANO
DOS, with everything for the CoCo 3 written new.

```
SUPER COCO NANO BASIC 1.0
(C) 2026 THE COCO NANO PROJECT
2048K RAM + 4096K XMEM
22836 BYTES FOR PROGRAMS
6183220 BYTES FREE IN ALL
OK
```

The banner counts all the free memory: the program space, the RAM past
64K that BASIC's arrays can use (all of it but blocks `$30-$3F`), and the
CoCo Nano's extended memory, 4 MB, when the port at `$FF50` is there. Its
size is read from the port.

## Putting it on the card

```bash
make            # build/COCO3.ROM (and build/scnbasic.rom, the same 32K)
```

Copy `build/COCO3.ROM` into **`/ROMS/COCO3`** on the SD card. The FPGA takes
`COCO3.ROM` first for the CoCo 3's internal ROM. No disk ROM is needed:
the disk system is inside, so there is no BASIC ROM and disk ROM to keep
in step, and the drives are still there with a cartridge in the slot. A
Tandy disk ROM (or HDB-DOS) left in `/ROMS/COCO3` does no harm. It is loaded into
the cartridge slot, and this BASIC knows it for a DOS and leaves it alone. To
switch between this BASIC and Tandy's, change `COCO3.ROM` on the card.

## What it has

Everything in Color, Extended, Disk Extended and Super Extended BASIC,
at the same token numbers. Tokenized programs, ASCII listings, tapes and
disks are interchangeable with Tandy's. Lines crunch the way Microsoft's do:
`FORI=1TO10` works, and only two letters of a variable name count.

| | |
|---|---|
| Color BASIC | the whole language, cassette (`CLOAD`/`CSAVE`/`CLOADM`/`SKIPF`/`OPEN #-1`), `SOUND`, `AUDIO`, `JOYSTK`, `SET`/`RESET`/`POINT`, the printer |
| Extended BASIC | `PCLEAR`, `PMODE`, `SCREEN`, `PCLS`, `COLOR`, `PSET`, `PRESET`, `PPOINT`, `LINE` (`B`, `BF`), `CIRCLE` (arcs and ellipses), `PAINT`, `DRAW`, `GET`/`PUT` (`G`, every action), `PCOPY`, `PLAY`, `DEF FN`, `DEF USR`, `RENUM`, `DEL`, `EDIT`, `TRON`/`TROFF`, `PRINT USING`, `LINE INPUT`, `INSTR`, `STRING$`, `HEX$`, `VARPTR`, `TIMER`, the maths |
| Disk BASIC | `DIR`, `DRIVE`, `LOAD`/`SAVE`/`MERGE`/`RUN "f"`, `LOADM`/`SAVEM`, `KILL`, `RENAME`, `COPY`, `DSKINI` (a real format), `BACKUP`, `DSKI$`/`DSKO$`, `DOS`, `FILES`, `VERIFY`, `UNLOAD`, `FREE`; files: `OPEN "I"/"O"/"R"/"D"`, `INPUT #`, `PRINT #`, `WRITE #`, `FIELD`, `LSET`/`RSET`, `GET #`/`PUT #`, `CVN`/`MKN$`, `LOC`/`LOF`, `EOF` |
| Super Extended BASIC | `WIDTH 32/40/80`, `LOCATE`, `ATTR`, `HSTAT`, `PALETTE` (and `RGB`, `CMP`), `HSCREEN 0-4`, `HCLS`, `HCOLOR`, `HSET`/`HRESET`/`HPOINT`, `HLINE`, `HCIRCLE`, `HPAINT`, `HDRAW`, `HPRINT`, `HBUFF`/`HGET`/`HPUT`, `LPOKE`/`LPEEK`, `BUTTON`, `ON ERR GOTO`, `ON BRK GOTO`, `ERNO`/`ERLIN` |
| from COCO2 NANO BASIC | the line editor on every input line (cursor keys, insert, rub out), `EDIT n` putting a line in it, block `IF ... THEN` / `ELSE` / `END IF`, lower-case keywords |

Beyond Tandy's:

- **FujiNet as drives 4-7**, on the **FujiNet Fast** edition of the CoCo 3
  Nano's firmware. A FujiNet's four slots are drives 4 to 7, beside the SD
  card's 0 to 3: `DIR 4`, `LOAD "GAME:5"`, `DRIVE 4`, `COPY "PROG:4" TO
  "PROG:0"`, `DSKI$ 4,...`, `BACKUP 4 TO 0`.
  - **`DOS 4` starts FujiNet's CONFIG**, where you pick a host and mount a
    disk; BREAK leaves it, and slot 0 is then drive 4. `DOS n` boots a disk
    with a boot track; one without, on drives 4-7, starts from its
    `AUTOEXEC.BAS`, with that drive made `DRIVE`'s, as HDB-DOS does. So with a
    disk already mounted in slot 0, `DOS 4` starts that disk: take it out on
    FujiNet's web page to get CONFIG back.
  - **`DRIVE ON` makes drives 0-3 the FujiNet's slots too**, as HDB-DOS has
    them, for games that look for their disks there; `DRIVE OFF` gives 0-3
    back to the SD card. 4-7 are the FujiNet's either way. `DOS 4` turns it on
    when it starts a disk, CONFIG included, and it lasts through a cold start
    until `DRIVE OFF` or the power goes off. `DRIVE #n` is slot n, and a
    program's DSKCON takes HDB-DOS's slot number at `$0151`. A program that
    `LOADM` had from the FujiNet gets the FujiNet's disks on 0-3 even without
    `DRIVE ON`.
  - **F5 is not needed.** Its HDB-DOS or FujiDOS cartridge is built on
    Tandy's BASIC, and this BASIC leaves it alone.
  - **FujiNet's own programs** find HDB-DOS's DriveWire vectors at `$D93F`
    (DWRead) and `$D941` (DWWrite), pointing into `$D800`-`$DFFF` as
    HDB-DOS's do (some programs check), and `RUNM "NAME"` loads and starts
    machine code. DWRead waits half a minute for a byte.
  - It is DriveWire on the edition's Becker port (`$FF41`-`$FF42`, 1,000,000
    baud), with its checksum, four tries and a five-second wait for a
    sector (`src/dw.asm`). On any other edition, the bit-banger FujiNet one
    included, drives 4-7 are `?IO ERROR` at once and nothing is sent.
    `DSKINI 4` writes an empty directory without a format.
  - Not here: FujiDOS's network commands (`CONFIG`, `OPEN "I",#1,"N:..."`).
  - **Tested** in the emulator against FujiNet-PC, FujiNet's own firmware
    (2026-12-26): CONFIG, mounting a disk, `DIR 4`, `RUN`, and a program
    fetching web pages. On the board, programs load and run; the network has
    **not yet been tried there** with this ROM.

- **Big arrays.** A number array too big for the 64K goes out into the RAM
  past it: three `DIM A(12000)` arrays fit at once, with `MEM` unchanged.
  Each array can be up to 64 KB (about 13,000 numbers). On a CoCo 3 with
  2 MB there are 1.9 MB for them. `VARPTR` of such an element gives the
  5-byte cell it is copied into.
- **Comma fields** on the 40- and 80-column screens are 16 wide, like the
  32-column screen. Super Extended BASIC moves 15 spaces on each comma there.

Not here: `DLOAD` (Extended BASIC's serial download; the Nano has no
serial port). COCO2 NANO BASIC's own keywords (`DO`/`LOOP`, `WHILE`, `KEY`,
`WAIT`, `PLOT`, `RECT`, `BLIT`, `FLIP`) are left out too. With Microsoft's
crunching, any keyword is also found inside variable names (`DO` in `DOWN`,
`KEY` in `KEYS`), so new ones would break existing programs.

## How it is put together

At reset (`boot3.asm`) the GIME is set up and the ROM copied into the RAM
under it, a word at a time from a loop in low RAM. In ROM mode the GIME
takes reads of blocks `$3C-$3F` from the ROM and drops writes there. BASIC
then runs in all-RAM mode, as every CoCo 3 BASIC does. A warm reset finds
its copy still there.

| | |
|---|---|
| `$8000-$BFFF` | BASIC, with the `$A000` vectors: what a cartridge calls with this half under it in ROM mode |
| `$C000-$DFFF` | the disk system, RENUM, PRINT USING, PLAY |
| `$E000-$FDFF` | the 40/80-column screens, the graphics, the far memory, the banner; none of it may be in `$C000-$DFFF`, the window it maps other memory into |
| `$FE00-$FEED` | the constant page: the CoCo 3 state (HCOLOR at `$FE0A/$FE0B`, as Tandy's) |
| `$FEEE-$FEFF` | the 6809's vectors, a `JMP` each to page 1's |

The memory map is Disk BASIC's. The direct page and page 1 are as every
CoCo has them. The disk system's RAM is `$0600-$0DFF` (the random-file
record buffers at `$0D00`), the graphics pages start at `$0E00`, and
programs at `$2601`. The 40/80-column screen is at physical `$6C000` and
the HSCREEN at `$60000`, where Tandy's keep them. HBUFF buffers are in block
`$35`.

## Cartridges and machine-code programs

A cartridge starts itself through the CART FIRQ, as on a CoCo 3. The
machine goes back to ROM mode with the 16K + 16K map, the disk system's hooks
undone, and jumps to `$C000`. One that begins `DK` and is not a DOS
(Downland) is started at `$C002` at a cold start instead, as Color BASIC
does it. CoCo 3 cartridges (Rampage, RAD Warrior, GFL Football II) and those
for both machines (Silpheed) take their CoCo 3 side.

Programs written for Tandy's ROMs do more than call the `$A000` vectors:
EDTASM+, Shooting Gallery and Popcorn `JSR $A928` to clear the screen,
Color Baseball turns the sound on at `$A976`, and every `USR` routine ever
printed in a magazine calls `$B3ED` and `$B4F4`. So this BASIC keeps a jump
at each of the well-known addresses, to its own routine taking and giving
the registers as Microsoft's did (`src/mscompat.asm`):

| | |
|---|---|
| `$8C1B` | the reset vector, as a CoCo 3's: `PEEK(&HFFFE)=140` finds a CoCo 3 |
| `$A171` `$A176` `$A1B1` `$A1C1` | console in, a key with the cursor, POLCAT |
| `$A282` `$A30A` `$A928` `$B958` `$B99C` `$BDCC` | a character out, on the screen, CLS, a new line, a message from X+1, D as a number |
| `$A390` | a line from the keyboard |
| `$A70B` `$A77C` `$A7D8` `$A7F4` | the cassette: BLKIN, CSRDON, WRTLDR, BLKOUT |
| `$A951` `$A974` `$A976` `$A9A2` | a tone, the sound off and on, its source |
| `$A9DE` | the joysticks |
| `$B26D` `$B3ED` `$B4F4` `$B70B` | a comma, FPA0 to D and back (USR), an expression to B |
| `$A91C` `$AE75` | CLS in colour B, RUN |
| `$D93F` `$D941` | the addresses of DWRead and DWWrite, as HDB-DOS has them |
| `$F09D` | HPRINT's font, `$20`-`$7F`, 8 bytes each |
| `$F643` `$F6B8` `$F8E7` `$F8F7` | WIDTH B, CLS B, the cursor to column A row B (40 and 80 columns) |
| `$C000` | `DK`, and at `$C004` and `$C006` DSKCON's address and its parameters' (`$00EA`), as Disk BASIC has them, for programs that work the drives themselves; also at `$D66C` and `$D75F` |

`src/pins.asm` lists them; `tools/relax.py` puts each in at its address
after laying the ROM out, between two routines, the gap before it filled.
What is not there: the places inside BASIC's interpreter that a BASIC
extension such as Handyman hooks into. Those are Microsoft's code itself.

## Testing

`make test` runs four suites on `tools/cocomini3`, a headless CoCo 3 (built
from XRoar's 6809, as `cocomini` is). Each runs the same thing on **your own
Tandy ROMs** in `../roms` (`coco3.rom`, `Disk21.bin`; not in the
repository) and on this one, as a black box:

- `tools/runtests.sh` types each `tests/*.bas` into both; the screens must
  match (38 tests, `mscall` and `dskcon` calling the entry points above from
  machine code; a few `#GOLD` ones are checked against their `.out`, where
  ours is the more accurate, e.g. `LOG(1)` is exactly 0).
- `tools/gfxtests.sh` draws with both; the PMODE pages and the HSCREEN must
  be **the same bytes** (29 checks). CIRCLE is left out: Extended BASIC draws
  a coarser polygon.
- `tools/disktests.sh` runs the disk system (56 checks). Tandy's Disk BASIC
  reads the disks this BASIC writes, and the other way round. A random file
  written by both comes out the same on the disk.
- `tools/carttests.sh` starts every cartridge image it finds (`../cart`,
  `../COCO3Only/Carts`, `../Coco2&3/cart`; not in the repository) on both.
  Each must start; most give the very same picture after 8 seconds, the
  rest differ only by where the game's animation has got to.

Also `tools/tokcheck.sh FILE` (all 166 keywords crunch to the same bytes as
Tandy's) and `tools/xsnap.sh` (boots the ROM on XRoar's CoCo 3 and prints
the screen). `COCOMINI_CALLS=1 tools/cocomini3 -c CART ../roms/coco3.rom`
lists the places in the ROM a cartridge calls, to check a new one against
`src/pins.asm`.
