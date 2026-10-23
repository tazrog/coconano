; ===========================================================================
; view.asm -- the battlefield as the eye sees it
;
; The eye is the player's: at (plx, plz), EYE above the ground, looking along
; plh (65536 to a turn, clockwise from north).  Seen from it, an object at
; (dx, dz) from the eye is at
;
;     zc = dx sin h + dz cos h      (ahead)
;     xc = dx cos h - dz sin h      (to the right)
;
; and its points, turned already to every one of 256 angles in the extended
; memory (rotall), are added to that.  A point at (X, Y, Z) is on the screen
; at x = 128 + 309 X / Z, y = hor - 309 Y / Z, 309 being a 45 degree view
; across 256 pixels; 65536 * 309 / Z comes from the table at RECIP.
;
; A point nearer than ZNEAR, or more than twice as far out to the side as it
; is ahead, is not projected: an edge to it is cut in three dimensions first
; (clip3d), so that nothing projected is ever far off the screen.  The rest
; is cut to the window by line16.
; ===========================================================================

; camera: the sine and cosine of the way the player faces, and the skyline
camera  ldd     <plh            ; 512 steps: plh / 128
        aslb
        rola
        tfr     a,b
        ldx     #SIN9
        bcc     cm1
        leax    256,x
cm1     abx
        lda     ,x
        sta     <csin
        lda     128,x
        sta     <ccos
        ldd     <plh            ; the skyline: 1024 pixels a turn
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        std     <uview
        lda     <hshake
        adda    #HOR0
        sta     <hor
        rts

; mulsc: D = D * msc / 128, signed (msc a sine, -127..127)
mulsc   clr     <msg
        tsta
        bpl     ms1
        com     <msg
        coma
        comb
        addd    #1
ms1     std     <mt
        lda     <msc
        bpl     ms2
        com     <msg
        nega
ms2     sta     <mxh
        ldb     <mt+1
        mul
        std     <macc
        lda     <mt
        ldb     <mxh
        mul
        aslb
        rola
        std     <mt
        lda     <macc+1
        rola
        lda     <macc
        rola
        tfr     a,b
        clra
        addd    <mt
        tst     <msg
        beq     ms9
        coma
        comb
        addd    #1
ms9     rts

; xformz: xform, but carry set as soon as the object is plainly behind
xformz  lda     #1
        sta     <xfbeh
        bsr     xform0
        lda     #0              ; (not clr: the carry is the answer)
        sta     <xfbeh
        rts

; xform: the object at (ox, oz) as the eye sees it: xc, zc, and odist, about
; how far it is (never less than the truth).  Carry set if it is past the far
; plane.
xform   clr     <xfbeh
xform0  ldd     <ox
        subd    <plx
        std     <odx
        bpl     xf1
        coma
        comb
        addd    #1
xf1     std     <tmp            ; |dx|
        ldd     <oz
        subd    <plz
        std     <odz
        bpl     xf2
        coma
        comb
        addd    #1
xf2     std     <tmp2           ; |dz|
        cmpd    <tmp            ; the distance: the more, and half the less
        bhs     xf3
        ldd     <tmp
        ldx     <tmp2
        stx     <tmp
        std     <tmp2
xf3     ldd     <tmp            ; (tmp the less, tmp2 the more)
        lsra
        rorb
        addd    <tmp2
        bcs     xf9
        std     <odist
        cmpd    #ZFAR
        bhi     xf9
xfz     tst     <xfbeh          ; drawobj's: first, by the high bytes
        beq     xfz0            ;   alone, whether it is plainly behind
        lda     <odx            ;   or out to the side (the bytes left off
        ldb     <csin           ;   are worth 360 at most)
        jsr     smul8
        std     <tmp
        lda     <odz
        ldb     <ccos
        jsr     smul8
        addd    <tmp
        cmpd    #-340           ; (2 zq + 360 + 600 < ZNEAR)
        blt     xf9
        std     <tmp2           ; zq
        lda     <odx
        ldb     <ccos
        jsr     smul8
        std     <tmp
        lda     <odz
        ldb     <csin
        jsr     smul8
        std     <tmp4
        ldd     <tmp
        subd    <tmp4           ; xq
        bpl     xfp1
        coma
        comb
        addd    #1
xfp1    std     <tmp
        ldd     <tmp2           ; |xq| against zq / 2 + 900 (all in 2s)
        asra
        rorb
        addd    #900
        cmpd    <tmp
        blt     xf9
xfz0    lda     <csin           ; zc = dx sin + dz cos
        sta     <msc
        ldd     <odx
        bsr     mulsc
        std     <zc
        lda     <ccos
        sta     <msc
        ldd     <odz
        bsr     mulsc
        addd    <zc
        std     <zc
        tst     <xfbeh          ; (drawobj: behind, it is done with)
        beq     xfz1
        addd    #600
        cmpd    #ZNEAR
        blt     xf9
xfz1
        ldd     <odx            ; xc = dx cos - dz sin
        bsr     mulsc
        std     <xc
        lda     <csin
        sta     <msc
        ldd     <odz
        bsr     mulsc
        std     <tmp
        ldd     <xc
        subd    <tmp
        std     <xc
        andcc   #$FE
        rts
xf9     orcc    #1
        rts

; mulr: D = D * R / 65536, signed (R in rh:rl, unsigned)
mulr    tsta
        bpl     mr2
        coma
        comb
        addd    #1
        bsr     mr2
        coma
        comb
        addd    #1
        rts
mr2     sta     <mxh
        stb     <mxl
        tsta
        beq     mr3
        ldb     <rh
        mul
        std     <macc
        lda     <mxh
        ldb     <rl
        mul
        std     <mt
        lda     <mxl
        ldb     <rh
        mul
        addd    <mt
        tfr     a,b
        lda     #0
        rola
        addd    <macc
        rts
mr3     lda     <mxl            ; under 256: (x rh + x rl / 256) / 256
        ldb     <rl
        mul
        sta     <mt+1
        lda     <mxl
        ldb     <rh
        mul
        addb    <mt+1
        adca    #0
        tfr     a,b
        clra
        rts

; project: the point (vX, vY, vZ) to the screen: D = sx, tmp3 = sy
; (vZ at least ZNEAR, |vX| at most 2 vZ)
project ldd     <vZ
        lsra
        rorb
        lsra
        rorb
        andb    #$FE
        ldx     #RECIP
        leax    d,x
        ldd     ,x
        sta     <rh
        stb     <rl
        ldd     <vY
        cmpd    #-EYE           ; on the ground: from the table
        beq     pj1
        bsr     mulr
        std     <tmp3
        clra
        ldb     <hor
        subd    <tmp3
        std     <tmp3
pj0     ldd     <vX
        bsr     mulr
        addd    #128
        rts
pj1     tfr     x,d             ; (X: the point's place in RECIP)
        subd    #RECIP
        lsra
        rorb
        addd    #GYT
        tfr     d,x
        ldb     ,x
        clra
        addb    <hor
        adca    #0
        std     <tmp3
        bra     pj0

; zcode: the point (vX, vZ): A = 1 nearer than ZNEAR, 2 too far right,
; 4 too far left (beyond twice its distance ahead), 0 if it may be projected
zcode   ldd     <vZ
        cmpd    #ZNEAR
        blt     zc1
        cmpd    #$4000          ; (2Z past 32767: no X is that far out)
        bhs     zc0
        aslb                    ; 2 Z
        rola
        std     <tmp4
        ldd     <vX
        bmi     zc2
        cmpd    <tmp4
        bgt     zc3
        clra
        rts
zc2     addd    <tmp4           ; X + 2Z < 0: too far left
        bmi     zc4
        clra
        rts
zc0     clra
        rts
zc1     lda     #1
        rts
zc3     lda     #2
        rts
zc4     lda     #4
        rts

; ---------------------------------------------------------------------------
; drawobj: model omod at (ox, oz), oy off the ground, facing oyaw.  Carry
; set if it was not drawn (behind, far, or out of the view).
drawobj jsr     xformz
        bcs     do9
        ldu     <omod
        ldd     M_RAD,u
        std     <orad
        ldd     <zc             ; behind the near plane altogether?
        addd    <orad
        cmpd    #ZNEAR
        blt     do9
        ldd     <zc             ; out of the view to the side?  (|xc| less its
        addd    <orad           ;   reach against half of zc and its reach:
        lsra                    ;   the view is 0.41 of the way ahead)
        rorb
        std     <tmp
        ldd     <xc
        bpl     do1
        coma
        comb
        addd    #1
do1     subd    <orad
        bmi     do2
        cmpd    <tmp
        bgt     do9
do2     ldd     <oy             ; the height to add to each point
        subd    #EYE
        std     <yc
        ; its points: from the turning, at the angle it is seen at
        ldd     <oyaw
        subd    <plh
        tfr     a,b             ; 256 angles
        andb    M_AMASK,u       ; (63 for those the same each quarter turn)
        lda     M_NV6,u
        mul
        addd    M_XA+1,u
        std     >vxa+1          ; (kept: mix may move the port)
        sta     XM1
        stb     XM2
        lda     M_XA,u
        adca    #0
        sta     >vxa
        sta     XM0
        stb     XM2             ; (the address complete: fetch)
        lda     M_NV,u
        sta     <cnt
        ldu     #VBUF
do3     lda     XMD             ; X = xc + rx
        ldb     XMD
        addd    <xc
        std     <vX
        std     V_X,u
        lda     XMD             ; Y = y + yc
        ldb     XMD
        addd    <yc
        std     <vY
        std     V_Y,u
        lda     XMD             ; Z = zc + rz
        ldb     XMD
        addd    <zc
        std     <vZ
        std     V_Z,u
        jsr     zcode
        sta     V_CODE,u
        bne     do4
        jsr     project
        std     V_SX,u
        ldd     <tmp3
        std     V_SY,u
do4     leau    VSZ,u
        dec     <cnt
        beq     do4z
        lda     <cnt            ; (every 8 points, the sound and the sync:
        anda    #7              ;   mix leaves the extended memory where it
        bne     do3             ;   found it? no: so the address again)
        pshs    u
        jsr     mix
        puls    u
        jsr     xreaddr
        bra     do3
do4z
        ; its edges
        jsr     mix
        ldu     <omod
        lda     M_NE,u
        sta     <cnt
        leau    M_EDGE,u
        stu     <eptr
do5     ldu     <eptr
        ldx     #VBUF+128       ; (the offsets are signed, from VBUF+128)
        ldb     ,u+
        leax    b,x
        ldy     #VBUF+128
        ldb     ,u+
        leay    b,y
        stu     <eptr
        lda     V_CODE,x
        ora     V_CODE,y
        bne     do6
        lda     V_SX,x          ; plainly on the screen: straight to line8
        ora     V_SX,y
        ora     V_SY,x
        ora     V_SY,y
        bne     do5c
        lda     V_SY+1,x
        cmpa    <clt
        blo     do5c
        cmpa    #VB
        bhi     do5c
        sta     <ly0
        lda     V_SY+1,y
        cmpa    <clt
        blo     do5c
        cmpa    #VB
        bhi     do5c
        sta     <ly1
        lda     V_SX+1,x
        sta     <lx0
        lda     V_SX+1,y
        sta     <lx1
        jsr     line8
        bra     do5b
do5c    ldd     V_SX,x
        std     <px0
        ldd     V_SY,x
        std     <py0
        ldd     V_SX,y
        std     <px1
        ldd     V_SY,y
        std     <py1
        jsr     line16
do5b    jsr     mix             ; (each edge: a near one is long)
        dec     <cnt
        bne     do5
do5e
        jsr     mix
        andcc   #$FE
        rts
do6     lda     V_CODE,x
        anda    V_CODE,y
        bne     do5b            ; both past the same plane
        jsr     clip3d
        bra     do5b
do9     orcc    #1
        rts

; xreaddr: the extended memory's port back at the next point of the model
; being read (vxa + 6 x the points done)
xreaddr pshs    u               ; (U: the caller's point buffer)
        ldu     <omod
        lda     M_NV,u
        suba    <cnt
        ldb     #6
        mul
        addd    >vxa+1
        pshs    d
        lda     >vxa
        adca    #0
        sta     XM0
        puls    d
        sta     XM1
        stb     XM2
        puls    u,pc

; clip3d: the edge from point X to point Y, cut to the near and side planes
; in three dimensions, projected and drawn
clip3d  pshs    x,y             ; (a near edge is costly: the sound first)
        jsr     mix
        puls    x,y
        ldd     V_X,x
        std     <ca
        ldd     V_Y,x
        std     <ca+2
        ldd     V_Z,x
        std     <ca+4
        ldd     V_X,y
        std     <cb
        ldd     V_Y,y
        std     <cb+2
        ldd     V_Z,y
        std     <cb+4
        clr     <cpl            ; plane 0: Z - ZNEAR
c3p     jsr     cdist           ; da, db
        ldd     <cda
        bpl     c3a
        ldd     <cdb
        bmi     c3x             ; both behind it: none of the edge left
        ldx     #ca             ; move a: a += (b - a) * -da / (db - da)
        ldy     #cb
        ldd     <cda
        bsr     c3move
        bra     c3n
c3a     ldd     <cdb
        bpl     c3n
        ldx     #cb
        ldy     #ca
        ldd     <cdb
        bsr     c3move
c3n     inc     <cpl
        lda     <cpl
        cmpa    #3
        blo     c3p
        ; both ends now projectable
        ldd     <ca
        std     <vX
        ldd     <ca+2
        std     <vY
        ldd     <ca+4
        std     <vZ
        jsr     project
        std     <px0
        ldd     <tmp3
        std     <py0
        ldd     <cb
        std     <vX
        ldd     <cb+2
        std     <vY
        ldd     <cb+4
        std     <vZ
        jsr     project
        std     <px1
        ldd     <tmp3
        std     <py1
        jmp     line16
c3x     rts

; c3move: the end at X moved along to the end at Y, by d/(d - d'), where D
; is the end's distance (negative) and the other's is in cda/cdb.  The
; fraction is worked to 1/256 (both distances halved till they are bytes)
; and each coordinate moved by its difference times that: a few units out
; at most, which nothing on the screen can show, for a sixtieth of the time
; three long divisions took.
c3move  std     <tmp            ; d (< 0)
        coma
        comb
        addd    #1
        std     <mdb            ; -d
        cmpx    #ca
        bne     c3m1
        ldd     <cdb
        bra     c3m2
c3m1    ldd     <cda
c3m2    addd    <mdb            ; d' - d (> 0)
        std     <mdc
        stx     <cpa
        sty     <cpb
c3s     lda     <mdc            ; both to bytes
        beq     c3t
        lsr     <mdc
        ror     <mdc+1
        lsr     <mdb
        ror     <mdb+1
        bra     c3s
c3t     lda     <mdb+1
        ldb     <mdc+1
        jsr     fracof          ; B: the fraction, 256ths
        stb     <ct
        ldb     #3
        stb     <ccn
c3m3    ldx     <cpb
        ldd     ,x
        ldx     <cpa
        subd    ,x
        bsr     m16u8
        ldx     <cpa
        addd    ,x
        std     ,x
        leax    2,x
        stx     <cpa
        ldx     <cpb
        leax    2,x
        stx     <cpb
        dec     <ccn
        bne     c3m3
        jmp     cdist           ; (the distances again, for the next plane)

; m16u8: D = D * ct / 256 (D signed, ct 0-255)
m16u8   tsta
        bpl     m16a
        coma
        comb
        addd    #1
        bsr     m16a
        coma
        comb
        addd    #1
        rts
m16a    stb     <mxl
        ldb     <ct
        mul
        std     <macc
        lda     <mxl
        ldb     <ct
        mul
        tfr     a,b
        clra
        addd    <macc
        rts

; cdist: the two ends' distances in front of plane cpl: cda, cdb
cdist   ldx     #ca
        bsr     cd1
        std     <cda
        ldx     #cb
        bsr     cd1
        std     <cdb
        rts
cd1     lda     <cpl
        bne     cd2
        ldd     4,x             ; Z - ZNEAR
        subd    #ZNEAR
        rts
cd2     ldd     4,x             ; 2Z - X, or 2Z + X
        cmpd    #$4000          ; (far ahead: well inside either side)
        blt     cd2a
        ldd     #$7FFF
        rts
cd2a    aslb
        rola
        std     <tmp4
        lda     <cpl
        cmpa    #1
        bne     cd3
        ldd     <tmp4
        subd    ,x
        rts
cd3     ldd     <tmp4
        addd    ,x
        rts

; ---------------------------------------------------------------------------
; skyline: the horizon, the mountains and the moon round it, and the
; volcano's fire
skyline lda     <hor
        cmpa    #VT
        blo     sk0
        cmpa    #VB
        bhi     sk0
        clr     <lx0
        ldb     #255
        stb     <lx1
        jsr     hspan
        lda     <hor
        cmpa    <ymin
        bhs     sk0a
        sta     <ymin
sk0a    cmpa    <ymax
        bls     sk0
        sta     <ymax
sk0     ldd     <uview          ; the screen's left edge, on the skyline
        subd    #128
        anda    #3
        std     <uleft
        lsra                    ; from the bucket before it (no piece is
        rorb                    ;   32 wide, so none that starts before
        lsra                    ;   that reaches the screen)
        rorb
        lsra
        rorb
        lsra
        rorb
        andb    #$FE
        tstb
        beq     sk0b
        subb    #2
sk0b    ldx     #SKYB
        abx
        ldx     ,x
        ldd     <uleft
        addd    #256
        std     <tmp4           ; the screen's right edge
sk1     cmpx    #SKYEND
        bhs     sk9z
        ldd     ,x              ; past the right edge: done
        cmpd    <tmp4
        bgt     sk9z
        stx     <eptr
        subd    <uleft          ; x0, -32..255
        std     <px0
        ldd     3,x
        subd    <uleft
        std     <px1
        bmi     sk8             ; all of it left of the screen
        lda     <hor            ; its lines (none below the horizon)
        suba    2,x
        sta     <py0+1
        lda     <hor
        suba    5,x
        sta     <py1+1
        tst     <px0            ; all on the screen: straight to line8
        bne     sk2a
        tst     <px1
        bne     sk2a
        lda     <py0+1
        cmpa    #VT
        blo     sk2a
        lda     <py1+1
        cmpa    #VT
        blo     sk2a
        sta     <ly1
        lda     <py0+1
        sta     <ly0
        lda     <px0+1
        sta     <lx0
        lda     <px1+1
        sta     <lx1
        jsr     line8
        ldx     <eptr
        bra     sk8
sk2a    clr     <py0            ; (lines 0-255: the high bytes are 0)
        clr     <py1
        jsr     line16
        ldx     <eptr
sk8     leax    6,x
        tfr     x,d
        andb    #$18            ; (every 4 pieces or so)
        bne     sk1
        stx     <eptr
        jsr     mix
        ldx     <eptr
        bra     sk1
sk9z
        jsr     mix
        ; the volcano's fire
        ldx     #SPARK
        ldb     #NSPARK
        stb     <cnt
sk9     tst     SP_LIFE,x
        beq     sk11
        ldd     SP_U,x
        subd    <uleft
        anda    #3
        cmpd    #254
        bhi     sk11
        stb     <lx0
        lda     <hor
        suba    SP_H,x
        bcs     sk11
        cmpa    #VT
        blo     sk11
        sta     <ly0
        pshs    x
        jsr     dot
        puls    x
sk11    leax    SP_SIZE,x
        dec     <cnt
        bne     sk9
        rts

; ---------------------------------------------------------------------------
; reticle: the gunsight, steady, or flashing while an enemy is in it
reticle tst     <onaim
        beq     rt1
        lda     <nframe+1       ; in the sights: on and off, 4 a second
        bita    #2
        bne     rt9
rt1     ldx     #RETIC
rt2     lda     ,x+
        beq     rt9
        sta     <lx0
        ldd     ,x++
        sta     <ly0
        stb     <lx1
        lda     ,x+
        sta     <ly1
        pshs    x
        jsr     line8
        puls    x
        bra     rt2
rt9     rts
