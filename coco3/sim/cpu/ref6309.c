/* ref6309 -- XRoar's HD6309 core as a bus-cycle oracle, for cpu6309e.
 *
 *   ref6309 IMAGE.bin CYCLES [STIM]
 *
 * ref6809.c with XRoar's hd6309.c in place of mc6809.c, and one more kind of
 * line: at the start of each instruction (XRoar's instruction hook, which is
 * not called for an interrupt's entry)
 *
 *   I <pc> <a> <b> <e> <f> <x> <y> <u> <s> <dp> <cc> <md> <v>
 *
 * printed before that instruction's opcode fetch.
 *
 * Runs XRoar's hd6309.c (GPL v3+, by Ciaran Anscomb; built from an XRoar
 * source tree, not stored here -- see sim/cpu/README.md) over a flat 64 KB
 * RAM loaded from IMAGE.bin, from reset, for CYCLES bus cycles, and prints one
 * line per cycle:
 *
 *   <cycle> R|W <addr> <data>
 *
 * STIM, if given, holds lines "<cycle> <irq> <firq> <nmi> <halt>": the input
 * levels from that cycle on (1 = asserted).  NMI is an edge: a 0 -> 1 change
 * is one NMI.  The same file drives the Verilog testbench, so the two traces
 * can be compared line for line.
 */
#include "top-config.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "delegate.h"
#include "part.h"
#include "mc6809/mc6809.h"
#include "mc6809/hd6309.h"

extern const struct partdb_entry hd6309_part;

static uint8_t mem[65536];
static unsigned long cyc, limit;
static struct MC6809 *cpu;

struct stim { unsigned long c; int irq, firq, nmi, halt; };
static struct stim *st; static int nst, sti;
static int nmi_level;

/* lines for cycle `c`, applied before that cycle's access: XRoar samples the
 * interrupt inputs at the start of each bus cycle */
static void apply(unsigned long c) {
	while (sti < nst && st[sti].c <= c) {
		cpu->irq = st[sti].irq;
		cpu->firq = st[sti].firq;
		if (st[sti].nmi && !nmi_level) cpu->nmi = 1;   /* an edge */
		nmi_level = st[sti].nmi;
		cpu->halt = st[sti].halt;
		sti++;
	}
}

/* Counting starts at the first opcode fetch, the first read at the reset
 * vector's target, as cycle 0 -- the testbench numbers its cycles the same
 * way, so different reset sequences do not matter. */
static int started;
static void mem_cycle(void *sptr, bool rnw, uint16_t a) {
	(void)sptr;
	if (rnw) cpu->D = mem[a];
	else mem[a] = cpu->D;
	if (!started && rnw && a == ((mem[0xfffe] << 8) | mem[0xffff]) && ((struct HD6309 *)cpu)->state != hd6309_state_irq_reset_vector) {
		started = 1;
		cyc = 0;
		apply(0); apply(1);
	}
	if (!started) return;
	printf("%lu %c %04x %02x\n", cyc, rnw ? 'R' : 'W', a, cpu->D);
	cyc++;
	apply(cyc);
	if (cyc > limit) cpu->running = 0;
}

static void ihook(void *sptr, uint32_t pc) {
	(void)sptr;
	if (!started) return;
	struct HD6309 *h = (struct HD6309 *)cpu;
	printf("I %04x %02x %02x %02x %02x %04x %04x %04x %04x %02x %02x %02x %04x\n",
	       (unsigned)pc, cpu->reg_d >> 8, cpu->reg_d & 0xff, h->reg_w >> 8, h->reg_w & 0xff,
	       cpu->reg_x, cpu->reg_y, cpu->reg_u, cpu->reg_s, cpu->reg_dp, cpu->reg_cc,
	       h->reg_md, h->reg_v);
}

/* serialisation is not used here */
struct ser_handle;
void ser_write_vuint32(struct ser_handle *s, int t, uint32_t v) { (void)s; (void)t; (void)v; }
uint32_t ser_read_vuint32(struct ser_handle *s) { (void)s; return 0; }

int main(int argc, char **argv) {
	if (argc < 3) { fprintf(stderr, "usage: ref6309 IMAGE CYCLES [STIM]\n"); return 2; }
	FILE *f = fopen(argv[1], "rb");
	if (!f || fread(mem, 1, 65536, f) != 65536) { fprintf(stderr, "bad image\n"); return 2; }
	fclose(f);
	limit = strtoul(argv[2], NULL, 0);
	if (argc > 3) {
		FILE *s = fopen(argv[3], "r");
		if (!s) { perror(argv[3]); return 2; }
		st = calloc(1 << 20, sizeof *st);
		while (nst < (1 << 20) && fscanf(s, "%lu %d %d %d %d", &st[nst].c, &st[nst].irq,
		                                 &st[nst].firq, &st[nst].nmi, &st[nst].halt) == 5) nst++;
		fclose(s);
	}
	struct part *p = hd6309_part.funcs->allocate();
	cpu = (struct MC6809 *)p;
	hd6309_part.funcs->initialise(p, NULL);
	cpu->mem_cycle = DELEGATE_AS2(void, bool, uint16, mem_cycle, NULL);
	/* the registers cpu6309e has after RESET (as cpu6809e: cleared, S at $FFFD) */
	cpu->reg_d = 0; cpu->reg_x = cpu->reg_y = cpu->reg_u = 0; cpu->reg_s = 0xfffd;
	((struct HD6309 *)cpu)->reg_w = 0; ((struct HD6309 *)cpu)->reg_v = 0;
	cpu->instruction_hook = DELEGATE_AS1(void, uint32, ihook, NULL);
	cpu->running = 1;
	cpu->run(cpu);
	return 0;
}
