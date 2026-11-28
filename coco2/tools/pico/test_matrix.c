// Host test for the built-in keyboard (the archived Full CoCo design): every switch in
// keymatrix.h means something to the bridge, and the scan / debounce /
// merge code turns simulated switches into the right boot report.
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
// --- stand-ins for the Pico SDK: a simulated matrix ---
#define GPIO_IN 0
#define GPIO_OUT 1
static int dir[32];
static bool closed[5][14];
#include "keymatrix.h"
static void gpio_init(int p) { dir[p] = GPIO_IN; }
static void gpio_set_dir(int p, int d) { dir[p] = d; }
static void gpio_put(int p, int v) { (void)p; (void)v; }
static void gpio_pull_up(int p) { (void)p; }
static void busy_wait_us_32(int u) { (void)u; }
static uint32_t gpio_get_all(void) {
    uint32_t v = 0xFFFFFFFFu;
    for (int r = 0; r < KM_ROWS; r++) if (dir[KM_ROW_GPIO[r]] == GPIO_OUT)
        for (int c = 0; c < KM_COLS; c++) if (closed[r][c]) v &= ~(1u << KM_COL_GPIO[c]);
    return v;
}
#include "kmcore.h"
#include "tables.h"

static int fails;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL: " __VA_ARGS__); printf("\n"); fails++; } } while (0)

static bool known(uint8_t u) {
    if (NAT1[u]) return true;
    if (u == 0x4B || u == 0x4E || u == 0x41) return true;   // Page Up/Down, F8: extra2_byte
    for (unsigned i = 0; i < sizeof MENU_KEY / sizeof *MENU_KEY; i++) if (MENU_KEY[i].usage == u) return true;
    for (unsigned i = 0; i < sizeof EXTRA_KEY / sizeof *EXTRA_KEY; i++) if (EXTRA_KEY[i].usage == u) return true;
    for (unsigned i = 0; i < sizeof COCO3_KEY / sizeof *COCO3_KEY; i++) if (COCO3_KEY[i].usage == u) return true;
    return false;
}
static uint32_t T;
static uint8_t rep[8];
static void settle(void) { for (int i = 0; i < 2 * KM_DEBOUNCE; i++) km_poll(++T); }
static void report(void) { memset(rep, 0, 8); km_merge(rep); }
static bool has(uint8_t u) { for (int i = 2; i < 8; i++) if (rep[i] == u) return true; return false; }
static void find(uint8_t u, int *r, int *c) {
    for (int i = 0; i < KM_ROWS; i++) for (int j = 0; j < KM_COLS; j++)
        if (KM_USAGE[i][j] == u) { *r = i; *c = j; return; }
    *r = -1;
}

int main(void) {
    int nkeys = 0, coco = 0;
    for (int r = 0; r < KM_ROWS; r++) for (int c = 0; c < KM_COLS; c++) {
        uint8_t u = KM_USAGE[r][c], m = KM_MOD[r][c], k = KM_COMBO[r][c];
        if (!u && !m) { CHECK(!k, "R%dC%d: a combination on no key", r, c); continue; }
        nkeys++;
        CHECK(!(u && m), "R%dC%d is both a key and a modifier", r, c);
        if (u) CHECK(NAT1[u], "R%dC%d usage %02X is not a CoCo key", r, c, u);
        if (u && NAT1[u]) coco++;
        if (m) CHECK(m == 0x02 || m == 0x20, "R%dC%d modifier %02X", r, c, m);
        if (k) CHECK(known(k) && !NAT1[k], "R%dC%d combination %02X means nothing to the bridge", r, c, k);
    }
    CHECK(nkeys == 53, "%d keys, want 53 (a CoCo 2)", nkeys);
    bool pos[56] = {0};
    for (int r = 0; r < KM_ROWS; r++) for (int c = 0; c < KM_COLS; c++)
        if (KM_USAGE[r][c] && NAT1[KM_USAGE[r][c]]) pos[NAT1[KM_USAGE[r][c]] - 1] = true;
    int npos = 0; for (int i = 0; i < 56; i++) npos += pos[i];
    CHECK(npos == 51, "%d CoCo positions reachable, want 51 (+ SHIFT)", npos);

    km_init();
    settle(); report();
    for (int i = 0; i < 8; i++) CHECK(rep[i] == 0, "idle report byte %d = %02X", i, rep[i]);
    int ar, ac, sr = -1, sc = -1, cr, cc, mr, mc;
    find(0x04, &ar, &ac); find(KM_CLEAR_USAGE, &cr, &cc); find(0x10, &mr, &mc);
    for (int r = 0; r < KM_ROWS; r++) for (int c = 0; c < KM_COLS; c++) if (KM_MOD[r][c] == 0x02) { sr = r; sc = c; }
    CHECK(cr >= 0 && mr >= 0 && KM_COMBO[mr][mc] == 0x45, "CLEAR or M missing, or M is not the menu");

    // SHIFT-A, with a bounce first
    closed[ar][ac] = closed[sr][sc] = true;
    km_poll(++T); report();
    CHECK(rep[2] == 0, "a bounce shorter than the debounce got through");
    settle(); report();
    CHECK(rep[0] == 0x02 && rep[2] == 0x04 && rep[3] == 0, "SHIFT-A gave %02X %02X %02X", rep[0], rep[2], rep[3]);
    memset(rep, 0, 8); rep[2] = 0x05; rep[3] = 0x04; km_merge(rep);
    CHECK(rep[2] == 0x05 && rep[3] == 0x04 && rep[4] == 0, "merge with a USB keyboard gave %02X %02X %02X", rep[2], rep[3], rep[4]);
    memset(closed, 0, sizeof closed); settle();

    // seven keys: roll-over
    int n = 0;
    for (int c = 0; c < KM_COLS && n < 7; c++) if (KM_USAGE[0][c]) { closed[0][c] = true; n++; }
    settle(); report();
    CHECK(rep[2] == 0x01 && rep[7] == 0x01, "seven keys did not roll over");
    memset(closed, 0, sizeof closed); settle(); report();
    CHECK(rep[0] == 0 && rep[2] == 0, "release left %02X %02X", rep[0], rep[2]);

    // CLEAR tapped alone: nothing while it is down, a CLEAR tap when let go
    closed[cr][cc] = true; settle(); report();
    CHECK(!has(KM_CLEAR_USAGE), "CLEAR went to the CoCo before it was let go");
    closed[cr][cc] = false;
    bool tap = false;
    for (int i = 0; i < 2 * KM_DEBOUNCE; i++) {
        if (km_poll(++T)) { report(); if (has(KM_CLEAR_USAGE)) tap = true;
                            if (km_tap_done()) { report(); CHECK(!has(KM_CLEAR_USAGE), "the tap stayed down"); } }
    }
    CHECK(tap, "CLEAR tapped alone never reached the CoCo");

    // CLEAR + M: the menu key (F12) only, never CLEAR or M
    closed[cr][cc] = true; settle(); closed[mr][mc] = true;
    bool menu = false, leak = false;
    for (int i = 0; i < 2 * KM_DEBOUNCE; i++) if (km_poll(++T)) { report(); menu |= has(0x45); leak |= has(KM_CLEAR_USAGE) || has(0x10); }
    // let CLEAR go first, M still down: still the menu key
    closed[cr][cc] = false;
    for (int i = 0; i < 2 * KM_DEBOUNCE; i++) if (km_poll(++T)) { report(); leak |= has(KM_CLEAR_USAGE) || has(0x10);
                                                                   if (km_tap_done()) { report(); leak |= has(KM_CLEAR_USAGE); } }
    report(); CHECK(has(0x45), "M let go of the menu key when CLEAR came up");
    closed[mr][mc] = false; settle(); report();
    CHECK(menu && !leak && !has(0x45), "CLEAR+M: menu %d, leaked CLEAR/M %d", menu, leak);

    // CLEAR held alone past KM_CLEAR_MS: CLEAR goes down and stays
    closed[cr][cc] = true; settle();
    for (int i = 0; i < KM_CLEAR_MS; i++) km_poll(++T);
    report(); CHECK(has(KM_CLEAR_USAGE), "CLEAR held alone never reached the CoCo");
    closed[cr][cc] = false; settle(); report(); CHECK(!has(KM_CLEAR_USAGE), "held CLEAR stuck");

    // CLEAR + an ordinary key (A): both, as typed
    closed[cr][cc] = true; settle(); closed[ar][ac] = true; settle(); report();
    CHECK(has(KM_CLEAR_USAGE) && has(0x04), "CLEAR+A did not send both");
    memset(closed, 0, sizeof closed); settle(); report();
    CHECK(rep[2] == 0, "CLEAR+A left keys down");

    printf("matrix: %d keys, %d on the CoCo matrix, %s\n", nkeys, coco, fails ? "FAILED" : "all checks pass");
    return fails != 0;
}
