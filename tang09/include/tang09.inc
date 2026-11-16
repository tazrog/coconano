* ---------------------------------------------------------------------------
* tang09.inc -- Tang09 hardware registers and TangOS calls
*
* INCLUDE this in your programs.  Full descriptions: docs/memory_map.md
* ---------------------------------------------------------------------------

* --- memory -----------------------------------------------------------------
RAMTOP          EQU     $C000           ; user RAM is $0000-$BFFF
LOADADDR        EQU     $1000           ; where a raw (headerless) .BIN goes
OSROM           EQU     $C000
IOPAGE          EQU     $FE00

* --- system $FE00 -------------------------------------------------------------
SYS_ID          EQU     $FE00           ; R  'T'
SYS_VER         EQU     $FE01           ; R  hardware version (BCD)
SYS_CTRL        EQU     $FE02           ; RW 0 ROMEN 2:1 SPEED 3 ROMWE 7 W:reset
SYS_IRQSTAT     EQU     $FE03           ; R pending / W 1s clear
SYS_IRQEN       EQU     $FE04
SYS_FIRQEN      EQU     $FE05
SYS_TIMER       EQU     $FE06           ; 16-bit period in microseconds (0 = off)
SYS_MS          EQU     $FE08           ; 32-bit milliseconds (read $FE08 first)
SYS_FRAME       EQU     $FE0C           ; frames since reset (60 Hz)
SYS_RAMMB       EQU     $FE0D           ; MB of SDRAM (8)
SYS_BUTTONS     EQU     $FE0E           ; 7 DISPLAY button held
SYS_ROMEN       EQU     $01
SYS_SPEED_1M8   EQU     $00
SYS_SPEED_4M0   EQU     $02
SYS_SPEED_5M4   EQU     $04
SYS_SPEED_8M1   EQU     $06
SYS_ROMWE       EQU     $08
IRQ_VBL         EQU     $01
IRQ_TIMER       EQU     $02
IRQ_KEY         EQU     $04
IRQ_RASTER      EQU     $08
IRQ_BLIT        EQU     $10

* --- MMU $FE10: slot n (8 KB at n*$2000) = page, 2 bytes big-endian ------------
MMU             EQU     $FE10           ; $FE10/11 slot 0 ... $FE1E/1F slot 7
MMU_SLOT0       EQU     $FE10
MMU_SLOT1       EQU     $FE12
MMU_SLOT2       EQU     $FE14
MMU_SLOT3       EQU     $FE16
MMU_SLOT4       EQU     $FE18
MMU_SLOT5       EQU     $FE1A
MMU_SLOT6       EQU     $FE1C
MMU_SLOT7       EQU     $FE1E
PAGE_FB0        EQU     128             ; $100000: frame buffer 0 (default)
PAGE_FB1        EQU     256             ; $200000: frame buffer 1

* --- video $FE20 --------------------------------------------------------------
VID_MODE        EQU     $FE20           ; 7 TEXT 6 BITMAP 5 SPRITES 3:2 depth 1:0 size
VID_CTRL        EQU     $FE21           ; 0 WIDE 1 TRANSP 4 AUTOATTR
VID_BASE        EQU     $FE22           ; 3 bytes: bitmap address in SDRAM
VID_STRIDE      EQU     $FE25           ; 2 bytes: bytes per bitmap line
VID_PALHI       EQU     $FE27           ; palette bits above a 4/2/1 bpp pixel
VID_TXTPAL      EQU     $FE28           ; palette bits above a text colour
VID_BACKDROP    EQU     $FE29
VID_SCROLL      EQU     $FE2A           ; text row shown at the top (0-44)
VID_CURROW      EQU     $FE2B
VID_CURCOL      EQU     $FE2C
VID_CURCTL      EQU     $FE2D           ; 0 on 1 blink 2 block
VID_ADDR        EQU     $FE2E           ; 2 bytes: VRAM address
VID_DATA        EQU     $FE30           ; VRAM data, address +1 per access
VID_ATTR        EQU     $FE31           ; attribute for AUTOATTR writes
VID_RASTER      EQU     $FE32           ; 2 bytes: raster IRQ line
VID_STAT        EQU     $FE34           ; 7 vblank 6 hblank
VM_TEXT         EQU     $80
VM_BITMAP       EQU     $40
VM_SPRITES      EQU     $20
VM_8BPP         EQU     $00
VM_4BPP         EQU     $04
VM_2BPP         EQU     $08
VM_1BPP         EQU     $0C
VM_1280         EQU     $00             ; 1280x720
VM_640          EQU     $01             ; 640x360
VM_320          EQU     $02             ; 320x180
VM_160          EQU     $03             ; 160x90
VC_WIDE         EQU     $01
VC_TRANSP       EQU     $02
VC_AUTOATTR     EQU     $10
* VRAM
VR_TEXT         EQU     $0000           ; 160 x 45 characters, row*160+col
VR_ATTR         EQU     $2000           ; attributes: bg<<4 | fg
VR_FONT         EQU     $4000           ; 256 x 16 bytes
VR_SPRITE       EQU     $5000           ; 32 x 8: XH XL YH YL PAT FLAGS - -
VR_PALETTE      EQU     $6000           ; 256 x 4: R G B -
VR_PATTERN      EQU     $8000           ; 64 x 256 bytes (16x16 x 8 bpp)
SPR_ON          EQU     $80
SPR_FLIPX       EQU     $40
SPR_FLIPY       EQU     $20
SPR_X2          EQU     $10
SPR_ABOVE       EQU     $08

* --- blitter $FE40 -------------------------------------------------------------
BLT_SRC         EQU     $FE40           ; 3 bytes, SDRAM address
BLT_DST         EQU     $FE43           ; 3 bytes
BLT_W           EQU     $FE46           ; 2 bytes
BLT_H           EQU     $FE48           ; 2 bytes
BLT_SSTRIDE     EQU     $FE4A           ; 2 bytes
BLT_DSTRIDE     EQU     $FE4C           ; 2 bytes
BLT_FILL        EQU     $FE4E           ; fill byte / transparent key
BLT_CTRL        EQU     $FE4F           ; W: 7 start, 1:0 op   R: 7 busy
BLT_FILLOP      EQU     $80
BLT_COPY        EQU     $81
BLT_KEYED       EQU     $82

* --- keyboard $FE60 ------------------------------------------------------------
KBD_STAT        EQU     $FE60           ; 0 event 1 overflow 6 pad 7 link
KBD_MOD         EQU     $FE61           ; modifiers of the next event
KBD_KEY         EQU     $FE62           ; USB usage of the next event; read = pop
KBD_HELDMOD     EQU     $FE63           ; modifiers held now
KBD_HELD        EQU     $FE64           ; 6 bytes: usages held now
KBD_CTRL        EQU     $FE6A           ; 0 repeat on, W 1: clear overflow

* --- joysticks $FE70 -----------------------------------------------------------
JOY0_X          EQU     $FE70           ; right socket (or gamepad 1): 0-255
JOY0_Y          EQU     $FE71
JOY1_X          EQU     $FE72           ; left socket (or gamepad 2)
JOY1_Y          EQU     $FE73
JOY_BTN         EQU     $FE74           ; 0 J0 fire 1 J1 fire 2 J0 fire2 3 J1 fire2
JOY_STAT        EQU     $FE75           ; 0 real joysticks (ADC) 1 gamepad

* --- SD card $FE80 -------------------------------------------------------------
SD_DATA         EQU     $FE80
SD_CTRL         EQU     $FE81           ; 0 CS 1 FAST 2 AUTO 3 SLOT2 / R 7 BUSY

* --- sound $FE90 ---------------------------------------------------------------
SND_V0          EQU     $FE90           ; FREQH FREQL VOL WAVE, 4 voices
SND_V1          EQU     $FE94
SND_V2          EQU     $FE98
SND_V3          EQU     $FE9C
SND_DAC         EQU     $FEA0
WAVE_SQUARE     EQU     0
WAVE_SAW        EQU     1
WAVE_TRI        EQU     2
WAVE_NOISE      EQU     3

* --- misc -----------------------------------------------------------------------
LEDS            EQU     $FEC0           ; the six LEDs on the Tang Nano
MUL_A           EQU     $FED0           ; 16 x 16 -> 32 unsigned
MUL_B           EQU     $FED2
MUL_P           EQU     $FED4

* --- TangOS calls: JSR to these (registers as listed, DP preserved) -------------
OS_COLD         EQU     $C000           ; restart TangOS
OS_WARM         EQU     $C003           ; back to the prompt (or just RTS)
OS_PUTC         EQU     $C006           ; A = character
OS_PUTS         EQU     $C009           ; X = string, 0-terminated
OS_GETC         EQU     $C00C           ; -> A = key (waits)
OS_CHKKEY       EQU     $C00F           ; -> A = key, or Z=1 if none
OS_PRHEX2       EQU     $C012           ; A as 2 hex digits
OS_PRHEX4       EQU     $C015           ; D as 4 hex digits
OS_PRDEC        EQU     $C018           ; D as unsigned decimal
OS_CRLF         EQU     $C01B           ; new line
OS_CLS          EQU     $C01E           ; clear the screen
OS_SETCUR       EQU     $C021           ; A = row, B = column
OS_GETCUR       EQU     $C024           ; -> A = row, B = column
OS_SETATTR      EQU     $C027           ; A = bg<<4 | fg
OS_READLINE     EQU     $C02A           ; X = buffer, B = max -> B = length
OS_FOPEN        EQU     $C02D           ; X = path -> C=1 error, D = size (low 16)
OS_FREAD        EQU     $C030           ; X = dest, Y = count -> Y = bytes read
OS_FCLOSE       EQU     $C033
OS_LOADBIN      EQU     $C036           ; X = path -> X = exec address, C=1 error
OS_SDREAD       EQU     $C039           ; X = 4-byte LBA, Y = 512-byte buffer
OS_SDWRITE      EQU     $C03C           ; X = 4-byte LBA, Y = buffer
OS_DELAY        EQU     $C03F           ; D = milliseconds
OS_FSIZE        EQU     $C042           ; -> X = pointer to the 32-bit file size
OS_RESETVID     EQU     $C045           ; text mode, default colours
OS_FCREATE      EQU     $C048           ; X = path: make/empty a file, open it for
*                                         writing -> C=1 error, X = message
OS_FWRITE       EQU     $C04B           ; X = source, Y = count -> C=1 error
*                                         (OS_FCLOSE finishes the file)
OS_FDELETE      EQU     $C04E           ; X = path: file or empty folder -> C=1, X = msg
OS_MKDIR        EQU     $C051           ; X = path -> C=1 error, X = message
OS_RENAME       EQU     $C054           ; X = path, Y = new name (same folder)
*                                         -> C=1 error, X = message

* key codes from OS_GETC besides ASCII
K_UP            EQU     $80
K_DOWN          EQU     $81
K_LEFT          EQU     $82
K_RIGHT         EQU     $83
K_HOME          EQU     $84
K_END           EQU     $85
K_PGUP          EQU     $86
K_PGDN          EQU     $87
K_INS           EQU     $88
K_DEL           EQU     $7F
K_F1            EQU     $91             ; F1..F12 = $91..$9C
K_ESC           EQU     $1B
K_ENTER         EQU     $0D
K_BS            EQU     $08
K_TAB           EQU     $09
