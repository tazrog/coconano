# SUPER COCO2 NANO BASIC

An original BASIC for the CoCo 2 Nano, in place of Tandy's Color, Extended
*and* Disk BASIC. MIT licence; none of Microsoft's or Tandy's code is in it.
It is the CoCo 3's [SUPER COCO NANO BASIC](../../coco3/basic/README.md)
without the part that needs the GIME chip.

```
SUPER COCO2 NANO BASIC 1.0
(C) 2026 THE COCO NANO PROJECT
64K RAM + 8192K XMEM
22836 BYTES FOR PROGRAMS
8411444 BYTES FREE IN ALL
OK
```

The manual, with lessons and every keyword, is
[`docs/SUPER_COCO2_NANO_BASIC_Manual.pdf`](../../docs/SUPER_COCO2_NANO_BASIC_Manual.pdf).

## Putting it on the card

Copy **both** files from `build/` into `/ROMS/COCO2`, and take every other ROM
out of that folder:

| File | Size | Where it runs |
|---|---|---|
| `COCOBAS.ROM` | 16384 bytes | `$8000`-`$BFFF` |
| `DSUPER.ROM` | 16128 bytes | `$C000`-`$FEFF` |

They are the two halves of one BASIC and must come from the same build. No new
firmware is needed. If the second half is missing, damaged or of another build,
BASIC says so at start-up: a `DECB11.ROM` left in the folder is the usual cause,
as the machine takes a file beginning with `D` for the disk ROM.

FujiNet needs the **FujiNet Fast** edition of the CoCo 2 firmware.

## What it has

- Color, Extended and Disk BASIC's language at the same token numbers:
  programs, tapes and disks are interchangeable with Tandy's.
- FujiNet's slots as drives 4-7, `DOS 4` for CONFIG, `DRIVE ON`/`DRIVE OFF`.
- Arrays too big for the 64K go to the extended memory by themselves;
  `LPEEK`/`LPOKE` reach any of its 8 MB (0-8388607).
- `ON ERR GOTO`, `ON BRK GOTO`, `ERNO`, `ERLIN`, `BUTTON`, block
  `IF ... THEN` / `ELSE` / `END IF`, and the line editor.

Not here: what the GIME does. `HSCREEN` and the rest of the `H` words,
`PALETTE`, `LOCATE` and `ATTR` keep their tokens, so a CoCo 3 program lists
correctly, but give `?SN ERROR`. `WIDTH 32` clears the screen; 40 and 80 give
`?FC ERROR`.

## Building and testing

```bash
make            # build/COCOBAS.ROM and build/DSUPER.ROM (lwasm, python3)
make test       # needs your own Tandy ROMs: see tools/runtests.sh
python3 tools/manual_examples.py [--write]   # the manual's programs
```

`tools/merge.py` takes the sources in `../../coco3/basic/src`, removes the
GIME's parts by exact match, and adds `src/`. **If a CoCo 3 source changes in
one of those places the build stops and names it**; correct the patch in
`merge.py`. `tools/split.py` cuts the result in two, and stamps and sums the
halves.

The second half lies partly at `$E000`-`$FEFF`, which the Nano holds in RAM.
It is summed at every reset; a program that used all 64K may have written over
it, and HARD RESET loads it again.

`tools/firmware_sim.py` runs the firmware's own SD loader
(`../src/sd/sd_store.v`) on a card with the two files, in either order.
