; ===========================================================================
; sound.asm -- the music, the sound effects, and the bands' marks
;
; (NANO BROS.'s engine.)  The HS interrupt plays the ring at RING, a sample
; a scan line (15.7 kHz).  mix keeps the ring filled, a pair of samples at a
; time:
;
;   the music: samples in the extended memory at 7.86 kHz (each played
;     twice), made from the notes on the disk as the game loads (musprep).
;     A track is patterns in an order, looping or not.
;   a sound effect on top: a square (50% or 25%) or noise voice, how long
;     it is on and off and its height stepped every frame from music.py's
;     table (sfxtick).
;
; Every sample is its level x 4 + 2 (bit 1 keeps the Nano's printer line
; idle).
; ===========================================================================
MIXMIN  equ     64              ; pairs free before mix bothers
SILB    equ     2               ; a sample of silence

; --- playing -------------------------------------------------------------------
; music: track A (MU_), or 0 for none
music   pshs    a,x
        clr     <mplay
        sta     <mtrack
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
        clr     <mtrack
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

; sfxtick: the effect's next step (a field)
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
        std     <fon_
        ldd     2,x
        std     <foff
        lda     5,x
        sta     <fkind
        leax    6,x
        stx     <fxp
        ldd     <fon_            ; the run it is in, no longer than this
        tst     <fst            ;   step's
        bne     sft2
        ldd     <foff
sft2    cmpd    <frun
        bhs     sft9
        std     <frun
sft9    rts

; sndinit: the ring silent, nothing playing
sndinit ldx     #RING
        lda     #SILB
sni1    sta     ,x+
        cmpx    #RING+256
        bne     sni1
        clr     <wpos
        clr     <mplay
        clr     <fxon
        clr     <famp
        rts

; mix: the ring filled up to just short of where the interrupt reads.  And
; first, if a field sync has come, fspoll: mix is called so often that
; this is what puts a drawn page on the screen at the sync, not later.
mix     lda     <fscnt
        cmpa    <fsseen
        beq     mx00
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
        lda     #SILB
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
mx9     jmp     fspoll          ; a sync while it filled: seen now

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
        sta     <mxt
        subb    <frun
        stb     <mxt+1          ;   (the pairs after it)
sqon1   lda     ,x
        adda    <famp
        sta     ,x+
        sta     ,x+
        dec     <mxt
        bne     sqon1
        clr     <fst            ;   then off, for foff
        ldd     <foff
        bsr     sqrun
        ldb     <mxt+1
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
        stb     <mxt+1          ; yes: skip to it,
        lda     <mxt+1
        suba    <frun
        sta     <mxt+1
        ldb     <frun
        abx
        abx
        lda     #1              ;   then on, for fon
        sta     <fst
        ldd     <fon_
        bsr     sqrun
        ldb     <mxt+1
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
fxnz    stb     <mxt            ; noise: the table's next bytes, the height
        ldb     <fnz            ;   where they are $FF
        clra
        addd    #NOISE
        tfr     d,y
        lda     <fnz
        adda    <mxt
        sta     <fnz
        lda     <mxt
nz1     ldb     ,y+
        andb    <famp
        addb    ,x
        stb     ,x+
        stb     ,x+
        deca
        bne     nz1
        rts

; ---------------------------------------------------------------------------
; musprep: every tune made from its notes into the extended memory, at
; XMUS on -- music.py's synth(), the same arithmetic step for step.  The
; notes are read a pattern at a time.  A block goes on the loading screen's
; bar for each pattern made.
MBUF    equ     PAGEB           ; a pattern's notes, as read (up to MBUFN)
MBUFN   equ     $1600
MHDR    equ     PAGEB+$1600     ; the header: counts, tracks, patterns' places
SYN     equ     $9700           ; the voices' state (page B, not shown yet)
V_PTR   equ     0               ; its next note
V_LEFT  equ     2               ; notes left
V_T0    equ     3               ; the next note's start (24 bits)
V_CYC   equ     6               ; this square's rise
V_END   equ     9               ; the note's end of sounding
V_P     equ     12              ; its period
V_H     equ     14              ;   and high time
V_T     equ     16              ; the next edge's time (24 bits)
V_A     equ     19              ;   its first sample at the new level ($FFFF:
V_K     equ     21              ;   no more) and its place, 16ths
V_DIR   equ     22              ; 0: that edge rises; 1: it falls
V_NR    equ     23              ; rises left in this note
V_CTP   equ     25              ; the table for the next edge (rise or fall)
V_CTR   equ     27              ; the rise table (the fall's is 33 on)
VSIZE   equ     32
V0      equ     SYN
V1      equ     SYN+VSIZE
V2      equ     SYN+2*VSIZE
S_LEV   equ     SYN+3*VSIZE     ; the level now (levels, signed)
S_PV0   equ     S_LEV+1         ; samples w, w+1, still to write
S_PV1   equ     S_LEV+2
S_W1    equ     S_LEV+3         ; w + 1
S_D     equ     S_LEV+5
S_N     equ     S_LEV+7         ; the pattern's samples
S_SAVE  equ     S_LEV+9         ; the byte before the pattern, kept
BARX    equ     TEXT+32*10+4    ; the bar, under LOADING
BARC    equ     $9F             ; a cell: a green block

musprep lda     #XNOTES>>16     ; the header
        ldx     #XNOTES&$FFFF
        ldu     #MHDR
        ldy     #256
        jsr     xget
        ldx     #MHDR+2         ; the tracks
        ldu     #TRACKS
        ldb     MHDR+1
        lslb
        lslb
        lslb
mq0     lda     ,x+
        sta     ,u+
        decb
        bne     mq0
        stx     <msrc           ; (each pattern's place and length, from here)
        lda     #XMUS>>16
        sta     <mdst
        ldd     #XMUS&$FFFF
        std     <mdst+1
        ldd     #BARX
        std     <mbar
        clr     <mpi
mq1     lda     <mpi            ; a pattern
        cmpa    MHDR
        lbhs    mq9
        ldx     <msrc           ; its notes, read in
        ldd     ,x
        addd    #XNOTES&$FFFF
        pshs    d
        ldy     2,x
        leax    4,x
        stx     <msrc
        puls    x
        lda     #XNOTES>>16
        ldu     #MBUF
        jsr     xget
        lda     <mpi            ; its place, in PATT
        ldb     #5
        mul
        ldx     #PATT
        abx
        lda     <mdst
        sta     ,x
        ldd     <mdst+1
        std     1,x
        ldy     #MBUF           ; its samples
        ldd     ,y++
        std     3,x
        std     S_N
        addd    <mdst+1         ; (the next pattern goes after them)
        std     <mtmp+1
        lda     <mdst
        adca    #0
        sta     <mtmp
        if      QUICK           ; (a test build: each pattern a moment of quiet)
        ldd     #256
        std     3,x
        std     S_N
        addd    <mdst+1
        std     <mtmp+1
        lda     <mdst
        adca    #0
        sta     <mtmp
        jsr     mbefore
        ldx     #257
        lda     #SILB
mqq     sta     XMD
        leax    -1,x
        bne     mqq
        lbra    mq8q
        endc
        ldx     #SYN            ; its three voices
        ldu     #CTAB
        lda     #3
        sta     <mn
mq2     clra
        ldb     ,y+             ; the note count
        stb     V_LEFT,x
        sty     V_PTR,x
        pshs    d
        lda     #12             ; past its notes
        mul
        leay    d,y
        puls    d
        clr     V_T0,x
        clr     V_T0+1,x
        clr     V_T0+2,x
        stu     V_CTR,x         ; its rise and fall tables
        leau    66,u
        pshs    x,y,u
        jsr     vnote
        puls    x,y,u
        leax    VSIZE,x
        dec     <mn
        bne     mq2
        bsr     mbefore         ; the byte before the pattern kept (sample -1
        lda     XMD             ;   is written there), and put back after
        sta     S_SAVE
        bsr     mbefore
        jsr     synth
        bsr     mbefore
        lda     S_SAVE
        sta     XMD
mq8q    lda     <mtmp           ; the next pattern, after this one
        sta     <mdst
        ldd     <mtmp+1
        std     <mdst+1
        ldx     <mbar           ; a block on the bar
        lda     #BARC
        sta     ,x+
        stx     <mbar
        inc     <mpi
        lbra    mq1
mq9     rts

; mbefore: the port at the byte before the pattern (mdst - 1)
mbefore lda     <mdst
        ldx     <mdst+1
        leax    -1,x
        cmpx    #$FFFF
        bne     mbf1
        deca
mbf1    sta     XM0
        stx     XM1
        rts

; vnote: voice X on to its next note that sounds (or none: V_A $FFFF).
; Keeps X.
vnote   tst     V_LEFT,x
        bne     vn1
        ldd     #$FFFF
        std     V_A,x
        rts
vn1     dec     V_LEFT,x
        ldy     V_PTR,x
        leau    12,y
        stu     V_PTR,x
        lda     V_T0,x          ; it starts where the last ended
        sta     V_CYC,x
        ldd     V_T0+1,x
        std     V_CYC+1,x
        addd    5,y             ; and the next starts after it
        std     V_T0+1,x
        lda     V_T0,x
        adca    4,y
        sta     V_T0,x
        ldd     ,y              ; a rest: on to the next
        beq     vnote
        std     V_P,x
        ldd     2,y
        std     V_H,x
        ldd     10,y            ; its rises (none: nothing sounds)
        beq     vnote
        std     V_NR,x
        ldd     V_CYC+1,x       ; it sounds until here
        addd    8,y
        std     V_END+1,x
        lda     V_CYC,x
        adca    7,y
        sta     V_END,x
        lda     V_CYC,x         ; its first edge: a rise, at its start
        sta     V_T,x
        ldd     V_CYC+1,x
        std     V_T+1,x
        clr     V_DIR,x
        ldd     V_CTR,x
        std     V_CTP,x
; vak: V_A and V_K from V_T: the first sample at or after it, and how far
; before that it falls, in 16ths.  Keeps X.
vak     ldd     V_T,x
        tst     V_T+2,x
        beq     vak1
        addd    #1
vak1    std     V_A,x
        ldb     V_T+2,x
        ldu     #KTAB+128
        lda     b,u
        sta     V_K,x
        rts

; synth: the pattern's samples, from the voices at SYN, to the port (set one
; before the pattern: sample -1 goes there).  The direct page is SYN's page
; while it runs, for speed; X is the voice whose edge is next.
        setdp   SYN/256
synth   lda     #SYN/256
        tfr     a,dp
        clr     <S_LEV
        clr     <S_PV0
        clr     <S_PV1
        ldd     #0
        std     <S_W1
sy1     ldx     #V0             ; the earliest next edge of the three
        ldd     <V1+V_A
        cmpd    <V0+V_A
        bhs     sy1a
        ldx     #V1
sy1a    ldd     <V2+V_A
        cmpd    V_A,x
        bhs     sy1b
        ldx     #V2
sy1b    ldd     V_A,x           ; none left: the rest of the pattern
        cmpd    #$FFFF
        lbeq    sy9
        subd    <S_W1           ; d: how far the window moves
        beq     sy6
        cmpd    #1
        bne     sy4
        ldb     <S_PV0          ; one on: sample w written
        ldy     #CLAMP4+64
        lda     b,y
        sta     XMD
        lda     <S_PV1
        sta     <S_PV0
        lda     <S_LEV
        sta     <S_PV1
        bra     sy6
sy4     std     <S_D            ; further: w, w+1, then the level held
        ldy     #CLAMP4+64
        ldb     <S_PV0
        lda     b,y
        sta     XMD
        ldb     <S_PV1
        lda     b,y
        sta     XMD
        ldb     <S_LEV
        lda     b,y
        ldy     <S_D
        leay    -2,y
        beq     sy5
sy4b    cmpy    #4
        blo     sy4c
        sta     XMD
        sta     XMD
        sta     XMD
        sta     XMD
        leay    -4,y
        bne     sy4b
        bra     sy5
sy4c    sta     XMD
        leay    -1,y
        bne     sy4c
sy5     lda     <S_LEV
        sta     <S_PV0
        sta     <S_PV1
sy6     ldd     V_A,x           ; the window: samples a-1 and a
        std     <S_W1
        ldy     V_CTP,x         ; the step, and the two samples' parts
        lda     ,y+
        adda    <S_LEV
        sta     <S_LEV
        ldb     V_K,x
        lda     b,y
        adda    <S_PV0
        sta     <S_PV0
        addb    #16
        lda     b,y
        adda    <S_PV1
        sta     <S_PV1
        ; and the voice past this edge
        tst     V_DIR,x
        bne     sy8
        inc     V_DIR,x         ; a rise: its fall, the high time on
        ldd     V_CTP,x
        addd    #33
        std     V_CTP,x
        ldd     V_CYC+1,x
        addd    V_H,x
        std     V_T+1,x
        lda     V_CYC,x
        adca    #0
        sta     V_T,x
        ldd     V_NR,x          ; (the note's last rise: or at its end)
        cmpd    #1
        bne     sy7b
        lda     V_T,x
        cmpa    V_END,x
        blo     sy7b
        bhi     sy7a
        ldd     V_T+1,x
        cmpd    V_END+1,x
        blo     sy7b
sy7a    lda     V_END,x
        sta     V_T,x
        ldd     V_END+1,x
        std     V_T+1,x
sy7b    jsr     vak
        lbra    sy1
sy8     ldd     V_NR,x          ; a fall: the next rise, or the next note
        subd    #1
        std     V_NR,x
        beq     sy8b
        clr     V_DIR,x
        ldd     V_CTR,x
        std     V_CTP,x
        ldd     V_CYC+1,x
        addd    V_P,x
        std     V_CYC+1,x
        std     V_T+1,x
        lda     V_CYC,x
        adca    #0
        sta     V_CYC,x
        sta     V_T,x
        jsr     vak
        lbra    sy1
sy8b    jsr     vnote
        lbra    sy1
sy9     ldy     #CLAMP4+64      ; the end: w, w+1 if it is in the pattern,
        ldb     <S_PV0          ;   and the level to the end
        lda     b,y
        sta     XMD
        ldd     <S_W1
        cmpd    <S_N
        bhs     sy10
        ldb     <S_PV1
        lda     b,y
        sta     XMD
        ldd     <S_N            ; samples w+2 .. n-1
        subd    <S_W1
        subd    #1
        bls     sy10
        tfr     d,x
        ldb     <S_LEV
        lda     b,y
sy9b    sta     XMD
        leax    -1,x
        bne     sy9b
sy10    lda     #DPAGE
        tfr     a,dp
        rts
        setdp   DPAGE
