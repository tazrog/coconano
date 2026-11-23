; ===========================================================================
; bg.asm -- the building on the screens
;
; render draws the whole building on screen 0 -- each storey's 32 lines
; from its kind (sky, roof, offices, garage, ground), then the shafts, the
; floor numbers, the doors, the lamps and the car -- and copies it to
; screen 1.  After that each screen is kept up to date on its own: bgupd
; draws on the screen being drawn whatever has changed since that screen
; last showed it (a lift that has moved, a door opened or shut, a lamp
; shot down, the car driving off).  Sprites are off the screen then.
;
; A lift is 32 lines.  Its inside lines (3-27) are all alike, so a lift
; that moves only needs the lines at its top and bottom drawn again.
; ===========================================================================

; the kind of each storey: 0 sky, 1 roof, 2 offices, 3 garage, 4 ground
kindtab fcb     0,1
        fcb     2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2
        fcb     3,4
kpat    fdb     K_SKY,K_ROOF,K_OFFICE,K_GARAGE,K_GROUND
kbank   fcb     BK_SKY,BK_ROOF,BK_OFFICE,BK_GARAGE,BK_GROUND
kslab   fcb     1,0,1,2,1       ; which of I_SLABS's floors each kind has
dimg    fdb     I_DOOR_B,I_DOOR_R,I_DOOR_O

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
render  lda     #SCRB0
        sta     <bufblk
        clr     <t0
rb1     ldb     <t0
        ldx     #kindtab
        lda     b,x
        ldx     #kbank
        ldb     a,x
        stb     MMU2
        lsla
        ldx     #kpat
        ldx     a,x
        lda     <t0
        lsra
        sta     MMU4
        ldu     #$8000
        bcc     rb2
        ldu     #$9000
rb2     ldy     #256
rb3     ldd     ,x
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
        leax    16,x
        leau    16,u
        leay    -1,y
        bne     rb3
        inc     <t0
        lda     <t0
        cmpa    #NSTOREY
        blo     rb1
        lda     #BIMG
        sta     MMU2
        ; the floor numbers, on the left wall
        lda     #1
        sta     <t0
rb4     ldb     <t0
        bsr     stline
        addd    #9
        clr     <tx
        pshs    d
        lda     <t0
        ldb     #28
        mul
        addd    #I_PLATES
        tfr     d,y
        puls    d
        lbsr    scrpos
        lda     #7
        ldb     #4
        lbsr    copyrect
        inc     <t0
        lda     <t0
        cmpa    #GARAGE+1
        blo     rb4
        ; the shafts
        ldx     #CARS
        lda     <ncar
        sta     <t1
rb5     pshs    x
        lda     C_X,x
        lsra
        sta     <tx
        ldd     C_TOP,x
        std     <w0
        ldd     C_BOT,x
        std     <w1
rb6     ldd     <w0
        bsr     shaft28
        ldd     <w0
        addd    #FLH
        std     <w0
        cmpd    <w1
        bls     rb6
        puls    x
        leax    16,x
        dec     <t1
        bne     rb5
        ; the doors
        ldx     #DOORS
        lda     <ndoor
        beq     rb8
        sta     <t1
rb7     lbsr    drawdoor
        lda     D_V,x
        sta     D_R0,x
        sta     D_R1,x
        leax    6,x
        dec     <t1
        bne     rb7
rb8     ; the lamps
        ldx     #LAMPS
        lda     <nlamp
        beq     rb10
        sta     <t1
rb9     pshs    x
        lda     L_X,x
        lsra
        sta     <tx
        ldb     L_S,x
        bsr     stline
        ldx     #I_LAMP
        lbsr    putimg
        puls    x
        lda     #1
        sta     L_R0,x
        sta     L_R1,x
        leax    5,x
        dec     <t1
        bne     rb9
rb10    ; the car
        lda     <gcx
        lsra
        sta     <tx
        ldd     #GARAGE*FLH+11
        ldx     #I_GETAWAY
        lbsr    putimg
        lda     <gcx
        sta     <gcd
        sta     <gcd+1
        ; the lifts are drawn by bgupd on each screen
        ldx     #CARS
        lda     <ncar
        sta     <t1
rb11    ldd     #$FFFF
        std     C_D0,x
        std     C_D1,x
        leax    16,x
        dec     <t1
        bne     rb11
        ; screen 1 the same
        clr     <t0
rb12    lda     <t0
        sta     MMU4
        adda    #SCRB1
        sta     MMU5
        ldx     #$8000
        ldu     #$A000
rb13    ldd     ,x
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
        leax    16,x
        leau    16,u
        cmpx    #$A000
        blo     rb13
        inc     <t0
        lda     <t0
        cmpa    #16
        blo     rb12
        rts

; shaft28: D = a storey's top line, tx = column: its 28 lines of shaft
shaft28 lbsr    scrpos
        lda     #28
        sta     <sh
        ldy     #I_SHAFT
sh1     ldd     ,y
        std     ,u
        ldd     2,y
        std     2,u
        ldd     4,y
        std     4,u
        ldd     6,y
        std     6,u
        ldd     8,y
        std     8,u
        ldd     10,y
        std     10,u
        leau    128,u
        dec     <sh
        bne     sh1
        rts

; drawdoor: X = a door: its picture as it is now
drawdoor
        pshs    x
        lda     D_X,x
        lsra
        sta     <tx
        lda     D_V,x
        lsla
        ldy     #dimg
        ldy     a,y
        ldb     D_S,x
        lbsr    stline
        addd    #6
        tfr     y,x
        lbsr    putimg
        puls    x,pc

; ---------------------------------------------------------------------------
; bgupd: bring the screen being drawn up to date
bgupd   lda     #BIMG
        sta     MMU2
        ; the lifts
        ldx     #CARS
        lda     <ncar
        sta     <t3
bu1     lbsr    carupd
        leax    16,x
        dec     <t3
        bne     bu1
        ; the doors
        ldx     #DOORS
        lda     <ndoor
        beq     bu4
        sta     <t3
bu2     ldb     #D_R0
        addb    <back
        lda     b,x
        cmpa    D_V,x
        beq     bu3
        lda     D_V,x
        sta     b,x
        lbsr    drawdoor
bu3     leax    6,x
        dec     <t3
        bne     bu2
bu4     ; the lamps
        ldx     #LAMPS
        lda     <nlamp
        beq     bu7
        sta     <t3
bu5     ldb     #L_R0
        addb    <back
        lda     b,x
        cmpa    L_V,x
        beq     bu6
        lda     L_V,x
        sta     b,x
        lbsr    lampgone        ; (it uses t0-t5)
bu6     leax    5,x
        dec     <t3
        bne     bu5
bu7     ; the car
        ldx     #gcd
        ldb     <back
        lda     b,x
        cmpa    <gcx
        beq     bu9
        lbsr    caroff
        ldx     #gcd
        ldb     <back
        lda     <gcx
        sta     b,x
bu9     rts

; carupd: X = a lift: drawn again on this screen where it has moved
carupd  pshs    x
        ldb     #C_D0
        tst     <back
        beq     cu1
        ldb     #C_D1
cu1     leay    b,x             ; Y = where it is drawn on this screen
        ldd     ,y
        cmpd    C_Y,x
        lbeq    cu9
        ; only when it is to be seen, where it is or where it was
        ldd     C_Y,x
        bsr     carvis
        bcc     cu1b
        ldd     ,y
        cmpd    #$FFFF
        lbeq    cu9
        bsr     carvis
        lbcs    cu9
cu1b    ldd     ,y
        cmpd    #$FFFF
        bne     cu2
        ldd     C_Y,x           ; not drawn yet: all of it
        std     <w0
        addd    #32
        std     <w1
        lbsr    carband
        bra     cu8
cu2     ; lo, hi = the lower and higher of where it was and is
        ldd     ,y
        cmpd    C_Y,x
        blo     cu3
        ldd     C_Y,x
        std     <w2             ; lo
        ldd     ,y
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
        lbsr    carband
        ldd     <w2
        addd    #28
        std     <w0
        ldd     <w3
        addd    #32
        std     <w1
        lbsr    carband
        bra     cu8
cu6     ldd     <w2             ; far: everything between
        std     <w0
        ldd     <w3
        addd    #32
        std     <w1
        lbsr    carband
cu8     ldx     ,s
        ldb     #C_D0
        tst     <back
        beq     cu8a
        ldb     #C_D1
cu8a    leay    b,x
        ldd     C_Y,x
        std     ,y
cu9     puls    x,pc

; carvis: D = a lift's top line: C clear if any of it is on the screen
carvis  addd    #32
        subd    <camy
        beq     cvno
        cmpd    #192+32
        bhs     cvno
        andcc   #$FE
        rts
cvno    orcc    #1
        rts

; carband: X = a lift, lines w0 up to w1 of its shaft drawn: the lift's
; own lines where it is, the shaft or the floor elsewhere
carband
cb0     ldd     <w1
        subd    <w0
        beq     cb9
        bmi     cb9
        cmpd    #48
        bls     cb1
        ldd     #48
cb1     stb     <t4
        lda     C_X,x
        lsra
        sta     <tx
        ldd     <w0
        lbsr    scrpos
cb2     ldd     <w0
        subd    C_Y,x
        cmpd    #32
        blo     cb5             ; the lift
        ldd     <w0
        andb    #31
        cmpb    #28
        bhs     cb3
        ldy     #I_SHAFT
        bra     cb6
cb3     ; the floor: the slab of this storey's kind
        subb    #28
        lda     #128
        mul
        pshs    d
        ldd     <w0
        lbsr    storey
        ldy     #kindtab
        lda     b,y
        ldy     #kslab
        lda     a,y
        lsla                    ; 512 bytes each
        clrb
        addd    ,s++
        addd    #I_SLABS
        addb    <tx
        adca    #0
        tfr     d,y
        bra     cb6
cb5     lda     #12
        mul
        addd    #I_CAR+2
        tfr     d,y
cb6     ldd     ,y
        std     ,u
        ldd     2,y
        std     2,u
        ldd     4,y
        std     4,u
        ldd     6,y
        std     6,u
        ldd     8,y
        std     8,u
        ldd     10,y
        std     10,u
        leau    128,u
        ldd     <w0
        addd    #1
        std     <w0
        dec     <t4
        bne     cb2
        bra     cb0
cb9     rts

; lampgone: X = a lamp: drawn, or the wall put back where it was
lampgone
        pshs    x
        lda     L_X,x
        lsra
        sta     <tx
        ldb     L_S,x
        lbsr    stline
        tst     L_V,x
        beq     lg1
        ldx     #I_LAMP
        lbsr    putimg
        puls    x,pc
lg1     std     <w0
        lda     #2              ; offices
        sta     <t0
        clra
        sta     <t1             ; from line 0
        lda     #6
        sta     <t2             ; 6 lines
        lda     #6
        sta     <t5             ; 6 bytes
        bsr     patch
        lda     #BIMG
        sta     MMU2
        puls    x,pc

; patch: the building's own lines put back: t0 = the kind, w0 = the
; storey's top line, t1 = the first line in it, t2 = lines, tx = column,
; t5 = bytes across
patch   ldx     #kbank
        ldb     <t0
        lda     b,x
        sta     MMU2
        lslb
        ldx     #kpat
        ldx     b,x
        lda     <t1
        ldb     #128
        mul
        leax    d,x
        ldb     <tx
        abx
        ldd     <w0
        addb    <t1
        adca    #0
        lbsr    scrpos
pt1     ldb     <t5
        pshs    x,u
pt2     lda     ,x+
        sta     ,u+
        decb
        bne     pt2
        puls    x,u
        leax    128,x
        leau    128,u
        dec     <t2
        bne     pt1
        rts

; caroff: the getaway car moved: the garage put back and the car drawn
; where it is now, cut off at the way out (column 124)
caroff  lda     b,x             ; (B = back, X = gcd) where it was drawn
        lsra
        sta     <tx
        ldd     #GARAGE*FLH
        std     <w0
        lda     #3
        sta     <t0
        lda     #11
        sta     <t1
        lda     #17
        sta     <t2
        lda     #124
        suba    <tx
        bls     co1
        cmpa    #28
        bls     co0
        lda     #28
co0     sta     <t5
        bsr     patch
co1     lda     #BIMG
        sta     MMU2
        lda     <gcx
        lsra
        cmpa    #124
        bhs     co9
        sta     <tx
        lda     #124
        sta     <t5
        ldd     #GARAGE*FLH+11
        ldx     #I_GETAWAY
        lbsr    putclip
co9     rts
