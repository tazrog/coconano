/* main.c -- the CoCo Nano emulator's window, sound, keyboard and gamepads.
 *
 *   coconano-emu [CARD-FOLDER] [--choose-card] [--fullscreen] [--coco2|--coco3]
 *
 * With no folder it opens the card used last, or asks for one.
 *
 * Keys, as on the Nano: F12 the menu; F1-F4 (or Super for DISKS, and Tab in
 * COCO NATURAL for SETTINGS) straight to CARTS, DISKS, TAPES, SETTINGS; F6 and
 * F8 rewind and wind the tape in TAPES; Page Up/Down; F9 mute, F10/F11
 * volume; Home is CLEAR, Escape is BREAK.  The emulator's own: F5 is the
 * reset button (tap: warm, hold a second: cold), F7 full screen.
 *
 * For testing, --script FILE runs a list of "FIELD COMMAND ..." lines:
 * key NAME, keydown NAME, keyup NAME, text "...", shot FILE.ppm, screen,
 * dump ADDR LEN, coldreset (F5 held), quit.  Names are SDL's key names (F12, Down, Return ...).
 *
 * Ctrl-R records the screen and the sound to an MP4 (record.c), and stops.
 */
#include <SDL.h>
#include <SDL_syswm.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <sys/stat.h>
#include "emu.h"

static SDL_Window *win;
static SDL_Renderer *ren;
static SDL_Texture *tex;
static SDL_AudioDeviceID adev;
static int quit_now, fullscreen;
static unsigned long field_no;

void emu_quit(void) { quit_now = 1; }

/* ---- choosing the SD card folder: zenity's folder dialog -------------------- */
static void shell_quote(char *out, int len, const char *s) {   /* 'it'\''s' */
	int k = 0;
	if (k < len - 1) out[k++] = '\'';
	for (; *s && k < len - 6; s++) {
		if (*s == '\'') { memcpy(out + k, "'\\''", 4); k += 4; }
		else out[k++] = *s;
	}
	out[k++] = '\''; out[k] = 0;
}
static void chooser_command(char *cmd, int len, const char *title, const char *start) {
	char t[512], f[2200], attach[64] = "";
	shell_quote(t, sizeof t, title);
	char sdir[1100]; snprintf(sdir, sizeof sdir, "%s/", start && *start ? start : getenv("HOME") ? getenv("HOME") : "/");
	shell_quote(f, sizeof f, sdir);
	SDL_SysWMinfo wm;                          /* on top of the emulator's window */
	SDL_VERSION(&wm.version);
	if (win && SDL_GetWindowWMInfo(win, &wm) && wm.subsystem == SDL_SYSWM_X11)
		snprintf(attach, sizeof attach, " --modal --attach=%lu", (unsigned long)wm.info.x11.window);
	snprintf(cmd, len, "zenity --file-selection --directory --title=%s --filename=%s%s 2>/dev/null", t, f, attach);
}
static int chooser_run(const char *cmd, char *out, int len) {
	FILE *p = popen(cmd, "r");
	if (!p) return 0;
	int ok = fgets(out, len, p) != NULL;
	pclose(p);
	if (!ok) { out[0] = 0; return 0; }
	out[strcspn(out, "\n")] = 0;
	return out[0] != 0;
}
int emu_have_chooser(void) {
	static int have = -1;
	if (have < 0) have = system("command -v zenity > /dev/null 2>&1") == 0;
	return have;
}

/* before the window: wait for it */
const char *emu_choose_folder(const char *title) {
	static char out[1024];
	char cmd[4096];
	if (!emu_have_chooser()) return NULL;
	chooser_command(cmd, sizeof cmd, title, state_card);
	return chooser_run(cmd, out, sizeof out) ? out : NULL;
}

/* from the menu: in the background, so the CoCo keeps running */
static SDL_atomic_t chooser_state;         /* 0 idle, 1 open, 2 answered */
static char chooser_cmd[4096], chooser_out[1024];
static int chooser_thread(void *u) {
	(void)u;
	chooser_run(chooser_cmd, chooser_out, sizeof chooser_out);
	SDL_AtomicSet(&chooser_state, 2);
	return 0;
}
int emu_choose_start(const char *title, const char *start) {
	if (!emu_have_chooser() || SDL_AtomicGet(&chooser_state) != 0) return 0;
	chooser_command(chooser_cmd, sizeof chooser_cmd, title, start);
	chooser_out[0] = 0;
	SDL_AtomicSet(&chooser_state, 1);
	SDL_Thread *t = SDL_CreateThread(chooser_thread, "chooser", NULL);
	if (!t) { SDL_AtomicSet(&chooser_state, 0); return 0; }
	SDL_DetachThread(t);
	return 1;
}
static void chooser_poll(void) {
	if (SDL_AtomicGet(&chooser_state) != 2) return;
	SDL_AtomicSet(&chooser_state, 0);
	menu_card_chosen(chooser_out);             /* "" when it was cancelled */
}

/* ---- keyboard routing ------------------------------------------------------ */
static int f5_down, f5_fired; static unsigned f5_at;

static int menu_code(SDL_Scancode s) {
	switch (s) {
	case SDL_SCANCODE_UP: return MK_UP;       case SDL_SCANCODE_DOWN: return MK_DOWN;
	case SDL_SCANCODE_LEFT: return MK_LEFT;   case SDL_SCANCODE_RIGHT: return MK_RIGHT;
	case SDL_SCANCODE_RETURN: case SDL_SCANCODE_KP_ENTER: return MK_ENTER;
	case SDL_SCANCODE_ESCAPE: return MK_ESC;  case SDL_SCANCODE_BACKSPACE: return MK_BACKSPACE;
	case SDL_SCANCODE_PAGEUP: return MK_PGUP; case SDL_SCANCODE_PAGEDOWN: return MK_PGDN;
	case SDL_SCANCODE_F6: return MK_F6;       case SDL_SCANCODE_F8: return MK_F8;
	default: return 0;
	}
}
static int scan_char(SDL_Scancode s) {
	if (s >= SDL_SCANCODE_A && s <= SDL_SCANCODE_Z) return 'A' + (s - SDL_SCANCODE_A);
	if (s >= SDL_SCANCODE_1 && s <= SDL_SCANCODE_9) return '1' + (s - SDL_SCANCODE_1);
	if (s == SDL_SCANCODE_0) return '0';
	return 0;
}

/* the keyboard's clock is the CoCo's: strokes are held 40 ms of its time */
static unsigned emu_ms(void) { return (unsigned)(cycles * 1000 / 896900); }

/* the reset button: Pause on every machine, and F5 on a CoCo 2 (on a CoCo 3 F5
   is CARTS, as on the board) */
static int is_reset_key(SDL_Scancode s) {
	return s == SDL_SCANCODE_PAUSE || (s == SDL_SCANCODE_F5 && machine == M_COCO2);
}
/* the modifiers held, as a HID bitmap (b0 LCtrl, b1 LShift, b2 LAlt, b3 LGui,
   b4-b7 the same on the right), kept from the key events themselves: the
   same for a real keyboard and for a --script */
static int mods_held;
static void track_mods(SDL_Scancode s, int down) {
	if (s >= SDL_SCANCODE_LCTRL && s <= SDL_SCANCODE_RGUI) {
		int bit = 1 << (s - SDL_SCANCODE_LCTRL);
		if (down) mods_held |= bit; else mods_held &= ~bit;
	}
}

static void set_title(void);
static void toggle_recording(void) {
	if (rec_on()) {
		rec_stop();
		menu_message("RECORDING SAVED");
	} else {
		char err[128];
		if (rec_start(!menu_open && (settings & SET_DVI), (settings & SET_ASPECT169) != 0, err, sizeof err))
			menu_message("RECORDING - CTRL-R STOPS");
		else { menu_message(err); fprintf(stderr, "coconano-emu: %s\n", err); }
	}
	set_title();
}

static void key_event(SDL_Scancode s, int down, int repeat, int shift) {
	unsigned now = emu_ms();
	int natural = !(settings & SET_KBD_PC), c3 = machine == M_COCO3;
	track_mods(s, down);
	if (is_reset_key(s)) {
		if (down && !repeat) { f5_down = 1; f5_fired = 0; f5_at = SDL_GetTicks(); }
		else if (!down) {
			if (f5_down && !f5_fired) {         /* a tap: warm */
				int was = cpu_held;
				if (was) card_build_machine(rom_set);   /* nothing to run: look on the card again */
				m_reset(0);
				if (cpu_held) menu_no_basic(); else if (was) menu_open = 0;
			}
			f5_down = 0;
		}
		return;
	}
	/* Ctrl-R: record the screen and sound, or stop (the CoCo 3's CTRL-R is lost) */
	if (s == SDL_SCANCODE_R && (mods_held & 0x11)) {
		if (down && !repeat) toggle_recording();
		return;
	}
	/* the emulator's menu: F12 (or Ctrl+F12) */
	if (s == SDL_SCANCODE_F12 && down && !repeat) {
		int was = menu_open;
		menu_key(MK_F12, 0);
		if (menu_open && !was) keys_clear();
		return;
	}
	if (s == SDL_SCANCODE_LSHIFT || s == SDL_SCANCODE_RSHIFT) { keys_shift(shift); return; }
	if (down && !repeat) {   /* the Nano's own keys */
		int was = menu_open;
		switch (s) {
		case SDL_SCANCODE_F1: if (c3) goto other; menu_key(MK_F1, 0); break;
		case SDL_SCANCODE_F5: menu_key(MK_F1, 0); break;          /* (a CoCo 3's CARTS) */
		case SDL_SCANCODE_F2: if (c3) goto other; menu_key(MK_F2, 0); break;
		case SDL_SCANCODE_LGUI: case SDL_SCANCODE_RGUI: menu_key(MK_F2, 0); break;
		case SDL_SCANCODE_F6: if (c3 && !menu_open) menu_key(MK_F2, 0); else goto other; break;
		case SDL_SCANCODE_F3: menu_key(MK_F3, 0); break;
		case SDL_SCANCODE_F4: menu_key(MK_F4, 0); break;
		case SDL_SCANCODE_TAB: if (natural) menu_key(MK_F4, 0); else goto coco; break;
		case SDL_SCANCODE_F9: muted = !muted; menu_volume_shown(); break;
		case SDL_SCANCODE_F10: muted = 0; if (volume > 0) volume--; menu_volume_shown(); break;
		case SDL_SCANCODE_F11: muted = 0; if (volume < 10) volume++; menu_volume_shown(); break;
		case SDL_SCANCODE_F7: emu_set_fullscreen(!fullscreen); break;
		default: goto other;
		}
		if (menu_open && !was) keys_clear();
		return;
	}
other:
	if (menu_open) {
		if (!down) return;
		int k = menu_code(s);
		if (k) menu_key(k, 0);
		else if (!repeat && scan_char(s)) menu_key(MK_CHAR, scan_char(s));
		return;
	}
coco:
	if (repeat) return;
	if (down) keys_down(s, shift, now); else keys_up(s);
}

int emu_fullscreen(void) { return fullscreen; }
void emu_set_fullscreen(int on) {
	fullscreen = on;
	if (win) SDL_SetWindowFullscreen(win, fullscreen ? SDL_WINDOW_FULLSCREEN_DESKTOP : 0);
}

/* ---- gamepads: the first is the right joystick, the second the left -------- */
static SDL_GameController *pads[2];
static void pads_read(void) {
	int np = (pads[0] != NULL) + (pads[1] != NULL);
	int fb_bits = 0;
	for (int i = 0; i < 2; i++) {
		SDL_GameController *c = pads[i];
		if (!c) continue;
		int ax = SDL_GameControllerGetAxis(c, SDL_CONTROLLER_AXIS_LEFTX);
		int ay = SDL_GameControllerGetAxis(c, SDL_CONTROLLER_AXIS_LEFTY);
		int x = (ax + 32768) * 64 / 65536, y = (ay + 32768) * 64 / 65536;
		if (SDL_GameControllerGetButton(c, SDL_CONTROLLER_BUTTON_DPAD_LEFT)) x = 0;
		if (SDL_GameControllerGetButton(c, SDL_CONTROLLER_BUTTON_DPAD_RIGHT)) x = 63;
		if (SDL_GameControllerGetButton(c, SDL_CONTROLLER_BUTTON_DPAD_UP)) y = 0;
		if (SDL_GameControllerGetButton(c, SDL_CONTROLLER_BUTTON_DPAD_DOWN)) y = 63;
		int port = (i == 0 || pads[0] == NULL) ? 0 : 1;
		joy[port * 2] = x > 63 ? 63 : x; joy[port * 2 + 1] = y > 63 ? 63 : y;
		if (np == 1) {                          /* one pad: its second stick is the left port */
			int rx = SDL_GameControllerGetAxis(c, SDL_CONTROLLER_AXIS_RIGHTX);
			int ry = SDL_GameControllerGetAxis(c, SDL_CONTROLLER_AXIS_RIGHTY);
			joy[2] = (rx + 32768) * 64 / 65536; joy[3] = (ry + 32768) * 64 / 65536;
			if (joy[2] > 63) joy[2] = 63;
			if (joy[3] > 63) joy[3] = 63;
		}
		for (int b = 0; b < SDL_CONTROLLER_BUTTON_MAX; b++) {
			if (b >= SDL_CONTROLLER_BUTTON_DPAD_UP && b <= SDL_CONTROLLER_BUTTON_DPAD_RIGHT) continue;
			if (SDL_GameControllerGetButton(c, b)) fb_bits |= 1 << port;
		}
	}
	if (np) fire_btn = fb_bits;
}

/* ---- the test script --------------------------------------------------------- */
struct sev { unsigned long field; int kind; int sc, shift; char arg[256]; };
static struct sev *sevs; static int nsev, sev_at, sev_cap;
enum { E_DOWN, E_UP, E_SHOT, E_SCREEN, E_DUMP, E_QUIT, E_WAV, E_COLD };
static FILE *wav_out;
static void sev_add(unsigned long f, int kind, int sc, int shift, const char *arg) {
	if (nsev == sev_cap) { sev_cap = sev_cap ? sev_cap * 2 : 256; sevs = realloc(sevs, sev_cap * sizeof *sevs); }
	sevs[nsev++] = (struct sev){f, kind, sc, shift, ""};
	if (arg) snprintf(sevs[nsev - 1].arg, sizeof sevs[0].arg, "%s", arg);
}
static int sev_cmp(const void *a, const void *b) {
	const struct sev *x = a, *y = b;
	return x->field < y->field ? -1 : x->field > y->field ? 1 : (x < y ? -1 : 1);
}
/* a character as a US PC keyboard types it -- in COCO NATURAL, where each
   key is the CoCo key in its place, as a CoCo types it */
static int char_scan(int c, int *shift) {
	static const char *sh = "~!@#$%^&*()_+{}|:\"<>?", *pl = "`1234567890-=[]\\;',./";
	static const struct { char c, key, sh; } NAT[] = {
		{'!','1',1},{'"','2',1},{'#','3',1},{'$','4',1},{'%','5',1},{'&','6',1},{'\'','7',1},
		{'(','8',1},{')','9',1},{':','\'',0},{'*','\'',1},{';',';',0},{'+',';',1},{',',',',0},
		{'<',',',1},{'-','-',0},{'=','-',1},{'.','.',0},{'>','.',1},{'/','/',0},{'?','/',1},{'@','`',0},
	};
	*shift = 0;
	if (!(settings & SET_KBD_PC))
		for (unsigned i = 0; i < sizeof NAT / sizeof *NAT; i++)
			if (NAT[i].c == c) {
				char k[2] = {NAT[i].key, 0};
				*shift = NAT[i].sh;
				return SDL_GetScancodeFromName(k);
			}
	if (c >= 'a' && c <= 'z') return SDL_SCANCODE_A + c - 'a';
	if (c >= 'A' && c <= 'Z') return SDL_SCANCODE_A + c - 'A';
	if (c == ' ') return SDL_SCANCODE_SPACE;
	if (c == '\n' || c == '\r') return SDL_SCANCODE_RETURN;
	const char *p = strchr(pl, c);
	if (!p) { p = strchr(sh, c); if (p) { *shift = 1; c = pl[p - sh]; p = strchr(pl, c); } }
	if (!p) return 0;
	char k[2] = {(char)c, 0};
	return SDL_GetScancodeFromName(c == '`' ? "`" : k);
}
static void load_script(const char *fn) {
	FILE *f = fopen(fn, "r");
	if (!f) { perror(fn); exit(2); }
	char ln[512];
	while (fgets(ln, sizeof ln, f)) {
		ln[strcspn(ln, "\n")] = 0;
		unsigned long fr; char cmd[32]; int off = 0;
		if (sscanf(ln, "%lu %31s %n", &fr, cmd, &off) < 2) continue;
		char *a = ln + off;
		if (!strcmp(cmd, "key") || !strcmp(cmd, "keydown") || !strcmp(cmd, "keyup")) {
			SDL_Scancode s = SDL_GetScancodeFromName(a);
			if (s == SDL_SCANCODE_UNKNOWN) { fprintf(stderr, "script: no key %s\n", a); continue; }
			if (strcmp(cmd, "keyup")) sev_add(fr, E_DOWN, s, 0, NULL);
			if (strcmp(cmd, "keydown")) sev_add(fr + (strcmp(cmd, "key") ? 0 : 3), E_UP, s, 0, NULL);
		} else if (!strcmp(cmd, "text")) {
			char *q = a; if (*q == '"') q++;
			size_t l = strlen(q); if (l && q[l - 1] == '"') q[--l] = 0;
			static unsigned long text_end;     /* a line never starts before the last is typed */
			unsigned long t = fr > text_end ? fr : text_end;
			for (size_t i = 0; i < l; i++) {
				int c = q[i], sh;
				if (c == '\\' && q[i + 1] == 'r') { c = '\r'; i++; }
				int s = char_scan(c, &sh);
				if (!s) continue;
				sev_add(t, E_DOWN, s, sh, NULL); sev_add(t + 3, E_UP, s, sh, NULL);
				t += c == '\r' ? 30 : 6;
			}
			text_end = t + 30;
		} else if (!strcmp(cmd, "shot")) sev_add(fr, E_SHOT, 0, 0, a);
		else if (!strcmp(cmd, "screen")) sev_add(fr, E_SCREEN, 0, 0, NULL);
		else if (!strcmp(cmd, "dump")) sev_add(fr, E_DUMP, 0, 0, a);
		else if (!strcmp(cmd, "quit")) sev_add(fr, E_QUIT, 0, 0, NULL);
		else if (!strcmp(cmd, "wav")) sev_add(fr, E_WAV, 0, 0, a);
		else if (!strcmp(cmd, "coldreset")) sev_add(fr, E_COLD, 0, 0, NULL);   /* F5 held */
	}
	fclose(f);
	qsort(sevs, nsev, sizeof *sevs, sev_cmp);
}
static void shot(const char *fn) {
	FILE *f = fopen(fn, "wb");
	if (!f) { perror(fn); return; }
	fprintf(f, "P6\n%d %d\n255\n", FB_W, fb_h);
	for (int i = 0; i < FB_W * fb_h; i++) { uint8_t c[3] = {fb[i] >> 16, fb[i] >> 8, fb[i]}; fwrite(c, 1, 3, f); }
	fclose(f);
}
static void print_screen(void) {
	for (int r = 0; r < 16; r++) {
		putchar('|');
		for (int c = 0; c < 32; c++) {
			uint8_t v = m_peek(0x400 + r * 32 + c); int ch;
			if (v & 0x80) ch = '#';
			else { ch = v & 0x3f; if (ch < 0x20) ch += 0x40; if (!(v & 0x40) && isalpha(ch)) ch = tolower(ch); }
			putchar(ch);
		}
		puts("|");
	}
	fflush(stdout);
}
static void run_script(void) {
	while (sev_at < nsev && sevs[sev_at].field <= field_no) {
		struct sev *e = &sevs[sev_at++];
		switch (e->kind) {
		case E_DOWN:
			if (e->shift) key_event(SDL_SCANCODE_LSHIFT, 1, 0, 1);
			key_event(e->sc, 1, 0, e->shift);
			break;
		case E_UP:
			key_event(e->sc, 0, 0, e->shift);
			if (e->shift) key_event(SDL_SCANCODE_LSHIFT, 0, 0, 0);
			break;
		case E_SHOT: shot(e->arg); break;
		case E_SCREEN: print_screen(); break;
		case E_DUMP: {
			unsigned a = 0, l = 0; sscanf(e->arg, "%x %x", &a, &l);
			printf("%04x:", a);
			for (unsigned i = 0; i < l; i++) printf(" %02x", ram[(a + i) & 0xffff]);
			putchar('\n'); fflush(stdout);
			break; }
		case E_QUIT: quit_now = 1; break;
		case E_WAV: wav_out = fopen(e->arg, "wb"); break;   /* raw 16-bit 48 kHz mono from here on */
		case E_COLD: m_reset(1); break;            /* F5 held, whatever the PC's speed */
		}
	}
}

/* ---- the picture on the window ------------------------------------------------ */
static void present(void) {
	SDL_Rect src = {0, 0, FB_W, fb_h};
	if (!menu_open && (settings & SET_DVI)) src = (SDL_Rect){40, 0, 640, fb_h};   /* PC MONITOR: 640 wide */
	SDL_UpdateTexture(tex, &(SDL_Rect){0, 0, FB_W, fb_h}, fb, FB_W * 4);
	int ww, wh;
	SDL_GetRendererOutputSize(ren, &ww, &wh);
	double aspect = ((settings & SET_ASPECT169) && !(settings & SET_DVI)) ? 16.0 / 9 : 4.0 / 3;
	int dw = ww, dh = (int)(ww / aspect);
	if (dh > wh) { dh = wh; dw = (int)(wh * aspect); }
	SDL_Rect dst = {(ww - dw) / 2, (wh - dh) / 2, dw, dh};
	SDL_SetRenderDrawColor(ren, 0, 0, 0, 255);
	SDL_RenderClear(ren);
	SDL_RenderCopy(ren, tex, &src, &dst);
	if (rec_on() && (SDL_GetTicks() / 500) % 2 == 0) {    /* recording: a red dot, not in the video */
		int r = dh / 40 > 6 ? dh / 40 : 6;
		SDL_SetRenderDrawColor(ren, 230, 30, 40, 255);
		SDL_RenderFillRect(ren, &(SDL_Rect){dst.x + dw - 3 * r, dst.y + 2 * r, r, r});
	}
	SDL_RenderPresent(ren);
}

static void set_title(void) {
	char t[1200];
	const char *b = strrchr(card_root, '/');
	snprintf(t, sizeof t, "%sCoCo Nano Emulator - %s - %s", rec_on() ? "\xE2\x97\x8F REC - " : "",
	         machine == M_COCO3 ? "CoCo 3" : "CoCo 2",
	         card_ok ? (b ? b + 1 : card_root) : "no card");
	SDL_SetWindowTitle(win, t);
}

static void default_card(char *out, int len) {
	const char *h = getenv("HOME");
	snprintf(out, len, "%s/CoCo Nano card", h ? h : ".");
	mkdir(out, 0755);
	const char *sub[] = {"CARTS", "DISKS", "TAPES", "ROMS", "CUSTOM", "PRINTS"};
	for (int i = 0; i < 6; i++) { char p[1200]; snprintf(p, sizeof p, "%s/%s", out, sub[i]); mkdir(p, 0755); }
}

int main(int argc, char **argv) {
	const char *card = NULL, *script = NULL;
	int choose = 0, force = -1, fuji_arg = -1, fuji_host_arg = 0, nl_arg = 0;
	char fuji_host_cmd[300] = "";
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--choose-card")) choose = 1;
		else if (!strcmp(argv[i], "--fullscreen")) fullscreen = 1;
		else if (!strcmp(argv[i], "--script") && i + 1 < argc) script = argv[++i];
		else if (!strcmp(argv[i], "--videos") && i + 1 < argc) rec_set_dir(argv[++i]);
		else if (!strcmp(argv[i], "--coco2")) force = M_COCO2;
		else if (!strcmp(argv[i], "--coco3")) force = M_COCO3;
		else if (!strcmp(argv[i], "--fujinet")) fuji_arg = 1;
		else if (!strncmp(argv[i], "--fujinet=", 10)) {
			fuji_arg = 1;
			if (!fuji_set_host(argv[i] + 10)) { fprintf(stderr, "coconano-emu: --fujinet=HOST[:PORT], not %s\n", argv[i] + 10); return 1; }
			fuji_host_arg = 1; snprintf(fuji_host_cmd, sizeof fuji_host_cmd, "%s", argv[i] + 10);
		} else if (!strcmp(argv[i], "--no-fujinet")) fuji_arg = 0;
		else if (!strncmp(argv[i], "--fujinet-baud=", 15)) fuji_baud = atoi(argv[i] + 15);
		else if (!strcmp(argv[i], "--nanolink")) nl_arg = 1;
		else if (!strncmp(argv[i], "--nanolink=", 11)) {
			nl_arg = 1;
			if (!nl_set_host(argv[i] + 11)) { fprintf(stderr, "coconano-emu: --nanolink=HOST[:PORT], not %s\n", argv[i] + 11); return 1; }
		}
		else if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
			printf("usage: coconano-emu [CARD-FOLDER] [--choose-card] [--fullscreen] [--coco2|--coco3]\n"
			       "                    [--videos DIR]   where Ctrl-R's recordings go\n"
			       "                    [--fujinet[=HOST[:PORT]] | --no-fujinet]\n"
			       "                    FujiNet on the bit-banger: DriveWire to FujiNet-PC,\n"
			       "                    localhost:65504 unless given (remembered)\n"
			       "                    [--nanolink[=HOST[:PORT]]]\n"
			       "                    the NanoLink edition's Becker port ($FF41-$FF42):\n"
			       "                    DriveWire to pyDriveWire, localhost:65504 unless given\n"
			       "  F12 menu, F5 reset (hold: cold), F7 full screen, F9-F11 volume,\n"
			       "  Ctrl-R record the screen to ~/Videos/CoCo Nano\n");
			return 0;
		} else if (argv[i][0] != '-') card = argv[i];
	}
	if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMECONTROLLER) < 0) {
		fprintf(stderr, "coconano-emu: %s\n", SDL_GetError());
		return 1;
	}
	state_load();
	if (fuji_host_arg) fuji_set_host(fuji_host_cmd);    /* the command line over the remembered */
	fuji_enable(fuji_arg >= 0 ? fuji_arg : state_fujinet);
	nl_enable(nl_arg);
	char def[1024];
	if (!card && !choose && state_card[0]) card = state_card;
	if (!card || choose) card = emu_choose_folder("Choose the CoCo Nano SD card folder (it holds ROMS, CARTS, DISKS ...)");
	if (!card) { default_card(def, sizeof def); card = def; }
	card_open(card);                           /* (a folder that has gone: the menu says so) */

	SDL_SetHint(SDL_HINT_RENDER_SCALE_QUALITY, "1");
	win = SDL_CreateWindow("CoCo Nano Emulator", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
	                       960, 720, SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI
	                       | (fullscreen ? SDL_WINDOW_FULLSCREEN_DESKTOP : 0));
	ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
	if (!ren) ren = SDL_CreateRenderer(win, -1, 0);
	tex = SDL_CreateTexture(ren, SDL_PIXELFORMAT_RGB888, SDL_TEXTUREACCESS_STREAMING, FB_W, FB_H);
	SDL_AudioSpec want = {0}, have;
	want.freq = AUDIO_RATE; want.format = AUDIO_S16SYS; want.channels = 1; want.samples = 512;
	adev = SDL_OpenAudioDevice(NULL, 0, &want, &have, 0);
	if (adev) SDL_PauseAudioDevice(adev, 0);
	set_title();

	m_init();
	menu_init();
	/* the machine: as last time on this card, or as the card says */
	int same = state_machine >= 0 && state_machine < NMACHINE && !strcmp(state_card, card_root);
	machine_select(force >= 0 ? force : same ? state_machine : card_detect_machine());
	set_title();
	if (state_tape[0] && !strncmp(state_tape, card_root, strlen(card_root))) tape_mount(state_tape);
	if (!card_ok) menu_card_missing();
	else if (cpu_held) menu_no_basic();
	if (card_ok) state_save();
	if (script) load_script(script);

	Uint64 pf = SDL_GetPerformanceFrequency(), next = SDL_GetPerformanceCounter();
	static int16_t sbuf[8192];
	while (!quit_now) {
		SDL_Event ev;
		while (SDL_PollEvent(&ev)) {
			switch (ev.type) {
			case SDL_QUIT: quit_now = 1; break;
			case SDL_KEYDOWN: case SDL_KEYUP:
				key_event(ev.key.keysym.scancode, ev.type == SDL_KEYDOWN, ev.key.repeat,
				          (SDL_GetModState() & KMOD_SHIFT) != 0);
				break;
			case SDL_CONTROLLERDEVICEADDED:
				for (int i = 0; i < 2; i++) if (!pads[i]) { pads[i] = SDL_GameControllerOpen(ev.cdevice.which); break; }
				break;
			case SDL_CONTROLLERDEVICEREMOVED:
				for (int i = 0; i < 2; i++)
					if (pads[i] && SDL_JoystickInstanceID(SDL_GameControllerGetJoystick(pads[i])) == ev.cdevice.which) {
						SDL_GameControllerClose(pads[i]); pads[i] = NULL;
						joy[0] = joy[1] = joy[2] = joy[3] = 32; fire_btn = 0;
					}
				break;
			}
		}
		if (script) run_script();
		chooser_poll();
		if (f5_down && !f5_fired && SDL_GetTicks() - f5_at >= 1000) {   /* held: cold */
			if (cpu_held) card_build_machine(rom_set);
			m_reset(1); f5_fired = 1;
			if (cpu_held) menu_no_basic();
		}
		pads_read();
		if (menu_open) memset(keys, 0, 8); else keys_tick(emu_ms());
		int was_held = cpu_held;
		m_run_field();
		if (was_held && !cpu_held) set_title();
		menu_draw();
		present();
		field_no++;
		/* the sound: queued, a few fields ahead at most */
		int n = m_audio_take(sbuf, 8192);
		if (wav_out) fwrite(sbuf, 2, n, wav_out);
		rec_field(sbuf, n);
		if (adev) {
			Uint32 q = SDL_GetQueuedAudioSize(adev);
			if (q < AUDIO_RATE * 2 / 6) SDL_QueueAudio(adev, sbuf, n * 2);   /* under 1/6 s queued */
		}
		/* the pace: a field at a time, against the clock (the script runs flat out) */
		if (!script) {
			next += pf * 100 / m_field_hz_x100();
			Uint64 now = SDL_GetPerformanceCounter();
			if (next > now) SDL_Delay((Uint32)((next - now) * 1000 / pf));
			else if (now - next > pf / 5) next = now;
		}
	}
	if (wav_out) fclose(wav_out);
	rec_stop();
	tape_flush();
	printer_flush();
	state_save();
	SDL_Quit();
	return 0;
}
