; ===========================================================================
; hollow.asm -- THE HOLLOW KING, a text adventure in a single deep dungeon,
; for the CoCo Nano (its 1 MB of extended memory holds the dungeon) or a
; 64K CoCo 2 (the RAM under the ROMs holds the text and the current level).
;
; RUN"HOLLOW" LOADMs this (the code and its tables at $2A00, and the scripts,
; the hero's making and the disk at $1900, in graphics pages Disk BASIC is
; not using: below its loader line at $2601) and starts it.  It reads the
; shared text (HKTEXT.DAT), then each level's file (HKLEV01.DAT ...) when the
; level is reached.
; Color BASIC and Disk BASIC stay switched in throughout: their keyboard,
; their disk routine and their interrupt are used as they are.
;
; Files:  defs.asm     the memory, the state, the data's shapes
;         tables.asm   (build.py) monsters, items, classes, spells, verbs ...
;         screen.asm   the window, words wrapped, the typed line
;         text.asm     strings out of the extended memory
;         parse.asm    words and verbs; the main loop
;         world.asm    levels, rooms, moving, looking, the map
;         items.asm    the pack, the floor, treasure, the merchant, the sheet
;         combat.asm   the fights
;         magic.asm    spells, powers, potions, resting, the other verbs
;         event.asm    the rooms' scripts
;         create.asm   the title and the hero
;         disk.asm     files in, games saved
; ===========================================================================
        pragma  autobranchlength
        setdp   0

        include "defs.asm"

        org     $2A00
start   lds     #STACK
        ldx     #STATE          ; the state cleared (the board's RAM is not zero)
hst1     clr     ,x+
        cmpx    #STATEEND
        blo     hst1
        ldx     #dstk
        stx     dsp
        lda     #$FF
        sta     eqw
        sta     eqa
        sta     eqs
        sta     eqr
        sta     eqm
        ldd     TIMER           ; the dice from the clock
        ora     #1
        std     seed
        jsr     xmtest          ; a Nano's extended memory?
        bcs     hst1b
        lda     #1
        sta     realxm
        sta     $FFD9           ; (a Nano: double speed, SAM R1)
        bra     hst2
hst1b   clr     realxm          ; a CoCo 2: 64K, the data under the ROMs
        jsr     ram64
        bcc     hst2
        jsr     clsall
        ldx     #s_no64
        jsr     rawmsg
st1a    bra     st1a
hst2    ldx     #s_titlef       ; the title picture, shown while the text loads
        jsr     dkload
        clr     lvram           ; (it is where a CoCo 2 keeps its level)
        jsr     showpic
        tst     textok          ; the shared text, once
        bne     st3
        ldx     #s_textf
        jsr     dkload
        bcs     st1a
        lda     #1
        sta     textok
st3     jsr     getkey0         ; a key, and on
        jsr     txtmode
        jsr     title
        bcs     st4             ; a saved game: where it was
        lda     #1
        ldb     #$FF
        jsr     golevel
        jmp     mainlp
st4     lda     curlev
        ldb     curroom
        jsr     golevel
        jmp     mainlp

textok  fcb     0               ; (in the code: these survive a new game)
xlv     fcb     0,0             ; the levels whose data is in the extended memory
realxm  fcb     0               ; 1: a Nano's extended memory; 0: a CoCo 2's RAM
lvram   fcb     0               ; (a CoCo 2) the level in the RAM under the ROMs
s_titlef fcc    "HKTITLE DAT"
s_textf fcc     "HKTEXT  DAT"
s_no64  fcc     "THE HOLLOW KING NEEDS A 64K"
        fcb     13
        fcc     "COCO 2 (OR A COCO NANO)."
        fcb     0

; rawmsg: the 0-ended capitals at X on the text screen (13 a new line)
rawmsg  ldu     #TEXT+64
rm1     lda     ,x+
        beq     rm9
        cmpa    #13
        bne     rm2
        tfr     u,d
        addd    #32
        andb    #$E0
        tfr     d,u
        bra     rm1
rm2     jsr     scrc
        sta     ,u+
        bra     rm1
rm9     rts

; ram64: 64K of RAM, the top half under the ROMs?  (written and read back in
; all-RAM mode, and not the bottom half seen again)  carry set if not
ram64   pshs    cc
        orcc    #$50
        sta     $FFDF
        clr     STATE           ; (cleared: it must not change)
        lda     #$55
        sta     STATE+$8000
        cmpa    STATE+$8000
        bne     r64n
        lda     #$AA
        sta     STATE+$8000
        cmpa    STATE+$8000
        bne     r64n
        tst     STATE
        bne     r64n
        sta     $FFDE
        puls    cc
        andcc   #$FE
        rts
r64n    sta     $FFDE
        clr     STATE
        puls    cc
        orcc    #1
        rts

; showpic: the title picture at TITLEPIC, in PMODE 4 (buff on black)
showpic lda     #$F8            ; graphics 256 x 192, two colours, the buff set
        sta     VDG
        sta     $FFC0           ; SAM V = 110
        sta     $FFC3
        sta     $FFC5
        lda     #TITLEPIC/512
        bra     setf
; txtmode: back to the text screen
txtmode sta     $FFC0           ; SAM V = 000
        sta     $FFC2
        sta     $FFC4
        jsr     vmode
        lda     #TEXT/512
; setf: the SAM's display page (A, 512-byte units)
setf    ldx     #$FFC6
        ldb     #7
sf1f    lsra
        bcc     sf2f
        sta     1,x             ; (set)
        bra     sf3f
sf2f    sta     ,x              ; (clear)
sf3f    leax    2,x
        decb
        bne     sf1f
        rts

; xmtest: is the extended memory there?  (the port steps its address when
; read: $FF52 counts on)  carry set if not
xmtest  clr     XM0
        clr     XM1
        clr     XM2
        lda     XMD
        lda     XMD
        lda     XM2
        cmpa    #2
        bne     xt8
        andcc   #$FE
        rts
xt8     orcc    #1
        rts

; ---------------------------------------------------------------------------
; death: the hero has fallen: restore, or a new game
death   jsr     endtext
        ldd     #ST_DEATH
        jsr     msg
        ldd     #ST_DEATH_ASK
        jsr     pstr
        jsr     endtext
dt1d    jsr     getkey
        cmpa    #'R'
        beq     dt2d
        cmpa    #'r'
        beq     dt2d
        cmpa    #'N'
        beq     dt3d
        cmpa    #'n'
        beq     dt3d
        bra     dt1d
dt2d    clr     dead
        jsr     restore
        bcs     dt3d
        lda     curlev
        ldb     curroom
        jsr     golevel
        jmp     mainlp
dt3d    jmp     start

; victory: the Hollow King is dust
victory jsr     endtext
        ldd     #ST_VICTORY
        jsr     msg
        lda     #FL_TAMSIN_FREE
        jsr     flagtst
        beq     hvi1
        ldd     #ST_VICTORY_TAMSIN
        jsr     msg
hvi1     lda     #FL_WENDEL_FREE
        jsr     flagtst
        beq     hvi2
        ldd     #ST_VICTORY_WENDEL
        jsr     msg
hvi2     ldd     #ST_VICTORY_END
        jsr     msg
        jsr     v_score
        ldd     #MS_ANYKEY
        jsr     pstr
        jsr     endtext
        jsr     getkey
        jmp     start

        include "screen.asm"
        include "text.asm"
        include "parse.asm"
        include "world.asm"
        include "items.asm"
        include "combat.asm"
        include "magic.asm"
        include "tables.asm"
progend
        org     $1900           ; (the second part: after the state, below BASIC's loader)
lowcode
        include "event.asm"
        include "create.asm"
        include "disk.asm"
lowend
        end     start
