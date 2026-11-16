; ===========================================================================
; alien.asm -- the convoy and the aliens that leave it
;
; The convoy sways across the screen as one, its wings beating, and from
; its flanks single aliens peel off: a loop out over the top, then down at
; the ship, steering for it until they are close, firing a few shots on the
; way.  Every so often a flagship comes, with the hornets beside it as its
; escort if there are any.  An alien that misses goes off the bottom of the
; screen, comes back in at the top and drops into its place again -- except
; when only a few are left: then they come round and dive again, over and
; over, as the arcade's did.
;
; An alien out of the convoy flies on its heading (256 a turn, 0 straight
; down, 64 to the right) at its speed (16ths of a line a step); across, a
; colour pixel is two lines wide, so its step across is half its step down
; for the same speed.
; ===========================================================================
PEELN   equ     16              ; steps to loop out of the convoy (8 a step: 128)
SHOTY0  equ     60              ; a diver shoots only between these lines
SHOTY1  equ     140
COMMIT  equ     SHIPY-36        ; ... and stops steering past this one
BACKY   equ     230             ; off the bottom: back in at this line (-26)

; ---------------------------------------------------------------------------
; newconvoy: the convoy as a wave starts: every place filled
newconvoy ldx   #FSLOT
        ldu     #FLAYOUT
        clr     <nleft
nc1     lda     ,u+
        beq     nc2
        lda     #1
        inc     <nleft
nc2     sta     ,x+
        cmpx    #FSLOT+NSLOT
        bne     nc1
        lda     <nleft
        sta     <nhome
        clr     <nout
        clr     <endless
        ldx     #DIVS
nc3     clr     ,x+
        cmpx    #DIVS+NDIV*DV_SIZE
        bne     nc3
        ldd     #(FXMIN+20)*256
        std     <fx
        clr     <fdir
        rts

; convoy: a step of its sway and its wings (tests hold it still: nowave)
convoy  tst     <nowave
        bne     cv3
        ldd     <fx
        tst     <fdir
        bne     cv1
        addd    #$0040
        cmpa    #FXMAX
        blo     cv2
        inc     <fdir
        bra     cv2
cv1     subd    #$0040
        cmpa    #FXMIN
        bhi     cv2
        clr     <fdir
cv2     std     <fx
cv3     dec     <fbt
        bpl     cv9
        lda     #7
        sta     <fbt
        lda     <fbeat
        inca
        anda    #3
        sta     <fbeat
cv9     rts

; slotxy: slot B's middle now: A across (pixels), B down (line)
slotxy  clra
sx1     cmpb    #10
        blo     sx2
        subb    #10
        adda    #FSY
        bra     sx1
sx2     adda    #FTOP+4         ; its row's middle
        pshs    a
        lda     #FSX
        mul
        addb    <fx
        addb    #3
        tfr     b,a
        puls    b,pc

; ---------------------------------------------------------------------------
; launch: the next dives, by the timers
launch  tst     <nowave
        lbne    la9
        tst     <plon
        lbeq    la9
        lda     <nleft          ; the last few: they all dive, again and again
        cmpa    #6
        bhi     la0
        lda     #1
        sta     <endless
la0     ldd     <ftim           ; a flagship's attack
        subd    #1
        std     <ftim
        bne     la2
        jsr     ftime
        jsr     flagatk
la2     ldd     <dtim           ; a single dive
        subd    #1
        std     <dtim
        bne     la9
        jsr     dtime
        lda     <nout           ; (the last few: all of them out at once)
        tst     <endless
        bne     la3
        cmpa    <dmax
        bhs     la9
la3
        jsr     pickflank
        bcs     la9
        jsr     dive1
la9     rts

; dtime, ftime: the timers again (shorter each wave; quick in the last few)
dtime   lda     <wave
        cmpa    #8
        bls     dt1
        lda     #8
dt1     ldb     #7
        mul
        negb
        addb    #78             ; 71 steps on wave 1, down to 22
        tst     <endless
        beq     dt2
        ldb     #14
dt2     pshs    b
        jsr     rnd
        anda    #15
        tfr     a,b
        clra
        addb    ,s+
        adca    #0
        std     <dtim
        rts
ftime   lda     <wave
        cmpa    #8
        bls     ft1
        lda     #8
ft1     ldb     #12
        mul
        negb
        addb    #250            ; 238 steps on wave 1 (8 s), down to 154
        pshs    b
        jsr     rnd
        anda    #31
        tfr     a,b
        clra
        addb    ,s+
        adca    #0
        std     <ftim
        rts

; pickflank: B, an alien in its place at an edge of the convoy (not a
; flagship: they go only with their escorts): one at random from the
; outermost column holding any, from alternate sides; carry set if none
pickflank inc   <kk2
        clr     <kk             ; columns in from the edge
pf1     lda     <kk2            ; the side: left on even, right on odd
        anda    #1
        bne     pf2
        lda     <kk
        bra     pf3
pf2     lda     #9
        suba    <kk
pf3     sta     <tmpk           ; the column; its aliens in place, rows 1-5,
        clr     <dcnt           ;   listed in TBUF
        ldb     <tmpk
        addb    #10
pf4     ldx     #FSLOT
        lda     b,x
        cmpa    #1
        bne     pf5
        ldx     #TBUF
        lda     <dcnt
        stb     a,x
        inc     <dcnt
pf5     addb    #10
        cmpb    #NSLOT
        blo     pf4
        tst     <dcnt
        bne     pf7
        inc     <kk
        lda     <kk
        cmpa    #10
        blo     pf1
        orcc    #1              ; nothing at either edge
        rts
pf7     jsr     rnd             ; one of them
        anda    #7
pf7a    cmpa    <dcnt
        blo     pf8
        suba    <dcnt
        bra     pf7a
pf8     ldx     #TBUF
        ldb     a,x
        andcc   #$FE
        rts

; ---------------------------------------------------------------------------
; dive1: slot B out of the convoy on its own (the loop, then the dive)
dive1   jsr     newdiv
        bcs     dv9
        jsr     divinit
        lda     #DS_PEEL
        sta     D_ST,y
        lda     #SN_DIVE
        jsr     snd
dv9     rts

; newdiv: Y, a free diver; carry set if none
newdiv  ldy     #DIVS
nd1     tst     D_ST,y
        beq     nd2
        leay    DV_SIZE,y
        cmpy    #DIVS+NDIV*DV_SIZE
        bne     nd1
        orcc    #1
        rts
nd2     andcc   #$FE
        rts

; divinit: diver Y set out from slot B: where it is, its kind, its loop
divinit stb     D_SLOT,y
        ldx     #FSLOT
        lda     #2              ; out of the convoy
        sta     b,x
        dec     <nhome
        inc     <nout
        ldx     #FLAYOUT
        lda     b,x
        deca
        sta     D_K,y
        pshs    b
        jsr     slotxy
        sta     D_X,y
        clr     D_X+1,y
        stb     D_Y,y
        clr     D_Y+1,y
        puls    b
        lda     #128            ; heading up, to loop out over the top
        sta     D_A,y
        lda     D_SLOT,y        ; outward: left of the middle turns left
sx5     cmpa    #10             ;   (heading up and on round, the heading
        blo     sx6             ;   growing), right of it right
        suba    #10
        bra     sx5
sx6     ldb     #8
        cmpa    #5
        blo     sx7
        negb
sx7     stb     D_DA,y
        lda     #PEELN
        sta     D_T,y
        lda     <dspd
        sta     D_SPD,y
        lda     <wave           ; shots a dive: 1, 2 from wave 3, 3 from 6
        ldb     #1
        cmpa    #3
        blo     sx8
        incb
        cmpa    #6
        blo     sx8
        incb
sx8     stb     D_SH,y
        clr     D_LEAD,y
        clr     D_OFX,y
        clr     D_ESC,y
        clr     D_ESL,y
        rts

; flagatk: a flagship out with up to two hornets beside it; with no
; flagship left, a hornet on its own
flagatk lda     <nout
        cmpa    #NDIV-3
        bhs     fa9
        jsr     rnd             ; which flagship first
        anda    #1
        ldb     #3
        tsta
        beq     fa1
        ldb     #6
fa1     ldx     #FSLOT
        lda     b,x
        cmpa    #1
        beq     fa2
        eorb    #3^6            ; the other one
        lda     b,x
        cmpa    #1
        beq     fa2
        jsr     pickred         ; no flagship: a hornet alone
        bcs     fa9
        jmp     dive1
fa2     stb     <kk             ; the flagship's slot
        jsr     newdiv
        bcs     fa9
        ldb     <kk
        jsr     divinit
        lda     #DS_PEEL
        sta     D_ST,y
        sty     <dvp
        lda     #SN_DIVE
        jsr     snd
        ; its escorts: the hornets in place under it and beside it (row 1,
        ; its column, the one left and the one right), two at most
        clr     <kk2
        ldb     <kk
        addb    #10-1
        stb     <tmpk
        lda     #3
        sta     <dcnt
fa3     ldb     <tmpk
        ldx     #FSLOT
        lda     b,x
        cmpa    #1
        bne     fa4
        lda     <kk2
        cmpa    #2
        bhs     fa4
        jsr     newdiv
        bcs     fa4
        ldb     <tmpk
        jsr     divinit
        lda     #DS_ESC
        sta     D_ST,y
        lda     <kk             ; its leader: the flagship's slot + 1
        inca
        sta     D_LEAD,y
        ldb     <tmpk           ; across from it: (column - its column) x 8
        subb    <kk
        subb    #10
        lda     #FSX
        tstb
        bpl     fa3a
        negb
        mul
        negb
        bra     fa3b
fa3a    mul
fa3b    stb     D_OFX,y
        inc     <kk2
fa4     inc     <tmpk
        dec     <dcnt
        bne     fa3
        ldy     <dvp            ; the escorts it took
        lda     <kk2
        sta     D_ESC,y
fa9     rts

; pickred: B, a hornet in its place; carry set if none
pickred ldb     #10
pr2     ldx     #FSLOT
        lda     b,x
        cmpa    #1
        bne     pr3
        ldx     #FLAYOUT
        lda     b,x
        cmpa    #2
        beq     pr4
pr3     incb
        cmpb    #20
        blo     pr2
        orcc    #1
        rts
pr4     andcc   #$FE
        rts

; ---------------------------------------------------------------------------
; divers: a step of every alien out of the convoy
divers  ldy     #DIVS
dvs1    lda     D_ST,y
        beq     dvs9
        cmpa    #DS_PEEL
        bne     dvs2
        jsr     peel
        bra     dvs9
dvs2    cmpa    #DS_DIVE
        bne     dvs3
        jsr     dive
        bra     dvs9
dvs3    cmpa    #DS_ESC
        bne     dvs4
        jsr     escort
        bra     dvs9
dvs4    jsr     back
dvs9    leay    DV_SIZE,y
        cmpy    #DIVS+NDIV*DV_SIZE
        bne     dvs1
        rts

; peel: looping out of the convoy
peel    lda     D_A,y
        adda    D_DA,y
        sta     D_A,y
        jsr     fly
        dec     D_T,y
        bne     pl9
        clr     D_A,y           ; heading down: the dive
        lda     #DS_DIVE
        sta     D_ST,y
pl9     rts

; dive: down at the ship, steering for it until close; a few shots
dive    lda     D_Y,y
        cmpa    #COMMIT
        bhs     dvd5
        tst     <plon           ; (with the ship gone: straight on)
        beq     dvd5
        ldb     <plx            ; the heading wanted: 3 a pixel across, 40 at most
        subb    D_X,y
        bvs     dvd5
        tfr     b,a
        bpl     dvd1
        nega
dvd1    cmpa    #13
        bls     dvd2
        lda     #13
dvd2    ldb     #3
        mul                     ; B: 0-39
        lda     <plx
        cmpa    D_X,y
        bhs     dvd3
        negb
dvd3    subb    D_A,y           ; turn toward it, 3 a step at most
        bvs     dvd5
        cmpb    #3
        ble     dvd3a
        ldb     #3
dvd3a   cmpb    #-3
        bge     dvd4
        ldb     #-3
dvd4    addb    D_A,y
        stb     D_A,y
dvd5    jsr     fly
        jsr     dshoot
        lda     D_Y,y           ; off the bottom: back in at the top
        cmpa    #PBOT+8
        blo     dvd9
        cmpa    #BACKY-20
        bhs     dvd9
        jmp     goback
dvd9    rts

; goback: diver Y round to the top of the screen, over its place
goback  lda     #BACKY
        sta     D_Y,y
        clr     D_Y+1,y
        ldb     D_SLOT,y
        jsr     slotxy
        sta     D_X,y
        clr     D_X+1,y
        clr     D_A,y
        lda     #DS_BACK
        sta     D_ST,y
        clr     D_LEAD,y
        rts

; dshoot: a shot from diver Y, now and then, while it is in the band
dshoot  tst     D_SH,y
        beq     dsx9
        tst     <plon
        beq     dsx9
        lda     D_Y,y
        cmpa    #SHOTY0
        blo     dsx9
        cmpa    #SHOTY1
        bhs     dsx9
        jsr     rnd
        anda    #15
        bne     dsx9
        ldx     #BULS
dsx1    tst     B_ON,x
        beq     dsx2
        leax    BU_SIZE,x
        cmpx    #BULS+NBUL*BU_SIZE
        bne     dsx1
dsx9    rts
dsx2    dec     D_SH,y
        lda     #1
        sta     B_ON,x
        lda     D_X,y
        sta     B_X,x
        clr     B_X+1,x
        lda     D_Y,y
        adda    #4
        sta     B_Y,x
        ldb     <plx            ; drifting toward the ship: (its x - ours) x 4 / 256
        subb    D_X,y           ;   a pixel a step, half a pixel at most
        sex
        aslb
        rola
        aslb
        rola
        cmpd    #$0080
        ble     dsx3
        ldd     #$0080
dsx3    cmpd    #-$0080
        bge     dsx4
        ldd     #-$0080
dsx4    std     B_DX,x
        rts

; escort: flying beside its flagship; on its own if the flagship is gone
escort  lda     D_LEAD,y        ; its flagship: the diver out from that slot
        deca
        jsr     findslot
        bcs     es8
        lda     D_ST,x
        cmpa    #DS_BACK
        bne     es1
        jmp     goback          ; it went round: so does the escort
es1     lda     D_A,x           ; its heading, its place beside it
        sta     D_A,y
        lda     D_X,x           ; (4-123 across: under 4, or round past 0)
        adda    D_OFX,y
        cmpa    #200
        bhs     es2
        cmpa    #4
        bhs     es2a
es2     lda     #4
es2a    cmpa    #123
        bls     es3
        lda     #123
es3     sta     D_X,y
        lda     D_X+1,x
        sta     D_X+1,y
        ldd     D_Y,x
        addd    #FSY*256
        std     D_Y,y
        jsr     dshoot
        lda     D_Y,y
        cmpa    #PBOT+8
        blo     es9
        cmpa    #BACKY-20
        bhs     es9
        jmp     goback
es8     clr     D_LEAD,y        ; on its own now
        lda     #DS_DIVE
        sta     D_ST,y
es9     rts

; findslot: X, the diver out from slot A (in flight, not back); carry set
; if none
findslot ldx    #DIVS
fs1     ldb     D_ST,x
        beq     fs2
        cmpa    D_SLOT,x
        beq     fs3
fs2     leax    DV_SIZE,x
        cmpx    #DIVS+NDIV*DV_SIZE
        bne     fs1
        orcc    #1
        rts
fs3     andcc   #$FE
        rts

; back: in from the top, down to its place (or, the last few, a new dive)
back    ldb     D_SLOT,y
        jsr     slotxy          ; A across, B down: its place now
        sta     <tmpk
        stb     <tmp4
        lda     D_X,y           ; toward its column, a pixel a step
        cmpa    <tmpk
        beq     bk2
        blo     bk1
        dec     D_X,y
        bra     bk2
bk1     inc     D_X,y
bk2     clr     D_A,y
        ldd     D_Y,y           ; down at its speed
        addd    #$0180
        std     D_Y,y
        cmpa    #200            ; still above the top
        bhs     bk9
        tst     <plon           ; (with the ship gone, every one goes home)
        beq     bk3
        tst     <endless        ; the last few: round again, diving
        beq     bk3
        cmpa    #PTOP+10
        blo     bk9
        lda     #DS_DIVE
        sta     D_ST,y
        lda     #1
        sta     D_SH,y
        rts
bk3     cmpa    <tmp4           ; at its place: in the convoy again
        blo     bk9
        ldb     D_SLOT,y
        ldx     #FSLOT
        lda     #1
        sta     b,x
        clr     D_ST,y
        inc     <nhome
        dec     <nout
bk9     rts

; fly: diver Y a step along its heading at its speed
fly     lda     D_A,y           ; down: speed x cos / 8 (256ths of a line)
        adda    #64
        ldx     #SIN8
        lda     a,x
        ldb     D_SPD,y
        jsr     smul
        asra
        rorb
        asra
        rorb
        asra
        rorb
        addd    D_Y,y
        std     D_Y,y
        lda     D_A,y           ; across: speed x sin / 16 (256ths of a pixel)
        ldx     #SIN8
        lda     a,x
        ldb     D_SPD,y
        jsr     smul
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        addd    D_X,y
        cmpa    #4              ; kept on the screen
        bge     fl1
        lda     #4
fl1     cmpa    #123
        ble     fl2
        lda     #123
fl2     std     D_X,y
        rts

; smul: D = A (signed) x B (unsigned)
smul    tsta
        bpl     sm1
        nega
        mul
        coma
        comb
        addd    #1
        rts
sm1     mul
        rts

; ---------------------------------------------------------------------------
; shots: a step of the aliens' shots; one that reaches the ship ends it
shots   ldx     #BULS
sh1     tst     B_ON,x
        beq     sh9
        ldd     B_X,x
        addd    B_DX,x
        std     B_X,x
        lda     B_Y,x
        adda    <bspd
        sta     B_Y,x
        cmpa    #PBOT
        bhs     shoff
        cmpa    #253            ; (never round past 255)
        bhs     shoff
        tst     <plon
        beq     sh9
        adda    #2              ; its tip in the ship's lines?
        cmpa    #SHIPY+1
        blo     sh9
        cmpa    #SHIPY+9
        bhi     sh9
        lda     B_X,x           ; and its column within 3 of the middle
        suba    <plx
        bpl     sh2
        nega
sh2     cmpa    #3
        bhi     sh9
        clr     B_ON,x
        pshs    x
        jsr     pdie
        puls    x
        bra     sh9
shoff   clr     B_ON,x
sh9     leax    BU_SIZE,x
        cmpx    #BULS+NBUL*BU_SIZE
        bne     sh1
        rts

; rams: an alien out of the convoy flying into the ship: both gone
rams    tst     <plon
        beq     rm9
        ldy     #DIVS
rm1     lda     D_ST,y
        beq     rm8
        cmpa    #DS_BACK
        beq     rm8
        lda     D_Y,y
        suba    #SHIPY+4
        bpl     rm2
        nega
rm2     cmpa    #8
        bhi     rm8
        lda     D_X,y
        suba    <plx
        bpl     rm3
        nega
rm3     cmpa    #5
        bhi     rm8
        clr     <kk             ; (no points for it)
        jsr     killdiv
        jsr     pdie
        rts
rm8     leay    DV_SIZE,y
        cmpy    #DIVS+NDIV*DV_SIZE
        bne     rm1
rm9     rts

; killdiv: diver Y gone (blown up), its place in the convoy empty; kk the
; points its explosion shows after it (0 none)
killdiv ldb     D_SLOT,y
        ldx     #FSLOT
        clr     b,x
        clr     D_ST,y
        dec     <nleft
        dec     <nout
        lda     D_X,y
        ldb     D_Y,y
        jmp     boom

; ---------------------------------------------------------------------------
; boom: an alien's explosion at A across, B down, kk the points to show
; after it (FLAGPT index + 1, 0 none)
boom    pshs    a,b
        ldx     #EXPS
bo1     tst     E_T,x
        beq     bo2
        leax    EX_SIZE,x
        cmpx    #EXPS+NEXP*EX_SIZE
        bne     bo1
        ldx     #EXPS           ; all in use: the oldest's place
bo2     puls    a,b
        sta     E_X,x
        stb     E_Y,x
        lda     #1
        sta     E_T,x
        lda     #XF_ABOOM
        sta     E_F,x
        lda     <kk
        sta     E_P,x
        rts

; exps: a step of the explosions (16 steps of frames, then 30 of points)
exps    ldx     #EXPS
ex1     lda     E_T,x
        beq     ex9
        inca
        sta     E_T,x
        cmpa    #17
        blo     ex9
        tst     E_P,x
        beq     ex2
        cmpa    #16+30
        blo     ex9
ex2     clr     E_T,x
ex9     leax    EX_SIZE,x
        cmpx    #EXPS+NEXP*EX_SIZE
        bne     ex1
        rts
