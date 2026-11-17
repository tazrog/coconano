# The 6809 core and how it is checked

`src/cpu/cpu6809e.v` is the CoCo2 Nano's own MC6809E, written for this
project (GPL v3).  It replaced Greg Miller's `mc6809i.v`, which stays in
`src/cpu/` only as the reference these tests compare against -- it is not in
`build.tcl` and not in the bitstream.

## What it is

- **One state per bus cycle.**  Everything happens on `e_fall`, the machine's
  end-of-bus-cycle strobe from `sam.v`: the cycle on the bus finishes and the
  next one's address, R/W and data are set up.  The core runs on `pclk` alone;
  E and Q are not clocks.  (`mc6809i` clocked itself on E and Q, which is how
  the first-DIR NMI fault happened: see the 2026-09-30 note in `mc6809i.v`.)
- **Bus cycles are the data sheet's** -- MC6809E Figure 17, cycle-by-cycle
  performance, and Figures 6, 9 and 16 for RESET, interrupts and SYNC.  Every
  dummy cycle reads the address given there.
- **Interrupts, HALT and SYNC are timed as `mc6809i` timed them**, because the
  machine was calibrated against it (Dragonfire's colour-set split, `CSS_CYC0`
  in `mc6847.v`, is placed by when SYNC wakes).  The lines are sampled when Q
  falls (`q_fall`), pass two more stages at E's fall, and are acted on at the
  end of an opcode fetch.  Greg Miller measured that pipeline on a real part.
- **Undefined opcodes** -- and the page 2/3 forms of page 0 ones, the
  undefined indexed postbytes, and TFR/EXG with codes that do not exist --
  behave as hoglet67 and dfffffff measured on real chips, as XRoar models them.
- **LIC** is driven as `mc6809i` drove it, since the boot turbo in
  `coco3_top` reads it: the last cycle of each instruction, an interrupt's
  stacking and vector fetch, halted, and SYNC.

## The tests

| | |
|---|---|
| `lockstep.py` + `tb_lock.v` | random 64 KB images, both cores side by side, every bus cycle compared (address, R/W, written data, LIC) and every register at each opcode fetch, with IRQ, FIRQ, NMI and HALT toggled at random |
| `undef_test.py` | each undefined opcode, postbyte and register code on `cpu6809e` against XRoar's core: the writes it makes and the registers it leaves |
| `tb_cpu.v` | one core on a flat RAM, printing a trace in the same form as `ref6809` |
| `ref6809.c` | XRoar's `mc6809.c` as a bus-cycle oracle (see below) |

```bash
python3 sim/cpu/lockstep.py --seeds 768 --irq 0   --avoid known      --lic
python3 sim/cpu/lockstep.py --seeds 768 --irq 300 --avoid known+cwai --lic
python3 sim/cpu/lockstep.py --seeds 768 --irq 300 --avoid pages      --lic
python3 sim/cpu/undef_test.py
```

`--avoid` turns chosen byte values in the random image into NOP so a run gets
past the places the two cores are known to differ: `known` is the undefined
page 0 opcodes, the page prefixes and the three below; `pages` keeps the
prefixes; `known+cwai` also drops CWAI (see below).  A seed stops at its first
difference, which is reported by the instruction that was running and whether
that instruction is documented.

Results on 2026-10-03, 100 000 cycles a seed: **no documented instruction
differs** with the lines idle (768 seeds), and with interrupts toggling the
only differences left are the known ones below and an NMI edge landing in the
very cycle S is first changed after reset (`mc6809i` arms one cycle later).
`undef_test.py`: 122 of 122 undefined cases as XRoar.  On the board, firmware
20261003.02b -- the first built with this core -- boots BASIC, runs disks and
carts and was flashed as the release.

## Where the cores differ, and why `cpu6809e` is the one that is right

| | `mc6809i` | `cpu6809e` (and the data sheet / XRoar) |
|---|---|---|
| SEX | sets no flags | N and Z from the result |
| SWI, SWI2, SWI3 | reads PC+1 twice | once, then $FFFF (Figure 17 sheet 2) |
| CWAI, then NMI | never clears the NMI, takes it again at the handler's first fetch, for ever | takes it once |
| after RESET | no dead cycle after the vector | the dead cycle at $FFFF (Figure 6) |
| DAA's V | left as it was | bit 7 of the result XOR C, as hoglet67 measured (the data sheet says undefined) |
| undefined opcodes and postbytes | its own guesses | as measured on real chips |

And where XRoar is not followed: inherent TST is two cycles (XRoar has three),
and BSR/LBSR, 16-bit and D-offset indexed, and extended indirect read the
addresses Figure 17 gives for their dummy cycles where XRoar reads $FFFF.

One testbench trap, found here: a combinational read of a memory array
(`assign din = mem[addr]`) made iverilog evaluate `mc6809i`'s `always @(*)`
next-state block before the data arrived and never again, so it latched stale
bytes -- an `LDB [$2002]` read its pointer from $2000.  The benches register
the read on the clock, as the board's block RAM does.

## Building `ref6809`

It needs an XRoar source tree that has been configured (1.12.1 was used):

```bash
X=~/Downloads/xroar-1.12.1
gcc -O2 -w -I$X -I$X/src -I$X/portalib -o sim/cpu/ref6809 \
    sim/cpu/ref6809.c sim/cpu/ref_stubs.c $X/src/mc6809/mc6809.c $X/portalib/delegate.c
```

XRoar is GPL v3 or later, like this project; its source is not copied here.

## The 6309: `cpu6309e` and how it is checked

`src/cpu/cpu6309e.v` is an HD6309E for the CoCo 3's 6309 edition (`make
6309`).  It is `cpu6809e.v` extended, not rewritten: the same state per bus
cycle, the same interrupt pipeline, the same dummy-cycle addresses.  So in
emulation mode -- where every 6309 starts -- it runs every documented 6809
instruction exactly as `cpu6809e` does.  What it adds is listed in its header:
E, F, W, Q, V and MD; native mode's cycle counts, and E and F stacked; the new
instructions, the indexed modes on W and the E/F/W offsets, TFR/EXG by the
6309's rules, and the traps through $FFF0.  It has no LIC: `FETCH` marks the
opcode fetches, which is what `coco3_top`'s boot turbo used LIC for.

The reference is XRoar's `hd6309.c`, which follows Hitachi's data sheet,
hoglet67's measurements and Tim Lindner's fuzzing.

| | |
|---|---|
| `ref6309.c` + `build_ref6309.sh` | XRoar's HD6309 as a bus-cycle oracle, with every register printed at each instruction start |
| `tb6309.v` | `cpu6309e` on a flat RAM, printing the same trace |
| `lockstep6309.py` | random 64 KB images on both, every bus cycle and every register at every instruction compared, half the seeds started in native mode; LDMD in the random code switches modes as it goes |
| `lockstep6309.py --emu` + `tb_lock6309.v` | `cpu6309e` in emulation mode against `cpu6809e`, with IRQ, FIRQ, NMI and HALT toggling, on the documented 6809 opcodes |
| `test6309.py` | the 6309's own part of an interrupt, by result: E and F stacked and pulled in native mode and not in emulation, FIRQ with FM, all four TFMs broken into by an IRQ and finished, the traps and BITMD, SWI/SWI2/SWI3 |

```bash
sim/cpu/build_ref6309.sh                       # once
python3 sim/cpu/lockstep6309.py --seeds 1024 --cycles 50000
python3 sim/cpu/lockstep6309.py --emu --seeds 128 --cycles 50000
python3 sim/cpu/test6309.py
```

Where `cpu6309e` does not follow XRoar, on purpose:

| | XRoar | `cpu6309e` |
|---|---|---|
| inherent TST (TSTA, TSTE ...) | one cycle more | the data sheet's (`cpu6809e`'s), and one fewer in native mode |
| CWAI | two dead cycles before the stacking (in its 6809 too) | one, as `cpu6809e` |
| dummy cycles | some at $FFFF | the data sheet's addresses, as `cpu6809e` |
| when an interrupt is taken | its own sampling | `cpu6809e`'s, calibrated on mc6809i and Greg Miller's measurements: a cycle or so apart, and a pending one is taken at a trap or SWI handler's first fetch |
| NMI armed | by the instructions that load S | by any change to S, as `cpu6809e` |
| ADDR & co. with DP as a 16-bit source | DP:M, M an internal register hoglet67 found | DP:00 (M is not kept) |
| MULD's Z | sets N instead (a typo; `build_ref6309.sh` patches it to Z) | Z from the top 16 bits |

`lockstep6309.py` turns the opcodes 4D, 5D and 3C into NOP in its images so
runs get past the first two.  The interrupt ones are why interrupts are
checked against `cpu6809e` (`--emu`) and by `test6309.py`'s results, not
against XRoar cycle by cycle.

Results on 2026-11-16: against XRoar with the lines idle, every seed the
same but the self-modified CWAIs (random code writing a $3C and running it);
against `cpu6809e` with interrupts toggling, every difference one of the
6809's undefined forms the 6309 defines (indexed postbytes on W, E and F,
the register codes 6, 7 and C-F in TFR/EXG); `test6309.py` 22 of 22.
