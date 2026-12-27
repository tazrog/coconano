/* card.c -- the SD card, as a folder.
 *
 * The folder is laid out as the Nano's card is:
 *
 *   /CARTS  /DISKS  /TAPES   files, and folders two levels deep
 *   /ROMS/COCO2 /ROMS/COCO3  the machine: Color BASIC, the Extended half,
 *                            the disk ROM (the CoCo 3's 32 KB ROM in COCO3)
 *                            -- read by the Nano's rules; a card's old
 *                            /ROM2 /ROM3, or ROMs loose in /ROMS, as well
 *   /CUSTOM                  ROM sets (folders) and single ROMs
 *   /PRINTS                  print jobs
 *   /COCO2.CFG               the settings word, shared with a real card
 *
 * Folder names are matched without regard to case, and the SD card
 * program's own source folder names (cart, disks, tape, roms, custom) are
 * taken as well, so a folder of sources works as a card.
 *
 * What the Nano keeps on the card by cluster -- the ROM set picked, the last
 * tape -- this keeps by name in its own state file, and leaves COCO2.CFG's
 * bytes 10-17 as they are.
 */
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <sys/stat.h>
#include "emu.h"

char card_root[1024];
char card_ok;
const char *MACHINE_NAME[NMACHINE] = {"COCO 2", "COCO 3"};
static const char *CFG_NAME[NMACHINE] = {"COCO2.CFG", "COCO3.CFG"};
static const char *CFG_MAGIC[NMACHINE] = {"CC2CFG01", "CC3CFG01"};
static const unsigned CFG_DEFAULT[NMACHINE] = {0x0001, 0x0009};
char rom_set[64];
static uint8_t machine_disk[16384];        /* the card's own disk ROM */
static int have_machine_disk;              /* 0, or its window: 8192, or 16384 for one that
                                            * runs on to $FEFF (SUPER COCO2 NANO BASIC's) */

static const char *ALIAS[NCAT][3] = {
	{"CARTS", "CART", NULL}, {"DISKS", "DISK", NULL}, {"TAPES", "TAPE", NULL},
	{"ROMS", "ROM", NULL}, {"CUSTOM", NULL, NULL},
};

/* one name in dir, any case */
static int find_one_ci(const char *dir, const char *name, size_t nlen, char *out, int len) {
	DIR *d = opendir(dir);
	if (!d) return 0;
	struct dirent *e;
	int ok = 0;
	while ((e = readdir(d))) {
		if (strlen(e->d_name) == nlen && !strncasecmp(e->d_name, name, nlen)) {
			snprintf(out, len, "%s/%s", dir, e->d_name);
			ok = 1;
			break;
		}
	}
	closedir(d);
	return ok;
}

/* a folder (or file) in dir whose name matches one of names, any case; a
   name may be a path, ROMS/COCO2, matched a level at a time */
static int find_ci(const char *dir, const char *const *names, char *out, int len) {
	for (int pass = 0; names[pass]; pass++) {
		char here[1024];
		const char *n = names[pass];
		snprintf(here, sizeof here, "%s", dir);
		int ok = 1;
		while (ok && *n) {
			const char *slash = strchr(n, '/');
			size_t nlen = slash ? (size_t)(slash - n) : strlen(n);
			ok = find_one_ci(here, n, nlen, out, len);
			if (ok) snprintf(here, sizeof here, "%s", out);
			n = slash ? slash + 1 : n + nlen;
		}
		if (ok) return 1;
	}
	return 0;
}
/* The machine's ROMs are in its own folder, as the SD card program writes
   them -- /ROMS/COCO2 for the CoCo 2, /ROMS/COCO3 for the CoCo 3 -- or, on a
   card from before 2026-12-11, /ROM2 or /ROM3, or loose in /ROMS (/ROM). */
static const char *const *rom_names(void) {
	static const char *c2[] = {"ROMS/COCO2", "ROM2", "ROMS", "ROM", NULL},
	                  *c3[] = {"ROMS/COCO3", "ROM3", "ROMS", "ROM", NULL};
	return machine == M_COCO3 ? c3 : c2;
}
static int cat_dir(int cat, char *out, int len) {
	return find_ci(card_root, cat == CAT_ROMS ? rom_names() : ALIAS[cat], out, len);
}
static int is_dir(const char *p) { struct stat st; return stat(p, &st) == 0 && S_ISDIR(st.st_mode); }
static long file_size(const char *p) { struct stat st; return stat(p, &st) == 0 ? (long)st.st_size : -1; }

int card_prints_dir(char *out, int len) {
	const char *n[] = {"PRINTS", NULL};
	return card_ok && find_ci(card_root, n, out, len) && is_dir(out);
}

static const char *ext_of(const char *n) { const char *d = strrchr(n, '.'); return d ? d + 1 : ""; }
static int ext_in(const char *n, const char *list) {   /* list "ccc,rom" */
	const char *e = ext_of(n);
	if (!*e) return 0;
	char buf[64]; snprintf(buf, sizeof buf, "%s", list);
	for (char *t = strtok(buf, ","); t; t = strtok(NULL, ","))
		if (!strcasecmp(e, t)) return 1;
	return 0;
}
static const char *EXTS[NCAT] = {"ccc,rom,bin", "dsk,jvc", "cas,wav", "rom,ccc,bin", "rom,ccc,bin"};

/* NAME.EXT as the menu shows it: eight upper-case characters, three of extension */
static void short_name(const char *fn, int dir, struct entry *e) {
	const char *dot = dir ? NULL : strrchr(fn, '.');
	int bl = dot ? (int)(dot - fn) : (int)strlen(fn), k = 0;
	for (int i = 0; i < bl && k < 8; i++)
		if (fn[i] != ' ') e->base[k++] = toupper((unsigned char)fn[i]);
	e->base[k] = 0;
	k = 0;
	if (dot) for (const char *p = dot + 1; *p && k < 3; p++) e->ext[k++] = toupper((unsigned char)*p);
	e->ext[k] = 0;
	snprintf(e->name, sizeof e->name, "%s%s%s", e->base, *e->ext ? "." : "", e->ext);
}

static int ent_cmp(const void *a, const void *b) {
	const struct entry *x = a, *y = b;
	if (x->is_dir != y->is_dir) return y->is_dir - x->is_dir;   /* folders first */
	return strcasecmp(x->name, y->name);
}

static int list_dir(const char *dir, int cat, int dirs_ok, struct entry *out, int n, int max) {
	DIR *d = opendir(dir);
	if (!d) return n;
	struct dirent *e;
	while ((e = readdir(d)) && n < max) {
		if (e->d_name[0] == '.') continue;
		char p[1024];
		snprintf(p, sizeof p, "%s/%s", dir, e->d_name);
		int isd = is_dir(p);
		if (isd ? !dirs_ok : !ext_in(e->d_name, EXTS[cat])) continue;
		struct entry *en = &out[n++];
		memset(en, 0, sizeof *en);
		en->is_dir = isd;
		short_name(e->d_name, isd, en);
		snprintf(en->path, sizeof en->path, "%s", p);
	}
	closedir(d);
	return n;
}

int card_folder(int cat, const char *sub, char *out, int len) {
	char base[1024];
	if (!card_ok) return 0;
	if (!cat_dir(cat, base, sizeof base)) {   /* none yet: make it, as a card would have it */
		snprintf(base, sizeof base, "%s/%s", card_root, cat == CAT_ROMS ? rom_names()[0] : ALIAS[cat][0]);
		char *slash = strchr(base + strlen(card_root) + 1, '/');   /* ROMS/COCO2: ROMS first */
		if (slash) { *slash = 0; if (mkdir(base, 0755) && errno != EEXIST) return 0; *slash = '/'; }
		if (mkdir(base, 0755) && errno != EEXIST) return 0;
	}
	snprintf(out, len, "%s%s%s", base, (sub && *sub) ? "/" : "", (sub && *sub) ? sub : "");
	return is_dir(out);
}

int card_list(int cat, const char *sub, struct entry *out, int max) {
	char base[1024], dir[2048];
	if (!card_ok) return 0;
	int n = 0, depth = (sub && *sub) ? 1 + (strchr(sub, '/') != NULL) : 0;
	if (!cat_dir(cat, base, sizeof base)) {
		if (cat == CAT_CARTS && depth == 0) {  /* loose cartridges in the root */
			n = list_dir(card_root, cat, 0, out, n, max);
			qsort(out, n, sizeof *out, ent_cmp);
		}
		return n;
	}
	snprintf(dir, sizeof dir, "%s%s%s", base, depth ? "/" : "", depth ? sub : "");
	int dirs_ok = (cat == CAT_CARTS || cat == CAT_DISKS || cat == CAT_TAPES) ? depth < 2 : cat == CAT_CUSTOM && depth == 0;
	n = list_dir(dir, cat, dirs_ok, out, 0, max);
	if (cat == CAT_CARTS && depth == 0) n = list_dir(card_root, cat, 0, out, n, max);
	qsort(out, n, sizeof *out, ent_cmp);
	return n;
}

/* ===========================================================================
 * The ROMs
 * =========================================================================== */
static long read_file(const char *p, uint8_t *buf, long max) {
	FILE *f = fopen(p, "rb");
	if (!f) return -1;
	long n = (long)fread(buf, 1, max, f);
	fclose(f);
	return n;
}
enum { R_COLOR, R_EXT, R_OTHER };
static int ident8(const uint8_t *b) {
	unsigned v = b[8190] << 8 | b[8191];
	if (v >= 0xa000 && v < 0xc000) return R_COLOR;     /* the reset vector: Color BASIC */
	if (b[0] == 'E' && b[1] == 'X') return R_EXT;     /* as Color BASIC looks for it */
	return R_OTHER;
}
static int starts_ci(const char *path, const char *pre) {
	const char *b = strrchr(path, '/'); b = b ? b + 1 : path;
	return !strncasecmp(b, pre, strlen(pre));
}
static int has_banner(const uint8_t *b, int n) {
	for (int i = 0; i + 13 <= n; i++) if (!memcmp(b + i, "DISK EXTENDED", 13)) return 1;
	return 0;
}
static void basic_check(void) {
	unsigned v = basic_rom[0x3ffe] << 8 | basic_rom[0x3fff];
	cpu_held = !(basic_lo || basic_hi) || v < 0x8000 || v >= 0xc000;
}

/* one file into the BASIC window or the cartridge window, by what it is */
static void place_rom(const uint8_t *b, long n, int *disk_too) {
	if (disk_too) *disk_too = 0;
	if (n >= 16384) {
		memcpy(basic_rom, b, 16384); basic_lo = basic_hi = 1;
		if (n > 16384 && disk_too) {           /* a BASIC with its disk ROM after it */
			memset(cart_rom, 0xff, sizeof cart_rom);
			memcpy(cart_rom, b + 16384, n - 16384 > 8192 ? 8192 : n - 16384);
			cart_size = 8192; *disk_too = 1;
		}
		return;
	}
	uint8_t pad[8192]; memset(pad, 0xff, sizeof pad); memcpy(pad, b, n > 8192 ? 8192 : n);
	int k = n == 8192 ? ident8(pad) : R_OTHER;
	if (k == R_COLOR) { memcpy(basic_rom + 8192, pad, 8192); basic_lo = 1; }
	else if (k == R_EXT) { memcpy(basic_rom, pad, 8192); basic_hi = 1; }
	else { memcpy(cart_rom, b, n > 16384 ? 16384 : n); cart_size = n > 8192 ? 16384 : 8192; }
}

/* the CoCo 3: the 32 KB ROM (a name beginning COCO3 first) and a disk ROM */
static int build_coco3(const char *dir) {
	struct entry *e = calloc(MAX_ENTRIES, sizeof *e);
	int n = list_dir(dir, CAT_ROMS, 0, e, 0, MAX_ENTRIES), got = 0;
	qsort(e, n, sizeof *e, ent_cmp);
	for (int pass = 0; pass < 2 && !got; pass++)
		for (int i = 0; i < n && !got; i++)
			if (file_size(e[i].path) == 32768 && (pass || starts_ci(e[i].path, "COCO3")))
				got = read_file(e[i].path, coco3_rom, 32768) == 32768;
	for (int i = 0; i < n; i++)
		if (starts_ci(e[i].path, "D") && file_size(e[i].path) == 8192 && read_file(e[i].path, machine_disk, 8192) == 8192) {
			have_machine_disk = 8192; break;
		}
	free(e);
	card_disk_rom_back();
	cpu_held = !got;
	return got;
}

int card_build_machine(const char *set) {
	char dir[1024];
	static uint8_t buf[32768];
	memset(basic_rom, 0, sizeof basic_rom); basic_lo = basic_hi = 0;
	cart_size = 0; have_machine_disk = 0;
	/* ROM sets (folders of /CUSTOM) went on 2026-11-30, as on the Nano:
	 * the machine is always its own ROM folder (/ROMS/COCO2, /ROMS/COCO3,
	 * or a card's old /ROM2, /ROM3, /ROMS). */
	(void)set;
	rom_set[0] = 0;
	int found = cat_dir(CAT_ROMS, dir, sizeof dir);
	if (!found) { if (machine == M_COCO3) { cpu_held = 1; return 0; } basic_check(); return 0; }
	if (machine == M_COCO3) return build_coco3(dir);
	struct entry *e = calloc(MAX_ENTRIES, sizeof *e);
	int n = list_dir(dir, CAT_ROMS, 0, e, 0, MAX_ENTRIES);
	qsort(e, n, sizeof *e, ent_cmp);
	/* 1. the BASIC: COCOBAS, then 16 KB or more, then 8 KB not named EXT or D */
	int best = -1, rank = 9;
	for (int i = 0; i < n; i++) {
		long sz = file_size(e[i].path);
		int r = starts_ci(e[i].path, "COCOBAS") ? 0 : sz >= 16384 ? 1
		      : (sz >= 8192 && !starts_ci(e[i].path, "EXT") && !starts_ci(e[i].path, "D")) ? 2 : 9;
		if (r < rank) { rank = r; best = i; }
	}
	if (best >= 0) {
		long sz = read_file(e[best].path, buf, sizeof buf);
		int disk_too = 0;
		place_rom(buf, sz, &disk_too);
		if (disk_too) { memcpy(machine_disk, cart_rom, 8192); have_machine_disk = 8192; }
		else if (cart_size) cart_size = 0;     /* (an 8 KB that is no BASIC is no machine) */
	}
	/* 2. the disk ROM on top: a file whose name begins D, of 8 KB and up to
	 *    (not) 16 KB, as the Nano takes it */
	for (int i = 0; i < n; i++) {
		long sz = file_size(e[i].path);
		if (i == best || !starts_ci(e[i].path, "D") || sz < 8192 || sz >= 16384) continue;
		memset(machine_disk, 0xff, sizeof machine_disk);
		if (read_file(e[i].path, machine_disk, sz) == sz) have_machine_disk = sz > 8192 ? 16384 : 8192;
		break;
	}
	/* 3. the two halves find each other */
	if (basic_hi && !basic_lo) {
		for (int i = 0; i < n; i++) {
			if (file_size(e[i].path) != 8192) continue;
			read_file(e[i].path, buf, 8192);
			if (ident8(buf) == R_COLOR) { memcpy(basic_rom + 8192, buf, 8192); basic_lo = 1; break; }
		}
	} else if (basic_lo && !basic_hi) {
		for (int i = 0; i < n; i++) {
			if (!starts_ci(e[i].path, "EXT") || file_size(e[i].path) != 8192) continue;
			read_file(e[i].path, buf, 8192);
			if (buf[0] == 'E' && buf[1] == 'X') { memcpy(basic_rom, buf, 8192); basic_hi = 1; break; }
		}
	}
	free(e);
	card_disk_rom_back();
	basic_check();
	return !cpu_held;
}

void card_disk_rom_back(void) {
	if (have_machine_disk) { memcpy(cart_rom, machine_disk, have_machine_disk); cart_size = have_machine_disk; }
	else cart_size = 0;
}

int card_load_rom_file(const char *path) {
	static uint8_t buf[32768];
	long n = read_file(path, buf, sizeof buf);
	if (n <= 0) return 0;
	if (machine == M_COCO3) {                  /* 32 KB: the internal ROM; less: the cartridge */
		if (n == 32768) { memcpy(coco3_rom, buf, 32768); cpu_held = 0; }
		else { memset(cart_rom, 0xff, sizeof cart_rom); memcpy(cart_rom, buf, n); cart_size = n > 16384 ? 32768 : n > 8192 ? 16384 : 8192; }
		m_reset(1);
		return 1;
	}
	int was_cart = cart_size, disk_too = 0;
	cart_size = 0;
	place_rom(buf, n, &disk_too);
	if (!cart_size) cart_size = was_cart;      /* a BASIC alone: the disk ROM stays */
	if (cart_size && !has_banner(cart_rom, cart_size)) for (int d = 0; d < 4; d++) disk_eject(d);
	basic_check();
	m_reset(1);
	return 1;
}

int card_load_cart(const char *path) {
	static uint8_t buf[32768];
	long n = read_file(path, buf, machine == M_COCO3 ? 32768 : 16384);
	if (n <= 0) return 0;
	memset(cart_rom, 0xff, sizeof cart_rom);
	memcpy(cart_rom, buf, n);
	cart_size = n > 16384 ? 32768 : n > 8192 ? 16384 : 8192;
	if (!has_banner(cart_rom, cart_size)) for (int d = 0; d < 4; d++) disk_eject(d);
	m_reset(0);                                /* the reset line, as the image lands */
	return 1;
}

/* ===========================================================================
 * Making and renaming files
 * =========================================================================== */
static int exists_ci(const char *dir, const char *name) {
	const char *n[] = {name, NULL};
	char tmp[1024];
	return find_ci(dir, n, tmp, sizeof tmp);
}

int card_new_disk(const char *dir, char *made, int made_len) {
	char name[16];
	for (int k = 1; k < 100; k++) {
		snprintf(name, sizeof name, "NEW%02d.DSK", k);
		if (exists_ci(dir, name)) continue;
		char p[1100]; snprintf(p, sizeof p, "%s/%s", dir, name);
		FILE *f = fopen(p, "wb");
		if (!f) return 0;
		static uint8_t ff[161280];
		memset(ff, 0xff, sizeof ff);
		int ok = fwrite(ff, 1, sizeof ff, f) == sizeof ff;
		fclose(f);
		if (made) snprintf(made, made_len, "NEW%02d", k);
		return ok;
	}
	return 0;
}

int card_rename(const char *path, const char *newbase, char *newpath, int len) {
	char dir[1024]; snprintf(dir, sizeof dir, "%s", path);
	char *sl = strrchr(dir, '/'); if (!sl) return -1;
	*sl = 0;
	const char *ext = ext_of(sl + 1);
	char nn[32]; snprintf(nn, sizeof nn, "%s%s%s", newbase, *ext ? "." : "", ext);
	for (char *c = nn; *c; c++) *c = toupper((unsigned char)*c);
	if (exists_ci(dir, nn)) return 0;          /* the name is used */
	snprintf(newpath, len, "%s/%s", dir, nn);
	if (rename(path, newpath)) return -1;
	return 1;
}

/* A recording onto BLANKn.CAS: the tape becomes TAPEnn.CAS, the next number
   free in its folder. */
static void tape_saved(void) {
	const char *p = tape_path();
	if (!p || !starts_ci(p, "BLANK")) return;
	char dir[1024]; snprintf(dir, sizeof dir, "%s", p);
	char *sl = strrchr(dir, '/'); if (!sl) return;
	*sl = 0;
	for (int k = 1; k < 100; k++) {
		char nb[16]; snprintf(nb, sizeof nb, "TAPE%02d", k);
		char nn[16]; snprintf(nn, sizeof nn, "%s.CAS", nb);
		if (exists_ci(dir, nn)) continue;
		char np[1100];
		if (card_rename(p, nb, np, sizeof np) == 1) {
			tape_set_path(np);
			snprintf(state_tape, sizeof state_tape, "%s", np);
			state_save();
		}
		return;
	}
}

/* ===========================================================================
 * COCO2.CFG
 * =========================================================================== */
static int cfg_path(char *out, int len) {
	const char *n[] = {CFG_NAME[machine], NULL};
	if (find_ci(card_root, n, out, len)) return 1;
	snprintf(out, len, "%s/%s", card_root, CFG_NAME[machine]);
	return 0;
}
static void load_settings(void) {
	char p[1100]; uint8_t b[512];
	settings = CFG_DEFAULT[machine];
	if (!cfg_path(p, sizeof p)) return;
	if (read_file(p, b, sizeof b) >= 10 && !memcmp(b, CFG_MAGIC[machine], 8))
		settings = (b[8] | b[9] << 8) & SET_KEEP;
}
void card_save_settings(void) {
	char p[1100]; uint8_t b[512];
	if (!card_ok) return;
	int have = cfg_path(p, sizeof p);
	memset(b, 0, sizeof b);
	if (!have || read_file(p, b, sizeof b) < 10 || memcmp(b, CFG_MAGIC[machine], 8)) {
		memset(b, 0, sizeof b); memcpy(b, CFG_MAGIC[machine], 8);   /* a new file */
	}
	b[8] = settings & 0xff; b[9] = settings >> 8;
	FILE *f = fopen(p, "wb");
	if (f) { fwrite(b, 1, sizeof b, f); fclose(f); }
}

int card_open(const char *root) {
	snprintf(card_root, sizeof card_root, "%s", root);
	size_t l = strlen(card_root);
	while (l > 1 && card_root[l - 1] == '/') card_root[--l] = 0;
	card_ok = is_dir(card_root);
	tape_renamed_hook = tape_saved;
	if (card_ok) load_settings();
	return card_ok;
}

/* Which machine a card is for, as the SD card program judges it: its
   settings file, then what it holds. */
int card_detect_machine(void) {
	char tmp[1100];
	const char *c3[] = {"COCO3.CFG", NULL}, *c2[] = {"COCO2.CFG", NULL};
	if (!card_ok) return M_COCO2;
	int h3 = find_ci(card_root, c3, tmp, sizeof tmp), h2 = find_ci(card_root, c2, tmp, sizeof tmp);
	if (h3 && !h2) return M_COCO3;
	if (h2) return M_COCO2;
	const char *r2[] = {"ROMS/COCO2", "ROM2", NULL}, *r3[] = {"ROMS/COCO3", "ROM3", NULL};
	int f3 = find_ci(card_root, r3, tmp, sizeof tmp), f2 = find_ci(card_root, r2, tmp, sizeof tmp);
	if (f3 && !f2) return M_COCO3;
	if (f2) return M_COCO2;
	char roms[1024];
	if (cat_dir(CAT_ROMS, roms, sizeof roms)) {
		struct entry *e = calloc(MAX_ENTRIES, sizeof *e);
		int n = list_dir(roms, CAT_ROMS, 0, e, 0, MAX_ENTRIES), big = 0, small = 0;
		for (int i = 0; i < n; i++) { long s = file_size(e[i].path); if (s == 32768) big = 1; else if (s >= 8192 && s <= 24576 && !starts_ci(e[i].path, "D")) small = 1; }
		free(e);
		return big && !small ? M_COCO3 : M_COCO2;
	}
	return M_COCO2;
}

/* the machine chosen: the old one let go, the new one built from the card */
void machine_select(int m) {
	tape_unmount(); printer_flush();
	for (int d = 0; d < 4; d++) disk_eject(d);
	cart_size = 0;
	machine = m;
	if (card_ok) load_settings();
	card_build_machine(rom_set);
	m_reset(1);
}

/* ===========================================================================
 * The emulator's own state: ~/.config/coconano-emu/state
 * =========================================================================== */
char state_card[1024], state_tape[1024];
static char state_set[64];
int state_machine = -1;
static void state_file(char *out, int len) {
	const char *x = getenv("XDG_CONFIG_HOME"), *h = getenv("HOME");
	if (x && *x) snprintf(out, len, "%s/coconano-emu", x);
	else snprintf(out, len, "%s/.config/coconano-emu", h ? h : ".");
}
int state_fujinet;
void state_load(void) {
	char d[1024], p[1100], ln[1200];
	state_file(d, sizeof d);
	snprintf(p, sizeof p, "%s/state", d);
	FILE *f = fopen(p, "r");
	if (!f) return;
	while (fgets(ln, sizeof ln, f)) {
		ln[strcspn(ln, "\n")] = 0;
		if (!strncmp(ln, "card=", 5)) snprintf(state_card, sizeof state_card, "%s", ln + 5);
		else if (!strncmp(ln, "tape=", 5)) snprintf(state_tape, sizeof state_tape, "%s", ln + 5);
		else if (!strncmp(ln, "set=", 4)) snprintf(state_set, sizeof state_set, "%s", ln + 4);
		else if (!strncmp(ln, "machine=", 8)) state_machine = atoi(ln + 8);
		else if (!strncmp(ln, "fujinet=", 8)) state_fujinet = atoi(ln + 8);
		else if (!strncmp(ln, "fujihost=", 9)) fuji_set_host(ln + 9);
	}
	fclose(f);
	rom_set[0] = 0;                            /* a saved ROM set is ignored now */
}
void state_save(void) {
	char d[1024], p[1100];
	state_file(d, sizeof d);
	char parent[1100]; snprintf(parent, sizeof parent, "%s", d);
	char *sl = strrchr(parent, '/'); if (sl) { *sl = 0; mkdir(parent, 0755); }
	mkdir(d, 0755);
	snprintf(p, sizeof p, "%s/state", d);
	FILE *f = fopen(p, "w");
	if (!f) return;
	fprintf(f, "card=%s\ntape=%s\nset=%s\nmachine=%d\nfujinet=%d\nfujihost=%s:%d\n",
	        card_root, state_tape, rom_set, machine, fuji_on, fuji_host, fuji_port);
	fclose(f);
}
