#!/usr/bin/env bash
# Host-side tests for the gamepad descriptor parser.  Needs only cc.
set -e
cd "$(dirname "$0")"
python3 - <<'PY'
src = open('coco_kbd.c').read()
a = src.index('#define UP_GENERIC_DESKTOP')
b = src.index('// --- slots ---')
open('padcore.h', 'w').write(src[a:b])
PY
cc -O1 -Wall -Wno-unused-variable -o /tmp/coco_test_pad test_pad.c
/tmp/coco_test_pad
rm -f padcore.h /tmp/coco_test_pad

# The menu and shortcut key tables, cut out the same way.
python3 - <<'PY'
src = open('coco_kbd.c').read()
def cut(a, b):
    return src[src.index(a):src.index(b)]
open('keycore.h', 'w').write(
    cut('typedef struct { uint8_t usage; uint8_t bit; } menu_key_t;',
        '// --- current keyboard state')
    + cut('static uint8_t held[6];', 'static bool shift_down')
    + cut('static uint8_t menu_byte(void)', '// Every frame is the same shape'))
PY
cc -O1 -Wall -Wno-unused-variable -o /tmp/coco_test_keys test_keys.c
/tmp/coco_test_keys
rm -f keycore.h /tmp/coco_test_keys

# The typing logic: tables, frame builders and the "Typing" section.
python3 - <<'PY'
src = open('coco_kbd.c').read()
def cut(a, b):
    return src[src.index(a):src.index(b)]
open('typecore.h', 'w').write(
    cut('#define HOLD_MS', '// Every frame is the same shape')
    + cut('static void kbd_payloads', 'static void send_kbd_state'))
PY
cc -O1 -Wall -Wno-unused-variable -Wno-unused-function -o /tmp/coco_test_typing test_typing.c
/tmp/coco_test_typing
rm -f typecore.h /tmp/coco_test_typing

# The built-in key matrix (archived Full CoCo design): its scan, debounce and merge
# code and keymatrix.h, against simulated switches.
python3 - <<'PY'
src = open('coco_kbd.c').read()
def cut(a, b):
    return src[src.index(a):src.index(b)]
open('kmcore.h', 'w').write(cut('#define KM_SETTLE_US', 'static void kbd_update'))
open('tables.h', 'w').write(cut('static const int8_t NAT1[256]', '// --- modern layout')
    + cut('typedef struct { uint8_t usage; uint8_t bit; } menu_key_t;', '// --- current keyboard state'))
PY
cc -O1 -Wall -Wno-unused-variable -Wno-unused-function -o /tmp/coco_test_matrix test_matrix.c
/tmp/coco_test_matrix
rm -f kmcore.h tables.h /tmp/coco_test_matrix
