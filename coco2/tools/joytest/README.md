# Joystick test disk

`JOYTEST.DSK` holds one Color BASIC program that shows both joystick ports
live. Copy the disk into the card's `DISKS` folder, mount it in drive 0 and:

```basic
RUN"JOYTEST"
```

![the test running](joytest_screen.png)

For each port — the right (JK1) and the left (JK2):

| On screen | What it tells you |
|---|---|
| The box and its dot | where the stick is; the dot turns white while that port's fire button is held |
| `X` and `Y` | each axis as `JOYSTK` reads it, 0 to 63, centre 32 |
| The line under them | the lowest and highest each axis has reached: a stick that cannot reach an end shows it |
| `FIRE` | `UP` or `DOWN`, and how many times the button has gone down; one that bounces counts more than once a press |

**CLEAR** starts the lowest/highest and the counts again; **BREAK** stops it.

It is plain Color BASIC, saved as an ASCII program, so it runs on a real
CoCo 1 or 2 with Disk BASIC as well as on the CoCo Nano — the same stick on
both is a fair comparison. The buttons are read as games read them: every
keyboard column high (`POKE 65282,255`), then `PEEK(65280)`, bit 0 low for
the right port's button and bit 1 for the left's.

## Making it

```bash
python3 tools/joytest/make_joytest.py    # JOYTEST.DSK (tools/dsk.py writes the disk)
python3 tools/joytest/test_joytest.py    # runs it in cocomini and checks the screen
```

The test runs the disk on Microsoft's Disk Extended Color BASIC in
`nanobasic/tools/cocomini` (your own ROMs in `nanobasic/build`, as the games' tests
need), moves the sticks and presses the buttons from outside, and reads the
CoCo's text screen back: the dots, the readings, the lowest and highest, the
button states and counts, CLEAR, and that nothing runs off the end of a row.
It also saves `joytest_screen.png`.
