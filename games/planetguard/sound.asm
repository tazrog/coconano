; ===========================================================================
; sound.asm -- the sound: one stream, as the arcade game's own sound CPU
;
; The HS interrupt plays the ring at RING, a sample a scan line (15.7 kHz),
; and that costs half the 6809's time whatever is done.  mix keeps the ring
; filled up to just short of where the interrupt reads, from the one sound
; that plays: a sound started over one that matters no more than it does
; (SNDTAB's priority) takes its place, as on the arcade's sound board, and
; when it ends the loop under it -- the thrust, while the ship is thrusting --
; goes on.  With nothing at all to play the ring is written with silence once
; round, and mix rests.
;
; The sounds are in the extended memory as the ring's own bytes (level x 4
; + 2: bit 1 keeps the RS-232 line idle for the Nano's printer), so filling
; the ring is a copy: two samples for 16 cycles.
; ===========================================================================
MIXMIN  equ     16              ; pairs free before mix bothers
SILW    equ     $7A7A           ; two samples of silence: level 30 (x 4 + 2)
ST_A    equ     0               ; SNDTAB: the address (3)
ST_N    equ     3               ;   pairs (2)
ST_PRI  equ     5
ST_LOOP equ     6
ST_SIZE equ     8

; sndinit: the ring silent, nothing playing
sndinit ldx     #RING
        ldd     #SILW
sni1     std     ,x++
        cmpx    #RING+256
        bne     sni1
        clr     <wpos
        clr     <con
        clr     <lon
        clr     <lsn
        clr     <mclean
        rts

; soundoff: the interrupt stopped, the ring and DAC silent
soundoff orcc   #$50
        bsr     sndinit
        lda     #SILW/256
        sta     DAC
        rts

; wake: mix about to start again after resting: its writing put just ahead
; of where the interrupt reads
wake    pshs    a
        lda     <con
        ora     <lon
        ora     <mclean
        bne     wk9
        lda     IRQ_RP
        adda    #4
        anda    #$FE
        sta     <wpos
wk9     puls    a,pc

; snd: sound A (SN_), if it matters as much as the one playing
snd     pshs    a,b,x
        deca
        ldb     #ST_SIZE
        mul
        ldx     #SNDTAB
        abx
        tst     <con
        beq     snd2
        lda     ST_PRI,x
        cmpa    <cpri
        blo     snd9
snd2     jsr     wake
        lda     ST_A,x
        sta     <ca
        ldd     ST_A+1,x
        std     <ca+1
        ldd     ST_N,x
        std     <cn
        lda     ST_PRI,x
        sta     <cpri
        lda     #1
        sta     <con
snd9     puls    a,b,x,pc

; sloop: the loop under the sounds: sound A, or 0 for none
sloop   pshs    a,b,x
        cmpa    <lsn
        beq     slp9
        sta     <lsn
        tsta
        bne     slp1
        clr     <lon
        puls    a,b,x,pc
slp1     jsr     wake
        deca
        ldb     #ST_SIZE
        mul
        ldx     #SNDTAB
        abx
        lda     ST_A,x
        sta     <la
        sta     <lp
        ldd     ST_A+1,x
        std     <la+1
        std     <lp+1
        ldd     ST_N,x
        std     <ln0
        std     <ln
        lda     #1
        sta     <lon
slp9     puls    a,b,x,pc

; sndstop: everything quiet (the ring goes silent as mix goes round)
sndstop clr     <con
        clr     <lon
        clr     <lsn
        lda     #128
        sta     <mclean
        rts

; ---------------------------------------------------------------------------
; mix: if a field sync has come, fspoll; and if anything is sounding (or the
; silence is still to go round), the ring filled up to just short of where
; the interrupt reads
mix     lda     PIA0CB
        bpl     mx00
        jsr     fspoll
mx00    lda     <con
        ora     <lon
        ora     <mclean
        beq     mx99
        lda     IRQ_RP          ; pairs free: up to two short of the reader
        suba    <wpos
        suba    #2
        lsra
        cmpa    #MIXMIN
        bhs     mx0
mx99    rts
mx0     sta     <mleft
mx1     lda     <wpos           ; a stretch, to the ring's end at most
        nega
        lsra
        bne     mx2
        lda     #128
mx2     cmpa    <mleft
        bls     mx3
        lda     <mleft
mx3     sta     <mn
        ldx     #RING
        ldb     <wpos
        abx
        tst     <con
        beq     mx5
        ; the sound: as much of it as is left, up to the stretch
        ldd     <cn
        tsta
        bne     mx4
        cmpb    <mn
        bhs     mx4
        stb     <mn
mx4     lda     <ca
        sta     XM0
        ldd     <ca+1
        std     XM1
        jsr     mcopy
        ldb     <mn
        clra
        addd    <ca+1
        std     <ca+1
        bcc     mx4a
        inc     <ca
mx4a    ldd     <cn
        subb    <mn
        sbca    #0
        std     <cn
        bne     mx8
        clr     <con            ; done: the loop again from its start
        lda     <la
        sta     <lp
        ldd     <la+1
        std     <lp+1
        ldd     <ln0
        std     <ln
        bra     mx8
mx5     tst     <lon
        beq     mx6
        ldd     <ln             ; the loop: to its end at most
        tsta
        bne     mx5a
        cmpb    <mn
        bhs     mx5a
        stb     <mn
mx5a    lda     <lp
        sta     XM0
        ldd     <lp+1
        std     XM1
        jsr     mcopy
        ldb     <mn
        clra
        addd    <lp+1
        std     <lp+1
        bcc     mx5b
        inc     <lp
mx5b    ldd     <ln
        subb    <mn
        sbca    #0
        std     <ln
        bne     mx8
        lda     <la             ; round again
        sta     <lp
        ldd     <la+1
        std     <lp+1
        ldd     <ln0
        std     <ln
        bra     mx8
mx6     lda     <mn             ; silence, once round
        cmpa    <mclean
        bls     mx6a
        lda     <mclean
        sta     <mn
mx6a    ldb     <mn
        ldu     #SILW
mx6b    stu     ,x++
        decb
        bne     mx6b
        lda     <mclean
        suba    <mn
        sta     <mclean
        bra     mx9
mx8     lda     #128            ; sounding: the silence to go round after
        sta     <mclean
mx9     lda     <mn
        asla
        adda    <wpos
        sta     <wpos
        lda     <mleft
        suba    <mn
        sta     <mleft
        beq     mx10
        lda     <con
        ora     <lon
        ora     <mclean
        lbne    mx1
mx10    lda     PIA0CB
        bpl     mx99b
        jmp     fspoll
mx99b   rts

; mcopy: mn pairs from the extended memory to X
mcopy   ldu     #XMD
        lda     <mn
        lsra
        lsra
        beq     mc4
        sta     <mk4
mc1     lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        dec     <mk4
        bne     mc1
mc4     lda     <mn
        anda    #3
        beq     mc9
        sta     <mk4
mc5     lda     ,u
        ldb     ,u
        std     ,x++
        dec     <mk4
        bne     mc5
mc9     rts
