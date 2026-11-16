#!/usr/bin/env python3
"""Check the board's connections against sources that are NOT build_pcb.py.

build_pcb.py writes netlist.json from its own NETS table, and check_pcb.py and
the Gerber check in make_fab.sh prove the copper matches that table.  None of
them can tell whether the table itself is right.  This does, pin by pin:

  * Tang Nano 20K: each pad -> the pin label Sipeed prints on the module
    (datasheet v1.3 p.5, header A from the USB-C end: 73 74 75 85 77 ...;
    header B: 5V GND 76 80 ...) -> the FPGA port constrained on that pin in
    constraints/coco2.cst -> the net the port needs.
  * Raspberry Pi Pico: pin 1 GP0 (UART0 TX), pin 40 VBUS, and its eight GND
    pins, from the Pico datasheet pinout.
  * MCP3008: CH0-CH7 on 1-8, DGND 9, CS 10, DIN 11, DOUT 12, CLK 13, AGND 14,
    VREF 15, VDD 16, from the Microchip datasheet.
  * the drill file: the Nano's two header rows 20.32 mm apart, the Pico's
    17.78 mm, the DIP socket's 7.62 mm, all on 2.54 mm pitch.

    python3 check_pins.py        (make_fab.sh runs it)
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
net = {}
for n, mem in json.load(open(os.path.join(HERE, "netlist.json"))).items():
    for r, p in mem:
        net[(r, str(p))] = n
fails = []
def want(ref, pad, n, why):
    got = net.get((ref, str(pad)))
    if got != n:
        fails.append("%s pad %s: want %s (%s), board has %s" % (ref, pad, n, why, got))

# --- Tang Nano: Sipeed's labels, then the constraints --------------------------
HDR_A = "73 74 75 85 77 15 16 27 28 25 26 29 30 31 17 20 19 18 3V3 GND".split()
HDR_B = "5V GND 76 80 42 41 56 54 51 48 55 49 86 79 GND 3V3 72 71 53 52".split()
label = {str(i + 1): HDR_A[i] for i in range(20)}
label.update({str(i + 21): HDR_B[i] for i in range(20)})
cst = open(os.path.join(HERE, "..", "..", "coco2", "constraints", "coco2.cst")).read()
port_at = {pin: port for port, pin in re.findall(r'^IO_LOC\s+"([^"]+)"\s+(\d+)', cst, re.M)}
PORT_NET = {"adc_cs_n": "ADC_CS", "adc_sclk": "ADC_CLK", "adc_mosi": "ADC_DIN",
            "adc_miso": "ADC_DOUT", "kbd_serial": "KBD_TX", "joy_btn_right_n": "FIRE_R",
            "joy_btn_left_n": "FIRE_L", "joy_btn2_right_n": "FIRE2_R", "joy_btn2_left_n": "FIRE2_L", "btn_reset_n": "RESET_N", "audio_pwm": "AUD_RAW",
            "sd2_cs": "SD_CS", "sd2_mosi": "SD_MOSI", "sd2_clk": "SD_SCK", "sd2_miso": "SD_MISO",
            "btn_vid_n": "VID_BTN_N"}
used = set()
for pad, lab in label.items():
    n = net.get(("U1", pad))
    if lab == "GND":
        if n is not None: want("U1", pad, "GND", "Sipeed label GND")
        continue
    if lab == "3V3":
        if n is not None: want("U1", pad, "+3V3", "Sipeed label 3V3")
        continue
    if lab == "5V":
        want("U1", pad, "+5V", "Sipeed label 5V feeds the Pico and the SD module")
        continue
    port = port_at.get(lab)
    if port in PORT_NET:
        want("U1", pad, PORT_NET[port], "pin %s is %s in coco2.cst" % (lab, port))
        used.add(port)
    elif n is not None:
        fails.append("U1 pad %s (pin %s) is on %s but coco2.cst puts %s there" % (pad, lab, n, port))
for port in PORT_NET:
    if port not in used:
        fails.append("%s is constrained in coco2.cst but reaches no board pad" % port)
if not any(net.get(("U1", p)) == "GND" for p in label if label[p] == "GND"):
    fails.append("no Nano GND pad is connected")
if not any(net.get(("U1", p)) == "+3V3" for p in label if label[p] == "3V3"):
    fails.append("no Nano 3V3 pad is connected")

# --- Pico ------------------------------------------------------------------------
want("U2", 1, "KBD_TX", "GP0, UART0 TX")
want("U2", 40, "+5V", "VBUS")
for p in (3, 8, 13, 18, 23, 28, 33, 38):
    want("U2", p, "GND", "Pico GND pin")
for p in range(1, 41):
    if p not in (1, 40, 3, 8, 13, 18, 23, 28, 33, 38) and ("U2", str(p)) in net:
        fails.append("Pico pin %d is on %s and should be unused" % (p, net[("U2", str(p))]))

# --- MCP3008 -------------------------------------------------------------------
for p, n, why in ((1, "JOY1_X", "CH0"), (2, "JOY1_Y", "CH1"), (3, "JOY2_X", "CH2"),
                  (4, "JOY2_Y", "CH3"), (5, "GND", "CH4 unused"), (6, "GND", "CH5 unused"),
                  (7, "GND", "CH6 unused"), (8, "GND", "CH7 unused"), (9, "GND", "DGND"),
                  (10, "ADC_CS", "CS/SHDN"), (11, "ADC_DIN", "DIN"), (12, "ADC_DOUT", "DOUT"),
                  (13, "ADC_CLK", "CLK"), (14, "GND", "AGND"), (15, "+3V3", "VREF"),
                  (16, "+3V3", "VDD")):
    want("U3", p, n, why)

# --- the joystick sockets: the owner's buzzed-out mapping, 2026-09-27 ---------
# square hole 1 power, 2 ground, 3 X; 4 fire, 5 Y; 8 (centre) fire 2; lugs ground
# 8 (centre, Tandy pin 6) is fire 2 on its own net, read as a CoCo 3 reads it
for ref, side, fire, fire2 in (("J1", "1", "FIRE_R", "FIRE2_R"), ("J2", "2", "FIRE_L", "FIRE2_L")):
    for p, n in (("1", "+3V3"), ("2", "GND"), ("3", "JOY%s_X" % side), ("4", fire),
                 ("5", "JOY%s_Y" % side), ("8", fire2), ("E1", "GND"), ("E2", "GND")):
        want(ref, p, n, "DIN hole %s" % p)
# --- the reset switch and its header, in parallel ---------------------------------
for ref in ("SW1", "J4"):
    want(ref, "1", "RESET_N", "reset"); want(ref, "2", "GND", "reset return")
for pad in ("23", "25"):          # FPGA 76, 42: the front S1/S2 of REV 6 before 2026-11-08
    want("U1", pad, None, "no front S1/S2")
# --- the DISPLAY button, to ground ------------------------------------------------
want("SW4", "1", "VID_BTN_N", "DISPLAY button"); want("SW4", "2", "GND", "DISPLAY return")
want("U1", "27", None, "FPGA 56: the old slide switch's PC throw, now free")
# --- the SD module, Adafruit 254: 5V 3V GND CLK DO DI CS CD on its pins 1-8 ------
# (3V is its regulator's output and CD its card-detect switch: both left open)
for p, n in (("1", "+5V"), ("2", None), ("3", "GND"), ("4", "SD_SCK"), ("5", "SD_MISO"),
             ("6", "SD_MOSI"), ("7", "SD_CS"), ("8", None)):
    want("J5", p, n, "Adafruit 254 pin %s" % p)

# --- hole spacing out of the drill file ------------------------------------------
drl = open(os.path.join(HERE, "fab", "coconanopcb-PTH.drl")).read()
tools = {m.group(1): float(m.group(2)) for m in re.finditer(r"^T(\d+)C([\d.]+)", drl, re.M)}
holes, cur = {}, None
for line in drl.splitlines():
    m = re.match(r"^T(\d+)$", line)
    if m: cur = m.group(1); continue
    m = re.match(r"^X([-\d.]+)Y([-\d.]+)", line)
    if m and cur: holes.setdefault(tools[cur], []).append((float(m.group(1)), float(m.group(2))))
geo = {f["ref"]: f for f in json.load(open(os.path.join(HERE, "board_geometry.json")))["footprints"]}
def rows(ref):
    xs = sorted(set(round(p["at"][0], 2) for p in geo[ref]["pads"]))
    ys = sorted(set(round(p["at"][1], 2) for p in geo[ref]["pads"]))
    return xs, ys
for ref, gap, name in (("U1", 20.32, "Tang Nano"), ("U2", 17.78, "Pico"), ("U3", 7.62, "DIP-16")):
    xs, ys = rows(ref)
    if ref == "U3":                      # the DIP is turned: its rows run east-west
        xs, ys = ys, xs
    cols = [x for x in xs if sum(1 for p in geo[ref]["pads"] if abs(p["at"][0 if ref != "U3" else 1] - x) < 0.01) > 4]
    if len(cols) != 2 or abs(cols[1] - cols[0] - gap) > 0.02:
        fails.append("%s rows %s, want %.2f mm apart" % (name, cols, gap))
    for c in cols:
        along = sorted(p["at"][1 if ref != "U3" else 0] for p in geo[ref]["pads"]
                       if abs(p["at"][0 if ref != "U3" else 1] - c) < 0.01)
        steps = {round(b - a, 2) for a, b in zip(along, along[1:])}
        if steps != {2.54}:
            fails.append("%s pitch %s, want 2.54" % (name, steps))
    # and the same columns really are drilled
    # board_geometry.json measures from the outside of the 0.1 mm edge line,
    # the drill file from the outline's centre: 0.05 mm apart, so compare
    # within 0.1 mm, and count 20 drilled holes on each column
    # (header holes only, 1.0 mm: a via or a switch peg can sit within 0.1 mm)
    if ref != "U3" and not all(sum(1 for d, pts in holes.items() if abs(d - 1.0) < 0.01
                                   for x, y in pts if abs(x - (c - 0.05)) < 0.1) == 20 for c in cols):
        fails.append("%s columns %s not found in the drill file" % (name, cols))

if fails:
    print("PIN CHECK FAILED:"); [print("  " + f) for f in fails]; sys.exit(1)
print("pins: Nano pads match Sipeed's labels and coco2.cst (%d FPGA signals), Pico and MCP3008 "
      "match their datasheets, J1/J2 match the buzzed-out DIN mapping, SW1 and J4 in parallel, the DISPLAY button and the SD module, "
      "header rows 20.32 / 17.78 / 7.62 mm on 2.54 pitch" % len(used))
