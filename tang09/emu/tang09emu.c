/* tang09emu.c -- an emulator of the Tang09 computer, for developing programs
 * and for testing TangOS.
 *
 * The 6809 is XRoar's (GPL v3+, from the CoCo Nano emulator's build tree);
 * everything else -- the memory map, MMU, video with its text, bitmap,
 * sprites and palette, the keyboard queue, the SD card in SPI mode, timers,
 * interrupts, the blitter, the multiplier, the joysticks -- is modelled on
 * docs/memory_map.md, register for register, so a program that works here
 * works on the board.  (Timing is not modelled: no SDRAM wait states.)
 *
 *   tang09emu [options]
 *     --rom FILE        TangOS ROM image (12 KB, $C000-$EFFF); default build/rom.bin
 *     --card DIR        a folder, presented as the SD card (FAT32)
 *     --img FILE        or a raw card image
 *     --frames N        run N frames (1/60 s) then stop      (headless)
 *     --type TEXT       type TEXT: \n = Enter, {UP} {DOWN} {LEFT} {RIGHT} {TAB}
 *                       {ESC} {BS} {DEL} {HOME} {END} {F1}..{F12} {CTRLC}
 *                       {PGUP} {PGDN} {^S} = Ctrl+S (any letter)  {WAIT n} = n frames
 *     --text            print the text screen at the end
 *     --png FILE        save the screen as a PNG at the end
 *     --window          open a window (needs a build with SDL2)
 *     --dump FILE       save the card image at the end (to check it with fsck.fat)
 *     (headless runs with --card write what TangOS changed back into the folder)
 */
#include "top-config.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <ctype.h>
#include "delegate.h"
#include "part.h"
#include "mc6809/mc6809.h"
#include "fat32.h"
#ifdef USE_SDL
#include <SDL.h>
#endif

extern const struct partdb_entry mc6809_part;
static struct MC6809 *cpu;

/* ---- memory ---------------------------------------------------------------- */
static uint8_t *sdram;                       /* 8 MB */
static uint8_t rom[12288], osram[4096];
static uint8_t tchar[8192], tattr[8192], font[4096], spra[32][8], pal[256][3], pat[16384];

/* ---- registers --------------------------------------------------------------- */
static uint8_t sys_ctrl = 0x03, irq_stat, irq_en, firq_en, frame_cnt;
static uint16_t tmr_reload, mmu[8];
static uint32_t ms_latch;
static uint8_t vmode = 0x80, vctrl = 0x10, bm_palhi, txt_pal, backdrop, txt_scroll;
static uint8_t cur_row, cur_col, cur_ctl = 3, txt_attr = 7;
static uint32_t bm_base = 0x100000; static uint16_t bm_stride = 1280, vaddr, raster;
static uint32_t bl_src, bl_dst; static uint16_t bl_w, bl_h, bl_ss, bl_ds; static uint8_t bl_fill;
static uint8_t kctrl = 1, snd[16], dac, leds; static uint16_t mul_a, mul_b;
static uint8_t joy[4] = {128, 128, 128, 128}, joybtn, joystat;

/* ---- time -------------------------------------------------------------------- */
static const double MHZ[4] = {1.8, 4.05, 5.4, 8.1};
static double t_us;                          /* emulated time, microseconds */
static double frame_t0;
static uint64_t frames;
static int field_done;
static double tmr_next;
static int vbl_was, ras_line_was = -1;
#define FRAME_US (1e6 / 60.0)

static int beam_line(void) { return (int)((t_us - frame_t0) / FRAME_US * 750.0) % 750; }

/* ---- keyboard ---------------------------------------------------------------- */
static struct { uint8_t mod, key; } kq[16];
static int kqn, kq_over;
static uint8_t held_mod, held[6];
static void key_push(uint8_t mod, uint8_t key) {
	if (kqn < 16) { kq[kqn].mod = mod; kq[kqn].key = key; kqn++; } else kq_over = 1;
}

/* ---- SD card in SPI mode (from the CoCo Nano emulator's Nano09 model) ------------ */
static uint8_t *card; static long card_len;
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
	if (!card) { sd_queue(r, k); return; }      /* no card: the line stays high */
	if (n == 0) { sd_inited = 0; r[k++] = 0x01; }
	else if (n == 8) { r[k++] = 1; r[k++] = 0; r[k++] = 0; r[k++] = 1; r[k++] = 0xaa; }
	else if (n == 55) r[k++] = sd_inited ? 0 : 1;
	else if (n == 41 && was_a) { sd_inited = 1; r[k++] = 0; }
	else if (n == 58) { r[k++] = 0; r[k++] = 0xc0; r[k++] = 0xff; r[k++] = 0x80; r[k++] = 0; }
	else if (n == 16) r[k++] = 0;
	else if (n == 17 || n == 24) {
		long a = (long)arg * 512;
		if (getenv("T09_SDLOG")) fprintf(stderr, "%s %lu\n", n == 17 ? "rd" : "WR", (unsigned long)arg);
		if (a + 512 > card_len) r[k++] = 0x04;
		else if (n == 17) {
			r[k++] = 0; r[k++] = 0xff; r[k++] = 0xff; r[k++] = 0xfe;
			memcpy(r + k, card + a, 512); k += 512; r[k++] = 0; r[k++] = 0;
		} else { r[k++] = 0; sd_wr = 1; sd_wstate = 0; sd_waddr = a; sd_wn = 0; }
	} else r[k++] = 0x04;
	sd_queue(r, k);
}
static int card_dirty;
static uint8_t sd_xfer(uint8_t tx) {
	if (!(sd_ctl & 1)) { sd_on = sd_oi = 0; sd_cn = 0; sd_wr = 0; return 0xff; }
	if (sd_ctl & 8) return 0xff;                 /* slot 2: nothing there */
	if (sd_wr) {
		if (sd_wstate == 0) {                    /* the R1 first, then wait for the token */
			uint8_t v = sd_oi < sd_on ? sd_out[sd_oi++] : 0xff;
			if (tx == 0xfe) { sd_wstate = 1; sd_wn = 0; }
			return v;
		}
		if (sd_wstate == 1) {
			sd_wbuf[sd_wn++] = tx;
			if (sd_wn == 514) {
				memcpy(card + sd_waddr, sd_wbuf, 512); card_dirty = 1;
				sd_wstate = 2; uint8_t r[3] = {0xe5, 0x00, 0xff}; sd_queue(r, 3);
			}
			return 0xff;
		}
		if (sd_oi < sd_on) { uint8_t v = sd_out[sd_oi++]; if (sd_oi == sd_on) sd_wr = 0; return v; }
		sd_wr = 0; return 0xff;
	}
	uint8_t v = sd_oi < sd_on ? sd_out[sd_oi++] : 0xff;
	if (sd_cn == 0 && (tx & 0xc0) == 0x40) { sd_cmd[sd_cn++] = tx; }
	else if (sd_cn > 0) { sd_cmd[sd_cn++] = tx; if (sd_cn == 6) { sd_cn = 0; sd_run(); } }
	return v;
}

/* ---- the blitter (instant) ----------------------------------------------------- */
static void blit(uint8_t op) {
	for (unsigned y = 0; y < bl_h; y++)
		for (unsigned x = 0; x < bl_w; x++) {
			uint32_t d = (bl_dst + y * bl_ds + x) & 0x7fffff;
			uint32_t s = (bl_src + y * bl_ss + x) & 0x7fffff;
			if (op == 0) sdram[d] = bl_fill;
			else if (op == 1) sdram[d] = sdram[s];
			else if (sdram[s] != bl_fill) sdram[d] = sdram[s];
		}
	irq_stat |= 0x10;
}

/* ---- I/O ----------------------------------------------------------------------- */
static uint32_t ms_now(void) { return (uint32_t)(t_us / 1000.0); }

static uint8_t vram_rd(uint16_t a) {
	if (a < 0x2000) return tchar[a];
	if (a < 0x4000) return tattr[a - 0x2000];
	if (a < 0x5000) return font[a - 0x4000];
	return 0xff;
}
static void vram_wr(uint16_t a, uint8_t v) {
	if (a < 0x2000) { tchar[a] = v; if (vctrl & 0x10) tattr[a] = txt_attr; }
	else if (a < 0x4000) tattr[a - 0x2000] = v;
	else if (a < 0x5000) font[a - 0x4000] = v;
	else if (a < 0x5100) { if ((a & 7) < 6) spra[(a >> 3) & 31][a & 7] = v; }
	else if (a >= 0x6000 && a < 0x6400) { if ((a & 3) < 3) pal[(a >> 2) & 255][a & 3] = v; }
	else if (a >= 0x8000 && a < 0xc000) pat[a - 0x8000] = v;
}

static uint8_t io_rd(uint8_t r) {
	uint32_t m;
	switch (r) {
	case 0x00: return 'T';
	case 0x01: return 0x10;
	case 0x02: return sys_ctrl & 0x7f;
	case 0x03: return (irq_stat & ~4) | (kqn ? 4 : 0);
	case 0x04: return irq_en;
	case 0x05: return firq_en;
	case 0x06: return tmr_reload >> 8;
	case 0x07: return tmr_reload;
	case 0x08: m = ms_now(); ms_latch = m; return m >> 24;
	case 0x09: return ms_latch >> 16;
	case 0x0a: return ms_latch >> 8;
	case 0x0b: return ms_latch;
	case 0x0c: return frame_cnt;
	case 0x0d: return 8;
	case 0x0e: return 0;
	case 0x20: return vmode;  case 0x21: return vctrl;
	case 0x22: return bm_base >> 16; case 0x23: return bm_base >> 8; case 0x24: return bm_base;
	case 0x25: return bm_stride >> 8; case 0x26: return bm_stride;
	case 0x27: return bm_palhi; case 0x28: return txt_pal; case 0x29: return backdrop;
	case 0x2a: return txt_scroll; case 0x2b: return cur_row; case 0x2c: return cur_col;
	case 0x2d: return cur_ctl; case 0x2e: return vaddr >> 8; case 0x2f: return vaddr;
	case 0x30: return vram_rd(vaddr++);
	case 0x31: return txt_attr;
	case 0x32: return raster >> 8; case 0x33: return raster;
	case 0x34: { int l = beam_line(); return (l >= 720 ? 0x80 : 0); }
	case 0x4f: return 0;
	case 0x60: return 0x80 | (kq_over ? 2 : 0) | (kqn ? 1 : 0);
	case 0x61: return kqn ? kq[0].mod : 0;
	case 0x62: {
		if (!kqn) return 0;
		uint8_t k = kq[0].key;
		memmove(kq, kq + 1, sizeof kq[0] * (size_t)(--kqn));
		return k;
	}
	case 0x63: return held_mod;
	case 0x64: case 0x65: case 0x66: case 0x67: case 0x68: case 0x69: return held[r - 0x64];
	case 0x6a: return kctrl;
	case 0x70: case 0x71: case 0x72: case 0x73: return joy[r - 0x70];
	case 0x74: return joybtn;
	case 0x75: return joystat;
	case 0x80: { uint8_t v = sd_rx; if (sd_ctl & 4) sd_rx = sd_xfer(0xff); return v; }
	case 0x81: return sd_ctl & 0x0f;
	case 0xa0: return dac;
	case 0xc0: return leds;
	case 0xd0: return mul_a >> 8; case 0xd1: return mul_a; case 0xd2: return mul_b >> 8; case 0xd3: return mul_b;
	case 0xd4: case 0xd5: case 0xd6: case 0xd7: { uint32_t p = (uint32_t)mul_a * mul_b; return p >> (8 * (0xd7 - r)); }
	}
	if ((r & 0xf0) == 0x90) return snd[r & 15];
	if (r >= 0x10 && r < 0x20) return (r & 1) ? mmu[(r >> 1) & 7] & 0xff : mmu[(r >> 1) & 7] >> 8;
	return 0xff;
}
static int soft_reset;
static void io_wr(uint8_t r, uint8_t v) {
	switch (r) {
	case 0x02: sys_ctrl = v & 0x7f; if (v & 0x80) soft_reset = 1; return;
	case 0x03: irq_stat &= ~v; return;
	case 0x04: irq_en = v; return;
	case 0x05: firq_en = v; return;
	case 0x06: tmr_reload = (tmr_reload & 0xff) | v << 8; return;
	case 0x07: tmr_reload = (tmr_reload & 0xff00) | v; tmr_next = t_us + tmr_reload; return;
	case 0x20: vmode = v; return;  case 0x21: vctrl = v; return;
	case 0x22: bm_base = (bm_base & 0xffff) | (uint32_t)(v & 0x7f) << 16; return;
	case 0x23: bm_base = (bm_base & 0x7f00ff) | v << 8; return;
	case 0x24: bm_base = (bm_base & 0x7fff00) | v; return;
	case 0x25: bm_stride = (bm_stride & 0xff) | v << 8; return;
	case 0x26: bm_stride = (bm_stride & 0xff00) | v; return;
	case 0x27: bm_palhi = v; return; case 0x28: txt_pal = v; return; case 0x29: backdrop = v; return;
	case 0x2a: txt_scroll = v; return; case 0x2b: cur_row = v; return; case 0x2c: cur_col = v; return;
	case 0x2d: cur_ctl = v; return;
	case 0x2e: vaddr = (vaddr & 0xff) | v << 8; return;
	case 0x2f: vaddr = (vaddr & 0xff00) | v; return;
	case 0x30: vram_wr(vaddr++, v); return;
	case 0x31: txt_attr = v; return;
	case 0x32: raster = (raster & 0xff) | (v & 3) << 8; return;
	case 0x33: raster = (raster & 0x300) | v; return;
	case 0x40: bl_src = (bl_src & 0xffff) | (uint32_t)(v & 0x7f) << 16; return;
	case 0x41: bl_src = (bl_src & 0x7f00ff) | v << 8; return;
	case 0x42: bl_src = (bl_src & 0x7fff00) | v; return;
	case 0x43: bl_dst = (bl_dst & 0xffff) | (uint32_t)(v & 0x7f) << 16; return;
	case 0x44: bl_dst = (bl_dst & 0x7f00ff) | v << 8; return;
	case 0x45: bl_dst = (bl_dst & 0x7fff00) | v; return;
	case 0x46: bl_w = (bl_w & 0xff) | v << 8; return;  case 0x47: bl_w = (bl_w & 0xff00) | v; return;
	case 0x48: bl_h = (bl_h & 0xff) | v << 8; return;  case 0x49: bl_h = (bl_h & 0xff00) | v; return;
	case 0x4a: bl_ss = (bl_ss & 0xff) | v << 8; return; case 0x4b: bl_ss = (bl_ss & 0xff00) | v; return;
	case 0x4c: bl_ds = (bl_ds & 0xff) | v << 8; return; case 0x4d: bl_ds = (bl_ds & 0xff00) | v; return;
	case 0x4e: bl_fill = v; return;
	case 0x4f: if (v & 0x80) blit(v & 3); return;
	case 0x6a: kctrl = v & 0xfd; if (v & 2) kq_over = 0; return;
	case 0x80: sd_rx = sd_xfer(v); return;
	case 0x81: sd_ctl = v; if (!(v & 1)) { sd_on = sd_oi = 0; sd_cn = 0; sd_wr = 0; } return;
	case 0xa0: dac = v; return;
	case 0xc0: leds = v & 0x3f; return;
	case 0xd0: mul_a = (mul_a & 0xff) | v << 8; return; case 0xd1: mul_a = (mul_a & 0xff00) | v; return;
	case 0xd2: mul_b = (mul_b & 0xff) | v << 8; return; case 0xd3: mul_b = (mul_b & 0xff00) | v; return;
	}
	if ((r & 0xf0) == 0x90) { snd[r & 15] = v; return; }
	if (r >= 0x10 && r < 0x20) {
		uint16_t *m = &mmu[(r >> 1) & 7];
		if (r & 1) *m = (*m & 0x300) | v; else *m = (*m & 0xff) | (v & 3) << 8;
	}
}

static uint8_t mem_rd(uint16_t a) {
	int romen = sys_ctrl & 1;
	if ((a >> 8) == 0xfe) return io_rd(a & 0xff);
	if (romen) {
		if (a >= 0xc000 && a < 0xf000) return rom[a - 0xc000];
		if (a >= 0xfff0) return rom[0x2ff0 + (a & 15)];
		if (a >= 0xf000) return osram[a & 0xfff];
	}
	return sdram[((uint32_t)mmu[a >> 13] << 13 | (a & 0x1fff)) & 0x7fffff];
}
static void mem_wr(uint16_t a, uint8_t v) {
	int romen = sys_ctrl & 1;
	if ((a >> 8) == 0xfe) { io_wr(a & 0xff, v); return; }
	if (romen) {
		if (a >= 0xc000 && a < 0xf000) { if (sys_ctrl & 8) rom[a - 0xc000] = v; return; }
		if (a >= 0xfff0) return;
		if (a >= 0xf000) { osram[a & 0xfff] = v; return; }
	}
	sdram[((uint32_t)mmu[a >> 13] << 13 | (a & 0x1fff)) & 0x7fffff] = v;
}

/* ---- running --------------------------------------------------------------------- */
static void tick(void) {
	t_us += 1.0 / MHZ[(sys_ctrl >> 1) & 3];
	if (t_us - frame_t0 >= FRAME_US) {
		frame_t0 += FRAME_US; field_done = 1; cpu->running = 0;
	}
	int line = beam_line();
	int vb = line >= 720;
	if (vb && !vbl_was) { irq_stat |= 1; frame_cnt++; }
	vbl_was = vb;
	if (line != ras_line_was) { if (line == raster) irq_stat |= 8; ras_line_was = line; }
	if (tmr_reload && t_us >= tmr_next) { irq_stat |= 2; tmr_next += tmr_reload; }
	uint8_t vec = (irq_stat & ~4) | (kqn ? 4 : 0);
	cpu->irq = (vec & irq_en) != 0;
	cpu->firq = (vec & firq_en) != 0;
}
static void mem_cycle(void *sptr, bool rnw, uint16_t a) {
	(void)sptr;
	if (rnw) cpu->D = mem_rd(a); else mem_wr(a, cpu->D);
	tick();
}

static void machine_reset(void) {
	sys_ctrl = 0x03; irq_stat = irq_en = firq_en = 0; tmr_reload = 0;
	for (int i = 0; i < 8; i++) mmu[i] = i;
	vmode = 0x80; vctrl = 0x10; bm_base = 0x100000; bm_stride = 1280; bm_palhi = txt_pal = backdrop = 0;
	txt_scroll = 0; cur_row = cur_col = 0; cur_ctl = 3; txt_attr = 7; vaddr = 0; raster = 0;
	kctrl = 1; sd_ctl = 0; memset(snd, 0, sizeof snd); dac = 0; leds = 0;
	cpu->halt = cpu->nmi = cpu->irq = cpu->firq = 0;
	cpu->reset(cpu);
}

/* T09_TRACE=lo,hi[,n]: each instruction's PC (and A B X Y U S) while the PC is in lo-hi (hex), n of them */
static unsigned tr_lo, tr_hi; static long tr_n;
static void trace_hook(void *sptr) {
	(void)sptr;
	uint16_t pc = cpu->reg_pc;
	if (tr_n > 0 && pc >= tr_lo && pc <= tr_hi) {
		fprintf(stderr, "%04x A=%02x B=%02x X=%04x Y=%04x U=%04x S=%04x\n", pc, MC6809_REG_A(cpu), MC6809_REG_B(cpu),
			cpu->reg_x, cpu->reg_y, cpu->reg_u, cpu->reg_s);
		tr_n--;
	}
}

static void run_frame(void) {
	field_done = 0;
	while (!field_done) {
		if (soft_reset) { soft_reset = 0; machine_reset(); }
		cpu->running = 1;
		cpu->run(cpu);
	}
	frames++;
}

/* ---- the picture ----------------------------------------------------------------- */
static uint8_t fb[720][1280][3];
static void render(void) {
	static uint8_t sline[1280 * 2];            /* sprite pixel | above<<8 */
	static uint16_t sp[1280];
	int txt = vmode & 0x80, bm = vmode & 0x40, spr = vmode & 0x20;
	int bpp = (vmode >> 2) & 3, scale = vmode & 3, wide = vctrl & 1, transp = vctrl & 2;
	int blink = !(cur_ctl & 2) || (frame_cnt & 32);
	(void)sline;
	for (int y = 0; y < 720; y++) {
		memset(sp, 0, sizeof sp);
		if (spr)
			for (int s = 31; s >= 0; s--) {
				uint8_t *a = spra[s];
				if (!(a[5] & 0x80)) continue;
				int X = ((a[0] & 15) << 8 | a[1]) - 32, Y = ((a[2] & 3) << 8 | a[3]);
				int mag = (a[5] & 0x10) ? 1 : 0, size = 16 << mag;
				int dy = y + 32 - Y;
				if (dy < 0 || dy >= size) continue;
				int row = dy >> mag; if (a[5] & 0x20) row = 15 - row;
				for (int i = 0; i < size; i++) {
					int col = i >> mag; if (a[5] & 0x40) col = 15 - col;
					uint8_t p = pat[(a[4] & 63) * 256 + row * 16 + col];
					int x = X + i;
					if (p && x >= 0 && x < 1280) sp[x] = p | ((a[5] & 8) ? 0x100 : 0);
				}
			}
		int bml = y >> scale;
		uint32_t lbase = (bm_base & ~31u) + (((uint32_t)bml * bm_stride) & ~31u);
		int trow = y >> 4, fr = y & 15;
		int srow = trow + (txt_scroll < 45 ? txt_scroll : 0); if (srow >= 45) srow -= 45;
		for (int x = 0; x < 1280; x++) {
			int idx;
			int col = wide ? x >> 4 : x >> 3, xb = wide ? (x >> 1) & 7 : x & 7;
			int cell = srow * 160 + col;
			uint8_t ch = tchar[cell], at = tattr[cell];
			int bit = (font[ch * 16 + fr] >> (7 - xb)) & 1;
			int incur = (cur_ctl & 1) && blink && trow == cur_row && col == cur_col && ((cur_ctl & 4) || fr >= 14);
			int fg_on = txt && (bit ^ incur);
			int bg_on = txt && !(transp && (at >> 4) == 0);
			int px = x >> scale, bmi;
			uint8_t b;
			switch (bpp) {
			case 0: bmi = sdram[(lbase + px) & 0x7fffff]; break;
			case 1: b = sdram[(lbase + (px >> 1)) & 0x7fffff]; bmi = (bm_palhi & 0xf0) | ((px & 1) ? b & 15 : b >> 4); break;
			case 2: b = sdram[(lbase + (px >> 2)) & 0x7fffff]; bmi = (bm_palhi & 0xfc) | ((b >> (6 - 2 * (px & 3))) & 3); break;
			default: b = sdram[(lbase + (px >> 3)) & 0x7fffff]; bmi = (bm_palhi & 0xfe) | ((b >> (7 - (px & 7))) & 1); break;
			}
			uint16_t s = sp[x];
			if ((s & 0xff) && (s & 0x100)) idx = s & 0xff;
			else if (fg_on) idx = (txt_pal & 0xf0) | (at & 15);
			else if (s & 0xff) idx = s & 0xff;
			else if (bg_on) idx = (txt_pal & 0xf0) | (at >> 4);
			else if (bm) idx = bmi;
			else idx = backdrop;
			memcpy(fb[y][x], pal[idx], 3);
		}
	}
}

/* a PNG with stored (uncompressed) deflate blocks: no zlib needed */
static uint32_t crc_tab[256];
static uint32_t crc32b(uint32_t c, const uint8_t *p, size_t n) {
	if (!crc_tab[1]) for (uint32_t i = 0; i < 256; i++) { uint32_t k = i; for (int j = 0; j < 8; j++) k = k & 1 ? 0xedb88320 ^ (k >> 1) : k >> 1; crc_tab[i] = k; }
	c = ~c; while (n--) c = crc_tab[(c ^ *p++) & 255] ^ (c >> 8); return ~c;
}
static void be32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }
static void chunk(FILE *f, const char *t, const uint8_t *d, uint32_t n) {
	uint8_t h[8]; be32(h, n); memcpy(h + 4, t, 4); fwrite(h, 1, 8, f);
	if (n) fwrite(d, 1, n, f);
	uint32_t c = crc32b(0, (const uint8_t *)t, 4); c = crc32b(c, d, n);
	uint8_t cb[4]; be32(cb, c); fwrite(cb, 1, 4, f);
}
static void save_png(const char *path) {
	FILE *f = fopen(path, "wb");
	if (!f) { perror(path); return; }
	fwrite("\x89PNG\r\n\x1a\n", 1, 8, f);
	uint8_t ih[13]; be32(ih, 1280); be32(ih + 4, 720); ih[8] = 8; ih[9] = 2; ih[10] = ih[11] = ih[12] = 0;
	chunk(f, "IHDR", ih, 13);
	size_t raw_n = 720 * (1 + 1280 * 3);
	uint8_t *raw = malloc(raw_n), *p = raw;
	for (int y = 0; y < 720; y++) { *p++ = 0; memcpy(p, fb[y], 1280 * 3); p += 1280 * 3; }
	size_t nblk = (raw_n + 65534) / 65535;
	size_t zn = 2 + raw_n + nblk * 5 + 4;
	uint8_t *z = malloc(zn), *q = z;
	*q++ = 0x78; *q++ = 0x01;
	uint32_t a = 1, b = 0;
	for (size_t i = 0; i < raw_n; i++) { a = (a + raw[i]) % 65521; b = (b + a) % 65521; }
	for (size_t off = 0; off < raw_n; off += 65535) {
		size_t n = raw_n - off > 65535 ? 65535 : raw_n - off;
		*q++ = off + n >= raw_n; *q++ = n; *q++ = n >> 8; *q++ = ~n; *q++ = ~n >> 8;
		memcpy(q, raw + off, n); q += n;
	}
	be32(q, b << 16 | a); q += 4;
	chunk(f, "IDAT", z, (uint32_t)(q - z));
	chunk(f, "IEND", NULL, 0);
	fclose(f); free(raw); free(z);
}

static void print_text(void) {
	int cols = (vctrl & 1) ? 80 : 160;
	for (int r = 0; r < 45; r++) {
		int sr = (r + txt_scroll) % 45;
		char line[161]; int n = 0;
		for (int c = 0; c < cols; c++) { uint8_t ch = tchar[sr * 160 + c]; line[n++] = (ch >= 32 && ch < 127) ? ch : (ch ? '?' : ' '); }
		while (n > 0 && line[n - 1] == ' ') n--;
		line[n] = 0;
		printf("%s\n", line);
	}
}

/* ---- typing ------------------------------------------------------------------------ */
static const char *type_p;
static int type_wait;
static int ascii_usage(int c, int *shift) {
	static const char *row = "1234567890", *srow = "!@#$%^&*()";
	static const char *pun = "-=[]\\#;'`,./", *spun = "_+{}|~:\"~<>?";
	*shift = 0;
	if (c >= 'a' && c <= 'z') return 4 + c - 'a';
	if (c >= 'A' && c <= 'Z') { *shift = 1; return 4 + c - 'A'; }
	const char *p;
	if (c && (p = strchr(row, c))) return 0x1e + (int)(p - row);
	if (c && (p = strchr(srow, c))) { *shift = 1; return 0x1e + (int)(p - srow); }
	if (c == '\n' || c == '\r') return 0x28;
	if (c == ' ') return 0x2c;
	if (c == '\t') return 0x2b;
	if (c && (p = strchr(pun, c))) return 0x2d + (int)(p - pun);
	if (c && (p = strchr(spun, c))) { *shift = 1; return 0x2d + (int)(p - spun); }
	return 0;
}
static void type_step(void) {
	if (!type_p || !*type_p) return;
	if (type_wait > 0) { type_wait--; return; }
	if (kqn > 8) return;
	if (*type_p == '{') {
		const char *e = strchr(type_p, '}');
		if (e) {
			char tok[32]; int n = (int)(e - type_p - 1); if (n > 31) n = 31;
			memcpy(tok, type_p + 1, n); tok[n] = 0;
			type_p = e + 1;
			static const struct { const char *n; int u, m; } T[] = {
				{"UP", 0x52, 0}, {"DOWN", 0x51, 0}, {"LEFT", 0x50, 0}, {"RIGHT", 0x4f, 0},
				{"TAB", 0x2b, 0}, {"ESC", 0x29, 0}, {"BS", 0x2a, 0}, {"DEL", 0x4c, 0},
				{"HOME", 0x4a, 0}, {"END", 0x4d, 0}, {"PGUP", 0x4b, 0}, {"PGDN", 0x4e, 0},
				{"CTRLC", 0x06, 1}, {"ENTER", 0x28, 0}, {NULL, 0, 0}};
			if (!strncmp(tok, "WAIT", 4)) { type_wait = atoi(tok + 4); return; }
			if (tok[0] == '^' && isalpha((unsigned char)tok[1])) { key_push(1, 4 + toupper((unsigned char)tok[1]) - 'A'); return; }
			if (tok[0] == 'F' && isdigit((unsigned char)tok[1])) { key_push(0, 0x3a + atoi(tok + 1) - 1); return; }
			for (int i = 0; T[i].n; i++) if (!strcmp(tok, T[i].n)) { key_push(T[i].m, T[i].u); return; }
			return;
		}
	}
	int c = *type_p++;
	if (c == '\\' && *type_p) {               /* \n \t \e \\ */
		int e = *type_p++;
		c = e == 'n' ? '\n' : e == 't' ? '\t' : e == 'e' ? 27 : e;
		if (c == 27) { key_push(0, 0x29); return; }
	}
	int sh, u = ascii_usage(c, &sh);
	if (u) key_push(sh ? 0x02 : 0, u);
}

/* ---- main --------------------------------------------------------------------------- */
static int load_file(const char *p, uint8_t *d, size_t n) {
	FILE *f = fopen(p, "rb"); if (!f) return -1;
	size_t k = fread(d, 1, n, f); fclose(f); return (int)k;
}
static int load_hex(const char *p, uint8_t *d, int n) {
	FILE *f = fopen(p, "r"); if (!f) return -1;
	char ln[64]; int k = 0;
	while (k < n && fgets(ln, sizeof ln, f)) if (isxdigit((unsigned char)ln[0])) d[k++] = (uint8_t)strtoul(ln, NULL, 16);
	fclose(f); return k;
}

int main(int argc, char **argv) {
	const char *rom_path = "build/rom.bin", *card_dir = NULL, *img = NULL, *png = NULL, *font_path = "rtl/font.hex", *dump = NULL;
	long nframes = -1; int want_text = 0, window = 0;
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--rom") && i + 1 < argc) rom_path = argv[++i];
		else if (!strcmp(argv[i], "--card") && i + 1 < argc) card_dir = argv[++i];
		else if (!strcmp(argv[i], "--img") && i + 1 < argc) img = argv[++i];
		else if (!strcmp(argv[i], "--frames") && i + 1 < argc) nframes = atol(argv[++i]);
		else if (!strcmp(argv[i], "--type") && i + 1 < argc) type_p = argv[++i];
		else if (!strcmp(argv[i], "--text")) want_text = 1;
		else if (!strcmp(argv[i], "--png") && i + 1 < argc) png = argv[++i];
		else if (!strcmp(argv[i], "--font") && i + 1 < argc) font_path = argv[++i];
		else if (!strcmp(argv[i], "--window")) window = 1;
		else if (!strcmp(argv[i], "--dump") && i + 1 < argc) dump = argv[++i];
		else { fprintf(stderr, "unknown option %s (see the top of tang09emu.c)\n", argv[i]); return 2; }
	}
	sdram = calloc(8 << 20, 1);
	if (load_file(rom_path, rom, sizeof rom) <= 0) { fprintf(stderr, "no ROM at %s (make rom)\n", rom_path); return 1; }
	if (load_hex(font_path, font, sizeof font) <= 0) fprintf(stderr, "warning: no font at %s\n", font_path);
	{   /* the power-on palette: tools/gen_palette.py's */
		static const uint32_t vga[16] = {0x000000, 0x0000AA, 0x00AA00, 0x00AAAA, 0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA,
			0x555555, 0x5555FF, 0x55FF55, 0x55FFFF, 0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF};
		static const int lv[6] = {0, 95, 135, 175, 215, 255};
		for (int i = 0; i < 16; i++) { pal[i][0] = vga[i] >> 16; pal[i][1] = vga[i] >> 8; pal[i][2] = vga[i]; }
		for (int i = 0; i < 216; i++) { pal[16 + i][0] = lv[i / 36]; pal[16 + i][1] = lv[(i / 6) % 6]; pal[16 + i][2] = lv[i % 6]; }
		for (int i = 0; i < 24; i++) pal[232 + i][0] = pal[232 + i][1] = pal[232 + i][2] = 8 + 10 * i;
	}
	if (card_dir) { card = fat_build(card_dir, &card_len); if (!card) { fprintf(stderr, "cannot build a card from %s\n", card_dir); return 1; } }
	else if (img) {
		FILE *f = fopen(img, "rb"); if (!f) { perror(img); return 1; }
		fseek(f, 0, SEEK_END); card_len = ftell(f); fseek(f, 0, SEEK_SET);
		card = malloc(card_len); if (fread(card, 1, card_len, f) != (size_t)card_len) return 1; fclose(f);
	}

	struct part *p = mc6809_part.funcs->allocate();
	cpu = (struct MC6809 *)p;
	mc6809_part.funcs->initialise(p, NULL);
	cpu->mem_cycle = DELEGATE_AS2(void, bool, uint16, mem_cycle, NULL);
	if (getenv("T09_TRACE")) {
		tr_n = 2000;
		sscanf(getenv("T09_TRACE"), "%x,%x,%ld", &tr_lo, &tr_hi, &tr_n);
		cpu->instruction_posthook = DELEGATE_AS0(void, trace_hook, NULL);
	}
	machine_reset();

#ifdef USE_SDL
	if (window) {
		SDL_Init(SDL_INIT_VIDEO);
		SDL_Window *w = SDL_CreateWindow("Tang09", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, 1280, 720, SDL_WINDOW_RESIZABLE);
		SDL_Renderer *rd = SDL_CreateRenderer(w, -1, SDL_RENDERER_PRESENTVSYNC);
		SDL_RenderSetLogicalSize(rd, 1280, 720);
		SDL_Texture *tx = SDL_CreateTexture(rd, SDL_PIXELFORMAT_RGB24, SDL_TEXTUREACCESS_STREAMING, 1280, 720);
		int quit = 0;
		while (!quit) {
			SDL_Event e;
			while (SDL_PollEvent(&e)) {
				if (e.type == SDL_QUIT) quit = 1;
				else if (e.type == SDL_KEYDOWN || e.type == SDL_KEYUP) {
					int sc = e.key.keysym.scancode;   /* SDL scancodes are USB usages */
					if (sc >= 224 && sc <= 231) {
						if (e.type == SDL_KEYDOWN) held_mod |= 1 << (sc - 224); else held_mod &= ~(1 << (sc - 224));
					} else if (sc >= 4 && sc < 224) {
						if (e.type == SDL_KEYDOWN) {
							if (sc == 0x45 && (held_mod & 0x11)) { machine_reset(); continue; }  /* Ctrl-F12: reset */
							if (sc == 0x44 && (held_mod & 0x11)) { cpu->nmi = 1; continue; }     /* Ctrl-F11: break */
							key_push(held_mod, sc);   /* SDL repeats for us */
							int k; for (k = 0; k < 6 && held[k] != sc; k++) ;
							if (k == 6) for (k = 0; k < 6; k++) if (!held[k]) { held[k] = sc; break; }
						} else for (int k = 0; k < 6; k++) if (held[k] == sc) held[k] = 0;
					}
				}
			}
			type_step();
			run_frame();
			cpu->nmi = 0;
			render();
			SDL_UpdateTexture(tx, NULL, fb, 1280 * 3);
			SDL_RenderClear(rd); SDL_RenderCopy(rd, tx, NULL, NULL); SDL_RenderPresent(rd);
			if (card_dirty && card_dir) { fat_sync(); card_dirty = 0; }
		}
		SDL_Quit();
		return 0;
	}
#else
	if (window) { fprintf(stderr, "this build has no SDL2 (emu/build.sh makes one if SDL2 is installed)\n"); return 1; }
#endif
	if (nframes < 0) nframes = 300;
	for (long f = 0; f < nframes; f++) { type_step(); run_frame(); }
	if (want_text) print_text();
	if (getenv("T09_DEBUG")) {
		for (int i = 0; i < 8; i++) fprintf(stderr, "spr%d: %02x %02x %02x %02x %02x %02x\n", i, spra[i][0], spra[i][1], spra[i][2], spra[i][3], spra[i][4], spra[i][5]);
		fprintf(stderr, "PC=%04x vmode=%02x frame=%d\n", cpu->reg_pc, vmode, frame_cnt);
	}
	if (png) { render(); save_png(png); }
	if (card_dirty && card_dir) fat_sync();
	if (dump && card) { FILE *f = fopen(dump, "wb"); if (f) { fwrite(card, 1, card_len, f); fclose(f); } }
	return 0;
}
