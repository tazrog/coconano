; ===========================================================================
; road.asm -- the road, a row at a time, and the mountains
;
; The road is drawn from the foot of the screen up to the horizon, a row at
; a time (r 56 to 1, screen rows 95 to 40).  Each row is a distance ahead
; (ROWI: 3136/r units), and the track's segment there gives the bend: the
; bend adds to the road's slope across a row, the slope to its place, so a
; bend coming makes the far road swing first, and the near road as it
; arrives.  The player's place across moves the road the other way, more
; at the foot than far off: plx x r, which is the slope starting at plx
; and the place at the foot at -57 x plx.
;
; Each row's road is a template: its kerbs, asphalt and centre line already
; in bytes, in the two phases of the stripes and four places in a byte,
; with 32 bytes of grass before and after it (build.py).  So a row is any
; 32 bytes of it, wherever the road is, on the screen or off it: one copy.
; The phase is the row's distance along the track, the stripes 32 units
; long.  The start line is chequered over the road after (startln).
; ===========================================================================

; drawroad: the road on the page being drawn; each row's place into ROWI
drawroad ldd    <camseg
        std     <rseg
        ldd     <camrem
        std     <rrem
        ldx     <camseg
        ldb     2,x
        sex
        std     <rcw
        ldd     <plx            ; a row's step across: the bend's sum, and the
        std     <rdx            ;   player's place (each row up, plx less)
        aslb                    ; the place at the foot: -57 x plx
        rola
        aslb
        rola
        aslb
        rola
        std     <tmp2           ; x 8
        aslb
        rola
        aslb
        rola
        aslb
        rola                    ; x 64
        subd    <tmp2
        addd    <plx
        coma
        comb
        addd    #1
        std     <rx
        lda     #NR
        sta     <rr
        lda     #14
        sta     <rcnt
        ldy     #ROWI+NR*RI_SIZE
        ldx     <bpage
        leax    (HORIZ+NR-1)*32,x
rowlp   ldd     <rrem           ; this row's segment
        subd    RI_DZ,y
        bgt     rw2
        ldu     <rseg
rw1     leau    3,u
        cmpu    #SEGEND
        blo     rw1a
        ldu     #SEGTAB
rw1a    addd    ,u
        ble     rw1
        stu     <rseg
        pshs    d
        ldb     2,u
        sex
        std     <rcw
        puls    d
rw2     std     <rrem
        ldd     <rdx            ; the slope by the bend, the place by the slope
        addd    <rcw
        std     <rdx
        addd    <rx
        std     <rx
        std     RI_CX,y
        addd    RI_K,y          ; the left edge, from the screen's left, x 128
        bvc     rw3
        ldd     #$7FFF          ;   (far off to the right)
rw3     std     <tmp
        asra                    ; its byte
        sta     <rsb
        ldd     <tmp            ; its place in the byte
        aslb
        rola
        anda    #3
        asla
        sta     <rs
        lda     <camz+1         ; the phase: the stripes 32 units long
        adda    RI_Z+1,y
        anda    #$20
        lsra
        lsra
        adda    <rs
        leau    RI_TP,y
        ldu     a,u             ; the template
        ldb     #32             ; the row: from its byte 32 - the edge's,
        subb    <rsb            ;   0 to 32 + its bytes
        bpl     rw4
        clrb
rw4     cmpb    RI_TM,y
        bls     rw5
        ldb     RI_TM,y
rw5     leau    b,u
        ldd     ,u
        std     ,x
        ldd     2,u
        std     2,x
        ldd     4,u
        std     4,x
        ldd     6,u
        std     6,x
        ldd     8,u
        std     8,x
        ldd     10,u
        std     10,x
        ldd     12,u
        std     12,x
        ldd     14,u
        std     14,x
        ldd     16,u
        std     16,x
        ldd     18,u
        std     18,x
        ldd     20,u
        std     20,x
        ldd     22,u
        std     22,x
        ldd     24,u
        std     24,x
        ldd     26,u
        std     26,x
        ldd     28,u
        std     28,x
        ldd     30,u
        std     30,x
        leax    -32,x
        leay    -RI_SIZE,y
        dec     <rcnt
        lbne    rowlp
        jsr     mix
        lda     #14
        sta     <rcnt
        cmpy    #ROWI
        lbne    rowlp

; startln: the start line, chequered across the road, where it is in sight
; (its first 32 units)
startln ldd     #0              ; how far ahead it is
        subd    <camz
        cmpd    #ZFAR
        bhs     sn9
        std     <tmp3
        addd    #32             ; its far edge's row
        cmpd    #ZFAR
        blo     sn1
        ldd     #ZFAR-1
sn1     jsr     rowof
        tsta
        beq     sn9
        sta     <rr
        ldd     <tmp3           ; its near edge's
        cmpd    #ZNEAR
        bhs     sn2
        ldd     #ZNEAR
sn2     jsr     rowof
        sta     <tmp4
sn3     lda     #RI_SIZE        ; a row of it
        ldb     <rr
        mul
        addd    #ROWI
        tfr     d,y
        ldd     RI_CX,y
        addd    RI_K,y
        bvc     sn4
        ldd     #$7FFF
sn4     asra
        sta     <rsb
        ldb     RI_TM,y         ; the bytes inside the kerbs: from the edge's
        subb    #32+2           ;   byte + 1, its bytes - 2
        ble     sn8
        lda     <rsb
        inca
        bpl     sn5
        pshs    a               ; (clipped at the left)
        addb    ,s+
        ble     sn8
        clra
sn5     cmpa    #32             ; (and at the right)
        bge     sn8
        pshs    a
        addb    ,s
        cmpb    #32
        bls     sn6
        ldb     #32
sn6     subb    ,s+
        pshs    b
        tfr     a,b
        clra
        addd    <bpage
        tfr     d,x
        lda     <rr
        adda    #HORIZ-1
        ldb     #32
        mul
        leax    d,x
        puls    b
        lda     <rr             ; yellow, red, yellow, red; the next row the
        lsra                    ;   other way
        lda     #$77
        bcs     sn7
        lda     #$DD
sn7     sta     ,x+
        decb
        bne     sn7
sn8     lda     <rr
        cmpa    <tmp4
        bhs     sn9
        inc     <rr
        bra     sn3
sn9     rts

; ---------------------------------------------------------------------------
; drawpan: the mountains (rows PANROW to the horizon), turned to bgx, if
; this page does not have them so already.  Each of the four places a
; pixel apart is its rows 96 bytes wide: the 64 round, and the first 32
; again, so any 32 from any of the first 64 are in a row.
drawpan ldx     <bps
        ldb     <bgx
        clra
        cmpd    PS_BGX,x
        beq     pn9
        std     PS_BGX,x
        pshs    b
        andb    #3
        aslb
        ldx     #PANA
        ldu     b,x
        puls    b
        lsrb
        lsrb
        leau    b,u
        ldx     <bpage
        leax    PANROW*32,x
        lda     #PANH
        sta     <tmp
pn1     ldd     ,u
        std     ,x
        ldd     2,u
        std     2,x
        ldd     4,u
        std     4,x
        ldd     6,u
        std     6,x
        ldd     8,u
        std     8,x
        ldd     10,u
        std     10,x
        ldd     12,u
        std     12,x
        ldd     14,u
        std     14,x
        ldd     16,u
        std     16,x
        ldd     18,u
        std     18,x
        ldd     20,u
        std     20,x
        ldd     22,u
        std     22,x
        ldd     24,u
        std     24,x
        ldd     26,u
        std     26,x
        ldd     28,u
        std     28,x
        ldd     30,u
        std     30,x
        leau    96,u
        leax    32,x
        lda     <tmp
        anda    #7
        bne     pn2
        jsr     mix
pn2     dec     <tmp
        bne     pn1
pn9     rts
