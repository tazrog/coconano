; ===========================================================================
; play.asm -- the hero: the controls, the physics, the blocks he meets
;
; The physics are the arcade game's, in its own units: positions in 1/4096
; of a pixel (24 bits), speeds in 1/4096 of a pixel a frame (60 a second).
;
;   walking: accelerate $98 a frame to $1900 (1.5625 px), starting at $130;
;     running (here: the way held for RUNDLY frames) $E4 to $2900;
;     let go, $D0 a frame off; turned against, a skid at $1A0 a frame
;   jumping: by the speed at take-off -- under $1000: up at $4000, rising
;     with the button held $200 a frame, else $700; under $2500: $4000,
;     $1E0, $600; faster: $5000, $280, $900.  Falling at most $4800.
;   in the air: the speed only changes by the stick (no friction), up to
;     the speed he left the ground with, turned against at $98/$D0/$E4
;
; There is one button, so it jumps, and running comes from holding a way.
; ===========================================================================
ACC_WALK equ    $0098
ACC_RUN equ     $00E4
DEC_REL equ     $00D0
DEC_SKID equ    $01A0
MAX_WALK equ    $1900
MAX_RUN equ     $2900
MIN_WALK equ    $0130
MAX_FALL equ    $4800
RUNDLY  equ     40
STEP    equ     $6000           ; walking: this much way per step of the legs              ; frames a way is held before he runs
CAM_X   equ     112             ; the camera keeps him this far from the left

; --- the controls -----------------------------------------------------------
; readin: kl kr kd kj, each 0 or 1; kjp what kj was last time
readin  lda     <kj
        sta     <kjp
        clr     <kl
        clr     <kr
        clr     <kd
        clr     <kj
        clr     <kfire
        lda     #$FF            ; the fire buttons, no column down
        sta     PIA0B
        lda     PIA0A
        coma
        anda    #3
        beq     ri1
        inc     <kj
        inc     <kfire
ri1     tst     <joymode
        beq     ri1a
        jsr     joyx
ri1a    ldx     #KEYS
ri2     lda     ,x
        beq     ri9
        sta     PIA0B
        lda     PIA0A
        anda    1,x
        bne     ri3             ; not held
        ldb     2,x
        lda     #1
        ldu     #kl
        sta     b,u
ri3     leax    3,x
        bra     ri2
ri9     lda     #$FF
        sta     PIA0B
        rts
; joyx: the right joystick's left and right, against two thresholds.  The
; DAC is the comparator's other input, so this is done with the interrupt
; off, and the sample due put back on it straight after: the Nano's
; comparator answers at once, so the DAC is off the sound for 10 cycles.
JLO     equ     22*4+2
JHI     equ     41*4+2
joyx    orcc    #$10
        ldb     IRQ_RP          ; the sample due, ready to put back
        ldx     #RING
        abx
        lda     #JLO
        sta     DAC
        ldb     PIA0A           ; bit 7: x > JLO
        lda     #JHI
        sta     DAC
        lda     PIA0A           ; bit 7: x > JHI
        sta     <tmp+1
        lda     ,x
        sta     DAC
        andcc   #$EF
        tstb
        bmi     jx1
        inc     <kl
jx1     tst     <tmp+1
        bpl     jx9
        inc     <kr
jx9     rts

; column strobe, row bit, which (0 kl, 1 kr, 2 kd, 3 kj)
KEYS    fcb     $DF,$08,0       ; left arrow
        fcb     $BF,$08,1       ; right arrow
        fcb     $EF,$08,2       ; down arrow
        fcb     $F7,$08,3       ; up arrow: jump
        fcb     $7F,$08,3       ; space: jump
        fcb     0

; --- the hero -----------------------------------------------------------------
; hinit: at the level's start
hinit   ldd     #2*16*16        ; column 2 (pixel 32), in 1/4096: 32 << 12
        std     <hx             ; hx is 24 bits: 32 * 4096 = $020000
        clr     <hx+2
        ldd     #$0900          ; feet at line 144 (row 9): 144 * 4096 = $090000
        std     <hy
        clr     <hy+2
        ldd     #0
        std     <hspd
        std     <hvy
        std     <hanim
        clr     <hvdir
        clr     <hface
        clr     <hrun
        clr     <hskid
        lda     #1
        sta     <hgnd
        rts

; hupd: one frame of the hero
hupd    tst     <hinv           ; the time he cannot be hurt, a frame less
        beq     hupd0
        dec     <hinv
hupd0   clrb                    ; the way held: 0 none, 1 right, 2 left
        tst     <kr
        beq     hu0
        ldb     #1
hu0     tst     <kl
        beq     hu1
        tstb
        bne     hu0a            ; both: neither
        ldb     #2
        bra     hu1
hu0a    clrb
hu1     stb     <hwant
        ; the run: the way held on the ground, long enough
        tst     <hgnd
        beq     hu2
        cmpb    <hwlast
        bne     hu1a
        tstb
        beq     hu1a
        lda     <hrun
        cmpa    #RUNDLY
        bhs     hu2
        inc     <hrun
        bra     hu2
hu1a    clr     <hrun
hu2     stb     <hwlast
        tst     <hgnd
        lbeq    hair
        ; --- on the ground
        clr     <hskid
        ldb     <hwant
        bne     hg1
        ldd     <hspd           ; nothing held: slow down
        subd    #DEC_REL
        bcc     hg0
        ldd     #0
hg0     std     <hspd
        lbra    hjump
hg1     decb                    ; 0 right, 1 left
        stb     <tmp
        ldd     <hspd
        beq     hg2             ; standing: off the way he wants
        lda     <hvdir
        cmpa    <tmp
        bne     hg5             ; against the way he goes: a skid
hg2     lda     <tmp
        sta     <hvdir
        sta     <hface
        ldx     #ACC_WALK       ; along it: faster
        ldy     #MAX_WALK
        lda     <hrun
        cmpa    #RUNDLY
        blo     hg3
        ldx     #ACC_RUN
        ldy     #MAX_RUN
hg3     sty     <tmp2
        stx     <tmp
        ldd     <hspd
        cmpd    <tmp2
        bhi     hg4a            ; over the top speed (a run let go): ease off
        addd    <tmp
        cmpd    #MIN_WALK
        bhs     hg3a
        ldd     #MIN_WALK
hg3a    cmpd    <tmp2
        bls     hg4
        ldd     <tmp2
hg4     std     <hspd
        lbra    hjump
hg4a    subd    #DEC_REL
        cmpd    <tmp2
        bhs     hg4
        ldd     <tmp2
        bra     hg4
hg5     inc     <hskid
        ldd     <hspd
        subd    #DEC_SKID
        bhi     hg6
        ldd     #0              ; stopped: he turns round
        lda     <tmp
        sta     <hvdir
        sta     <hface
        clr     <hskid
        ldd     #0
hg6     std     <hspd
        lbra    hjump
        ; --- in the air
hair    ldb     <hwant
        lbeq    hfall
        decb
        stb     <tmp
        ldd     <hspd
        beq     ha1
        lda     <hvdir
        cmpa    <tmp
        bne     ha4
ha1     lda     <tmp            ; along the way he goes
        sta     <hvdir
        ldx     #ACC_WALK
        ldd     <hspd
        cmpd    #MAX_WALK
        blo     ha2
        ldx     #ACC_RUN
ha2     stx     <tmp
        addd    <tmp
        cmpd    <hmax
        bls     ha3
        ldd     <hmax
ha3     std     <hspd
        bra     hfall
ha4     ldx     #ACC_RUN        ; against it
        ldd     <hspd
        cmpd    #MAX_WALK
        bhs     ha5
        ldx     #ACC_WALK
        tst     <hjfast
        beq     ha5
        ldx     #DEC_REL
ha5     stx     <tmp
        subd    <tmp
        bcc     ha6
        ldd     #0
ha6     std     <hspd
        bra     hfall
        ; --- a jump
hjump   tst     <kj
        beq     hfall
        tst     <kjp
        bne     hfall           ; held from before: not a new jump
        ldx     #JUMPT
        ldd     <hspd
        cmpd    #$1000
        blo     hj1
        leax    6,x
        cmpd    #$2500
        blo     hj1
        leax    6,x
hj1     ldd     ,x
        coma
        comb
        addd    #1
        std     <hvy            ; upward
        ldd     2,x
        std     <hholdg
        ldd     4,x
        std     <hfallg
        ldd     #MAX_WALK
        lda     <hrun
        cmpa    #RUNDLY
        blo     hj2
        ldd     #MAX_RUN
hj2     std     <hmax
        clr     <hjfast
        ldd     <hspd
        cmpd    #$1D00
        blo     hj3
        inc     <hjfast
hj3     clr     <hgnd
        clr     <hskid
        lda     #FX_JUMP
        jsr     sfx
        lda     #1
        sta     <hjumped
        ; --- gravity
hfall   tst     <hgnd
        bne     hf2
        ldd     <hfallg         ; rising with the button held: the light pull
        tst     <hvy
        bpl     hf1
        tst     <kj
        beq     hf1
        ldd     <hholdg
hf1     addd    <hvy
        bvc     hf1a
        ldd     #MAX_FALL
hf1a    cmpd    #MAX_FALL
        ble     hf1b
        ldd     #MAX_FALL
hf1b    std     <hvy
        bra     hmove
hf2     ldd     #$0100          ; on the ground: a little pull, so the
        std     <hvy            ; feet test runs every frame
        ldd     #$0700
        std     <hfallg         ; (walking off an edge falls at the full pull)
        ; --- move across, then up and down, meeting the blocks
hmove   ldd     <hspd
        beq     hm3
        tst     <hvdir
        bne     hm1
        addd    <hx+1
        std     <hx+1
        bcc     hm2
        inc     <hx
        bra     hm2
hm1     std     <tmp
        ldd     <hx+1
        subd    <tmp
        std     <hx+1
        bcc     hm2
        dec     <hx
hm2     jsr     hcolx
        jsr     fspoll          ; (a page waiting shown at the sync)
hm3     ldd     <hvy            ; sign-extended into the 24 bits
        tfr     a,b
        sex
        sta     <tmp            ; 0 or $FF
        ldd     <hvy
        addd    <hy+1
        std     <hy+1
        lda     <hy
        adca    <tmp
        sta     <hy
        jsr     hcoly
        jsr     hcam
        jmp     hanimate

; hpos: his pixel position: hpx (left), hfeet (the line under his feet),
; htop
hpos    ldd     <hx             ; (hx >> 12): the top 16 bits >> 4
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        std     <hpx
        ldd     <hy
        asra
        rorb
        asra
        rorb
        asra
        rorb
        asra
        rorb
        std     <hfeet
        ldb     #16
        tst     <hbig
        beq     hp1
        ldb     #32
hp1     stb     <hh
        ldd     <hfeet
        subb    <hh
        sbca    #0
        std     <htop
        rts

; setx: hx from hpx; sety: hy from hfeet
setx    ldd     <hpx
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        std     <hx
        clr     <hx+2
        rts
sety    ldd     <hfeet
        aslb
        rola
        aslb
        rola
        aslb
        rola
        aslb
        rola
        std     <hy
        clr     <hy+2
        rts

; hcolx: his side into a block, or the screen's left edge
hcolx   jsr     hpos
        ldd     <camx           ; never off the left of the screen
        subd    #3
        cmpd    <hpx
        ble     hx0
        std     <hpx
        jsr     setx
        tst     <hvdir
        beq     hx0
        ldd     #0
        std     <hspd
hx0     ldd     <hpx            ; the side he moves to
        addd    #12
        tst     <hvdir
        beq     hx1
        ldd     <hpx
        addd    #3
hx1     std     <cx
        ldd     <hfeet          ; tested 4 lines over his feet, then up
        subd    #4
        std     <cy
hx2     jsr     cellat
        bita    #F_SOLID
        bne     hx5
        ldd     <cy
        subd    #12
        std     <cy
        subd    <htop
        cmpd    #4
        bge     hx2
        rts
hx5     ldd     <cx             ; out to the block's edge
        andb    #$F0
        tst     <hvdir
        bne     hx6
        subd    #13
        bra     hx7
hx6     addd    #13
hx7     std     <hpx
        jsr     setx
        ldd     #0
        std     <hspd
        rts

; hcoly: his feet on a block, or his head into one
hcoly   jsr     hpos
        tst     <hvy
        bmi     hy5
        ldd     <hpx            ; the feet: two points
        addd    #4
        std     <cx
        ldd     <hfeet
        std     <cy
        jsr     cellat
        bita    #F_SOLID
        bne     hy2
        ldd     <hpx
        addd    #11
        std     <cx
        jsr     cellat
        bita    #F_SOLID
        bne     hy2
        clr     <hgnd           ; nothing under him
        rts
hy2     ldd     <cy             ; on the block's top
        andb    #$F0
        std     <hfeet
        jsr     sety
        ldd     #0
        std     <hvy
        lda     #1
        sta     <hgnd
        clr     <hjumped
        rts
hy5     ldd     <hpx            ; rising: his head, one point in the middle
        addd    #8
        std     <cx
        ldd     <htop
        std     <cy
        jsr     cellat
        bita    #F_SOLID
        beq     hy9
        pshs    a
        ldd     <cy             ; under the block
        andb    #$F0
        addd    #16
        addb    <hh
        adca    #0
        std     <hfeet
        jsr     sety
        ldd     #0
        std     <hvy
        puls    a               ; and the block knows it was hit
        jmp     hbump
hy9     rts

; cellat: the flags of the block at pixel (cx, cy) of the play area: A.
; Above the top or below the bottom is open sky.
cellat  ldd     <cy
        bmi     ca9
        cmpd    #ROWS*16
        bhs     ca9
        lsrb
        lsrb
        lsrb
        lsrb
        stb     <tmp
        ldd     <cx
        bmi     ca9
        lsra                    ; the column: cx / 16
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        cmpb    <lw
        bhs     ca9
        lda     #16
        mul
        addb    <tmp
        adca    #0
        addd    #MAP
        tfr     d,x
        ldb     ,x
        ldx     #FLAGS
        lda     b,x
        rts
ca9     clra
        rts

; hcam: the camera follows him to the right, never back
hcam    jsr     hpos
        ldd     <hpx
        subd    <camx
        cmpd    #CAM_X
        ble     hcm9
        ldd     <hpx
        subd    #CAM_X
        cmpd    <cammax
        bls     hcm1
        ldd     <cammax
hcm1     std     <camx
hcm9     rts

; hanimate: which picture he is
hanimate lda    <hgnd
        bne     hn1
        tst     <hjumped
        beq     hn9             ; walked off an edge: as he was
        ldb     #4              ; jumping
        bra     hn8
hn1     tst     <hskid
        beq     hn2
        ldb     #5
        bra     hn8
hn2     ldd     <hspd
        bne     hn3
        clrb                    ; standing
        bra     hn8
hn3     addd    <hanim          ; walking: the legs as fast as he goes
        cmpd    #STEP
        blo     hn4
        subd    #STEP
        std     <hanim
        inc     <hstep
        lda     <hstep
        cmpa    #3
        blo     hn5
        clr     <hstep
        bra     hn5
hn4     std     <hanim
hn5     ldb     <hstep
        incb
hn8     stb     <hpic
hn9     rts

; hdraw: him onto the back page
hdraw   jsr     hpos
        tst     <hinv           ; just hurt: seen every other frame
        beq     hd0
        lda     <hinv
        anda    #2
        beq     hd0
        rts
hd0     tst     <hdead
        beq     hd0a
        ldd     #SP_HERO_DEAD&$FFFF
        std     <sp_a+1
        lda     #SP_HERO_DEAD>>16
        sta     <sp_a
        bra     hd3
hd0a    ldb     <hpic
        tst     <hface
        beq     hd1
        addb    #6              ; the left-facing ones follow
hd1     ldx     #HPICS
        tst     <hbig
        beq     hd2
        ldx     #BPICS
hd2     abx                     ; three bytes an entry
        abx
        abx
        lda     ,x
        sta     <sp_a
        ldd     1,x
        std     <sp_a+1
hd3     lda     <hh
        sta     <sp_h
        ldd     <hpx
        subd    <rcamx
        asra
        rorb
        std     <sp_x
        ldd     <htop
        addd    #16
        std     <sp_y
        jmp     drawspr

; the hero's pictures: stand, walk 1-3, jump, skid, then the same facing left
HPICS   fcb     SP_HERO_STAND>>16
        fdb     SP_HERO_STAND&$FFFF
        fcb     SP_HERO_WALK1>>16
        fdb     SP_HERO_WALK1&$FFFF
        fcb     SP_HERO_WALK2>>16
        fdb     SP_HERO_WALK2&$FFFF
        fcb     SP_HERO_WALK3>>16
        fdb     SP_HERO_WALK3&$FFFF
        fcb     SP_HERO_JUMP>>16
        fdb     SP_HERO_JUMP&$FFFF
        fcb     SP_HERO_SKID>>16
        fdb     SP_HERO_SKID&$FFFF
        fcb     SP_HERO_STAND_L>>16
        fdb     SP_HERO_STAND_L&$FFFF
        fcb     SP_HERO_WALK1_L>>16
        fdb     SP_HERO_WALK1_L&$FFFF
        fcb     SP_HERO_WALK2_L>>16
        fdb     SP_HERO_WALK2_L&$FFFF
        fcb     SP_HERO_WALK3_L>>16
        fdb     SP_HERO_WALK3_L&$FFFF
        fcb     SP_HERO_JUMP_L>>16
        fdb     SP_HERO_JUMP_L&$FFFF
        fcb     SP_HERO_SKID_L>>16
        fdb     SP_HERO_SKID_L&$FFFF
BPICS   fcb     SP_BIG_STAND>>16
        fdb     SP_BIG_STAND&$FFFF
        fcb     SP_BIG_WALK1>>16
        fdb     SP_BIG_WALK1&$FFFF
        fcb     SP_BIG_WALK2>>16
        fdb     SP_BIG_WALK2&$FFFF
        fcb     SP_BIG_WALK3>>16
        fdb     SP_BIG_WALK3&$FFFF
        fcb     SP_BIG_JUMP>>16
        fdb     SP_BIG_JUMP&$FFFF
        fcb     SP_BIG_SKID>>16
        fdb     SP_BIG_SKID&$FFFF
        fcb     SP_BIG_STAND_L>>16
        fdb     SP_BIG_STAND_L&$FFFF
        fcb     SP_BIG_WALK1_L>>16
        fdb     SP_BIG_WALK1_L&$FFFF
        fcb     SP_BIG_WALK2_L>>16
        fdb     SP_BIG_WALK2_L&$FFFF
        fcb     SP_BIG_WALK3_L>>16
        fdb     SP_BIG_WALK3_L&$FFFF
        fcb     SP_BIG_JUMP_L>>16
        fdb     SP_BIG_JUMP_L&$FFFF
        fcb     SP_BIG_SKID_L>>16
        fdb     SP_BIG_SKID_L&$FFFF

; --- what happens to him ----------------------------------------------------
; hbounce: off an enemy's head: up, as a small jump (higher with the button)
hbounce ldd     #-$4000
        std     <hvy
        ldd     #$0200
        std     <hholdg
        ldd     #$0700
        std     <hfallg
        clr     <hgnd
        lda     #1
        sta     <hjumped
        rts

; hgrow: a mushroom: big, if not already
hgrow   lda     #FX_GROW
        jsr     sfx
        tst     <hbig
        bne     hgr9
        inc     <hbig
        lda     #32
        sta     <hh
hgr9    rts

; hhurt: touched by an enemy: big goes small (and is safe a moment), small
; is lost
hhurt   tst     <hinv
        bne     hhu9
        tst     <hbig
        beq     hdie
        clr     <hbig
        lda     #16
        sta     <hh
        lda     #120
        sta     <hinv
        lda     #FX_SHRINK
        jmp     sfx
hhu9    rts

; hdie: lost: the game stops, he waits, jumps up and falls out of the screen
hdie    tst     <hdead
        bne     hdi9
        lda     #1
        sta     <hdead
        clr     <hdtim
        clr     <hbig
        lda     #16
        sta     <hh
        lda     #MU_DEATH
        jsr     music
hdi9    rts

; hdying: his last frames: still for half a second, then up and down
hdying  inc     <hdtim
        lda     <hdtim
        cmpa    #30
        blo     hdy9
        bne     hdy1
        ldd     #-$4000
        std     <hvy
hdy1    ldd     <hvy
        addd    #$0300
        std     <hvy
        tfr     a,b
        sex
        sta     <tmp
        ldd     <hvy
        addd    <hy+1
        std     <hy+1
        lda     <hy
        adca    <tmp
        sta     <hy
hdy9    rts

; the jumps: (up speed, pull with the button held, pull without), by speed
JUMPT   fdb     $4000,$0200,$0700
        fdb     $4000,$01E0,$0600
        fdb     $5000,$0280,$0900
