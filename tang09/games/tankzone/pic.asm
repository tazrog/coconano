; ===========================================================================
; pic.asm -- a picture; the controls; the models turned at power-up
; ===========================================================================

; picture: the page being drawn, from where everything is now
picture ldu     <bps            ; first, what this page last had in the view
        lda     PS_YMIN,u
        ldb     PS_YMAX,u
        beq     pi1
        cmpa    PS_YMAX,u
        bhi     pi1
        jsr     clrrows
pi1     jsr     mix
        lda     #255
        sta     <ymin
        clr     <ymax
        lda     #VT
        sta     <clt
        jsr     camera
        jsr     mix
        lda     <gstate         ; (the initials: on a clear screen)
        cmpa    #GS_INIT
        beq     pi2
        jsr     skyline
        jsr     objects
        lda     <gstate
        cmpa    #GS_PLAY
        bne     pi2
        jsr     reticle
pi2     jsr     mix
        tst     <crack
        beq     pi3
        jsr     drcrack
pi3     jsr     overlay
        ldu     <bps
        lda     <ymin
        sta     PS_YMIN,u
        lda     <ymax
        sta     PS_YMAX,u
        jsr     mix
        jmp     hudpage

; overlay: the words over the view: the title's turns, GAME OVER, the
; initials.  Each says which lines it wrote on (A to B), for the clearing.
overlay lda     <gstate
        cmpa    #GS_TITLE
        bne     ov2
        jsr     otitle
        bra     ovy
ov2     cmpa    #GS_OVER
        bne     ov3
        ldx     #s_over
        lda     #12
        ldb     #120
        jsr     btext
        lda     #120
        ldb     #127
        bra     ovy
ov3     cmpa    #GS_INIT
        bne     ov9
        jsr     oinit
ovy     cmpa    <ymin
        bhs     ovy1
        sta     <ymin
ovy1    cmpb    <ymax
        bls     ov9
        stb     <ymax
ov9     rts

; objects: everything on the battlefield in view
objects ldx     #FIELD          ; the obstacles
        ldb     #NFIELD
ob1     pshs    b,x
        jsr     mix
        ldx     1,s
        ldd     F_X,x
        std     <ox
        ldd     F_Z,x
        std     <oz
        ldd     #0
        std     <oy
        lda     F_YAW,x
        clrb
        std     <oyaw
        ldd     F_MOD,x
        std     <omod
        jsr     drawobj
        puls    b,x
        leax    F_SIZE,x
        decb
        bne     ob1
        lda     >etype          ; the enemy
        beq     ob5
        ldd     >ex
        std     <ox
        ldd     >ez
        std     <oz
        ldd     >eyaw
        std     <oyaw
        ldd     #0
        std     <oy
        lda     >etype
        cmpa    #ET_MISS
        bne     ob2
        ldd     >ey
        std     <oy
        ldd     #MD_missile
        bra     ob4
ob2     cmpa    #ET_SUPER
        bne     ob3
        ldd     #MD_stank
        bra     ob4
ob3     ldd     #MD_tank
        std     <omod
        jsr     drawobj
        bcs     ob5             ; (not in view: its dish neither)
        ldd     >eyaw           ; its dish, turning on its post
        jsr     sincos
        lda     <tmp
        sta     <msc
        ldd     #DISH_AT
        jsr     mulsc
        addd    >ex
        std     <ox
        lda     <tmp2
        sta     <msc
        ldd     #DISH_AT
        jsr     mulsc
        addd    >ez
        std     <oz
        lda     <nframe+1
        asla
        asla
        asla
        asla
        clrb
        std     <oyaw
        ldd     #MD_dish
ob4     std     <omod
        jsr     drawobj
ob5     lda     >sstate         ; the saucer (going: flickering)
        beq     ob7
        cmpa    #2
        bne     ob6
        lda     >sfade
        bita    #2
        beq     ob7
ob6     ldd     >sx
        std     <ox
        ldd     >sz
        std     <oz
        ldd     #SAUCER_Y
        std     <oy
        ldd     >syaw
        std     <oyaw
        ldd     #MD_saucer
        std     <omod
        jsr     drawobj
ob7     ldx     #shon           ; the shells
        jsr     dshell
        ldx     #shon+SH_SIZE
        jsr     dshell
        ldx     #CHUNK          ; the pieces of the last one hit
        ldb     #NCHUNK
ob8     tst     CH_LIFE,x
        beq     ob9
        pshs    b,x
        ldd     CH_X,x
        std     <ox
        ldd     CH_Z,x
        std     <oz
        ldd     CH_Y,x
        std     <oy
        ldd     CH_YAW,x
        std     <oyaw
        ldd     CH_MOD,x
        std     <omod
        jsr     drawobj
        puls    b,x
ob9     leax    CH_SIZE,x
        decb
        bne     ob8
        jmp     dburst

; dshell: shell X, if it is out
dshell  tst     SH_ON,x
        beq     dsh9
        ldd     SH_X,x
        std     <ox
        ldd     SH_Z,x
        std     <oz
        ldd     #SHELL_Y
        std     <oy
        ldd     SH_YAW,x
        std     <oyaw
        ldd     #MD_shell
        std     <omod
        jmp     drawobj
dsh9    rts
SAUCER_Y equ    220
SHELL_Y equ     150

; dburst: a shell's flash: eight spokes from where it hit, growing
dburst  lda     >bon
        beq     dbu9
        ldd     >bx
        std     <ox
        ldd     >bz
        std     <oz
        jsr     xform
        bcs     dbu9
        ldd     <zc
        cmpd    #ZNEAR
        blt     dbu9
        std     <vZ
        ldd     <xc
        std     <vX
        jsr     zcode
        bne     dbu9
        ldd     #SHELL_Y-EYE
        std     <vY
        jsr     project
        std     <tmp4           ; the middle
        lda     #7
        suba    >bon
        sta     <cnt            ; how far out
        ldx     #SPOKE
dbu1    lda     ,x+
        cmpa    #$80
        beq     dbu9
        ldb     <cnt
        jsr     smul8
        addd    <tmp4
        std     <px1
        ldd     <tmp4
        std     <px0
        lda     ,x+
        ldb     <cnt
        jsr     smul8
        addd    <tmp3
        std     <py1
        ldd     <tmp3
        std     <py0
        pshs    x
        jsr     line16
        puls    x
        ldd     <tmp4           ; (line16 leaves these be: tmp3 too)
        bra     dbu1
dbu9    rts
SPOKE   fcb     0,-2,1,-1,2,0,1,1,0,2,-1,1,-2,0,-1,-1,$80

; drcrack: the windscreen, broken
drcrack ldx     #CRACK
dc1     lda     ,x+
        cmpa    #$FF
        beq     dc9
        sta     <lx0
        ldd     ,x++
        sta     <ly0
        stb     <lx1
        lda     ,x+
        sta     <ly1
        pshs    x
        jsr     line8
        puls    x
        bra     dc1
dc9     rts

; ---------------------------------------------------------------------------
; readin: the treads (klt, krt: 1 on, $FF back, 0) and the fire button,
; from the sticks (in joystick play) and the keyboard
; readin is called at every field sync (from fspoll), so that a quick tap
; between two steps of the rules is not missed: the fire button is gathered
; into kfacc until the rules take it (rinput), and the last way a tread was
; moved is kept in ktap.
readin  clr     <klt
        clr     <krt
        clr     <kfnow
        clr     <kfknow
        lda     #$FF            ; the sticks' buttons: no column down
        sta     PIA0B
        lda     PIA0A
        coma
        anda    #3
        sta     >kbtn           ; (a button down reads as keys in rows 0-1)
        beq     ri1
        lda     #1
        sta     <kfnow
        sta     <kfacc
ri1     tst     <joymode
        beq     ri2
        jsr     jread
ri2     clra                    ; any key at all in rows 0, 1, 3?  (never
        sta     PIA0B           ;   CLR PIA0B: the 6809's CLR reads it first,
                                ;   and reading $FF02 clears the field
                                ;   sync's flag)
        lda     PIA0A
        coma
        anda    #$0B
        anda    #$FF
        beq     ri8             ; none: nothing to look for
        lda     >kbtn           ; (a button down is in rows 0-1 itself)
        beq     ri2a
        lda     PIA0A
        coma
        anda    #$08
        beq     ri8
ri2a    ldx     #KEYS
ri3     lda     ,x
        beq     ri8
        ldb     1,x             ; a row 0 or 1 key while a button is down:
        cmpb    #4              ;   not to be trusted
        bhs     ri3a
        tst     >kbtn
        bne     ri5
ri3a    sta     PIA0B
        lda     PIA0A
        anda    1,x
        bne     ri5
        ldb     2,x             ; held
        bmi     ri4
        ldu     #KTREAD
        aslb
        lda     b,u
        adda    <klt
        sta     <klt
        incb
        lda     b,u
        adda    <krt
        sta     <krt
        bra     ri5
ri4     lda     #1              ; the space bar fires
        sta     <kfnow
        sta     <kfknow
        sta     <kfacc
        sta     <kfkacc
ri5     leax    3,x
        bra     ri3
ri8     lda     #$FF
        sta     PIA0B
        lda     <klt            ; each tread on, off or back
        bsr     clamp1
        sta     <klt
        lda     <krt
        bsr     clamp1
        sta     <krt
        cmpa    <krtf           ; a tread just moved: a tap counted
        beq     ri9
        sta     <krtf
        tsta
        beq     ri9
        adda    <ktap
        sta     <ktap
ri9     rts

; rinput: the controls for this step of the rules: the treads as they are,
; the fire button if it went down at all since the last step
rinput  lda     <kfire          ; (down now, or gone down since the last step:
        sta     <kfirep         ;   two steps with no field between still see
        lda     <kfacc          ;   it held)
        ora     <kfnow
        sta     <kfire
        lda     <kfkacc
        ora     <kfknow
        sta     <kfirek
        clr     <kfacc
        clr     <kfkacc
        rts
clamp1  tsta
        beq     cl9
        bmi     cl1
        lda     #1
        rts
cl1     lda     #$FF
cl9     rts

; column strobe, row mask, what it does (KTREAD's, or $FF fire)
KEYS    fcb     $F7,$08,0       ; up: both on
        fcb     $EF,$08,1       ; down: both back
        fcb     $DF,$08,2       ; left: round to the left
        fcb     $BF,$08,3       ; right
        fcb     $DF,$01,4       ; E: the left tread on
        fcb     $EF,$01,5       ; D: the left tread back
        fcb     $FD,$02,6       ; I: the right tread on
        fcb     $F7,$02,7       ; K: the right tread back
        fcb     $7F,$08,$FF     ; space: fire
        fcb     0
KTREAD  fcb     1,1,-1,-1,-1,1,1,-1,1,0,-1,0,0,1,0,-1

; jread: the two sticks' up and down, each against two levels on the DAC:
; pushed up (under JLO) is on, pulled down (over JHI) back.  The sound is
; off for it (PIA1 CB2) so the levels and the switching are not heard, and
; the sample due is put back after.
JLO     equ     16*4+2
JHI     equ     48*4+2
jread   orcc    #$10
        lda     #$34
        sta     PIA1CB
        ldb     IRQ_RP
        ldx     #RING
        abx
        lda     #CRA_Y          ; the sticks' up and down
        sta     PIA0CA
        bsr     jaxis           ; the right stick (SEL2 low)
        sta     <krt
        lda     #CRB_L
        sta     PIA0CB
        bsr     jaxis
        sta     <klt
        lda     #CRB_R
        sta     PIA0CB
        lda     #CRA_X
        sta     PIA0CA
        lda     ,x
        sta     DAC
        lda     #$3C
        sta     PIA1CB
        andcc   #$EF
        rts
jaxis   lda     #JLO
        sta     DAC
        ldb     PIA0A           ; bit 7: at or over JLO
        lda     #JHI
        sta     DAC
        lda     PIA0A           ; bit 7: at or over JHI: back
        bmi     ja1
        tstb
        bmi     ja2
        lda     #1              ; under JLO: on
        rts
ja1     lda     #$FF
        rts
ja2     clra
        rts

; ---------------------------------------------------------------------------
; rotall: every model turned to each of its angles, into the extended
; memory: (x, z) turned by the angle, y as it is, each 16 bits.  A model that
; does not repeat as it turns has 256 angles; only the first quarter is
; worked out (into QBUF), since a quarter turn more is the same with x and z
; swapped and one of them negated:
;   angle a + 64:  ( rz, -rx)     a + 128: (-rx, -rz)     a + 192: (-rz,  rx)
QBUF    equ     PAGEB           ; (the second screen is not in use yet)
rotall  ldx     #MODTAB
ral1    ldu     ,x++
        beq     ral9
        pshs    x
        lda     M_XA,u
        sta     >XM0
        ldd     M_XA+1,u
        std     >XM1
        lda     M_AMASK,u
        cmpa    #255
        beq     ralq
        inca                    ; a model that repeats: each angle worked out
        sta     >rcnt
        clr     >rang
ral2    jsr     rangsc
        ldy     M_VPTR,u
        lda     M_NV,u
        sta     >rvn
ral3    jsr     rot1v
        std     >rot2
        lda     >rot1
        sta     >XMD
        lda     >rot1+1
        sta     >XMD
        lda     2,y
        sta     >XMD
        lda     3,y
        sta     >XMD
        lda     >rot2
        sta     >XMD
        lda     >rot2+1
        sta     >XMD
        leay    4,y
        dec     >rvn
        bne     ral3
        inc     >rang
        dec     >rcnt
        bne     ral2
        puls    x
        bra     ral1
ralq    ldx     #QBUF           ; the first quarter, into QBUF
        lda     #64
        sta     >rcnt
        clr     >rang
rq2     jsr     rangsc
        ldy     M_VPTR,u
        lda     M_NV,u
        sta     >rvn
rq3     jsr     rot1v
        std     2,x
        ldd     >rot1
        std     ,x
        leax    4,x
        leay    4,y
        dec     >rvn
        bne     rq3
        inc     >rang
        dec     >rcnt
        bne     rq2
        clr     >rquad          ; then the four quarters out
rq4     ldx     #QBUF
        lda     #64
        sta     >rcnt
rq5     ldy     M_VPTR,u
        lda     M_NV,u
        sta     >rvn
rq6     lda     >rquad
        beq     rqa
        cmpa    #2
        blo     rqb
        beq     rqc
        ldd     2,x             ; (-rz, rx)
        jsr     negd
        bsr     rqout
        ldd     ,x
        bra     rqz
rqb     ldd     2,x             ; (rz, -rx)
        bsr     rqout
        ldd     ,x
        jsr     negd
        bra     rqz
rqc     ldd     ,x              ; (-rx, -rz)
        jsr     negd
        bsr     rqout
        ldd     2,x
        jsr     negd
        bra     rqz
rqa     ldd     ,x              ; (rx, rz)
        bsr     rqout
        ldd     2,x
rqz     sta     >XMD
        stb     >XMD
        leax    4,x
        leay    4,y
        dec     >rvn
        bne     rq6
        dec     >rcnt
        bne     rq5
        inc     >rquad
        lda     >rquad
        cmpa    #4
        blo     rq4
        puls    x
        jmp     ral1
ral9    rts
; rqout: x (D), then y as it is
rqout   sta     >XMD
        stb     >XMD
        lda     2,y
        sta     >XMD
        lda     3,y
        sta     >XMD
        rts
negd    coma
        comb
        addd    #1
        rts
; rangsc: the sine and cosine of angle rang (256 a turn)
rangsc  ldb     >rang
        clra
        aslb
        rola
        pshs    y
        ldy     #SIN9
        leay    d,y
        lda     ,y
        sta     >rs
        lda     128,y
        sta     >rc
        puls    y,pc
; rot1v: the vertex at Y turned: rot1 = x cos + z sin, D = z cos - x sin
; (x and z are kept in eighths: x/8 times a sine of 127 is x / 16, so >> 4)
rot1v   lda     ,y
        ldb     >rc
        bsr     smul8
        std     >rot1
        lda     1,y
        ldb     >rs
        bsr     smul8
        addd    >rot1
        bsr     asr4r
        std     >rot1
        lda     1,y
        ldb     >rc
        bsr     smul8
        std     >rot2
        lda     ,y
        ldb     >rs
        bsr     smul8
        std     >rt3
        ldd     >rot2
        subd    >rt3
        bra     asr4r
asr4r   asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        rts
asr5    asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        rts

; smul8: D = A * B, both signed
smul8   sta     >sma
        stb     >smb
        mul
        tst     >sma
        bpl     sm1
        suba    >smb
sm1     tst     >smb
        bpl     sm2
        suba    >sma
sm2     rts

