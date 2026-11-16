; ===========================================================================
; game.asm -- the rules
;
; The arcade game's, as The Pac-Man Dossier sets them out: speeds, timers,
; targets, the house, Elroy, the fruit, by level.  Positions are arcade
; pixels; a tile's middle is pixel 4 of it, across and down.
; ===========================================================================

DXT     fcb     0,-1,0,1        ; up left down right
DYT     fcb     -1,0,1,0
CORNERS fcb     25,-3,2,-3,27,32,0,32    ; scatter: red pink cyan orange
GPTS    fdb     $0200,$0400,$0800,$1600
MOUTH   fcb     0,1,2,1
PILLS   fcb     1,3,26,3,1,23,26,23
HOMES   fcb     HOUSE_X,HOUSE_X,HOUSE_X-16,HOUSE_X+16   ; red pink cyan orange
STARTD  fcb     1,2,0,0         ; red goes left, pink down, cyan and orange up

EYESPD  equ     2*256           ; eyes: two pixels a field
HOUSESPD equ    120             ; moving about in the house

; ---------------------------------------------------------------------------
; the main loop: every field, the rules; then a picture, whenever the last
; one has been shown.  That is every field when there is time for it (60 a
; second) and every other one when there is not: the rules always come first,
; so the game's speed never depends on how fast it is drawn.  At 30 pictures
; a second Pac-Man's dot stops showed: below one colour pixel a picture, some
; pictures have him standing still, and at 30 a second that is a stall.
mainlp  jsr     mix
        lda     <fspend
        bne     ml1
        tst     <fresh          ; rules run since the last picture, and that
        beq     ml0             ; picture shown: draw the next
        tst     <rdy
        beq     ml2
ml0     inc     <idle+1         ; a spin waiting for the next field
        bne     mainlp
        inc     <idle
        bra     mainlp
ml1
        dec     <fspend
        inc     <ticks
        jsr     rand
        jsr     readin
        jsr     logic
        lda     #1
        sta     <fresh
        tst     <fspend         ; behind: the rules again before any picture
        bne     ml1
        tst     <rdy            ; the last page still waiting
        beq     ml2
        inc     <nskip
        bra     mainlp
ml2
        clr     <fresh
        tst     <noren
        bne     mainlp
        jsr     render
        ; A field sync that came while the page was being drawn is taken here,
        ; before the page is marked ready, so it is never the one that shows
        ; it.  The Nano's VDG takes a new start address at once, so a page
        ; shown on a stale sync was shown part way down the picture: the old
        ; page above that line, the new one below, a tear that moved.  Shown
        ; only on a sync that comes after this, it changes in the blanking.
        jsr     mix
        inc     <rdy
        inc     <nrend+1
        bne     mainlp
        inc     <nrend
        bra     mainlp

logic   lda     <gstate
        asla
        ldx     #lgtab
        jmp     [a,x]
lgtab   fdb     lg_title,lg_ready,lg_play,lg_die,lg_level,lg_over

; ---------------------------------------------------------------------------
; the input: keys always, the right joystick if it was used to start
readin  clr     <dmask
        clr     <fire
        clr     <kbits
        ldx     #KEYS
ri1     lda     ,x              ; column strobe
        beq     ri3
        sta     PIA0B
        lda     PIA0A
        anda    1,x             ; row bit
        bne     ri2             ; not held
        lda     2,x
        bmi     ri1a
        ldy     #DBIT           ; a direction: its bit
        lda     a,y
        ora     <dmask
        sta     <dmask
        bra     ri2
ri1a    anda    #$7F
        ora     <kbits
        sta     <kbits
ri2     leax    3,x
        bra     ri1
ri3     lda     #$FF
        sta     PIA0B
        lda     PIA0A           ; the fire buttons, with no column down
        coma
        anda    #3
        beq     ri4
        inc     <fire
ri4     lda     <kbits
        bita    #4              ; space is fire too
        beq     ri5
        inc     <fire
ri5     tst     <joymode
        beq     ri6
        tst     <dmask
        bne     ri6             ; a key wins
        jsr     joyrd
; which of the ways held he goes: the one pushed last.  Holding left and
; pressing up is up; a stick moved on to the diagonal is the way it moved to,
; and stays that way while it is held there (choosing afresh each field sent
; him back and forth at every corner).
ri6     lda     <dmask
        bne     rs1
        sta     <pmask          ; nothing held
        lda     #$FF
        sta     <indir
        sta     <pdir
        rts
rs1     lda     <pmask
        coma
        anda    <dmask          ; pushed since the field before
        ldb     <dmask
        stb     <pmask
        tsta
        bne     rs3
        ldb     <pdir           ; nothing new: the choice before, if still held
        bmi     rs2
        ldx     #DBIT
        lda     b,x
        anda    <dmask
        beq     rs2
        stb     <indir
        rts
rs2     lda     <dmask
rs3     sta     <ctry           ; more than one: the way across his first
        ldx     #ACTORS
        ldb     A_DIR,x
        lda     #$05            ; up and down
        bitb    #1
        bne     rs4             ; he is going across
        lda     #$0A            ; left and right
rs4     anda    <ctry
        bne     rs5
        lda     <ctry
rs5     clrb                    ; the lowest bit's way
rs6     lsra
        bcs     rs7
        incb
        bra     rs6
rs7     stb     <indir
        stb     <pdir
        rts

DBIT    fcb     1,2,4,8         ; up left down right

; column strobe, row bit, what: 0-3 a direction, $80+n a flag in kbits
KEYS    fcb     $F7,$08,0       ; up
        fcb     $EF,$08,2       ; down
        fcb     $DF,$08,1       ; left
        fcb     $BF,$08,3       ; right
        fcb     $7F,$08,$84     ; space
        fcb     $F7,$04,$81     ; S: swap the colours (row 2: clear of the buttons)
        fcb     $FB,$40,$82     ; BREAK
        fcb     0

JLO     equ     22*4+2          ; the stick's thresholds, 0-63 like JOYSTK:
JHI     equ     41*4+2          ;   a third of the way out from the middle
WHOLD   equ     24              ; fields a direction is remembered after a tap

; joyrd: the right stick against two thresholds a side.  The DAC is the
; comparator's other input, so this happens with the interrupt off and puts
; the next sample back itself.
joyrd   orcc    #$10
        lda     #JLO
        sta     DAC
        lda     PIA0A
        sta     <tmp            ; bit 7: x > JLO
        lda     #JHI
        sta     DAC
        lda     PIA0A
        sta     <tmp+1          ; bit 7: x > JHI
        lda     #CRA_Y
        sta     PIA0CA
        lda     #JLO
        sta     DAC
        lda     PIA0A
        sta     <tmp2
        lda     #JHI
        sta     DAC
        lda     PIA0A
        sta     <tmp2+1
        lda     #CRA_X
        sta     PIA0CA
        ldb     IRQ_RP          ; the sample due, back on the DAC
        ldx     #RING
        abx
        lda     ,x
        sta     DAC
        andcc   #$EF
        ; which ways is it pushed, as DBIT bits
        clra
        tst     <tmp
        bmi     jr1
        ora     #2              ; left
jr1     tst     <tmp+1
        bpl     jr2
        ora     #8              ; right
jr2     tst     <tmp2
        bmi     jr3
        ora     #1              ; up
jr3     tst     <tmp2+1
        bpl     jr4
        ora     #4              ; down
jr4     sta     <dmask
        rts

; a 16-bit Galois LFSR
rand    lsr     <seed
        ror     <seed+1
        bcc     rn1
        lda     <seed
        eora    #$B4
        sta     <seed
rn1     lda     <seed+1
        rts

; ---------------------------------------------------------------------------
; the title
title   jsr     clrall
        lda     #S_SILENCE
        jsr     siren
        jsr     quiet
        lda     #1
        sta     <noren          ; no sprites: it is all on the clean screen
        jsr     titlescr
        lda     #ST_TITLE
        sta     <gstate
        clr     <lastk
        lds     #$0400
        jmp     mainlp

titlescr ldx    #BGBUF          ; a blank clean screen
        ldd     #0
ts0     std     ,x++
        cmpx    #BGBUF+6144
        bne     ts0
        clr     LISTA
        clr     LISTB
        jsr     hudtext
        lda     #$AA
        sta     <tcolr
        ldx     #s_title
        lda     #13
        ldb     #24
        jsr     text
        lda     #$FF
        sta     <tcolr
        ldx     #s_char
        lda     #8
        ldb     #40
        jsr     text
        ; the four ghosts, and who they are
        ldy     #TITLEG
        lda     #4
        sta     <cand
tg1x    lda     #40
        sta     <sx
        lda     1,y
        sta     <sy
        lda     ,y
        pshs    y
        jsr     bgspr
        puls    y
        lda     2,y
        sta     <tcolr
        ldx     3,y
        lda     1,y
        adda    #4
        tfr     a,b
        lda     #13
        pshs    y
        jsr     text
        puls    y
        leay    5,y
        dec     <cand
        bne     tg1x
        ; the points
        lda     #$FF
        sta     <tcolr
        ldx     #s_dot
        lda     #11
        ldb     #126
        jsr     text
        ldx     #s_pill
        lda     #11
        ldb     #134
        jsr     text
        lda     #$AA
        sta     <tcolr
        ldx     #s_go1
        lda     #4
        ldb     #152
        jsr     text
        ldx     #s_go2
        lda     #4
        ldb     #160
        jsr     text
        lda     #$55
        sta     <tcolr
        ldx     #s_col
        lda     #5
        ldb     #172
        jsr     text
        lda     #$FF
        sta     <tcolr
        ldx     #s_by
        lda     #7
        ldb     #184
        jsr     text
        jmp     showbg

TITLEG  fcb     F_G01R,56,$AA
        fdb     s_red
        fcb     F_G11R,72,$FF
        fdb     s_pink
        fcb     F_G21R,88,$55
        fdb     s_cyan
        fcb     F_G31R,104,$AA
        fdb     s_orng

lg_title lda    <kbits
        tfr     a,b
        eora    <lastk          ; newly pressed
        stb     <lastk
        anda    <lastk
        bita    #1
        beq     lt1
        ; A: swap blue and orange (phase A <-> B) and draw it again
        tst     <phbmade        ; the phase-B graphics: made the first time
        bne     ltb
        lda     #$FF            ; (two seconds or so: say so)
        sta     <tcolr
        ldx     #s_wait
        lda     #11
        ldb     #184
        jsr     text
        jsr     showbg
        jsr     mkphb
        inc     <phbmade
ltb     lda     <phase
        eora    #1
        sta     <phase
        beq     lt0
        lda     #PHB_OFS>>16
        sta     <pho
        ldd     #PHB_OFS&$FFFF
        std     <pho+1
        bra     lt0a
lt0     clr     <pho
        clr     <pho+1
        clr     <pho+2
lt0a    jsr     titlescr
        rts
lt1     lda     <fire           ; fire, newly pressed
        ldb     <lastf
        sta     <lastf
        tsta
        beq     lt9
        tstb
        bne     lt9
        ; fire button, or space: which one says how to play
        clr     <joymode
        lda     PIA0A
        coma
        anda    #3
        beq     lt2
        inc     <joymode
lt2     jmp     newgame
lt9     rts

; ---------------------------------------------------------------------------
; a new game, a new level, a new life
newgame clra
        sta     <score
        sta     <score+1
        sta     <score+2
        sta     <extra
        lda     #2
        sta     <lives
        lda     #1
        sta     <level
        jsr     newlevel
        ; "PLAYER ONE" over "READY!", the tune, and nobody about yet
        lda     #$55
        sta     <tcolr
        ldx     #s_p1
        lda     #9
        ldb     #MAZE_Y+11*6
        jsr     text
        clr     <pacvis
        clr     <gvis
        ldd     #260
        std     <rlen
        lda     #S_INTRO
        ldb     #P_BIG
        jsr     effect
        lda     #1
        sta     <first
        bra     ready

newlife jsr     actors
        lda     #1
        sta     <gmode
        clr     <gcnt
        lda     <elroy
        sta     <elsusp
        ldd     #120
        std     <rlen
        clr     <first
        lda     #1
        sta     <pacvis
        sta     <gvis
ready   lda     #$AA
        sta     <tcolr
        ldx     #s_ready
        lda     #11
        ldb     #MAZE_Y+17*6
        jsr     text
        clr     <fruit
        clr     <fpop
        clr     <frz
        clr     <ppause
        clr     <noren
        ldd     #0
        std     <stim
        std     <frt
        clr     <mph
        ldx     #SCHEDS         ; the schedule starts again
        ldy     <lvrow
        lda     20,y
        ldb     #14
        mul
        leax    d,x
        stx     <schp
        ldd     ,x
        std     <mtim
        clr     <chase
        lda     #S_SILENCE
        jsr     siren
        lda     #ST_READY
        sta     <gstate
        rts

; newlevel: the maze, full of dots, the tile map, the counters, the actors
newlevel lda    <level
        beq     nl0             ; (past 255 the count comes round to 0)
        cmpa    #21
        bls     nl1
nl0     lda     #21
nl1     deca
        ldb     #26
        mul
        ldx     #LEVELS
        leax    d,x
        stx     <lvrow
        orcc    #$10
        lda     #MZ_FULL>>16
        ldx     #MZ_FULL&$FFFF
        jsr     xmtobg
        andcc   #$EF
        ldx     #TILES0
        ldu     #TILES
nl2     ldd     ,x++
        std     ,u++
        cmpx    #TILES0+992
        bne     nl2
        lda     #244
        sta     <dotsleft
        clr     <eaten
        clr     <elroy
        clr     <elsusp
        clr     <gmode
        clr     <gcnt
        ldd     #0
        std     <dtim
        jsr     hudtext
        jsr     panel
        jsr     showbg
        jsr     actors
        ldu     #ACTORS+ASIZE
        ldb     #4
nl3     clr     A_CNT,u
        leau    ASIZE,u
        decb
        bne     nl3
        lda     #1
        sta     <pacvis
        sta     <gvis
        rts

; actors: everyone back to where they start
actors  ldu     #ACTORS
        ldx     #STARTS
        ldb     #5
ac1     pshs    b
        ldb     #ASIZE
ac2     clr     ,u+
        decb
        bne     ac2
        leau    -ASIZE,u
        ldd     ,x
        std     A_X,u
        lda     2,x
        sta     A_DIR,u
        sta     A_NEXT,u
        lda     3,x
        sta     A_STATE,u
        lda     4,x
        sta     A_ID,u
        lda     ,x
        sta     A_HOME,u
        leax    5,x
        leau    ASIZE,u
        puls    b
        decb
        bne     ac1
        lda     #1
        sta     <want
        clr     <wtim           ; nothing remembered from the life before
        ldu     #ACTORS+ASIZE   ; red's first choice, out of its first tile
        jsr     decide
        rts
; x, y, way, state, who
STARTS  fcb     112,188,1,0,0                   ; Pac-Man, facing left
        fcb     HOUSE_X,DOOR_Y,1,GS_ACT,1       ; red, outside, left
        fcb     HOUSE_X,HOUSE_Y,2,GS_HOUSE,2    ; pink, in the middle
        fcb     HOUSE_X-16,HOUSE_Y,0,GS_HOUSE,3 ; cyan, left
        fcb     HOUSE_X+16,HOUSE_Y,0,GS_HOUSE,4 ; orange, right

; ---------------------------------------------------------------------------
lg_ready ldd    <stim
        addd    #1
        std     <stim
        tst     <first
        beq     lr1
        cmpd    #130
        bne     lr1
        ; the actors come on; "PLAYER ONE" goes
        lda     #9
        ldb     #MAZE_Y+11*6
        jsr     at
        lda     #10
        sta     <dw
        lda     #5
        sta     <dr
        jsr     bgclr
        lda     #1
        sta     <pacvis
        sta     <gvis
        ldd     <stim
lr1     cmpd    <rlen
        blo     lr9
        ; READY! goes, and we are away
        lda     #11
        ldb     #MAZE_Y+17*6
        jsr     at
        lda     #6
        sta     <dw
        lda     #5
        sta     <dr
        jsr     bgclr
        lda     #ST_PLAY
        sta     <gstate
        ldd     #0
        std     <dtim
lr9     jsr     scores
        rts

; ---------------------------------------------------------------------------
; a field of play
lg_play tst     <frz
        beq     pl1
        dec     <frz
        bne     pl0
        ; the eaten ghost's points go; Pac-Man comes back
        ldu     #ACTORS+ASIZE
        ldb     #4
pl00    clr     A_PTS,u
        leau    ASIZE,u
        decb
        bne     pl00
        lda     #1
        sta     <pacvis
pl0     jmp     scores
pl1     lda     <indir          ; what the stick or keys want, now
        bmi     pl1a
        sta     <wkeep          ; remembered for a moment, so a tap just
        ldb     #WHOLD          ; before a junction still turns there
        stb     <wtim
        bra     pl2
pl1a    tst     <wtim           ; nothing now: the last one, if it is recent
        beq     pl1b
        dec     <wtim
        lda     <wkeep
        bra     pl2
pl1b    ldx     #ACTORS
        lda     A_DIR,x         ; nothing at all: carry on
pl2     sta     <want
        jsr     modetick
        jsr     frtick
        jsr     pacupd
        jsr     fspoll          ; a field sync is seen at once, even in here
        lda     <gstate
        cmpa    #ST_PLAY
        bne     pl9
        jsr     collide
        tst     <frz
        bne     pl9
        lda     <gstate
        cmpa    #ST_PLAY
        bne     pl9
        ldu     #ACTORS+ASIZE
        lda     #4
        sta     <gi
pl3     jsr     gupd
        jsr     fspoll          ; between ghosts too: a page waiting to be shown
                                ; is shown in the blanking, not part way down
        leau    ASIZE,u
        dec     <gi
        bne     pl3
        jsr     collide
        lda     <gstate
        cmpa    #ST_PLAY
        bne     pl9
        jsr     housetk
        jsr     fruittk
        jsr     pillblk
        jsr     sirensel
        jsr     upblk
pl9     jsr     fspoll          ; and before the score is drawn
        jmp     scores

; scatter and chase, by the level's schedule; held while ghosts are blue
modetick ldd    <frt
        bne     mt9
        lda     <mph
        cmpa    #7
        bhs     mt9
        ldd     <mtim
        subd    #1
        std     <mtim
        bne     mt9
        inc     <mph
        lda     <mph
        anda    #1
        sta     <chase
        lda     <mph
        cmpa    #7
        bhs     mt1
        asla
        ldx     <schp
        ldd     a,x
        std     <mtim
mt1     jmp     revall
mt9     rts

; the frightened time running out, and the flashing at the end of it
frtick  ldd     <frt
        beq     ft9
        subd    #1
        std     <frt
        beq     ft2
        cmpd    <flashat
        bhi     ft1
fdiv    cmpd    #28             ; flashing: white 14 fields, blue 14
        blo     fd1
        subd    #28
        bra     fdiv
fd1     cmpb    #14
        blo     ft0
        clr     <white
        rts
ft0     lda     #1
        sta     <white
        rts
ft1     clr     <white
        rts
ft2     clr     <white          ; over: everyone back to normal
        ldu     #ACTORS+ASIZE
        ldb     #4
ft3     clr     A_FR,u
        leau    ASIZE,u
        decb
        bne     ft3
ft9     rts

; ghosts in the maze turn round (a change of mode, an energizer)
revall  ldu     #ACTORS+ASIZE
        ldb     #4
rv1     lda     A_STATE,u
        cmpa    #GS_ACT
        bne     rv2
        lda     A_DIR,u
        eora    #2
        sta     A_DIR,u
        sta     A_NEXT,u
rv2     leau    ASIZE,u
        decb
        bne     rv1
        rts

; ---------------------------------------------------------------------------
; Pac-Man
pacupd  ldu     #ACTORS
        tst     <ppause
        beq     pu0
        dec     <ppause
        rts
pu0     ldx     <lvrow
        ldd     ,x
        ldy     <frt
        beq     pu1
        ldd     2,x
pu1     addb    A_ACC,u
        adca    #0
        stb     A_ACC,u
        sta     <steps
        beq     pu9
pu2     jsr     pstep
        jsr     eatdot
        bne     pu9             ; he stops for it
        lda     <gstate
        cmpa    #ST_PLAY
        bne     pu9
        dec     <steps
        bne     pu2
pu9     rts

; one pixel: turn if he wants to and can (early, cutting the corner, as the
; arcade lets him), then move, drawing in to the middle of the lane
pstep   lda     A_X,u
        lsra
        lsra
        lsra
        sta     <ptx
        lda     A_Y,u
        lsra
        lsra
        lsra
        sta     <pty
        lda     <want
        cmpa    A_DIR,u
        beq     ps_mv
        eora    #2
        cmpa    A_DIR,u
        bne     ps_tn
        lda     <want           ; straight back: any time
        sta     A_DIR,u
        bra     ps_mv
ps_tn   ldb     <want
        jsr     nbr
        bita    #T_WALL
        bne     ps_mv
        lda     <want
        sta     A_DIR,u
ps_mv   ldb     A_DIR,u
        bitb    #1
        beq     ps_v
        lda     A_X,u           ; across
        anda    #7
        cmpa    #4
        bne     ps_h1
        jsr     nbr
        bita    #T_WALL
        bne     ps_hy           ; a wall ahead: he stops in the middle
        ldb     A_DIR,u
ps_h1   ldx     #DXT
        lda     A_X,u
        adda    b,x
        sta     A_X,u
        inc     A_MOVED,u
ps_hy   lda     A_Y,u
        anda    #7
        cmpa    #4
        beq     ps_dn
        blo     ps_hy1
        dec     A_Y,u
        rts
ps_hy1  inc     A_Y,u
        rts
ps_v    lda     A_Y,u           ; up or down
        anda    #7
        cmpa    #4
        bne     ps_v1
        jsr     nbr
        bita    #T_WALL
        bne     ps_vx
        ldb     A_DIR,u
ps_v1   ldx     #DYT
        lda     A_Y,u
        adda    b,x
        sta     A_Y,u
        inc     A_MOVED,u
ps_vx   lda     A_X,u
        anda    #7
        cmpa    #4
        beq     ps_dn
        blo     ps_vx1
        dec     A_X,u
        rts
ps_vx1  inc     A_X,u
ps_dn   rts

; nbr: the tile next to (<ptx, <pty) in way B: flags in A
nbr     ldx     #DXT
        lda     <ptx
        adda    b,x
        anda    #31
        sta     <ctx
        ldx     #DYT
        lda     <pty
        adda    b,x
        cmpa    #31
        bhs     nb_w
        sta     <cty
        ldb     <cty
        lda     <ctx
        jmp     tfl
nb_w    lda     #T_WALL
        rts

; tfl: tile A across, B down: flags in A, its address in X
tfl     pshs    a
        lda     #32
        mul
        addb    ,s+
        adca    #0
        ldx     #TILES
        leax    d,x
        lda     ,x
        rts

; eatdot: a dot or an energizer under Pac-Man -- eat it.  Not zero if he did.
eatdot  lda     A_X,u
        lsra
        lsra
        lsra
        ldb     A_Y,u
        lsrb
        lsrb
        lsrb
        stb     <cty
        sta     <ctx
        jsr     tfl
        bita    #T_DOT|T_PILL
        bne     ed1
        clra
        rts
ed1     pshs    a
        anda    #~(T_DOT|T_PILL)
        sta     ,x
        ; off the screen
        lda     <cty
        ldb     #6
        mul
        addb    #MAZE_Y
        lda     #32
        mul
        addb    <ctx
        adca    #0
        std     <doff
        puls    a
        bita    #T_PILL
        bne     ed5
        ldd     <doff
        addd    #64
        std     <doff
        ldx     #BGBUF
        leax    d,x
        clr     ,x
        clr     32,x
        lda     #1
        sta     <dw
        lda     #2
        sta     <dr
        jsr     dirty2
        ldd     #$0010
        jsr     addscore
        lda     #1
        sta     <ppause
        bra     ed6
ed5     ldd     <doff
        addd    #32
        std     <doff
        ldx     #BGBUF
        leax    d,x
        clr     ,x
        clr     32,x
        clr     64,x
        clr     96,x
        lda     #1
        sta     <dw
        lda     #4
        sta     <dr
        jsr     dirty2
        ldd     #$0050
        jsr     addscore
        lda     #3
        sta     <ppause
        jsr     frstart
ed6     ; the wa-ka
        lda     <munch
        eora    #1
        sta     <munch
        adda    #S_MUNCH1
        ldb     #P_MUNCH
        jsr     effect
        ldd     #0
        std     <dtim
        inc     <eaten
        dec     <dotsleft
        jsr     hdot
        ; the fruit comes out at 70 and 170
        lda     <eaten
        cmpa    #70
        beq     ed7
        cmpa    #170
        bne     ed8
ed7     lda     #1
        sta     <fruit
        jsr     rand
        anda    #31
        tfr     a,b
        clra
        addd    #560
        std     <ftim
ed8     ; Elroy
        ldx     <lvrow
        lda     <dotsleft
        cmpa    15,x
        bhi     ed8a
        lda     #2
        sta     <elroy
        bra     ed9
ed8a    cmpa    14,x
        bhi     ed9
        lda     #1
        sta     <elroy
ed9     tst     <dotsleft
        bne     ed10
        jsr     lvlstart
ed10    lda     #1
        rts

; an energizer: the ghosts turn and (if the level allows) go blue
frstart ldx     <lvrow
        ldd     16,x
        std     <frt
        lda     18,x            ; flashes x 28 fields before the end
        ldb     #28
        mul
        std     <flashat
        clr     <geat
        clr     <white
        jsr     revall
        ldd     <frt
        beq     fs9
        ldu     #ACTORS+ASIZE
        ldb     #4
fs1     lda     A_STATE,u
        cmpa    #GS_EYES
        bhs     fs2
        lda     #1
        sta     A_FR,u
fs2     leau    ASIZE,u
        decb
        bne     fs1
fs9     ldu     #ACTORS
        rts

; addscore: D is BCD points (4 digits)
addscore pshs   d
        lda     <score+2
        adda    1,s
        daa
        sta     <score+2
        lda     <score+1
        adca    ,s
        daa
        sta     <score+1
        lda     <score
        adca    #0
        daa
        sta     <score
        puls    d
        lda     #1
        sta     <scorechg
        ; a new high score
        ldd     <score
        cmpd    <hiscore
        blo     as9
        bhi     as1
        lda     <score+2
        cmpa    <hiscore+2
        bls     as9
as1     ldd     <score
        std     <hiscore
        lda     <score+2
        sta     <hiscore+2
as9     ; the extra life at 10,000
        tst     <extra
        bne     as10
        lda     <score
        beq     as10
        inc     <extra
        inc     <lives
        jsr     panel
        lda     #S_EXTRA
        ldb     #P_EXTRA
        jsr     effect
as10    rts

scores  tst     <scorechg
        beq     sc9
        clr     <scorechg
        jsr     prscores
sc9     rts

; ---------------------------------------------------------------------------
; the ghosts
gupd    lda     A_STATE,u
        cmpa    #GS_EYES
        bhs     gu_eye
        cmpa    #GS_ACT
        beq     gu_act
        ldd     #HOUSESPD
        bra     gu_go
gu_eye  ldd     #EYESPD
        bra     gu_go
gu_act  lda     A_X,u
        lsra
        lsra
        lsra
        ldb     A_Y,u
        lsrb
        lsrb
        lsrb
        jsr     tfl
        ldx     <lvrow
        bita    #T_SLOW
        beq     gu_a1
        ldd     8,x             ; the tunnel
        bra     gu_go
gu_a1   tst     A_FR,u
        beq     gu_a2
        ldd     6,x             ; blue
        bra     gu_go
gu_a2   lda     A_ID,u
        cmpa    #1
        bne     gu_a3
        lda     <elroy
        beq     gu_a3
        tst     <elsusp
        bne     gu_a3
        cmpa    #2
        beq     gu_e2
        ldd     10,x            ; Elroy 1
        bra     gu_go
gu_e2   ldd     12,x            ; Elroy 2
        bra     gu_go
gu_a3   ldd     4,x
gu_go   addb    A_ACC,u
        adca    #0
        stb     A_ACC,u
        sta     <steps
        beq     gu9
gu1     jsr     gstep
        dec     <steps
        bne     gu1
gu9     rts

gstep   lda     A_STATE,u
        cmpa    #GS_ACT
        beq     gs_act
        cmpa    #GS_EYES
        beq     gs_eyes
        cmpa    #GS_HOUSE
        beq     gs_house
        cmpa    #GS_LEAVE
        beq     gs_leave
        ; GS_ENTER: down into the house, and come back to life
        lda     A_Y,u
        cmpa    #HOUSE_Y
        bhs     gs_ent2
        inc     A_Y,u
        lda     #2
        sta     A_DIR,u
        rts
gs_ent2 lda     #GS_LEAVE
        sta     A_STATE,u
        clr     A_FR,u
        rts
gs_house lda    A_DIR,u         ; bob up and down
        bne     gh1
        dec     A_Y,u
        lda     A_Y,u
        cmpa    #HOUSE_Y-4
        bhi     gh9
        lda     #2
        sta     A_DIR,u
        rts
gh1     inc     A_Y,u
        lda     A_Y,u
        cmpa    #HOUSE_Y+4
        blo     gh9
        clr     A_DIR,u
gh9     rts
gs_leave lda    A_X,u           ; to the middle, then up and out
        cmpa    #HOUSE_X
        beq     gl_up
        blo     gl_r
        dec     A_X,u
        lda     #1
        sta     A_DIR,u
        rts
gl_r    inc     A_X,u
        lda     #3
        sta     A_DIR,u
        rts
gl_up   lda     A_Y,u
        cmpa    #DOOR_Y
        bls     gl_out
        dec     A_Y,u
        clr     A_DIR,u
        rts
gl_out  lda     #GS_ACT
        sta     A_STATE,u
        lda     #1
        sta     A_DIR,u
        sta     A_NEXT,u
        jsr     decide
        lda     A_ID,u
        cmpa    #4
        bne     gl9
        clr     <elsusp         ; orange out: Elroy goes on
gl9     rts
gs_eyes lda     A_Y,u           ; above the door yet?
        cmpa    #DOOR_Y
        bne     gs_act
        lda     A_X,u
        cmpa    #HOUSE_X
        bne     gs_act
        lda     #GS_ENTER
        sta     A_STATE,u
        rts
gs_act  lda     A_X,u           ; in a tile's middle: take the way chosen
        anda    #7              ; for it, and choose for the next
        cmpa    #4
        bne     ga_mv
        lda     A_Y,u
        anda    #7
        cmpa    #4
        bne     ga_mv
        lda     A_NEXT,u
        sta     A_DIR,u
        jsr     decide
ga_mv   ldb     A_DIR,u
        ldx     #DXT
        lda     A_X,u
        adda    b,x
        sta     A_X,u
        ldx     #DYT
        lda     A_Y,u
        adda    b,x
        sta     A_Y,u
        rts

; decide: the way this ghost will leave the tile ahead of it.  Never back the
; way it came; never into a wall; not up from the four tiles that forbid it
; (unless blue, or eyes).  Blue: a random way.  Otherwise the way whose next
; tile is nearest its target in a straight line, ties going up, left, down,
; right -- the arcade's order.
decide  lda     A_X,u
        lsra
        lsra
        lsra
        ldb     A_DIR,u
        ldx     #DXT
        adda    b,x
        anda    #31
        sta     <ntx
        lda     A_Y,u
        lsra
        lsra
        lsra
        ldx     #DYT
        adda    b,x
        sta     <nty
        tfr     a,b
        lda     <ntx
        jsr     tfl
        sta     <nflags
        tst     A_FR,u
        bne     dfr
        jsr     target
        ldd     #$7FFF
        std     <best
        lda     #$FF
        sta     <bdir
        clr     <cand
dc1     lda     <cand
        eora    #2
        cmpa    A_DIR,u
        beq     dcn
        lda     <cand
        bne     dc2
        lda     A_STATE,u
        cmpa    #GS_EYES
        beq     dc2
        lda     <nflags
        bita    #T_NOUP
        bne     dcn
dc2     jsr     ctile
        bita    #T_WALL
        bne     dcn
        lda     <ctx
        suba    A_TX,u
        bpl     dc3
        nega
dc3     tfr     a,b
        mul
        std     <tmp
        lda     <cty
        suba    A_TY,u
        bpl     dc4
        nega
dc4     tfr     a,b
        mul
        addd    <tmp
        cmpd    <best
        bhs     dcn
        std     <best
        lda     <cand
        sta     <bdir
dcn     inc     <cand
        lda     <cand
        cmpa    #4
        blo     dc1
        lda     <bdir
        bpl     dc9
        lda     A_DIR,u
        eora    #2
dc9     sta     A_NEXT,u
        rts
dfr     jsr     rand
        anda    #3
        sta     <cand
        lda     #4
        sta     <ctry
df1     lda     <cand
        eora    #2
        cmpa    A_DIR,u
        beq     dfn
        jsr     ctile
        bita    #T_WALL
        bne     dfn
        lda     <cand
        sta     A_NEXT,u
        rts
dfn     lda     <cand
        inca
        anda    #3
        sta     <cand
        dec     <ctry
        bne     df1
        lda     A_DIR,u
        eora    #2
        sta     A_NEXT,u
        rts

; ctile: the tile beyond the next one, way <cand: flags in A
ctile   ldb     <cand
        ldx     #DXT
        lda     <ntx
        adda    b,x
        anda    #31
        sta     <ctx
        ldx     #DYT
        lda     <nty
        adda    b,x
        sta     <cty
        cmpa    #31
        bhs     ct_w
        tfr     a,b
        lda     <ctx
        jmp     tfl
ct_w    lda     #T_WALL
        rts

; target: where this ghost is heading (A_TX, A_TY)
target  lda     A_STATE,u
        cmpa    #GS_EYES
        bne     tg0
        ldd     #$0D0B          ; above the door
        std     A_TX,u
        rts
tg0     ldx     #ACTORS
        lda     A_X,x
        lsra
        lsra
        lsra
        sta     <ptx
        lda     A_Y,x
        lsra
        lsra
        lsra
        sta     <pty
        lda     A_ID,u
        cmpa    #1
        bne     tg1
        tst     <chase          ; red: Pac-Man himself -- even in scatter,
        bne     tgpac           ; once he is Elroy
        tst     <elroy
        beq     tgcorn
        tst     <elsusp
        bne     tgcorn
tgpac   lda     <ptx
        ldb     <pty
        std     A_TX,u
        rts
tgcorn  lda     A_ID,u
        deca
        asla
        ldx     #CORNERS
        ldd     a,x
        std     A_TX,u
        rts
tg1     tst     <chase
        beq     tgcorn
        cmpa    #2
        bne     tg2
        lda     #4              ; pink: four ahead of him
        jsr     ahead
        std     A_TX,u
        rts
tg2     cmpa    #3
        bne     tg3
        lda     #2              ; cyan: two ahead, then twice the line from red
        jsr     ahead
        std     <tmp2
        ldx     #ACTORS+ASIZE
        lda     A_X,x
        lsra
        lsra
        lsra
        sta     <tmp
        lda     A_Y,x
        lsra
        lsra
        lsra
        sta     <tmp+1
        lda     <tmp2
        asla
        suba    <tmp
        sta     A_TX,u
        lda     <tmp2+1
        asla
        suba    <tmp+1
        sta     A_TY,u
        rts
tg3     lda     A_X,u           ; orange: him, unless within eight tiles
        lsra
        lsra
        lsra
        suba    <ptx
        bpl     t3a
        nega
t3a     tfr     a,b
        mul
        std     <tmp
        lda     A_Y,u
        lsra
        lsra
        lsra
        suba    <pty
        bpl     t3b
        nega
t3b     tfr     a,b
        mul
        addd    <tmp
        cmpd    #64
        bhi     tgpac
        bra     tgcorn

; ahead: the tile A tiles in front of Pac-Man -- and, facing up, as many to
; the left as well (the arcade's own arithmetic slip, kept)
ahead   pshs    a
        ldx     #ACTORS
        ldb     A_DIR,x
        lda     <ptx
        sta     <ctx
        lda     <pty
        sta     <cty
        lda     ,s
ah1     pshs    a
        ldx     #DXT
        lda     <ctx
        adda    b,x
        sta     <ctx
        ldx     #DYT
        lda     <cty
        adda    b,x
        sta     <cty
        puls    a
        deca
        bne     ah1
        tstb
        bne     ah9
        lda     <ctx
        suba    ,s
        sta     <ctx
ah9     leas    1,s
        lda     <ctx
        ldb     <cty
        rts

; collide: Pac-Man and a ghost in one tile -- he eats it, or it him
collide ldx     #ACTORS
        lda     A_X,x
        lsra
        lsra
        lsra
        sta     <ptx
        lda     A_Y,x
        lsra
        lsra
        lsra
        sta     <pty
        ldu     #ACTORS+ASIZE
        lda     #4
        sta     <ctry
co1     lda     A_STATE,u
        cmpa    #GS_ACT
        bne     co9
        lda     A_X,u
        lsra
        lsra
        lsra
        cmpa    <ptx
        bne     co9
        lda     A_Y,u
        lsra
        lsra
        lsra
        cmpa    <pty
        bne     co9
        tst     A_FR,u
        beq     co_die
        jmp     eatghost
co9     leau    ASIZE,u
        dec     <ctry
        bne     co1
        rts
co_die  jmp     diestart

eatghost lda    #GS_EYES
        sta     A_STATE,u
        clr     A_FR,u
        lda     <geat
        cmpa    #3
        bls     eg1
        lda     #3
eg1     pshs    a
        adda    #F_GP200
        sta     A_PTS,u
        puls    a
        asla
        ldx     #GPTS
        ldd     a,x
        jsr     addscore
        inc     <geat
        lda     #60
        sta     <frz
        clr     <pacvis
        lda     #S_EATGHOST
        ldb     #P_GHOST
        jmp     effect

; the house: who leaves, and when
; hdot: a dot was eaten
hdot    tst     <gmode
        beq     hd2
        inc     <gcnt
        lda     <gcnt
        cmpa    #7
        bne     hd0
        lda     #2
        bra     relif
hd0     cmpa    #17
        bne     hd1
        lda     #3
        bra     relif
hd1     cmpa    #32
        bne     hd9
        ldx     #ACTORS+4*ASIZE
        lda     A_STATE,x
        cmpa    #GS_HOUSE
        bne     hd9
        clr     <gmode          ; orange still in: back to the ghosts' own counts
hd9     rts
hd2     jsr     prefg
        beq     hd9
        inc     A_CNT,x
        rts
; relif: let ghost A out, if it is in
relif   ldb     #ASIZE
        mul
        ldx     #ACTORS
        leax    d,x
        lda     A_STATE,x
        cmpa    #GS_HOUSE
        bne     rl9
        lda     #GS_LEAVE
        sta     A_STATE,x
rl9     rts
; prefg: X = the first of pink, cyan, orange still in the house (Z if none)
prefg   ldx     #ACTORS+2*ASIZE
        ldb     #3
pf1     lda     A_STATE,x
        cmpa    #GS_HOUSE
        beq     pf2
        leax    ASIZE,x
        decb
        bne     pf1
        clra
        rts
pf2     lda     #1
        rts

housetk tst     <gmode
        bne     ht2
        jsr     prefg           ; its own count reached
        beq     ht9
        ldb     A_ID,x
        ldy     <lvrow
        leay    b,y
        lda     A_CNT,x
        cmpa    19,y            ; the limits are at 21-23: id 2-4 + 19
        blo     ht2
        lda     #GS_LEAVE
        sta     A_STATE,x
        bra     ht9
ht2     ldd     <dtim           ; no dot for 4 seconds (3 from level 5)
        addd    #1
        std     <dtim
        ldx     <lvrow
        cmpd    24,x
        blo     ht9
        ldd     #0
        std     <dtim
        jsr     prefg
        beq     ht9
        lda     #GS_LEAVE
        sta     A_STATE,x
ht9     rts

; the fruit: its time, and whether he has it
fruittk tst     <fpop
        beq     fk0
        dec     <fpop
fk0     tst     <fruit
        beq     fk9
        ldd     <ftim
        subd    #1
        std     <ftim
        bne     fk1
        clr     <fruit
        rts
fk1     ldx     #ACTORS
        lda     A_Y,x
        lsra
        lsra
        lsra
        cmpa    #17
        bne     fk9
        lda     A_X,x
        lsra
        lsra
        lsra
        cmpa    #13
        blo     fk9
        cmpa    #14
        bhi     fk9
        clr     <fruit
        ldx     <lvrow
        lda     19,x
        pshs    a
        adda    #F_FP100
        sta     <fpopf
        lda     #120
        sta     <fpop
        puls    a
        asla
        ldx     #FRUITPTS
        ldd     a,x
        jsr     addscore
        lda     #S_EATFRUIT
        ldb     #P_FRUIT
        jmp     effect
fk9     rts

; the energizers blink, ten fields on and ten off
pillblk lda     <ticks
        anda    #7
        bne     pk9
        lda     <pilltog
        eora    #1
        sta     <pilltog
        ldx     #PILLS
        lda     #4
        sta     <ctry
pk1     pshs    x
        lda     ,x
        ldb     1,x
        sta     <ctx
        stb     <cty
        jsr     tfl
        bita    #T_PILL
        beq     pk3
        lda     <cty
        ldb     #6
        mul
        addb    #MAZE_Y+1
        lda     #32
        mul
        addb    <ctx
        adca    #0
        std     <doff
        ldx     #BGBUF
        leax    d,x
        tst     <pilltog
        beq     pk2
        clr     ,x
        clr     32,x
        clr     64,x
        clr     96,x
        bra     pk2a
pk2     lda     #$3C
        sta     ,x
        sta     96,x
        lda     #$7E
        sta     32,x
        sta     64,x
pk2a    lda     #1
        sta     <dw
        lda     #4
        sta     <dr
        jsr     dirty2
pk3     puls    x
        leax    2,x
        dec     <ctry
        bne     pk1
pk9     rts

; "1UP" blinks in play
upblk   lda     <ticks
        anda    #15
        bne     ub9
        lda     <upblink
        eora    #1
        sta     <upblink
        lda     #$FF
        sta     <tcolr
        ldx     #s_1up
        tst     <upblink
        beq     ub1
        ldx     #s_3sp
ub1     lda     #0
        ldb     #SCORE_L
        jmp     text
ub9     rts

; the siren channel: eyes going home, blue ghosts, or the siren, which gets
; quicker as the maze empties
sirensel ldu    #ACTORS+ASIZE
        ldb     #4
ss1     lda     A_STATE,u
        cmpa    #GS_EYES
        bhs     ss_eye
        leau    ASIZE,u
        decb
        bne     ss1
        ldd     <frt
        beq     ss2
        ldu     #ACTORS+ASIZE
        ldb     #4
ss1a    tst     A_FR,u
        bne     ss_fr
        leau    ASIZE,u
        decb
        bne     ss1a
ss2     lda     <dotsleft
        ldb     #S_SIREN1
        cmpa    #180
        bhs     ss3
        incb
        cmpa    #120
        bhs     ss3
        incb
        cmpa    #70
        bhs     ss3
        incb
        cmpa    #30
        bhs     ss3
        incb
ss3     tfr     b,a
        jmp     siren
ss_eye  lda     #S_EYES
        jmp     siren
ss_fr   lda     #S_FRIGHT
        jmp     siren

; ---------------------------------------------------------------------------
; dying
diestart lda    #ST_DIE
        sta     <gstate
        ldd     #0
        std     <stim
        jsr     quiet
        lda     #S_SILENCE
        jmp     siren

lg_die  ldd     <stim
        addd    #1
        std     <stim
        cmpd    #60
        bne     dd1
        clr     <gvis           ; the ghosts go; he folds up
        clr     <fruit
        lda     #S_DEATH
        ldb     #P_BIG
        jsr     effect
        rts
dd1     cmpd    #60
        blo     dd9
        subd    #60
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        cmpb    #10
        bhs     dd2
        stb     <dieframe
        rts
dd2     clr     <pacvis
        ldd     <stim
        cmpd    #60+80+60
        blo     dd9
        tst     <lives
        beq     gameover
        dec     <lives
        jsr     panel
        jmp     newlife
dd9     rts

gameover lda    #$AA
        sta     <tcolr
        ldx     #s_over
        lda     #9
        ldb     #MAZE_Y+17*6
        jsr     text
        lda     #ST_OVER
        sta     <gstate
        ldd     #0
        std     <stim
        rts

lg_over ldd     <stim
        addd    #1
        std     <stim
        cmpd    #180
        blo     lo9
        lds     #$0400
        jmp     title
lo9     rts

; ---------------------------------------------------------------------------
; the level cleared: a second's pause, then the maze flashes
lvlstart lda    #ST_LEVEL
        sta     <gstate
        ldd     #0
        std     <stim
        jsr     quiet
        lda     #S_SILENCE
        jmp     siren

lg_level ldd    <stim
        addd    #1
        std     <stim
        cmpd    #60
        bne     lv1
        ; stop drawing; page A gets the plain maze, page B the white one
        lda     #1
        sta     <noren
        clr     <gvis
        clr     <rdy
        orcc    #$10
        ldx     #BGBUF
        ldu     #PAGEA
lv0     ldd     ,x++
        std     ,u++
        cmpx    #BGBUF+6144
        bne     lv0
        lda     #MZ_WHITE>>16
        ldx     #MZ_WHITE&$FFFF
        pshs    a
        tfr     x,d
        addd    <pho+1
        std     <tmp
        puls    a
        adca    <pho
        sta     XM0
        lda     <tmp
        sta     XM1
        lda     <tmp+1
        sta     XM2
        ldx     #PAGEB
lv0a    lda     XMD
        sta     ,x+
        cmpx    #PAGEB+6144
        bne     lv0a
        andcc   #$EF
        rts
lv1     cmpd    #60
        blo     lv9
        cmpd    #60+12*8
        bhs     lv2
        subd    #60             ; every 12 fields, the other page
lvm     cmpd    #24
        blo     lvm1
        subd    #24
        bra     lvm
lvm1    tstb
        beq     lvw
        cmpb    #12
        bne     lv9
        lda     #F_PGA
        jmp     setf
lvw     lda     #F_PGB
        jmp     setf
lv2     ; on to the next level: drawing on B, A showing
        lda     #F_PGA
        jsr     setf
        ldd     #PAGEB
        std     <bpage
        ldd     #LISTB
        std     <blist
        lda     #1
        sta     <bflag
        inc     <level
        jsr     newlevel
        jmp     newlife2
lv9     rts

; after a level: the actors are placed already
newlife2 clr    <gmode
        ldd     #120
        std     <rlen
        clr     <first
        jmp     ready

; ---------------------------------------------------------------------------
; the picture: the back page put back clean, then everyone drawn on it
render  jsr     erase
        jsr     mix
        lda     #28
        sta     <dlim
        tst     <fruit
        beq     rd1
        ldx     <lvrow
        lda     19,x
        adda    #F_FR_CHERRY
        ldb     #52
        stb     <sx
        ldb     #105
        stb     <sy
        jsr     drawspr
rd1     tst     <fpop
        beq     rd2
        lda     #48
        sta     <sx
        lda     #105
        sta     <sy
        lda     <fpopf
        jsr     drawspr
rd2     tst     <pacvis
        beq     rd4
        ldu     #ACTORS
        jsr     place
        bcs     rd4
        lda     <gstate
        cmpa    #ST_DIE
        bne     rd3
        ldd     <stim
        cmpd    #60
        blo     rd3
        lda     <dieframe
        adda    #F_DIE0
        bra     rd3a
rd3     ldb     A_MOVED,u
        lsrb
        andb    #3
        ldx     #MOUTH
        lda     b,x
        ldb     A_DIR,u
        pshs    a
        lda     #3
        mul
        addb    ,s+
        tfr     b,a
        adda    #F_PAC_U0
rd3a    jsr     drawspr
rd4     jsr     mix
        tst     <gvis
        beq     rd9
        ldu     #ACTORS+4*ASIZE ; orange first, red last (on top)
        lda     #4
        sta     <gi
rd5     tst     A_PTS,u
        beq     rd6
        ; its points, where it was eaten (kept inside the maze)
        lda     A_X,u
        lsra
        suba    #8
        bcc     rd5a
        clra
rd5a    cmpa    #96
        bls     rd5b
        lda     #96
rd5b    sta     <sx
        jsr     place
        lda     A_PTS,u
        jsr     drawspr
        bra     rd8
rd6     jsr     place
        bcs     rd8
        lda     A_STATE,u
        cmpa    #GS_EYES
        blo     rd6a
        lda     A_DIR,u
        adda    #F_EYES_U
        bra     rd7
rd6a    lda     <ticks
        lsra
        lsra
        lsra
        anda    #1
        tst     A_FR,u
        beq     rd6b
        tst     <white
        beq     rd6c
        adda    #F_FLASH1
        bra     rd7
rd6c    adda    #F_BLUE1
        bra     rd7
rd6b    asla
        asla
        adda    A_DIR,u
        pshs    a
        lda     A_ID,u
        deca
        asla
        asla
        asla
        adda    ,s+
        adda    #F_G01U
rd7     jsr     drawspr
rd8     leau    -ASIZE,u
        dec     <gi
        bne     rd5
rd9     rts

; place: <sx, <sy for actor U; carry set if he is out of sight (the tunnel)
place   lda     A_X,u
        suba    #7
        bcs     pl_no
        cmpa    #224-14
        bhs     pl_no
        tfr     a,b
        andb    #1              ; the half colour pixel: drawn as a screen pixel
        lsra
        tst     A_PTS,u
        bne     pl_y
        sta     <sx
        stb     <shalf
pl_y    ldb     A_Y,u           ; 3/4 of y, plus the maze's top, less 6
        clra
        std     <tmp
        aslb
        rola
        addd    <tmp
        lsra
        rorb
        lsra
        rorb
        addb    #MAZE_Y-6
        stb     <sy
        clra
        rts
pl_no   coma
        rts

; ---------------------------------------------------------------------------
s_1up   fcn     "1UP"
s_3sp   fcn     "   "
s_high  fcn     "HIGH"
s_ready fcn     "READY!"
s_p1    fcn     "PLAYER ONE"
s_over  fcn     "GAME  OVER"
s_title fcn     "CHOMP"
s_char  fcn     "CHARACTER / NICKNAME"
s_red   fcn     "RED    CHASER"
s_pink  fcn     "PINK   AMBUSHER"
s_cyan  fcn     "CYAN   FICKLE"
s_orng  fcn     "ORANGE SHY"
s_dot   fcn     ".  10 PTS"
s_pill  fcn     "O  50 PTS"
s_go1   fcn     "FIRE BUTTON: JOYSTICK"
s_go2   fcn     "SPACE BAR  : ARROW KEYS"
s_col   fcn     "S: SWAP BLUE AND ORANGE"
s_by    fcn     "COCO2 NANO 2026"
s_wait  fcn     "ONE MOMENT"
