/* emu.h -- the CoCo Nano emulator's shared state.
 *
 * machine.c   the CoCo 2 itself: 6809 (XRoar's), SAM, PIAs, VDG, sound,
 *             WD1793, tape, printer, extended memory
 * card.c      the SD card: a folder in the Nano's layout, its catalogue, the
 *             ROM rules, COCO2.CFG, making and renaming files
 * menu.c      the F12 menu, as the Nano draws it
 * fujinet.c   the FujiNet on the bit-banger: DriveWire to FujiNet-PC over TCP
 * keys.c      the USB keyboard, as the Nano's Pico bridge turns it into the
 *             CoCo's matrix
 * main.c      the window, the sound card, the keyboard and gamepads
 */
#ifndef EMU_H
#define EMU_H
#include <stdint.h>
#include <stdio.h>

#define EMU_VERSION "1.0"

/* ---- the picture: the Nano's HDMI raster, 720 wide, 480 or 576 high ----- */
#define FB_W 720
#define FB_H 576
extern uint32_t fb[FB_W * FB_H];        /* 0x00RRGGBB */
extern int fb_h;                          /* 480 (NTSC) or 576 (PAL) */

/* ---- which machine ------------------------------------------------------ */
enum { M_COCO2, M_COCO3, NMACHINE };
extern int machine;
extern const char *MACHINE_NAME[NMACHINE];

/* ---- settings: the Nano's settings word, bit for bit (menu.v) ----------- */
#define SET_ARTIFACT(s) ((s) & 3)         /* 0 off, 1 phase A, 2 phase B */
#define SET_ASPECT169   (1 << 2)
#define SET_T1          (1 << 3)           /* on a CoCo 3: MONITOR composite */
#define SET_PAL         (1 << 4)
#define SET_KBD_PC      (1 << 5)
#define SET_HDMI_MUTE   (1 << 6)
#define SET_DVI         (1 << 13)
/* bits 15:14 were SPEED POKE, removed 2026-11-30: masked off by SET_KEEP */
#define SET_KEEP        0x207F            /* bits the Nano keeps from a card */
#define SET_DEFAULT     0x0001
extern unsigned settings;

/* ---- machine.c ----------------------------------------------------------- */
extern uint8_t ram[65536];
extern uint8_t basic_rom[16384];          /* $8000-$BFFF */
extern int     basic_lo, basic_hi;        /* $A000 half (Color BASIC), $8000 half */
extern uint8_t cart_rom[32768];           /* the cartridge window, $C000 (32K on a CoCo 3) */
extern int     cart_size;                 /* 0 none, 8192, 16384 or 32768 */
extern uint8_t coco3_rom[32768];          /* the CoCo 3's internal ROM */
extern uint8_t keys[8];                   /* the matrix: bit r of keys[c], row r column c */
extern int     joy[4], fire_btn;          /* sticks 0-63; buttons bit 0 right, 1 left */
extern int     volume;                    /* 0-10 */
extern int     muted;
extern int     cpu_held;                  /* no BASIC: the CPU is held in reset */
extern unsigned long long cycles;         /* CPU cycles at 0.8969 MHz */

void m_init(void);
void m_reset(int cold);                   /* the reset line; cold clears the warm-start flag */
void m_run_field(void);                   /* one video field: run, draw, sound */
int  m_field_hz_x100(void);               /* fields a second x 100 */
int  m_audio_take(int16_t *out, int max); /* the samples made since last time */
uint8_t m_peek(uint16_t a);               /* a byte as the CPU sees it (for the tests) */

#define AUDIO_RATE 48000

/* disks: four drives */
struct drive {
	char     path[1024];
	uint8_t *data;
	long     size, hdr;                   /* JVC header bytes, then sectors */
	int      tracks;
};
extern struct drive drives[4];
int  disk_mount(int d, const char *path);
void disk_eject(int d);

/* the tape deck */
int  tape_mount(const char *path);        /* at its beginning */
void tape_unmount(void);
void tape_rewind(void);                   /* F6 */
void tape_wind_end(void);                 /* F8: past the last recording */
int  tape_where(void);                    /* 0 none, 1 at its start, 2 between, 3 at the end */
const char *tape_path(void);
void tape_set_path(const char *p);        /* the file was renamed */
void tape_flush(void);                    /* a recording to the file */
int  tape_recordable(const char *name);
extern void (*tape_renamed_hook)(void);   /* a BLANKn became TAPEnn */

/* the printer */
void printer_flush(void);

/* ---- fujinet.c: the REV 7 board's FujiNet, on the bit-banger --------------- */
extern int  fuji_on;                      /* the FujiNet edition: PA1/PB0 to FujiNet, no printer */
extern char fuji_host[256];               /* FujiNet-PC (or a DriveWire server), TCP */
extern int  fuji_port;                    /* 65504 */
extern int  fuji_baud;                    /* 0: 57,600 on the CoCo 2, 115,200 on the CoCo 3 */
void fuji_enable(int on);
void fuji_tx(int level, unsigned long long hc);   /* PA1 as the line has it, 1 mark */
int  fuji_rx(unsigned long long hc);              /* PB0, 1 mark */
void fuji_field(unsigned long long hc);
void fuji_line(unsigned long long hc);
const char *fuji_status(void);            /* OFF, CONNECTED, NO SERVER ... */
int  fuji_set_host(const char *hostport);  /* HOST, HOST:PORT or [V6]:PORT; 0 if bad */
extern int state_fujinet;                 /* FujiNet on when last used */

/* ---- nanolink.c: the NanoLink edition's Becker port ------------------------ */
extern int  nl_on;                        /* $FF41-$FF42 to a DriveWire server, TCP */
extern char nl_host[256];
extern int  nl_port;                      /* 65504 */
extern unsigned nl_lost;                  /* bytes the 256-byte FIFO had no room for */
void nl_enable(int on);
int  nl_set_host(const char *hostport);   /* HOST, HOST:PORT or [V6]:PORT; 0 if bad */
uint8_t nl_read(uint16_t a, unsigned long long hc);   /* $FF41 or $FF42 */
void nl_write(uint8_t v, unsigned long long hc);      /* $FF42 */
void nl_field(unsigned long long hc);
const char *nl_status(void);

/* ---- card.c ------------------------------------------------------------- */
enum { CAT_CARTS, CAT_DISKS, CAT_TAPES, CAT_ROMS, CAT_CUSTOM, NCAT };
struct entry {
	char name[13];                        /* as the menu shows it: NAME.EXT, 8.3 */
	char base[9], ext[4];
	char path[1024];
	int  is_dir;
};
#define MAX_ENTRIES 128
extern char card_root[1024];
extern char card_ok;

int  card_open(const char *root);
int  card_list(int cat, const char *sub, struct entry *out, int max);   /* sub: "" or "A" or "A/B" */
int  card_folder(int cat, const char *sub, char *out, int len);         /* that folder's path */
int  card_build_machine(const char *set);  /* "" for /ROMS: loads the BASIC and disk ROM */
int  card_load_rom_file(const char *path); /* one ROM, by the rules, this session */
int  card_load_cart(const char *path);
void card_disk_rom_back(void);            /* the machine's own disk ROM into the window */
int  card_new_disk(const char *dir, char *made, int made_len);
int  card_rename(const char *path, const char *newbase, char *newpath, int len);
void card_save_settings(void);
int  card_prints_dir(char *out, int len);
extern char rom_set[64];                  /* the ROM set in use, "" for STANDARD */
int  card_detect_machine(void);           /* from the card's settings file and contents */
void machine_select(int m);               /* let the old machine go, build the new one */
extern int state_machine;                 /* the machine last used, -1 none */

/* the emulator's own remembered state */
void state_load(void);
void state_save(void);
extern char state_card[1024], state_tape[1024];

/* ---- menu.c ------------------------------------------------------------- */
extern int menu_open;
void menu_init(void);
void menu_key(int key, int ch);           /* MK_ codes below; ch a typed letter for renames */
void menu_draw(void);
void menu_message(const char *s);

/* record.c: Ctrl-R, the screen and sound to an MP4 */
int  rec_on(void);
int  rec_start(int dvi, int wide, char *err, int errlen);
void rec_field(const int16_t *samples, int n);
void rec_stop(void);
void rec_set_dir(const char *dir);     /* where recordings go ("" the default) */
void menu_volume_shown(void);
void menu_no_basic(void);                 /* opens on ROM SETS, says so */
void menu_card_missing(void);             /* opens on SETTINGS > SD CARD FOLDER, says so */
void menu_card_chosen(const char *path);  /* the folder dialog's answer, "" if cancelled */
enum { MK_F12 = 1, MK_UP, MK_DOWN, MK_LEFT, MK_RIGHT, MK_ENTER, MK_ESC, MK_BACKSPACE,
       MK_PGUP, MK_PGDN, MK_F1, MK_F2, MK_F3, MK_F4, MK_F6, MK_F8, MK_CHAR };

/* ---- keys.c -------------------------------------------------------------- */
void keys_down(int usage, int shift, unsigned ms);   /* HID usage = SDL scancode */
void keys_up(int usage);
void keys_shift(int down);                /* the Shift key, held or not */
void keys_tick(unsigned ms);              /* the matrix from the strokes */
void keys_clear(void);

/* ---- main.c -------------------------------------------------------------- */
void emu_quit(void);
const char *emu_choose_folder(const char *title);   /* a folder dialog, or NULL */
int  emu_fullscreen(void);
void emu_set_fullscreen(int on);
int  emu_choose_start(const char *title, const char *start);   /* the same, in the background */
int  emu_have_chooser(void);

#endif
