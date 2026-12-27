/* coco3.inc -- the CoCo 3: its GIME, as the CoCo 3 core has it (coco3/src/gime).
 *
 * Included by machine.c, whose PIAs, disk controller, tape, printer and sound
 * the CoCo 3 shares with the CoCo 2.  What is here:
 *
 *   decode    gime_mmu.v: 512K through the MMU (two tasks of eight 8K
 *             pages), the four corners -- MMU off maps the last 64K, $FE00
 *             constant RAM (MC3) bypasses the MMU, RAM outranks ROM, and
 *             $FFE0-$FFFF is always the internal ROM -- and the cartridge
 *             with A14 inverted, as the CoCo 3 hands it over
 *   registers gime_regs.v: $FF90-$FF9F write-only but $FF92/$FF93, which
 *             read the pending interrupts and clear them; MMU and palette
 *             readable; the timer (3.58 MHz or one tick a line); IRQ and FIRQ
 *             from TMR, HBORD, VBORD, the keyboard and the cartridge
 *   video     gime_video.v, a line at a time as each one ends: 32/40/64/80
 *             column text with attributes, graphics 16-160 bytes a row at
 *             1, 2 or 4 bits a pixel, COCO mode with the MC6847's own colours
 *             and the T1's lower case, artifact colour, the palette in its
 *             RGB or composite reading (SETTINGS > MONITOR), VSC, HVEN, HOFF
 */
uint8_t coco3_rom[32768];
static uint8_t big[512 * 1024];            /* the 512K */
static uint8_t g_ctrl[16], g_mmu[16], g_pal[16];
static uint8_t g_irqp, g_firqp;
static int g_tmr, g_il0_d, g_il1_d, g_vb_d;
static unsigned long long g_tacc;          /* 3.58 MHz ticks, as a fraction of half cycles */
static uint32_t g_row_base;
static int g_row_line, g_blink_ph;

#define G_COCO   (g_ctrl[0] & 0x80)
#define G_MMUEN  (g_ctrl[0] & 0x40)
#define G_IEN    (g_ctrl[0] & 0x20)
#define G_FEN    (g_ctrl[0] & 0x10)
#define G_MC3    (g_ctrl[0] & 0x08)
#define G_MC2    (g_ctrl[0] & 0x04)
#define G_MC1    (g_ctrl[0] & 0x02)
#define G_MC0    (g_ctrl[0] & 0x01)
#define G_TINS   (g_ctrl[1] & 0x20)
#define G_TASK   (g_ctrl[1] & 0x01)
#define G_RELOAD (((g_ctrl[4] & 15) << 8) | g_ctrl[5])
enum { S_ROM, S_CTS, S_PIA, S_SCS = 6, S_NONE = 7 };
enum { INT_TMR = 0x20, INT_HBORD = 0x10, INT_VBORD = 0x08, INT_EI1 = 0x02, INT_EI0 = 0x01 };

static uint32_t c3_decode(uint16_t a, int *ras, int *sel) {
	int hi = (a >> 8) == 0xff, page = a >> 13;
	int in_crm = !hi && (a >> 8) == 0xfe && G_MC3;
	int bank = (G_MMUEN && !in_crm) ? g_mmu[(G_TASK ? 8 : 0) + page] : (0x38 | page);
	uint32_t phys = ((uint32_t)(bank & 0x3f) << 13) | (a & 0x1fff);
	if (!hi) {
		int rom_hit = !SAM_TY && bank >= 0x3c;
		int rom_cts = G_MC1 ? G_MC0 != 0 : bank >= 0x3e;
		*ras = in_crm || !rom_hit;
		*sel = rom_hit ? (rom_cts ? S_CTS : S_ROM) : S_NONE;
	} else {
		*ras = 0;
		if ((a & 0xc0) == 0 && !(a & 0x10)) *sel = S_PIA;
		else if ((a & 0xe0) == 0x40 && (G_MC2 || (a & 0xf0) == 0x50)) *sel = S_SCS;
		else if ((a & 0xe0) == 0xe0) *sel = S_ROM;
		else *sel = S_NONE;
	}
	return phys;
}

static uint8_t c3_cart(uint32_t phys) {
	if (!cart_size) return 0xff;
	int c32 = cart_size > 16384, c16 = cart_size > 8192 && !c32;
	uint32_t off = ((c32 && !(phys & 0x4000)) ? 0x4000 : 0) | (((c16 || c32) && (phys & 0x2000)) ? 0x2000 : 0)
	             | (phys & 0x1fff);
	return cart_rom[off % cart_size];
}

static void c3_timer_load(void) { g_tmr = G_RELOAD + 2; }   /* the 1986 GIME's offset */

static void c3_int(uint8_t set) {
	g_irqp |= set & (g_ctrl[2] & 0x3f);
	g_firqp |= set & (g_ctrl[3] & 0x3f);
}

static int c3_kbd_any(void) { return (pia0_porta_in() & 0x7f) != 0x7f; }

static uint8_t c3_rd(uint16_t a) {
	int ras, sel;
	uint32_t phys = c3_decode(a, &ras, &sel);
	if (ras) return big[phys];
	switch (sel) {
	case S_ROM: return a >= 0xffe0 ? coco3_rom[0x7fe0 + (a & 0x1f)] : coco3_rom[phys & 0x7fff];
	case S_CTS: return c3_cart(phys);
	case S_PIA: return (a & 0x20) ? pia_read(&pia1, a & 3) : pia_read(&pia0, a & 3);
	case S_SCS:
		if (nl_on && (a == 0xff41 || a == 0xff42)) return nl_read(a, hcyc);   /* FujiNet Fast */
		if (a == 0xff48) return fd_status_read();
		if (a == 0xff49) return fd_track;
		if (a == 0xff4a) return fd_sector;
		if (a == 0xff4b) return fd_read_data();
		return 0xff;
	}
	if ((a & 0xfff0) == 0xffa0) return g_mmu[a & 15];
	if ((a & 0xfff0) == 0xffb0) return g_pal[a & 15];
	if (a == 0xff92) { uint8_t v = g_irqp; g_irqp = 0; return v; }
	if (a == 0xff93) { uint8_t v = g_firqp; g_firqp = 0; return v; }
	return 0xff;
}

static void c3_wr(uint16_t a, uint8_t v) {
	int ras, sel;
	uint32_t phys = c3_decode(a, &ras, &sel);
	if (ras) { big[phys] = v; return; }
	if (sel == S_PIA) { if (a & 0x20) pia_write(&pia1, a & 3, v); else pia_write(&pia0, a & 3, v); return; }
	if (sel == S_SCS) {
		if (a == 0xff40) dskreg = v;
		else if (a == 0xff42 && nl_on) nl_write(v, hcyc);
		else if (a == 0xff48) fd_command(v);
		else if (a == 0xff49) fd_track = v;
		else if (a == 0xff4a) fd_sector = v;
		else if (a == 0xff4b) fd_write_data(v);
		return;
	}
	if ((a & 0xfff0) == 0xff90) {
		int ix = a & 15;
		uint8_t lvl = (G_RELOAD == 0 ? INT_TMR : 0) | (c3_kbd_any() ? INT_EI1 : 0);
		if (ix == 2) g_irqp = (g_irqp & v) | (lvl & v & ~g_ctrl[2]);
		if (ix == 3) g_firqp = (g_firqp & v) | (lvl & v & ~g_ctrl[3]);
		g_ctrl[ix] = v;
		if (ix == 4) c3_timer_load();
		return;
	}
	if ((a & 0xfff0) == 0xffa0) { g_mmu[a & 15] = v & 0x3f; return; }
	if ((a & 0xfff0) == 0xffb0) { g_pal[a & 15] = v & 0x3f; return; }
	if (a >= 0xffc0 && a < 0xffe0) {
		int bit = (a - 0xffc0) >> 1;
		if (a & 1) sam |= 1u << bit; else sam &= ~(1u << bit);
	}
}

/* the timer, every half cycle: 3.58 MHz ticks (TINS) */
static void c3_timer_step(void) {
	if (!G_RELOAD) return;
	if (g_tmr <= 1) { c3_timer_load(); c3_int(INT_TMR); }
	else g_tmr--;
}
static void c3_half_cycles(int n) {
	if (!G_TINS || !G_RELOAD) return;
	g_tacc += 3579545ULL * n;
	while (g_tacc >= 2ULL * CPU_HZ) { g_tacc -= 2ULL * CPU_HZ; c3_timer_step(); }
}

static void c3_reset(void) {
	memset(g_ctrl, 0, sizeof g_ctrl); memset(g_mmu, 0, sizeof g_mmu); memset(g_pal, 0, sizeof g_pal);
	g_irqp = g_firqp = 0; g_tmr = 0; g_tacc = 0;
}

/* ---- video -------------------------------------------------------------------- */
static const uint32_t PALTAB[128] = {
	0x000000,0x000080,0x008000,0x008080,0x800000,0x800080,0x808000,0x808080,0x0000cc,0x0000ff,0x0080cc,0x0080ff,
	0x8000cc,0x8000ff,0x8080cc,0x8080ff,0x00cc00,0x00cc80,0x00ff00,0x00ff80,0x80cc00,0x80cc80,0x80ff00,0x80ff80,
	0x00cccc,0x00ccff,0x00ffcc,0x00ffff,0x80cccc,0x80ccff,0x80ffcc,0x80ffff,0xcc0000,0xcc0080,0xcc8000,0xcc8080,
	0xff0000,0xff0080,0xff8000,0xff8080,0xcc00cc,0xcc00ff,0xcc80cc,0xcc80ff,0xff00cc,0xff00ff,0xff80cc,0xff80ff,
	0xcccc00,0xcccc80,0xccff00,0xccff80,0xffcc00,0xffcc80,0xffff00,0xffff80,0xcccccc,0xccccff,0xccffcc,0xccffff,
	0xffcccc,0xffccff,0xffffcc,0xffffff,
	0x000000,0x005300,0x004700,0x233500,0x481f00,0x670900,0x7b0000,0x800025,0x77005a,0x5f0086,0x3e00a2,0x1705a9,
	0x00317a,0x00444b,0x005115,0x005700,0x3a3a3a,0x219800,0x428c00,0x687a00,0x8d6500,0xac4f07,0xbf3c35,0xc52f6b,
	0xbb2a9f,0xa42dca,0x8339e5,0x5d4bed,0x1976bf,0x068990,0x01965a,0x0a9b26,0x818181,0x5bd235,0x7cc61a,0xa2b412,
	0xc79f20,0xe68940,0xf9766f,0xfe69a5,0xf564d9,0xde67ff,0xbd73ff,0x9785ff,0x53b0f8,0x40c3ca,0x3ad094,0x44d560,
	0xffffff,0x97e27e,0xacdb6d,0xc4cf68,0xdbc271,0xefb485,0xfba8a3,0xff9fc5,0xf89ce7,0xea9eff,0xd5a5ff,0xbcb1ff,
	0x91cdfb,0x85d9dd,0x82e1bb,0xffffff,
};
static uint32_t c3_palrgb(int idx) { return PALTAB[((settings & SET_T1) ? 64 : 0) + (g_pal[idx & 15] & 63)]; }

static int c3_vres(void) {
	if (G_COCO) return 192;
	int lpf = (g_ctrl[9] >> 5) & 3;
	return lpf == 0 ? 192 : lpf == 1 ? 200 : 225;
}
static int c3_vtop(void) { return (((settings & SET_PAL) ? 288 : 240) - c3_vres()) / 2; }

/* one GIME line, drawn into its two HDMI lines, as the line ends */
static void c3_line(int L) {
	int gmax = (settings & SET_PAL) ? 288 : 240;
	if (L >= gmax) return;
	fb_h = 2 * gmax;
	uint8_t ff22 = lmode[L];
	int ag = ff22 >> 7, gm = (ff22 >> 4) & 7, css = (ff22 >> 3) & 1;
	int coco = G_COCO != 0, bp = (g_ctrl[8] & 0x80) != 0;
	int m_text = !coco && !bp, m_gfx = !coco && bp, m_alpha = coco && !ag;
	int hres = (g_ctrl[9] >> 2) & 7, cres = g_ctrl[9] & 3, att = m_text && (cres & 1);
	int vres = c3_vres(), vtop = c3_vtop();
	static const int LPR[8] = {1, 1, 2, 8, 9, 10, 11, 12}, GBPR[8] = {16, 20, 32, 40, 64, 80, 128, 160};
	int bpr, ppbl, hshift, lines, wide;
	int cols = (hres & 4) ? ((hres & 1) ? 80 : 64) : ((hres & 1) ? 40 : 32);
	if (m_text) {
		bpr = att ? cols * 2 : cols; ppbl = 3; hshift = (hres & 4) ? 0 : 1;
		lines = LPR[g_ctrl[8] & 7]; wide = hres & 1;
	} else if (m_gfx) {
		bpr = GBPR[hres]; ppbl = cres == 0 ? 3 : cres == 1 ? 2 : 1;
		int hs = 5 - (hres >> 1) - ppbl; hshift = hs < 0 ? 0 : hs;
		lines = LPR[g_ctrl[8] & 7]; wide = hres & 1;
	} else if (m_alpha) {
		bpr = 32; ppbl = 3; hshift = 1; lines = 12; wide = 0;
	} else {
		static const int VB[8] = {16, 16, 32, 16, 32, 16, 32, 32}, VL[8] = {3, 3, 3, 2, 2, 1, 1, 1}, VH[8] = {3, 2, 2, 2, 2, 2, 2, 1};
		bpr = VB[gm]; lines = VL[gm]; hshift = VH[gm]; ppbl = (gm & 1) ? 3 : 2; wide = 0;
	}
	int hstart = wide ? 40 : 104, hwidth = wide ? 640 : 512;
	/* the border */
	uint32_t border = coco ? (ag ? (css ? C_BUFF : C_GREEN) : C_BLACK)
	                       : PALTAB[((settings & SET_T1) ? 64 : 0) + (g_ctrl[10] & 63)];   /* $FF9A */
	uint32_t *r0 = fb + 2 * L * FB_W, *r1 = r0 + FB_W;
	for (int x = 0; x < FB_W; x++) r0[x] = r1[x] = border;
	if (L < vtop) { g_row_base = 0; g_row_line = coco ? 0 : (g_ctrl[12] & 15); return; }
	if (L >= vtop + vres) return;
	uint32_t base = coco ? (0x70000u | (SAM_F << 9)) : (((uint32_t)g_ctrl[13] << 11) | ((uint32_t)g_ctrl[14] << 3));
	int hven = (g_ctrl[15] & 0x80) && !coco;
	uint32_t hoff = coco ? 0 : (uint32_t)(g_ctrl[15] & 0x7f) << 1;
	uint32_t addr = base + g_row_base + hoff;
	int rl = g_row_line;
	uint8_t row[512];
	for (int i = 0; i < bpr + 2 && i < (int)sizeof row; i++) row[i] = big[(addr + i) & 0x7ffff];
	uint32_t px[640];
	int npx = hwidth >> hshift, bits[640];          /* GIME pixels across the line */
	for (int p = 0; p < npx && p < 640; p++) {
		uint32_t c = C_BLACK;
		if (m_text) {
			int ch = p >> 3, sub = p & 7;
			uint8_t code = row[att ? ch * 2 : ch], at = att ? row[ch * 2 + 1] : 0;
			int half = (code & 0x60) == 0x60;
			int g = half ? 64 + (code & 0x1f) : (code & 0x3f);
			int crow = rl + 2;
			int gl = crow < 16 ? (cgrom[g * 16 + crow] >> (7 - sub)) & 1 : 0;
			int under = att && (at & 0x40) && rl == lines - 1;
			int blinkoff = att && (at & 0x80) && g_blink_ph;
			int on = (gl || under) && !blinkoff;
			int idx = att ? (on ? 8 | (at & 7) : (at >> 3) & 7) : (on ? 1 : 0);
			c = c3_palrgb(idx);
		} else if (m_gfx) {
			int idx;
			if (ppbl == 3) idx = (row[p >> 3] >> (7 - (p & 7))) & 1;
			else if (ppbl == 2) idx = (row[p >> 2] >> (6 - 2 * (p & 3))) & 3;
			else idx = (p & 1) ? row[p >> 1] & 15 : row[p >> 1] >> 4;
			c = c3_palrgb(idx);
		} else if (m_alpha) {
			uint8_t b = row[p >> 3];
			int sub = p & 7;
			if (b & 0x80) {
				int q = ((rl >= 6) << 1) | (sub >= 4);
				c = (b & (8 >> q)) ? PAL8[(b >> 4) & 7] : C_BLACK;
			} else {
				int lc = (gm & 1) && !(b & 0xe0);
				int inv = ((gm & 1) ? ((b & 0x40) || !(b & 0x20)) : (b & 0x40) != 0) ^ ((gm & 2) != 0);
				int g = lc ? 64 + (b & 0x1f) : (b & 0x3f);
				int on = ((cgrom[g * 16 + rl] >> (7 - sub)) & 1) ^ inv;
				c = on ? (css ? C_ORANGE : C_GREEN) : C_BLACK;
			}
		} else if (gm & 1) {
			int on = (row[p >> 3] >> (7 - (p & 7))) & 1;
			bits[p] = on;
			c = on ? (css ? C_BUFF : C_GREEN) : C_BLACK;
		} else c = PAL8[(css << 2) | ((row[p >> 2] >> (6 - 2 * (p & 3))) & 3)];
		px[p] = c;
	}
	int art = SET_ARTIFACT(settings);
	if (coco && ag && gm == 7 && css && art) {          /* artifact colour, as the CoCo 2's */
		static const int yt[5] = {0, 64, 128, 191, 255};
		for (int x = 0; x < npx; x++) {
			int d2 = x >= 2 ? bits[x - 2] : 0, d1 = x >= 1 ? bits[x - 1] : 0, on = bits[x];
			int p1 = x < npx - 1 ? bits[x + 1] : 0, p2 = x < npx - 2 ? bits[x + 2] : 0;
			int l = yt[d1 + 2 * on + p1], t = (d2 + 2 * on + p2) - (2 * d1 + 2 * p1);
			int aa = ((x & 1) ^ (art == 1)) ? -t : t;
			px[x] = RGB(clamp8(l - 32 * aa), l, clamp8(l + 32 * aa));
		}
	}
	int scale = 1 << hshift;
	uint32_t prev = px[0];
	for (int p = 0; p < npx; p++)
		for (int k = 0; k < scale; k++) {
			int x = hstart + p * scale + k;
			uint32_t c = px[p];
			if (coco && ag && k == 0) c = avg(prev, px[p]);   /* COCO graphics: the blend */
			r0[x] = r1[x] = c;
			if (k == scale - 1) prev = px[p];
		}
	/* the next line's row */
	uint32_t stride = hven ? 256 : (uint32_t)bpr;
	if (g_row_line >= lines - 1) { g_row_line = 0; g_row_base += stride; }
	else g_row_line++;
}

/* the end of each GIME line: the line drawn, the border interrupts, the keyboard */
static void c3_line_end(int L) {
	int vres = c3_vres(), vtop = c3_vtop();
	int in_v = L >= vtop && L < vtop + vres;
	c3_line(L);
	uint8_t set = 0;
	if (in_v) set |= INT_HBORD;
	int vb = !(L + 1 >= vtop && L + 1 < vtop + vres);
	if (vb && !g_vb_d) set |= INT_VBORD;
	g_vb_d = vb;
	int k = c3_kbd_any();
	if (k && !g_il1_d) set |= INT_EI1;
	g_il1_d = k;
	if (!G_TINS && G_RELOAD) c3_timer_step();   /* TINS = 0: a tick a line */
	if (set) c3_int(set);
	static int blink_n;
	if (++blink_n >= 3750) { blink_n = 0; g_blink_ph ^= 1; }   /* ~4 Hz phase */
}

static int c3_fs(int L) {                  /* field sync low, one line early */
	int fb0 = c3_vtop() + c3_vres() - 1;
	return L >= fb0 && L < fb0 + 32;
}
