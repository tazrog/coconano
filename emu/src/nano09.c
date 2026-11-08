/* nano09.c -- Nano09, the Tang Nano 20K's own 6809 computer (fpga/nano09).
 *
 * Ported from nano09/tools/emu09.py and osemu.py, and made whole from
 * nano09/docs/hardware.md:
 *
 *   6809 at 4.5 MHz (XRoar's, its own instance), 32K RAM at $0000, the 32K
 *   OS ROM at $8000 with I/O at $FF00, two 8K windows onto 8 MB of SDRAM
 *   SYSTEM  ID, status, the frame / key / millisecond interrupts, counters
 *   NVC     80/40-column ring-buffer text with attributes and two font banks,
 *           the cursor, the scrolling playfield, 160x200x16 and 320x200x4
 *           graphics, the 16-entry 12-bit palette, 16 sprites
 *   SD      a byte-wide SPI port onto a card: the folder as a FAT32 image
 *   KBD     the HID report held now, and a 16-deep queue of key events
 *   JOY     the CoCo's DAC-and-comparator interface, and the direct reads
 *   SOUND   an 8-bit DAC and three square-wave voices
 */
#include "top-config.h"
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include "delegate.h"
#include "part.h"
#include "mc6809/mc6809.h"
#include "emu.h"

extern const struct partdb_entry mc6809_part;
static struct MC6809 *cpu;

#define N_HZ      4500000
#define N_FRAME   75075                    /* cycles a frame: 59.94 Hz */
#define N_VBLANK  (N_FRAME * 480 / 525)    /* where vertical blanking begins */

uint8_t n09_rom[32768], n09_font0[8192];
int     n09_rom_ok;
static uint8_t nram[32768], vram[16384], font[8192], pram[4096];
static uint8_t *sdram;
static uint32_t pal[16];
static unsigned long long ncyc, frame_start;
static int field_done;

/* ---- registers ---------------------------------------------------------------- */
static uint8_t irqstat, irqen, sysctl, mmuctl, cold = 1;
static uint16_t wbank[2];
static uint8_t frames;
static uint8_t vmode = 0x5c, vborder, palidx, palrg, curshape = 0xfe, vrows = 28, pfctl;
static uint16_t vaddr, faddr, cur, vstart, scx, paddr;
static uint8_t sprsel, sprstat; static uint16_t sprcolm;
static struct { uint16_t x; uint8_t y, pat; } spr[16];
static uint8_t joyctl;
static uint8_t snd[8];

/* ---- the keyboard: what the host gives us ---------------------------------------- */
static uint8_t held[6], rawmod;
static struct { uint8_t mod, key; } kq[16];
static int kqn, kqover;

void n09_key(int usage, int down, int mods) {
	rawmod = mods;
	if (usage >= 0xe0) return;                 /* modifiers: in the bitmap, not the report */
	if (down) {
		for (int i = 0; i < 6; i++) if (held[i] == usage) return;
		for (int i = 0; i < 6; i++) if (!held[i]) { held[i] = usage; break; }
		if (kqn < 16) { kq[kqn].mod = mods; kq[kqn].key = usage; kqn++; }
		else kqover = 1;
	} else
		for (int i = 0; i < 6; i++) if (held[i] == usage) held[i] = 0;
}
void n09_keys_clear(void) { memset(held, 0, sizeof held); rawmod = 0; }

/* ---- the SD card, in SPI mode (osemu.py's SDCard) --------------------------------- */
static uint8_t *card; static long card_len;
static int card_dirty; static unsigned long long card_wrote;
static uint8_t sd_ctl, sd_rx = 0xff;
static uint8_t sd_out[530]; static int sd_on, sd_oi;
static uint8_t sd_cmd[6]; static int sd_cn;
static int sd_inited, sd_acmd;
static int sd_wr, sd_wstate; static long sd_waddr; static uint8_t sd_wbuf[514]; static int sd_wn;

static void sd_queue(const uint8_t *b, int n) { memcpy(sd_out, b, n); sd_on = n; sd_oi = 0; }
static void sd_run(void) {
	int n = sd_cmd[0] & 0x3f;
	uint32_t arg = (uint32_t)sd_cmd[1] << 24 | sd_cmd[2] << 16 | sd_cmd[3] << 8 | sd_cmd[4];
	int was_a = sd_acmd;
	sd_acmd = n == 55;
	uint8_t r[530]; int k = 0;
	r[k++] = 0xff;
	if (n == 0) { sd_inited = 0; r[k++] = 0x01; }
	else if (n == 8) { r[k++] = 1; r[k++] = 0; r[k++] = 0; r[k++] = 1; r[k++] = 0xaa; }
	else if (n == 55) r[k++] = sd_inited ? 0 : 1;
	else if (n == 41 && was_a) { sd_inited = 1; r[k++] = 0; }
	else if (n == 58) { r[k++] = 0; r[k++] = 0xc0; r[k++] = 0xff; r[k++] = 0x80; r[k++] = 0; }
	else if (n == 16) r[k++] = 0;
	else if (n == 17 || n == 24) {
		long a = (long)arg * 512;
		if (!card || a + 512 > card_len) r[k++] = 0x04;
		else if (n == 17) {
			r[k++] = 0; r[k++] = 0xff; r[k++] = 0xff; r[k++] = 0xfe;
			memcpy(r + k, card + a, 512); k += 512; r[k++] = 0; r[k++] = 0;
		} else { r[k++] = 0; sd_wr = 1; sd_wstate = 0; sd_waddr = a; sd_wn = 0; }
	} else r[k++] = 0x04;
	sd_queue(r, k);
}
static uint8_t sd_xfer(uint8_t tx) {
	if (!(sd_ctl & 1)) { sd_on = sd_oi = 0; sd_cn = 0; sd_wr = 0; return 0xff; }
	if (sd_wr && sd_oi >= sd_on) {             /* a block coming in */
		if (sd_wstate == 0) { if (tx == 0xfe) sd_wstate = 1; return 0xff; }
		sd_wbuf[sd_wn++] = tx;
		if (sd_wn == 514) {
			memcpy(card + sd_waddr, sd_wbuf, 512);
			card_dirty = 1; card_wrote = ncyc;
			sd_wr = 0;
			uint8_t ok[4] = {0x05, 0, 0, 0}; sd_queue(ok, 4);
		}
		return 0xff;
	}
	uint8_t ret = sd_oi < sd_on ? sd_out[sd_oi++] : 0xff;
	if (sd_cn || (sd_oi >= sd_on && tx != 0xff && (tx & 0xc0) == 0x40)) {
		sd_cmd[sd_cn++] = tx;
		if (sd_cn == 6) { sd_run(); sd_cn = 0; }
	}
	return ret;
}

/* ---- sound ---------------------------------------------------------------------- */
static int16_t nabuf[8192]; static int nalen;
static double vph[3]; static unsigned long long next_sample;
static double dcx, dcy;
static void sound_sample(void) {
	double s = ((int)snd[0] - 128) * 64.0;
	for (int v = 0; v < 3; v++) {
		unsigned per = snd[2 + 2 * v] | ((snd[3 + 2 * v] & 15) << 8), vol = snd[3 + 2 * v] >> 4;
		if (!per || !vol) continue;
		vph[v] += 105468.75 / per / AUDIO_RATE;
		if (vph[v] >= 1) vph[v] -= (int)vph[v];
		s += (vph[v] < 0.5 ? 1 : -1) * vol * 500.0;
	}
	double y = s - dcx + 0.9995 * dcy; dcx = s; dcy = y;
	int v = muted ? 0 : (int)(y * volume / 10);
	if (nalen < 8192) nabuf[nalen++] = v > 32767 ? 32767 : v < -32768 ? -32768 : v;
}
int n09_audio_take(int16_t *out, int max) {
	int n = nalen < max ? nalen : max;
	memcpy(out, nabuf, n * 2); memmove(nabuf, nabuf + n, (nalen - n) * 2); nalen -= n;
	return n;
}

/* ---- the bus ---------------------------------------------------------------------- */
static long win(uint16_t a) {
	if (mmuctl && a >= 0x8000 && a < 0xc000) {
		int w = (a - 0x8000) >> 13;
		if (mmuctl & (1 << w)) return (long)(wbank[w] & 1023) * 8192 + (a & 0x1fff);
	}
	return -1;
}
static int vblank(void) { return (ncyc - frame_start) >= N_VBLANK; }

static uint8_t n_rd(uint16_t a) {
	if (a < 0x8000) return nram[a];
	if (a < 0xff00) { long i = win(a); return i >= 0 ? sdram[i] : n09_rom[a - 0x8000]; }
	if (a >= 0xfff0) return n09_rom[a - 0x8000];
	int r = a & 0xff;
	switch (r) {
	case 0x00: return 0x09;
	case 0x01: return 0x22;
	case 0x02: return 0x80 | (cold ? 0x40 : 0) | 0x02 | vblank();
	case 0x03: return irqstat | (kqn ? 2 : 0);
	case 0x04: return irqen;
	case 0x05: return frames;
	case 0x06: return (ncyc / 4500) & 0xff;
	case 0x07: return ((ncyc / 4500) >> 8) & 0xff;
	case 0x09: return sysctl;
	case 0x0a: return mmuctl;
	case 0x0b: return wbank[0] >> 8; case 0x0c: return wbank[0] & 0xff;
	case 0x0d: return wbank[1] >> 8; case 0x0e: return wbank[1] & 0xff;
	case 0x10: return vmode;
	case 0x14: { uint8_t v = vram[vaddr]; vaddr = (vaddr + 1) & 0x3fff; return v; }
	case 0x17: { uint8_t v = font[faddr]; faddr = (faddr + 1) & 0x1fff; return v; }
	case 0x20: { uint8_t v = sd_rx; if (sd_ctl & 4) sd_rx = sd_xfer(0xff); return v; }
	case 0x21: return sd_ctl;
	case 0x22: return 0;
	case 0x30: return (kqn ? 1 : 0) | (kqover ? 2 : 0) | 4;
	case 0x31: return kqn ? kq[0].mod : 0;
	case 0x32: { if (!kqn) return 0; uint8_t k = kq[0].key; memmove(kq, kq + 1, --kqn * sizeof *kq); return k; }
	case 0x34: return rawmod;
	case 0x40: {
		int sel = joyctl & 3, dac = joyctl >> 2;
		return (joy[sel] >= dac ? 0x80 : 0) | ((fire_btn & 2) ? 0 : 2) | ((fire_btn & 1) ? 0 : 1);
	}
	case 0x41: case 0x42: case 0x43: case 0x44: return joy[r - 0x41];
	case 0x45: return fire_btn & 3;
	case 0x60: return vrows;
	case 0x77: { uint8_t v = pram[paddr]; paddr = (paddr + 1) & 0xfff; return v; }
	case 0x78: return sprstat;
	case 0x79: return sprcolm >> 8;
	case 0x7a: return sprcolm & 0xff;
	}
	if (r >= 0x36 && r <= 0x3b) return held[r - 0x36];
	return 0xff;
}

static void n_wr(uint16_t a, uint8_t v) {
	if (a < 0x8000) { nram[a] = v; return; }
	if (a < 0xff00) { long i = win(a); if (i >= 0) sdram[i] = v; return; }
	int r = a & 0xff;
	switch (r) {
	case 0x02: cold = 0; break;
	case 0x03: irqstat &= ~v; break;
	case 0x04: irqen = v & 7; break;
	case 0x09: sysctl = v; break;
	case 0x0a: mmuctl = v & 3; break;
	case 0x0b: wbank[0] = (v << 8) | (wbank[0] & 0xff); break;
	case 0x0c: wbank[0] = (wbank[0] & 0xff00) | v; break;
	case 0x0d: wbank[1] = (v << 8) | (wbank[1] & 0xff); break;
	case 0x0e: wbank[1] = (wbank[1] & 0xff00) | v; break;
	case 0x10: vmode = v; break;
	case 0x11: vborder = v; break;
	case 0x12: vaddr = ((v & 0x3f) << 8) | (vaddr & 0xff); break;
	case 0x13: vaddr = (vaddr & 0x3f00) | v; break;
	case 0x14: vram[vaddr] = v; vaddr = (vaddr + 1) & 0x3fff; break;
	case 0x15: faddr = ((v & 0x1f) << 8) | (faddr & 0xff); break;
	case 0x16: faddr = (faddr & 0x1f00) | v; break;
	case 0x17: font[faddr] = v; faddr = (faddr + 1) & 0x1fff; break;
	case 0x18: palidx = v & 15; break;
	case 0x19: palrg = v; break;
	case 0x1a:
		pal[palidx] = ((uint32_t)(palrg >> 4) * 17) << 16 | ((palrg & 15) * 17) << 8 | (v & 15) * 17;
		palidx = (palidx + 1) & 15;
		break;
	case 0x1b: cur = ((v & 15) << 8) | (cur & 0xff); break;
	case 0x1c: cur = (cur & 0xf00) | v; break;
	case 0x1d: vstart = ((v & 15) << 8) | (vstart & 0xff); break;
	case 0x1e: vstart = (vstart & 0xf00) | v; break;
	case 0x1f: curshape = v; break;
	case 0x20: sd_rx = sd_xfer(v); break;
	case 0x21: sd_ctl = v; if (!(v & 1)) { sd_on = sd_oi = 0; sd_cn = 0; sd_wr = 0; } break;
	case 0x33: kqover = 0; break;
	case 0x40: joyctl = v; break;
	case 0x60: vrows = v; break;
	case 0x61: pfctl = v; break;
	case 0x62: scx = ((v & 1) << 8) | (scx & 0xff); break;
	case 0x63: scx = (scx & 0x100) | v; break;
	case 0x70: sprsel = v & 15; break;
	case 0x71: spr[sprsel].x = ((v & 1) << 8) | (spr[sprsel].x & 0xff); break;
	case 0x72: spr[sprsel].x = (spr[sprsel].x & 0x100) | v; break;
	case 0x73: spr[sprsel].y = v; break;
	case 0x74: spr[sprsel].pat = v; break;
	case 0x75: paddr = ((v & 15) << 8) | (paddr & 0xff); break;
	case 0x76: paddr = (paddr & 0xf00) | v; break;
	case 0x77: pram[paddr] = v; paddr = (paddr + 1) & 0xfff; break;
	}
	if (r >= 0x50 && r <= 0x57) snd[r - 0x50] = v;
}

/* ---- the picture: 720 x 480, the picture 640 wide in the middle -------------------- */
static void draw_sprites(void);
static void render(void) {
	fb_h = 480;
	uint32_t bord = pal[vborder & 15];
	for (int i = 0; i < FB_W * 480; i++) fb[i] = bord;
	if (vmode & 8) {
		int m = vmode & 3;
		if (m == 0) {                          /* text */
			int wide = (vmode & 4) != 0, cols = wide ? 40 : 80, rows = vrows ? (vrows > 30 ? 30 : vrows) : 28;
			int ttop = (480 - rows * 16) / 2, total = rows * cols, bank = (vmode & 0x40) ? 0x1000 : 0;
			int blink_on = (vmode & 0x20) || ((ncyc / (N_HZ / 4)) & 1) == 0;
			for (int r = 0; r < rows; r++) {
				int pf = wide && (pfctl & 0x80) && r >= (pfctl & 31);
				for (int y = 0; y < 16; y++) {
					uint32_t *row = fb + (ttop + r * 16 + y) * FB_W + 40;
					for (int x = 0; x < 640; x++) {
						int cell, gx;
						if (pf) {                  /* the playfield: a 64-wide map, scrolled */
							int sx = x / 2 + (scx & 7);
							cell = 0x600 + (r - (pfctl & 31)) * 64 + (((sx >> 3) + (scx >> 3)) & 63);
							gx = sx & 7;
						} else {
							int col = wide ? x / 16 : x / 8;
							cell = (vstart + r * cols + col) % total;
							gx = wide ? (x / 2) & 7 : x & 7;
						}
						uint8_t ch = vram[cell & 0x3fff], at = vram[(0x1000 + cell) & 0x3fff];
						int on = (font[bank + ch * 16 + y] >> (7 - gx)) & 1;
						if (!pf && (vmode & 0x10) && blink_on && cell == (cur % total)
						    && y >= (curshape & 15) && y <= (curshape >> 4)) on = !on;
						row[x] = on ? pal[at & 15] : pal[at >> 4];
					}
				}
			}
		} else {                               /* graphics: 80 bytes a line, 200 lines */
			for (int y = 0; y < 200; y++) {
				uint32_t *r0 = fb + (40 + 2 * y) * FB_W + 40, *r1 = r0 + FB_W;
				for (int x = 0; x < 640; x++) {
					int idx;
					if (m == 1) { uint8_t b = vram[y * 80 + x / 8]; idx = (x & 4) ? b & 15 : b >> 4; }
					else { uint8_t b = vram[y * 80 + x / 8]; idx = 4 * ((vborder >> 4) & 3) + ((b >> (6 - 2 * ((x / 2) & 3))) & 3); }
					r0[x] = r1[x] = pal[idx & 15];
				}
			}
		}
	}
	if (vmode & 0x80) draw_sprites();
}

/* 16 x 16 in 16 colours, each pixel 2 x 2; X 16, Y 16 the top-left; 8 a line;
   lower numbers in front; overlaps and crowded lines flagged */
static void draw_sprites(void) {
	static uint8_t owner[240][320];
	memset(owner, 0xff, sizeof owner);
	uint8_t stat = 0; uint16_t colm = 0;
	int perline[256] = {0};
	for (int n = 0; n < 16; n++) {
		if (!(spr[n].pat & 0x80)) continue;
		int base = (spr[n].pat & 31) * 128, fh = (spr[n].pat >> 6) & 1, fv = (spr[n].pat >> 5) & 1;
		for (int y = 0; y < 16; y++) {
			int sy = spr[n].y - 16 + y;
			if (sy < 0 || sy >= 240) continue;
			if (++perline[sy] > 8) { stat |= 2; continue; }
			for (int x = 0; x < 16; x++) {
				int px = fh ? 15 - x : x, py = fv ? 15 - y : y;
				uint8_t b = pram[base + py * 8 + px / 2];
				int ci = (px & 1) ? b & 15 : b >> 4;
				int sx = spr[n].x - 16 + x;
				if (!ci || sx < 0 || sx >= 320) continue;
				if (owner[sy][sx] != 0xff) { stat |= 1; colm |= 1 << n; colm |= 1 << owner[sy][sx]; continue; }
				owner[sy][sx] = n;
				uint32_t c = pal[ci];
				uint32_t *p = fb + (2 * sy) * FB_W + 40 + 2 * sx;
				p[0] = p[1] = p[FB_W] = p[FB_W + 1] = c;
			}
		}
	}
	sprstat = stat; sprcolm = colm;
}

/* ---- running ---------------------------------------------------------------------- */
static void n_tick(void) {
	ncyc++;
	static unsigned long long next_ms;
	if (ncyc >= next_ms) { next_ms = ncyc + 4500; irqstat |= 4; }
	next_sample += AUDIO_RATE;               /* 48000 samples in every 4.5 million cycles */
	while (next_sample >= N_HZ) { next_sample -= N_HZ; sound_sample(); }
	static int was_vb;
	int vb = vblank();
	if (vb && !was_vb) { irqstat |= 1; frames++; }
	was_vb = vb;
	if (ncyc - frame_start >= N_FRAME) { frame_start += N_FRAME; field_done = 1; cpu->running = 0; }
	cpu->irq = ((irqstat | (kqn ? 2 : 0)) & irqen) != 0;
	if ((ncyc & 255) == 0) cpu->running = 0;
}
static void n_mem_cycle(void *sptr, bool rnw, uint16_t a) {
	(void)sptr;
	if (rnw) cpu->D = n_rd(a); else n_wr(a, cpu->D);
	n_tick();
}

static const uint32_t PAL0[16] = {0x000000, 0x0000aa, 0x00aa00, 0x00aaaa, 0xaa0000, 0xaa00aa, 0xaa5500, 0xaaaaaa,
	0x555555, 0x5555ff, 0x44ff22, 0x003311, 0xffbb00, 0xff7700, 0xffff55, 0xffffff};

/* the OS ROM and the fonts: ~/.config/coconano-emu/nano09/os.bin and font.hex
   if they are there, else the copies build.sh found in the nano09 project */
#if __has_include("n09data.inc")
#include "n09data.inc"
#define N09_EMBEDDED 1
#endif
static int load_hex(const char *path, uint8_t *out, int max) {
	FILE *f = fopen(path, "r");
	if (!f) return 0;
	char ln[64]; int n = 0;
	while (n < max && fgets(ln, sizeof ln, f)) if (ln[0] != '/' && ln[0] != '\n') out[n++] = (uint8_t)strtoul(ln, NULL, 16);
	fclose(f);
	return n;
}
static void load_rom(void) {
	char d[1024], p[1100];
	const char *x = getenv("XDG_CONFIG_HOME"), *h = getenv("HOME");
	if (x && *x) snprintf(d, sizeof d, "%s/coconano-emu/nano09", x);
	else snprintf(d, sizeof d, "%s/.config/coconano-emu/nano09", h ? h : ".");
	snprintf(p, sizeof p, "%s/os.bin", d);
	FILE *f = fopen(p, "rb");
	if (f) { n09_rom_ok = fread(n09_rom, 1, sizeof n09_rom, f) == sizeof n09_rom; fclose(f); }
	snprintf(p, sizeof p, "%s/font.hex", d);
	int fonts = load_hex(p, n09_font0, sizeof n09_font0);
#ifdef N09_EMBEDDED
	if (!n09_rom_ok) { memcpy(n09_rom, N09_ROM, sizeof n09_rom); n09_rom_ok = 1; }
	if (fonts < (int)sizeof n09_font0) memcpy(n09_font0, N09_FONT, sizeof n09_font0);
#else
	(void)fonts;
#endif
}

void n09_init(void) {
	if (cpu) return;
	load_rom();
	sdram = calloc(8 << 20, 1);
	struct part *p = mc6809_part.funcs->allocate();
	cpu = (struct MC6809 *)p;
	mc6809_part.funcs->initialise(p, NULL);
	cpu->mem_cycle = DELEGATE_AS2(void, bool, uint16, n_mem_cycle, NULL);
}

void n09_reset(int hard) {
	n09_init();
	memcpy(font, n09_font0, sizeof font);   /* the fonts, as the bitstream loads them */
	memcpy(pal, PAL0, sizeof pal);
	irqstat = irqen = 0; mmuctl = 0; sysctl = 0;
	vmode = 0x5c; vborder = 0; vrows = 28; pfctl = 0; scx = 0; vstart = 0;
	for (int i = 0; i < 16; i++) spr[i].pat = 0;
	memset(snd, 0, sizeof snd); snd[0] = 128;
	sd_ctl = 0; sd_on = sd_oi = sd_cn = 0; sd_wr = 0;
	kqn = 0; kqover = 0;
	if (hard) { cold = 1; memset(nram, 0, sizeof nram); }
	cpu_held = !n09_rom_ok;
	cpu->halt = cpu->nmi = cpu->irq = cpu->firq = 0;
	cpu->reset(cpu);
}

void n09_card(uint8_t *image, long len) { card = image; card_len = len; card_dirty = 0; }
int  n09_card_dirty(void) {                /* written, and quiet for a second since */
	return card_dirty && ncyc - card_wrote > N_HZ;
}
void n09_card_clean(void) { card_dirty = 0; }

void n09_run_field(void) {
	field_done = 0;
	while (!field_done) {
		if (cpu_held) { for (int i = 0; i < 256 && !field_done; i++) n_tick(); continue; }
		cpu->running = 1;
		cpu->run(cpu);
	}
	render();
}

uint8_t n09_peek(uint16_t a) { return a < 0x8000 ? nram[a] : 0xff; }

/* the text screen, for the tests */
void n09_text(char *out, int len) {
	int wide = (vmode & 4) != 0, cols = wide ? 40 : 80, rows = vrows ? vrows : 28, total = rows * cols, k = 0;
	for (int r = 0; r < rows && k < len - cols - 2; r++) {
		for (int c = 0; c < cols; c++) {
			uint8_t ch = vram[(vstart + r * cols + c) % total];
			out[k++] = ch >= 32 && ch < 127 ? ch : ' ';
		}
		while (k > 0 && out[k - 1] == ' ') k--;
		out[k++] = '\n';
	}
	out[k] = 0;
}
