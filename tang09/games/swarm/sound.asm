; ===========================================================================
; sound.asm -- the sound: the swarm's hum, and one sound over it
;
; The HS interrupt plays a sample a scan line (15.7 kHz) from the 256-byte
; page its LDA names (IRQ_PG, the operand's high byte; IRQ_RP, the low, is
; where in it), and that costs half the 6809's time whatever is played.
;
; The hum costs nothing more: it is pages of its own (HUMP, from the
; extended memory), each a whole number of the buzz's periods, so the
; interrupt can go round one for ever, and once a field (humfield) the
; page is changed for a louder or a quieter one, which makes the throb.
;
; Any other sound plays from the ring at RING instead: mix keeps it filled
; up to just short of where the interrupt reads, from the extended memory,
; where the sounds are the ring's own bytes (level x 4 + 2: bit 1 keeps
; the RS-232 line idle for the Nano's printer).  A sound started over one
; that matters no more than it does (SNDTAB's priority) takes its place, as
; on the arcade's sound board; when it ends the hum comes back.
; ===========================================================================
MIXMIN  equ     16              ; pairs free before mix bothers
SILW    equ     $7A7A           ; two samples of silence: level 30 (x 4 + 2)
IRQ_PG  equ     IRQ_RP-1        ; the page the interrupt plays
ST_A    equ     0               ; SNDTAB: the address (3)
ST_N    equ     3               ;   pairs (2)
ST_PRI  equ     5
ST_LOOP equ     6
ST_SIZE equ     8
HUM1    equ     1               ; sloop's: the slow hum, the quick
HUM2    equ     2

; sndinit: the ring silent, nothing playing
sndinit ldx     #RING
        ldd     #SILW
sni1    std     ,x++
        cmpx    #RING+256
        bne     sni1
        clr     <wpos
        clr     <con
        clr     <lon
        clr     <humson
        clr     <mclean
        lda     #RING/256
        sta     IRQ_PG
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
snd2    jsr     wake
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
        jsr     mix             ; (a stretch of it in the ring first)
        lda     #RING/256       ; then the interrupt plays the ring
        sta     IRQ_PG
snd9    puls    a,b,x,pc

; sloop: the hum: A 0 none, HUM1 slow, HUM2 quick
sloop   sta     <humson
        rts

; sndstop: everything quiet (the ring goes silent as mix goes round)
sndstop clr     <con
        clr     <humson
        lda     #128
        sta     <mclean
        lda     #RING/256
        sta     IRQ_PG
        rts

; humfield: at each field sync, the hum's next page (its throb), unless a
; sound is playing from the ring
humfield tst    <con
        bne     hf9
        lda     <humson
        bne     hf1
        lda     #RING/256       ; no hum: the ring (silence)
        sta     IRQ_PG
hf9     rts
hf1     inc     <humph
        ldx     #THROB1         ; the throb: a page by the field
        ldb     #THROB1L
        cmpa    #1
        beq     hf2
        ldx     #THROB2
        ldb     #THROB2L
hf2     cmpb    <humph
        bhi     hf3
        clr     <humph
hf3     ldb     <humph
        lda     b,x
        sta     IRQ_PG
        rts

; ---------------------------------------------------------------------------
; mix: if a field sync has come, fspoll; and if a sound is playing (or the
; silence is still to go round), the ring filled up to just short of where
; the interrupt reads
mix     lda     PIA0CB
        bpl     mx00
        jsr     fspoll
mx00    lda     <con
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
        beq     mx6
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
        clr     <con            ; done: the hum back, the ring silent behind
        jsr     humfield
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
