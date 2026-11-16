# Tang09 memory map

The Tang09 is a 6809 computer on the Tang Nano 20K. It uses the same board as the CoCo 2
Nano, with the same HDMI output, Pico keyboard bridge, joystick sockets, SD sockets and
buttons. Underneath it is a different machine:

| | |
|---|---|
| CPU | MC6809, cycle-exact core, 1.8 / 4.05 / 5.4 / 8.1 MHz (selectable, default 4.05) |
| RAM | **8 MB** SDRAM, all of it reachable through an MMU of eight 8 KB slots |
| Display | **1280 x 720 at 60 Hz** HDMI (CEA VIC 4, 16:9), 256 colours from a 24-bit palette |
| Bitmap | in SDRAM, 8/4/2/1 bits per pixel, pixel size 1/2/4/8: 1280x720 down to 160x90 |
| Text | 160 x 45 (or 80 x 45) cells, 8 x 16 font, 16 colours per cell, hardware scroll and cursor |
| Sprites | 32 hardware sprites, 16 x 16 at 8 bpp (32 x 32 magnified), 64 patterns |
| Blitter | rectangle fill / copy / transparent copy anywhere in the 8 MB |
| Sound | 4 voices (square with duty, saw, triangle, noise) + 8-bit DAC, 48 kHz over HDMI and the audio pin |
| Storage | microSD, FAT32, folders; programs are `.BIN` files |
| OS | TangOS: a terminal with directories, no BASIC, no menu |

---

## 1. The CPU's 64 KB

```
 $0000 +--------------------------------+
       |                                |  slot 0   MMU $FE10   (page 0 at reset)
 $2000 +                                +
       |                                |  slot 1   MMU $FE12   (page 1)
 $4000 +                                +
       |       USER RAM  48 KB          |  slot 2   MMU $FE14   (page 2)
 $6000 +   (SDRAM, through the MMU)     +
       |                                |  slot 3   MMU $FE16   (page 3)
 $8000 +                                +
       |   programs load here;          |  slot 4   MMU $FE18   (page 4)
 $A000 +   raw .BIN files at $1000      +
       |                                |  slot 5   MMU $FE1A   (page 5)
 $C000 +================================+
       |  TangOS ROM  12 KB             |  slots 6-7 when SYS_CTRL.ROMEN = 0
       |  $C000 jump table              |  (pages 6, 7 at reset)
 $F000 +--------------------------------+
       |  TangOS RAM  3.5 KB (on chip)  |
 $FE00 +--------------------------------+
       |  I/O registers  (always here)  |
 $FF00 +--------------------------------+
       |  TangOS direct page (on chip)  |
 $FFF0 +--------------------------------+
       |  CPU vectors (from the ROM)    |
 $FFFF +--------------------------------+
```

| Range | Size | What | Notes |
|---|---|---|---|
| `$0000-$BFFF` | 48 KB | **User RAM** | MMU slots 0-5. TangOS uses none of it. |
| `$C000-$EFFF` | 12 KB | TangOS ROM | Jump table at `$C000`. `$EFF0-$EFFF` hold the vectors. |
| `$F000-$FDFF` | 3.5 KB | TangOS RAM | On chip: sector buffers, command line, history, stack. |
| `$FE00-$FEFF` | 256 | **I/O** | Always present, whatever ROMEN says. |
| `$FF00-$FFEF` | 240 | TangOS direct page | On chip. |
| `$FFF0-$FFFF` | 16 | Vectors | The ROM's `$EFF0-$EFFF`, mirrored. |

With **ROMEN = 0** (`SYS_CTRL` bit 0) everything except the I/O page is RAM through the
MMU. That gives you 63.75 KB of RAM, including the vectors at `$FFF0` in slot 7. TangOS is
then unreachable, so a program that does this owns the machine until reset.

The 6809's direct page is yours. TangOS runs programs with DP = `$00` and keeps its own
variables at `$FFxx`. Every OS call saves and restores DP.

---

## 2. The 8 MB physical map (SDRAM)

The MMU maps each 8 KB slot of the CPU's space to any of 1024 **pages** of 8 KB
(physical address = page x `$2000`). The blitter and the video hardware use physical byte
addresses directly.

| Physical | Pages | Default use |
|---|---|---|
| `$000000-$00BFFF` | 0-5 | The user's 48 KB (slots 0-5 at reset) |
| `$00C000-$00FFFF` | 6-7 | RAM behind the ROM (slots 6-7 when ROMEN = 0) |
| `$010000-$0FFFFF` | 8-127 | Free: about 960 KB for data, levels, sprite sheets |
| `$100000-$1E0FFF` | 128-... | **Frame buffer 0**, the reset value of `VID_BASE` (1280x720x8 = 900 KB) |
| `$200000-$2E0FFF` | 256-... | Frame buffer 1, for double buffering (by convention) |
| `$300000-$7FFFFF` | 384-1023 | Free: 5 MB |

Only the user's pages and the frame buffer address are fixed by the hardware (by reset
values). The rest is convention, and a program can lay it out however it likes. To use
memory beyond 64 KB, map its page into a slot:

```asm
        LDD   #300            ; page 300 = physical $258000
        STD   MMU_SLOT2       ; now at $4000-$5FFF
```

---

## 3. I/O registers, `$FE00-$FEFF`

R = read, W = write. Multi-byte values are big-endian (high byte first, as the 6809 does
with `LDD`/`STD`). Unlisted addresses read `$FF`.

> **Careful with read-modify-write instructions** (`CLR`, `INC`, `DEC`, `COM`, `NEG`, `TST`,
> the shifts) on the three registers that act when read: `VID_DATA`, `KBD_KEY` and
> `SD_DATA`. A 6809 `CLR` reads its address before writing it, so `CLR VID_DATA` moves the
> VRAM address on twice. Use `CLRA` / `STA` instead.

### 3.1 System `$FE00-$FE0F`

| Addr | Name | R/W | |
|---|---|---|---|
| `$FE00` | SYS_ID | R | `$54` ('T') |
| `$FE01` | SYS_VER | R | Hardware version, BCD (`$10` = 1.0) |
| `$FE02` | SYS_CTRL | RW | bit 0 **ROMEN** (1 at reset): TangOS ROM/RAM at `$C000-$FFEF`.<br>bits 2-1 **SPEED**: 00 1.8, 01 4.05 (reset), 10 5.4, 11 8.1 MHz.<br>bit 3 **ROMWE**: the ROM is writable (to load a new TangOS without reflashing).<br>bit 7 (W) write 1: reset the machine. |
| `$FE03` | IRQ_STAT | R / W1C | Pending events. Write 1s to clear. bit 0 VBLANK, 1 TIMER, 2 KEY (a key is queued; this one clears itself), 3 RASTER, 4 BLIT done |
| `$FE04` | IRQ_EN | RW | Which IRQ_STAT bits drive **IRQ** |
| `$FE05` | FIRQ_EN | RW | Which drive **FIRQ** |
| `$FE06-07` | TIMER | RW | Period in microseconds (1-65535), 0 = off. Writing `$FE07` (re)starts it. Sets IRQ_STAT.1 each period. |
| `$FE08-0B` | MS | R | Milliseconds since reset, 32 bits. Reading `$FE08` latches `$FE09-$FE0B`, so `LDA $FE08 / LDD $FE0A` is a consistent reading. |
| `$FE0C` | FRAME | R | Counts frames (60 a second) |
| `$FE0D` | RAM_MB | R | `8` |
| `$FE0E` | BUTTONS | R | bit 7: the board's DISPLAY button is held |

The **NMI** comes from the BREAK buttons (S2 on the Nano, and the board's copy). TangOS
uses it to stop whatever is running and return to the prompt. **RESET** comes from S1, the
panel switch, writing bit 7 of SYS_CTRL, and **Ctrl+Alt+Delete** on the keyboard. A reset
starts TangOS again but does not clear the SDRAM.

### 3.2 MMU `$FE10-$FE1F`

| Addr | Slot | CPU range | Reset |
|---|---|---|---|
| `$FE10-11` | 0 | `$0000-$1FFF` | page 0 |
| `$FE12-13` | 1 | `$2000-$3FFF` | page 1 |
| `$FE14-15` | 2 | `$4000-$5FFF` | page 2 |
| `$FE16-17` | 3 | `$6000-$7FFF` | page 3 |
| `$FE18-19` | 4 | `$8000-$9FFF` | page 4 |
| `$FE1A-1B` | 5 | `$A000-$BFFF` | page 5 |
| `$FE1C-1D` | 6 | `$C000-$DFFF` | page 6 (only seen with ROMEN = 0) |
| `$FE1E-1F` | 7 | `$E000-$FFFF` | page 7 (only seen with ROMEN = 0) |

Each slot holds a 10-bit page number, 0-1023: high byte bits 1-0, then the low byte. A
write takes effect on the next bus cycle.

### 3.3 Video `$FE20-$FE34`

| Addr | Name | R/W | |
|---|---|---|---|
| `$FE20` | VID_MODE | RW | bit 7 **TEXT** on (reset 1), bit 6 **BITMAP** on, bit 5 **SPRITES** on.<br>bits 3-2 depth: 00 8 bpp, 01 4 bpp, 10 2 bpp, 11 1 bpp.<br>bits 1-0 pixel size: 00 1280x720, 01 640x360, 10 320x180, 11 160x90 |
| `$FE21` | VID_CTRL | RW | bit 0 **WIDE**: 80 columns of 16x16 instead of 160 of 8x16.<br>bit 1 **TRANSP**: text background colour 0 is see-through.<br>bit 4 **AUTOATTR** (reset 1): a character written through VID_DATA also writes VID_ATTR to its attribute |
| `$FE22-24` | VID_BASE | RW | Physical address of the bitmap's first line (bits 4-0 ignored). Reset `$100000`. |
| `$FE25-26` | VID_STRIDE | RW | Bytes from one bitmap line to the next (bits 4-0 ignored). Reset 1280. |
| `$FE27` | VID_PALHI | RW | Palette bits above a 4/2/1-bpp pixel: index = PALHI OR pixel |
| `$FE28` | VID_TXTPAL | RW | Palette bits above a text colour: index = TXTPAL OR colour (TangOS: 0) |
| `$FE29` | VID_BACKDROP | RW | Colour where no layer draws |
| `$FE2A` | VID_SCROLL | RW | Which stored text row is shown at the top, 0-44. Scrolls the whole screen in one write. |
| `$FE2B` | VID_CURROW | RW | Text cursor row (screen row, 0-44) |
| `$FE2C` | VID_CURCOL | RW | Text cursor column |
| `$FE2D` | VID_CURCTL | RW | bit 0 on, bit 1 blink, bit 2 block (else an underline) |
| `$FE2E-2F` | VID_ADDR | RW | VRAM address for VID_DATA |
| `$FE30` | VID_DATA | RW | VRAM data. VID_ADDR goes up by 1 after every read or write. |
| `$FE31` | VID_ATTR | RW | The attribute AUTOATTR writes |
| `$FE32-33` | VID_RASTER | RW | Line (0-749) that sets IRQ_STAT.3 as it starts |
| `$FE34` | VID_STAT | R | bit 7 in vertical blank, bit 6 in horizontal blank |

**Bitmap formats.** Bytes are in address order. Within a byte, the leftmost pixel is in the
high bits. At 8 bpp the byte is the palette index. Bytes per line =
`1280 x bpp / 8 / pixelsize`. Mode by mode:

| Mode | Size | Bytes/line | Frame | Colours |
|---|---|---|---|---|
| 8 bpp, 1x | 1280 x 720 | 1280 | 900 KB | 256 |
| 8 bpp, 2x | 640 x 360 | 640 | 225 KB | 256 |
| 8 bpp, 4x | 320 x 180 | 320 | 56 KB | 256 |
| 4 bpp, 1x | 1280 x 720 | 640 | 450 KB | 16 (PALHI picks which 16) |
| 1 bpp, 1x | 1280 x 720 | 160 | 113 KB | 2 |

VID_STRIDE can be larger than a line, which gives a bitmap wider than the screen. Moving
VID_BASE by 32-byte steps then scrolls it, and switching VID_BASE between two buffers
gives double buffering.

**Layers**, front to back:

1. sprites flagged ABOVE
2. text characters (foreground)
3. sprites
4. text background (unless TRANSP and the attribute's background is 0)
5. bitmap
6. backdrop

### 3.4 VRAM (through VID_ADDR / VID_DATA)

| VRAM | Size | What | Read back |
|---|---|---|---|
| `$0000-$1FFF` | 7200 used | Text characters, cell (row, col) at `row x 160 + col` (row = stored row; see VID_SCROLL) | yes |
| `$2000-$3FFF` | 7200 used | Text attributes, same layout: bits 7-4 background, 3-0 foreground | yes |
| `$4000-$4FFF` | 4 KB | Font: 256 characters x 16 bytes, top row first, bit 7 = left. Starts as Terminus 8x16, IBM code page 437 (box drawing at `$B0-$DF`). | yes |
| `$5000-$50FF` | 256 | Sprite table: sprite *n* at `$5000 + 8n` | no |
| `$6000-$63FF` | 1 KB | Palette: entry *i* at `$6000 + 4i`: R, G, B, (unused) | no |
| `$8000-$BFFF` | 16 KB | Sprite patterns: pattern *p* at `$8000 + 256p`, 16 rows of 16 bytes, one byte per pixel, 0 = transparent | no |

**Sprite table entry** (8 bytes):

| Byte | |
|---|---|
| 0 | X bits 11-8 |
| 1 | X bits 7-0 |
| 2 | Y bits 9-8 |
| 3 | Y bits 7-0 |
| 4 | pattern 0-63 |
| 5 | flags: bit 7 ON, 6 flip X, 5 flip Y, 4 magnify x2 (32x32), 3 ABOVE text |
| 6-7 | reserved, write 0 |

The screen position is (X - 32, Y - 32), so a sprite can be partly off the left or top edge.
Sprite 0 is in front of sprite 1, and so on.

**Power-on palette**: entries 0-15 are the PC text colours (black, blue, green, cyan, red,
magenta, brown, light grey, then the bright eight). Entries 16-231 are a 6x6x6 colour cube
(16 + 36R + 6G + B, levels 0/95/135/175/215/255), and 232-255 are 24 greys.

### 3.5 Blitter `$FE40-$FE4F`

| Addr | Name | |
|---|---|---|
| `$FE40-42` | BLT_SRC | Source, physical byte address |
| `$FE43-45` | BLT_DST | Destination |
| `$FE46-47` | BLT_W | Bytes per row |
| `$FE48-49` | BLT_H | Rows |
| `$FE4A-4B` | BLT_SSTRIDE | Source bytes from row to row |
| `$FE4C-4D` | BLT_DSTRIDE | Destination bytes from row to row |
| `$FE4E` | BLT_FILL | The fill byte, or the transparent byte for keyed copy |
| `$FE4F` | BLT_CTRL | W: bit 7 start, bits 1-0 op: 0 FILL, 1 COPY, 2 KEYED COPY (skips source bytes equal to BLT_FILL). R: bit 7 busy. Done sets IRQ_STAT.4. |

The blitter shares the SDRAM with the CPU and video, and works a 32-bit word at a time
where alignment allows. Rows are copied top to bottom.

### 3.6 Keyboard `$FE60-$FE6A`

This is the same Pico bridge as the CoCo Nano. Tang09 reads its USB HID report frame
(`0xA9`) instead of the CoCo key matrix. Key presses queue up 16 deep, with auto-repeat
(500 ms, then 30 a second).

| Addr | Name | |
|---|---|---|
| `$FE60` | KBD_STAT | bit 0 a key is queued, bit 1 the queue overflowed, bit 6 a gamepad is present, bit 7 the keyboard link is up |
| `$FE61` | KBD_MOD | Modifiers when the queued key was pressed: bit 0 LCtrl, 1 LShift, 2 LAlt, 3 LGUI, 4 RCtrl, 5 RShift, 6 RAlt, 7 RGUI |
| `$FE62` | KBD_KEY | The queued key's USB usage code (`$04` = A ... `$52` = Up). **Reading it removes it from the queue**, so read KBD_MOD first. |
| `$FE63` | KBD_HELDMOD | Modifiers held now |
| `$FE64-69` | KBD_HELD | Up to six usage codes held now (0 = none), for games |
| `$FE6A` | KBD_CTRL | bit 0 auto-repeat on (reset 1). Write bit 1 = 1: clear the overflow flag. |

`OS_GETC` turns usages into ASCII. The extra codes are listed in `include/tang09.inc`:
arrows `$80-$83`, Home/End `$84/$85`, PgUp/PgDn `$86/$87`, Ins `$88`, Del `$7F`, and F1-F12
`$91-$9C`.

### 3.7 Joysticks `$FE70-$FE75`

These are the CoCo 2 Nano's two DIN sockets through the MCP3008, wired identically. A real
Tandy stick reads directly as a number, with no software successive approximation. A USB
gamepad on the Pico stands in when no sticks are fitted.

| Addr | Name | |
|---|---|---|
| `$FE70` | JOY0_X | Right socket (or gamepad 1) X, 0-255, centre ~128 |
| `$FE71` | JOY0_Y | ... Y (0 = up) |
| `$FE72` | JOY1_X | Left socket (or gamepad 2) X |
| `$FE73` | JOY1_Y | ... Y |
| `$FE74` | JOY_BTN | 1 = pressed: bit 0 J0 fire, 1 J1 fire, 2 J0 fire 2, 3 J1 fire 2 (Deluxe sticks' second button, DIN pin 6) |
| `$FE75` | JOY_STAT | bit 0 real joysticks (the ADC answers), bit 1 gamepad |

### 3.8 SD card `$FE80-$FE81`

| Addr | Name | |
|---|---|---|
| `$FE80` | SD_DATA | W: send a byte (and receive one). R: the last byte received; in AUTO mode, reading also starts the next `$FF` exchange. |
| `$FE81` | SD_CTRL | bit 0 CS (1 = card selected), bit 1 FAST (10.8 MHz, else 400 kHz), bit 2 AUTO, bit 3 slot 2 (the board's header socket, else the Nano's own). R: bit 7 busy. |

### 3.9 Sound `$FE90-$FEA0`

| Addr | |
|---|---|
| `$FE90 + 4v` | voice *v* (0-3) FREQ high |
| `$FE91 + 4v` | FREQ low. Frequency = FREQ x 48000 / 65536 Hz (0.73 Hz steps; FREQ ~ Hz x 1.365) |
| `$FE92 + 4v` | VOLUME 0-255 |
| `$FE93 + 4v` | WAVE: bits 1-0 square, saw, triangle, noise; bits 7-4 square duty in 16ths (0 = 50%) |
| `$FEA0` | DAC: a signed 8-bit sample added to the mix (play samples from the TIMER interrupt) |

### 3.10 Other

| Addr | Name | |
|---|---|---|
| `$FEC0` | LEDS | The Tang Nano's six LEDs, bits 5-0, 1 = lit |
| `$FED0-D1` | MUL_A | 16-bit unsigned |
| `$FED2-D3` | MUL_B | 16-bit unsigned |
| `$FED4-D7` | MUL_P | MUL_A x MUL_B, 32 bits, ready on the next instruction |

### 3.11 I/O page summary

```
$FE00-$FE0F  system: ID, control, interrupts, timer, milliseconds, frames
$FE10-$FE1F  MMU, 8 slots x 2 bytes
$FE20-$FE34  video registers and the VRAM port
$FE40-$FE4F  blitter
$FE60-$FE6A  keyboard
$FE70-$FE75  joysticks
$FE80-$FE81  SD card
$FE90-$FE9F  sound voices        $FEA0 DAC
$FEC0        LEDs
$FED0-$FED7  multiplier
(everything else reserved)
```

---

## 4. TangOS

### 4.1 Calls (`JSR` to the address; DP and unlisted registers are preserved)

| Addr | Name | In | Out |
|---|---|---|---|
| `$C000` | OS_COLD | | restarts TangOS |
| `$C003` | OS_WARM | | back to the prompt (or just `RTS` from your program) |
| `$C006` | OS_PUTC | A = char | `$0D` new line, `$08` back, `$09` tab, `$0C` clear, `$0E`/`$0F` bright/normal |
| `$C009` | OS_PUTS | X = string, 0-terminated | |
| `$C00C` | OS_GETC | | A = key (waits) |
| `$C00F` | OS_CHKKEY | | A = key, or Z = 1 if none |
| `$C012` | OS_PRHEX2 | A | |
| `$C015` | OS_PRHEX4 | D | |
| `$C018` | OS_PRDEC | D | unsigned decimal |
| `$C01B` | OS_CRLF | | |
| `$C01E` | OS_CLS | | |
| `$C021` | OS_SETCUR | A = row, B = column | |
| `$C024` | OS_GETCUR | | A = row, B = column |
| `$C027` | OS_SETATTR | A = bg x 16 + fg | |
| `$C02A` | OS_READLINE | X = buffer, B = size | B = length; line editing included |
| `$C02D` | OS_FOPEN | X = path | C = 1 if not found; D = size (low 16 bits) |
| `$C030` | OS_FREAD | X = dest, Y = count | Y = bytes read |
| `$C033` | OS_FCLOSE | | |
| `$C036` | OS_LOADBIN | X = path | X = start address, C = 1 on error |
| `$C039` | OS_SDREAD | X = 4-byte LBA, Y = 512-byte buffer | C = 1 on error |
| `$C03C` | OS_SDWRITE | X = 4-byte LBA, Y = buffer | C = 1 on error |
| `$C03F` | OS_DELAY | D = milliseconds | |
| `$C042` | OS_FSIZE | | X = pointer to the open file's 32-bit size |
| `$C045` | OS_RESETVID | | text mode, default colours |
| `$C048` | OS_FCREATE | X = path | makes the file (or empties it) and opens it for writing. C = 1 on error, with X = a message |
| `$C04B` | OS_FWRITE | X = source, Y = count | C = 1 on error (card full, write error) |
| `$C04E` | OS_FDELETE | X = path | deletes a file or an empty folder. C = 1, X = message |
| `$C051` | OS_MKDIR | X = path | C = 1, X = message |
| `$C054` | OS_RENAME | X = path, Y = new name | renames in the same folder. C = 1, X = message |

`OS_FCLOSE` finishes a file being written: the last sector, its size in the folder, the
FAT. One file can be open for reading and one for writing at a time. `OS_FCREATE`,
`OS_FDELETE` and `OS_MKDIR` first close a file left open for writing, and so does the end
of a program. Error messages end in `$0D`, ready for `OS_PUTS`.

Writing keeps both copies of the FAT in step and marks FSInfo's free-cluster count as
unknown, which is allowed: PCs work it out again. Names are 8.3; a long name a PC gave a
file is kept when TangOS rewrites the file, and removed with it when it is deleted.

### 4.2 Programs

* A program is a `.BIN` file in **DECB format**, the CoCo's, made by
  `lwasm --format=decb` or `tools/as09.py`. Each block is `$00 len(2) addr(2) data`, and the
  file ends with `$FF $00 $00 exec(2)`. Blocks may go anywhere in `$0000-$BFFF`.
* A file that does not start with `$00` is a **raw image**. It loads at `$1000` and runs
  from there.
* Type its name (`.BIN` optional) to run it. TangOS looks in the current folder, then in
  `/BIN`. `RUN path/NAME args` works too.
* The program starts with **X** pointing at its arguments (0-terminated), DP = 0 and
  interrupts unmasked, but none enabled. It runs on TangOS's stack, so `RTS` returns to
  the prompt. The S2 button breaks out of anything.
* When a program ends, TangOS turns interrupts off, puts the ROM back and the vectors
  back, and returns the screen to text mode. It does not clear the screen.

### 4.3 Interrupt vectors

The ROM's vectors jump through RAM, so a program can take any interrupt by storing its
handler's address:

| RAM | Vector | TangOS default |
|---|---|---|
| `$FA00` | SWI3 | RTI |
| `$FA02` | SWI2 | RTI |
| `$FA04` | FIRQ | RTI |
| `$FA06` | IRQ | turns all interrupts off, RTI |
| `$FA08` | SWI | **breakpoint**: shows the registers; a key continues, Esc stops |
| `$FA0A` | NMI | the BREAK button: back to the prompt |

### 4.4 On-chip RAM

| Range | |
|---|---|
| `$F000-$F1FF` | sector buffer |
| `$F200-$F3FF` | FAT buffer |
| `$F400-$F47F` | command line |
| `$F480-$F4FF` | current folder path |
| `$F500-$F5FF` | path / file buffers |
| `$F600-$F7FF` | command history, 4 x 128 |
| `$F800-$F9FF` | the file being written |
| `$FA00-$FA0B` | interrupt vectors |
| `$FA10-$FA4F` | file-writing state |
| `$FB00-$FDFF` | stack (S starts at `$FE00`) |
| `$FF00-$FFEF` | variables (TangOS's direct page) |
