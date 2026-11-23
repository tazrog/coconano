; ===========================================================================
; snd2.asm -- the CoCo 2 edition's sound
;
; A CoCo 2 has no timer to make sound by itself, so the sound is made by
; the 6809 when it has nothing else to do:
;
;   - the effects (a tone and a noise) are made while a frame waits for
;     its field (idle), 72 cycles a sample, about 12.4 kHz, each stepped
;     60 times a second by the field IRQ (sfxtick);
;   - the tunes (two voices) are played between the play -- the title,
;     GET READY, a building cleared, GAME OVER -- with the picture still
;     (playmus), 84 cycles a sample, about 10.7 kHz.
;
; The two loops' branches take the same time whichever way they go (and are
; short: the < on each, as autobranchlength would make them long), so the
; pitches are what music2's tables say.  (The counts in the comments are the
; instructions'; a CoCo takes a cycle more for the write to the DAC, or two.)
; ===========================================================================

; irqh: the field sync: count it, step the effects
irqh    lda     PIA0B           ; (the flag off)
        inc     <vcnt
        bsr     sfxtick
firqh   rti

; sfxtick: the effect tone and noise, a field on
sfxtick lda     <stl
        beq     sk4
        dec     <stl
        bne     sk2
        ldx     <stn            ; the tone ends: the next, or quiet
        beq     sk1
        bsr     tonego
        bra     sk4
sk1     clr     <stv
        bra     sk4
sk2     ldd     <stf
        addd    <stdf
        std     <stf
        lda     <stv
        suba    <stdv
        bcc     sk3
        clra
sk3     sta     <stv
sk4     lda     <snl
        beq     sk9
        dec     <snl
        bne     sk5
        clr     <snv
        clr     <nlev
        bra     sk9
sk5     ldd     <snf
        addd    <sndf
        std     <snf
        lda     <snv
        suba    <sndv
        bcc     sk6
        clra
sk6     sta     <snv
sk9     rts

; tonego: X = a tone: step, its change a field, volume, volume off, fields, next
tonego  ldd     ,x
        std     <stf
        ldd     2,x
        std     <stdf
        ldd     4,x
        sta     <stv
        stb     <stdv
        lda     6,x
        sta     <stl
        ldd     7,x
        std     <stn
        rts

; sfxtone: X = a tone, now (it takes the place of the one sounding)
sfxtone pshs    cc,d,x
        orcc    #$50
        bsr     tonego
        puls    cc,d,x,pc

; sfxnoise: X = a noise: step, its change, volume, volume off, fields
sfxnoise
        pshs    cc,d
        orcc    #$50
        ldd     ,x
        std     <snf
        ldd     2,x
        std     <sndf
        ldd     4,x
        sta     <snv
        stb     <sndv
        lda     6,x
        sta     <snl
        puls    cc,d,pc

; hush: no effects, no tune waiting
hush    pshs    cc
        orcc    #$50
        clr     <stl
        clr     <stv
        clr     <snl
        clr     <snv
        clr     <nlev
        clr     <ptune
        clr     <ptune+1
        puls    cc,pc

; playtune: X = a tune, played when the frame is drawn (the one for the
; play itself is not played: there is no time for it during the play)
playtune
        cmpx    #t_game
        beq     pt9
        stx     <ptune
pt9     rts

stoptune
        clr     <ptune
        clr     <ptune+1
        rts

; ---------------------------------------------------------------------------
; idle: until vcnt = A, the effects sounding meanwhile
idle    sta     <g0
il1     ldd     <ph1            ; 5   the tone: a square
        addd    <stf            ; 6
        std     <ph1            ; 5
        ldb     <nlev           ; 4   the noise's level
        tsta                    ; 2
        bpl     <il2             ; 3
        addb    <stv            ; 4   with the tone's, in its high half
        bra     <il3             ; 3
il2     brn     <il2             ; 3
        nop                     ; 2
        nop                     ; 2
il3     lslb                    ; 2
        lslb                    ; 2
        stb     PIA1A           ; 5
        ldd     <ph3            ; 5   the noise: a new level each time
        addd    <snf            ; 6   its phase goes round
        std     <ph3            ; 5
        bcc     <il5             ; 3
        lda     <lfsr
        lsla
        bcc     <il4
        eora    #$1D
il4     sta     <lfsr
        clrb
        lsra
        bcc     <il4a
        ldb     <snv
il4a    stb     <nlev
il5     lda     <vcnt           ; 4
        cmpa    <g0             ; 4
        bne     <il1             ; 3   = 71
        rts

; idlen: B samples of the effects (72 cycles each)
idlen   stb     <g0
in1     ldd     <ph1            ; 5   (as idle)
        addd    <stf            ; 6
        std     <ph1            ; 5
        ldb     <nlev           ; 4
        tsta                    ; 2
        bpl     <in2             ; 3
        addb    <stv            ; 4
        bra     <in3             ; 3
in2     brn     <in2             ; 3
        nop                     ; 2
        nop                     ; 2
in3     lslb                    ; 2
        lslb                    ; 2
        stb     PIA1A           ; 5
        ldd     <ph3            ; 5
        addd    <snf            ; 6
        std     <ph3            ; 5
        bcc     <in5             ; 3
        lda     <lfsr
        lsla
        bcc     <in4
        eora    #$1D
in4     sta     <lfsr
        clrb
        lsra
        bcc     <in4a
        ldb     <snv
in4a    stb     <nlev
in5     nop                     ; 2
        dec     <g0             ; 6
        bne     <in1             ; 3   = 71
        rts

; waitfr: until the frame's two fields are up (the effects meanwhile), and
; then on until the beam has gone by the spy, so that he is taken off and
; drawn again while the beam is elsewhere (or he would be missing from the
; field it went by in).  A frame that took longer waits for the next field,
; and then the same: when the screen is busy it is 20 frames a second for
; a while, but the spy never flickers.
waitfr  lda     <vcnt
        suba    <lastfr
        cmpa    #2
        bhs     wt1
        lda     <lastfr
        adda    #2
        bra     wt2
wt1     lda     <vcnt           ; late: the next field
        inca
wt2     bsr     idle
        lda     <vcnt
        sta     <lastfr
        ; the camera, now, while the beam is off the picture (the SAM's
        ; display offset: the Nano's VDG takes it at once, so moved during
        ; the picture it would tear it).  It keeps the spy's floor where it
        ; is on the screen (its top at line 80) and moves a floor at a time,
        ; half-way through a ride in a lift, up or down
        ldd     <plf
        subd    #11
        lbsr    storey
        lbsr    stline
        subd    #80
        bpl     wt3
        ldd     #0
wt3     cmpd    #CAMMAX
        bls     wt4
        ldd     #CAMMAX
wt4     std     <camd
        lbsr    showcam
        ldb     <beamn
        beq     wt9
        bsr     idlen
wt9     rts

; ---------------------------------------------------------------------------
; playmus: X = a tune (its melody's and bass's notes: note, fields; $FF at
; the end to go round, $FE to stop).  A = 0: played to its end.  A = 1 (the
; title): round and round until a key: A = 1 then to start, 2 for C.
MV1     equ     22              ; the melody's level
MV2     equ     18              ; the bass's
playmus pshs    b,x,y,u
        sta     <g3
        stx     <mloop
pm0     ldx     <mloop
        ldd     ,x
        std     <mp1
        ldd     2,x
        std     <mp2
        clr     <mt1
        clr     <mt2
        inc     <mt1
        inc     <mt2
        lbsr    pmstep
        lda     <vcnt
        sta     <g0
pm1     ldd     <mph1           ; 5   the melody
        addd    <mf1            ; 6
        std     <mph1           ; 5
        clrb                    ; 2
        tsta                    ; 2
        bpl     <pm2             ; 3
        ldb     #MV1            ; 2
        bra     <pm3             ; 3
pm2     brn     <pm2             ; 3
        nop                     ; 2
pm3     stb     <g1             ; 4
        ldd     <mph2           ; 5   the bass
        addd    <mf2            ; 6
        std     <mph2           ; 5
        ldb     <g1             ; 4
        tsta                    ; 2
        bpl     <pm4             ; 3
        addb    #MV2            ; 2
        bra     <pm5             ; 3
pm4     brn     <pm4             ; 3
        nop                     ; 2
pm5     lslb                    ; 2
        lslb                    ; 2
        stb     PIA1A           ; 5
        lda     <vcnt           ; 4
        cmpa    <g0             ; 4
        beq     <pm1             ; 3   = 82
        ; a field on: the notes
        sta     <g0
        lbsr    pmstep
        bcs     pm8             ; the end
        tst     <g3
        beq     pm1
        ; the title: a key? (every fourth field)
        lda     <vcnt
        anda    #3
        lbne    pm1
        lbsr    readjoy
        lda     <joyp
        bita    #J_FIRE|J_START|J_JUMP
        bne     pm7
        lda     #$F7            ; C
        sta     PIA0B
        lda     PIA0A
        ldb     #$FF
        stb     PIA0B
        bita    #1
        bne     pm6
        tst     <t5
        bne     pm1
        lda     #1
        sta     <t5
        lda     #2
        bra     pm9
pm6     clr     <t5
        bra     pm1
pm7     lda     #1
        bra     pm9
pm8     clra
pm9     clr     PIA1A           ; quiet
        puls    b,x,y,u,pc

; pmstep: each voice a field on; a note ended, the next.  C set at the end
pmstep  dec     <mt1
        bne     ps2
        ldx     <mp1
        lda     ,x+
        cmpa    #$FE
        beq     ps9
        cmpa    #$FF
        bne     ps1
        ldx     <mloop          ; round again
        ldd     2,x
        std     <mp2
        ldx     ,x
        lda     ,x+
        ldb     #1
        stb     <mt2
ps1     ldb     ,x+
        stb     <mt1
        stx     <mp1
        bsr     notef
        std     <mf1
        bne     ps2
        std     <mph1           ; a rest: quiet
ps2     dec     <mt2
        bne     ps8
        ldx     <mp2
        lda     ,x+
        cmpa    #$FE
        bhs     ps8             ; (the melody ends it)
        ldb     ,x+
        stb     <mt2
        stx     <mp2
        bsr     notef
        std     <mf2
        bne     ps8
        std     <mph2
ps8     andcc   #$FE
        rts
ps9     orcc    #1
        rts

; notef: A = a note (MIDI, 0 a rest) -> D = its step (Z set for a rest)
notef   tsta
        beq     nf9
        pshs    x
        suba    #NOTE0
        lsla
        ldx     #notetab
        ldd     a,x
        puls    x,pc
nf9     clrb
        rts
