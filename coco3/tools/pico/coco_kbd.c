// ---------------------------------------------------------------------------
// coco_kbd.c -- USB keyboard and gamepad bridge for every machine the Tang
//               Nano 20K board runs -- the CoCo 2, the CoCo 3 and Nano09 --
//               on a Raspberry Pi Pico.
//
// ONE firmware for all three, so changing the board's machine never means
// changing the Pico's.  The link only goes one way, Pico to FPGA, so the Pico
// cannot ask which machine it is talking to; instead it sends what every one
// of them needs, each in a place the others never read:
//
//   * the CoCo 2's: the matrix frames, the menu and volume keys, and F8 and
//     Page Up/Down in byte 1 of 0xA8;
//   * the CoCo 3's own keys -- ALT, CTRL, F1, F2, and F5/F6 standing in for
//     the folder shortcuts -- in byte 2 of 0xA8, and its sticks' second
//     button in bits a CoCo 2 never reads (see send_pad_state);
//   * Nano09's: the keyboard's HID report as it is, in a frame of its own,
//     0xA9, which neither CoCo FPGA syncs on.
//
// This file is the one source.  The CoCo 3 and Nano09 projects keep no Pico
// firmware of their own any more (before 2026-10-20 each had a fork).
//
// It replaced the Pi Zero bridge without changing the wire protocol, so the
// FPGA cannot tell the two apart.
//
// Frame, 10 bytes at 115200 8N1, idle high:
//
//     sync | 8 payload | XOR of the payload
//
//   0xA5  natural CoCo layout -- the key does what the CoCo key in that
//         physical position does, so SHIFT-2 is a quote mark
//   0xA6  modern PC layout    -- the key does what is printed on it, so
//         SHIFT-2 is @, wherever the CoCo happens to keep it
//   0xA7  gamepad axes and buttons, sent only while a pad is attached
//   0xA8  the volume keys -- F9 mute, F10 down, F11 up -- and the folder
//         shortcuts in payload byte 0; F8, Page Up and Page Down in byte 1;
//         the CoCo 3's own keys in byte 2
//   0xA9  Nano09: the keyboard's state as an 8-byte HID boot report --
//         [0] modifier bitmap, [1] reserved, [2..7] up to six usages held
//
// For 0xA5/0xA6 the payload is seven bytes of the CoCo's 7x8 matrix -- bit n
// is matrix position row*8+column -- then one byte of menu keys.  Both layouts
// go out every refresh and the FPGA picks whichever the setting asks for.
//
// The FPGA holds the matrix and answers the PIA instantly, so nothing here has
// a real-time deadline: the CoCo scans all eight columns in about 15 us, which
// no USB stack could ever meet.  A frame goes out the moment the matrix
// changes, and every 10 ms regardless for the FPGA's 0.5 s watchdog.
//
// What goes into the matrix is not simply the keys held right now -- see
// "Typing" below.  Shift is decided per keystroke, the way a PC decides it.
//
// The Pi Zero read Linux evdev scancodes; TinyUSB gives USB HID usage codes
// instead, so the tables below are the same mapping retargeted -- they are not
// the Pi's numbers.  The same difference is why there is a report descriptor
// parser in here and the Pi's had none: evdev normalises every pad to
// ABS_X/ABS_Y and every keyboard to key codes, and raw USB does neither.
//
// Keyboards are read the way a PC reads them, in report protocol, through
// their own report descriptors, and every HID interface is polled whether
// anything here wants it or not.  Before 2026-10-24 only boot-protocol
// keyboard interfaces were read, switched into boot protocol, and the rest
// left unpolled.  It was changed for a Kisnt KN85's 2.4 GHz receiver, which
// linked for about a second the old way and then dropped.  A wireless or NKRO
// keyboard typically sends its keys with report IDs, or as a bitmap, or on an
// interface that is not the boot one, and its receiver may have five or more
// interfaces.
// ---------------------------------------------------------------------------

#include <stdint.h>
#include <string.h>
#include "pico/stdlib.h"
#include "hardware/uart.h"
#include "bsp/board.h"
#include "tusb.h"
#include "keymatrix.h"      // a built-in key matrix (idle on the CoCo Nano)

// Older TinyUSB does not define this.  The RP2040 has a single root hub port.
#ifndef BOARD_TUH_RHPORT
#define BOARD_TUH_RHPORT 0
#endif

// --- link to the FPGA -------------------------------------------------------
#define UART_ID     uart0
#define UART_TX_PIN 0            // Pico GP0 -> Tang Nano pin 31
#define BAUD        115200
#define REFRESH_MS  10           // FPGA drops the matrix after 500 ms of silence

// Typing.  Every keystroke is shown to the CoCo for at least HOLD_MS, with the
// Shift it was typed with; see "Typing" below for why and how these were
// measured.  HOLD_MS is also the most a keystroke can wait behind another
// that needs the opposite Shift.
// 2026-12-13: HOLD_MS 40 -> 20.  Dungeons of Daggorath, typed at speed,
// dragged behind the fingers: a repeated key could not start again until the
// last had its full 40 ms and GAP_MS up after it, and the strokes queued.  20
// is still past Color BASIC's ~15 ms (key, then SHIFT) and past one 60 Hz
// frame, for a game that reads the keyboard once a frame.  GAP_MS stays at
// 20 for the same frame: a key up for less than one could be missed, and a
// doubled letter would come out single.
#define HOLD_MS     20
#define GAP_MS      20           // the same key pressed again: up this long first
#define MAX_STROKES 16

// The board gives no other sign it is alive: the USB socket is the keyboard's,
// so it never enumerates on a PC, and a flashed Pico looks identical to a bare
// one.  The on-board LED says which state it is in.
#define LED_PIN     PICO_DEFAULT_LED_PIN
#define BLINK_SEARCH 150         // fast: running, no keyboard found
#define BLINK_READY  1000        // slow: keyboard attached and being read

// --- CoCo matrix positions --------------------------------------------------
#define POS_SHIFT   55

// HID usage -> matrix position, by physical position on the keyboard.
// HID usage -> matrix position PLUS ONE, so that a zero entry means "this key
// is not on a CoCo".  Storing the position directly would make every unmapped
// key -- F12, Tab, Caps Lock -- read as position 0, which is the @ key.
static const int8_t NAT1[256] = {
    // letters: HID 0x04..0x1D is a..z, matrix 1..26 (position 0 is @)
    [0x04] =  2, [0x05] =  3, [0x06] =  4, [0x07] =  5, [0x08] =  6,
    [0x09] =  7, [0x0A] =  8, [0x0B] =  9, [0x0C] =  10, [0x0D] = 11,
    [0x0E] = 12, [0x0F] = 13, [0x10] = 14, [0x11] = 15, [0x12] = 16,
    [0x13] = 17, [0x14] = 18, [0x15] = 19, [0x16] = 20, [0x17] = 21,
    [0x18] = 22, [0x19] = 23, [0x1A] = 24, [0x1B] = 25, [0x1C] = 26,
    [0x1D] = 27,
    // digits: 1..9 are 0x1E..0x26 and land at 33..41, 0 is 0x27 at 32.
    // 8 and 9 spill into the next matrix row, exactly as on a real CoCo.
    [0x1E] = 34, [0x1F] = 35, [0x20] = 36, [0x21] = 37, [0x22] = 38,
    [0x23] = 39, [0x24] = 40, [0x25] = 41, [0x26] = 42, [0x27] = 33,

    [0x28] = 49,   // Enter
    [0x58] = 49,   // keypad Enter
    [0x29] = 51,   // Esc      -> BREAK
    [0x2A] = 30,   // Backspace-> left arrow, which is how a CoCo backspaces
    [0x2C] = 32,   // Space
    [0x2D] = 46,   // -
    [0x2E] = 46,   // =  is SHIFT-- on a CoCo; the positional layout ignores that
    [0x33] = 44,   // ;
    [0x34] = 43,   // '  -> :   (a CoCo has : as an unshifted key)
    [0x35] =  1,   // `  -> @   (@ is unshifted on a CoCo)
    [0x36] = 45,   // ,
    [0x37] = 47,   // .
    [0x38] = 48,   // /
    [0x4A] = 50,   // Home     -> CLEAR
    [0x4F] = 31,   // Right
    [0x50] = 30,   // Left
    [0x51] = 29,   // Down
    [0x52] = 28,   // Up
};

// --- modern layout ----------------------------------------------------------
// What the PC key is printed with, unshifted and shifted.  Characters a CoCo
// cannot produce -- ^ _ ~ { } \ | -- are dropped rather than silently
// turned into something else.  [ and ] it can: SHIFT-DOWN and SHIFT-RIGHT.
typedef struct { uint8_t usage; char plain, shifted; } pc_key_t;
static const pc_key_t PC_KEY[] = {
    {0x1E,'1','!'}, {0x1F,'2','@'}, {0x20,'3','#'}, {0x21,'4','$'},
    {0x22,'5','%'}, {0x23,'6','^'}, {0x24,'7','&'}, {0x25,'8','*'},
    {0x26,'9','('}, {0x27,'0',')'},
    {0x2D,'-','_'}, {0x2E,'=','+'},
    {0x33,';',':'}, {0x34,'\'','"'},
    {0x36,',','<'}, {0x37,'.','>'}, {0x38,'/','?'},
    {0x35,'`','~'}, {0x31,'\\','|'}, {0x2F,'[','{'}, {0x30,']','}'},
};

// Which CoCo keystroke prints a character, and whether it needs SHIFT.
typedef struct { char ch; int8_t pos; bool shift; } char_key_t;
static const char_key_t CHAR_KEY[] = {
    {'0',32,false},{'1',33,false},{'2',34,false},{'3',35,false},{'4',36,false},
    {'5',37,false},{'6',38,false},{'7',39,false},{'8',40,false},{'9',41,false},
    {'!',33,true },{'"',34,true },{'#',35,true },{'$',36,true },{'%',37,true },
    {'&',38,true },{'\'',39,true},{'(',40,true },{')',41,true },
    {'@', 0,false},{':',42,false},{';',43,false},{',',44,false},
    {'-',45,false},{'.',46,false},{'/',47,false},
    {'*',42,true },{'+',43,true },{'<',44,true },{'=',45,true },
    {'>',46,true },{'?',47,true },
    {'[',28,true },{']',30,true },         // SHIFT-DOWN, SHIFT-RIGHT
};

// Keys that drive the on-screen menu rather than the CoCo.  These travel in
// their own byte: F12 has no place in the CoCo matrix, and Escape has to mean
// two different things depending on whether the menu is open -- which the FPGA
// decides, not us.  Sent as levels; the FPGA finds the edges.
typedef struct { uint8_t usage; uint8_t bit; } menu_key_t;
static const menu_key_t MENU_KEY[] = {
    {0x45,0},  // F12   open / close
    {0x52,1},  // Up
    {0x51,2},  // Down
    {0x28,3},  // Enter
    {0x58,3},  // keypad Enter
    {0x29,4},  // Esc
    {0x50,5},  // Left
    {0x4F,6},  // Right
    {0x3F,7},  // F6    in the TAPES list: rewind the tape on the deck
};

// Volume and the folder shortcuts: neither CoCo keys nor menu keys.  Their own
// frame because the menu byte had exactly one spare bit and these are seven,
// and because a new frame type is what lets an FPGA built before them ignore
// the frame instead of misreading something else.
static const menu_key_t EXTRA_KEY[] = {
    {0x42,0},  // F9    mute / un-mute
    {0x43,1},  // F10   volume down
    {0x44,2},  // F11   volume up
    {0x3A,3},  // F1    straight to CARTS
    {0x3B,4},  // F2    straight to DISKS
    {0x3C,5},  // F3    straight to TAPES
    {0x3D,6},  // F4    in either layout; the FPGA's: FujiDOS, drives off
    {0x2B,7},  // Tab   SETTINGS too, but only in the natural layout: in the
               //       modern one Tab is the right arrow (see stroke_down),
               //       and the FPGA, which knows the layout, ignores bit 7
};

// DISKS again on the Super key, which a hand finds without looking.  It is not
// on a CoCo keyboard and nothing here reads it otherwise -- only Shift is
// looked at, in shift_down() -- so binding it cannot take a keystroke away
// from the machine.  Modifiers arrive in the HID modifier bitmap, not the key
// array, so they need their own table: bit 0 is left Ctrl, 1 left Shift, 2
// left Alt, 3 left Super, and 4 to 7 the same on the right.
//
// Left Ctrl and left Alt used to open CARTS and TAPES the same way; they were
// dropped (2026-11-15), so Ctrl and Alt now do nothing on a CoCo 2.  Right Alt
// was always left alone: on a European layout AltGr types symbols, and those
// keystrokes belong to the machine.
typedef struct { uint8_t mask; uint8_t bit; } mod_key_t;
static const mod_key_t EXTRA_MOD[] = {
    {0x88,4},  // either Super  DISKS
};

// The four keys a CoCo 3 keyboard has and a CoCo 2's does not, and the two
// folder shortcuts that stand in for F1 and F2 once those are CoCo keys.
// Payload byte 2 of the 0xA8 frame, which neither the CoCo 2's FPGA (bytes 0
// and 1) nor Nano09's (it ignores 0xA8) reads.  It was byte 1 until the CoCo 2
// took that byte for F8 and Page Up/Down; the CoCo 3's FPGA moved with it.
//   bit 0 ALT (left Alt; AltGr is left out for the reason above)
//   bit 1 CTRL (either)   bit 2 F1   bit 3 F2
//   bit 4 F5, CARTS       bit 5 F6, DISKS
static const menu_key_t COCO3_KEY[] = {
    {0x3A,2},  // F1
    {0x3B,3},  // F2
    {0x3E,4},  // F5
    {0x3F,5},  // F6
};
static const mod_key_t COCO3_MOD[] = {
    {0x04,0},  // left Alt     ALT
    {0x11,1},  // either Ctrl  CTRL
};

// --- current keyboard state -------------------------------------------------
static uint8_t held[6];        // HID usages currently down, 0 = empty
static uint8_t modifiers;      // HID modifier bitmap
static bool    kbd_present;    // a keyboard is mounted

static bool is_held(uint8_t usage) {
    for (int i = 0; i < 6; i++) if (held[i] == usage) return true;
    return false;
}
static bool shift_down(void) { return (modifiers & 0x22) != 0; }  // L or R shift

static const char_key_t *char_key(char c) {
    for (unsigned i = 0; i < sizeof CHAR_KEY / sizeof *CHAR_KEY; i++)
        if (CHAR_KEY[i].ch == c) return &CHAR_KEY[i];
    return NULL;
}
static const pc_key_t *pc_key(uint8_t usage) {
    for (unsigned i = 0; i < sizeof PC_KEY / sizeof *PC_KEY; i++)
        if (PC_KEY[i].usage == usage) return &PC_KEY[i];
    return NULL;
}

// --- frame building ---------------------------------------------------------
static void put_bit(uint8_t *m, int pos) { if (pos >= 0) m[pos >> 3] |= 1u << (pos & 7); }

// -1 when the key has no CoCo equivalent
static int nat_pos(uint8_t usage) { return NAT1[usage] ? NAT1[usage] - 1 : -1; }

// ---------------------------------------------------------------------------
// Typing
//
// This used to send the keys held at each 10 ms tick, with SHIFT wherever the
// Shift key happened to be at that tick.  Fast typing lost the Shift: Color
// BASIC -- measured on its own ROM in sim/coco_tb.py -- needs a key down about
// 10 ms before it takes it, and Shift still down some 5 ms after that, because
// it reads SHIFT separately once it has found the key.  A quick Shift-2
// released within a few milliseconds of the 2 therefore came out as 2, and
// if both changes fell inside one 10 ms tick the CoCo never saw Shift and the
// 2 together at all.
//
// A PC does not have that problem because it decides Shift once, at the
// instant the key goes down.  So this does too:
//
//   * each key press becomes a stroke, carrying the Shift state of the USB
//     report the key first appeared in;
//   * a stroke is shown for at least HOLD_MS, even if the key was only
//     tapped, and SHIFT follows that stroke's own Shift while it is new --
//     after that, SHIFT goes back to the live key, so a game that reads
//     Shift held with an arrow still sees it;
//   * a stroke that needs the opposite Shift from one still new waits until
//     that one has had its HOLD_MS, and one on the same CoCo key waits until
//     the key has been up for GAP_MS, so a doubled letter is two presses.
//
// Nothing waits unless typing is fast enough to overlap, and then by HOLD_MS
// (20 ms) at most.  Both layouts are worked out from the same strokes, [0] natural and
// [1] modern, because both frames go out and the FPGA picks.
// ---------------------------------------------------------------------------
typedef struct {
    uint8_t  usage;
    bool     started, released;
    uint32_t start;         // when it went into the matrix
    int8_t   pos[2];        // CoCo position, -1 = nothing on a CoCo
    int8_t   shift[2];      // the SHIFT the CoCo must see with it
    bool     sym;           // modern: a symbol, so SHIFT is the CoCo's, not the PC's
} stroke_t;

static stroke_t strokes[MAX_STROKES];
static int      n_strokes;
static uint32_t last_off[2][56];    // when each position last left the matrix
static uint8_t  prev_keys[6];

static bool in_list(const uint8_t *l, uint8_t u) {
    for (int i = 0; i < 6; i++) if (l[i] == u) return true;
    return false;
}

static void typing_reset(uint32_t now) {
    n_strokes = 0;
    memset(prev_keys, 0, sizeof prev_keys);
    for (int l = 0; l < 2; l++)
        for (int p = 0; p < 56; p++) last_off[l][p] = now - GAP_MS;
}

static void stroke_drop(int i, uint32_t now) {
    if (strokes[i].started)
        for (int l = 0; l < 2; l++)
            if (strokes[i].pos[l] >= 0) last_off[l][strokes[i].pos[l]] = now;
    memmove(&strokes[i], &strokes[i + 1], (size_t)(n_strokes - i - 1) * sizeof *strokes);
    n_strokes--;
}

static void stroke_down(uint8_t u, bool shift, uint32_t now) {
    stroke_t k;
    memset(&k, 0, sizeof k);
    k.usage    = u;
    k.pos[0]   = (int8_t)nat_pos(u);
    k.shift[0] = shift;
    const pc_key_t *p = pc_key(u);
    if (p) {
        // What is printed on the key, with the Shift it was typed with, and
        // then whichever CoCo keystroke prints that.
        const char_key_t *t = char_key(shift ? p->shifted : p->plain);
        k.pos[1]   = t ? t->pos : -1;
        k.shift[1] = t ? t->shift : 0;
        k.sym      = true;
    } else {
        // Tab is the right arrow in the modern layout -- the CoCo's own tab,
        // which moves the cursor on a space in the line editor -- and only
        // there: in the natural layout it stays a SETTINGS shortcut.
        k.pos[1]   = (u == 0x2B) ? (int8_t)nat_pos(0x4F) : k.pos[0];
        k.shift[1] = shift;
    }
    if (k.pos[0] < 0 && k.pos[1] < 0) return;       // F12, ... not CoCo keys
    if (n_strokes == MAX_STROKES) stroke_drop(0, now);
    strokes[n_strokes++] = k;
}

static void stroke_up(uint8_t u) {
    for (int i = 0; i < n_strokes; i++)
        if (strokes[i].usage == u && !strokes[i].released) {
            strokes[i].released = true;
            return;
        }
}

// One keyboard report in boot form, whatever shape the keyboard sent it in.
static void typing_report(const uint8_t *report, uint32_t now) {
    const uint8_t *keys = &report[2];
    // Too many keys at once: the keyboard fills every slot with ErrorRollOver
    // and says nothing about which are down.  Keep the last real state, as a
    // PC does, rather than reading it as every key let go.
    for (int i = 0; i < 6; i++) if (keys[i] == 0x01) return;

    bool shift = (report[0] & 0x22) != 0;
    for (int i = 0; i < 6; i++)
        if (prev_keys[i] >= 4 && !in_list(keys, prev_keys[i])) stroke_up(prev_keys[i]);
    for (int i = 0; i < 6; i++)
        if (keys[i] >= 4 && !in_list(prev_keys, keys[i])) stroke_down(keys[i], shift, now);
    memcpy(prev_keys, keys, 6);
    modifiers = report[0];
    memcpy(held, keys, 6);
}

static bool stroke_can_start(int i, uint32_t now) {
    const stroke_t *k = &strokes[i];
    for (int l = 0; l < 2; l++) {
        if (k->pos[l] < 0) continue;
        if (now - last_off[l][k->pos[l]] < GAP_MS) return false;
        for (int j = 0; j < n_strokes; j++) {
            const stroke_t *o = &strokes[j];
            if (j == i || !o->started || o->pos[l] < 0) continue;
            if (o->pos[l] == k->pos[l]) return false;
            if (now - o->start < HOLD_MS && o->shift[l] != k->shift[l]) return false;
        }
    }
    return true;
}

static void typing_tick(uint32_t now) {
    for (int i = 0; i < n_strokes; ) {
        const stroke_t *s = &strokes[i];
        if (s->started && s->released && now - s->start >= HOLD_MS) stroke_drop(i, now);
        else i++;
    }
    // In order: a stroke never overtakes one typed before it.
    for (int i = 0; i < n_strokes; i++) {
        if (strokes[i].started) continue;
        if (!stroke_can_start(i, now)) break;
        strokes[i].started = true;
        strokes[i].start   = now;
    }
}

// l = 0 natural, 1 modern
static void typed_matrix(uint8_t *m, int l, uint32_t now) {
    const stroke_t *young = NULL;       // the newest stroke still inside HOLD_MS
    int want = -1;                      // modern: -1 undecided, 0 no shift, 1 shift
    for (int i = 0; i < n_strokes; i++) {
        const stroke_t *s = &strokes[i];
        if (!s->started || s->pos[l] < 0) continue;
        put_bit(m, s->pos[l]);
        if (now - s->start < HOLD_MS && (!young || s->start >= young->start)) young = s;
        // Held past its HOLD_MS, a symbol still needs its own SHIFT: if any
        // needs it, it goes down; one that must not have it wins only when
        // nothing else asked.
        if (l == 1 && s->sym) {
            if (s->shift[1])      want = 1;
            else if (want == -1)  want = 0;
        }
    }
    bool sh = young ? young->shift[l] != 0
            : want != -1 ? want == 1
            : shift_down();
    if (sh) put_bit(m, POS_SHIFT);
}

static uint8_t menu_byte(void) {
    uint8_t b = 0;
    for (unsigned i = 0; i < sizeof MENU_KEY / sizeof *MENU_KEY; i++)
        if (is_held(MENU_KEY[i].usage)) b |= 1u << MENU_KEY[i].bit;
    return b;
}

static uint8_t extra_byte(void) {
    uint8_t b = 0;
    for (unsigned i = 0; i < sizeof EXTRA_KEY / sizeof *EXTRA_KEY; i++)
        if (is_held(EXTRA_KEY[i].usage)) b |= 1u << EXTRA_KEY[i].bit;
    for (unsigned i = 0; i < sizeof EXTRA_MOD / sizeof *EXTRA_MOD; i++)
        if (modifiers & EXTRA_MOD[i].mask) b |= 1u << EXTRA_MOD[i].bit;
    return b;
}

// The 0xA8 frame's second byte, the FPGA's extra_keys[10:8]: bit 0 is F8, in
// TAPES the tape wound on past its last recording; bits 1 and 2 are Page Up
// and Page Down, a page of the menu's list.  The other bits are spare.
static uint8_t extra2_byte(void) {
    return (is_held(0x41) ? 1u : 0u)
         | (is_held(0x4B) ? 2u : 0u)
         | (is_held(0x4E) ? 4u : 0u);
}

static uint8_t coco3_byte(void) {
    uint8_t b = 0;
    for (unsigned i = 0; i < sizeof COCO3_KEY / sizeof *COCO3_KEY; i++)
        if (is_held(COCO3_KEY[i].usage)) b |= 1u << COCO3_KEY[i].bit;
    for (unsigned i = 0; i < sizeof COCO3_MOD / sizeof *COCO3_MOD; i++)
        if (modifiers & COCO3_MOD[i].mask) b |= 1u << COCO3_MOD[i].bit;
    return b;
}

// Every frame is the same shape -- sync, eight payload bytes, XOR -- so the
// keyboard and the gamepad share one sender.
static void send_payload(uint8_t sync, const uint8_t *payload8) {
    uint8_t f[10];
    f[0] = sync;
    memcpy(&f[1], payload8, 8);
    uint8_t csum = 0;
    for (int i = 1; i <= 8; i++) csum ^= f[i];
    f[9] = csum;
    uart_write_blocking(UART_ID, f, sizeof f);
}

// The four keyboard payloads, 0xA5, 0xA6, 0xA8 and 0xA9, back to back.
static void kbd_payloads(uint8_t f[32], uint32_t now) {
    memset(f, 0, 32);
    typed_matrix(&f[0], 0, now);
    typed_matrix(&f[8], 1, now);
    f[7] = f[15] = menu_byte();
    // Byte 0, not byte 7: the bridge shifts the first payload byte into the
    // bottom of its register, which is where `extra_keys` is taken from.
    f[16] = extra_byte();
    f[17] = extra2_byte();
    f[18] = coco3_byte();
    // Nano09 does its own typing: the keyboard exactly as the host reported it
    f[24] = modifiers;
    memcpy(&f[26], held, 6);
}

static void send_kbd_state(const uint8_t f[32]) {
    send_payload(0xA5, &f[0]);
    send_payload(0xA6, &f[8]);
    send_payload(0xA8, &f[16]);
    send_payload(0xA9, &f[24]);
}

// ---------------------------------------------------------------------------
// Gamepads
//
// The Pi Zero had Linux doing the hard part: evdev normalises every pad in the
// world to ABS_X/ABS_Y no matter how it encodes them internally.  Raw TinyUSB
// gives no such thing -- only the bytes the pad sends -- so the report
// descriptor has to be parsed to find out where the axes and buttons live.
//
// That is what the walker below does.  It tracks the HID global and local item
// state and, for every field of every input report, records the bit offset of
// the ones worth having: X, Y, a second stick, the hat switch and the button
// block.  Anything it cannot find is simply absent, and that axis reads centred
// rather than reading garbage.
//
// A pad is recognised by its top-level application usage being Joystick or
// Gamepad, not by having axes: a mouse has axes and buttons too, and one that
// started driving the joystick port would be an unpleasant surprise.
// ---------------------------------------------------------------------------

#define UP_GENERIC_DESKTOP  0x01
#define UP_BUTTON           0x09
#define US_JOYSTICK         0x04
#define US_GAMEPAD          0x05
#define US_X                0x30
#define US_Y                0x31
#define US_Z                0x32
#define US_RX               0x33
#define US_RY               0x34
#define US_RZ               0x35
#define US_HAT              0x39

#define MAX_PADS 2

typedef struct {
    bool     valid;
    uint8_t  rid;          // report ID this field lives in, 0 = unnumbered
    uint16_t bit_off;      // bit offset within the report, after any ID byte
    uint8_t  bit_size;
    int32_t  lmin, lmax;   // for the button block, lmax is the button count
} field_t;

typedef struct {
    bool    used;
    uint8_t dev, inst;
    bool    numbered;                  // reports carry a leading report ID
    field_t x, y, sx, sy, hat, btn;    // sx/sy are the second stick
    uint8_t ax, ay, asx, asy;          // live values, 0..63
    bool    fire;          // any button: the one fire button a CoCo 2 has
    bool    fire1;         // any button but the second: a CoCo 3 stick's button 1
    bool    fire2;         // the second button (B on most pads): its button 2
} pad_t;

static pad_t pads[MAX_PADS];

// Keyboards in report protocol.  A keyboard's report descriptor says where
// its keys are, in one of two shapes or both: an array of usages, the boot
// report's six bytes or something like them, and a bitmap with one bit per
// key, which is how an NKRO keyboard gets past six.  The modifiers are a
// bitmap of usages E0-E7.  Every field is decoded the same way and all of
// them are merged into one boot report, which is what typing_report and
// Nano09's 0xA9 frame take.
#define UP_KEYBOARD         0x07
#define US_KEYBOARD         0x06

typedef struct {
    uint8_t  rid;
    bool     bitmap;       // one bit per usage from umin up; else an array
    uint16_t bit_off;
    uint8_t  bit_size;     // array: bits per slot
    uint16_t count;        // bits in the bitmap, slots in the array
    int32_t  lmin, lmax;   // array: the values that mean a key
    uint16_t umin;         // the usage of bit 0, or of the value lmin
    uint8_t  mod;          // what this field said last: the modifiers,
    uint8_t  key[6];       //   up to six other keys,
    bool     roll;         //   and whether it said ErrorRollOver
} kfield_t;

#define KBD_FIELDS 4

typedef struct {
    bool     used;
    uint8_t  dev, inst;
    bool     numbered;
    bool     boot_wanted;  // no descriptor to follow: switch it to boot reports
    uint8_t  nf;
    kfield_t f[KBD_FIELDS];
} kbd_t;

#define HID_IS_PAD 0x01
#define HID_IS_KBD 0x02

static void kbd_field(kbd_t *k, uint8_t rid, uint16_t off, uint32_t size, uint32_t count,
                      int32_t lmin, int32_t lmax, uint16_t umin, bool variable) {
    if (k->nf >= KBD_FIELDS || !count) return;
    if (variable ? size != 1 : (size < 1 || size > 16)) return;
    kfield_t *f = &k->f[k->nf++];
    memset(f, 0, sizeof *f);
    f->rid = rid; f->bitmap = variable; f->bit_off = off; f->bit_size = (uint8_t)size;
    f->count = (uint16_t)(count > 256 ? 256 : count);
    f->lmin = lmin; f->lmax = lmax; f->umin = umin;
}

// The boot report's own shape, for a boot keyboard whose descriptor could not
// be read or followed: it is put into boot protocol, where this is fixed.
static void kbd_boot_layout(kbd_t *k) {
    k->nf = 0; k->numbered = false;
    kbd_field(k, 0, 0, 1, 8, 0, 1, 0xE0, true);
    kbd_field(k, 0, 16, 8, 6, 0, 255, 0, false);
}

// --- report descriptor walker ------------------------------------------------
// Item payloads are 0, 1, 2 or 4 bytes, little endian.
static uint32_t item_uval(const uint8_t *p, uint8_t n) {
    uint32_t v = 0;
    for (uint8_t i = 0; i < n; i++) v |= (uint32_t)p[i] << (8 * i);
    return v;
}
static int32_t item_sval(const uint8_t *p, uint8_t n) {
    uint32_t v = item_uval(p, n);
    if (n && n < 4 && (v & (1u << (8 * n - 1))))
        v |= 0xFFFFFFFFu << (8 * n);            // sign extend
    return (int32_t)v;
}

// First declaration of a usage wins, so a pad that repeats X in a second
// report does not move the one already found.
static void field_set(field_t *f, uint8_t rid, uint16_t off, uint8_t size,
                      int32_t lmin, int32_t lmax) {
    if (f->valid) return;
    f->valid = true; f->rid = rid; f->bit_off = off;
    f->bit_size = size; f->lmin = lmin; f->lmax = lmax;
}

static uint16_t bitpos[256];    // bit cursor per report ID; 0 is unnumbered

// The walker reads one descriptor for both halves: a pad into p, and, when k
// is given, a keyboard into k.  It says which it found.
static uint8_t parse_hid_descriptor(pad_t *p, kbd_t *k, const uint8_t *d, uint16_t len) {
    uint16_t usage_page = 0;
    int32_t  lmin = 0, lmax = 0;
    uint32_t rsize = 0, rcount = 0;
    uint8_t  rid = 0;
    uint16_t usages[16]; uint8_t n_usage = 0;
    uint32_t usage_min = 0, usage_max = 0;
    bool     is_pad = false, numbered = false;
    uint8_t  depth = 0;
    bool     in_kbd = false;     // inside a keyboard's application collection

    memset(bitpos, 0, sizeof bitpos);

    uint16_t i = 0;
    while (i < len) {
        uint8_t pre = d[i++];
        if (pre == 0xFE) break;                 // long item, not worth handling
        uint8_t bsize = pre & 0x03; if (bsize == 3) bsize = 4;
        uint8_t btype = (pre >> 2) & 0x03;
        uint8_t btag  = (pre >> 4) & 0x0F;
        if ((uint32_t)i + bsize > len) break;
        const uint8_t *data = &d[i];
        i = (uint16_t)(i + bsize);

        if (btype == 1) {                       // global
            switch (btag) {
            case 0: usage_page = (uint16_t)item_uval(data, bsize); break;
            case 1: lmin   = item_sval(data, bsize); break;
            case 2: lmax   = item_sval(data, bsize); break;
            case 7: rsize  = item_uval(data, bsize); break;
            case 8: rid    = (uint8_t)item_uval(data, bsize); numbered = true; break;
            case 9: rcount = item_uval(data, bsize); break;
            default: break;
            }
        } else if (btype == 2) {                // local
            switch (btag) {
            case 0: if (n_usage < 16) usages[n_usage++] = (uint16_t)item_uval(data, bsize);
                    break;
            case 1: usage_min = item_uval(data, bsize); break;
            case 2: usage_max = item_uval(data, bsize); break;
            default: break;
            }
        } else if (btype == 0) {                // main
            if (btag == 10) {                   // Collection
                if (bsize && data[0] == 0x01    // ...Application
                    && usage_page == UP_GENERIC_DESKTOP && n_usage) {
                    if (usages[0] == US_JOYSTICK || usages[0] == US_GAMEPAD)
                        is_pad = true;
                    if (usages[0] == US_KEYBOARD && depth == 0)
                        in_kbd = true;
                }
                if (depth < 255) depth++;
            } else if (btag == 12) {            // End Collection
                if (depth && --depth == 0) in_kbd = false;
            } else if (btag == 8) {             // Input
                bool     constant = bsize && (data[0] & 0x01);
                bool     variable = bsize && (data[0] & 0x02);
                uint16_t start    = bitpos[rid];
                uint32_t bits     = rsize * rcount;
                if (bits > 0xFFFF) bits = 0xFFFF;

                if (k && in_kbd && !constant && usage_page == UP_KEYBOARD) {
                    uint16_t umin = (usage_min || usage_max) ? (uint16_t)usage_min
                                  : n_usage ? usages[0] : 0;
                    kbd_field(k, rid, start, rsize, rcount, lmin, lmax, umin, variable);
                } else if (!constant && usage_page == UP_BUTTON) {
                    // the whole block at once; any button is the fire button
                    field_set(&p->btn, rid, start, (uint8_t)rsize, 0, (int32_t)rcount);
                } else if (!constant && usage_page == UP_GENERIC_DESKTOP) {
                    for (uint32_t k = 0; k < rcount && k < 64; k++) {
                        uint16_t off = (uint16_t)(start + k * rsize);
                        uint16_t u;
                        if (k < n_usage)                 u = usages[k];
                        else if (n_usage)                u = usages[n_usage - 1];
                        else if (usage_max >= usage_min) u = (uint16_t)(usage_min + k);
                        else                             u = 0;
                        switch (u) {
                        case US_X:  field_set(&p->x,  rid, off, (uint8_t)rsize, lmin, lmax); break;
                        case US_Y:  field_set(&p->y,  rid, off, (uint8_t)rsize, lmin, lmax); break;
                        case US_RX: case US_Z:
                                    field_set(&p->sx, rid, off, (uint8_t)rsize, lmin, lmax); break;
                        case US_RY: case US_RZ:
                                    field_set(&p->sy, rid, off, (uint8_t)rsize, lmin, lmax); break;
                        case US_HAT:field_set(&p->hat,rid, off, (uint8_t)rsize, lmin, lmax); break;
                        default: break;
                        }
                    }
                }
                bitpos[rid] = (uint16_t)(start + bits);
            }
            n_usage = 0; usage_min = usage_max = 0;   // locals reset at each main
        }
    }
    p->numbered = numbered;
    if (k) k->numbered = numbered;
    return (uint8_t)((is_pad ? HID_IS_PAD : 0) | (k && k->nf ? HID_IS_KBD : 0));
}

static bool parse_pad_descriptor(pad_t *p, const uint8_t *d, uint16_t len) {
    return parse_hid_descriptor(p, NULL, d, len) & HID_IS_PAD;
}

// --- reading a report --------------------------------------------------------
static uint32_t get_bits(const uint8_t *d, uint16_t len, uint16_t off, uint8_t n) {
    uint32_t v = 0;
    for (uint8_t k = 0; k < n && k < 32; k++) {
        uint16_t b = (uint16_t)(off + k);
        if ((uint16_t)(b >> 3) >= len) break;
        if (d[b >> 3] & (1u << (b & 7))) v |= 1u << k;
    }
    return v;
}

// logical range -> 0..63, centred at 32
static uint8_t scale_axis(const field_t *f, uint32_t raw) {
    int32_t v = (int32_t)raw;
    if (f->lmin < 0 && f->bit_size < 32 && (raw & (1u << (f->bit_size - 1))))
        v = (int32_t)(raw | (0xFFFFFFFFu << f->bit_size));
    int32_t span = f->lmax - f->lmin;
    if (span <= 0) return 32;
    int32_t out = ((v - f->lmin) * 63 + span / 2) / span;
    if (out < 0)  out = 0;
    if (out > 63) out = 63;
    return (uint8_t)out;
}

// Hat switch, eight directions clockwise from north.  Up is 0 and left is 0
// because that is the sense coco_joystick.v uses for its end stops.
static const uint8_t HAT_X[8] = {32, 63, 63, 63, 32,  0,  0,  0};
static const uint8_t HAT_Y[8] = { 0,  0, 32, 63, 63, 63, 32,  0};

static void pad_decode(pad_t *p, const uint8_t *rep, uint16_t len) {
    uint8_t        rid  = 0;
    const uint8_t *body = rep;
    uint16_t       blen = len;

    if (p->numbered) {
        if (!len) return;
        rid  = rep[0];
        body = rep + 1;
        blen = (uint16_t)(len - 1);
    }

    if (p->x.valid  && p->x.rid  == rid)
        p->ax  = scale_axis(&p->x,  get_bits(body, blen, p->x.bit_off,  p->x.bit_size));
    if (p->y.valid  && p->y.rid  == rid)
        p->ay  = scale_axis(&p->y,  get_bits(body, blen, p->y.bit_off,  p->y.bit_size));
    if (p->sx.valid && p->sx.rid == rid)
        p->asx = scale_axis(&p->sx, get_bits(body, blen, p->sx.bit_off, p->sx.bit_size));
    if (p->sy.valid && p->sy.rid == rid)
        p->asy = scale_axis(&p->sy, get_bits(body, blen, p->sy.bit_off, p->sy.bit_size));

    // The hat overrides the stick only while it is actually pushed, so a pad
    // with both keeps its analogue stick usable.
    if (p->hat.valid && p->hat.rid == rid) {
        uint32_t h = get_bits(body, blen, p->hat.bit_off, p->hat.bit_size);
        int32_t  k = (int32_t)h - p->hat.lmin;
        if (k >= 0 && k < 8) { p->ax = HAT_X[k]; p->ay = HAT_Y[k]; }
    }

    if (p->btn.valid && p->btn.rid == rid) {
        bool    b1 = false, b2 = false;
        int32_t n  = p->btn.lmax; if (n > 16) n = 16;
        for (int32_t k = 0; k < n; k++)
            if (get_bits(body, blen,
                         (uint16_t)(p->btn.bit_off + k * p->btn.bit_size),
                         p->btn.bit_size)) {
                if (k == 1) b2 = true; else b1 = true;
            }
        p->fire  = b1 || b2;
        p->fire1 = b1;
        p->fire2 = b2;
    }
}

// --- reading a keyboard's report ---------------------------------------------
static void kfield_add(kfield_t *f, uint32_t u, uint8_t *n) {
    if (u >= 0xE0 && u <= 0xE7)       f->mod |= (uint8_t)(1u << (u - 0xE0));
    else if (u == 0x01)               f->roll = true;           // ErrorRollOver
    else if (u >= 0x04 && u < 0xE0 && *n < 6) f->key[(*n)++] = (uint8_t)u;
}

// True if the report had any of the keyboard's fields in it.
static bool kbd_decode(kbd_t *k, const uint8_t *rep, uint16_t len) {
    uint8_t        rid  = 0;
    const uint8_t *body = rep;
    uint16_t       blen = len;

    if (k->numbered) {
        if (!len) return false;
        rid  = rep[0];
        body = rep + 1;
        blen = (uint16_t)(len - 1);
    }
    bool hit = false;
    for (int i = 0; i < k->nf; i++) {
        kfield_t *f = &k->f[i];
        if (f->rid != rid) continue;
        hit = true;
        f->mod = 0; f->roll = false; memset(f->key, 0, sizeof f->key);
        uint8_t n = 0;
        for (uint16_t j = 0; j < f->count; j++) {
            if (f->bitmap) {
                if (get_bits(body, blen, (uint16_t)(f->bit_off + j), 1))
                    kfield_add(f, (uint32_t)f->umin + j, &n);
            } else {
                int32_t v = (int32_t)get_bits(body, blen,
                                              (uint16_t)(f->bit_off + j * f->bit_size), f->bit_size);
                if (v < f->lmin || v > f->lmax) continue;               // no key in this slot
                uint32_t u = (uint32_t)f->umin + (uint32_t)(v - f->lmin);
                if (u) kfield_add(f, u, &n);
            }
        }
    }
    return hit;
}

// Every field of every keyboard as one boot report.  A receiver with a boot
// interface and an NKRO one, or two keyboards, all type into the same CoCo.
static void kbd_merge(const kbd_t *ks, int n, uint8_t out[8]) {
    memset(out, 0, 8);
    bool roll = false;
    int  c    = 0;
    for (int i = 0; i < n; i++) {
        if (!ks[i].used) continue;
        for (int j = 0; j < ks[i].nf; j++) {
            const kfield_t *f = &ks[i].f[j];
            out[0] |= f->mod;
            roll   |= f->roll;
            for (int x = 0; x < 6 && f->key[x]; x++) {
                bool dup = false;
                for (int y = 0; y < c; y++) if (out[2 + y] == f->key[x]) dup = true;
                if (!dup && c < 6) out[2 + c++] = f->key[x];
            }
        }
    }
    if (roll) memset(&out[2], 0x01, 6);   // as a boot keyboard says it
}

// --- slots -------------------------------------------------------------------
static pad_t *pad_find(uint8_t dev, uint8_t inst) {
    for (int i = 0; i < MAX_PADS; i++)
        if (pads[i].used && pads[i].dev == dev && pads[i].inst == inst)
            return &pads[i];
    return NULL;
}
static pad_t *pad_claim(uint8_t dev, uint8_t inst) {
    for (int i = 0; i < MAX_PADS; i++) if (!pads[i].used) {
        memset(&pads[i], 0, sizeof pads[i]);
        pads[i].used = true; pads[i].dev = dev; pads[i].inst = inst;
        pads[i].ax = pads[i].ay = pads[i].asx = pads[i].asy = 32;
        return &pads[i];
    }
    return NULL;
}
static void pad_release(uint8_t dev, uint8_t inst) {
    pad_t *p = pad_find(dev, inst);
    if (p) p->used = false;
}
static bool pad_any(void) {
    for (int i = 0; i < MAX_PADS; i++) if (pads[i].used) return true;
    return false;
}

// A receiver can have its keyboard on more than one interface, so there is
// a slot per interface, not per device.
#define MAX_KBDS 4
static kbd_t kbds[MAX_KBDS];

static kbd_t *kbd_find(uint8_t dev, uint8_t inst) {
    for (int i = 0; i < MAX_KBDS; i++)
        if (kbds[i].used && kbds[i].dev == dev && kbds[i].inst == inst)
            return &kbds[i];
    return NULL;
}
static kbd_t *kbd_free_slot(void) {
    for (int i = 0; i < MAX_KBDS; i++) if (!kbds[i].used) return &kbds[i];
    return NULL;
}
static bool kbd_any(void) {
    for (int i = 0; i < MAX_KBDS; i++) if (kbds[i].used) return true;
    return false;
}
// ---------------------------------------------------------------------------
// A built-in mechanical keyboard (from the archived Full CoCo board design;
// on the CoCo Nano board these pins are unconnected and read as no keys)
//
// 61 switches in a 5 x 14 matrix with a 1N4148 per switch, anode at the
// switch.  Each row is driven low in turn; the columns, pulled up, read low
// where a switch on that row is closed.  keymatrix.h, generated from
// that design's layout.py, says which GPIOs and what each switch is: the
// HID usage of the PC key that already does that job here, so the switches
// become one more keyboard, merged with any USB ones into the same boot
// report, and everything downstream -- typing, the menu, volume, the CoCo 3
// keys -- is unchanged.  Use the COCO NATURAL layout with it: the keys are
// where a CoCo has them.  CLEAR held plus a key stands in for the F keys
// a CoCo 2 keyboard does not have (see km_poll).
//
// On the CoCo Nano board those GPIOs are not connected, and the scan is OFF
// (KM_ENABLE 0, 2026-12-13).  A Pico reseated after flashing came back with
// SHIFT stuck, numbers typing as symbols and ENTER lost, with the same
// firmware that had worked, and a build without the scan cured it: one of
// its pins read as a key held, most likely a column touching ground (GP6,
// the first, sits beside one; it would hold 1, UP, DOWN and SHIFT).  No Nano
// board has the matrix, so the scan can only ever see a fault.  Set KM_ENABLE to 1 for the archived Full CoCo
// board; the code below is unchanged and its tests still run.
// ---------------------------------------------------------------------------
#ifndef KM_ENABLE
#define KM_ENABLE    0
#endif
#define KM_SETTLE_US 10
#define KM_DEBOUNCE  5             // scans (1 ms apart) a change must hold
#define KM_CLEAR_MS  400           // CLEAR held alone this long goes to the CoCo
static uint16_t km_raw[KM_ROWS], km_state[KM_ROWS], km_prev[KM_ROWS];
static uint16_t km_combo[KM_ROWS];  // keys pressed as CLEAR combinations
static uint8_t  km_count[KM_ROWS];
static uint8_t  km_mod, km_key[6];
static bool     km_roll;

// There are no F keys on a CoCo 2 keyboard, so the menu, the volume and the
// folder shortcuts are CLEAR held down plus a key (KM_COMBO, from layout.py):
// the pair is sent as the PC key the FPGA already answers to, F12 for the
// menu and so on, and neither CLEAR nor the other key reaches the CoCo.  So
// CLEAR is held back when it goes down:
//   * let go with nothing else pressed: a CLEAR tap goes to the CoCo then;
//   * held alone for KM_CLEAR_MS: it goes to the CoCo and stays down, for a
//     game that reads CLEAR held;
//   * an ordinary key pressed with it: both go to the CoCo, as typed;
//   * a combination key pressed with it: that key's PC key instead, for as
//     long as the key is held, and CLEAR is never seen.
enum { CL_UP, CL_WAIT, CL_ON, CL_COMBO };
static uint8_t  km_cl = CL_UP;
static uint32_t km_cl_t;
static bool     km_tap;             // CLEAR in the next report only

static bool km_is_clear(int r, int c) { return KM_USAGE[r][c] == KM_CLEAR_USAGE; }

static void km_init(void) {
    for (int r = 0; r < KM_ROWS; r++) {
        gpio_init(KM_ROW_GPIO[r]);
        gpio_set_dir(KM_ROW_GPIO[r], GPIO_IN);       // idle rows float
        gpio_put(KM_ROW_GPIO[r], 0);
    }
    for (int c = 0; c < KM_COLS; c++) {
        gpio_init(KM_COL_GPIO[c]);
        gpio_set_dir(KM_COL_GPIO[c], GPIO_IN);
        gpio_pull_up(KM_COL_GPIO[c]);
    }
}

// The debounced switches as a boot report: km_mod, km_key, km_roll.
static void km_build(void) {
    km_mod = 0; km_roll = false;
    memset(km_key, 0, sizeof km_key);
    int n = 0;
    for (int r = 0; r < KM_ROWS; r++)
        for (int c = 0; c < KM_COLS; c++) {
            if (!(km_state[r] & (1u << c))) continue;
            km_mod |= KM_MOD[r][c];
            uint8_t u = KM_USAGE[r][c];
            if (km_is_clear(r, c) && !(km_cl == CL_ON || km_tap)) continue;
            if (km_combo[r] & (1u << c)) u = KM_COMBO[r][c];
            if (!u) continue;
            if (n < 6) km_key[n++] = u;
            else km_roll = true;                     // a seventh key: as a USB keyboard says it
        }
    if (km_tap && n < 6) {                           // CLEAR already let go
        bool have = false;
        for (int i = 0; i < n; i++) if (km_key[i] == KM_CLEAR_USAGE) have = true;
        if (!have) km_key[n++] = KM_CLEAR_USAGE;
    }
}

// One pass over the matrix, every millisecond.  True when the report changed.
static bool km_poll(uint32_t now) {
    bool changed = false;
    for (int r = 0; r < KM_ROWS; r++) {
        gpio_set_dir(KM_ROW_GPIO[r], GPIO_OUT);      // drive this row low
        busy_wait_us_32(KM_SETTLE_US);
        uint32_t all = gpio_get_all();
        gpio_set_dir(KM_ROW_GPIO[r], GPIO_IN);
        uint16_t v = 0;
        for (int c = 0; c < KM_COLS; c++)
            if (!(all & (1u << KM_COL_GPIO[c]))) v |= 1u << c;
        if (v != km_raw[r]) { km_raw[r] = v; km_count[r] = 0; }
        else if (v != km_state[r] && ++km_count[r] >= KM_DEBOUNCE) {
            km_state[r] = v; changed = true;
        }
    }
    if (changed) {
        // presses: CLEAR first, so CLEAR and a key in one scan still combine
        for (int r = 0; r < KM_ROWS; r++)
            for (int c = 0; c < KM_COLS; c++)
                if ((km_state[r] & ~km_prev[r] & (1u << c)) && km_is_clear(r, c)) {
                    km_cl = CL_WAIT; km_cl_t = now;
                }
        for (int r = 0; r < KM_ROWS; r++)
            for (int c = 0; c < KM_COLS; c++) {
                uint16_t bit = 1u << c;
                if (!(km_state[r] & ~km_prev[r] & bit) || km_is_clear(r, c)) continue;
                if (!KM_USAGE[r][c]) continue;               // SHIFT changes nothing
                if (km_cl == CL_WAIT || km_cl == CL_COMBO) {
                    if (KM_COMBO[r][c]) { km_combo[r] |= bit; km_cl = CL_COMBO; }
                    else if (km_cl == CL_WAIT) km_cl = CL_ON;
                }
            }
        // releases
        for (int r = 0; r < KM_ROWS; r++)
            for (int c = 0; c < KM_COLS; c++) {
                uint16_t bit = 1u << c;
                if (!(km_prev[r] & ~km_state[r] & bit)) continue;
                km_combo[r] &= ~bit;
                if (km_is_clear(r, c)) {
                    if (km_cl == CL_WAIT) km_tap = true;
                    km_cl = CL_UP;
                }
            }
        memcpy(km_prev, km_state, sizeof km_prev);
    }
    if (km_cl == CL_WAIT && now - km_cl_t >= KM_CLEAR_MS) { km_cl = CL_ON; changed = true; }
    if (changed) km_build();
    return changed;
}

// After the report carrying a CLEAR tap has gone: the one without it.
static bool km_tap_done(void) {
    if (!km_tap) return false;
    km_tap = false;
    km_build();
    return true;
}

// The switches into a merged boot report, as one more keyboard.
static void km_merge(uint8_t out[8]) {
    out[0] |= km_mod;
    if (out[2] == 0x01) return;                      // already rolled over
    if (km_roll) { memset(&out[2], 0x01, 6); return; }
    int c = 0;
    while (c < 6 && out[2 + c]) c++;
    for (int i = 0; i < 6 && km_key[i]; i++) {
        bool dup = false;
        for (int j = 0; j < c; j++) if (out[2 + j] == km_key[i]) dup = true;
        if (!dup && c < 6) out[2 + c++] = km_key[i];
    }
}

static void kbd_update(uint32_t now) {
    uint8_t r[8];
    kbd_merge(kbds, MAX_KBDS, r);
    km_merge(r);
    typing_report(r, now);
}

// Devices whose every interface is set up.  A boot keyboard that needs
// switching to boot protocol is only switched once its device is, because
// the control pipe is busy until then.
static bool dev_ready[CFG_TUH_DEVICE_MAX + 1];

static void kbd_boot_switch(void) {
    for (int i = 0; i < MAX_KBDS; i++) {
        kbd_t *k = &kbds[i];
        if (!k->used || !k->boot_wanted) continue;
        if (k->dev > CFG_TUH_DEVICE_MAX || !dev_ready[k->dev]) continue;
        if (tuh_hid_set_protocol(k->dev, k->inst, HID_PROTOCOL_BOOT)) k->boot_wanted = false;
        return;                            // one at a time: it is one pipe
    }
}

// 0xA7: four 6-bit axes, the two fire buttons, and a present flag.
//
// Payload byte 4: bit 0/1 any button on pad 0/1 -- the CoCo 2's one fire
// button, and all an FPGA built for it reads -- then for a CoCo 3's
// two-button sticks bit 2/3 the second button and bit 4/5 any other, with
// byte 6 bit 0 saying those four are there at all.
//
// One pad per CoCo port: the first drives joystick 0/1, the RIGHT port that
// nearly every game uses, and a second drives 2/3.  With only one pad its
// second stick covers the left port, so a single controller still reaches
// both -- the same arrangement the Pi Zero bridge used.
static void send_pad_state(void) {
    uint8_t pl[8] = {32, 32, 32, 32, 0, 0, 0, 0};
    pad_t  *p0 = NULL, *p1 = NULL;
    for (int i = 0; i < MAX_PADS; i++) if (pads[i].used) {
        if (!p0)      p0 = &pads[i];
        else if (!p1) p1 = &pads[i];
    }
    if (p0) {
        pl[0] = p0->ax; pl[1] = p0->ay;
        if (p0->fire)  pl[4] |= 0x01;
        if (p0->fire2) pl[4] |= 0x04;
        if (p0->fire1) pl[4] |= 0x10;
        pl[5] = 1;                                     // present
    }
    if (p1) {
        pl[2] = p1->ax; pl[3] = p1->ay;
        if (p1->fire)  pl[4] |= 0x02;
        if (p1->fire2) pl[4] |= 0x08;
        if (p1->fire1) pl[4] |= 0x20;
    } else if (p0 && (p0->sx.valid || p0->sy.valid)) {
        pl[2] = p0->asx; pl[3] = p0->asy;
    }
    pl[6] = 1;                                         // bits 2-5 are valid
    for (int i = 0; i < 4; i++) pl[i] &= 0x3F;
    send_payload(0xA7, pl);
}

// --- TinyUSB host callbacks -------------------------------------------------
void tuh_mount_cb(uint8_t dev) {
    if (dev <= CFG_TUH_DEVICE_MAX) dev_ready[dev] = true;
}
void tuh_umount_cb(uint8_t dev) {
    if (dev <= CFG_TUH_DEVICE_MAX) dev_ready[dev] = false;
}

// Every interface gets its descriptor read, and is claimed as a keyboard, a
// pad, both or neither by what the descriptor says it is.  A boot keyboard
// whose descriptor is missing (too long to fetch) or says nothing this can
// follow is put into boot protocol instead, where its reports have a fixed
// shape.
void tuh_hid_mount_cb(uint8_t dev, uint8_t inst, uint8_t const *desc, uint16_t len) {
    pad_t probe;
    kbd_t kprobe;
    memset(&probe, 0, sizeof probe);
    memset(&kprobe, 0, sizeof kprobe);
    uint8_t found = (desc && len) ? parse_hid_descriptor(&probe, &kprobe, desc, len) : 0;
    if (!(found & HID_IS_KBD)
        && tuh_hid_interface_protocol(dev, inst) == HID_ITF_PROTOCOL_KEYBOARD) {
        kbd_boot_layout(&kprobe);
        kprobe.boot_wanted = true;
        found |= HID_IS_KBD;
    }
    if (found & HID_IS_KBD) {
        kbd_t *k = kbd_free_slot();
        if (k) {
            kprobe.used = true; kprobe.dev = dev; kprobe.inst = inst;
            *k = kprobe;
            kbd_present = true;
        }
    }
    if (found & HID_IS_PAD) {
        pad_t *p = pad_claim(dev, inst);
        if (p) {
            probe.used = true; probe.dev = dev; probe.inst = inst;
            probe.ax = probe.ay = probe.asx = probe.asy = 32;
            *p = probe;
        }
    }
    // Polled whatever it is, as a PC polls it.  A receiver can hold up its
    // radio link waiting for an interface nobody reads -- its consumer keys,
    // its battery level -- so nothing is left unread.
    tuh_hid_receive_report(dev, inst);
}

void tuh_hid_umount_cb(uint8_t dev, uint8_t inst) {
    kbd_t *k = kbd_find(dev, inst);
    if (k) {
        k->used     = false;
        kbd_present = kbd_any();
        if (kbd_present) {
            kbd_update(board_millis());    // what the others still hold
        } else {
            memset(held, 0, sizeof held);  // release everything on unplug
            modifiers = 0;
            typing_reset(board_millis());
            kbd_update(board_millis());    // the built-in keys still held
        }
    }
    pad_release(dev, inst);
}

void tuh_hid_report_received_cb(uint8_t dev, uint8_t inst,
                                uint8_t const *report, uint16_t len) {
    kbd_t *k = kbd_find(dev, inst);
    if (k && kbd_decode(k, report, len)) kbd_update(board_millis());
    pad_t *p = pad_find(dev, inst);
    if (p) pad_decode(p, report, len);
    tuh_hid_receive_report(dev, inst);     // ask for the next one
}

int main(void) {
    board_init();
    uart_init(UART_ID, BAUD);
    gpio_set_function(UART_TX_PIN, GPIO_FUNC_UART);
    uart_set_format(UART_ID, 8, 1, UART_PARITY_NONE);
    gpio_init(LED_PIN);
    gpio_set_dir(LED_PIN, GPIO_OUT);
    tuh_hid_set_default_protocol(HID_PROTOCOL_REPORT);   // as a PC leaves it
    tuh_init(BOARD_TUH_RHPORT);

    if (KM_ENABLE) km_init();          // else its pins are left as they reset: inputs, untouched
    uint32_t next = board_millis(), pad_next = next, led_at = next, km_next = next;
    bool led = false;
    uint8_t sent[32] = {0};
    typing_reset(next);
    for (;;) {
        tuh_task();
        kbd_boot_switch();

        uint32_t now = board_millis();
        if (KM_ENABLE && now != km_next) {  // the built-in keyboard, every 1 ms
            km_next = now;
            if (km_poll(now)) {
                kbd_update(now);
                if (km_tap_done()) kbd_update(now);   // CLEAR tapped: down, then up
            }
        }
        typing_tick(now);

        // At once when anything changed, so a stroke reaches the CoCo as soon
        // as it starts rather than up to a tick later; and every REFRESH_MS
        // regardless, because the FPGA's watchdog wants to hear from us.
        uint8_t f[32];
        kbd_payloads(f, now);
        if (memcmp(f, sent, sizeof f) || now - next >= REFRESH_MS) {
            next = now;
            send_kbd_state(f);
            memcpy(sent, f, sizeof f);
        }
        // The pad frame only goes out while there is a pad.  With none, the
        // FPGA's own 0.5 s watchdog drops pad_ok and every axis returns to
        // centre, which is exactly the wanted state.
        if (now - pad_next >= REFRESH_MS) {
            pad_next = now;
            if (pad_any()) send_pad_state();
        }

        uint32_t period = (kbd_present || pad_any()) ? BLINK_READY : BLINK_SEARCH;
        if (now - led_at >= period) {
            led_at = now;
            led    = !led;
            gpio_put(LED_PIN, led);
        }
    }
}
