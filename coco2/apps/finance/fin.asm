; ===========================================================================
; fin.asm -- NANO LEDGER: income and spending for the CoCo Nano.
;
; RUN"LEDGER" LOADMs LEDGERH (the code for $8000 up, with a few bytes that
; put it there, under the ROMs), then this at $2A00, and starts it.  It reads the ledger off
; the disks into the extended memory, then works there; S (and Q) write
; back what changed.
;
; Files:  defs.asm   the machine, the memory, the data's shapes
;         video.asm  the 64x24 text screen on PMODE 4, boxes and lines
;         keys.asm   the keyboard and the field editor
;         num.asm    money (32-bit cents) and dates
;         xmem.asm   transactions and payees in the extended memory, sums
;         disk.asm   the RS-DOS files, straight through the controller
;         entry.asm  adding and changing a transaction
;         list.asm   the register: find, filter, sort, change, delete
;         cats.asm   the categories and the payees
;         report.asm the charts and tables
;         font.asm   the 3x7 characters (build.py)
; ===========================================================================
        pragma  autobranchlength
        setdp   0

        include "defs.asm"


 ifndef COCO3
        org     $2A00
 else
        org     $4000
 endc
start   orcc    #$50            ; the machine to itself: no interrupts,
        lds     #STACKTOP       ;   all RAM (the code from $8000 is there)
 ifdef COCO3
        ldd     #PB_HI*256+PB_HI+1      ; (on a CoCo 3, in blocks of its
        std     $FFA4                   ;   own: LEDGER3.BAS put it there)
        ldd     #(PB_HI+2)*256+PB_HI+3
        std     $FFA6
 endc
        sta     $FFDF
        lda     #$7E            ; an NMI does nothing (the controller gives
        sta     $0109           ;   one at the end of each command on a real
        ldx     #nmiret         ;   CoCo; Disk BASIC's own answer to it is
        stx     $010A           ;   not there any more)
        ldx     #VARS           ; (the board's RAM is not zero)
st0     clr     ,x+
        cmpx    #VARSEND
        blo     st0

 ifdef COCO3
        ldd     #$FFFF          ; (the drives' heads: not known yet)
        std     dk_tt
        std     dk_tt+2
 endc
        jsr     vinit
        jsr     xmtest
        bcc     st1
        ldx     #s_noxm
        jsr     fatal
st1     sta     $FFD9           ; a Nano: double speed
        lda     #1
        jsr     ttl
        ldx     #s_load
        jsr     status
        jsr     loadall
        jsr     sortcats
        jsr     flclear         ; (no search yet)
        ldd     workdate        ; a date to start from
        bne     st2
        ldd     #(26*512)+(1*32)+1
        std     workdate
st2     tst     loaderr
        beq     st3
        ldx     #s_lderr
        jsr     status
        jsr     getkey
st3     jsr     askdate
        jmp     dash


 ifndef COCO3
s_noxm  fcc     "NANO LEDGER needs the CoCo Nano's extended memory."
 else
s_noxm  fcc     "NANO LEDGER needs a CoCo 3 with 512K."
 endc
        fcb     0
nmiret  rti
 ifdef COCO3
mmu0    fcb     $38,$39,$3A,$3B,$3C,$3D,$3E,$3F
 endc
s_load  fcc     "Reading the ledger..."
        fcb     0
s_lderr fcc     "A ledger file could not be read in full. (a key)"
        fcb     0

; fatal: the message at X, a key, then BASIC again
fatal   jsr     status
        jsr     getkey
        jmp     quitnow

; ---------------------------------------------------------------------------
; the screen's frame

; ttl: a new screen: the title bar with title A (an index into titles) and
; the date on the right
ttl     pshs    d,x
        jsr     cls
        lda     #1
        sta     inv
        clra
        clrb
        jsr     at
        ldb     #COLS
        jsr     spaces
        lda     #0
        ldb     #1
        jsr     at
        ldx     #s_app
        jsr     puts
        lda     #32
        jsr     putc
        ldx     #titles
        lda     ,s
        beq     tt2
tt1     tst     ,x+             ; the A'th title
        bne     tt1
        deca
        bne     tt1
tt2     jsr     puts
        lda     #0
        ldb     #COLS-10
        jsr     at
        ldd     workdate
        jsr     fmtdate
        jsr     puts
        clr     inv
        jsr     shcaps
        puls    d,x,pc
s_app   fcc     "NANO LEDGER"
        fcb     0
titles  fcc     "- SUMMARY"             ; 0
        fcb     0
        fcc     ""                      ; 1
        fcb     0
        fcc     "- ADD"                 ; 2
        fcb     0
        fcc     "- CHANGE"              ; 3
        fcb     0
        fcc     "- REGISTER"            ; 4
        fcb     0
        fcc     "- FIND"                ; 5
        fcb     0
        fcc     "- CATEGORIES"          ; 6
        fcb     0
        fcc     "- PAYEES"              ; 7
        fcb     0
        fcc     "- REPORTS"             ; 8
        fcb     0
        fcc     "- DATE"                ; 9
        fcb     0
        fcc     "- BACKUP"              ; 10
        fcb     0
T_SUM   equ     0
T_ADD   equ     2
T_CHG   equ     3
T_REG   equ     4
T_FIND  equ     5
T_CAT   equ     6
T_PAY   equ     7
T_REP   equ     8
T_DATE  equ     9
T_BAK   equ     10

; footer: the key bar on row 23 from the string at X: {...} shows the keys
; themselves the other way round from the rest
footer  pshs    d,x
        lda     #ROWS-1
        jsr     clrrow
        lda     #1
        sta     inv
        ldb     #COLS
        jsr     spaces
        lda     #ROWS-1
        ldb     #1
        jsr     at
ftr1     lda     ,x+
        beq     ftr9
        cmpa    #'{'
        bne     ftr2
        clr     inv
        bra     ftr1
ftr2     cmpa    #'}'
        bne     ftr3
        lda     #1
        sta     inv
        bra     ftr1
ftr3     jsr     putc
        bra     ftr1
ftr9     clr     inv
        puls    d,x,pc

; status: the message at X on row 22
status  pshs    d,x
        lda     #ROWS-2
        jsr     clrrow
        ldb     #1
        stb     curcol
        jsr     puts
        puls    d,x,pc
; ask: the question at X on row 22, then Y or N: carry clear for Y
ask     jsr     status
        jsr     yesno
        pshs    cc
        lda     #ROWS-2
        jsr     clrrow
        puls    cc,pc

; dkerr: what went wrong with the disk, on row 22, and a key
dkerr   pshs    d,x
        ldx     #dkmsgs
        lda     dk_err
        beq     dke2
        cmpa    #4
        bls     dke1
        lda     #1
dke1    deca
        ldb     #2
        mul
        ldx     #dkmsgt
        ldx     b,x
dke2    jsr     status
        ldx     #s_anykey
        jsr     puts
        jsr     getkey
        puls    d,x,pc
dkmsgs  fcc     "Saved."
        fcb     0
dkmsgt  fdb     dkm1,dkm2,dkm3,dkm4
dkm1    fcc     "The disk could not be read or written. "
        fcb     0
dkm2    fcc     "Every disk is full: nothing more fits. "
        fcb     0
dkm3    fcc     "The disk's directory is full. "
        fcb     0
dkm4    fcc     "The disk is write protected. "
        fcb     0
s_anykey fcc    " (a key)"
        fcb     0

; ---------------------------------------------------------------------------
; categories

; catp: X the category A's 16 bytes (R_NEG, if A has it, ignored)
catp    pshs    d
        anda    #MAXCAT-1
        ldb     #CATLEN
        mul
        ldx     #CATS
        leax    d,x
        puls    d,pc
; prcat: category A's name at the cursor in B columns ("?" if gone)
prcat   pshs    d,x
        jsr     catp
        tst     C_TYPE,x
        bpl     pcat1
        ldx     #s_qq
pcat1   jsr     putsn
        puls    d,x,pc
s_qq    fcc     "?"
        fcb     0
; isinc: Z clear if category A is an income
isinc   pshs    a,x
        jsr     catp
        lda     C_TYPE,x
        cmpa    #1
        bne     ii1
        andcc   #$FB
        puls    a,x,pc
ii1     orcc    #4
        puls    a,x,pc

; sortcats: catord the categories in use, spending first then incomes, each
; by name; ncat how many
sortcats pshs   d,x,y,u
        clr     ncat
        clr     sc_t
scs1    clra                    ; every category of type sc_t
scs2    jsr     catp
        ldb     C_TYPE,x
        cmpb    sc_t
        bne     scs3
        ldx     #catord
        ldb     ncat
        sta     b,x
        inc     ncat
scs3    inca
        cmpa    #MAXCAT
        blo     scs2
        lda     sc_t
        bne     scs4
        lda     ncat
        sta     nexp
        inc     sc_t
        bra     scs1
scs4    lda     nexp            ; each part by name: an insertion sort
        clrb
        jsr     sortpart
        ldb     nexp
        lda     ncat
        jsr     sortpart
        puls    d,x,y,u,pc
; sortpart: catord from B up to A sorted by name
sortpart sta    sp_hi
        stb     sp_lo
        incb
sp1     stb     sp_o
        cmpb    sp_hi
        bhs     sp9
        stb     sp_i
sp2     ldb     sp_i            ; while it sorts before the one before it
        cmpb    sp_lo
        bls     sp5
        ldx     #catord
        lda     b,x
        jsr     catp
        tfr     x,u
        decb
        ldx     #catord
        lda     b,x
        jsr     catp
        exg     x,u             ; X this one, U the one before
        jsr     strcmpi
        bhs     sp5
        ldx     #catord         ; swap them
        ldb     sp_i
        lda     b,x
        decb
        pshs    a
        lda     b,x
        incb
        sta     b,x
        puls    a
        decb
        sta     b,x
        dec     sp_i
        bra     sp2
sp5     ldb     sp_o
        incb
        bra     sp1
sp9     rts

; strcmpi: the strings at X and U compared, any case: C set if X < U, Z if
; the same
strcmpi pshs    d,x,u
scm1    lda     ,u+
        jsr     upcase
        tfr     a,b
        lda     ,x+
        jsr     upcase
        pshs    b
        cmpa    ,s+
        bne     scm9
        tsta
        bne     scm1
scm9    puls    d,x,u,pc

; catpos: B the place of category A in catord
catpos  pshs    a,x
        ldx     #catord
        clrb
cp1     cmpb    ncat
        bhs     cp9
        cmpa    b,x
        beq     cp9
        incb
        bra     cp1
cp9     cmpb    ncat
        blo     cp9b
        clrb
cp9b    puls    a,x,pc

; catstep: A the category after (B 1) or before (B -1) category A in order
catstep pshs    b,x
        pshs    b
        jsr     catpos
        addb    ,s+
        bpl     cs1
        ldb     ncat
        decb
cs1     cmpb    ncat
        blo     cs2
        clrb
cs2     ldx     #catord
        lda     b,x
        puls    b,x,pc

; catletter: A the category chosen when letter A is typed, category B the
; one chosen now.  Letters typed one straight after another make a prefix:
; G R O finds GROCERIES.  A first letter -- or one that, with those before,
; starts no name -- is the next category after B that starts with it, so
; the same letter again steps through them.  B again if none.  Any other
; key in between (getkey counts them in nkeys) starts the prefix afresh.
catletter pshs  b,x,u
        jsr     upcase
        sta     cl_c
        stb     cl_cur
        lda     nkeys           ; the key straight after the last letter,
        deca                    ;   on the category that letter chose?
        cmpa    cl_key
        bne     cl0
        cmpb    cl_cat
        bne     cl0
        ldb     cl_n
        beq     cl0
        cmpb    #CNAMELEN-1
        bhs     cl0
        ldx     #cl_buf         ; then the prefix one letter longer
        lda     cl_c
        sta     b,x
        incb
        stb     cl_n
        lda     cl_cur          ; the first that starts with it, from B on
        jsr     catpos
        stb     cl_start
        stb     cl_i
clp1    ldx     #catord
        ldb     cl_i
        lda     b,x
        sta     cl_cat
        jsr     catp
        ldu     #cl_buf
        ldb     cl_n
clp2    lda     ,x+
        jsr     upcase
        cmpa    ,u+
        bne     clp3
        decb
        bne     clp2
        bra     cl9
clp3    ldb     cl_i
        incb
        cmpb    ncat
        blo     clp4
        clrb
clp4    stb     cl_i
        cmpb    cl_start
        bne     clp1
cl0     lda     cl_c            ; the letter on its own
        sta     cl_buf
        lda     #1
        sta     cl_n
        lda     cl_cur
        jsr     catpos
        stb     cl_start
        stb     cl_i
cl1     ldb     cl_i
        incb
        cmpb    ncat
        blo     cl2
        clrb
cl2     stb     cl_i
        ldx     #catord
        lda     b,x
        sta     cl_cat
        jsr     catp
        lda     ,x
        jsr     upcase
        cmpa    cl_c
        beq     cl9
        lda     cl_i
        cmpa    cl_start
        bne     cl1
        lda     cl_cur          ; none: as it was
        sta     cl_cat
        clr     cl_n
cl9     lda     nkeys
        sta     cl_key
        lda     cl_cat
        puls    b,x,u,pc

; defcats: the categories a new ledger starts with
defcats pshs    d,x,u
        ldx     #CATS
dc0     clr     ,x+
        cmpx    #CATS+CATLEN*MAXCAT
        blo     dc0
        ldx     #CATS+C_TYPE
        lda     #$FF
dc1     sta     ,x
        leax    CATLEN,x
        cmpx    #CATS+CATLEN*MAXCAT
        blo     dc1
        ldx     #defcat
        ldu     #CATS
dc2     lda     ,x+
        bmi     dc9
        sta     C_TYPE,u
        pshs    u
dc3     lda     ,x+
        sta     ,u+
        bne     dc3
        puls    u
        leau    CATLEN,u
        bra     dc2
dc9     lda     #1
        sta     catdirty
        sta     dirty
        puls    d,x,u,pc
defcat  fcb     1
        fcc     "Salary"
        fcb     0,1
        fcc     "Side Income"
        fcb     0,1
        fcc     "Interest"
        fcb     0,0
        fcc     "Housing"
        fcb     0,0
        fcc     "Utilities"
        fcb     0,0
        fcc     "Groceries"
        fcb     0,0
        fcc     "Dining Out"
        fcb     0,0
        fcc     "Transport"
        fcb     0,0
        fcc     "Fuel"
        fcb     0,0
        fcc     "Health"
        fcb     0,0
        fcc     "Insurance"
        fcb     0,0
        fcc     "Phone & Net"
        fcb     0,0
        fcc     "Shopping"
        fcb     0,0
        fcc     "Fun"
        fcb     0,0
        fcc     "Memberships"
        fcb     0,0
        fcc     "Gifts"
        fcb     0,0
        fcc     "Travel"
        fcb     0,0
        fcc     "Education"
        fcb     0,0
        fcc     "Kids"
        fcb     0,0
        fcc     "Pets"
        fcb     0,0
        fcc     "Taxes"
        fcb     0,0
        fcc     "Other"
        fcb     0,$FF

; ---------------------------------------------------------------------------
; the date the ledger works from (there is no clock: it is asked for, the
; last one offered)

askdate jsr     datescr
        rts

; D: the date screen
datescr lda     #T_DATE
        jsr     ttl
        lda     #3
        ldb     #2
        jsr     at
        ldx     #s_dq1
        jsr     puts
        lda     #5
        ldb     #2
        jsr     at
        ldx     #s_dq2
        jsr     puts
        lda     #6
        ldb     #2
        jsr     at
        ldx     #s_dq3
        jsr     puts
        ldx     #s_dfoot
        jsr     footer
        ldd     workdate
        jsr     fmtdate
        ldu     #ebuf
        jsr     strcpy
        lda     #3
        sta     f_row
        lda     #22
        sta     f_col
        lda     #12
        sta     f_w
        lda     #10
        sta     f_max
        lda     #2
        sta     f_mode
        ldx     #ebuf
        stx     f_buf
        lda     #1
        sta     f_fresh
ds1     jsr     dedit           ; (the arrows: + and -)
        cmpa    #K_BRK
        beq     ds9
        cmpa    #'+'
        beq     ds3
        cmpa    #'-'
        beq     ds4
        cmpa    #K_ENTER
        bne     ds1
        ldd     workdate
        std     refdate
        ldx     #ebuf
        jsr     parsdate
        bcc     ds2
        ldx     #s_baddate
        jsr     status
        bra     ds1
ds2     cmpd    workdate
        beq     ds9
        std     workdate
        lda     #1
        sta     catdirty
        sta     dirty
ds9     rts
ds3     lda     #1              ; a day on
        bra     ds5
ds4     lda     #-1             ; a day back
ds5     sta     dsx
        ldd     workdate        ; (from the date in the field)
        std     refdate
        ldx     #ebuf
        jsr     parsdate
        bcs     ds6
        jsr     dstep           ; (the month's own length, leap years)
        bcs     ds1
        jsr     fmtdate
        ldu     #ebuf
        jsr     strcpy
        lda     #1              ; (typing replaces it again)
        sta     f_fresh
        lda     #ROWS-2         ; (any "not a date" gone)
        jsr     clrrow
        bra     ds1
ds6     ldx     #s_baddate
        jsr     status
        bra     ds1
s_dq1   fcc     "Today's date:"
        fcb     0
s_dq2   fcc     "ENTER keeps it, or type 11/9, 11/9/26 or the day."
        fcb     0
s_dq3   fcc     "Up or Right: a day on.  Down or Left: a day back."
        fcb     0
s_dfoot fcc     "{ENTER} use this date {ARROWS} a day {CLEAR} type again"
        fcb     0
s_baddate fcc   "That is not a date."
        fcb     0

; ---------------------------------------------------------------------------
; the summary screen and the main keys

dash    jsr     drawdash
dash1   jsr     getkey
        jsr     upcase
        ldx     #dashkeys
dk1     tst     ,x
        beq     dash1
        cmpa    ,x
        beq     dk2
        leax    3,x
        bra     dk1
dk2     sta     dk_key
        jsr     [1,x]
        jsr     autosave
        bra     dash
dashkeys fcb    'A'
        fdb     addnew
        fcb     'L'
        fdb     register
        fcb     'F'
        fdb     findreg
        fcb     'R'
        fdb     reports
        fcb     'C'
        fdb     catscr
        fcb     'P'
        fdb     payscr
        fcb     'M'
        fdb     postmon
        fcb     'D'
        fdb     datescr
        fcb     'S'
        fdb     dosave
        fcb     'B'
        fdb     bkscr
        fcb     'Q'
        fdb     quit
        fcb     0

; autosave: back on the summary with something changed, it is saved --
; not after S or Q (done, or turned down), nor while a restore waits for S
; (until S, leaving without saving undoes a restore)
autosave lda    dk_key
        cmpa    #'S'
        beq     as9
        cmpa    #'Q'
        beq     as9
        tst     rstpend
        bne     as9
        tst     dirty
        beq     as9
        ldx     #s_saving
        jsr     status
        jsr     saveall
        bcc     as9
        jsr     dkerr
as9     rts

; dosave: S
dosave  tst     dirty
        bne     dsv1
        ldx     #s_nochg
        jsr     status
        jmp     getkey
dsv1    ldx     #s_saving
        jsr     status
        jsr     saveall
        jsr     dkerr
        rts
s_nochg fcc     "Nothing has changed since it was saved. (a key)"
        fcb     0
s_saving fcc    "Saving..."
        fcb     0

; quit: Q -- saved first if wanted, then BASIC
quit    tst     dirty
        beq     qt2
        ldx     #s_qsave
        jsr     ask
        bcs     qt1
        jsr     saveall
        bcc     quitnow
        jsr     dkerr
        rts
qt1     ldx     #s_qsure
        jsr     ask
        bcc     quitnow
        rts
qt2     ldx     #s_qquit
        jsr     ask
        bcs     qt9
quitnow clr     DSKREG          ; BASIC started afresh (cold: Disk BASIC
 ifdef COCO3
        ldx     #mmu0           ; (a CoCo 3: its memory as BASIC had it;
        ldu     #$FFA0          ;   the reset puts the rest back)
qn1     lda     ,x+
        sta     ,u+
        cmpu    #$FFA8
        blo     qn1
 endc
        sta     $FFD8           ;   keeps a copy of each FAT, and must
        sta     $FFDE           ;   not use one from before)
        clr     $0071
        jmp     [$FFFE]
qt9     rts
s_qsave fcc     "Save the changes first? (Y/N)"
        fcb     0
s_qsure fcc     "Leave WITHOUT saving them? (Y/N)"
        fcb     0
s_qquit fcc     "Leave NANO LEDGER for BASIC? (Y/N)"
        fcb     0

; drawdash: the summary
drawdash lda    #T_SUM
        jsr     ttl
        ldd     workdate
        jsr     dunpack
        lda     dm
        sta     ds_m
        lda     dy
        sta     ds_y
        lda     #2              ; the headings
        ldb     #15
        jsr     at
        lda     ds_m
        jsr     prmon
        lda     #32
        jsr     putc
        lda     ds_y
        jsr     pryear
        lda     #2
        ldb     #25
        jsr     at
        lda     ds_y
        jsr     pryear
        ldx     #s_ytd
        jsr     puts
        lda     #2
        ldb     #42
        jsr     at
        ldx     #s_avgmo
        jsr     puts
        lda     #3
        ldb     #1
        jsr     at
        ldx     #s_income
        jsr     puts
        lda     #4
        ldb     #1
        jsr     at
        ldx     #s_spent
        jsr     puts
        lda     #5
        ldb     #1
        jsr     at
        ldx     #s_net
        jsr     puts
        lda     #6
        ldb     #1
        jsr     at
        ldx     #s_saved
        jsr     puts
        lda     ds_m            ; this month
        ldb     ds_y
        jsr     monthsum
        ldb     #10
        jsr     dcol
        lda     #1              ; the year so far
        sta     dm
        sta     dd
        ldb     ds_y
        stb     dy
        jsr     dpack
        std     d_from
        ldd     workdate
        jsr     dunpack
        jsr     dim
        sta     dd
        jsr     dpack
        std     d_to
        jsr     sumrange
        ldb     #23
        jsr     dcol
        jsr     dsmonths        ; and the average month of it
        ldx     #tin
        clra
        ldb     ds_n
        jsr     divw
        ldx     #tout
        clra
        ldb     ds_n
        jsr     divw
        ldb     #36
        jsr     dcol
        jsr     dashchart       ; the last twelve months
        jsr     dashtop         ; this month's biggest spending
        jsr     dashrem         ; monthly payees not entered yet
        ldx     #s_dashf
        jsr     footer
        rts
s_ytd   fcc     " so far"
        fcb     0
s_avgmo fcc     "Average"
        fcb     0
s_income fcc    "Income"
        fcb     0
s_spent fcc     "Spending"
        fcb     0
s_net   fcc     "Net"
        fcb     0
s_saved fcc     "Saved"
        fcb     0
s_dashf fcc     "{A}dd {L}ist {F}ind {R}eports {C}ats {P}ayees {S}ave {B}ackup {Q}uit"
        fcb     0

; dsmonths: ds_n the months of this year the ledger covers: from its
; first transaction this year (or January) to this month
dsmonths pshs   d
        ldd     d_from
        jsr     lbound
        cmpd    nrec
        bhs     dsm1
        jsr     recdate
        jsr     dunpack
        lda     dy
        cmpa    ds_y
        bne     dsm1
        lda     ds_m
        suba    dm
        bcs     dsm1
        inca
        bra     dsm2
dsm1    lda     ds_m
dsm2    sta     ds_n
        puls    d,pc

; dcol: tin, tout, their difference and the share saved in a column ending
; at column B+12, rows 3-6
dcol    pshs    d
        stb     dc_c
        lda     #3
        jsr     at
        ldx     #tin
        clra
        ldb     #13
        jsr     prc
        lda     #4
        ldb     dc_c
        jsr     at
        ldx     #tout
        clra
        ldb     #13
        jsr     prc
        ldx     #tnet           ; net = in - out
        ldu     #tin
        jsr     cpy32
        ldu     #tout
        jsr     sub32
        lda     #5
        ldb     dc_c
        jsr     at
        ldx     #tnet
        lda     #F_PLUS
        ldb     #13
        jsr     prc
        lda     #6
        ldb     dc_c
        jsr     at
        jsr     savedpct
        bcs     dcl9
        ldx     #tpct
        ldb     #13
        jsr     prpct
dcl9    puls    d,pc

; savedpct: tpct the net as tenths of a per cent of tin; carry set if
; there is no income
savedpct pshs   d,x,u
        ldx     #tin
        jsr     iszero32
        beq     svp9
        ldx     #tpct
        ldu     #tnet
        jsr     pctof
        andcc   #$FE
        puls    d,x,u,pc
svp9    orcc    #1
        puls    d,x,u,pc

; pctof: [X] = [U] * 1000 / tin  (tenths of a per cent), signed, without
; running out of bits: both are made small enough first
pctof   pshs    d,y,u
        ldy     #dvn
        exg     x,y
        jsr     cpy32           ; dvn = [U]
        ldu     #tin
        ldx     #dvd
        jsr     cpy32           ; dvd = tin
pt1     ldx     #dvn            ; while |dvn| > 2,000,000: both / 2
        jsr     cpy32t
        ldx     #ptmp
        jsr     abs32
        ldd     ptmp
        cmpd    #$001E
        blo     pt2
        asr     dvn
        ror     dvn+1
        ror     dvn+2
        ror     dvn+3
        asr     dvd
        ror     dvd+1
        ror     dvd+2
        ror     dvd+3
        bra     pt1
pt2     ldx     #dvn
        ldd     #1000
        jsr     mulw
        ldx     #dvd
        jsr     iszero32
        beq     pt3
        jsr     sdiv32
pt3     ldu     #dvn
        exg     x,y             ; X the answer's place
        jsr     cpy32
        puls    d,y,u,pc
cpy32t  pshs    u               ; ptmp = [X]
        tfr     x,u
        ldx     #ptmp
        jsr     cpy32
        tfr     u,x
        puls    u,pc

; dashchart: income (solid) and spending (hatched) for the twelve months to
; this one, rows 8-16
dashchart lda   #8
        ldb     #1
        jsr     at
        ldx     #s_last12
        SETTF   C_HEAD
        jsr     puts
        SETTF   C_TEXT
        jsr     legend
        lda     ds_m            ; from 11 months back
        ldb     ds_y
        jsr     mback11
        clr     ch_n
        ldx     #ch_in          ; the twelve months' sums
dch1    pshs    d,x
        jsr     monthsum
        ldx     2,s
        ldu     #tin
        jsr     cpy32
        leax    48,x
        ldu     #tout
        jsr     cpy32
        puls    d,x
        leax    4,x
        jsr     mnext
        inc     ch_n
        pshs    a
        lda     ch_n
        cmpa    #12
        puls    a
        blo     dch1
        lda     ds_m            ; and their month names
        ldb     ds_y
        jsr     mback11
        std     ch_first
        lda     #12
        sta     ch_n
        lda     #72             ; y top
        sta     ch_top
        lda     #56             ; height
        sta     ch_h
        lda     #40             ; x left
        sta     ch_x
        lda     #18             ; a month's width
        sta     ch_w
        jsr     barchart
        lda     #16
        sta     ch_lrow
        jsr     monlabels
        rts
s_last12 fcc    "THE LAST TWELVE MONTHS"
        fcb     0

;  legend: "# income  % spending" after the cursor
legend  pshs    d,x
        ldb     #3
        jsr     spaces
        lda     #127            ; (a solid block)
        SETTF   C_IN
        jsr     putc
        SETTF   C_TEXT
        ldx     #s_lgi
        jsr     puts
        ldb     #2
        jsr     spaces
        lda     curcol          ; a shaded block
        jsr     dotx
        sta     gx
        lda     currow
        ldb     #8
        mul
        incb
        stb     gy
        lda     #4
        sta     gw
        lda     #6
        sta     gh
        ldx     #P_HALF
        stx     gpat
        jsr     fill
        inc     curcol
        ldx     #s_lgo
        jsr     puts
        puls    d,x,pc
s_lgi   fcc     " income"
        fcb     0
s_lgo   fcc     " spending"
        fcb     0

; mback11: month A year B moved 11 months back.  mnext: one month on.
mback11 pshs    x
        ldx     #11
mb1     deca
        bne     mb2
        lda     #12
        decb
mb2     leax    -1,x
        bne     mb1
        puls    x,pc
mnext   inca
        cmpa    #13
        blo     mn1
        lda     #1
        incb
mn1     rts

; dashtop: the four biggest spending categories this month, with their
; budgets, rows 17-21
dashtop lda     #17
        ldb     #1
        jsr     at
        ldx     #s_top
        SETTF   C_HEAD
        jsr     puts
        SETTF   C_TEXT
        lda     ds_m
        ldb     ds_y
        jsr     monthsum
        jsr     rankexp         ; rank: the spending categories, most first
        clr     dt_i
dt1     lda     dt_i
        cmpa    nrank
        bhs     dt9
        cmpa    #4
        bhs     dt9
        adda    #18
        ldb     #1
        jsr     at
        ldx     #rank
        ldb     dt_i
        lda     b,x
        sta     dt_c
        ldb     #CNAMELEN
        jsr     prcat
        lda     dt_c
        ldb     #4
        mul
        ldx     #cattot
        abx
        clra
        ldb     #10
        jsr     prc
        lda     #1
        jsr     spacea
        lda     dt_c            ; against the budget
        jsr     catp
        ldd     C_BUD,x
        bne     dt2
        ldx     #s_nobud
        jsr     puts
        bra     dt8
dt2     jsr     budbar
dt8     inc     dt_i
        bra     dt1
dt9     tst     nrank
        bne     dt10
        lda     #18
        ldb     #3
        jsr     at
        ldx     #s_nospend
        jsr     puts
dt10    rts

 ifdef COCO3
; bbcol: the budget bar's colour by its length D (77 the budget): green,
; yellow from 90%, orange past it
bbcol   pshs    cc,d
        cmpd    #77
        bhi     bbc1
        cmpd    #69
        bhi     bbc2
        lda     #C_IN
        bra     bbc3
bbc1    lda     #C_OUT
        bra     bbc3
bbc2    lda     #C_HEAD
bbc3    sta     gcol
        puls    cc,d,pc
 endc
s_top   fcc     "THIS MONTH'S BIGGEST SPENDING"
        fcb     0
s_nobud fcc     "(no budget)"
        fcb     0
s_nospend fcc   "Nothing spent yet this month."
        fcb     0
spacea  pshs    b
        tfr     a,b
        jsr     spaces
        puls    b,pc

; budbar: category dt_c's spending (in cattot) against its budget: a bar 16
; characters long at the cursor, then the share
budbar  pshs    d,x,u
        lda     dt_c
        jsr     catp
        ldd     C_BUD,x         ; the budget in cents
        std     bb_bud+2
        ldd     #0
        std     bb_bud
        ldx     #bb_bud
        ldd     #100
        jsr     mulw
        lda     dt_c
        ldb     #4
        mul
        ldx     #cattot
        abx
        tfr     x,u
        ldx     #bb_sp
        jsr     cpy32
        lda     currow          ; the frame: 16 cells, 80 dots
        ldb     #8
        mul
        addb    #1
        stb     gy
        lda     curcol
        jsr     dotx
        sta     gx
        lda     #79
        sta     gw
        lda     #6
        sta     gh
        SETGC   C_GRID
        jsr     frame
        ldx     #bb_sp          ; the filled part: spent / budget * 77
        ldu     #bb_bud
        ldd     #77
        jsr     scale
 ifdef COCO3
        jsr     bbcol
 endc
        cmpd    #77
        bls     bb1
        ldd     #77
bb1     stb     gw
        beq     bb2
        inc     gx
        inc     gy
        lda     #4
        sta     gh
        ldx     #P_SOLID
        stx     gpat
        jsr     fill
        SETGC   C_TEXT
bb2     ldb     curcol
        addb    #17
        stb     curcol
        ldu     #bb_bud         ; the share of the budget (pctof divides by tin)
        ldx     #tin
        jsr     cpy32
        ldx     #tpct
        ldu     #bb_sp
        jsr     pctof
        ldd     #10
        jsr     divw
        jsr     fmtw
        jsr     puts
        lda     #'%'
        jsr     putc
        ldd     tpct
        bne     bb3
        ldd     tpct+2
        cmpd    #100
        bls     bb9
bb3     ldx     #s_over
        jsr     puts
bb9     puls    d,x,u,pc
s_over  fcc     " over!"
        fcb     0

; scale: D = [X] * D / [U] for [X] and [U] positive (the dots of a bar),
; both made small first so nothing overflows; 0 if [U] is 0
scale   pshs    x,y,u
        std     sc_px
        pshs    u
        tfr     x,u
        ldx     #sc_a
        jsr     cpy32           ; sc_a = [X]
        puls    u
        ldx     #sc_b
        jsr     cpy32           ; sc_b = [U]
scl1    ldd     sc_b            ; until both fit 16 bits (and a bit over)
        bne     scl2
        ldd     sc_a
        beq     scl3
scl2    lsr     sc_a
        ror     sc_a+1
        ror     sc_a+2
        ror     sc_a+3
        lsr     sc_b
        ror     sc_b+1
        ror     sc_b+2
        ror     sc_b+3
        bra     scl1
scl3    ldd     sc_b+2
        beq     scl0
        ldx     #sc_a
        ldd     sc_px
        jsr     mulw
        ldx     #sc_a
        ldu     #dvn
        exg     x,u
        jsr     cpy32
        ldd     #0
        std     dvd
        ldd     sc_b+2
        std     dvd+2
        jsr     div32
        ldd     dvn
        bne     scl4
        ldd     dvn+2
        puls    x,y,u,pc
scl4    ldd     #$7FFF
        puls    x,y,u,pc
scl0    ldd     #0
        puls    x,y,u,pc

; rankexp: rank the spending categories with something in cattot, most
; first (nrank of them); rankinc the incomes
rankexp clr     rk_t
        bra     rk0
rankinc lda     #1
        sta     rk_t
rk0     pshs    d,x,y,u
        clr     nrank
        clra
rk1     jsr     catp
        ldb     C_TYPE,x
        cmpb    rk_t
        bne     rk2
        ldb     #4
        pshs    a
        mul
        ldx     #cattot
        abx
        puls    a
        jsr     iszero32
        beq     rk2
        tst     ,x              ; (refunds past what was spent: not ranked)
        bmi     rk2
        ldx     #rank
        ldb     nrank
        sta     b,x
        inc     nrank
rk2     inca
        cmpa    #MAXCAT
        blo     rk1
        lda     #1              ; an insertion sort, biggest first
        sta     rk_o
rk3     ldb     rk_o
        cmpb    nrank
        bhs     rk9
        stb     rk_i
rk4     ldb     rk_i
        beq     rk8
        ldx     #rank
        lda     b,x
        jsr     cttot
        tfr     x,u             ; U this one
        decb
        ldx     #rank
        lda     b,x
        jsr     cttot           ; X the one before
        jsr     cmp32s          ; before < this: swap them
        bcc     rk8
        ldx     #rank
        ldb     rk_i
        lda     b,x
        decb
        pshs    a
        lda     b,x
        incb
        sta     b,x
        decb
        puls    a
        sta     b,x
        dec     rk_i
        bra     rk4
rk8     inc     rk_o
        bra     rk3
rk9     puls    d,x,y,u,pc
; cttot: X category A's total in cattot
cttot   pshs    d
        ldb     #4
        mul
        ldx     #cattot
        abx
        puls    d,pc

; dashrem: the recurring entries due this month by today, not entered yet
dashrem jsr     findmiss
        lda     nmiss
        beq     drm9
        lda     #ROWS-2
        ldb     #1
        jsr     at
        lda     nmiss
        clrb
        exg     a,b
        jsr     prnum
        ldx     #s_miss
        jsr     puts
        lda     ds_m
        jsr     prmon
        lda     #32             ; and today's day: due by Nov 10
        jsr     putc
        ldb     workdate+1
        andb    #31
        clra
        jsr     prnum
        ldx     #s_miss2
        jsr     puts
drm9    rts
s_miss  fcc     " recurring payment(s) due by "
        fcb     0
s_miss2 fcc     ": M adds them."
        fcb     0

; paidin: carry clear if payee Y has a transaction from d_from to d_to
; (a refund does not count: it is not the payment)
paidin  pshs    d,x
        ldd     d_from
        jsr     lbound
        tfr     d,x
        jsr     recad
pi1     cmpx    nrec
        bhs     pi8
        XRDA       
        XRDB       
        cmpd    d_to
        bhi     pi8
        XRDA                    ; its category: a refund?
        sta     pi_c
        XRDA       
        XRDA       
        XRDA       
        XRDA       
        XRDB       
        pshs    y
        cmpd    ,s++
        bne     pi2
        tst     pi_c
        bpl     pi9
pi2     leax    1,x
        bra     pi1
pi8     orcc    #1
        puls    d,x,pc
pi9     andcc   #$FE
        puls    d,x,pc

; postmon: M -- the recurring payments due this month by today and not
; entered yet, entered with their usual amounts on the days they are due.
; One the payee already has an entry for on that day is passed over, so
; nothing goes in twice.
postmon jsr     findmiss
        lda     nmiss
        bne     pm1
        ldx     #s_nomiss
        jsr     status
        jmp     getkey
pm1     lda     #T_ADD
        jsr     ttl
        lda     #2
        ldb     #1
        jsr     at
        ldx     #s_pmhead
        jsr     puts
        clr     pm_i
pm2     lda     pm_i            ; list them
        cmpa    nmiss
        bhs     pm3
        cmpa    #18
        bhs     pm3
        adda    #3
        ldb     #1
        jsr     at
        jsr     pmitem
        inc     pm_i
        bra     pm2
pm3     ldx     #s_pmq
        jsr     ask
        bcs     pm9
        clr     pm_i
pm4     lda     pm_i
        cmpa    nmiss
        bhs     pm8
        jsr     pmitem          ; (fills REC)
        ldd     REC+R_DATE      ; in already on that day?
        std     d_from
        std     d_to
        ldy     REC+R_PAY
        jsr     paidin
        bcc     pm5
        jsr     insrec
        bcs     pm8
        ldd     REC+R_PAY       ; its last entry is this one now
        jsr     getpay
        ldd     REC+R_DATE
        cmpd    PAYB+P_LAST
        bls     pm5
        std     PAYB+P_LAST
        ldd     REC+R_PAY
        jsr     putpay
pm5     inc     pm_i
        bra     pm4
pm8     ldx     #s_pmdone
        jsr     status
        jsr     getkey
pm9     rts
; pmitem: due entry pm_i (miss[]): REC made, and shown at the cursor
pmitem  pshs    d,x
        ldx     #miss
        ldb     pm_i
        lslb
        lslb
        abx
        ldd     2,x
        std     REC+R_DATE
        ldd     ,x
        std     REC+R_PAY
        jsr     getpay
        lda     PAYB+P_CAT
        sta     REC+R_CAT
        ldd     PAYB+P_AMT
        std     REC+R_AMT
        lda     PAYB+P_AMT+2
        sta     REC+R_AMT+2
        ldd     REC+R_DATE
        jsr     fmtds
        jsr     puts
        lda     #32
        jsr     putc
        ldx     #PAYB
        ldb     #LNAMEW
        jsr     putsn
        lda     REC+R_CAT
        ldb     #CNAMELEN
        jsr     prcat
        ldx     #ft
        ldu     #REC+R_AMT
        jsr     ld24
        lda     REC+R_CAT
        jsr     isinc
        bne     pmi2
        jsr     neg32
pmi2    lda     #F_PLUS
        ldb     #10
        jsr     prc
        puls    d,x,pc
s_nomiss fcc    "Every recurring payment due by today is in. (a key)"
        fcb     0
s_pmhead fcc    "Recurring payments due by today, not entered:"
        fcb     0
s_pmq   fcc     "Enter them all as shown? (Y/N)"
        fcb     0
s_pmdone fcc    "Entered. (a key)"
        fcb     0

        include "video.asm"
        include "keys.asm"
        include "num.asm"
        include "xmem.asm"
 ifdef COCO3
        include "xmem3.asm"
 endc
        include "disk.asm"
        include "entry.asm"
        include "list.asm"
lowend
 ifndef COCO3
        org     $8000           ; (LEDGERH.BIN: moved here at load)
 endc
        include "cats.asm"
        include "recur.asm"
        include "report.asm"
        include "backup.asm"
        include "font.asm"
progend
 ifndef COCO3
        org     VARBASE
 endc
        include "vars.asm"
        end     start
