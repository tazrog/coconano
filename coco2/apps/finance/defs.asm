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
;   $C000-       the variables
;
; The program runs with the machine to itself: interrupts off, the SAM in
; all-RAM mode, its own keyboard scan, its frames counted from the VDG's
; field sync (PIA0 CB1).  Nothing calls the ROMs.
;
; Extended memory (1 MB through $FF50-$FF53):
;   $00000-$7FFFF transactions, 8 bytes each, kept in date order
;   $80000-$9FFFF the list being viewed: 2-byte transaction numbers
;   $A0000-$AFFFF payees, 32 bytes each
;   $B0000-$CFFFF sort buffer A   (5-byte items: key 3, number 2)
;   $D0000-$EFFFF sort buffer B
;   $F0000-$FFFFF scratch (the category file on its way to and from disk)
; ===========================================================================

; --- the machine ---------------------------------------------------------------
PIA0A   equ     $FF00
PIA0B   equ     $FF02
PIA1B   equ     $FF22           ; VDG mode bits 7-3
XM0     equ     $FF50           ; extended memory address 19-16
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
SHADOW  equ     $0400
SECBUF  equ     $0A00
FATBUF  equ     $0B00
DIRBUF  equ     $0C00
SCRATCH equ     $0D00
SCREEN  equ     $0E00
STACKTOP equ    $2A00
VARBASE equ     $C000

COLS    equ     51
ROWS    equ     24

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
