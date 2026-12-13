// Host-side test for the typing logic in coco_kbd.c.
//
// run_tests.sh cuts the key tables, the frame builders and the "Typing"
// section out of coco_kbd.c into typecore.h, so this runs the firmware's own
// code against a millisecond clock of its own.
//
//   test_typing           the checks below
//   test_typing dump      reads "t_ms modifiers usage..." lines (hex, one per
//                         USB report) from stdin and prints "t_ms natural
//                         modern" every time either matrix changes, for
//                         tools/typing_sim.py to replay into the real ROM
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "typecore.h"

static int fails = 0;
static void check(int cond, const char *what) {
    printf(cond ? "  ok   %s\n" : "  FAIL %s\n", what);
    if (!cond) fails++;
}

#define K_2     0x1F
#define K_A     0x04
#define K_H     0x0B
#define K_QUOTE 0x34
#define K_SEMI  0x33
#define SHIFT   0x02

// what the CoCo is being shown, one layout
typedef struct { uint8_t m[8]; } mat_t;
static mat_t show(int l, uint32_t now) {
    mat_t r; memset(&r, 0, sizeof r);
    typed_matrix(r.m, l, now);
    return r;
}
static bool bit(mat_t m, int pos) { return (m.m[pos >> 3] >> (pos & 7)) & 1; }

// run a script of reports; returns the matrix at time `at`
typedef struct { uint32_t t; uint8_t mods; uint8_t keys[6]; } rep_t;
static mat_t run(const rep_t *r, int n, uint32_t at, int l) {
    typing_reset(0); memset(held, 0, 6); modifiers = 0;
    int k = 0; mat_t m;
    for (uint32_t now = 1000; now <= 1000 + at; now++) {
        while (k < n && r[k].t + 1000 == now) {
            uint8_t rep[8] = {r[k].mods, 0};
            memcpy(&rep[2], r[k].keys, 6);
            typing_report(rep, now);
            k++;
        }
        typing_tick(now);
        m = show(l, now);
    }
    return m;
}

static int dump(void) {
    char line[256];
    rep_t r[4096]; int n = 0;
    while (n < 4096 && fgets(line, sizeof line, stdin)) {
        char *p = line;
        r[n].t = (uint32_t)strtoul(p, &p, 10);
        r[n].mods = (uint8_t)strtoul(p, &p, 16);
        memset(r[n].keys, 0, 6);
        for (int i = 0; i < 6; i++) {
            char *q = p; unsigned long v = strtoul(p, &p, 16);
            if (p == q) break;
            r[n].keys[i] = (uint8_t)v;
        }
        n++;
    }
    typing_reset(0); memset(held, 0, 6); modifiers = 0;
    uint32_t end = n ? r[n - 1].t + 500 : 0;
    int k = 0; mat_t last[2]; memset(last, 0xFF, sizeof last);
    for (uint32_t now = 1000; now <= 1000 + end; now++) {
        while (k < n && r[k].t + 1000 == now) {
            uint8_t rep[8] = {r[k].mods, 0};
            memcpy(&rep[2], r[k].keys, 6);
            typing_report(rep, now);
            k++;
        }
        typing_tick(now);
        mat_t a = show(0, now), b = show(1, now);
        if (memcmp(&a, &last[0], sizeof a) || memcmp(&b, &last[1], sizeof b)) {
            printf("%u ", now - 1000);
            for (int i = 0; i < 7; i++) printf("%02x", a.m[i]);
            printf(" ");
            for (int i = 0; i < 7; i++) printf("%02x", b.m[i]);
            printf("\n");
            last[0] = a; last[1] = b;
        }
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc > 1 && !strcmp(argv[1], "dump")) return dump();

    // 1. Shift let go 2 ms after the 2 went down: a PC types ", so must we,
    //    and for all of HOLD_MS.
    rep_t fast[] = {
        {0,  SHIFT, {0}}, {10, SHIFT, {K_2}}, {12, 0, {K_2}}, {18, 0, {0}},
    };
    for (uint32_t t = 11; t < 10 + HOLD_MS; t += 5) {
        mat_t m = run(fast, 4, t, 0);
        if (!(bit(m, 34) && bit(m, 55))) { check(0, "quick Shift-2 held as SHIFT+2"); goto next1; }
    }
    check(1, "quick Shift-2 is shown as SHIFT+2 for the whole hold");
next1:
    check(!bit(run(fast, 4, 10 + HOLD_MS + 2, 0), 34), "and then let go");

    // 2. Shift and the key in the SAME report, released in the next: still ".
    rep_t same[] = { {0, SHIFT, {K_2}}, {3, 0, {0}} };
    { mat_t m = run(same, 2, HOLD_MS - 5, 0); check(bit(m, 34) && bit(m, 55), "Shift and 2 in one report, 3 ms tap"); }

    // 3. Key before Shift, as a PC sees it: unshifted.
    rep_t late[] = { {0, 0, {K_2}}, {4, SHIFT, {K_2}}, {30, 0, {0}} };
    { mat_t m = run(late, 3, HOLD_MS - 5, 0); check(bit(m, 34) && !bit(m, 55), "2 then Shift is a plain 2 while new"); }

    // 4. Shift held on into the next key: that key goes down shifted, as on a PC.
    //    Then a plain key right behind a shifted one waits its turn.
    rep_t roll[] = { {0, SHIFT, {K_2}}, {8, SHIFT, {0}}, {10, 0, {0}}, {12, 0, {K_A}}, {60, 0, {0}} };
    { mat_t m = run(roll, 5, 14, 0);
      check(!bit(m, 1), "a plain A waits while the shifted 2 is still new"); }
    { mat_t m = run(roll, 5, 10 + HOLD_MS + 1, 0);
      check(bit(m, 1) && !bit(m, 55), "then goes in without SHIFT"); }

    // 5. A tap shorter than the CoCo can see is stretched.
    rep_t tap[] = { {0, 0, {K_A}}, {3, 0, {0}} };
    check(bit(run(tap, 2, HOLD_MS - 1, 0), 1), "a 3 ms tap is still down at HOLD_MS");
    check(!bit(run(tap, 2, HOLD_MS + 1, 0), 1), "and up after it");

    // 6. A doubled letter is two presses with a real gap between.
    rep_t dbl[] = { {0, 0, {K_A}}, {10, 0, {0}}, {20, 0, {K_A}}, {30, 0, {0}} };
    { int gaps = 0, prev = 0, ups = 0;
      typing_reset(0); memset(held, 0, 6);
      int k = 0;
      for (uint32_t now = 1000; now < 1200; now++) {
          while (k < 4 && dbl[k].t + 1000 == now) {
              uint8_t rep[8] = {0}; memcpy(&rep[2], dbl[k].keys, 6);
              typing_report(rep, now); k++;
          }
          typing_tick(now);
          int b = bit(show(0, now), 1);
          if (!b && prev) ups++;
          if (!b && ups == 1) gaps++;      // from the first release to the second press
          prev = b;
      }
      check(ups == 2, "AA typed fast reaches the CoCo as two presses");
      check(gaps >= GAP_MS, "with at least GAP_MS between them"); }

    // 7. Modern layout: Shift-' is " , which is SHIFT-2 on a CoCo.  Shift-; is
    //    : , which is UNshifted on a CoCo, and must stay so for the hold.
    rep_t mq[] = { {0, SHIFT, {K_QUOTE}}, {2, 0, {K_QUOTE}}, {30, 0, {0}} };
    { mat_t m = run(mq, 3, 10, 1); check(bit(m, 34) && bit(m, 55), "modern: quick Shift-' is SHIFT+2"); }
    rep_t mc[] = { {0, SHIFT, {K_SEMI}}, {60, 0, {0}} };
    { mat_t m = run(mc, 2, 10, 1); check(bit(m, 42) && !bit(m, 55), "modern: Shift-; is : with no SHIFT"); }
    { mat_t m = run(mc, 2, HOLD_MS + 10, 1); check(bit(m, 42) && !bit(m, 55), "and still none while held"); }

    // 8. A game: arrow held, Shift pressed later -- SHIFT must reach it.
    rep_t game[] = { {0, 0, {0x4F}}, {100, SHIFT, {0x4F}}, {300, 0, {0}} };
    { mat_t m = run(game, 3, 150, 0); check(bit(m, 30) && bit(m, 55), "Shift pressed during a held arrow gets through"); }

    // 9. Shift on its own is shown at once.
    rep_t sh[] = { {0, SHIFT, {0}} };
    check(bit(run(sh, 1, 1, 0), 55), "Shift alone is live");

    // 10. ErrorRollOver does not let go of everything.
    rep_t ro[] = { {0, 0, {K_A}}, {50, 0, {1,1,1,1,1,1}}, {100, 0, {K_A}} };
    check(bit(run(ro, 3, 80, 0), 1), "ErrorRollOver keeps the keys held");

    // 11. Tab: the right arrow in the modern layout, nothing in the natural.
    rep_t tab[] = { {0, 0, {0x2B}}, {60, 0, {0}} };
    { mat_t m = run(tab, 2, 10, 1); check(bit(m, 30) && !bit(m, 55), "modern: Tab is the right arrow"); }
    { mat_t m = run(tab, 2, 10, 0); int any = 0;
      for (int p = 0; p < 56; p++) any |= bit(m, p);
      check(!any, "natural: Tab types nothing"); }

    // 12. [ and ]: SHIFT-DOWN and SHIFT-RIGHT in the modern layout, typed
    //     without Shift on the PC; in the natural layout they are nothing.
    rep_t lb[] = { {0, 0, {0x2F}}, {60, 0, {0}} };
    { mat_t m = run(lb, 2, 10, 1); check(bit(m, 28) && bit(m, 55), "modern: [ is SHIFT+DOWN"); }
    rep_t rb[] = { {0, 0, {0x30}}, {60, 0, {0}} };
    { mat_t m = run(rb, 2, 10, 1); check(bit(m, 30) && bit(m, 55), "modern: ] is SHIFT+RIGHT"); }
    rep_t lbs[] = { {0, SHIFT, {0x2F}}, {60, 0, {0}} };
    { mat_t m = run(lbs, 2, 10, 1); int any = 0;
      for (int p = 0; p < 55; p++) any |= bit(m, p);   // (SHIFT itself is live)
      check(!any, "modern: Shift-[ is {, which a CoCo has not got"); }
    rep_t home[] = { {0, 0, {0x4A}}, {60, 0, {0}} };
    { mat_t m = run(home, 2, 10, 1); check(bit(m, 49) && !bit(m, 55), "modern: Home is CLEAR"); }
    { mat_t m = run(home, 2, 10, 0); check(bit(m, 49) && !bit(m, 55), "natural: Home is CLEAR"); }

    // 13. The four keyboard frames, as one firmware sends them to all three
    //     machines: each machine's keys only where that machine reads them.
    {
        uint8_t f[32];
        typing_reset(0); memset(held, 0, 6);
        modifiers = 0x05; held[0] = 0x04; held[1] = 0x41;    // Ctrl+Alt, A, F8
        kbd_payloads(f, 1000);
        check(f[16] == 0, "0xA8 byte 0: Ctrl and Alt are no CoCo 2 shortcut");
        check(f[17] == 1, "0xA8 byte 1: F8, for the CoCo 2");
        check(f[18] == 3, "0xA8 byte 2: ALT and CTRL, for the CoCo 3");
        check(f[19] == 0 && f[23] == 0, "the rest of 0xA8 is zero");
        check(f[24] == 0x05 && f[25] == 0 && f[26] == 0x04 && f[27] == 0x41,
              "0xA9: Nano09's HID report, modifiers then the keys held");
        memset(held, 0, 6); modifiers = 0;
    }

    printf(fails ? "\n%d FAILED\n" : "\nALL PASSED\n", fails);
    return fails ? 1 : 0;
}
