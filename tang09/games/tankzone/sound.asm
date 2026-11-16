; ===========================================================================
; sound.asm -- the mixer, and the sounds started
;
; The HS interrupt plays the ring at RING, a sample a scan line (15.7 kHz),
; and that costs half the 6809's time whatever is done.  So the rest of the
; sound costs as little as it can: the engine's note is exactly one or two
; beats to the ring (61 or 123 a second: the ring is 256 lines), so it lies
; in the ring as it is and goes round and round with no work at all.  Only
; while a bang or a tone sounds does mix write the ring, a pair of samples at
; a time (7.87 kHz), each the engine's there and the sound's on top:
;
;   channel A: a bang (the cannon, an explosion), from the extended memory
;   channel B: a tone (the radar's ping, the alerts, the saucer's warble...)
;     added from the extended memory; when its one-shot is done, the loop
;     under it (the saucer's warble, the missile's buzz) goes on
;
; and once they stop, the engine alone is written once round, and mix rests
; again.  The engine's two notes (ENGW0, idle, and ENGW1, moving) are a
; pair a byte, each its level x 4 + 2 (bit 1 keeps the RS-232 line idle for
; the Nano's printer; the sounds are their level x 4).
;
; A sound's place, length (pairs), channel, loop and priority are in SNDTAB
; (build.py, from sounds.py).
; ===========================================================================
MIXMIN  equ     24              ; pairs free before mix bothers
ST_A    equ     0               ; SNDTAB: the address (3)
ST_N    equ     3               ;   pairs (2)
ST_CH   equ     5
ST_PRI  equ     6
ST_SIZE equ     8

; sndinit: the engine idling in the ring, and nothing else
sndinit ldx     #RING
        ldu     #ENGW0
si1     lda     ,u+
        sta     ,x+
        sta     ,x+
        cmpx    #RING+256
        bne     si1
        clr     <wpos
        clr     <cAon
        clr     <cBon
        clr     <cLon
        clr     <cLsn
        clr     <mclean
        clr     <ewave
        ldd     #ENGW0
        std     <eptrw
        lda     #1
        sta     <mixon
        rts

; wake: mix about to start again: its writing put just ahead of where the
; interrupt reads (A, B kept)
wake    pshs    a
        lda     <cAon
        ora     <cBon
        ora     <cLon
        ora     <mclean
        bne     wk9
        lda     IRQ_RP
        adda    #4
        anda    #$FE
        sta     <wpos
wk9     puls    a,pc

; snd: sound A (SN_), over what its channel plays if it matters as much
snd     pshs    a,b,x,u
        deca
        ldb     #ST_SIZE
        mul
        ldx     #SNDTAB
        abx
        ldu     #cAon
        lda     ST_CH,x
        beq     sn1
        ldu     #cBon
sn1     tst     C_ON,u
        beq     sn2
        lda     ST_PRI,x
        cmpa    C_PRI,u
        blo     sn9
sn2     jsr     wake
        lda     ST_A,x
        sta     C_A,u
        ldd     ST_A+1,x
        std     C_A+1,u
        ldd     ST_N,x
        std     C_N,u
        lda     ST_PRI,x
        sta     C_PRI,u
        lda     #1
        sta     C_ON,u
sn9     puls    a,b,x,u,pc

; sloop: the loop under channel B: sound A, or 0 for none
sloop   pshs    a,b,x
        cmpa    <cLsn
        beq     sl9
        sta     <cLsn
        tsta
        bne     sl1
        clr     <cLon
        puls    a,b,x,pc
sl1     jsr     wake
        deca
        ldb     #ST_SIZE
        mul
        ldx     #SNDTAB
        abx
        lda     ST_A,x
        sta     <cLa
        ldd     ST_A+1,x
        std     <cLa+1
        std     <cLp+1
        lda     <cLa
        sta     <cLp
        ldd     ST_N,x
        std     <cLn
        std     <cLn0
        lda     #1
        sta     <cLon
sl9     puls    a,b,x,pc

; engine: the engine's note: up when the tank moves, back when it stops
engine  clra
        tst     <psteps
        bne     eg1
        tst     <pturn
        beq     eg2
eg1     inca
eg2     cmpa    <ewave
        beq     eg9
        sta     <ewave
        ldx     #ENGW0
        tsta
        beq     eg3
        ldx     #ENGW1
eg3     stx     <eptrw
        jsr     wake            ; (the ring written over once with it)
        lda     #128
        sta     <mclean
eg9     rts

; ---------------------------------------------------------------------------
; mix: if a field sync has come, fspoll; and if anything is sounding (or the
; engine is still to be put back), the ring filled up to just short of where
; the interrupt reads
mix     lda     PIA0CB
        bpl     mx00
        jsr     fspoll
mx00    lda     <cAon
        ora     <cBon
        ora     <cLon
        ora     <mclean
        beq     mx99
        lda     IRQ_RP
        suba    <wpos
        deca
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
        stx     <mx
        lsrb                    ; the engine's pairs there
        ldy     <eptrw
        leay    b,y
        clr     <pbase
        tst     <cAon
        bne     mx4
        lda     <cBon           ; only channel B: the engine and it at once
        ora     <cLon
        beq     mx4
        inc     <pbase
        jsr     passB
        bra     mx6
mx4     jsr     passA           ; channel A on the engine (or the engine)
        tst     <cBon
        bne     mx5
        tst     <cLon
        beq     mx6
mx5     ldx     <mx
        jsr     passB
mx6     lda     <cAon           ; still sounding: the engine to put back
        ora     <cBon           ;   after, once round
        ora     <cLon
        beq     mx7
        lda     #128
        sta     <mclean
        bra     mx8
mx7     lda     <mclean
        suba    <mn
        bcc     mx7a
        clra
mx7a    sta     <mclean
mx8     lda     <mn
        asla
        adda    <wpos
        sta     <wpos
        lda     <mleft
        suba    <mn
        sta     <mleft
        bne     mx1
        lda     PIA0CB
        bpl     mx99
        jmp     fspoll

; passA: channel A on the engine over mn pairs at X (the engine's at Y), or
; the engine alone
passA   lda     <mn
        sta     <pn
pa0     tst     <cAon
        beq     paq
        ldd     <cAn            ; this time: the pairs it has, or all
        tsta
        bne     pa1
        cmpb    <pn
        bhs     pa1
        stb     <pk
        bra     pa2
pa1     lda     <pn
        sta     <pk
pa2     lda     <cAa
        sta     XM0
        ldd     <cAa+1
        std     XM1
        ldb     <pk
        ldu     #XMD
pa3     lda     ,u
        adda    ,y+
        sta     ,x+
        sta     ,x+
        decb
        bne     pa3
        ldb     <pk
        clra
        addd    <cAa+1
        std     <cAa+1
        bcc     pa4
        inc     <cAa
pa4     ldd     <cAn
        subb    <pk
        sbca    #0
        std     <cAn
        bne     pa5
        clr     <cAon
pa5     lda     <pn
        suba    <pk
        sta     <pn
        bne     pa0
        rts
paq     ldb     <pn             ; the engine alone
paq1    lda     ,y+
        sta     ,x+
        sta     ,x+
        decb
        bne     paq1
        rts

; passB: channel B (or the loop under it) added over mn pairs at X
passB   lda     <mn
        sta     <pn
pb0     tst     <cBon
        bne     pbs
        tst     <cLon
        bne     pbl
        tst     <pbase          ; nothing left: the engine for the rest
        beq     pbq9
        ldb     <pn
pbq     lda     ,y+
        sta     ,x+
        sta     ,x+
        decb
        bne     pbq
pbq9    rts
pbs     ldu     #cBon           ; the one-shot
        bsr     pbadd
        ldd     C_N,u
        bne     pbn8
        clr     <cBon
        lda     <cLon           ; the loop again, from its start
        beq     pbn8
        lda     <cLa
        sta     <cLp
        ldd     <cLa+1
        std     <cLp+1
        ldd     <cLn0
        std     <cLn
        bra     pbn8
pbl     bsr     pbadd2          ; the loop
        ldd     <cLn
        bne     pbn8
        lda     <cLa
        sta     <cLp
        ldd     <cLa+1
        std     <cLp+1
        ldd     <cLn0
        std     <cLn
pbn8    lda     <pn
        suba    <pk
        sta     <pn
        bne     pb0
        rts
; pbadd: channel U's samples added, up to pn pairs: pk of them
pbadd   ldd     C_N,u
        tsta
        bne     pba1
        cmpb    <pn
        bhs     pba1
        stb     <pk
        bra     pba2
pba1    lda     <pn
        sta     <pk
pba2    lda     C_A,u
        sta     XM0
        ldd     C_A+1,u
        std     XM1
        ldb     <pk
        pshs    u
        ldu     #XMD
        tst     <pbase
        bne     pba5
pba3    lda     ,x
        adda    ,u
        sta     ,x+
        sta     ,x+
        decb
        bne     pba3
        bra     pba6
pba5    lda     ,y+             ; (on the engine, from its pairs)
        adda    ,u
        sta     ,x+
        sta     ,x+
        decb
        bne     pba5
pba6    puls    u
        ldb     <pk
        clra
        addd    C_A+1,u
        std     C_A+1,u
        bcc     pba4
        inc     C_A,u
pba4    ldd     C_N,u
        subb    <pk
        sbca    #0
        std     C_N,u
        rts
; pbadd2: the loop's (its place cLp, pairs left cLn)
pbadd2  ldd     <cLn
        tsta
        bne     pbb1
        cmpb    <pn
        bhs     pbb1
        stb     <pk
        bra     pbb2
pbb1    lda     <pn
        sta     <pk
pbb2    lda     <cLp
        sta     XM0
        ldd     <cLp+1
        std     XM1
        ldb     <pk
        ldu     #XMD
        tst     <pbase
        bne     pbb5
pbb3    lda     ,x
        adda    ,u
        sta     ,x+
        sta     ,x+
        decb
        bne     pbb3
        bra     pbb6
pbb5    lda     ,y+
        adda    ,u
        sta     ,x+
        sta     ,x+
        decb
        bne     pbb5
pbb6
        ldb     <pk
        clra
        addd    <cLp+1
        std     <cLp+1
        bcc     pbb4
        inc     <cLp
pbb4    ldd     <cLn
        subb    <pk
        sbca    #0
        std     <cLn
        rts
