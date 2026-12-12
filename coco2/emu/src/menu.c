/* menu.c -- the F12 menu, drawn as the Nano's menu_overlay.v draws it: a
 * 60 x 21 grid of 8 x 16 cells over the whole picture, a blue title bar and
 * selection bar, rows coloured by what they do, file lists as a tree.
 */
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <strings.h>
#include "emu.h"
#include "charrom.inc"

int menu_open;

/* (ROM SETS / CUSTOM ROMS, SPEED POKE and the EJECT DISK row went on
 * 2026-11-30, as on the Nano: LEFT ejects, on a disk or on the DRIVE row.) */
enum { L_ROOT, L_CARTS, L_DISKS, L_TAPES, L_SET };
enum { R_ROM, R_CAT, R_RESET, R_HARD, R_EXIT, R_BACK, R_DRIVE, R_NEW, R_FILE,
       R_SETTING, R_CARD, R_MACHINE, R_FULL, R_FUJI };
struct row { int kind, arg; };

static int level, sel, scroll;
static char sub[512];                      /* the folder open in this category: "", "A", "A/B" */
static struct entry ents[MAX_ENTRIES * 2];
static int nents;
static struct row rows[MAX_ENTRIES * 2 + 16];
static int nrows, first_file;
static int act_drive, reopen_tapes;
static char msg[48]; static int msg_frames, msg_sticky, msg_warn;
static int vol_frames;
static char new_state[20];

/* palette (menu_overlay.v) */
#define K_PANEL  0x141A24
#define K_BLUE   0x2D7DD2
#define K_WHITE  0xFFFFFF
#define K_TEXT   0xC8D2DC
#define K_DIM    0x6B7684
#define K_AMBER  0xE8A33D
#define K_GREEN  0x5FD08A
#define K_CYAN   0x56C8E8
#define K_RED    0xF0645A
#define K_YELLOW 0xF0D050
#define K_ORANGE 0xF08C3C
#define K_MAGENTA 0xD884E8
#define K_BUFF   0xE8D8A8
#define K_NAV    0x8FB4F0

#define COLS 60
#define ROWS 21
#define VIS 16
static int px0, py0;

static int cat_of(int lv) {
	return lv == L_DISKS ? CAT_DISKS : lv == L_TAPES ? CAT_TAPES : CAT_CARTS;
}

/* ---- drawing -------------------------------------------------------------- */
static void put_char(int col, int row, int ch, uint32_t fg) {
	ch &= 0x7f;
	int g = (ch >= 0x60) ? 64 + (ch - 0x60)          /* lower case: the T1's own letters */
	      : (ch >= 0x40) ? ch - 0x40 : (ch >= 0x20) ? ch : 0x20;
	int x0 = px0 + col * 8, y0 = py0 + row * 16 + 2;
	for (int r = 0; r < 12; r++) {
		uint8_t bits = CHARROM[g * 16 + r];
		uint32_t *p = fb + (y0 + r) * FB_W + x0;
		for (int c = 0; c < 8; c++) if (bits & (0x80 >> c)) p[c] = fg;
	}
}
static void put_str(int col, int row, const char *s, uint32_t fg) {
	for (; *s && col < COLS; s++, col++) put_char(col, row, *s, fg);
}
static void fill_cells(int col0, int col1, int row, uint32_t c) {
	for (int y = py0 + row * 16; y < py0 + row * 16 + 16; y++)
		for (int x = px0 + col0 * 8; x < px0 + col1 * 8; x++) fb[y * FB_W + x] = c;
}
static void hline(int x0, int x1, int y, uint32_t c, int dotted) {
	for (int x = x0; x < x1; x++) if (!dotted || !(x & 2)) fb[y * FB_W + x] = c;
}
static void vline(int x, int y0, int y1, uint32_t c) {
	for (int y = y0; y < y1; y++) fb[y * FB_W + x] = c;
}

/* ---- the lists -------------------------------------------------------------- */
static int depth(void) { return *sub ? 1 + (strchr(sub, '/') != NULL) : 0; }

static void reload(void) {
	nents = 0;
	if (level == L_CARTS || level == L_DISKS || level == L_TAPES)
		nents = card_list(cat_of(level), sub, ents, MAX_ENTRIES);
	nrows = 0;
	if (level == L_ROOT) {
		rows[nrows++] = (struct row){R_ROM, 0};
		for (int c = 0; c < 3; c++) rows[nrows++] = (struct row){R_CAT, L_CARTS + c};
		rows[nrows++] = (struct row){R_CAT, L_SET};
		rows[nrows++] = (struct row){R_RESET, 0};
		rows[nrows++] = (struct row){R_HARD, 0};
		rows[nrows++] = (struct row){R_EXIT, 0};
		first_file = nrows;
		return;
	}
	rows[nrows++] = (struct row){R_BACK, 0};
	if (level == L_SET) {
		for (int i = 0; i < 7; i++) rows[nrows++] = (struct row){R_SETTING, i};
		rows[nrows++] = (struct row){R_MACHINE, 0};
		rows[nrows++] = (struct row){R_CARD, 0};
		rows[nrows++] = (struct row){R_FULL, 0};
		rows[nrows++] = (struct row){R_FUJI, 0};
		first_file = nrows;
		return;
	}
	if (level == L_DISKS) {
		rows[nrows++] = (struct row){R_DRIVE, 0};
		rows[nrows++] = (struct row){R_NEW, 0};
	}
	first_file = nrows;
	for (int i = 0; i < nents; i++) rows[nrows++] = (struct row){R_FILE, i};
}

static void go(int lv, const char *s) {
	char keep[512]; snprintf(keep, sizeof keep, "%s", s ? s : "");   /* (s may be sub itself) */
	level = lv; snprintf(sub, sizeof sub, "%s", keep);
	new_state[0] = 0;
	reload();
	sel = (lv == L_ROOT || lv == L_SET) ? 0 : (first_file < nrows ? first_file : 0);
	scroll = 0;
}

void menu_message(const char *s) {
	snprintf(msg, sizeof msg, "%s", s); msg_frames = 180; msg_sticky = 0; msg_warn = 0;
}
void menu_volume_shown(void) { vol_frames = 90; }

void menu_init(void) { go(L_ROOT, ""); }

static void close_menu(void);

void menu_card_missing(void) {
	menu_open = 1;
	go(L_SET, "");
	for (int i = 0; i < nrows; i++) if (rows[i].kind == R_CARD) sel = i;
	snprintf(msg, sizeof msg, "SD CARD FOLDER NOT FOUND -- ENTER TO CHOOSE");
	msg_sticky = 1; msg_warn = 1;
}

/* a new card: everything of the old one let go, the machine built from it */
void menu_card_chosen(const char *p) {
	if (!p || !*p) { if (!msg_sticky) msg[0] = 0; return; }   /* cancelled */
	char was[1024]; snprintf(was, sizeof was, "%s", card_root);
	int was_ok = card_ok;
	if (!card_open(p)) {                       /* not a folder: keep the card there was */
		card_open(was);
		menu_message("THAT FOLDER CANNOT BE OPENED"); msg_warn = 1;
		if (!was_ok) menu_card_missing();
		return;
	}
	state_tape[0] = 0;
	rom_set[0] = 0;
	machine_select(card_detect_machine());     /* the machine the new card is for */
	state_save();
	msg_sticky = 0;
	if (cpu_held) menu_no_basic();
	else { menu_message("SD CARD FOLDER CHANGED"); close_menu(); }   /* the new card's machine, at once */
}

void menu_no_basic(void) {
	menu_open = 1;
	go(L_ROOT, "");
	snprintf(msg, sizeof msg, "%s", machine == M_COCO3 ? "NO BASIC ROM - PUT IN /ROMS/COCO3, RESET"
	                                            : "NO BASIC ROM - PUT IN /ROMS/COCO2, RESET");
	msg_sticky = 1; msg_warn = 1;
}

static void close_menu(void) { menu_open = 0; }

static void open_at(int lv) {
	menu_open = 1;
	if (lv == L_TAPES && reopen_tapes && tape_path()) {     /* on the same tape */
		char keep[512]; snprintf(keep, sizeof keep, "%s", level == L_TAPES ? sub : "");
		go(L_TAPES, keep);
		for (int i = first_file; i < nrows; i++)
			if (!strcmp(ents[rows[i].arg].path, tape_path())) sel = i;
	} else go(lv, "");
}

/* ---- what the rows say ----------------------------------------------------- */
static const char *SETNAME[7] = {"ARTIFACT COLOR", "ASPECT RATIO", "VDG CHIP", "VIDEO STANDARD",
	"KEYBOARD LAYOUT", "DISPLAY", "HDMI AUDIO"};
static void setting_value(int i, char *v) {
	switch (i) {
	case 0: strcpy(v, SET_ARTIFACT(settings) == 0 ? "OFF" : SET_ARTIFACT(settings) == 1 ? "PHASE A" : "PHASE B"); break;
	case 1: strcpy(v, (settings & SET_ASPECT169) ? "16:9" : "4:3"); break;
	case 2:
		if (machine == M_COCO3) strcpy(v, (settings & SET_T1) ? "COMPOSITE" : "RGB");
		else strcpy(v, (settings & SET_T1) ? "MC6847T1" : "MC6847");
		break;
	case 3: strcpy(v, (settings & SET_PAL) ? "576P PAL 50HZ" : "480P NTSC 60HZ"); break;
	case 4: strcpy(v, (settings & SET_KBD_PC) ? "PC MODERN" : "COCO NATURAL"); break;
	case 5: strcpy(v, (settings & SET_DVI) ? "PC MONITOR (DVI)" : "HDMI TV"); break;
	default: strcpy(v, (settings & SET_HDMI_MUTE) ? "OFF" : "ON"); break;
	}
}
static void setting_step(int i) {
	switch (i) {
	case 0: settings = (settings & ~3u) | ((SET_ARTIFACT(settings) + 1) % 3); break;
	case 1: settings ^= SET_ASPECT169; break;
	case 2: settings ^= SET_T1; break;
	case 3: settings ^= SET_PAL; break;
	case 4: settings ^= SET_KBD_PC; break;
	case 5: settings ^= SET_DVI; break;
	default: settings ^= SET_HDMI_MUTE; break;
	}
	card_save_settings();
}

static const char *base_of(const char *p) { const char *b = strrchr(p, '/'); return b ? b + 1 : p; }
static void disk_short(int d, char *out) {
	if (!drives[d].data) { strcpy(out, "(EMPTY)"); return; }
	struct entry e; memset(&e, 0, sizeof e);
	const char *b = base_of(drives[d].path);
	int k = 0;
	for (; b[k] && b[k] != '.' && k < 8; k++) e.base[k] = toupper((unsigned char)b[k]);
	e.base[k] = 0;
	strcpy(out, e.base);
}

static void row_text(int i, char *lbl, char *val, uint32_t *fg) {
	struct row r = rows[i];
	lbl[0] = val[0] = 0; *fg = K_TEXT;
	switch (r.kind) {
	case R_ROM: strcpy(lbl, "ROM"); *fg = K_BUFF; break;
	case R_CAT:
		strcpy(lbl, r.arg == L_CARTS ? "CARTS" : r.arg == L_DISKS ? "DISKS" : r.arg == L_TAPES ? "TAPES"
		          : "SETTINGS");
		*fg = r.arg == L_CARTS ? K_ORANGE : r.arg == L_DISKS ? K_CYAN : r.arg == L_TAPES ? K_YELLOW
		    : K_MAGENTA;
		break;
	case R_RESET: strcpy(lbl, "RESET"); *fg = K_RED; break;
	case R_HARD: strcpy(lbl, "HARD RESET  (COLD START)"); *fg = K_RED; break;
	case R_EXIT: strcpy(lbl, "EXIT"); *fg = K_DIM; break;
	case R_BACK: strcpy(lbl, depth() ? "< UP" : "< BACK"); *fg = K_NAV; break;
	case R_DRIVE: { char n[12]; disk_short(act_drive, n); strcpy(lbl, "DRIVE");
		snprintf(val, 17, "%d   %s", act_drive, n); *fg = K_CYAN; break; }
	case R_NEW: strcpy(lbl, "NEW BLANK DISK"); *fg = K_GREEN;
		snprintf(val, 17, "%s", new_state[0] ? new_state : "(ENTER)"); break;
	case R_SETTING: strcpy(lbl, (machine == M_COCO3 && r.arg == 2) ? "MONITOR" : SETNAME[r.arg]);
		setting_value(r.arg, val); break;
	case R_MACHINE: strcpy(lbl, "MACHINE"); strcpy(val, MACHINE_NAME[machine]); break;
	case R_FULL: strcpy(lbl, "FULL SCREEN"); strcpy(val, emu_fullscreen() ? "ON" : "OFF"); break;
	case R_FUJI: strcpy(lbl, "FUJINET"); snprintf(val, 17, "%s", fuji_on ? fuji_status() : "OFF"); break;
	case R_CARD: strcpy(lbl, "SD CARD FOLDER"); {
		const char *b = base_of(card_root); int k = 0;
		for (; b[k] && k < 16; k++) val[k] = b[k];
		val[k] = 0; }
		break;
	case R_FILE: {
		struct entry *e = &ents[r.arg];
		strcpy(lbl, e->is_dir ? e->base : e->name);
		*fg = e->is_dir ? K_NAV : K_TEXT;
		break; }
	}
}

/* ---- drawing the menu ----------------------------------------------------- */
void menu_draw(void) {
	px0 = (FB_W - COLS * 8) / 2; py0 = (fb_h - ROWS * 16) / 2;
	if (vol_frames > 0) vol_frames--;
	if (msg_frames > 0 && !msg_sticky && --msg_frames == 0) msg[0] = 0;
	if (!menu_open) {
		if (vol_frames) {                      /* the volume bar, over the picture */
			int y = fb_h - 40, x = (FB_W - 10 * 14) / 2;
			for (int yy = y - 6; yy < y + 18; yy++) hline(x - 10, x + 150, yy, K_PANEL, 0);
			for (int i = 0; i < 10; i++)
				for (int yy = y; yy < y + 12; yy++)
					hline(x + i * 14, x + i * 14 + 10, yy, (!muted && i < volume) ? K_GREEN : K_DIM, 0);
		}
		return;
	}
	for (int i = 0; i < FB_W * fb_h; i++) fb[i] = K_PANEL;
	hline(0, FB_W, 0, K_BLUE, 0); hline(0, FB_W, fb_h - 1, K_BLUE, 0);
	vline(0, 0, fb_h, K_BLUE); vline(FB_W - 1, 0, fb_h, K_BLUE);
	/* the title bar: where we are, and the version */
	fill_cells(0, COLS, 0, K_BLUE);
	char title[80];
	const char *cat = level == L_ROOT ? "" : level == L_CARTS ? "  >  CARTS" : level == L_DISKS ? "  >  DISKS"
	                : level == L_TAPES ? "  >  TAPES" : "  >  SETTINGS";
	snprintf(title, sizeof title, "%s%s", MACHINE_NAME[machine], cat);
	if (*sub) {                                /* the folders open */
		char s[512]; snprintf(s, sizeof s, "%s", sub);
		for (char *t = strtok(s, "/"); t; t = strtok(NULL, "/")) {
			struct entry e; memset(&e, 0, sizeof e);
			int k = 0; for (; t[k] && k < 8; k++) e.base[k] = toupper((unsigned char)t[k]);
			e.base[k] = 0;
			strncat(title, " > ", sizeof title - strlen(title) - 1);
			strncat(title, e.base, sizeof title - strlen(title) - 1);
		}
	}
	put_str(2, 0, title, K_WHITE);
	put_str(COLS - 2 - (int)strlen("EMULATOR " EMU_VERSION), 0, "EMULATOR " EMU_VERSION, K_WHITE);
	/* the rows */
	if (sel < scroll) scroll = sel;
	if (sel >= scroll + VIS) scroll = sel - VIS + 1;
	int ind = 2 * depth();
	int tree_x = px0 + 5 * 8 + ind * 8 - 4, last_file_y = -1, first_file_y = -1;
	for (int i = scroll; i < nrows && i < scroll + VIS; i++) {
		int tr = 2 + (i - scroll);
		char lbl[32], val[20]; uint32_t fg;
		row_text(i, lbl, val, &fg);
		int is_sel = i == sel;
		if (is_sel) { fill_cells(1, COLS - 1, tr, K_BLUE); put_char(2, tr, '>', K_WHITE); }
		uint32_t f = is_sel ? K_WHITE : fg;
		int col = 4;
		if (rows[i].kind == R_FILE) {
			struct entry *e = &ents[rows[i].arg];
			col = 4 + 2 + ind;
			int y = py0 + tr * 16 + 8;
			if (first_file_y < 0) first_file_y = py0 + tr * 16;
			last_file_y = y;
			hline(tree_x, tree_x + 10, y, K_DIM, 0);   /* the branch */
			if (e->is_dir) put_char(col + 9, tr, '>', is_sel ? K_WHITE : K_NAV);
			/* what is in use: the tape and its place, the disks */
			if (tape_path() && !strcmp(e->path, tape_path())) {
				int w = tape_where();
				if (w == 1) put_char(3, tr, '*', f);
				else put_str(col + 13, tr, w == 3 ? ">>>" : "<<<", f);
			}
			for (int d = 0; d < 4; d++)
				if (drives[d].data && !strcmp(drives[d].path, e->path)) put_char(col + 13 + d, tr, '*', f);
		}
		if (rows[i].kind == R_CAT) put_char(4 + 30, tr, '>', is_sel ? K_WHITE : fg);
		put_str(col, tr, lbl, f);
		if (val[0]) put_str(32, tr, val, is_sel ? K_WHITE : K_GREEN);
	}
	if (first_file_y >= 0) {                   /* the files hang from a dotted line */
		hline(px0 + 4 * 8, px0 + (COLS - 4) * 8, first_file_y, K_DIM, 1);
		vline(tree_x, first_file_y, last_file_y + 1, K_DIM);
	}
	/* the message row and the help line */
	if (msg[0]) put_str(2, 19, msg, msg_warn ? K_AMBER : K_TEXT);
	if (sel < nrows && rows[sel].kind == R_CARD) {   /* the whole path of the card */
		char h[64]; int l = (int)strlen(card_root);
		if (l <= 56) snprintf(h, sizeof h, "%s", card_root);
		else snprintf(h, sizeof h, "...%s", card_root + l - 53);
		put_str(2, 18, h, K_DIM);
	} else if (sel < nrows && rows[sel].kind == R_FUJI) {   /* where FujiNet-PC is */
		char h[64], hp[300];
		snprintf(hp, sizeof hp, strchr(fuji_host, ':') ? "[%s]:%d" : "%s:%d", fuji_host, fuji_port);
		snprintf(h, sizeof h, "DRIVEWIRE TO %.40s  %d BAUD", hp, fuji_baud ? fuji_baud : machine == M_COCO3 ? 115200 : 57600);
		for (char *q = h; *q; q++) *q = toupper((unsigned char)*q);
		put_str(2, 18, h, K_DIM);
	} else if (cpu_held && card_ok) {   /* where the ROMs go (the emulator's own hint) */
		char h[64], d[1024];
		if (!card_folder(CAT_ROMS, "", d, sizeof d)) snprintf(d, sizeof d, "%s/%s", card_root, machine == M_COCO3 ? "ROMS/COCO3" : "ROMS/COCO2");
		/* the folder below the card (ROMS/COCO2), not only its last name */
		const char *rel = strncmp(d, card_root, strlen(card_root)) ? base_of(d) : d + strlen(card_root) + 1;
		snprintf(h, sizeof h, machine == M_COCO3 ? "PUT THE 32K COCO 3 ROM IN %s/ THEN PAUSE"
		                                              : "PUT A COLOR BASIC IN %s/ THEN PAUSE", rel);
		put_str(2, 18, h, K_DIM);
	}
	/* no "R RENAME": the Nano's menu has no rename (src/edition.v) */
	put_str(2, 20, level == L_DISKS ? "RIGHT MOUNT/NEXT DRIVE  LEFT EJECT"
	             : "ENTER SELECT  ESC BACK", K_DIM);
}

/* ---- keys -------------------------------------------------------------------- */
static void hard_reset(void) {
	cart_size = 0;
	for (int d = 0; d < 4; d++) disk_eject(d);
	tape_unmount();
	card_disk_rom_back();
	m_reset(1);
}

static int file_dir(char *out, int len) {          /* the folder whose list is shown */
	return card_folder(cat_of(level), sub, out, len);
}

static void activate(void) {
	if (sel >= nrows) return;
	struct row r = rows[sel];
	switch (r.kind) {
	case R_ROM: cart_size = 0; card_disk_rom_back(); m_reset(1); close_menu(); break;
	case R_CAT: go(r.arg, ""); break;
	case R_RESET: case R_HARD:
		if (cpu_held) card_build_machine("");     /* no BASIC: look on the card again */
		if (r.kind == R_RESET) m_reset(0); else hard_reset();
		if (cpu_held) menu_no_basic(); else close_menu();
		break;
	case R_EXIT: close_menu(); break;
	case R_BACK: menu_key(MK_ESC, 0); break;
	case R_DRIVE: act_drive = (act_drive + 1) & 3; break;
	case R_NEW: {
		char dir[1024], made[16];
		if (file_dir(dir, sizeof dir) && card_new_disk(dir, made, sizeof made)) {
			snprintf(new_state, sizeof new_state, "MADE %s", made);
			int keep = sel; reload(); sel = keep;
		} else snprintf(new_state, sizeof new_state, "NO ROOM ON CARD");
		break; }
	case R_SETTING: setting_step(r.arg); break;
	case R_MACHINE: {
		machine_select((machine + 1) % NMACHINE);
		state_save();
		if (cpu_held) menu_no_basic(); else { go(L_SET, ""); for (int i = 0; i < nrows; i++) if (rows[i].kind == R_MACHINE) sel = i; }
		break; }
	case R_FULL: emu_set_fullscreen(!emu_fullscreen()); break;
	case R_FUJI:                               /* the FujiNet edition, or the standard one */
		printer_flush();
		fuji_enable(!fuji_on); state_save();
		menu_message(fuji_on ? "FUJINET ON: NO PRINTER, PA1/PB0 ARE ITS LINE" : "FUJINET OFF: THE PRINTER IS BACK");
		break;
	case R_CARD:
		if (emu_choose_start("Choose the CoCo Nano SD card folder (it holds ROMS, CARTS, DISKS ...)", card_root))
			menu_message("CHOOSE THE SD CARD FOLDER IN ITS WINDOW");
		else if (!emu_have_chooser()) { menu_message("NEEDS ZENITY: SUDO APT INSTALL ZENITY"); msg_warn = 1; }
		break;
	case R_FILE: {
		struct entry *e = &ents[r.arg];
		if (e->is_dir) {
			char ns[512]; snprintf(ns, sizeof ns, "%s%s%s", sub, *sub ? "/" : "", base_of(e->path));
			go(level, ns);
			break;
		}
		if (level == L_CARTS) { card_load_cart(e->path); close_menu(); }
		else if (level == L_DISKS) {
			if (disk_mount(act_drive, e->path)) {
				char m[48]; snprintf(m, sizeof m, "%s IN DRIVE %d", e->name, act_drive); menu_message(m);
			} else menu_message("THAT DISK CANNOT BE READ");
		} else if (level == L_TAPES) {
			if (tape_mount(e->path)) {
				snprintf(state_tape, sizeof state_tape, "%s", e->path); state_save();
				reopen_tapes = 1; close_menu();
			}
		}
		break; }
	}
}

/* The lowest drive holding the disk on row `sel`, or -1: the drive its stars
 * and the Nano's RIGHT / LEFT go by. */
static int disk_drive(void) {
	const char *p = ents[rows[sel].arg].path;
	for (int d = 0; d < 4; d++) if (drives[d].data && !strcmp(drives[d].path, p)) return d;
	return -1;
}

/* RIGHT on a disk: into the first empty drive (drive 0 if all four are full),
 * or, already in drive n, on to drive n+1 -- 3 round to 0.  LEFT: out. */
static void disk_arrow(int right) {
	struct entry *e = &ents[rows[sel].arg];
	int d = disk_drive();
	if (!right) { if (d >= 0) disk_eject(d); return; }
	int to = 0;
	if (d >= 0) { disk_eject(d); to = (d + 1) & 3; }
	else for (int k = 3; k >= 0; k--) if (!drives[k].data) to = k;
	act_drive = to;
	if (disk_mount(to, e->path)) {
		char m[48]; snprintf(m, sizeof m, "%s IN DRIVE %d", e->name, to); menu_message(m);
	} else menu_message("THAT DISK CANNOT BE READ");
}

/* a file (not a folder) under the bar: what RIGHT and LEFT act on in DISKS */
static int on_file(void) {
	return sel < nrows && rows[sel].kind == R_FILE && !ents[rows[sel].arg].is_dir
	       && (level == L_CARTS || level == L_DISKS || level == L_TAPES);
}

void menu_key(int key, int ch) {
	if (!menu_open) {
		if (key == MK_F12) open_at(L_ROOT);           /* F12 opens on the home page */
		else if (key == MK_F1) open_at(L_CARTS);
		else if (key == MK_F2) open_at(L_DISKS);
		else if (key == MK_F3) open_at(L_TAPES);
		else if (key == MK_F4) open_at(L_SET);
		return;
	}
	/* F12 in the menu closes it, from any page.  With
	 * no BASIC the menu is all there is, so it stays (as on the Nano, where
	 * it opens again at once). */
	if (key == MK_F12) {
		reopen_tapes = 0;
		if (cpu_held) menu_no_basic(); else close_menu();
		return;
	}
	switch (key) {
	case MK_F1: go(L_CARTS, ""); break;
	case MK_F2: go(L_DISKS, ""); break;
	case MK_F3: go(L_TAPES, ""); break;
	case MK_F4: go(L_SET, ""); break;
	case MK_UP: sel = sel > 0 ? sel - 1 : nrows - 1; break;
	case MK_DOWN: sel = sel + 1 < nrows ? sel + 1 : 0; break;
	case MK_PGUP: sel = sel >= VIS ? sel - VIS : 0; break;
	case MK_PGDN: sel = sel + VIS < nrows ? sel + VIS : nrows - 1; break;
	case MK_ENTER: activate(); break;
	case MK_ESC:
		if (level == L_ROOT) { close_menu(); reopen_tapes = 0; break; }
		if (*sub) {                            /* up one folder */
			char *sl = strrchr(sub, '/');
			char was[256]; snprintf(was, sizeof was, "%s", sl ? sl + 1 : sub);
			if (sl) *sl = 0; else sub[0] = 0;
			char keep[512]; snprintf(keep, sizeof keep, "%s", sub);
			go(level, keep);
			for (int i = first_file; i < nrows; i++)
				if (!strcmp(base_of(ents[rows[i].arg].path), was)) sel = i;
		} else {
			int was = level;
			go(L_ROOT, "");
			for (int i = 0; i < nrows; i++) if (rows[i].kind == R_CAT && rows[i].arg == was) sel = i;
		}
		break;
	case MK_RIGHT:
		if (rows[sel].kind == R_DRIVE) act_drive = (act_drive + 1) & 3;
		else if (rows[sel].kind == R_SETTING) setting_step(rows[sel].arg);
		else if (level == L_DISKS && on_file()) disk_arrow(1);
		break;
	case MK_LEFT:
		if (rows[sel].kind == R_DRIVE) disk_eject(act_drive);   /* the drive shown */
		else if (level == L_DISKS && on_file()) disk_arrow(0);
		break;
	case MK_F6: if (level == L_TAPES) tape_rewind(); break;
	case MK_F8: if (level == L_TAPES) tape_wind_end(); break;
	}
	if (menu_open && msg_sticky && !cpu_held) { msg_sticky = 0; msg[0] = 0; }
}
