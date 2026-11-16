; ===========================================================================
; defs.asm -- NANO LEDGER for the Tang09: the machine, the memory map, the
; data's shapes.
;
; Main memory (the user's 48 KB):
;   $0000-$00FF  (the direct page: not used)
;   $0100-$04FF  the stack (S starts at $0500); TangOS's is put back on Q
;   $0500-$05FF  SCRATCH: chunk copies in the extended memory
;   $0600-$06FF  IOBUF: file data on its way to and from the card
;   $0700-$9FFF  the program (LEDGER.BIN), then its variables
;   $A000-$BFFF  XWIN: the window (MMU slot 5) onto the SDRAM
;
; The screen: TangOS's 80 x 45 text (16 x 16 cells, 16 colours) in front
; of a 640 x 360 bitmap of 256 colours (frame buffer 0), where the charts
; are drawn by the blitter.  The program lays its screens out on the
; 51 x 24 grid it always had (and the charts on a 256 x 192 grid); video.asm
; places them on the big screen.
;
; The extended memory: 1 MB of the SDRAM from $400000 (pages 512-639),
; reached a byte at a time through xmem.asm's port (XM0-XM2, XMD), as the
; CoCo Nano's was:
;   $00000-$7FFFF transactions, 8 bytes each, kept in date order
;   $80000-$9FFFF the list being viewed: 2-byte transaction numbers
;   $A0000-$AFFFF payees, 32 bytes each
;   $B0000-$CFFFF sort buffer A   (5-byte items: key 3, number 2)
;   $D0000-$EFFFF sort buffer B
;   $F0000-$FFFFF scratch (the category file on its way to and from disk)
;
; The files are on the SD card, in one folder (/LEDGER, or the one given
; to LEDGER as its argument).
; ===========================================================================

        include "build/t09.asm"         ; tang09.inc less its key codes (build.py)

; --- main memory -----------------------------------------------------------------
STACKTOP equ    $0500
SCRATCH equ     $0500
IOBUF   equ     $0600
CODEORG equ     $0700
XWIN    equ     $A000           ; MMU slot 5
XWEND   equ     $C000
XSLOT   equ     MMU_SLOT5
XPAGE0  equ     512             ; the extended memory's first page
FBPAGE  equ     128             ; the bitmap: frame buffer 0, $100000
FBADDR  equ     $100000
FBW     equ     640             ; 640 x 360, a byte a dot
FBH     equ     360

COLS    equ     51
ROWS    equ     24
TXOFF   equ     14              ; the 51 columns in the middle of 80
GXOFF   equ     TXOFF*8         ; and in dots of the bitmap

; --- extended memory banks (address bits 19-16) -------------------------------
XB_REC  equ     $00
XB_LIST equ     $08
XB_PAY  equ     $0A
XB_SRTA equ     $0B
XB_SRTB equ     $0D
XB_SCR  equ     $0F

; --- a transaction (8 bytes) -------------------------------------------------------
; date: yyyyyyym mmmddddd (year-2000, month 1-12, day 1-31), so the 16 bits
; sort in date order
R_DATE  equ     0               ; 2
R_CAT   equ     2               ; category 0-63, and R_NEG:
R_NEG   equ     $80             ;   the amount goes the other way (a refund
                                ;   to a spending category, income given back)
R_AMT   equ     3               ; cents, 3 bytes, never 0
R_PAY   equ     6               ; payee number, 2
RECLEN  equ     8
MAXREC  equ     60000

; --- a payee (32 bytes, in the extended memory) -------------------------------------
P_NAME  equ     0               ; 20, 0-padded
P_CAT   equ     20              ; its usual category
P_AMT   equ     21              ; the last amount, 3
P_FLAG  equ     24              ; bits 2-0 how it recurs (RP_*)
P_DAY   equ     25              ; the day of the month it was last paid
P_USES  equ     26              ; how many times it has been used, 2
P_LAST  equ     28              ; the date of its last entry (not a refund), 2
RP_NONE equ     0               ; P_FLAG: not recurring
RP_MON  equ     1               ;   monthly, on P_DAY (bit 0 alone: as before)
RP_WK   equ     2               ;   weekly, from P_LAST
RP_2WK  equ     3               ;   every two weeks, from P_LAST
RP_YR   equ     4               ;   yearly, on P_LAST's month and day
RP_MASK equ     7
MAXMISS equ     32              ; due entries M takes at once
PAYLEN  equ     32
NAMELEN equ     20
LNAMEW  equ     19              ; a payee's column in the lists (18 shown)
MAXPAY  equ     2048

; --- a category (16 bytes, in main memory) ------------------------------------------
C_NAME  equ     0               ; 12, 0-padded
C_TYPE  equ     12              ; 0 expense, 1 income, $FF an empty slot
C_BUD   equ     13              ; monthly budget, whole dollars, 2 (0 none)
CATLEN  equ     16
CNAMELEN equ    12
MAXCAT  equ     64

; --- files ------------------------------------------------------------------------
HDRLEN  equ     16              ; every file starts with a 16-byte header

; --- keys: getkey's codes (inkey turns TangOS's into these) ----------------------
K_BRK   equ     3               ; Esc (or Ctrl-C): back, cancel
K_LEFT  equ     8               ; left arrow and Backspace: back / rub out
K_RIGHT equ     9               ; right arrow (and Tab)
K_DOWN  equ     10
K_CLEAR equ     12              ; Home: the top / a field cleared; Delete too
K_ENTER equ     13
K_UP    equ     $1E
K_SUP   equ     $1C             ; Page Up
K_SDOWN equ     $1D             ; Page Down
K_SLEFT equ     $15
K_SRIGHT equ    $1F
K_CAPS  equ     $0E             ; (not used: TangOS keeps Caps Lock)
K_F1    equ     $11             ; F1: help
