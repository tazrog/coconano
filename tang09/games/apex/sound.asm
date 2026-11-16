; ===========================================================================
; sound.asm -- the engine and the effects
;
; The HS interrupt plays a sample a scan line from a 256-byte page, its
; read index (IRQ_RP) going round and round: a page of k periods sounds at
; k x 61.4 Hz, and nothing need be made while the game runs.  The game
; only picks the page, a field at a time (sndtick), by storing its high
; byte in the interrupt's LDA (IRQ_PG):
;
;   the engine: a pulse, high a third of its period, on pages 1-14 (61 to
;     860 Hz); the revs give a page and a fraction, and the fraction picks
;     the page above often enough (each field) to sound between the two
;   an effect: a script of pages and how many fields each (FXTAB): the
;     beeps, noise for a crash, a squeal or the grass taking turns with the
;     engine
; ===========================================================================
IRQ_PG  equ     IRQ_RP-1        ; the page the interrupt reads
SILB    equ     32*4+2          ; a sample of silence

; sndinit: silence, nothing playing
sndinit clr     <fkind
        clr     <fnum
        clr     <eamp
        lda     #SIL
        sta     <fpage
        ldx     #PGTAB
        lda     a,x
        sta     IRQ_PG
        rts

; mix: the field syncs seen to (fspoll), every register kept.  Called from
; everywhere that runs for long, so a page goes up at its sync.
mix     pshs    a
        lda     <fscnt
        cmpa    <fsseen
        puls    a
        beq     mx9
        pshs    d,x,y,u
        jsr     fspoll
        puls    d,x,y,u
mx9     rts

; ---------------------------------------------------------------------------
; sfx: effect A (FX_), over whatever is sounding (none on the title)
sfx     tst     <gstate
        beq     sx9
        pshs    d,x
        sta     <fnum
        deca
        asla
        ldx     #FXTAB
        ldx     a,x
        stx     <fsp
        lda     #1
        sta     <fst            ; (its first step at the next field)
        sta     <fkind
        puls    d,x
sx9     rts

; sfxlow: effect A, unless one that matters more is sounding
sfxlow  tst     <fkind
        beq     sfx
        cmpa    <fnum
        beq     sfx
        pshs    a
        lda     <fnum
        cmpa    #FX_SQUEAL
        beq     sl2
        cmpa    #FX_OFFRD
        beq     sl2
        cmpa    #FX_SHIFT
        beq     sl2
        puls    a,pc
sl2     puls    a
        bra     sfx

; sndtick: the page for this field: the effect's step, or the engine's
sndtick tst     <fkind
        beq     sk5
        dec     <fst
        bne     sk4
        ldx     <fsp            ; its next step
        lda     ,x+
        cmpa    #$FF
        bne     sk2
        clr     <fkind          ;   (the end)
        clr     <fnum
        bra     sk5
sk2     sta     <fpage
        lda     ,x+
        sta     <fst
        stx     <fsp
sk4     lda     <fpage
        cmpa    #ENG
        bne     sk7
sk5     tst     <eamp           ; the engine: off, or its page between two
        bne     sk6
        lda     #SIL
        bra     sk7
sk6     lda     <kf
        asla
        asla
        asla
        asla
        adda    <edacc
        sta     <edacc
        lda     <kf
        lsra
        lsra
        lsra
        lsra
        adca    #0
sk7     ldx     #PGTAB
        lda     a,x
        sta     IRQ_PG
        rts

; engine: the engine's page from the revs: v in the gear
engine  ldd     <v
        lslb                    ; v / 64
        rola
        lslb
        rola
        cmpa    #79
        bls     en1
        lda     #79
en1     ldx     #RPML
        tst     <gear
        beq     en2
        ldx     #RPMH
en2     lda     a,x
        ldx     #KTAB
        lda     a,x
        sta     <kf
        rts
