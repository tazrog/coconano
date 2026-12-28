/* machine.c -- the CoCo 2 inside the CoCo Nano.
 *
 * Built on ../../tools/cocomini/cocomini.c, with what the Nano adds and changes:
 *
 *   6809      XRoar's mc6809 (GPL v3+), one call a bus cycle
 *   SAM       V and F (the picture), TY (all RAM), P1 (only with M = 10, as
 *             the Nano gates it), R0 and R1 (R0 doubles all but RAM cycles),
 *             the speed poke setting, and the boot turbo
 *   PIAs      as pia6821.v: the keyboard matrix and joystick comparator on
 *             PIA0, the DAC, cassette, VDG mode and printer on PIA1
 *   VDG       the Nano's raster: 720 wide, the 256 x 192 picture at 2x,
 *             each line in the mode it had, the T1, artifact colour, and the
 *             graphics modes' blend
 *   sound     the DAC through the source switch, the single-bit line, the
 *             bus holding its voltage, a DC blocker, 48 kHz
 *   WD1793    four drives, 35 or 40 tracks, JVC headers, each sector written
 *             back to its file at once; DSKINI keeps the sectors, as the
 *             Nano does
 *   tape      .CAS and .WAV; the tape stays where it stopped; leader until
 *             the CoCo is listening; CSAVE onto CSAVE, BLANKn and TAPEnn
 *   printer   as printer_rx.v: writes to $FF20 counted after a BUSY poll,
 *             each job filed as /PRINTS/PRINTnn.TXT; with FujiNet on, none
 *             (the FujiNet edition): PA1 and PB0 are its serial line (fujinet.c)
 *   memory    64K, and the Nano's 8 MB extended memory at $FF50-$FF53
 *
 * Time is counted in half cycles, so a cycle at double speed is one of them
 * and the picture keeps its timing, as the Nano's does: a line is 57 cycles
 * at the normal rate, 114 at double.
 */
#include "top-config.h"
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <ctype.h>
#include <sys/stat.h>
#include "delegate.h"
#include "part.h"
#include "mc6809/mc6809.h"
#include "emu.h"

extern const struct partdb_entry mc6809_part;
static struct MC6809 *cpu;

#define CPU_HZ 896900                     /* the Nano's E: 27 MHz / 30, stretched to 57 a line */
#define CYC_PER_LINE 57

uint32_t fb[FB_W * FB_H];
int      fb_h = 480;
unsigned settings = SET_DEFAULT;

uint8_t ram[65536];
uint8_t basic_rom[16384];
int     basic_lo, basic_hi;
uint8_t cart_rom[32768];
int     machine = M_COCO2;
static uint8_t big[512 * 1024];            /* the CoCo 3's 512K (coco3.inc) */
static uint32_t c3_decode(uint16_t a, int *ras, int *sel);
int     cart_size;
uint8_t keys[8];
int     joy[4] = {32, 32, 32, 32}, fire_btn;
int     volume = 10, muted;
int     cpu_held;
unsigned long long cycles;
static unsigned long long hcyc;            /* half cycles */
static unsigned long long reset_at;        /* the cycle of the last reset */

/* ---- the SAM -------------------------------------------------------------- */
static unsigned sam;                       /* the 16 control bits, $FFC0 + 2n */
#define SAM_V   (sam & 7)
#define SAM_F   ((sam >> 3) & 0x7f)
#define SAM_P1  ((sam >> 10) & 1)
#define SAM_R0  ((sam >> 11) & 1)
#define SAM_R1  ((sam >> 12) & 1)
#define SAM_M   ((sam >> 13) & 3)
#define SAM_TY  ((sam >> 15) & 1)
static int boot_turbo, boot_inside;        /* R1 until Color BASIC's start-up is over */

/* ---- MC6821 ---------------------------------------------------------------- */
struct pia {
	uint8_t ddr[2], out[2], cr[2];
	int     irq1[2];
	int     c1_level[2];
};
static struct pia pia0, pia1;
static int line_cyc, line;                 /* the picture's line, and where in it */
static int lines_per_field(void) { return (settings & SET_PAL) ? 312 : 262; }

static int motor(void) { return (pia1.cr[0] & 0x38) == 0x38; }
static int ca2_hi(struct pia *p, int port) { return (p->cr[port] & 0x38) == 0x38; }

/* ---- the extended memory ---------------------------------------------------- */
static uint8_t *xram;
static uint32_t xaddr;
#define XMASK 0x7fffff                     /* 8 MB, as the CoCo 2 core has */

/* ===========================================================================
 * The tape
 * ===========================================================================
 * The card holds a tape in 256-byte windows.  A recording starts at the
 * beginning of one; the end of its last window is filled with leader.  F8
 * winds on to the window after the last recording, leaving one blank window
 * between, where two blank windows in a row mark the end. */
static struct {
	char     path[1024];
	uint8_t *data;
	long     len, cap;
	int      wav, wav_bits, wav_ch, wav_rate;
	long     wav_off, wav_n;
	long     bit;                          /* CAS: the bit under the head */
	double   wpos;                         /* WAV: the sample under the head */
	long     rec_end;                      /* where the recordings stop */
	int      recordable, dirty;
} tp;
static unsigned long long bit_start;       /* the cycle the bit under the head began */
static int tape_level;
static long lead_bits;                     /* leader still to play: -1 until listening */
static unsigned lead_phase;                /* leader is $55: the bits alternate */
static int listen_reads;                   /* $FF20 reads with no write between */
static unsigned long long wav_last;
void (*tape_renamed_hook)(void);

static int window_blank(long w) {
	long a = w * 256;
	if (a >= tp.len) return 1;
	for (long i = a; i < a + 256 && i < tp.len; i++) if (tp.data[i]) return 0;
	return 1;
}
static void tape_find_end(void) {
	long w = 0, nw = (tp.len + 255) / 256;
	while (w < nw && !(window_blank(w) && window_blank(w + 1))) w++;
	tp.rec_end = w * 256;
}

int tape_recordable(const char *name) {
	const char *b = strrchr(name, '/'); b = b ? b + 1 : name;
	char u[16]; int n = 0;
	for (; b[n] && n < 15; n++) u[n] = toupper((unsigned char)b[n]);
	u[n] = 0;
	if (!strcmp(u, "CSAVE.CAS")) return 1;
	if (!strncmp(u, "BLANK", 5) && isdigit((unsigned char)u[5]) && !strcmp(u + 6, ".CAS")) return 1;
	if (!strncmp(u, "TAPE", 4) && isdigit((unsigned char)u[4]) && isdigit((unsigned char)u[5])
	    && !strcmp(u + 6, ".CAS")) return 1;
	return 0;
}

static uint32_t le32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
static unsigned le16(const uint8_t *p) { return p[0] | p[1] << 8; }

int tape_mount(const char *path) {
	tape_unmount();
	FILE *f = fopen(path, "rb");
	if (!f) return 0;
	fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
	tp.cap = n < 4096 ? 4096 : n;
	tp.data = calloc(tp.cap, 1);
	tp.len = (long)fread(tp.data, 1, n, f);
	fclose(f);
	snprintf(tp.path, sizeof tp.path, "%s", path);
	tp.wav = tp.len > 44 && !memcmp(tp.data, "RIFF", 4) && !memcmp(tp.data + 8, "WAVE", 4);
	if (tp.wav) {                          /* find "fmt " and "data" */
		long p = 12;
		tp.wav_bits = 8; tp.wav_ch = 1; tp.wav_rate = 22050;
		while (p + 8 <= tp.len) {
			uint32_t sz = le32(tp.data + p + 4);
			if (!memcmp(tp.data + p, "fmt ", 4) && p + 24 <= tp.len) {
				tp.wav_ch = le16(tp.data + p + 10);
				tp.wav_rate = le32(tp.data + p + 12);
				tp.wav_bits = le16(tp.data + p + 22);
			} else if (!memcmp(tp.data + p, "data", 4)) {
				tp.wav_off = p + 8;
				long bytes = (long)sz; if (tp.wav_off + bytes > tp.len) bytes = tp.len - tp.wav_off;
				tp.wav_n = bytes / ((tp.wav_bits / 8) * (tp.wav_ch ? tp.wav_ch : 1));
				break;
			}
			p += 8 + sz + (sz & 1);
		}
		if (!tp.wav_off || !tp.wav_rate) tp.wav_n = 0;
	}
	tp.recordable = !tp.wav && tape_recordable(path);
	tp.bit = 0; tp.wpos = 0;
	tape_find_end();
	return 1;
}

void tape_flush(void) {
	if (!tp.data || !tp.dirty) return;
	FILE *f = fopen(tp.path, "r+b");
	if (!f) f = fopen(tp.path, "wb");
	if (f) { fwrite(tp.data, 1, tp.len, f); fclose(f); }
	tp.dirty = 0;
}

void tape_unmount(void) {
	tape_flush();
	free(tp.data);
	memset(&tp, 0, sizeof tp);
}
void tape_rewind(void) { tp.bit = 0; tp.wpos = 0; }
void tape_wind_end(void) {
	if (!tp.data || !tp.recordable) return;    /* a game's tape: nothing */
	if (tp.rec_end == 0) { tp.bit = 0; return; }
	long p = tp.rec_end + 256;
	if (p > tp.len) p = tp.len;
	tp.bit = p * 8;
}
int tape_where(void) {
	if (!tp.data) return 0;
	if (tp.wav) {
		if (tp.wpos <= 0) return 1;
		return tp.wpos >= tp.wav_n ? 3 : 2;
	}
	long b = tp.bit / 8;
	if (tp.bit == 0) return 1;
	long end = tp.recordable ? tp.rec_end : (tp.len > 0 ? (tp.len - 1) / 256 * 256 : 0);
	return b >= end ? 3 : 2;
}
const char *tape_path(void) { return tp.data ? tp.path : NULL; }
void tape_set_path(const char *p) { snprintf(tp.path, sizeof tp.path, "%s", p); tp.recordable = tape_recordable(p); }

static void tape_tick(void) {
	if (!tp.data || !motor()) return;
	if (tp.wav) {
		unsigned long long now = cycles;
		if (lead_bits != 0) {                  /* leader until listening: the head waits */
			wav_last = now;
			tape_level = ((now / 373) & 1);
			return;
		}
		tp.wpos += (double)(now - wav_last) * tp.wav_rate / CPU_HZ;
		wav_last = now;
		long i = (long)tp.wpos;
		if (i >= tp.wav_n) { tape_level = 0; return; }
		const uint8_t *s = tp.data + tp.wav_off + (long)i * (tp.wav_bits / 8) * tp.wav_ch;
		int v = tp.wav_bits == 16 ? (int16_t)le16(s) : (int)s[0] - 128;
		tape_level = v >= 0;
		return;
	}
	for (;;) {
		int lead = lead_bits != 0 || tp.bit >= tp.len * 8;
		int b = lead ? !(lead_phase & 1) : (tp.data[tp.bit >> 3] >> (tp.bit & 7)) & 1;
		unsigned long long per = b ? 373 : 746;
		unsigned long long t = cycles - bit_start;
		if (t < per) { tape_level = t < per / 2; return; }
		bit_start += per;
		if (lead) lead_phase++;
		if (lead_bits > 0) lead_bits--;
		else if (lead_bits == 0 && tp.bit < tp.len * 8) tp.bit++;
	}
}

/* Recording: the bits the CoCo writes to the DAC while the motor runs, found
   by their period, framed on the $3C sync byte that starts every block. */
static unsigned long long rec_last;
static int rec_prev, rec_synced, rec_nbits, rec_active, rec_started;
static unsigned rec_shift;
static long rec_pos;
static void rec_put(uint8_t b) {
	if (rec_pos >= tp.cap) {
		long nc = tp.cap * 2; if (nc < rec_pos + 4096) nc = rec_pos + 4096;
		tp.data = realloc(tp.data, nc); memset(tp.data + tp.cap, 0, nc - tp.cap); tp.cap = nc;
	}
	tp.data[rec_pos++] = b;
	if (rec_pos > tp.len) tp.len = rec_pos;
	tp.dirty = 1;
}
static void rec_dac(uint8_t v) {
	if (!tp.recordable) return;
	int hi = v >= 0x80;
	if (hi && !rec_prev) {
		unsigned long long per = cycles - rec_last;
		rec_last = cycles;
		if (per > 2000) { rec_synced = 0; rec_shift = 0; rec_nbits = 0; rec_prev = hi; return; }
		int b = per < 560;
		rec_shift = (rec_shift >> 1) | (b << 7);
		if (!rec_synced) {
			if ((rec_shift & 0xff) == 0x3c) {
				if (!rec_started) {            /* where the recording goes */
					long here = tp.bit / 8;
					rec_pos = rec_active ? rec_pos : (here + 255) / 256 * 256;
					for (int i = 0; i < 96; i++) rec_put(0x55);
					rec_started = 1;
				} else rec_put(0x55);          /* after a pause between blocks */
				rec_put(0x3c);
				rec_synced = 1; rec_nbits = 0; rec_active = 1;
			}
		} else if (++rec_nbits == 8) {
			rec_put(rec_shift & 0xff);
			rec_nbits = 0;
		}
	}
	rec_prev = hi;
}
static void rec_motor_off(void) {
	if (!rec_started) return;
	while (rec_pos % 256) rec_put(0x55);  /* the last window ends in leader */
	tp.bit = rec_pos * 8;
	rec_started = 0; rec_synced = 0;
	tape_find_end();
	tape_flush();
	if (tape_renamed_hook) tape_renamed_hook();   /* BLANKn becomes TAPEnn */
}

/* ===========================================================================
 * The printer
 * =========================================================================== */
static unsigned long long poll_at;         /* the last BUSY poll */
static int pr_line = 1, pr_n;
static unsigned pr_sh;
static FILE *pr_file;
static unsigned long long pr_last;
static int pr_cr;
static void printer_byte(uint8_t c) {
	if (!pr_file) {
		char dir[1024];
		if (!card_prints_dir(dir, sizeof dir)) return;   /* no /PRINTS: no printer */
		for (int n = 1; n < 100; n++) {
			char fn[1100]; struct stat st;
			snprintf(fn, sizeof fn, "%s/PRINT%02d.TXT", dir, n);
			if (stat(fn, &st) == 0) continue;
			pr_file = fopen(fn, "wb");
			break;
		}
		if (!pr_file) return;
		pr_cr = 0;
	}
	if (c == '\n' && pr_cr) { pr_cr = 0; pr_last = cycles; return; }  /* we already sent it */
	fputc(c, pr_file);
	if (c == '\r') { fputc('\n', pr_file); pr_cr = 1; } else pr_cr = 0;
	pr_last = cycles;
}
void printer_flush(void) { if (pr_file) { fclose(pr_file); pr_file = NULL; } }
static void printer_write(int pa1) {
	if (pr_n == 0) {
		if (pr_line && !pa1 && cycles - poll_at < 17400) pr_n = 1;
	} else if (pr_n == 9) {
		pr_n = 0;
		if (pa1) printer_byte(pr_sh & 0xff);
	} else { pr_sh = (pr_sh >> 1) | (pa1 << 7); pr_n++; }
	pr_line = pa1;
}

/* ===========================================================================
 * The PIAs
 * =========================================================================== */
static void audio_level(void);

static uint8_t pia0_porta_in(void) {
	uint8_t cols = pia0.out[1] | ~pia0.ddr[1];
	uint8_t rows = 0x7f;
	for (int c = 0; c < 8; c++)
		if (!(cols & (1 << c))) rows &= ~keys[c];
	rows &= ~fire_btn;
	int sel = ca2_hi(&pia0, 0) | (ca2_hi(&pia0, 1) << 1);
	int dac = (pia1.out[0] >> 2) & 63;
	return rows | (joy[sel] >= dac ? 0x80 : 0);
}

static uint8_t pia_read(struct pia *p, int reg) {
	int port = reg >> 1;
	if (reg & 1) return p->cr[port] | (p->irq1[port] ? 0x80 : 0);
	if (!(p->cr[port] & 4)) return p->ddr[port];
	p->irq1[port] = 0;
	if (p == &pia0 && port == 0) {
		if (boot_turbo) boot_turbo = 0;       /* the keyboard: BASIC is up */
		return (pia0_porta_in() & ~p->ddr[0]) | (p->out[0] & p->ddr[0]);
	}
	if (p == &pia1 && port == 0) {
		if (motor() && lead_bits < 0 && ++listen_reads >= 32) {   /* the CoCo is listening */
			lead_bits = tp.wav ? 0 : 128 * 8;
			wav_last = cycles;
		}
		tape_tick();
		return (p->out[0] & p->ddr[0]) | (0xfe & ~p->ddr[0]) | (tape_level & ~p->ddr[0] & 1);
	}
	if (p == &pia1 && port == 1) {
		poll_at = cycles;
		if (fuji_on)                           /* PB0: FujiNet's serial out, 1 mark */
			return (p->out[1] & p->ddr[1]) | ((0x04 | fuji_rx(hcyc)) & ~p->ddr[1]);
		return (p->out[1] & p->ddr[1]) | (0x04 & ~p->ddr[1]);   /* PB2: 64K; PB0: never BUSY */
	}
	return (p->out[port] & p->ddr[port]) | (0xff & ~p->ddr[port]);
}

static void pia_write(struct pia *p, int reg, uint8_t v) {
	int port = reg >> 1;
	if (reg & 1) {
		int was = motor();
		p->cr[port] = v & 0x3f;
		audio_level();
		if (p == &pia1 && port == 0 && was != motor()) {
			if (was) { tape_tick(); rec_motor_off(); rec_active = 0; }
			else { bit_start = cycles; wav_last = cycles; lead_bits = -1; listen_reads = 0; rec_active = 0; }
		}
		return;
	}
	if (p->cr[port] & 4) {
		p->out[port] = v;
		if (p == &pia1 && port == 0) {
			listen_reads = 0;
			if (motor()) rec_dac(v);
			if (fuji_on) fuji_tx(((v | ~p->ddr[0]) >> 1) & 1, hcyc);   /* as fuji_tx in the RTL */
			else printer_write((v >> 1) & 1);
		}
	} else {
		p->ddr[port] = v;
		if (fuji_on && p == &pia1 && port == 0) fuji_tx(((p->out[0] | ~v) >> 1) & 1, hcyc);
	}
	audio_level();
}

static void pia_c1(struct pia *p, int port, int level) {
	int rising = (p->cr[port] & 2) != 0;
	if (level != p->c1_level[port] && level == rising) p->irq1[port] = 1;
	p->c1_level[port] = level;
}
static int pia_irq(struct pia *p) {
	return (p->irq1[0] && (p->cr[0] & 1)) || (p->irq1[1] && (p->cr[1] & 1));
}

/* ===========================================================================
 * The WD1793
 * =========================================================================== */
struct drive drives[4];
static uint8_t dskreg, fd_track, fd_sector, fd_data;
static int fd_type2, fd_busy, fd_drq, fd_intrq, fd_reading, fd_writing, fd_fmt, fd_idx;
static int fd_rnf, fd_intrq_at, fd_nmi_cnt;
static uint8_t fd_buf[256];
static long fd_off;

int disk_mount(int d, const char *path) {
	disk_eject(d);
	FILE *f = fopen(path, "rb");
	if (!f) return 0;
	fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
	if (n <= 0 || n > 262144 + 255) { fclose(f); return 0; }
	struct drive *dr = &drives[d];
	dr->data = malloc(n);
	dr->size = (long)fread(dr->data, 1, n, f);
	fclose(f);
	dr->hdr = dr->size % 256;
	dr->tracks = (int)((dr->size - dr->hdr) / (18 * 256));
	snprintf(dr->path, sizeof dr->path, "%s", path);
	return 1;
}
void disk_eject(int d) { free(drives[d].data); memset(&drives[d], 0, sizeof drives[d]); }

static int fd_drive(void) { return (dskreg & 1) ? 0 : (dskreg & 2) ? 1 : (dskreg & 4) ? 2 : 3; }
static uint8_t *fd_sec(void) {
	struct drive *dr = &drives[fd_drive()];
	if (!dr->data || fd_track >= dr->tracks || fd_sector < 1 || fd_sector > 18) return NULL;
	fd_off = dr->hdr + (fd_track * 18 + fd_sector - 1) * 256L;
	return dr->data + fd_off;
}
static void fd_end(int delay) { fd_drq = 0; fd_intrq = 0; fd_intrq_at = delay; }
static void fd_command(uint8_t v) {
	int c = v >> 4;
	fd_rnf = 0; fd_intrq = 0; fd_intrq_at = 0;
	if (c == 0xD) {
		fd_busy = fd_drq = fd_reading = fd_writing = fd_fmt = 0;
		if (v & 0x0F) fd_intrq = 1;
		return;
	}
	if (c < 8) {
		fd_type2 = 0; fd_busy = 0;
		if (c == 0) fd_track = 0;
		else if (c == 1) fd_track = fd_data;
		else if (c >= 4 && c < 6 && fd_track < 79) fd_track++;
		else if (c >= 6 && fd_track) fd_track--;
		fd_intrq = 1;
		return;
	}
	fd_type2 = 1; fd_idx = 0;
	if (c == 8 || c == 9) {
		uint8_t *s = fd_sec();
		if (!s) { fd_rnf = 1; fd_busy = 0; fd_end(40); return; }
		memcpy(fd_buf, s, 256); fd_reading = 1; fd_busy = 1; fd_drq = 1;
	} else if (c == 0xA || c == 0xB) {
		if (!fd_sec()) { fd_rnf = 1; fd_busy = 0; fd_end(40); return; }
		fd_writing = 1; fd_busy = 1; fd_drq = 1;
	} else if (c == 0xF) {                     /* write track: taken and discarded */
		if (!drives[fd_drive()].data) { fd_rnf = 1; fd_end(40); return; }
		fd_fmt = 1; fd_busy = 1; fd_drq = 1;
	} else { fd_busy = 0; fd_end(40); }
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
			struct drive *dr = &drives[fd_drive()];
			if (s) {
				memcpy(s, fd_buf, 256);
				FILE *f = fopen(dr->path, "r+b");   /* back to the card at once */
				if (f) { fseek(f, fd_off, SEEK_SET); fwrite(fd_buf, 1, 256, f); fclose(f); }
			}
			fd_writing = 0; fd_busy = 0; fd_end(1);
		}
	} else if (fd_fmt && fd_drq && ++fd_idx >= 256) { fd_fmt = 0; fd_busy = 0; fd_end(1); }
}
static uint8_t fd_status_read(void) {
	int have = drives[fd_drive()].data != NULL;
	uint8_t s;
	if (fd_type2) s = (have ? 0 : 0x80) | (fd_rnf ? 0x10 : 0) | (fd_drq ? 2 : 0) | (fd_busy ? 1 : 0);
	else s = (have ? 0 : 0x80) | 0x20 | (fd_track == 0 ? 4 : 0) | (fd_busy ? 1 : 0)
	         | (((cycles / 896) % 200) < 4 ? 2 : 0);   /* the index hole, 300 RPM */
	fd_intrq = 0;
	return s;
}

/* ===========================================================================
 * The memory map
 * =========================================================================== */
static int is_ram(uint16_t a) { return a < 0xff00 && (SAM_TY || a < 0x8000); }
static uint16_t ram_addr(uint16_t a) {
	if (!SAM_TY && SAM_P1 && SAM_M == 2 && a < 0x8000) return a | 0x8000;
	return a;
}

static uint8_t c3_rd(uint16_t a);
static void c3_wr(uint16_t a, uint8_t v);
static uint8_t rd(uint16_t a) {
	if (machine == M_COCO3) return c3_rd(a);
	if (a >= 0xff00) {
		if (a < 0xff20) return pia_read(&pia0, a & 3);
		if (a < 0xff40) return pia_read(&pia1, a & 3);
		if (nl_on && (a == 0xff41 || a == 0xff42)) return nl_read(a, hcyc);   /* NanoLink */
		if (a >= 0xff48 && a <= 0xff4b) {
			if (a == 0xff48) return fd_status_read();
			if (a == 0xff49) return fd_track;
			if (a == 0xff4a) return fd_sector;
			return fd_read_data();
		}
		if (a >= 0xff50 && a <= 0xff53) {
			if (a == 0xff53) { uint8_t v = xram[xaddr]; xaddr = (xaddr + 1) & XMASK; return v; }
			return xaddr >> (8 * (0xff52 - a));
		}
		if (a >= 0xffe0) return basic_rom[0x3fe0 + (a & 0x1f)];   /* the vectors: always the ROM */
		return 0xff;
	}
	if (!SAM_TY && a >= 0x8000) {
		if (a < 0xc000) return basic_rom[a - 0x8000];
		if (!cart_size) return 0xff;
		return cart_rom[(a - 0xc000) % cart_size];
	}
	return ram[ram_addr(a)];
}

static void wr(uint16_t a, uint8_t v) {
	if (machine == M_COCO3) { c3_wr(a, v); return; }
	if (a >= 0xff00) {
		if (a < 0xff20) pia_write(&pia0, a & 3, v);
		else if (a < 0xff40) pia_write(&pia1, a & 3, v);
		else if (a == 0xff40) dskreg = v;
		else if (a == 0xff42 && nl_on) nl_write(v, hcyc);
		else if (a == 0xff48) fd_command(v);
		else if (a == 0xff49) fd_track = v;
		else if (a == 0xff4a) fd_sector = v;
		else if (a == 0xff4b) fd_write_data(v);
		else if (a >= 0xff50 && a <= 0xff53) {
			if (a == 0xff53) { xram[xaddr] = v; xaddr = (xaddr + 1) & XMASK; }
			else { int sh = 8 * (0xff52 - a); xaddr = ((xaddr & ~(0xffu << sh)) | ((uint32_t)v << sh)) & XMASK; }
		} else if (a >= 0xffc0 && a < 0xffe0) {
			int bit = (a - 0xffc0) >> 1;
			if (a & 1) sam |= 1u << bit; else sam &= ~(1u << bit);
		}
		return;
	}
	if (is_ram(a)) ram[ram_addr(a)] = v;
}

/* ===========================================================================
 * Time, and the sound
 * =========================================================================== */
static uint8_t lmode[313];                 /* $FF22 for each picture line */
static int lmode_taken, field_done;

/* The analogue bus, in volts: XRoar's measured levels (src/sound.c). */
static double bus_v = 0.2, out_v;
static int64_t aacc; static long acnt; static unsigned long long aphase;
static double dc_x, dc_y, lp_y;
static int16_t abuf[8192]; static int alen;
static const int VOL[11] = {0, 3, 4, 6, 8, 11, 16, 23, 32, 45, 64};

static void audio_level(void) {
	int en = (pia1.cr[1] & 0x38) == 0x38;
	int sel = ca2_hi(&pia0, 0) | (ca2_hi(&pia0, 1) << 1);
	double d = ((pia1.out[0] >> 2) & 63) / 63.0;
	int sb_out = (pia1.ddr[1] & 2) != 0, sb = (pia1.out[1] & 2) != 0;
	if (en) {
		if (sel == 0) bus_v = !sb_out ? 0.20 + d * 4.50 : sb ? 1.30 + d * 3.40 : 0.18 + d * 2.84;
		else if (sel == 1) bus_v = tape_level ? 2.9 : 2.0;     /* the cassette */
		else if (sel == 2) bus_v = 2.45;       /* the cartridge's input, idling mid-scale */
		/* 3: nothing selected, the bus holds */
	} else if (sb_out) bus_v = sb ? 3.90 : 0.20;   /* only the single-bit line */
	out_v = bus_v;
}

static void c3_half_cycles(int n);
static void c3_line_end(int L);
static int c3_fs(int L);
static uint8_t g_irqp, g_firqp, g_ctrl[16];
/* The board's SAM counts the CPU's cycles in each scan line, at either
   speed, in six bits (sam.v's line_cyc).  At normal speed, once 57 are
   spent, E waits for the next HS: that locks E to the line.  At double speed
   there is no wait, so the count runs past 57.  The first normal-speed cycle
   that finds it at 57 then waits for the rest of the line: after leaving
   double speed part way along a line, the CPU can stop for most of a line.
   At steady normal speed a line is exactly 57 cycles and this never waits. */
static int line_ecyc;
/* And the board's field is not a whole number of lines.  HS falls at every
   other HDMI line (mc6847.v), and an HDMI field has an odd number of them,
   525 (625 on PAL), so the field ends with HALF a line: HS comes 28.5 E
   cycles after the one before, once a field.  A CoCo 2 core only; a real
   CoCo 2's field is 262 whole lines. */
static int line_len = 2 * CYC_PER_LINE;         /* this line, in half cycles */
static void tick(uint16_t a, int fetch) {
	(void)fetch;
	int fast = machine == M_COCO3 ? (SAM_R1 || SAM_R0) : (SAM_R1 || (SAM_R0 && !is_ram(a)));
	if (!motor() && boot_turbo) fast = 1;        /* (SPEED POKE went on 2026-11-30) */
	int step = fast ? 1 : 2;
	if (machine != M_COCO3 && !fast && (line_ecyc & 63) == CYC_PER_LINE && line_cyc < line_len)
		step += line_len - line_cyc;           /* the wait for HS, then this cycle */
	hcyc += step;
	if (machine == M_COCO3) c3_half_cycles(step);
	cycles = hcyc >> 1;
	aacc += (int64_t)(out_v * 1000) * step; acnt += step;
	aphase += (unsigned long long)AUDIO_RATE * step;
	if (aphase >= 2ULL * CPU_HZ) {
		aphase -= 2ULL * CPU_HZ;
		double x = (double)aacc / acnt / 1000.0 / 4.7 * 26000.0;
		aacc = 0; acnt = 0;
		double y = x - dc_x + 0.99952 * dc_y;   /* the coupling capacitor: ~3.7 Hz */
		dc_x = x; dc_y = y;
		lp_y += (y - lp_y) * 0.75;              /* and the treble rolled off a little */
		int vol = muted || (settings & SET_HDMI_MUTE) ? 0 : VOL[volume];
		long s = (long)(lp_y * vol / 64);
		if (alen < (int)(sizeof abuf / sizeof *abuf))
			abuf[alen++] = s > 32767 ? 32767 : s < -32768 ? -32768 : (int16_t)s;
	}
	line_cyc += step;
	line_ecyc++;                               /* one E cycle, at either speed */
	if (!lmode_taken && line_cyc >= CYC_PER_LINE) { lmode[line] = pia1.out[1]; lmode_taken = 1; }
	if (line_cyc >= line_len) {
		lmode_taken = 0;
		line_cyc -= line_len;
		line_ecyc = 0;
		pia_c1(&pia0, 0, 0);                   /* HS */
		pia_c1(&pia0, 0, 1);
		fuji_line(hcyc);                       /* a reply due: time kept, socket read */
		if (machine == M_COCO3) c3_line_end(line);
		if (++line >= lines_per_field() + (machine != M_COCO3)) { line = 0; field_done = 1; cpu->running = 0; }
		line_len = machine != M_COCO3 && line == lines_per_field() ? CYC_PER_LINE : 2 * CYC_PER_LINE;
		if (machine == M_COCO3) pia_c1(&pia0, 1, !c3_fs(line));
		else pia_c1(&pia0, 1, line < 192);     /* FS falls after the picture */
	}
	cpu->irq = pia_irq(&pia0) || (machine == M_COCO3 && (g_ctrl[0] & 0x20) && g_irqp);
	cpu->firq = pia_irq(&pia1) || (machine == M_COCO3 && (g_ctrl[0] & 0x10) && g_firqp);
	if (fd_intrq_at && --fd_intrq_at == 0) {
		fd_intrq = 1;
		if ((dskreg & 0x80) && fd_type2) fd_nmi_cnt = 12;   /* NMI: halt enable and INTRQ */
	}
	cpu->nmi = fd_nmi_cnt > 0;
	if (fd_nmi_cnt) fd_nmi_cnt--;
	cpu->halt = (dskreg & 0x80) && fd_type2 && !fd_drq && !fd_intrq && fd_intrq_at;
	if (boot_turbo && cycles - reset_at > 3 * CPU_HZ) boot_turbo = 0;
	if (pr_file && cycles - pr_last > 5 * CPU_HZ / 2) printer_flush();
	if ((cycles & 255) == 0) cpu->running = 0;     /* back to the field loop now and then */
}

static void mem_cycle(void *sptr, bool rnw, uint16_t a) {
	(void)sptr;
	if (rnw) cpu->D = rd(a); else wr(a, cpu->D);
	tick(a, 0);
}

/* The boot turbo ends at the first instruction outside Color BASIC, once
   one inside it has run ($FF00 up never counts: that is the reset vector). */
static void ihook(void *sptr, uint32_t pc) {
	(void)sptr;
	if (!boot_turbo) return;
	if (pc >= 0xa000 && pc < 0xc000) boot_inside = 1;
	else if (boot_inside && pc < 0xff00) boot_turbo = 0;
}

int m_audio_take(int16_t *out, int max) {
	int n = alen < max ? alen : max;
	memcpy(out, abuf, n * sizeof *out);
	memmove(abuf, abuf + n, (alen - n) * sizeof *abuf);
	alen -= n;
	return n;
}

/* ===========================================================================
 * The picture
 * =========================================================================== */
static uint8_t cgrom[2048];
#include "charrom.inc"                     /* CHARROM[2048], made by build.sh */
#define RGB(r, g, b) ((uint32_t)(r) << 16 | (g) << 8 | (b))
static const uint32_t PAL8[8] = {RGB(0x07,0xFF,0x00), RGB(0xFF,0xFF,0x00), RGB(0x3B,0x08,0xFF),
	RGB(0xCC,0x00,0x3B), RGB(0xFF,0xFF,0xFF), RGB(0x07,0xE3,0x99), RGB(0xFF,0x1C,0xFF), RGB(0xFF,0x81,0x00)};
#define C_BLACK  RGB(0x00,0x00,0x00)
#define C_GREEN  RGB(0x07,0xFF,0x00)
#define C_BUFF   RGB(0xFF,0xFF,0xFF)
#define C_ORANGE RGB(0xFF,0x81,0x00)
static int clamp8(int v) { return v < 0 ? 0 : v > 255 ? 255 : v; }
static uint32_t avg(uint32_t a, uint32_t b) {
	return ((((a >> 16) & 255) + ((b >> 16) & 255)) / 2) << 16 | ((((a >> 8) & 255) + ((b >> 8) & 255)) / 2) << 8
	       | (((a & 255) + (b & 255)) / 2);
}

static void render(void) {
	static const int even_l[4] = {12, 3, 2, 1}, odd_l[4] = {3, 2, 1, 1};
	int t1 = (settings & SET_T1) != 0;
	int art = SET_ARTIFACT(settings);
	int v = SAM_V, base = SAM_F << 9;
	fb_h = (settings & SET_PAL) ? 576 : 480;
	int x0 = (FB_W - 512) / 2, y0 = (fb_h - 384) / 2;
	/* the border, from the mode at the top of the picture */
	uint8_t f0 = lmode[0];
	int ag0 = f0 >> 7, css0 = (f0 >> 3) & 1, gm0 = (f0 >> 4) & 7;
	uint32_t bord = ag0 ? (css0 ? C_BUFF : C_GREEN)
	              : (t1 && (gm0 & 4) && !(gm0 & 2)) ? (css0 ? C_ORANGE : C_GREEN) : C_BLACK;
	for (int i = 0; i < FB_W * fb_h; i++) fb[i] = bord;
	uint32_t pix[256];
	for (int y = 0; y < 192; y++) {
		uint8_t ff22 = lmode[y];
		int ag = ff22 >> 7, gm = (ff22 >> 4) & 7, css = (ff22 >> 3) & 1;
		int bpr = (!ag || gm == 2 || gm == 4 || gm == 6 || gm == 7) ? 32 : 16;
		int row_base = (v & 1) ? (y / odd_l[v >> 1]) * bpr : (y / even_l[v >> 1]) * 32;
		int cl = y % 12;
		const uint8_t *src = ram + ((base + row_base) & 0xffff);
		int bits[256];
		for (int x = 0; x < 256; x++) {
			uint32_t c = C_BLACK;
			if (!ag) {
				uint8_t b = src[x >> 3];
				if (b & 0x80) {                /* semigraphics 4 */
					int q = ((cl >= 6) << 1) | ((x & 7) >= 4);
					c = (b & (8 >> q)) ? PAL8[(b >> 4) & 7] : C_BLACK;
				} else {
					int lc = t1 && (gm & 1);   /* the T1's lower case, on */
					int low = lc && !(b & 0x60);
					int inv = (lc ? ((b & 0x40) || !(b & 0x20)) : (b & 0x40) != 0) ^ (t1 && (gm & 2));
					int g = low ? 64 + (b & 0x1f) : (b & 0x3f);
					int on = ((cgrom[g * 16 + cl] >> (7 - (x & 7))) & 1) ^ inv;
					c = on ? (css ? C_ORANGE : C_GREEN) : C_BLACK;
				}
			} else {
				int two = (gm & 1) != 0;
				int dots = 256 / (bpr * (two ? 8 : 4));
				int p = x / dots, b = src[two ? p >> 3 : p >> 2];
				if (two) {
					int on = (b >> (7 - (p & 7))) & 1;
					bits[x] = on;
					c = on ? (css ? C_BUFF : C_GREEN) : C_BLACK;
				} else c = PAL8[(css << 2) | ((b >> (6 - 2 * (p & 3))) & 3)];
			}
			pix[x] = c;
		}
		if (ag && gm == 7 && css && art) {     /* artifact colour: the five-pixel window */
			static const int yt[5] = {0, 64, 128, 191, 255};
			/* past either end of the line is the border, buff in the white set: luma, a 1 */
			for (int x = 0; x < 256; x++) {
				int d2 = x >= 2 ? bits[x - 2] : 1, d1 = x >= 1 ? bits[x - 1] : 1, on = bits[x];
				int p1 = x < 255 ? bits[x + 1] : 1, p2 = x < 254 ? bits[x + 2] : 1;
				int l = yt[d1 + 2 * on + p1], t = (d2 + 2 * on + p2) - (2 * d1 + 2 * p1);
				int flip = (x & 1) ^ (art == 1);
				int aa = flip ? -t : t;
				pix[x] = RGB(clamp8(l - 32 * aa), l, clamp8(l + 32 * aa));
			}
		}
		uint32_t *r0 = fb + (y0 + 2 * y) * FB_W + x0, *r1 = r0 + FB_W;
		uint32_t prev = pix[0];
		for (int x = 0; x < 256; x++) {
			uint32_t a = pix[x], b = a;
			if (ag) { a = avg(prev, pix[x]); }   /* graphics: each pixel blended with the one before */
			r0[2 * x] = r1[2 * x] = a;
			r0[2 * x + 1] = r1[2 * x + 1] = b;
			prev = pix[x];
		}
	}
}

/* ===========================================================================
 * Start, reset, run
 * =========================================================================== */
void m_init(void) {
	memcpy(cgrom, CHARROM, sizeof cgrom);
	xram = calloc(XMASK + 1, 1);
	struct part *p = mc6809_part.funcs->allocate();
	cpu = (struct MC6809 *)p;
	mc6809_part.funcs->initialise(p, NULL);
	cpu->mem_cycle = DELEGATE_AS2(void, bool, uint16, mem_cycle, NULL);
	cpu->instruction_hook = DELEGATE_AS1(void, uint32, ihook, NULL);
	pia1.c1_level[1] = 1;
	m_reset(1);
}

static void c3_reset(void);
void m_reset(int cold) {
	if (cold) { ram[0x71] = 0; big[0x70071] = 0; }   /* (the CoCo 3's $71, with its MMU off) */
	if (machine == M_COCO3) c3_reset();
	memset(&pia0, 0, sizeof pia0); memset(&pia1, 0, sizeof pia1);
	pia1.c1_level[1] = 1;
	sam = 0; dskreg = 0;
	fd_busy = fd_drq = fd_reading = fd_writing = fd_fmt = fd_intrq = 0; fd_intrq_at = 0; fd_nmi_cnt = 0;
	boot_turbo = machine == M_COCO2; boot_inside = 0;   /* (the CoCo 2 core's boot turbo) */
	reset_at = cycles;
	audio_level();
	cpu->halt = cpu->nmi = cpu->irq = cpu->firq = 0;
	cpu->reset(cpu);
}

int m_field_hz_x100(void) {
	return (int)(100.0 * CPU_HZ / ((lines_per_field() + (machine != M_COCO3) * 0.5) * CYC_PER_LINE));
}

static int g_il0_d;
static void c3_int(uint8_t set);
void m_run_field(void) {
	field_done = 0;
	while (!field_done) {
		/* the cartridge's CART line: edges for a cartridge that autostarts,
		   none for a disk ROM ("DK"), as on the Nano */
		int autostart = cart_size && !(cart_rom[0] == 'D' && cart_rom[1] == 'K')
		                && cycles - reset_at > 20000;
		int cartline = autostart ? (int)((cycles / 400) & 1) : 1;
		pia_c1(&pia1, 1, cartline);
		if (machine == M_COCO3) {              /* and the GIME's EI0 */
			int il0 = autostart && cartline;
			if (il0 && !g_il0_d) c3_int(0x01);
			g_il0_d = il0;
		}
		if (cpu_held) {                        /* no BASIC: time passes, nothing runs */
			for (int i = 0; i < 256 && !field_done; i++) tick(0xff00, 0);
			continue;
		}
		cpu->running = 1;
		cpu->run(cpu);
	}
	fuji_field(hcyc);
	nl_field(hcyc);
	if (machine != M_COCO3) render();          /* (the CoCo 3 draws each line as it ends) */
}

/* a byte as the CPU would read it, for the tests' screen dumps */
uint8_t m_peek(uint16_t a) {
	if (machine == M_COCO3) {
		int ras, sel; uint32_t phys = c3_decode(a, &ras, &sel);
		return ras ? big[phys] : 0xff;
	}
	return ram[a];
}

#include "coco3.inc"
