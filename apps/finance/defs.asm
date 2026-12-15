; ===========================================================================
; defs.asm -- NANO LEDGER: the machine, the memory map, the data's shapes.
;
; Main memory:
;   $0000-$03FF  BASIC's direct page and vectors (left alone)
;   $0400-$09FF  SHADOW: the 51x24 text as characters (for tests and redraws)
;   $0A00-$0AFF  SECBUF: a sector
;   $0B00-$0BFF  FATBUF: the FAT sector of the drive being written
;   $0C00-$0CFF  DIRBUF: a directory sector
;   $0D00-$0DFF  scratch (file headers, chunk copies)
;   $0E00-$25FF  the PMODE 4 screen, 256x192
;   $2600-$29FF  BASIC's loader line until the program runs; then the stack
;   $2A00-$7FFF  the program (LEDGER.BIN)
;   $8000-$BFEF  more of it (LEDGERH.BIN, moved here under the ROMs first)
;   $C000-       the rest of LEDGERH.BIN (backup.asm, payrep.asm), then the variables
;                (to $FDFF at most)
;
; The program runs with the machine to itself: interrupts off, the SAM in
; all-RAM mode, its own keyboard scan, its frames counted from the VDG's
; field sync (PIA0 CB1).  Nothing calls the ROMs.
;
; Extended memory (through $FF50-$FF53: 8 MB on the CoCo 2 Nano, 4 MB on
; the CoCo 3 Nano, 1 MB on firmware from before 13 December 2026):
;   $000000-$07FFFF transactions, 8 bytes each, kept in date order
;   $080000-$09FFFF the list being viewed: 2-byte transaction numbers
;   $0A0000-$0AFFFF payees, 32 bytes each
;   $0F0000-$0FFFFF scratch (the category file on its way to and from disk)
;   $100000-$17FFFF sort buffer A   (5-byte items: key 3, number 2)
;   $180000-$1FFFFF sort buffer B
; With only 1 MB the sort buffers are at $B0000 and $D0000, 128K each, the
; ledger stops at 60,000 entries and a list of more than 26,000 is not
; sorted (xmtest: xbsrta, xbsrtb, maxrec and maxsort say which).
; ===========================================================================

; --- the machine ---------------------------------------------------------------
PIA0A   equ     $FF00
PIA0B   equ     $FF02
PIA1A   equ     $FF20           ; bit 1: the serial printer's data line
PIA1B   equ     $FF22           ; VDG mode bits 7-3; bit 0: the printer BUSY
XM0     equ     $FF50           ; extended memory address 22-16
XM1     equ     $FF51           ;   15-8
XM2     equ     $FF52           ;   7-0 (writing it fetches)
XMD     equ     $FF53           ; data, stepping on
DSKREG  equ     $FF40
FDCCMD  equ     $FF48
FDCTRK  equ     $FF49
FDCSEC  equ     $FF4A
FDCDAT  equ     $FF4B
PIA0BC  equ     $FF03           ; bit 7: a field has begun (read $FF02 to clear)

; --- main memory -----------------------------------------------------------------
LPTBTD  equ     $0095           ; BASIC's printer bit delay (POKE 150 sets it)
SHADOW  equ     $0400
SECBUF  equ     $0A00
FATBUF  equ     $0B00
DIRBUF  equ     $0C00
SCRATCH equ     $0D00
 ifndef COCO3
SCREEN  equ     $0E00
STACKTOP equ    $2A00
 else
; --- the CoCo 3 edition (build.py assembles the same source with COCO3) ---------
; A real CoCo 3 with 512K: no Nano port, so the extended memory is the
; GIME's, 8K blocks seen one at a time through a window, and the screen is
; the GIME's 256x192 in 16 colours, in blocks of its own (video3.asm).
;   $0000-$0DFF  as above;  $0E00-$13FF the sort's counts (rs_c3);
;                $1400-$1FFF the stack
;   $2000-$3FFF  WIN: the window (a block of the screen or of the extended
;                memory, whichever is being used)
;   $4000-$7FFF  the program (blocks $3A, $3B: where BASIC loaded it)
;   $8000-$FDFF  the rest of it and the variables (blocks $30-$33: put
;                there by LEDGER3.BAS, block by block, through $4000)
STACKTOP equ    $2000
WIN     equ     $2000
WINEND  equ     $4000
MMUW    equ     $FFA1           ; the MMU register for the window
INIT0   equ     $FF90
VMODE   equ     $FF98
VRES    equ     $FF99
VBORD   equ     $FF9A
VSCRL   equ     $FF9C
VOFF    equ     $FF9D           ; (2 bytes: the screen's physical address / 8)
VHOFF   equ     $FF9F
PALET   equ     $FFB0
PB_HI   equ     $30             ; physical blocks: the program's $8000-$FFFF
PB_SCR  equ     $34             ;   the screen, 3 blocks (24K)
 endc

COLS    equ     51
ROWS    equ     24

; --- extended memory banks (address bits 22-16) -------------------------------
XB_REC  equ     $00
XB_LIST equ     $08
XB_PAY  equ     $0A
XB_SCR  equ     $0F
HISAVE  equ     $8000           ; (CoCo 2) $E000-$FEFF kept in XB_SCR from here
XB_SRTA equ     $10             ; the sort buffers, with 2 MB or more
XB_SRTB equ     $18
XB_SRA1 equ     $0B             ;   with 1 MB (and a real CoCo 3's 512K)
XB_SRB1 equ     $0D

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
MAXREC  equ     65535           ; (the numbers are 2 bytes; maxrec has the limit)
MAXREC1 equ     60000           ; with 1 MB
MAXSRT1 equ     26000           ;   and the most it sorts (two buffers of 128K)
MAXREC3 equ     17408           ; a real CoCo 3: 17 blocks, what 512K leaves room for

; --- a payee (32 bytes, in the extended memory) -------------------------------------
P_NAME  equ     0               ; 20, 0-padded
P_CAT   equ     20              ; its usual category
P_AMT   equ     21              ; the last amount, 3
P_FLAG  equ     24              ; bits 2-0 how it recurs (RP_*), 7-3 RP_SKIP
P_DAY   equ     25              ; the day of the month it was last paid
P_USES  equ     26              ; how many times it has been used, 2
P_LAST  equ     28              ; the date of its last entry (not a refund), 2
P_THRU  equ     30              ; every date it was due on or before it settled, 2
RP_NONE equ     0               ; P_FLAG: not recurring
RP_MON  equ     1               ;   monthly, on P_DAY (bit 0 alone: as before)
RP_WK   equ     2               ;   weekly, from P_LAST
RP_2WK  equ     3               ;   every two weeks, from P_LAST
RP_YR   equ     4               ;   yearly, on P_LAST's month and day
RP_MASK equ     7
RP_SKIP equ     $F8             ; P_FLAG bits 7-3: dates after P_THRU taken off M's list
MAXMISS equ     64              ; due entries M takes at once (and report 5 lists)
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

; --- keys (the codes Color BASIC's POLCAT gives) ----------------------------------------------------
K_BRK   equ     3
K_LEFT  equ     8
K_RIGHT equ     9
K_DOWN  equ     10
K_CLEAR equ     12
K_ENTER equ     13
K_UP    equ     94
K_SUP   equ     $5F             ; SHIFT-up: a page up
K_SDOWN equ     $5B             ; SHIFT-down: a page down
K_SLEFT equ     $15
K_SRIGHT equ    $5D
K_CAPS  equ     $0E             ; SHIFT-0: the capitals lock (getkey's own)

; --- the extended memory's data port, as each machine has it --------------------
; The Nano's port steps on by itself; on the CoCo 3 the same calls go to
; xmem3.asm, which keeps the address and maps the block it is in.  A read
; or write leaves the flags as LDA/STA would (and the carry as it was).
XRDA    macro
 ifndef COCO3
        lda     XMD
 else
        jsr     xrda
 endc
        endm
XRDB    macro
 ifndef COCO3
        ldb     XMD
 else
        jsr     xrdb
 endc
        endm
XWRA    macro
 ifndef COCO3
        sta     XMD
 else
        jsr     xwra
 endc
        endm
XWRB    macro
 ifndef COCO3
        stb     XMD
 else
        jsr     xwrb
 endc
        endm
; setting the address: XM0 (bits 19-16) from A, XM1 from A, XM2 from B (last)
XS0A    macro
 ifndef COCO3
        sta     XM0
 else
        sta     xa0
 endc
        endm
XS1A    macro
 ifndef COCO3
        sta     XM1
 else
        sta     xa1
 endc
        endm
XS2B    macro
 ifndef COCO3
        stb     XM2
 else
        stb     xa2
        jsr     xfix
 endc
        endm

; colours (the CoCo 3 edition; nothing on the Nano): the graphics' colour,
; the text's, or a category's by A (0-7 used).  Registers and flags kept.
SETGC   macro
 ifdef COCO3
        pshs    cc,a
        lda     #\1
        sta     gcol
        puls    cc,a
 endc
        endm
SETTF   macro
 ifdef COCO3
        pshs    cc,a
        lda     #\1
        sta     tfg
        puls    cc,a
 endc
        endm
SETCAT  macro
 ifdef COCO3
        pshs    cc,a
        anda    #7
        adda    #C_CAT0
        sta     gcol
        sta     gcol2
        puls    cc,a
 endc
        endm
