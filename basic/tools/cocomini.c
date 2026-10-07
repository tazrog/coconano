/* cocomini -- a headless CoCo 2 for testing BASIC ROMs, fast.
 *
 *   cocomini [options] ROM16K
 *     -t SECONDS     how long to run, emulated time (default 3); a hard stop
 *     -k "TEXT"      type TEXT once BASIC is up (\r for ENTER, \x03 BREAK,
 *                    \c CLEAR, \b left, \< SHIFT-left, \> right, \v down);
 *                    may be given more than once, typed in order
 *     -K SECONDS     when to start typing (default 2.0)
 *     -c CART        a cartridge image at $C000 (8 or 16 KB)
 *     -d ADDR:LEN    dump memory as hex at the end (hex), more than once
 *     -s             print the 32x16 text screen at the end (the default)
 *     -S             do not print the screen
 *
 * The 6809 is XRoar's (GPL v3+, Ciaran Anscomb), built from an XRoar source
 * tree as sim/cpu/ref6809 is.  Around it: 64K of RAM, the 16 KB BASIC ROM at
 * $8000-$BFFF with the vectors from its top, an optional cartridge, the SAM's
 * map type (all-RAM mode, as Extended BASIC's 64K test uses), and two MC6821s
 * with the parts BASIC needs -- the keyboard matrix on PIA0, its 60 Hz field
 * sync interrupt on CB1, line sync on CA1 -- and the cartridge interrupt on
 * PIA1 CB1.  No video, no sound, no cassette, no disk: the screen is read
 * straight out of RAM.
 *
 * It exists to run the same BASIC program on Microsoft's ROMs and on the
 * Nano's own, and compare what comes out.
 */
#include "top-config.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "delegate.h"
#include "part.h"
#include "mc6809/mc6809.h"

extern const struct partdb_entry mc6809_part;
static struct MC6809 *cpu;

static uint8_t ram[65536];
static uint8_t rom[16384];
static uint8_t cart[16384];
static int     have_cart, cart_size;
static int     ty;                       /* SAM map type: 1 = all RAM */

/* --- MC6821 ----------------------------------------------------------- */
struct pia {
	uint8_t ddr[2], out[2], cr[2];
	int     irq1[2];                     /* C1 flag, bit 7 of the control reg */
	int     c1_level[2];
};
static struct pia pia0, pia1;

static uint8_t keys[8];
static unsigned long long cycles;

/* --- the cassette ------------------------------------------------------ */
static uint8_t *tape; static long tape_len, tape_bit;   /* bit position */
static unsigned long long bit_start;   /* cycle the current bit began */
static int tape_pol, tape_level;
static unsigned per1 = 373, per0 = 746;
static long lead_bits;   /* -R: cycles a bit */
static int motor(void);
static void tape_tick(unsigned long long now) {
	if (!tape || !motor()) return;
	for (;;) {
		/* every motor start plays leader first, as a deck coming up to
		 * speed over blank tape does (and the Nano's tape player);
		 * and the tape runs on into leader after its last byte */
		int lead = lead_bits > 0 || tape_bit >= tape_len * 8;
		int b = lead ? !(lead_bits & 1) : (tape[tape_bit >> 3] >> (tape_bit & 7)) & 1;
		unsigned long long per = b ? per1 : per0;
		unsigned long long t = now - bit_start;
		if (t < per) { tape_level = (t < per / 2) ^ tape_pol; return; }
		bit_start += per;
		if (lead_bits > 0) lead_bits--; else if (tape_bit < tape_len * 8) tape_bit++;
	}
}
static uint8_t rec[1 << 20]; static long rec_len;
static unsigned long long rec_last; static int rec_prev, rec_synced, rec_nbits;
static unsigned rec_shift;
static void rec_dac(uint8_t v, unsigned long long now) {
	int hi = v >= 0x80;
	if (hi && !rec_prev) {                       /* a rising crossing */
		unsigned long long per = now - rec_last;
		rec_last = now;
		if (per > 2000) { rec_synced = 0; rec_shift = 0; rec_prev = hi; rec_nbits = 0; return; }
		int b = per < 560;
		rec_shift = (rec_shift >> 1) | (b << 7);
		if (!rec_synced) {
			rec_nbits++;
			if ((rec_shift & 0xff) == 0x3c) {
				for (int i = 0; i < rec_nbits / 8 - 1 && rec_len < (long)sizeof rec; i++) rec[rec_len++] = 0x55;
				rec[rec_len++] = 0x3c; rec_synced = 1; rec_nbits = 0;
			}
		} else if (++rec_nbits == 8) {
			if (rec_len < (long)sizeof rec) rec[rec_len++] = rec_shift & 0xff;
			rec_nbits = 0;
		}
	}
	rec_prev = hi;
}                  /* bit r of keys[c]: row r, column c held */

static uint8_t pia0_porta_in(void) {
	uint8_t cols = pia0.out[1] | ~pia0.ddr[1];   /* high = not driven low */
	uint8_t rows = 0x7f;
	for (int c = 0; c < 8; c++)
		if (!(cols & (1 << c))) rows &= ~keys[c];
	return rows | 0x80;                          /* comparator high: centred stick */
}

static uint8_t pia_read(struct pia *p, int reg, int is0) {
	int port = reg >> 1;
	if (reg & 1) return p->cr[port] | (p->irq1[port] ? 0x80 : 0);
	if (!(p->cr[port] & 4)) return p->ddr[port];
	p->irq1[port] = 0;                           /* reading the data clears it */
	if (is0 && port == 0) return (pia0_porta_in() & ~p->ddr[0]) | (p->out[0] & p->ddr[0]);
	if (!is0 && port == 0) {
		tape_tick(cycles);
		return (p->out[0] & p->ddr[0]) | (0xfe & ~p->ddr[0]) | (tape_level & ~p->ddr[0] & 1);
	}
	if (!is0 && port == 1) return (p->out[1] & p->ddr[1]) | (0x04 & ~p->ddr[1]); /* 64K RAM */
	return (p->out[port] & p->ddr[port]) | (0xff & ~p->ddr[port]);
}

static int dac_log, ndaclog, vid_log; static unsigned sam_vf;
static int motor(void) { return (pia1.cr[0] & 0x38) == 0x38; }
static void pia_write(struct pia *p, int reg, uint8_t v) {
	int port = reg >> 1;
	if (p == &pia1 && reg == 0 && (p->cr[0] & 4) && motor()) rec_dac(v, cycles);
	if (p == &pia1 && reg == 2 && (p->cr[1] & 4) && vid_log) fprintf(stderr, "ff22 %02x\n", v);
	if (p == &pia1 && reg == 0 && (p->cr[0] & 4) && dac_log && ndaclog < 4000) {
		ndaclog++; fprintf(stderr, "dac %llu %02x\n", cycles, v);
	}
	if (reg & 1) {
		static unsigned long long part;      /* the tape stops where it is */
		int was = motor();
		p->cr[port] = v & 0x3f;
		if (p == &pia1 && was != motor()) {
			if (was) { tape_tick(cycles); part = cycles - bit_start; }
			else { bit_start = cycles; part = 0; lead_bits = 256 * 8; }
		}
		return;
	}
	if (p->cr[port] & 4) p->out[port] = v; else p->ddr[port] = v;
}

/* an edge on C1: bit 1 of the control register picks rising (1) or falling */
static void pia_c1(struct pia *p, int port, int level) {
	int rising = (p->cr[port] & 2) != 0;
	if (level != p->c1_level[port] && level == rising) p->irq1[port] = 1;
	p->c1_level[port] = level;
}

static int pia_irq(struct pia *p) {
	return (p->irq1[0] && (p->cr[0] & 1)) || (p->irq1[1] && (p->cr[1] & 1));
}

/* --- memory map -------------------------------------------------------- */

/* -X: the CoCo2 Nano's extended memory, 1 MB behind a port at $FF50-$FF53:
   three address bytes (high first, each readable) and the data byte, the
   address stepping on after each read or write of $FF53. */
static uint8_t *xram;
static uint32_t xaddr;
#define XMASK 0xfffff

/* -D FILE (up to four times, drives 0-3): a .DSK image (35 tracks of 18
   256-byte sectors, single sided) on a WD1793 at $FF40/$FF48-$FF4B, as the
   CoCo2 Nano's src/io/fdc1793.v has it -- including what Disk BASIC relies
   on: with halt enable ($FF40 bit 7) the CPU is held while a read has no byte
   ready, and the end of a sector read or write is an NMI.  INTRQ comes a
   little after the last byte, as on the real part (its CRC bytes go past
   first), so the byte is stored before the NMI.  Images are written back on
   exit. */
#define DSK_SIZE (35 * 18 * 256)
static uint8_t *dsk[4]; static const char *dsk_path[4]; static int ndsk, dsk_dirty[4];
static uint8_t dskreg, fd_cmd, fd_track, fd_sector, fd_data, fd_status;
static int fd_type2, fd_busy, fd_drq, fd_intrq, fd_reading, fd_writing, fd_fmt, fd_idx;
static int fd_rnf, fd_wp, fd_intrq_at, fd_nmi_cnt;
static uint8_t fd_buf[256];
static int fd_drive(void) { return (dskreg & 1) ? 0 : (dskreg & 2) ? 1 : (dskreg & 4) ? 2 : 3; }
static uint8_t *fd_sec(void) {
	int d = fd_drive();
	if (!dsk[d] || fd_track > 34 || fd_sector < 1 || fd_sector > 18) return NULL;
	return dsk[d] + (fd_track * 18 + fd_sector - 1) * 256;
}
static void fd_end(int delay) { fd_drq = 0; fd_intrq = 0; fd_intrq_at = delay; }
static void fd_command(uint8_t v) {
	int c = v >> 4;
	fd_cmd = v; fd_rnf = fd_wp = 0; fd_intrq = 0; fd_intrq_at = 0;
	if (c == 0xD) {                                /* force interrupt */
		fd_busy = fd_drq = fd_reading = fd_writing = fd_fmt = 0;
		if (v & 0x0F) fd_intrq = 1;
		return;
	}
	if (c < 8) {                                   /* type I: restore, seek, step */
		fd_type2 = 0; fd_busy = 0;
		if (c == 0) fd_track = 0;
		else if (c == 1) fd_track = fd_data;
		else if (c >= 4 && c < 6 && fd_track < 79) fd_track++;
		else if (c >= 6 && fd_track) fd_track--;
		fd_intrq = 1;
		return;
	}
	fd_type2 = 1; fd_idx = 0;
	if (c == 8 || c == 9) {                        /* read sector */
		uint8_t *s = fd_sec();
		if (!s) { fd_rnf = 1; fd_busy = 0; fd_end(40); return; }
		memcpy(fd_buf, s, 256); fd_reading = 1; fd_busy = 1; fd_drq = 1;
	} else if (c == 0xA || c == 0xB) {             /* write sector */
		if (!fd_sec()) { fd_rnf = 1; fd_busy = 0; fd_end(40); return; }
		fd_writing = 1; fd_busy = 1; fd_drq = 1;
	} else if (c == 0xF) {                         /* write track: the sectors become $FF */
		int d = fd_drive();
		if (!dsk[d] || fd_track > 34) { fd_rnf = 1; fd_end(40); return; }
		memset(dsk[d] + fd_track * 18 * 256, 0xFF, 18 * 256); dsk_dirty[d] = 1;
		fd_fmt = 1; fd_busy = 1; fd_drq = 1;
	} else { fd_busy = 0; fd_end(40); }            /* read address / track: not here */
}
static uint8_t fd_read_data(void) {
	if (!fd_reading || !fd_drq) return fd_data;
	fd_data = fd_buf[fd_idx++];
	if (fd_idx == 256) { fd_reading = 0; fd_busy = 0; fd_end(40); }
	return fd_data;
}
static void fd_write_data(uint8_t v) {
	fd_data = v;
	if (fd_writing && fd_drq) {
		fd_buf[fd_idx++] = v;
		if (fd_idx == 256) {
			uint8_t *s = fd_sec();
			memcpy(s, fd_buf, 256); dsk_dirty[fd_drive()] = 1;
			fd_writing = 0; fd_busy = 0; fd_end(1);
		}
	} else if (fd_fmt && fd_drq && ++fd_idx >= 6250) { fd_fmt = 0; fd_busy = 0; fd_end(1); }
}
static uint8_t fd_status_read(void) {
	uint8_t s;
	if (fd_type2) s = (dsk[fd_drive()] ? 0 : 0x80) | (fd_wp ? 0x40 : 0) | (fd_rnf ? 0x10 : 0)
	                  | (fd_drq ? 2 : 0) | (fd_busy ? 1 : 0);
	else s = (dsk[fd_drive()] ? 0 : 0x80) | 0x20 | (fd_track == 0 ? 4 : 0) | (fd_busy ? 1 : 0);
	fd_intrq = 0;                                  /* reading status clears INTRQ */
	return s;
}

static uint8_t rd(uint16_t a) {
	if (a >= 0xff00) {
		if (a < 0xff20) return pia_read(&pia0, a & 3, 1);
		if (a < 0xff40) return pia_read(&pia1, a & 3, 0);
		if (ndsk && a >= 0xff40 && a <= 0xff4b) {
			if (a == 0xff48) return fd_status_read();
			if (a == 0xff49) return fd_track;
			if (a == 0xff4a) return fd_sector;
			if (a == 0xff4b) return fd_read_data();
			return 0xff;
		}
		if (xram && a >= 0xff50 && a <= 0xff53) {
			if (a == 0xff53) { uint8_t v = xram[xaddr]; xaddr = (xaddr + 1) & XMASK; return v; }
			return xaddr >> (8 * (0xff52 - a));
		}
		if (a >= 0xfff0) return rom[0x3ff0 + (a & 15)];
		return 0xff;
	}
	if (!ty && a >= 0x8000) {
		if (a < 0xc000) return rom[a - 0x8000];
		if (!have_cart) return 0xff;
		return cart[(a - 0xc000) % cart_size];
	}
	return ram[a];
}

static void wr(uint16_t a, uint8_t v) {
	if (a >= 0xff00) {
		if (a < 0xff20) pia_write(&pia0, a & 3, v);
		else if (a < 0xff40) pia_write(&pia1, a & 3, v);
		else if (ndsk && a == 0xff40) dskreg = v;
		else if (ndsk && a == 0xff48) fd_command(v);
		else if (ndsk && a == 0xff49) fd_track = v;
		else if (ndsk && a == 0xff4a) fd_sector = v;
		else if (ndsk && a == 0xff4b) fd_write_data(v);
		else if (xram && a >= 0xff50 && a <= 0xff53) {
			if (a == 0xff53) { xram[xaddr] = v; xaddr = (xaddr + 1) & XMASK; }
			else { int sh = 8 * (0xff52 - a); xaddr = ((xaddr & ~(0xffu << sh)) | ((uint32_t)v << sh)) & XMASK; }
		}
		else if (a >= 0xffc0 && a < 0xffe0) {
			if (vid_log && a < 0xffd4) { sam_vf = (sam_vf & ~(1 << ((a - 0xffc0) >> 1))) | ((a & 1) << ((a - 0xffc0) >> 1));
				fprintf(stderr, "sam V=%d F=$%04x\n", sam_vf & 7, (sam_vf >> 3) << 9); }
			if ((a & 0x1e) == 0x1e) ty = a & 1;   /* $FFDE/$FFDF */
		}
		return;
	}
	if (ty || a < 0x8000) ram[a] = v;
}

/* --- time: 0.894886 MHz, 57 cycles a line, 262 lines a field ------------ */
#define CYC_PER_LINE 57
#define LINES 262
static int line_cyc, line;

static void tick(void) {
	cycles++;
	if (++line_cyc == CYC_PER_LINE) {
		line_cyc = 0;
		pia_c1(&pia0, 0, 0);                 /* HS: a short low pulse */
		pia_c1(&pia0, 0, 1);
		if (++line == LINES) line = 0;
		pia_c1(&pia0, 1, line < 192);        /* FS falls after the picture */
	}
	cpu->irq = pia_irq(&pia0);
	cpu->firq = pia_irq(&pia1);
	if (ndsk) {
		if (fd_intrq_at && --fd_intrq_at == 0) {
			fd_intrq = 1;
			if ((dskreg & 0x80) && fd_type2) fd_nmi_cnt = 12;   /* NMI = halt enable AND INTRQ */
		}
		cpu->nmi = fd_nmi_cnt > 0;
		if (fd_nmi_cnt) fd_nmi_cnt--;
		/* HALT: a read in progress with no byte ready, not yet ended */
		cpu->halt = (dskreg & 0x80) && fd_type2 && !fd_drq && !fd_intrq && fd_intrq_at;
	}
	if ((cycles & 255) == 0) cpu->running = 0;   /* back to main() now and then */
}

/* --- typing -------------------------------------------------------------- */
/* The CoCo's matrix: row r, column c.  '@' and A-Z from (0,0) across, then
 * digits and punctuation, then ENTER CLEAR BREAK ... SHIFT on row 6. */
static int key_pos(int ch, int *shift) {
	*shift = 0;
	if (ch >= 'a' && ch <= 'z') ch -= 32;
	if (ch == '@') return 0;
	if (ch >= 'A' && ch <= 'Z') return ch - 'A' + 1;
	switch (ch) {
	case ' ': return 31;  case '\r': return 48;  case 3: return 50;   /* BREAK */
	case '\f': return 49; /* CLEAR */
	case '0': return 32;
	}
	if (ch >= '1' && ch <= '9') return 32 + ch - '0';
	const char *pun = ":;,-./";              /* positions 42..47 */
	const char *p = strchr(pun, ch);
	if (ch && p) return 42 + (p - pun);
	const char *sh = "!\"#$%&'()";           /* SHIFT 1..9 */
	p = strchr(sh, ch);
	if (ch && p) { *shift = 1; return 33 + (p - sh); }
	const char *sh2 = "*+<=>?";              /* SHIFT : ; , - . / */
	p = strchr(sh2, ch);
	if (ch && p) { *shift = 1; return 42 + (p - sh2); }
	if (ch == '^') return 27;                /* UP arrow */
	if (ch == 8) return 29;                  /* LEFT: backspace */
	if (ch == 21) { *shift = 1; return 29; } /* SHIFT-LEFT */
	if (ch == 9) return 30;                  /* RIGHT */
	if (ch == 10) return 28;                 /* DOWN */
	return -1;
}

static char *typed;                          /* everything to type, in order */
static size_t typed_len, typed_at;
static double type_from = 2.0;
static unsigned long long next_key;
static int key_phase;                        /* 0 idle, 1 down */
static unsigned long hold = 30000, gap = 30000, crgap = 600000;   /* -F: faster */
static unsigned chrout_pc; static FILE *chrlog;  /* -C: what BASIC prints */

static void set_key(int pos, int down) {
	int r = pos / 8, c = pos % 8;
	if (down) keys[c] |= 1 << r; else keys[c] &= ~(1 << r);
}

static void typing(void) {
	if (typed_at >= typed_len) return;
	if (cycles < next_key) return;
	if (typed[typed_at] == 1) {                 /* \w: a second's wait */
		next_key = cycles + 894886; typed_at++; return;
	}
	int sh, pos = key_pos((unsigned char)typed[typed_at], &sh);
	if (key_phase == 0) {
		if (pos >= 0) { set_key(pos, 1); if (sh) set_key(55, 1); }
		key_phase = 1;
		next_key = cycles + hold;           /* held ~2 frames */
	} else {
		if (pos >= 0) { set_key(pos, 0); set_key(55, 0); }
		key_phase = 0;
		/* after ENTER, give the line time to run before the next one */
		next_key = cycles + (typed[typed_at] == '\r' ? crgap : gap);
		typed_at++;
	}
}

static void mem_cycle(void *sptr, bool rnw, uint16_t a) {
	(void)sptr;
	if (rnw) cpu->D = rd(a); else wr(a, cpu->D);
	tick();
}

static void unescape(const char *s) {
	size_t n = strlen(s);
	typed = realloc(typed, typed_len + n + 1);
	for (size_t i = 0; i < n; i++) {
		char c = s[i];
		if (c == '\\' && i + 1 < n) {
			char e = s[++i];
			c = e == 'r' ? '\r' : e == 'c' ? '\f' : e == 'b' ? 8 : e == 'x' ? 3 :
			    e == '<' ? 21 : e == '>' ? 9 : e == 'v' ? 10 : e == 'w' ? 1 : e;
			if (e == 'x' && i + 2 < n) i += 2;   /* \x03 */
		}
		typed[typed_len++] = c;
	}
}

static void print_screen(void) {
	for (int r = 0; r < 16; r++) {
		putchar('|');
		for (int c = 0; c < 32; c++) {
			uint8_t v = ram[0x400 + r * 32 + c];
			int ch;
			if (v & 0x80) ch = '#';
			else { ch = v & 0x3f; if (ch < 0x20) ch += 0x40; }
			if (!(v & 0x40) && !(v & 0x80) && ch >= 'A' && ch <= 'Z') ch += 32; /* not inverse: lower */
			putchar(ch);
		}
		puts("|");
	}
}

/* -b ADDR: report the registers (and with -H the PCs that led there) each
 * time an instruction at ADDR starts; at most 40 reports */
static unsigned bps[8]; static int nbp, hist, nrep, nskip, endpcs;
static uint16_t ring[64]; static unsigned rpos;
/* -p FILE: the cycles spent in each instruction, by its address, from the
 * first time the PC reaches -q ADDR (default: from the start) until it
 * first reaches -Q ADDR */
static const char *proff; static unsigned long long *prof, prof_last;
static int prof_on, prof_pc = -1; static unsigned prof_start = 0x10000, prof_stop = 0x10000;
static void ihook(void *sptr, uint32_t pc) {
	(void)sptr;
	if (prof) {
		if (!prof_on && (prof_start == 0x10000 || pc == prof_start)) { prof_on = 1; prof_last = cycles; }
		if (prof_on == 1) {
			if (prof_pc >= 0) prof[prof_pc] += cycles - prof_last;
			if (pc == prof_stop) prof_on = 2;          /* -Q: and no more */
			prof_pc = pc & 0xffff; prof_last = cycles;
		}
	}
	if (chrlog && pc == chrout_pc && ram[0x6f] == 0) fputc(MC6809_REG_A(cpu), chrlog);
	ring[rpos++ & 63] = pc;
	for (int i = 0; i < nbp; i++) if (bps[i] == pc && nskip > 0) nskip--; else if (bps[i] == pc && nrep < 40) {
		nrep++;
		printf("@%04x A=%02x B=%02x X=%04x Y=%04x U=%04x S=%04x CC=%02x  [S]",
		       pc, MC6809_REG_A(cpu), MC6809_REG_B(cpu), cpu->reg_x, cpu->reg_y,
		       cpu->reg_u, cpu->reg_s, cpu->reg_cc);
		for (int k = 0; k < 8; k++) printf(" %02x", ram[(uint16_t)(cpu->reg_s + k)]);
		printf("  CHARAD=%02x%02x cyc=%llu\n", ram[0xa6], ram[0xa7], cycles);
		if (hist) {
			printf("  from:");
			for (int k = 48; k > 0; k--) printf(" %04x", ring[(rpos - 1 - k) & 63]);
			putchar('\n');
		}
	}
}

int main(int argc, char **argv) {
	double secs = 3.0;
	int show = 1, opt;
	char *dumps[16]; int ndump = 0;
	const char *cartf = NULL, *recf = NULL;
	while ((opt = getopt(argc, argv, "t:k:K:c:d:sSb:HT:PW:R:n:LVFC:EXp:q:Q:D:")) != -1) {
		switch (opt) {
		case 't': secs = atof(optarg); break;
		case 'k': unescape(optarg); break;
		case 'K': type_from = atof(optarg); break;
		case 'c': cartf = optarg; break;
		case 'd': if (ndump < 16) dumps[ndump++] = optarg; break;
		case 's': show = 1; break;
		case 'S': show = 0; break;
		case 'b': if (nbp < 8) bps[nbp++] = strtoul(optarg, NULL, 16); break;
		case 'H': hist = 1; break;
		case 'E': endpcs = 1; break;
		case 'n': nskip = atoi(optarg); break;
		case 'L': dac_log = 1; break;
		case 'V': vid_log = 1; break;
		case 'X': xram = calloc(XMASK + 1, 1); break;
		case 'D': if (ndsk < 4) {
				FILE *df = fopen(optarg, "rb");
				dsk[ndsk] = calloc(DSK_SIZE, 1);
				if (df) { if (fread(dsk[ndsk], 1, DSK_SIZE, df) == 0) {} fclose(df); }
				else memset(dsk[ndsk], 0xFF, DSK_SIZE);
				dsk_path[ndsk++] = optarg;
			} break;
		case 'p': proff = optarg; prof = calloc(0x10000, sizeof *prof); break;
		case 'q': prof_start = strtoul(optarg, NULL, 16); break;
		case 'Q': prof_stop = strtoul(optarg, NULL, 16); break;
		case 'F': hold = 9000; gap = 9000; crgap = 200000; break;
		case 'C': { char fn[256]; if (sscanf(optarg, "%x:%255s", &chrout_pc, fn) == 2) chrlog = fopen(fn, "wb"); break; }
		case 'T': { FILE *tf = fopen(optarg, "rb"); if (!tf) { perror(optarg); return 2; }
			fseek(tf, 0, SEEK_END); tape_len = ftell(tf); rewind(tf);
			tape = malloc(tape_len); if (fread(tape, 1, tape_len, tf) != (size_t)tape_len) return 2;
			fclose(tf); break; }
		case 'P': tape_pol = 1; break;
		case 'R': sscanf(optarg, "%u,%u", &per1, &per0); break;
		case 'W': recf = optarg; break;
		default: return 2;
		}
	}
	if (optind >= argc) { fprintf(stderr, "usage: cocomini [options] ROM16K\n"); return 2; }
	FILE *f = fopen(argv[optind], "rb");
	if (!f) { perror(argv[optind]); return 2; }
	size_t n = fread(rom, 1, sizeof rom, f);
	fclose(f);
	if (n == 8192) { memmove(rom + 8192, rom, 8192); memset(rom, 0xff, 8192); }
	else if (n != 16384) { fprintf(stderr, "ROM must be 8 or 16 KB\n"); return 2; }
	if (cartf) {
		f = fopen(cartf, "rb");
		if (!f) { perror(cartf); return 2; }
		cart_size = fread(cart, 1, sizeof cart, f);
		fclose(f);
		have_cart = cart_size > 0;
		if (cart_size > 8192) cart_size = 16384; else cart_size = 8192;
	}
	next_key = (unsigned long long)(type_from * 894886);

	pia1.c1_level[1] = 1;                    /* CART is pulled high: no edge at start */
	struct part *p = mc6809_part.funcs->allocate();
	cpu = (struct MC6809 *)p;
	mc6809_part.funcs->initialise(p, NULL);
	cpu->mem_cycle = DELEGATE_AS2(void, bool, uint16, mem_cycle, NULL);
	if (nbp || chrlog || endpcs || prof) cpu->instruction_hook = DELEGATE_AS1(void, uint32, ihook, NULL);
	unsigned long long limit = (unsigned long long)(secs * 894886);
	/* the cartridge's CART line: an edge a few ms in, as a Program Pak gives */
	while (cycles < limit) {
		cpu->running = 1;
		cpu->run(cpu);
		typing();
		/* a disk ROM ("DK") does not drive CART, as on the Nano and on a
		   real disk controller cartridge: BASIC starts it itself */
		pia_c1(&pia1, 1, have_cart && !(cart[0] == 'D' && cart[1] == 'K') && cycles > 20000
		                 ? (int)((cycles / 400) & 1) : 1);
	}
	if (chrlog) fclose(chrlog);
	for (int d = 0; d < ndsk; d++) if (dsk_dirty[d]) {
		FILE *df = fopen(dsk_path[d], "wb");
		if (df) { fwrite(dsk[d], 1, DSK_SIZE, df); fclose(df); }
	}
	if (prof) {
		FILE *pf = fopen(proff, "w");
		if (pf) { for (int a = 0; a < 0x10000; a++) if (prof[a]) fprintf(pf, "%04x %llu\n", a, prof[a]); fclose(pf); }
	}
	if (endpcs) { printf("last PCs:"); for (int k = 48; k > 0; k--) printf(" %04x", ring[(rpos - k) & 63]); putchar('\n'); }
	if (show) print_screen();
	if (recf) { FILE *wf = fopen(recf, "wb"); if (wf) { fwrite(rec, 1, rec_len, wf); fclose(wf); } }
	if (tape) fprintf(stderr, "tape: bit %ld of %ld\n", tape_bit, tape_len * 8);
	for (int i = 0; i < ndump; i++) {
		unsigned a, l;
		if (sscanf(dumps[i], "%x:%x", &a, &l) != 2) continue;
		printf("%04x:", a);
		for (unsigned k = 0; k < l; k++) printf(" %02x", rd((uint16_t)(a + k)));
		putchar('\n');
	}
	return 0;
}
