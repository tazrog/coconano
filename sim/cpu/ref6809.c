/* ref6809 -- XRoar's MC6809 core as a bus-cycle oracle.
 *
 *   ref6809 IMAGE.bin CYCLES [STIM]
 *
 * Runs XRoar's mc6809.c (GPL v3+, by Ciaran Anscomb; built from an XRoar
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

extern const struct partdb_entry mc6809_part;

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
	if (!started && rnw && a == ((mem[0xfffe] << 8) | mem[0xffff]) && cpu->state != mc6809_state_irq_reset_vector) {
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

int main(int argc, char **argv) {
	if (argc < 3) { fprintf(stderr, "usage: ref6809 IMAGE CYCLES [STIM]\n"); return 2; }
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
	struct part *p = mc6809_part.funcs->allocate();
	cpu = (struct MC6809 *)p;
	mc6809_part.funcs->initialise(p, NULL);
	cpu->mem_cycle = DELEGATE_AS2(void, bool, uint16, mem_cycle, NULL);
	cpu->running = 1;
	cpu->run(cpu);
	return 0;
}
