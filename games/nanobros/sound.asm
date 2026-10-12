; ===========================================================================
; sound.asm -- the music and the sound effects
;
; The HS interrupt plays the ring at RING, a sample a scan line (15.7 kHz).
; mix keeps the ring filled, a pair of samples at a time:
;
;   the music: samples in the extended memory at 7.86 kHz (each played
;     twice), made from the level file's packed runs when the level is
;     read off the disk (musprep).  A track is patterns in an order.
;   a sound effect on top: a square (50% or 25%) or noise voice, how long
;     it is on and off and its height stepped every frame from music.py's
;     table (sfxtick).
;
; The ring holds 256 samples, 16 ms, so mix is called often: every pass of
; the main loop, every column of the background, every sprite, every few
; characters of text.  The effect is added a run at a time, between the
; square's edges, so a pair it is off for costs nothing.
; ===========================================================================
MU_LEVEL equ    1
MU_DEATH equ    2
MU_CLEAR equ    3
XMUS    equ     $84000
LD_SPR  equ     5456
LD_MUS  equ     9552
XSPR    equ     $C0000
PATT    equ     $BC80           ; each pattern: its address (3), samples (2)
TRACKS  equ     $BCB0           ; three tracks, 8 bytes each
MUSHDR  equ     $BCD0           ; the music's header, as read
UBUF    equ     PAGEB           ; a buffer while the level is made
MIXMIN  equ     40              ; pairs free before mix bothers

; --- playing -------------------------------------------------------------------
; music: track A (MU_), or 0 for none
music   pshs    a,x
        clr     <mplay
        tsta
        beq     mu9
        deca
        ldb     #8
        mul
        addd    #TRACKS
        std     <mtrk0
        std     <mtrk
        jsr     mpat
mu9     puls    a,x,pc

; mpat: the pattern mtrk points at (or the track's end)
mpat    ldx     <mtrk
        lda     ,x
        cmpa    #$FE
        beq     mp8             ; the end: quiet
        cmpa    #$FF
        bne     mp1
        ldx     <mtrk0          ; the end: round again
        stx     <mtrk
        lda     ,x
mp1     ldb     #5
        mul
        ldx     #PATT
        abx
        lda     ,x
        sta     <maddr
        ldd     1,x
        std     <maddr+1
        ldd     3,x
        std     <mrem
        lda     #1
        sta     <mplay
        rts
mp8     clr     <mplay
        rts

; sfx: effect A (FX_), over any that is sounding
sfx     pshs    a,x
        deca
        asla
        ldx     #FXTAB
        ldx     a,x
        stx     <fxp
        lda     #1
        sta     <fxon
        sta     <fst            ; on, from its first step
        ldd     #$FFFF          ; (cut to that step's length)
        std     <frun
        bsr     sfxtick
        puls    a,x,pc

; sfxtick: the effect's next step (a frame)
sfxtick tst     <fxon
        beq     sft9
        ldx     <fxp
        lda     4,x
        cmpa    #$FF
        bne     sft1
        clr     <fxon
        clr     <famp
        rts
sft1    sta     <famp
        ldd     ,x
        std     <fon
        ldd     2,x
        std     <foff
        lda     5,x
        sta     <fkind
        leax    6,x
        stx     <fxp
        ldd     <fon            ; the run it is in, no longer than this
        tst     <fst            ;   step's
        bne     sft2
        ldd     <foff
sft2    cmpd    <frun
        bhs     sft9
        std     <frun
sft9    rts

; mix: the ring filled up to just short of where the interrupt reads.  And
; first, if a field sync has come, fspoll: mix is called so often that
; this is what puts a drawn page on the screen at the sync, not later.
mix     lda     PIA0CB
        bpl     mx00
        jsr     fspoll
mx00    lda     IRQ_RP
        suba    <wpos
        deca
        lsra
        cmpa    #MIXMIN
        bhs     mx0
        rts
mx0     cmpa    #126            ; the ring had run dry: counted
        blo     mx0a
        inc     <nunder+1
        bne     mx0a
        inc     <nunder
mx0a    sta     <mpairs
        sta     <mtot
        lda     <wpos
        sta     <wpos0
        ; pass 1: the music, or quiet
mx1     lda     <wpos           ; pairs to the ring's end
        nega
        lsra
        bne     mx2
        lda     #128
mx2     cmpa    <mpairs
        bls     mx3
        lda     <mpairs
mx3     tst     <mplay
        beq     mx6
        tst     <mrem           ; and to the pattern's end
        bne     mx4
        cmpa    <mrem+1
        bls     mx4
        lda     <mrem+1
mx4     sta     <mn
        ldx     #RING
        ldb     <wpos
        abx
        lda     <maddr
        sta     XM0
        ldd     <maddr+1
        std     XM1
        ldu     #XMD
        ldb     <mn             ; one pair, two, then four a time round
        bitb    #1
        beq     mx4a
        lda     ,u
        sta     ,x+
        sta     ,x+
mx4a    bitb    #2
        beq     mx4b
        lda     ,u
        sta     ,x
        sta     1,x
        lda     ,u
        sta     2,x
        sta     3,x
        leax    4,x
mx4b    lsrb
        lsrb
        beq     mx5z
mx5     lda     ,u
        sta     ,x
        sta     1,x
        lda     ,u
        sta     2,x
        sta     3,x
        lda     ,u
        sta     4,x
        sta     5,x
        lda     ,u
        sta     6,x
        sta     7,x
        leax    8,x
        decb
        bne     mx5
mx5z    ldb     <mn             ; the music on that far
        clra
        addd    <maddr+1
        std     <maddr+1
        bcc     mx5a
        inc     <maddr
mx5a    ldd     <mrem
        subb    <mn
        sbca    #0
        std     <mrem
        bne     mx7
        ldx     <mtrk           ; the pattern is done: the next
        leax    1,x
        stx     <mtrk
        jsr     mpat
        bra     mx7
mx6     sta     <mn             ; quiet
        ldx     #RING
        ldb     <wpos
        abx
        ldb     <mn
        clra
mx6a    sta     ,x+
        sta     ,x+
        decb
        bne     mx6a
mx7     lda     <mn
        asla
        adda    <wpos
        sta     <wpos
        lda     <mpairs
        suba    <mn
        sta     <mpairs
        bne     mx1
        ; pass 2: the effect on top, over the same pairs: a stretch to the
        ; ring's end, then the rest from its start
        tst     <fxon
        beq     mx9
        ldx     #RING
        ldb     <wpos0
        abx
        lda     <wpos0
        nega
        lsra
        bne     m80
        lda     #128
m80     cmpa    <mtot
        bls     m81
        lda     <mtot
m81     sta     <mn
        ldb     <mtot
        subb    <mn
        stb     <mrest
        ldb     <mn
        bsr     fxseg
        ldb     <mrest
        beq     mx9
        ldx     #RING
        bsr     fxseg
mx9     lda     PIA0CB          ; a sync while it filled: seen now
        bpl     mx9a
        jmp     fspoll
mx9a    rts

; fxseg: the effect over B pairs (1-128) at X, a stretch that does not wrap.
; The square a run at a time: its height added while it is on, nothing
; while it is off; frun is the pairs to its next edge (8.8, at least one).
fxseg   tst     <fkind
        bne     fxnz
        tst     <fst
        beq     sqoff
sqon    cmpb    <frun           ; the edge in this stretch?
        blo     sqon2
        lda     <frun           ; yes: on to it,
        sta     <tmp
        subb    <frun
        stb     <tmp+1          ;   (the pairs after it)
sqon1   lda     ,x
        adda    <famp
        sta     ,x+
        sta     ,x+
        dec     <tmp
        bne     sqon1
        clr     <fst            ;   then off, for foff
        ldd     <foff
        bsr     sqrun
        ldb     <tmp+1
        bne     sqoff
        rts
sqon2   lda     <frun           ; no: all of it on
        pshs    b
        suba    ,s
        sta     <frun
        puls    b
sqon3   lda     ,x
        adda    <famp
        sta     ,x+
        sta     ,x+
        decb
        bne     sqon3
        rts
sqoff   cmpb    <frun           ; the edge in this stretch?
        blo     sqoff2
        stb     <tmp+1          ; yes: skip to it,
        lda     <tmp+1
        suba    <frun
        sta     <tmp+1
        ldb     <frun
        abx
        abx
        lda     #1              ;   then on, for fon
        sta     <fst
        ldd     <fon
        bsr     sqrun
        ldb     <tmp+1
        bne     sqon
        rts
sqoff2  lda     <frun           ; no: all of it off
        pshs    b
        suba    ,s+
        sta     <frun
        abx
        abx
        rts
sqrun   addb    <frun+1         ; the next run: D, and the fraction of a
        adca    #0              ;   pair left over carried
        std     <frun
        rts
fxnz    stb     <tmp            ; noise: the table's next bytes, the height
        ldb     <fnz            ;   where they are $FF
        clra
        addd    #NOISE
        tfr     d,y
        lda     <fnz
        adda    <tmp
        sta     <fnz
        lda     <tmp
nz1     ldb     ,y+
        andb    <famp
        addb    ,x
        stb     ,x+
        stb     ,x+
        deca
        bne     nz1
        rts

; --- making it, when the level comes off the disk -------------------------------
; musprep: the patterns unpacked into the extended memory, their table and
; the tracks
musprep lda     #(XDAT+LD_MUS)>>16
        ldx     #(XDAT+LD_MUS)&$FFFF
        ldu     #MUSHDR
        ldy     #1+4*8+24
        jsr     xget
        ldx     #MUSHDR+1+4*8   ; (the tracks after an 8-pattern header)
        lda     MUSHDR
        ldb     #4
        mul
        addd    #MUSHDR+1
        tfr     d,x
        ldu     #TRACKS
        ldb     #24
mq0     lda     ,x+
        sta     ,u+
        decb
        bne     mq0
        ; the packed data starts after them
        lda     MUSHDR
        ldb     #4
        mul
        addd    #1+24+LD_MUS
        addd    #XDAT&$FFFF
        std     <msrc+1
        lda     #XDAT>>16
        sta     <msrc
        ldd     #XMUS&$FFFF
        std     <mdst+1
        lda     #XMUS>>16
        sta     <mdst
        clr     <mpi
mq1     lda     <mpi            ; a pattern
        cmpa    MUSHDR
        lbhs    mq9
        ldb     #5
        mul
        ldx     #PATT
        abx
        lda     <mdst           ; it starts here
        sta     ,x
        ldd     <mdst+1
        std     1,x
        lda     <mpi
        ldb     #4
        mul
        ldy     #MUSHDR+1
        leay    d,y
        ldd     ,y              ; its samples
        std     3,x
        addd    <mdst+1         ; and the next starts after them
        std     <mtmp+1
        lda     <mdst
        adca    #0
        sta     <mtmp
        ldd     2,y             ; its packed size
        std     <mleft
        clr     <mpend
mq2     ldd     <mleft          ; a buffer's worth
        beq     mq8
        cmpd    #6143
        bls     mq3
        ldd     #6143
mq3     std     <mn2
        lda     <msrc
        ldx     <msrc+1
        ldu     #UBUF
        ldy     <mn2
        jsr     xget
        lda     #$FF            ; the end, marked (no level is 63)
        sta     ,u
        stu     <mend0
        ldd     <msrc+1
        addd    <mn2
        std     <msrc+1
        bcc     mq3a
        inc     <msrc
mq3a    ldd     <mleft
        subd    <mn2
        std     <mleft
        lda     <mdst           ; out to where the last one stopped
        sta     XM0
        ldd     <mdst+1
        std     XM1
        ldx     #UBUF
        ldu     #XMD
        ldy     #RLEV+128       ; a short run's level, by its code
        tst     <mpend          ; a run whose count is this buffer's first?
        beq     mq4
        clr     <mpend
        lda     <mplev
        ldb     ,x+
        bra     mq6
mq4     ldb     ,x+
        cmpb    #$C0
        bhs     mq5
        lda     b,y             ; a short run: 1-3 of a level
        cmpb    #$40
        blo     mq41
        cmpb    #$80
        blo     mq42
        sta     ,u
mq42    sta     ,u
mq41    sta     ,u
        bra     mq4
mq5     cmpb    #$FF
        beq     mq7             ; the buffer's end
        andb    #$3F            ; a long one: its count follows
        lslb
        lslb
        tfr     b,a
        ldb     ,x
        cmpb    #$FF            ; (its count in the next buffer?)
        bne     mq5b
        cmpx    <mend0
        beq     mq5a
mq5b    leax    1,x
mq6     sta     ,u              ; B+1 samples of A: four a time round
        tstb
        beq     mq4
mq6b    cmpb    #4
        blo     mq6a
        sta     ,u
        sta     ,u
        sta     ,u
        sta     ,u
        subb    #4
        bne     mq6b
        bra     mq4
mq6a    sta     ,u
        decb
        bne     mq6a
        bra     mq4
mq5a    sta     <mplev          ; ... in the next buffer
        inc     <mpend
mq7     lda     XM0             ; where it got to
        sta     <mdst
        ldd     XM1
        std     <mdst+1
        bra     mq2
mq8     lda     <mtmp           ; the next pattern, after this one
        sta     <mdst
        ldd     <mtmp+1
        std     <mdst+1
        inc     <mpi
        lbra    mq1
mq9     rts

; sprprep: the sprites, each in its four positions with masks, from the
; level file's unshifted ones
sprprep lda     #(XDAT+LD_SPR)>>16
        ldx     #(XDAT+LD_SPR)&$FFFF
        ldu     #UBUF
        ldy     #4096
        jsr     xget
        lda     #XSPR>>16
        sta     XM0
        ldd     #XSPR&$FFFF
        std     XM1
        ldx     #UBUF           ; this sprite's rows
        ldy     #SPROWS
        clr     <mpi
sp1     lda     <mpi
        cmpa    #NSPR
        bhs     sp9
        clr     <sps            ; four positions
sp2     pshs    x
        lda     ,y              ; its rows
        sta     <mn
sp3     ldd     2,x             ; the mask: drawn pixels' bits
        std     <spm
        clr     <spm+2
        ldd     ,x              ; the colours
        std     <spd
        clr     <spd+2
        ldb     <sps            ; moved right 2 bits a position
        beq     sp5
        aslb
sp4     lsr     <spd
        ror     <spd+1
        ror     <spd+2
        lsr     <spm
        ror     <spm+1
        ror     <spm+2
        decb
        bne     sp4
sp5     lda     <spm            ; mask, data, three times
        coma
        sta     XMD
        lda     <spd
        sta     XMD
        lda     <spm+1
        coma
        sta     XMD
        lda     <spd+1
        sta     XMD
        lda     <spm+2
        coma
        sta     XMD
        lda     <spd+2
        sta     XMD
        leax    4,x
        dec     <mn
        bne     sp3
        puls    x
        inc     <sps
        lda     <sps
        cmpa    #4
        blo     sp2
        lda     ,y+             ; the next sprite's rows
        ldb     #4
        mul
        abx
        inc     <mpi
        bra     sp1
sp9     rts

