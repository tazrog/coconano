; ===========================================================================
; bg2.asm -- the CoCo 2 edition's building
;
; render draws the whole building into $0400-$83FF: each storey's 32 lines
; from its kind (a list of lines from the pool), the stars and the moon,
; the floor numbers, the shafts, the doors, the lamps and the car.  After
; that bgupd keeps it up to date (with the sprites off it): a lift that
; has moved, a door opened or shut, a lamp shot down, the car driving off.
;
; A lift's inside lines are all alike, so a lift that moves only needs the
; lines at its top and bottom drawn again.  Its lines come shifted for the
; four places in a byte (liftp): a mask of what is not the shaft, then 32
; lines of the car and one of the empty shaft, 4 bytes each.
; ===========================================================================

; storey: D = a line -> B = its storey (A = 0)
storey  lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        clra
        rts

; stline: B = a storey -> D = its top line
stline  clra
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        lslb
        rola
        rts

; ---------------------------------------------------------------------------
render  lda     #NSTOREY-1      ; the storey: from the bottom up
        sta     <t0
rb1     ldb     <t0
        ldx     #kindtab
        lda     b,x
        ldb     #32
        mul
        addd    #kindlns
        std     <w1             ; its 32 lines' numbers
        ldb     <t0
        bsr     stline
        lbsr    scrad
        tfr     d,u
        clr     <t1
rb2     ldx     <w1
        ldb     <t1
        ldb     b,x
        lda     #32
        mul
        addd    #pool
        tfr     d,x
        ldd     ,x
        std     ,u
        ldd     2,x
        std     2,u
        ldd     4,x
        std     4,u
        ldd     6,x
        std     6,u
        ldd     8,x
        std     8,u
        ldd     10,x
        std     10,u
        ldd     12,x
        std     12,u
        ldd     14,x
        std     14,u
        ldd     16,x
        std     16,u
        ldd     18,x
        std     18,u
        ldd     20,x
        std     20,u
        ldd     22,x
        std     22,u
        ldd     24,x
        std     24,u
        ldd     26,x
        std     26,u
        ldd     28,x
        std     28,u
        ldd     30,x
        std     30,u
        leau    32,u
        inc     <t1
        lda     <t1
        cmpa    #32
        blo     rb2
        dec     <t0
        bpl     rb1
        ; the stars and the moon: colour dot, line
        ldy     #stars
rb3     lda     ,y+
        cmpa    #$FF
        beq     rb4
        sta     <g0
        ldb     ,y+
        clra
        lbsr    dot
        bra     rb3
rb4     ; the floor numbers, on the left wall: 2 bytes x 7 each
        lda     #ROOF
        sta     <t0
rb5     ldb     <t0
        bsr     stline
        addd    #9
        lbsr    scrad
        tfr     d,u
        lda     <t0
        ldb     #14
        mul
        addd    #plates
        tfr     d,x
        lda     #7
rb6     ldb     ,x+
        stb     ,u
        ldb     ,x+
        stb     1,u
        leau    32,u
        deca
        bne     rb6
        inc     <t0
        lda     <t0
        cmpa    #GARAGE+1
        blo     rb5
        ; the shafts
        ldx     #CARS
        lda     <ncar
        sta     <t2
rb7     ldd     C_TOP,x
        std     <w0
rb8     ldd     <w0
        std     <w2
        lda     #28
        sta     <t3
rb9     ldd     <w2
        ldb     #32             ; (the shaft's own line)
        lbsr    liftln
        ldd     <w2
        addd    #1
        std     <w2
        dec     <t3
        bne     rb9
        ldd     <w0
        addd    #FLH
        std     <w0
        cmpd    C_BOT,x
        bls     rb8
        ldd     #$FFFF          ; the lifts are drawn by bgupd
        std     C_D0,x
        leax    16,x
        dec     <t2
        bne     rb7
        ; the doors
        ldx     #DOORS
        lda     <ndoor
        beq     rb11
        sta     <t2
rb10    lbsr    drawdoor
        lda     D_V,x
        sta     D_R0,x
        leax    6,x
        dec     <t2
        bne     rb10
rb11    ; the lamps
        ldx     #LAMPS
        lda     <nlamp
        beq     rb13
        sta     <t2
rb12    lbsr    drawlamp
        lda     #1
        sta     L_R0,x
        leax    5,x
        dec     <t2
        bne     rb12
rb13    ; the car
        lda     <gcx
        sta     <gcd
        lbsr    drawcar
        ; each storey's first door and lamp (they are in storey order), so
        ; bgupd need look only at those on the screen
        ldx     #DOORS
        ldu     #DFIRST
        lda     <ndoor
        ldb     #6
        bsr     firsts
        ldx     #LAMPS
        ldu     #LFIRST
        lda     <nlamp
        ldb     #5
        bsr     firsts
        rts

; firsts: X = a table in storey order (the storey its first byte), A = how
; many, B = bytes each, U = 33 bytes: each storey's first entry's number
firsts  sta     <t4
        stb     <t5
        clr     <t1             ; the entry
        clr     <t0             ; the storey
fs1     lda     <t1
        cmpa    <t4
        bhs     fs2
        lda     ,x
        cmpa    <t0
        bhs     fs2
        ldb     <t5
        abx
        inc     <t1
        bra     fs1
fs2     lda     <t1
        sta     ,u+
        inc     <t0
        lda     <t0
        cmpa    #33
        blo     fs1
        rts

; vstor: the storeys on the screen -> A = the first, B = the one after
vstor   ldd     <camd
        lbsr    storey
        tfr     b,a
        addb    #7
        cmpb    #32
        bls     vs1
        ldb     #32
vs1     rts

; liftln: X = a lift, w2 = a line, B = the lift's line to draw there (0-31
; the car, 32 the empty shaft, 33 the floor's own): drawn in its shaft
liftln  pshs    d,x,y,u
        stb     <g2
        lda     C_X,x
        lsra
        anda    #3
        lsla
        ldy     #liftp
        ldy     a,y             ; Y = the mask, then the lines
        lda     C_X,x
        lsra
        lsra
        lsra
        sta     <g1             ; the byte column
        ldd     <w2
        lbsr    scrad
        addb    <g1
        adca    #0
        tfr     d,u
        ldb     <g2
        cmpb    #33
        beq     ll5
        lda     #4
        mul
        addd    #4
        leax    d,y             ; X = the line's 4 bytes (0 outside the shaft)
        lda     ,u
        anda    ,y
        ora     ,x
        sta     ,u
        lda     1,u
        anda    1,y
        ora     1,x
        sta     1,u
        lda     2,u
        anda    2,y
        ora     2,x
        sta     2,u
        lda     3,u
        anda    3,y
        ora     3,x
        sta     3,u
        puls    d,x,y,u,pc
ll5     ; the floor: the storey's own line, in the shaft
        ldd     <w2
        lbsr    patline
        ldb     <g1
        abx
        lda     #4
        sta     <g3
ll6     lda     ,y+
        coma
        anda    ,x+
        sta     <g2
        lda     ,u
        anda    -1,y
        ora     <g2
        sta     ,u+
        dec     <g3
        bne     ll6
        puls    d,x,y,u,pc

; ovcols: g0 = a piece's colour dot: ovc0, ovc1 = the 3 bytes it may cover
ovcols  pshs    a
        lda     <g0
        lsra
        lsra
        sta     <ovc0
        adda    #3
        sta     <ovc1
        puls    a,pc

; drawdoor: X = a door: its picture as it is now
drawdoor
        pshs    d,x,y
        lda     D_X,x
        lsra
        sta     <g0
        ldb     D_S,x
        bsr     stline
        addd    #6
        std     <gw0
        std     <ovl0
        addd    #22
        std     <ovl1
        bsr     ovcols
        lbsr    ovband
        lda     #31
        sta     <g3
        lda     D_V,x
        lsla
        ldy     #dimg
        ldx     a,y
        bsr     putdoor
        puls    d,x,y,pc
dimg    fdb     i_door_b,i_door_r,i_door_o

; putdoor: X = a door's picture (2 bytes across, opaque: only its dots are
; used), g0 = its colour dot, gw0 = its top line.  Each byte is shifted
; into place with one MUL (by 2^(8 - 2 x the shift): the high byte is the
; byte shifted right, the low what spills into the next); only the two
; bytes at its edges are masked.
putdoor pshs    d,x,y,u
        lda     1,x
        sta     <q1             ; lines
        ldy     2,x
        leay    2,y             ; (past the first line's masks)
        ldd     <gw0
        lbsr    scrad
        tfr     d,u
        lda     <g0
        lsra
        lsra
        leau    a,u
        lda     <g0
        anda    #3
        beq     pd5
        deca                    ; X = this shift's left mask, right mask, factor
        ldb     #3
        mul
        ldx     #pdtab
        abx
pd1     lda     2,x
        ldb     ,y
        mul
        sta     <q2             ; the first byte's dots
        stb     <q3             ;   and what spills into the second
        lda     2,x
        ldb     1,y
        mul
        stb     <q4             ; what spills into the third
        ora     <q3
        sta     1,u             ; the middle byte: all door
        lda     ,u
        anda    ,x
        ora     <q2
        sta     ,u
        lda     2,u
        anda    1,x
        ora     <q4
        sta     2,u
        leay    4,y
        leau    32,u
        dec     <q1
        bne     pd1
        puls    d,x,y,u,pc
pd5     ldd     ,y              ; not shifted: the two bytes as they are
        std     ,u
        leay    4,y
        leau    32,u
        dec     <q1
        bne     pd5
        puls    d,x,y,u,pc
; for each shift 1-3: the masks at the left and right edges, the factor
pdtab   fcb     $C0,$3F,64
        fcb     $F0,$0F,16
        fcb     $FC,$03,4

; drawlamp: X = a lamp: drawn, or the wall put back where it was
drawlamp
        pshs    d,x
        lda     L_X,x
        lsra
        sta     <g0
        ldb     L_S,x
        lbsr    stline
        std     <gw0
        std     <ovl0
        addd    #6
        std     <ovl1
        bsr     ovcols
        lbsr    ovband
        lda     #31
        sta     <g3
        tst     L_V,x
        beq     dl1
        ldx     #i_lamp
        lbsr    putimg
        puls    d,x,pc
dl1     ldx     #i_lamp
        lbsr    unimg
        puls    d,x,pc

; drawcar: the getaway car at gcx, cut off at the way out (colour dot 124)
drawcar lda     <gcx
        lsra
        cmpa    #124
        bhs     dc9
        sta     <g0
        ldd     #GARAGE*FLH+11
        std     <gw0
        lda     #30
        sta     <g3
        ldx     #i_getaway
        lbsr    putimg
dc9     rts

; ---------------------------------------------------------------------------
; bgupd: the building brought up to date
bgupd   ; the lifts: each every other frame (half of them a frame), but
        ; the one the spy rides every frame, so he stays on its floor
        ldx     #CARS
        lda     <ncar
        sta     <t3
        clr     <t4             ; its number
bu1     lda     <t4
        inca
        cmpa    <plride
        beq     bu1a
        adda    <frame
        bita    #1
        beq     bu1b
bu1a    lbsr    carupd
bu1b    leax    16,x
        inc     <t4
        dec     <t3
        bne     bu1
        ; the doors on the screen
        bsr     vstor
        ldx     #DFIRST
        ldb     b,x
        lda     a,x
        pshs    a
        subb    ,s
        stb     <t3
        puls    b
        beq     bu4
        lda     #6
        mul
        ldx     #DOORS
        leax    d,x
        tst     <t3
        beq     bu4
bu2     lda     D_R0,x
        cmpa    D_V,x
        beq     bu3
        lda     D_V,x
        sta     D_R0,x
        lbsr    drawdoor
bu3     leax    6,x
        dec     <t3
        bne     bu2
bu4     ; the lamps on the screen
        bsr     vstor
        ldx     #LFIRST
        ldb     b,x
        lda     a,x
        pshs    a
        subb    ,s
        stb     <t3
        puls    b
        lda     #5
        mul
        ldx     #LAMPS
        leax    d,x
        tst     <t3
        beq     bu7
bu5     lda     L_R0,x
        cmpa    L_V,x
        beq     bu6
        lda     L_V,x
        sta     L_R0,x
        lbsr    drawlamp
bu6     leax    5,x
        dec     <t3
        bne     bu5
bu7     ; the car
        lda     <gcd
        cmpa    <gcx
        beq     bu9
        ldd     #GARAGE*FLH+11
        std     <ovl0
        addd    #17
        std     <ovl1
        clr     <ovc0
        lda     #32
        sta     <ovc1
        lbsr    ovband
        lda     <gcd
        ; the garage put back where it was, and the car where it is
        lsra
        cmpa    #124
        bhs     bu8
        sta     <g0
        ldd     #GARAGE*FLH+11
        std     <gw0
        lda     #30
        sta     <g3
        ldx     #i_getaway
        lbsr    unimg
bu8     lda     <gcx
        sta     <gcd
        lbsr    drawcar
bu9     rts

; carupd: X = a lift: drawn again where it has moved
carupd  pshs    x
        ldd     C_D0,x
        cmpd    C_Y,x
        lbeq    cu9
        ; only when it is to be seen, where it is or where it was
        ldd     C_Y,x
        bsr     carvis
        bcc     cu1b
        ldd     C_D0,x
        cmpd    #$FFFF
        lbeq    cu9
        bsr     carvis
        lbcs    cu9
cu1b    ldd     C_D0,x
        cmpd    #$FFFF
        bne     cu2
        ldd     C_Y,x           ; not drawn yet: all of it
        std     <w0
        addd    #32
        std     <w1
        bsr     carband
        bra     cu8
cu2     ; lo, hi = the lower and higher of where it was and is
        ldd     C_D0,x
        cmpd    C_Y,x
        blo     cu3
        ldd     C_Y,x
        std     <w2             ; lo
        ldd     C_D0,x
        std     <w3             ; hi
        bra     cu4
cu3     std     <w2
        ldd     C_Y,x
        std     <w3
cu4     ldd     <w3
        subd    <w2
        cmpd    #24
        bhi     cu6
        ; near: the top lines and the bottom lines
        ldd     <w2
        std     <w0
        ldd     <w3
        addd    #3
        std     <w1
        bsr     carband
        ldd     <w2
        addd    #28
        std     <w0
        ldd     <w3
        addd    #32
        std     <w1
        bsr     carband
        bra     cu8
cu6     ldd     <w2             ; far: everything between
        std     <w0
        ldd     <w3
        addd    #32
        std     <w1
        bsr     carband
cu8     ldx     ,s
        ldd     C_Y,x
        std     C_D0,x
cu9     puls    x,pc

; carvis: D = a lift's top line: C clear if any of it is on the screen
carvis  addd    #32
        subd    <camd
        beq     cvno
        cmpd    #192+32
        bhs     cvno
        andcc   #$FE
        rts
cvno    orcc    #1
        rts

; carband: X = a lift, lines w0 up to w1 of its shaft drawn: the lift's own
; lines where it is, the empty shaft or the floor elsewhere
carband pshs    d,x,y,u
        ldd     <w0             ; (any overlay there off first)
        std     <ovl0
        ldd     <w1
        std     <ovl1
        lda     C_X,x
        lsra
        lsra
        lsra
        sta     <ovc0
        adda    #4
        sta     <ovc1
        lbsr    ovband
        ldd     <w1
        subd    <w0
        lbls    cb9
        ldd     C_Y,x
        std     <gw1            ; the car's top line (w2, w3 are carupd's)
        lda     C_X,x
        lsra
        anda    #3
        lsla
        ldy     #liftp
        ldy     a,y             ; Y = the mask, then the lines
        lda     C_X,x
        lsra
        lsra
        lsra
        sta     <g1             ; the byte column
        ldd     <w0
        lbsr    scrad
        addb    <g1
        adca    #0
        tfr     d,u
cb1     ldd     <w0
        subd    <gw1
        cmpd    #32
        bhs     cb3
        lslb                    ; the car's line B
        lslb
        bra     cb4
cb3     ldd     <w0
        andb    #31
        cmpb    #28
        bhs     cb6
        ldb     #32*4           ; the empty shaft
cb4     leax    4,y
        abx
        lda     ,u
        anda    ,y
        ora     ,x
        sta     ,u
        lda     1,u
        anda    1,y
        ora     1,x
        sta     1,u
        lda     2,u
        anda    2,y
        ora     2,x
        sta     2,u
        lda     3,u
        anda    3,y
        ora     3,x
        sta     3,u
        bra     cb8
cb6     ; the floor: the storey's own line, in the shaft
        ldd     <w0
        lbsr    patline
        ldb     <g1
        abx
        lda     #4
        sta     <g3
        pshs    y,u
cb7     lda     ,y+
        coma
        anda    ,x+
        sta     <g2
        lda     ,u
        anda    -1,y
        ora     <g2
        sta     ,u+
        dec     <g3
        bne     cb7
        puls    y,u
cb8     leau    32,u
        ldd     <w0
        addd    #1
        std     <w0
        cmpd    <w1
        lblo    cb1
cb9     puls    d,x,y,u,pc
