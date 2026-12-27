# Nano diagnostics disk

`NANODIAG.DSK` tests the parts of the CoCo Nano a program uses. Copy it into
the card's `DISKS` folder, mount it in drive 0 and:

```basic
RUN"DIAG"
```

A menu, and four tests, each a BASIC program of its own that comes back to
the menu with **X**:

| | Test | What it does |
|---|---|---|
| 1 | **Joysticks** (`JOYTEST.BAS`) | both ports live: a dot that follows each stick (white while its button is held), each axis 0–63 with the lowest and highest it has reached, each button's state and its presses (a bouncing button counts more than once). CLEAR starts them again |
| 2 | **Extended memory** (`XMEM.BAS`, `DIAGML.BIN`) | all 1 MB at `$FF50`–`$FF53` written and read back twice — each byte its address's three bytes XORed, then the same flipped, so every data bit is tried both ways and an address line stuck or shorted shows — then 4096 addresses at random, each set in all three address registers. About a minute at double speed, with a row of progress blocks for each pass (blue written, green read back right, red wrong). It reports how many bytes were wrong and the first one: where, what it held, what it should have held, in which pass. **S** runs it with one wrong byte put in on purpose, `$FA` at `$5A5A5`, and says whether the test found it |
| 3 | **Graphics** (`GRAPHICS.BAS`) | eight screens, each named first: the character set, normal and inverse, and lower case; SG4's eight colours, named, and its sixteen block shapes in each; PMODE 0, 1, 2 and 3, with **SPACE** for the other colour set; PMODE 4 in the white set, with fine lines, a one-pixel check and two stripes in the two artifact colours |
| 4 | **Sound** (`SOUND.BAS`, `DIAGML.BIN`) | a scale over three octaves on `PLAY`; `SOUND` from 1 to 241; a 440 Hz square wave on the 6-bit DAC at levels 4, 8, 16 and 31, each twice as loud as the one before; the same tone on the single-bit sound. ENTER plays all four, 1–4 one of them |

It is Color BASIC and Extended Color BASIC (`PMODE`, `PLAY`, `HEX$`), saved
as ASCII programs, so it wants Microsoft's Disk Extended Color BASIC. On a
real CoCo 1 or 2 everything but the memory test runs too (that one says there
is no extended memory), which makes it a fair comparison.

The machine code, `diagml.asm`, sits at `$7000` (the programs `CLEAR
200,&H6FFF` first), with its results and settings in a block at `$7F00` that
the BASIC PEEKs and POKEs:

| `$7F00` + | |
|---|---|
| 0 | result: 0 passed, 1 no extended memory, 2 wrong bytes |
| 1–2 | how many wrong (stops at 65535) |
| 3–5 | the first wrong one's address, bits 19–16, 15–8, 7–0 |
| 6, 7 | what it should have held, what it held |
| 8 | in which pass (1, 2, or 3 the random one) |
| 9 | set: put one wrong byte in on purpose |
| `$10`–`$15` | the tone: DAC or single-bit, the level, the half-period's delay, how many half-periods |

`EXEC &H7000` runs the memory test, `EXEC &H7003` the tone. Both run with
interrupts off and put the PIAs, the direct page and the 6809's speed back.

## Making it

```bash
python3 tools/nanodiag/make_nanodiag.py    # NANODIAG.DSK (needs lwasm; tools/dsk.py writes the disk)
python3 tools/nanodiag/test_nanodiag.py    # runs it in cocomini and checks it
```

The test runs the disk on Microsoft's Disk Extended Color BASIC in
`nanobasic/tools/cocomini` (your own ROMs in `nanobasic/build`), from the keyboard as
a user would:

- the menu, and every test there and back with X;
- the memory test with cocomini's extended memory (`-X`): it passes, every
  progress block green; the self-check reports exactly one wrong byte, at
  `$5A5A5`, `$FA` for `$05`, in pass 1, and bank 5's block red; and without
  `-X`, that there is none;
- every graphics screen, captioned, and the colours it draws read off the
  picture: SG4's eight in order, PMODE 1 in both colour sets, PMODE 3,
  PMODE 4's two artifact colours (the pictures are saved as
  `build/graphics_N.png`);
- the sound, recorded through cocomini's audio output: five tones, each
  440 Hz and 0.7 s, the DAC's four each louder than the one before.
