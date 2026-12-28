/* cocomini -- a headless CoCo 2 for testing BASIC ROMs, fast.
 *
 *   cocomini [options] ROM16K
 *     -t SECONDS     how long to run, emulated time (default 3); a hard stop
 *     -k "TEXT"      type TEXT once BASIC is up (\r for ENTER, \x03 BREAK,
 *                    \c CLEAR, \b left, \< SHIFT-left, \> right, \v down);
 *                    may be given more than once, typed in order
 *     -K SECONDS     when to start typing (default 2.0)
 *     -c CART        a cartridge image at $C000 (8 or 16 KB)
 *     -B DSK         a DriveWire disk behind a Becker port at $FF41-$FF42
 *                    (up to four: DriveWire drives 0-3)
 *     -1             the extended memory 1 MB, as on firmware before 20261213
 *     -d ADDR:LEN    dump memory as hex at the end (hex), more than once
 *     -s             print the 32x16 text screen at the end (the default)
 *     -S             do not print the screen
 *     -l file        what is sent to the serial printer, as bytes
 *     -G CHARROM     live: run in real time until told to stop, writing each
 *                    field to stdout as 320 x 240 RGB (the picture as the
 *                    CoCo2 Nano draws it, border and all, from its character
 *                    ROM file src/video/charrom.hex), and reading keys,
 *                    sticks and buttons from stdin, a command a line:
 *                      k COL ROW 0|1   a key up or down      j AXIS 0-63  a stick
 *                      b N 0|1         fire button 0 right, 1 left
 *                      a 0|1|2         artifact colours off, phase A, phase B
 *                      m 0|1           sound on, or muted
 *                      r               the reset button      q  stop
 *     -A "COMMAND"   live: the sound, 16-bit 22050 Hz mono, piped to COMMAND
 *     -u             live, unpaced: as fast as it goes, not 60 fields a second
 *                    (for tests reading the frames); stdin also takes
 *                      d ADDR LEN      memory as hex to stderr, "d ADDR: .."
 *                      w ADDR B B ...  write bytes (hex) into memory
 *                      W ADDR          log the next 40 writes to ADDR (as -w)
 *     -x FILE        the extended memory (-X) preloaded from FILE, at 0
 *     -o FILE        at the end, the picture as a 320 x 240 PPM
 *     -Y FILE        at the end, the extended memory (-X) to FILE, 1 MB
 *                    (with -3, the 512K)
 *     -3             a CoCo 3's GIME, enough of it for a program started
 *                    from (CoCo 2) BASIC: 512K and the MMU (task 0),
 *                    INIT0 and the constant page, the video registers and
 *                    the palette, its graphics modes in the picture; and
 *                    stdin's P ADDR LEN dumps the 512K by physical address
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
#include <fcntl.h>
#include <signal.h>
#include <time.h>
#include <sys/select.h>
#include "delegate.h"
#include "part.h"
#include "mc6809/mc6809.h"

extern const struct partdb_entry mc6809_part;
static struct MC6809 *cpu;

static uint8_t ram[65536];
/* -3: a CoCo 3's GIME as far as a program run from CoCo 2 BASIC needs it:
   512K, the MMU (task 0), INIT0, the video registers and the palette, and
   the GIME's graphics modes drawn from the physical memory */
static int coco3;
static uint8_t *gram;                     /* 512K */
static uint8_t gmmu[16] = {0x38,0x39,0x3a,0x3b,0x3c,0x3d,0x3e,0x3f,0x38,0x39,0x3a,0x3b,0x3c,0x3d,0x3e,0x3f};
static uint8_t gime[16], gpal[16];
static inline uint8_t *lram(uint16_t a) {
	if (!coco3) return &ram[a];
	if (a >= 0xfe00 && a < 0xff00 && (gime[0] & 8)) return &gram[0x7fe00 + (a & 0xff)];
	unsigned task = (gime[1] & 1) << 3;
	return &gram[(((unsigned)gmmu[task | (a >> 13)] & 0x3f) << 13) | (a & 0x1fff)];
}
static uint8_t rom[16384];
static uint8_t cart[16384];
static int     have_cart, cart_size;
static int     ty;                       /* SAM map type: 1 = all RAM */

/* --- MC6821 ----------------------------------------------------------- */
static int line_cyc, line;          /* (the picture's line: see tick) */
struct pia {
	uint8_t ddr[2], out[2], cr[2];
	int     irq1[2];                     /* C1 flag, bit 7 of the control reg */
	int     c1_level[2];
};
static struct pia pia0, pia1;

/* -l file: the serial printer.  What goes to PIA1 PA1 ($FF20 bit 1) framed
 * as printer_rx.v frames it, by counting writes rather than timing them:
 * a 0 after the line has been high is a start bit, the next eight writes
 * the data (least significant first), then the stop bit; each byte to the
 * file.  PIA1 PB0, the printer's BUSY, reads 0: always ready. */
static FILE *lptf;
static int lpt_st;
static unsigned lpt_byte;
static void lpt_write(uint8_t v) {
	int b = (v >> 1) & 1;
	if (lpt_st == 0) { if (!b) { lpt_st = 1; lpt_byte = 0; } }
	else if (lpt_st <= 8) { lpt_byte |= (unsigned)b << (lpt_st - 1); lpt_st++; }
	else { if (b) { fputc(lpt_byte, lptf); fflush(lptf); } lpt_st = 0; }
}

static uint8_t keys[8];
static unsigned long long cycles;        /* TIME, in 0.894886 MHz cycles */
static unsigned long long hcyc;          /* the same in half cycles, 1.79 MHz */
static int turbo;                        /* SAM R1 ($FFD9): the CPU at 1.79 MHz */

/* -G live: sticks, buttons, sound */
static int live, unpaced, joy[4] = {32, 32, 32, 32}, fire_btn, artifact = 1, muted;
static FILE *audio_out;
static int alevel;                            /* the sound's level now */
static void audio_level(void);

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
	if (!live) return rows | 0x80;               /* comparator high: centred stick */
	rows &= ~fire_btn;                           /* the buttons pull PA0/PA1 low */
	int sel = ((pia0.cr[0] & 0x38) == 0x38) | (((pia0.cr[1] & 0x38) == 0x38) << 1);
	int dac = (pia1.out[0] >> 2) & 63;
	/* as coco_joystick.v: a 7-bit stick 2v+1 against {dac,0}, so the stick
	   at v reads back v, 63 included */
	return rows | (joy[sel] >= dac ? 0x80 : 0);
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
static int vid_line(void);       /* the scan line now, for -V */
static int motor(void) { return (pia1.cr[0] & 0x38) == 0x38; }
static void pia_write(struct pia *p, int reg, uint8_t v) {
	int port = reg >> 1;
	if (p == &pia1 && reg == 0 && (p->cr[0] & 4) && motor()) rec_dac(v, cycles);
	if (p == &pia1 && reg == 0 && (p->cr[0] & 4) && lptf) lpt_write(v);
	if (p == &pia1 && reg == 2 && (p->cr[1] & 4) && vid_log) fprintf(stderr, "ff22 %02x line %d cyc %d\n", v, line, line_cyc);
	if (p == &pia1 && reg == 0 && (p->cr[0] & 4) && dac_log && ndaclog < 4000) {
		ndaclog++; fprintf(stderr, "dac %llu %02x\n", cycles, v);
	}
	if (reg & 1) {
		static unsigned long long part;      /* the tape stops where it is */
		int was = motor();
		p->cr[port] = v & 0x3f;
		if (audio_out) audio_level();
		if (p == &pia1 && was != motor()) {
			if (was) { tape_tick(cycles); part = cycles - bit_start; }
			else { bit_start = cycles; part = 0; lead_bits = 256 * 8; }
		}
		return;
	}
	if (p->cr[port] & 4) p->out[port] = v; else p->ddr[port] = v;
	if (audio_out) audio_level();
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

/* -X: the CoCo Nano's extended memory behind a port at $FF50-$FF53: three
   address bytes (high first, each readable, the high one keeping only the
   bits there are) and the data byte, the address stepping on after each
   read or write of $FF53.  8 MB as on the CoCo 2 Nano, 4 MB with -3 as on
   the CoCo 3 Nano; -1 gives the 1 MB of firmware from before 13 December
   2026. */
static uint8_t *xram;
static uint32_t xaddr;
#define XMAX 0x800000
static uint32_t XMASK = XMAX - 1;
static int xmem1;

/* -D FILE (up to four times, drives 0-3): a .DSK image (35 tracks of 18
   256-byte sectors, single sided) on a WD1793 at $FF40/$FF48-$FF4B, as the
   CoCo2 Nano's src/io/fdc1793.v has it -- including what Disk BASIC relies
   on: with halt enable ($FF40 bit 7) the CPU is held while a read has no byte
   ready, and the end of a sector read or write is an NMI.  INTRQ comes a
   little after the last byte, as on the real part (its CRC bytes go past
   first), so the byte is stored before the NMI.  Images are written back on
   exit. */
#define DSK_SIZE (35 * 18 * 256)

/* -B: a FujiNet Fast edition's Becker port at $FF41-$FF42 with a DriveWire
   server behind it, serving up to four disk images as DriveWire drives 0-3
   (NANO LEDGER's drives #0-#3).  $FF41 reads 2 while a byte waits
   and 0 otherwise, as becker_uart.v does; without -B it reads $FF, as the
   standard edition's does.  READEX ($D2) and WRITE ($57) are answered,
   with DriveWire's 16-bit sum checksums; any other opcode is dropped.
   Faults: COCOMINI_DWFAIL=n makes the n-th READEX's checksum
   reply E_CRC once, to exercise the retry. */
static uint8_t *dw[4]; static const char *dw_path[4]; static int ndw, dw_dirty[4];
static uint8_t dwq[2048]; static int dwq_h, dwq_t;           /* to the CoCo */
static uint8_t dwc[270]; static int dwc_n;                    /* from it */
static int dw_reads, dw_fail_at;
static void dw_put(uint8_t v) { dwq[dwq_h] = v; dwq_h = (dwq_h + 1) & 2047; }
static unsigned dw_sum(const uint8_t *s) { unsigned c = 0; for (int i = 0; i < 256; i++) c += s[i]; return c & 0xffff; }
static uint8_t *dw_sec(int d, unsigned lsn) { return (d < 4 && dw[d] && lsn < 630) ? dw[d] + lsn * 256 : NULL; }
static void dw_write(uint8_t v) {
	dwc[dwc_n++] = v;
	uint8_t op = dwc[0];
	if (op == 0xD2) {                                         /* READEX */
		if (dwc_n == 5) {
			uint8_t *s = dw_sec(dwc[1], (dwc[2] << 16) | (dwc[3] << 8) | dwc[4]);
			for (int i = 0; i < 256; i++) dw_put(s ? s[i] : 0);
		} else if (dwc_n == 7) {
			uint8_t *s = dw_sec(dwc[1], (dwc[2] << 16) | (dwc[3] << 8) | dwc[4]);
			unsigned ck = (dwc[5] << 8) | dwc[6];
			dw_reads++;
			if (!s) dw_put(0xF6);                              /* E_NOTRDY */
			else if (dw_reads == dw_fail_at || ck != dw_sum(s)) dw_put(0xF3);   /* E_CRC */
			else dw_put(0);
			dwc_n = 0;
		}
	} else if (op == 0x57) {                                  /* WRITE */
		if (dwc_n == 5 + 256 + 2) {
			uint8_t *s = dw_sec(dwc[1], (dwc[2] << 16) | (dwc[3] << 8) | dwc[4]);
			unsigned ck = (dwc[261] << 8) | dwc[262];
			if (!s) dw_put(0xF6);
			else if (ck != dw_sum(dwc + 5)) dw_put(0xF3);
			else { memcpy(s, dwc + 5, 256); dw_dirty[dwc[1]] = 1; dw_put(0); }
			dwc_n = 0;
		}
	} else dwc_n = 0;
}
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
		if (ndw && a == 0xff41) return dwq_t != dwq_h ? 0x02 : 0x00;
		if (ndw && a == 0xff42) {
			if (dwq_t == dwq_h) return 0;
			uint8_t v = dwq[dwq_t]; dwq_t = (dwq_t + 1) & 2047; return v;
		}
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
		if (coco3 && a >= 0xff90 && a < 0xffa0) return gime[a & 15];
		if (coco3 && a >= 0xffa0 && a < 0xffb0) return gmmu[a & 15];
		if (coco3 && a >= 0xffb0 && a < 0xffc0) return gpal[a & 15];
		if (a >= 0xfff0) return rom[0x3ff0 + (a & 15)];
		return 0xff;
	}
	if (!ty && a >= 0x8000) {
		if (a < 0xc000) return rom[a - 0x8000];
		if (!have_cart) return 0xff;
		return cart[(a - 0xc000) % cart_size];
	}
	return *lram(a);
}

static int watch = -1, nwatch;
static void wr(uint16_t a, uint8_t v) {
	if (a == watch && nwatch < 40) {
		nwatch++;
		fprintf(stderr, "w %04x = %02x  pc %04x  S=%04x X=%04x Y=%04x U=%04x cyc=%llu\n", a, v,
		        cpu->reg_pc, cpu->reg_s, cpu->reg_x, cpu->reg_y, cpu->reg_u, cycles);
	}
	if (a >= 0xff00) {
		if (a < 0xff20) pia_write(&pia0, a & 3, v);
		else if (a < 0xff40) pia_write(&pia1, a & 3, v);
		else if (ndw && a == 0xff42) dw_write(v);
		else if (ndsk && a == 0xff40) dskreg = v;
		else if (ndsk && a == 0xff48) fd_command(v);
		else if (ndsk && a == 0xff49) fd_track = v;
		else if (ndsk && a == 0xff4a) fd_sector = v;
		else if (ndsk && a == 0xff4b) fd_write_data(v);
		else if (xram && a >= 0xff50 && a <= 0xff53) {
			if (a == 0xff53) { xram[xaddr] = v; xaddr = (xaddr + 1) & XMASK; }
			else { int sh = 8 * (0xff52 - a); xaddr = ((xaddr & ~(0xffu << sh)) | ((uint32_t)v << sh)) & XMASK; }
		}
		else if (coco3 && a >= 0xff90 && a < 0xffa0) gime[a & 15] = v;
		else if (coco3 && a >= 0xffa0 && a < 0xffb0) gmmu[a & 15] = v & 0x3f;
		else if (coco3 && a >= 0xffb0 && a < 0xffc0) gpal[a & 15] = v & 0x3f;
		else if (a >= 0xffc0 && a < 0xffe0) {
			if (a < 0xffd4) { sam_vf = (sam_vf & ~(1 << ((a - 0xffc0) >> 1))) | ((a & 1) << ((a - 0xffc0) >> 1));
				if (vid_log) fprintf(stderr, "sam V=%d F=$%04x line %d\n", sam_vf & 7, (sam_vf >> 3) << 9, vid_line()); }
			if ((a & 0x1e) == 0x1e) ty = a & 1;   /* $FFDE/$FFDF */
			if ((a & 0x1e) == 0x18) turbo = a & 1; /* $FFD8/$FFD9: R1 */
		}
		return;
	}
	if (ty || a < 0x8000) *lram(a) = v;
}

/* --- time: 0.894886 MHz, 57 cycles a line, 262 lines a field ------------ */
/* With SAM R1 set the CPU runs at 1.79 MHz and a line is 114 of its cycles,
   as on the CoCo2 Nano, whose picture keeps its timing at double speed (its
   VDG reads the RAM through a port of its own).  So time is counted in half
   cycles: a CPU cycle is two of them at the normal rate and one in turbo. */
#define CYC_PER_LINE 57
#define LINES 262
static int line_cyc, line;
static int vid_line(void) { return line; }
/* $FF22 as each picture line had it, taken half-way along the line: a
   program may change the VDG's mode between lines (the Nano's VDG takes its
   mode pins live, as the real one does), and render() draws each line in
   its own. */
static uint8_t lmode[LINES];
static int lmode_taken;

static long long aacc; static int acnt; static unsigned aphase;
static int16_t abuf[2048]; static int alen;
static double axp, ayp;                        /* the DC blocker */
static void tick(void) {
	int step = turbo ? 1 : 2;
	hcyc += step;
	cycles = hcyc >> 1;
	if (audio_out) {
		aacc += alevel; acnt++; aphase += 22050 * step;
		if (aphase >= 2 * 894886) {
			aphase -= 2 * 894886;
			double x = (double)aacc / acnt, y = x - axp + 0.995 * ayp;
			axp = x; ayp = y; aacc = 0; acnt = 0;
			if (alen < 2048) abuf[alen++] = y > 32767 ? 32767 : y < -32768 ? -32768 : (int16_t)y;
		}
	}
	line_cyc += step;
	if (!lmode_taken && line_cyc >= CYC_PER_LINE) {
		lmode[line] = pia1.out[1];
		lmode_taken = 1;
	}
	if (line_cyc >= 2 * CYC_PER_LINE) {
		lmode_taken = 0;
		line_cyc -= 2 * CYC_PER_LINE;
		pia_c1(&pia0, 0, 0);                 /* HS: a short low pulse */
		pia_c1(&pia0, 0, 1);
		if (++line == LINES) line = 0;
		pia_c1(&pia0, 1, line < 192);        /* FS falls after the picture */
		if ((line == 192 || line == 0 || line == 100) && getenv("COCOMINI_FSLOG")) {   /* (debugging) */
			static int fsn; unsigned a = strtoul(getenv("COCOMINI_FSLOG"), NULL, 16);
			if (line == 192) fsn++;
			if (line == 192 && getenv("COCOMINI_FSERR")) fprintf(stderr, "fserr %d\n", (int)(signed char)(uint8_t)(ram[0x0111] + 1 - 6 - ram[a]));
			if (fsn % 60 == 0) fprintf(stderr, "line %d: rp %02x, at %04x: %02x %02x %02x %02x %02x\n",
				line, ram[0x0111], a, ram[a], ram[a + 1], ram[a + 2], ram[a + 3], ram[a + 4]);
		}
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
			uint8_t v = *lram(0x400 + r * 32 + c);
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
/* COCOMINI_GAP=ADDR,CYCLES (debugging): when the code at ADDR has not run
   for CYCLES, print where the CPU has been since (a PC every 256 cycles) */
static unsigned gap_pc = 0x10000, gap_max; static unsigned long long gap_last, gap_samp;
static uint16_t gap_ring[256]; static unsigned gap_n;
static void ihook(void *sptr, uint32_t pc) {
	(void)sptr;
	if (gap_pc != 0x10000) {
		if (cycles - gap_samp >= 256) { gap_samp = cycles; gap_ring[gap_n++ & 255] = pc; }
		if (pc == gap_pc) {
			if (gap_last && cycles - gap_last > gap_max) {
				unsigned k = (unsigned)((cycles - gap_last) / 256); if (k > 255) k = 255;
				fprintf(stderr, "gap %llu:", cycles - gap_last);
				for (unsigned i = gap_n - k; i != gap_n; i++) fprintf(stderr, " %04x", gap_ring[i & 255]);
				fprintf(stderr, "\n");
			}
			gap_last = cycles; gap_n = 0;
		}
	}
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

/* --- live: sound, picture, input ----------------------------------------- */
/* The sound: the 6-bit DAC when sound is on (PIA1 CB2) and the analogue
   switch (PIA0 CA2, CB2) has it, plus the single-bit sound on PIA1 PB1. */
static void audio_level(void) {
	int en = (pia1.cr[1] & 0x38) == 0x38;
	int sel = ((pia0.cr[0] & 0x38) == 0x38) | (((pia0.cr[1] & 0x38) == 0x38) << 1);
	int l = 0;
	if (en && sel == 0) l = ((pia1.out[0] >> 2) & 63) * 360;
	if ((pia1.ddr[1] & 2) && (pia1.out[1] & 2)) l += 4000;
	alevel = muted ? 0 : l;
}

/* The picture, as src/video/mc6847.v draws it: the active 256 x 192 in a
   border, the SAM's V bits deciding which byte each line takes (V even: rows
   of 32 bytes held 12/3/2/1 lines; V odd: rows of the VDG's own width held
   3/2/1/1), the character row counted apart, text the colour set's colour
   against black (INV, bit 6, flipping it), SG4 blocks in the 8 colours, and
   RG6 in the white set through the artifact filter. */
static uint8_t cgrom[2048];
static const uint8_t PAL[8][3] = {{0x07,0xFF,0x00},{0xFF,0xFF,0x00},{0x3B,0x08,0xFF},{0xCC,0x00,0x3B},
	{0xFF,0xFF,0xFF},{0x07,0xE3,0x99},{0xFF,0x1C,0xFF},{0xFF,0x81,0x00}};
static const uint8_t BLACK[3] = {0, 0, 0}, GREEN[3] = {0x07,0xFF,0x00}, BUFF[3] = {0xFF,0xFF,0xFF},
	ORANGE[3] = {0xFF,0x81,0x00};
#define FW 320
#define FH 240
static uint8_t frame[FW * FH * 3];
static void px(int x, int y, const uint8_t *c) { uint8_t *p = frame + (y * FW + x) * 3; p[0] = c[0]; p[1] = c[1]; p[2] = c[2]; }
static int clamp8(int v) { return v < 0 ? 0 : v > 255 ? 255 : v; }
static void gime_rgb(uint8_t v, uint8_t *c) {
	int r = ((v >> 4) & 2) | ((v >> 2) & 1), g = ((v >> 3) & 2) | ((v >> 1) & 1), b = ((v >> 2) & 2) | (v & 1);
	c[0] = r * 85; c[1] = g * 85; c[2] = b * 85;
}
static void render_gime(void) {
	static const int hb[8] = {16, 20, 32, 40, 64, 80, 128, 160};
	static const int lpf[4] = {192, 200, 192, 225};
	int bpr = hb[(gime[9] >> 2) & 7], cres = gime[9] & 3, lines = lpf[(gime[9] >> 5) & 3];
	int ppb = cres == 0 ? 8 : cres == 1 ? 4 : 2, w = bpr * ppb, bits = 8 / ppb;
	uint32_t base = ((uint32_t)gime[13] << 11) | ((uint32_t)gime[14] << 3);
	uint8_t c[3];
	gime_rgb(gime[10], c);
	for (int y = 0; y < FH; y++) for (int x = 0; x < FW; x++) px(x, y, c);
	int x0 = (FW - w) / 2, y0 = (FH - lines) / 2;
	if (x0 < 0) x0 = 0;
	for (int y = 0; y < lines && y0 + y < FH; y++) {
		const uint8_t *src = gram + ((base + (uint32_t)y * bpr) & 0x7ffff);
		for (int x = 0; x < w && x0 + x < FW; x++) {
			int b = src[(x * bits) >> 3], sh = 8 - bits - ((x * bits) & 7);
			gime_rgb(gpal[(b >> sh) & ((1 << bits) - 1)], c);
			px(x0 + x, y0 + y, c);
		}
	}
}
static void render(void) {
	if (coco3 && !(gime[0] & 0x80) && (gime[8] & 0x80)) { render_gime(); return; }
	uint8_t ff22 = pia1.out[1];
	int ag = ff22 >> 7, gm = (ff22 >> 4) & 7, css = (ff22 >> 3) & 1;
	int v = sam_vf & 7, base = (sam_vf >> 3) << 9;
	int bpr;
	static const int even_l[4] = {12, 3, 2, 1}, odd_l[4] = {3, 2, 1, 1};
	const uint8_t *bord = ag ? (css ? BUFF : GREEN) : BLACK;
	for (int y = 0; y < FH; y++) for (int x = 0; x < FW; x++) px(x, y, bord);
	if (getenv("COCOMINI_LMODE")) {                /* (debugging: the modes by line) */
		static int lmn;
		if (++lmn % 60 == 0) {
			fprintf(stderr, "lmode");
			for (int y = 0; y < 192; y++) if (!y || lmode[y] != lmode[y - 1]) fprintf(stderr, " %d:%02x", y, lmode[y]);
			fprintf(stderr, "\n");
		}
	}
	for (int y = 0; y < 192; y++) {
		ff22 = lmode[y];                      /* this line's own mode */
		ag = ff22 >> 7; gm = (ff22 >> 4) & 7; css = (ff22 >> 3) & 1;
		bpr = (!ag || gm == 2 || gm == 4 || gm == 6 || gm == 7) ? 32 : 16;
		int row_base = (v & 1) ? (y / odd_l[v >> 1]) * bpr : (y / even_l[v >> 1]) * 32;
		int line = y % 12;
		const uint8_t *src = lram((base + row_base) & 0xffff);
		int bits[256];
		for (int x = 0; x < 256; x++) {
			const uint8_t *c = BLACK;
			if (!ag) {
				uint8_t b = src[x >> 3];
				if (b & 0x80) {
					int q = ((line >= 6) << 1) | ((x & 7) >= 4);
					if (b & (8 >> q)) c = PAL[(b >> 4) & 7];
				} else {
					int on = ((cgrom[(b & 0x3f) * 16 + line] >> (7 - (x & 7))) & 1) ^ ((b >> 6) & 1);
					c = on ? (css ? ORANGE : GREEN) : BLACK;
				}
				px(32 + x, 24 + y, c);
			} else {
				int two = (gm & 1) != 0;                    /* GM odd: 2 colours */
				int dots = 256 / (bpr * (two ? 8 : 4));     /* dots a pixel */
				int p = x / dots, b = src[two ? p >> 3 : p >> 2];
				if (two) {
					int on = (b >> (7 - (p & 7))) & 1;
					bits[x] = on;
					c = on ? (css ? BUFF : GREEN) : BLACK;
				} else {
					c = PAL[(css << 2) | ((b >> (6 - 2 * (p & 3))) & 3)];
				}
				px(32 + x, 24 + y, c);
			}
		}
		if (ag && gm == 7 && css && artifact) {             /* the artifact filter */
			static const int yt[5] = {0, 64, 128, 191, 255};
			for (int x = 0; x < 256; x++) {
				int d2 = x >= 2 ? bits[x - 2] : 0, d1 = x >= 1 ? bits[x - 1] : 0, on = bits[x];
				int p1 = x < 255 ? bits[x + 1] : 0, p2 = x < 254 ? bits[x + 2] : 0;
				int l = yt[d1 + 2 * on + p1], t = (d2 + 2 * on + p2) - (2 * d1 + 2 * p1);
				int flip = (x & 1) ^ (artifact == 1);
				int a = flip ? -t : t;
				uint8_t c[3] = {clamp8(l - 32 * a), l, clamp8(l + 32 * a)};
				px(32 + x, 24 + y, c);
			}
		}
	}
}

static int load_charrom(const char *path) {
	FILE *f = fopen(path, "r");
	if (!f) { perror(path); return 0; }
	char ln[64]; int n = 0;
	while (n < 2048 && fgets(ln, sizeof ln, f)) {
		if (ln[0] == '/' || ln[0] == '\n') continue;
		cgrom[n++] = strtoul(ln, NULL, 16);
	}
	fclose(f);
	return n >= 1024;
}

/* the commands from stdin; 0 to stop */
static int live_input(void) {
	static char buf[16384]; static int len;
	for (;;) {
		if (len >= (int)sizeof buf - 1) break;      /* full: use what is here first */
		ssize_t r = read(0, buf + len, sizeof buf - 1 - len);
		if (r == 0) return 0;                       /* the window went: stop */
		if (r < 0) break;
		len += r;
	}
	buf[len] = 0;
	char *nl;
	while ((nl = strchr(buf, '\n'))) {
		*nl = 0;
		int a = 0, b = 0, c = 0;
		if (buf[0] == 'k' && sscanf(buf + 1, "%d %d %d", &a, &b, &c) == 3 && a >= 0 && a < 8 && b >= 0 && b < 7) {
			if (c) keys[a] |= 1 << b; else keys[a] &= ~(1 << b);
		} else if (buf[0] == 'j' && sscanf(buf + 1, "%d %d", &a, &b) == 2 && a >= 0 && a < 4) {
			joy[a] = b < 0 ? 0 : b > 63 ? 63 : b;
		} else if (buf[0] == 'b' && sscanf(buf + 1, "%d %d", &a, &b) == 2 && a >= 0 && a < 2) {
			if (b) fire_btn |= 1 << a; else fire_btn &= ~(1 << a);
		} else if (buf[0] == 'a' && sscanf(buf + 1, "%d", &a) == 1) {
			artifact = a;
		} else if (buf[0] == 'm' && sscanf(buf + 1, "%d", &a) == 1) {
			muted = a; audio_level();
		} else if (buf[0] == 'r') {
			cpu->reset(cpu);
		} else if (buf[0] == 'W' && sscanf(buf + 1, "%x", &a) == 1) {
			watch = a; nwatch = 0;              /* a new watch, logged afresh */
		} else if (buf[0] == 'w' && sscanf(buf + 1, "%x", &a) == 1) {
			char *q = buf + 1;
			strtoul(q, &q, 16);
			for (;;) { char *e; unsigned long v = strtoul(q, &e, 16); if (e == q) break; *lram(a++ & 0xffff) = v; q = e; }
		} else if (buf[0] == 'd' && sscanf(buf + 1, "%x %x", &a, &b) == 2) {
			fprintf(stderr, "d %04x:", a);
			for (int i = 0; i < b && i < 4096; i++) fprintf(stderr, " %02x", *lram((a + i) & 0xffff));
			fputc('\n', stderr); fflush(stderr);
		} else if (buf[0] == 'P' && coco3 && sscanf(buf + 1, "%x %x", &a, &b) == 2) {
			fprintf(stderr, "d %05x:", a);
			for (int i = 0; i < b && i < 4096; i++) fprintf(stderr, " %02x", gram[(a + i) & 0x7ffff]);
			fputc('\n', stderr); fflush(stderr);
		} else if (buf[0] == 'q') return 0;
		len -= (nl + 1 - buf);
		memmove(buf, nl + 1, len + 1);
	}
	return 1;
}

static double now_us(void) {
	struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1e6 + t.tv_nsec / 1e3;
}

int main(int argc, char **argv) {
	double secs = 3.0;
	int show = 1, opt;
	char *dumps[16]; int ndump = 0;
	const char *cartf = NULL, *recf = NULL, *xfile = NULL, *ofile = NULL, *yfile = NULL;
	const char *charromf = NULL, *audiocmd = NULL;
	if (getenv("COCOMINI_GAP")) sscanf(getenv("COCOMINI_GAP"), "%x,%u", &gap_pc, &gap_max);
	while ((opt = getopt(argc, argv, "t:k:K:c:d:sSb:w:HT:PW:R:n:LVFC:EXp:q:Q:D:G:A:ux:o:Y:3l:1B:")) != -1) {
		switch (opt) {
		case 'G': live = 1; charromf = optarg; break;
		case 'A': audiocmd = optarg; break;
		case 't': secs = atof(optarg); break;
		case 'k': unescape(optarg); break;
		case 'K': type_from = atof(optarg); break;
		case 'c': cartf = optarg; break;
		case 'd': if (ndump < 16) dumps[ndump++] = optarg; break;
		case 's': show = 1; break;
		case 'S': show = 0; break;
		case 'b': if (nbp < 8) bps[nbp++] = strtoul(optarg, NULL, 16); break;
		case 'w': watch = strtoul(optarg, NULL, 16); break;
		case 'H': hist = 1; break;
		case 'E': endpcs = 1; break;
		case 'n': nskip = atoi(optarg); break;
		case 'L': dac_log = 1; break;
		case 'V': vid_log = 1; break;
		case 'X': if (!xram) xram = calloc(XMAX, 1); break;
		case '1': xmem1 = 1; break;
		case 'B': if (ndw < 4) {
				FILE *df = fopen(optarg, "rb");
				dw[ndw] = calloc(DSK_SIZE, 1);
				if (df) { if (fread(dw[ndw], 1, DSK_SIZE, df) == 0) {} fclose(df); }
				else memset(dw[ndw], 0xFF, DSK_SIZE);
				dw_path[ndw++] = optarg;
			} break;
		case 'x': xfile = optarg; if (!xram) xram = calloc(XMAX, 1); break;
		case 'o': ofile = optarg; break;
		case 'Y': yfile = optarg; break;
		case 'u': unpaced = 1; break;
		case '3': coco3 = 1; if (!gram) gram = calloc(0x80000, 1); break;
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
		case 'l': lptf = fopen(optarg, "wb"); if (!lptf) { perror(optarg); return 2; } break;
		case 'R': sscanf(optarg, "%u,%u", &per1, &per0); break;
		case 'W': recf = optarg; break;
		default: return 2;
		}
	}
	if (optind >= argc) { fprintf(stderr, "usage: cocomini [options] ROM16K\n"); return 2; }
	if (xmem1) XMASK = 0xfffff;
	else if (coco3) XMASK = 0x3fffff;
	if (xfile) {
		FILE *xf = fopen(xfile, "rb");
		if (!xf) { perror(xfile); return 2; }
		size_t n = fread(xram, 1, XMASK + 1, xf); fclose(xf);
		fprintf(stderr, "xmem: %zu bytes from %s\n", n, xfile);
	}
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
	if (live) {
		if (!load_charrom(charromf)) return 2;
		/* a sound player that stops (or never starts) must not stop the
		   picture: no SIGPIPE, and a failed write just ends the sound */
		signal(SIGPIPE, SIG_IGN);
		if (audiocmd) { audio_out = popen(audiocmd, "w"); if (audio_out) audio_level(); }
		fcntl(0, F_SETFL, fcntl(0, F_GETFL) | O_NONBLOCK);
		limit = ~0ULL;
		show = 0;
	}
	unsigned long long field_len = CYC_PER_LINE * LINES, last_field = 0;
	double next_us = now_us();
	/* the cartridge's CART line: an edge a few ms in, as a Program Pak gives */
	while (cycles < limit) {
		cpu->running = 1;
		cpu->run(cpu);
		typing();
		/* a disk ROM ("DK") does not drive CART, as on the Nano and on a
		   real disk controller cartridge: BASIC starts it itself */
		pia_c1(&pia1, 1, have_cart && !(cart[0] == 'D' && cart[1] == 'K') && cycles > 20000
		                 ? (int)((cycles / 400) & 1) : 1);
		if (live && cycles / field_len != last_field) {
			/* a field: the picture out, the sound out, the keys in, and wait
			   for the wall clock (59.94 fields a second) */
			last_field = cycles / field_len;
			render();
			if (fwrite(frame, 1, sizeof frame, stdout) != sizeof frame) break;
			fflush(stdout);
			if (audio_out && alen && (fwrite(abuf, 2, alen, audio_out) != (size_t)alen
			                          || fflush(audio_out))) {
				pclose(audio_out);
				audio_out = NULL;
				fprintf(stderr, "cocomini: the sound player stopped; going on without sound\n");
			}
			alen = 0;
			if (!live_input()) break;
			next_us += 1e6 / 59.94;
			double t = now_us();
			if (unpaced) next_us = t;
			else if (next_us > t) usleep((useconds_t)(next_us - t));
			else if (t - next_us > 200000) next_us = t;     /* fell behind: start again */
		}
	}
	if (audio_out) pclose(audio_out);
	if (yfile && coco3 && !xram) {         /* -3: the 512K as it is */
		FILE *yf = fopen(yfile, "wb");
		if (yf) { fwrite(gram, 1, 0x80000, yf); fclose(yf); }
	} else if (yfile && xram) {
		FILE *yf = fopen(yfile, "wb");
		if (yf) { fwrite(xram, 1, XMASK + 1, yf); fclose(yf); }
	}
	for (int d = 0; d < ndw; d++) if (dw_dirty[d]) {
		FILE *df = fopen(dw_path[d], "wb");
		if (df) { fwrite(dw[d], 1, DSK_SIZE, df); fclose(df); }
	}
	if (ofile) {
		render();
		FILE *of = fopen(ofile, "wb");
		if (of) { fprintf(of, "P6\n%d %d\n255\n", FW, FH); fwrite(frame, 1, sizeof frame, of); fclose(of); }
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
