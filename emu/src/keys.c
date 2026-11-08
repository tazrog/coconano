/* keys.c -- the PC keyboard as the CoCo's matrix, exactly as the Nano's Pico
 * bridge makes it (tools/pico/coco_kbd.c): the same tables, and the same
 * strokes, which decide SHIFT once as a key goes down and show each key for
 * at least 40 ms, so fast typing reaches Color BASIC as it was typed.
 *
 * SDL's scancodes are the USB HID usage codes, so the tables carry over
 * unchanged.  COCO NATURAL is positional; PC MODERN types what is printed on
 * the key.
 */
#include <string.h>
#include <stdbool.h>
#include "emu.h"

#define HOLD_MS     40
#define GAP_MS      20
#define MAX_STROKES 16
#define POS_SHIFT   55

static const int8_t NAT1[256] = {
	[0x04] =  2, [0x05] =  3, [0x06] =  4, [0x07] =  5, [0x08] =  6,
	[0x09] =  7, [0x0A] =  8, [0x0B] =  9, [0x0C] = 10, [0x0D] = 11,
	[0x0E] = 12, [0x0F] = 13, [0x10] = 14, [0x11] = 15, [0x12] = 16,
	[0x13] = 17, [0x14] = 18, [0x15] = 19, [0x16] = 20, [0x17] = 21,
	[0x18] = 22, [0x19] = 23, [0x1A] = 24, [0x1B] = 25, [0x1C] = 26,
	[0x1D] = 27,
	[0x1E] = 34, [0x1F] = 35, [0x20] = 36, [0x21] = 37, [0x22] = 38,
	[0x23] = 39, [0x24] = 40, [0x25] = 41, [0x26] = 42, [0x27] = 33,
	[0x28] = 49,   /* Enter */
	[0x58] = 49,   /* keypad Enter */
	[0x29] = 51,   /* Esc -> BREAK */
	[0x2A] = 30,   /* Backspace -> left arrow */
	[0x2C] = 32,   /* Space */
	[0x2D] = 46,   /* - */
	[0x2E] = 46,   /* = */
	[0x33] = 44,   /* ; */
	[0x34] = 43,   /* ' -> : */
	[0x35] =  1,   /* ` -> @ */
	[0x36] = 45,   /* , */
	[0x37] = 47,   /* . */
	[0x38] = 48,   /* / */
	[0x4A] = 50,   /* Home -> CLEAR */
	[0x4F] = 31,   /* Right */
	[0x50] = 30,   /* Left */
	[0x51] = 29,   /* Down */
	[0x52] = 28,   /* Up */
};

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
	{'[',28,true },{']',30,true },
};

static const char_key_t *char_key(char c) {
	for (unsigned i = 0; i < sizeof CHAR_KEY / sizeof *CHAR_KEY; i++)
		if (CHAR_KEY[i].ch == c) return &CHAR_KEY[i];
	return NULL;
}
static const pc_key_t *pc_key(uint8_t u) {
	for (unsigned i = 0; i < sizeof PC_KEY / sizeof *PC_KEY; i++)
		if (PC_KEY[i].usage == u) return &PC_KEY[i];
	return NULL;
}
/* the CoCo 3's own four, in row 6 beside SHIFT: ALT, CTRL, F1, F2 (coco3_top) */
static int coco3_pos(int u) {
	if (machine != M_COCO3) return -1;
	switch (u) {
	case 0xe2: return 51;                      /* left Alt: ALT (AltGr stays out) */
	case 0xe0: case 0xe4: return 52;           /* either Ctrl: CTRL */
	case 0x3a: return 53;                      /* F1 */
	case 0x3b: return 54;                      /* F2 */
	}
	return -1;
}
static int nat_pos(int u) {
	int c3 = coco3_pos(u);
	if (c3 >= 0) return c3;
	return (u >= 0 && u < 256 && NAT1[u]) ? NAT1[u] - 1 : -1;
}

typedef struct {
	uint8_t  usage;
	bool     started, released;
	unsigned start;
	int8_t   pos[2], shift[2];
	bool     sym;
} stroke_t;
static stroke_t strokes[MAX_STROKES];
static int n_strokes;
static unsigned last_off[2][56];
static int live_shift;

void keys_clear(void) { n_strokes = 0; memset(keys, 0, 8); }

static void stroke_drop(int i, unsigned now) {
	if (strokes[i].started)
		for (int l = 0; l < 2; l++) if (strokes[i].pos[l] >= 0) last_off[l][strokes[i].pos[l]] = now;
	memmove(&strokes[i], &strokes[i + 1], (size_t)(n_strokes - i - 1) * sizeof *strokes);
	n_strokes--;
}

void keys_down(int u, int shift, unsigned now) {
	live_shift = shift;
	if (u < 4 || u > 255) return;
	stroke_t k; memset(&k, 0, sizeof k);
	k.usage = u;
	k.pos[0] = (int8_t)nat_pos(u);
	k.shift[0] = shift;
	const pc_key_t *p = pc_key(u);
	if (p) {
		const char_key_t *t = char_key(shift ? p->shifted : p->plain);
		k.pos[1] = t ? t->pos : -1;
		k.shift[1] = t ? t->shift : 0;
		k.sym = true;
	} else {
		k.pos[1] = (u == 0x2B) ? (int8_t)nat_pos(0x4F) : k.pos[0];   /* Tab: the right arrow */
		k.shift[1] = shift;
	}
	if (k.pos[0] < 0 && k.pos[1] < 0) return;
	if (n_strokes == MAX_STROKES) stroke_drop(0, now);
	strokes[n_strokes++] = k;
}

void keys_up(int u) {
	for (int i = 0; i < n_strokes; i++)
		if (strokes[i].usage == u && !strokes[i].released) { strokes[i].released = true; return; }
}

void keys_shift(int down) { live_shift = down; }

static bool can_start(int i, unsigned now) {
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

void keys_tick(unsigned now) {
	for (int i = 0; i < n_strokes; ) {
		const stroke_t *s = &strokes[i];
		if (s->started && s->released && now - s->start >= HOLD_MS) stroke_drop(i, now);
		else i++;
	}
	for (int i = 0; i < n_strokes; i++) {
		if (strokes[i].started) continue;
		if (!can_start(i, now)) break;
		strokes[i].started = true;
		strokes[i].start = now;
	}
	int l = (settings & SET_KBD_PC) ? 1 : 0;
	uint8_t m[8] = {0};
	const stroke_t *young = NULL;
	int want = -1;
	for (int i = 0; i < n_strokes; i++) {
		const stroke_t *s = &strokes[i];
		if (!s->started || s->pos[l] < 0) continue;
		m[s->pos[l] >> 3] |= 1u << (s->pos[l] & 7);
		if (now - s->start < HOLD_MS && (!young || s->start >= young->start)) young = s;
		if (l == 1 && s->sym) { if (s->shift[1]) want = 1; else if (want == -1) want = 0; }
	}
	int sh = young ? young->shift[l] != 0 : want != -1 ? want == 1 : live_shift;
	if (sh) m[POS_SHIFT >> 3] |= 1u << (POS_SHIFT & 7);
	/* the matrix: position r*8+c is row r, column c; keys[c] holds the rows */
	memset(keys, 0, 8);
	for (int pos = 0; pos < 56; pos++)
		if (m[pos >> 3] & (1u << (pos & 7))) keys[pos % 8] |= 1 << (pos / 8);
}
