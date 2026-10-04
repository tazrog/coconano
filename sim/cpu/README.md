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
  `coco2_top` reads it: the last cycle of each instruction, an interrupt's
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
