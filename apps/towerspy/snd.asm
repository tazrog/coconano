; ===========================================================================
; snd.asm -- the sound: three voices into the DAC, and the field IRQ
;
; firqh runs on the GIME's timer, SR times a second (music.py): it adds
; each voice's step to its phase and sends the sum of the voices whose
; phase has its top bit set to the DAC.  Voice 3 is noise: its phase
; going round clocks a shift register, whose top bit it sounds.
;
; irqh runs on the picture's field sync (PIA0 CB1), 60 times a second:
; the page flip (when one is asked for and two fields have gone since the
; last), the palette (when asked), the tune and the effects.
; ===========================================================================

firqh   pshs    d
        lda     FIRQEN          ; (reading it says it was seen)
        clr     <smp
        ldd     <ph1
        addd    <fr1
        std     <ph1
        bpl     fq1
        ldb     <v1
        stb     <smp
fq1     ldd     <ph2
        addd    <fr2
        std     <ph2
        bpl     fq2
        ldb     <smp
        addb    <v2
        stb     <smp
fq2     ldb     <v3
        beq     fq4
        ldd     <ph3
        addd    <fr3
        std     <ph3
        bcc     fq3
        lda     <lfsr
        lsla
        bcc     fq2a
        eora    #$1D
fq2a    sta     <lfsr
fq3     lda     <lfsr
        bpl     fq4
        ldb     <smp
        addb    <v3
        stb     <smp
fq4     ldb     <smp
        stb     PIA1A
        puls    d
        rti

irqh    lda     PIA0BC
        bpl     irq9            ; (not the field)
        lda     PIA0B           ; (seen)
        inc     <vcnt
        lda     <flipreq
        beq     irq2
        lda     <vcnt
        suba    <lastfl
        cmpa    #2
        blo     irq2
        ldd     <flipoff
        std     VOFF
        clr     <flipreq
        lda     <vcnt
        sta     <lastfl
irq2    lda     <palreq
        beq     irq3
        ldx     #PALBUF
        ldu     #PALET
irq2a   ldd     ,x++
        std     ,u++
        cmpu    #PALET+16
        blo     irq2a
        clr     <palreq
irq3    bsr     tunetick
        lbsr    sfxtick
irq9    rti

; ---------------------------------------------------------------------------
; the tune: two voices of (note, fields), $FF to go round, $FE to stop

; playtune: X = the tune's header (two pointers)
playtune
        pshs    cc,d,x
        orcc    #$50
        stx     <mtune
        ldd     ,x
        std     <m1p
        ldd     2,x
        std     <m2p
        lda     #1
        sta     <m1t
        sta     <m2t
        sta     <mon
        clr     <mdone
        puls    cc,d,x,pc

stoptune
        pshs    cc
        orcc    #$50
        clr     <mon
        clr     <v1
        tst     <stl
        bne     st1
        clr     <v2
st1     puls    cc,pc

; notestep: A = a MIDI note -> D its step
notestep
        tfr     a,b
        clra
        lslb
        rola
        ldx     #notetab
        ldd     d,x
        rts

tunetick
        tst     <mon
        beq     tt9
        dec     <m1t
        bne     tt3
        ldx     <m1p
tt1     lda     ,x+
        cmpa    #$FF
        bne     tt2
        ldx     <mtune
        ldx     ,x
        bra     tt1
tt2     cmpa    #$FE
        bne     tt2b
        clr     <mon
        clr     <v1
        lda     #1
        sta     <mdone
        tst     <stl
        bne     tt9
        clr     <v2
        rts
tt2b    ldb     ,x+
        stb     <m1t
        stx     <m1p
        tsta
        beq     tt2c            ; a rest
        bsr     notestep
        std     <fr1
        lda     #56
        sta     <m1v
        bra     tt3
tt2c    clr     <m1v
tt3     dec     <m2t
        bne     tt6
        ldx     <m2p
tt4     lda     ,x+
        cmpa    #$FF
        bne     tt5
        ldx     <mtune
        ldx     2,x
        bra     tt4
tt5     cmpa    #$FE
        bne     tt5b
        lda     #1
        sta     <m2t
        bra     tt6
tt5b    ldb     ,x+
        stb     <m2t
        stx     <m2p
        tsta
        beq     tt5c
        tst     <stl
        bne     tt5d            ; (an effect has voice 2)
        bsr     notestep
        std     <fr2
tt5d    lda     #44
        sta     <m2v
        bra     tt6
tt5c    clr     <m2v
tt6     ; the notes die away a little
        inc     <mdiv
        lda     <mdiv
        anda    #3
        bne     tt7
        lda     <m1v
        cmpa    #24
        bls     tt6a
        suba    #4
        sta     <m1v
tt6a    lda     <m2v
        cmpa    #24
        bls     tt7
        suba    #4
        sta     <m2v
tt7     lda     <m1v
        anda    #$FC
        sta     <v1
        tst     <stl
        bne     tt9
        lda     <m2v
        anda    #$FC
        sta     <v2
tt9     rts

; ---------------------------------------------------------------------------
; the effects.  sfxtone: X = a tone (music.asm); sfxnoise: X = a noise

sfxtone pshs    cc,d
        orcc    #$50
        bsr     tonego
        puls    cc,d,pc

tonego  ldd     ,x
        std     <stf
        std     <fr2
        ldd     2,x
        std     <stdf
        lda     4,x
        sta     <stv
        lda     5,x
        sta     <stdv
        lda     6,x
        sta     <stl
        ldd     7,x
        std     <stn
        lda     <stv
        anda    #$FC
        sta     <v2
        rts

sfxnoise
        pshs    cc,d
        orcc    #$50
        ldd     ,x
        std     <snf
        std     <fr3
        ldd     2,x
        std     <sndf
        lda     4,x
        sta     <snv
        lda     5,x
        sta     <sndv
        lda     6,x
        sta     <snl
        lda     <snv
        anda    #$FC
        sta     <v3
        puls    cc,d,pc

sfxtick tst     <stl
        beq     sx3
        dec     <stl
        bne     sx1
        ldx     <stn            ; the next tone, or the tune has voice 2 again
        beq     sx0
        bsr     tonego
        bra     sx3
sx0     clr     <v2             ; (the bass comes back at its next note)
        bra     sx3
sx1     ldd     <stf
        addd    <stdf
        std     <stf
        std     <fr2
        lda     <stv
        suba    <stdv
        bcc     sx2
        clra
sx2     sta     <stv
        anda    #$FC
        sta     <v2
sx3     tst     <snl
        beq     sx9
        dec     <snl
        bne     sx4
        clr     <v3
        rts
sx4     ldd     <snf
        addd    <sndf
        bpl     sx5
        ldd     #$0100
sx5     std     <snf
        std     <fr3
        lda     <snv
        suba    <sndv
        bcc     sx6
        clra
sx6     sta     <snv
        anda    #$FC
        sta     <v3
sx9     rts

; silence: everything off
hush    pshs    cc
        orcc    #$50
        clr     <mon
        clr     <stl
        clr     <snl
        clr     <v1
        clr     <v2
        clr     <v3
        puls    cc,pc
