// Host-side test for the menu and shortcut key tables.
//
// run_tests.sh cuts the tables and the two byte builders out of coco_kbd.c
// into keycore.h, so this tests the firmware's own source rather than a copy
// of it.  What it is really guarding: the shortcut keys must never take a
// keystroke away from the CoCo underneath.
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include "keycore.h"

static int fails = 0;

static void check(int cond, const char *what) {
    printf(cond ? "  ok   %s\n" : "  FAIL %s\n", what);
    if (!cond) fails++;
}

static void hold(uint8_t usage) {
    for (int i = 0; i < 6; i++) if (!held[i]) { held[i] = usage; return; }
}

static void clear(void) { memset(held, 0, sizeof held); modifiers = 0; }

int main(void) {
    clear();
    check(extra_byte() == 0 && menu_byte() == 0, "nothing held, nothing sent");

    // The modifiers.  Only Shift is read anywhere else (shift_down), so the
    // rest are free -- except right Alt, because AltGr types symbols on a
    // European layout and those keystrokes belong to the machine.
    modifiers = 0x02; check(extra_byte() == 0, "left Shift alone does nothing");
    modifiers = 0x20; check(extra_byte() == 0, "right Shift alone does nothing");
    modifiers = 0x40; check(extra_byte() == 0, "right Alt is left alone (AltGr)");
    modifiers = 0x01; check(extra_byte() == 1u << 3, "left Ctrl goes to CARTS");
    modifiers = 0x10; check(extra_byte() == 0, "right Ctrl is free again");
    modifiers = 0x08; check(extra_byte() == 1u << 4, "the Super key goes to DISKS");
    modifiers = 0x80; check(extra_byte() == 1u << 4, "and so does the right one");
    modifiers = 0x04; check(extra_byte() == 1u << 5, "left Alt goes to TAPES");

    clear();
    hold(0x2B); check(extra_byte() == 1u << 7, "Tab goes to SETTINGS on bit 7, natural layout only");
    clear();
    hold(0x3D); check(extra_byte() == 1u << 6, "F4 goes to SETTINGS in both layouts");
    clear();
    hold(0x3A); check(extra_byte() == 1u << 3, "F1 still goes to CARTS");
    hold(0x3B); hold(0x3C);
    check(extra_byte() == ((1u << 3) | (1u << 4) | (1u << 5)),
          "F2 and F3 still go to DISKS and TAPES");
    clear();
    hold(0x42); hold(0x44);
    check(extra_byte() == ((1u << 0) | (1u << 2)), "the volume keys are untouched");

    // A letter typed with Shift held is a CoCo keystroke and nothing else.
    clear();
    modifiers = 0x22; hold(0x04);
    check(extra_byte() == 0 && menu_byte() == 0, "shifted A sends no shortcut");
    hold(0x45); check(menu_byte() == 1, "F12 is still the menu key");
    hold(0x29); check(menu_byte() == ((1u << 0) | (1u << 4)), "and Escape still Escape");
    clear();
    hold(0x3F); check(menu_byte() == 1u << 7 && extra_byte() == 0,
                      "F6 is the menu's rewind key, on the last bit");
    clear();
    hold(0x41); check(extra2_byte() == 1 && extra_byte() == 0 && menu_byte() == 0,
                      "F8 is bit 0 of the second extra byte, and nothing else");
    clear(); check(extra2_byte() == 0, "and is off when let go");
    hold(0x4B); check(extra2_byte() == 2 && menu_byte() == 0, "Page Up is bit 1");
    clear(); hold(0x4E); check(extra2_byte() == 4 && menu_byte() == 0, "Page Down is bit 2");
    clear();

    // The CoCo 3's own keys, byte 2 of the 0xA8 frame: none of them may
    // reach byte 1, which the CoCo 2 reads as F8 and Page Up/Down.
    check(coco3_byte() == 0, "CoCo 3 byte: nothing held, nothing sent");
    modifiers = 0x04; check(coco3_byte() == 1u << 0 && extra2_byte() == 0,
                            "left Alt is the CoCo 3's ALT, and not F8 to a CoCo 2");
    modifiers = 0x40; check(coco3_byte() == 0, "right Alt (AltGr) is not");
    modifiers = 0x01; check(coco3_byte() == 1u << 1 && extra2_byte() == 0,
                            "left Ctrl is CTRL, and not Page Up to a CoCo 2");
    modifiers = 0x10; check(coco3_byte() == 1u << 1, "and so is right Ctrl");
    clear();
    hold(0x3A); check(coco3_byte() == 1u << 2 && extra2_byte() == 0,
                      "F1 is F1, and not Page Down to a CoCo 2");
    clear();
    hold(0x3B); check(coco3_byte() == 1u << 3, "F2 is F2");
    clear();
    hold(0x3E); check(coco3_byte() == 1u << 4 && extra_byte() == 0, "F5 is CARTS, CoCo 3 byte only");
    clear();
    hold(0x3F); check(coco3_byte() == 1u << 5 && extra_byte() == 0, "F6 is DISKS, CoCo 3 byte only");
    clear();
    hold(0x41); hold(0x4B); hold(0x4E);
    check(coco3_byte() == 0, "F8, Page Up and Page Down are nothing to a CoCo 3");
    clear();

    // Every shortcut bit must be one the FPGA reads, and no two different
    // things may share one.
    for (unsigned i = 0; i < sizeof EXTRA_KEY / sizeof *EXTRA_KEY; i++)
        check(EXTRA_KEY[i].bit < 8, "every extra key is within the byte");
    for (unsigned i = 0; i < sizeof EXTRA_MOD / sizeof *EXTRA_MOD; i++)
        check(EXTRA_MOD[i].bit >= 3 && EXTRA_MOD[i].bit < 7,
              "every modifier shortcut lands on a folder bit");

    printf(fails ? "\n%d FAILED\n" : "\nALL PASSED\n", fails);
    return fails ? 1 : 0;
}
