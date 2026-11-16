; ===========================================================================
; sc.asm -- THE SUNCROWN, an adventure across a land and under it, for the
; CoCo2 Nano
;
; RUN"SUNCROWN" LOADMs this at $2A00 and starts it.  It reads its data file
; off the disk into the extended memory (Disk BASIC's DSKCON does the
; reading) and the saved game if there is one, makes its music from the
; notes and its sprites' four positions, and from then on owns the machine:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1); 128 x 192 in four
;   colours, the playfield CG6 colour set 0 (green, yellow, blue, red) and
;   the status lines above it RG6 seen as artifact colours (black, blue,
;   orange, white) -- the HS interrupt changes the mode at their edge; two
;   pages, one drawn while the other is shown; the sound one sample a
;   scan line off the same interrupt.
;
; A screen's tiles are drawn once, into a background buffer; a picture
; puts the background back under the sprites drawn last time on that page,
; then draws them again where they are now.  Going from one screen to the
; next, the old and the new slide across as the original's do.
; ===========================================================================
        pragma  autobranchlength
        setdp   $0E

PIA0A   equ     $FF00
PIA0CA  equ     $FF01
PIA0B   equ     $FF02
PIA0CB  equ     $FF03
DAC     equ     $FF20
PIA1CA  equ     $FF21
VDG     equ     $FF22
PIA1CB  equ     $FF23
XM0     equ     $FF50           ; extended memory: address 19-16
XM1     equ     $FF51           ;                  15-8
XM2     equ     $FF52           ;                  7-0 (writing it fetches)
XMD     equ     $FF53           ; the byte there, stepping on

CRA_X   equ     $35             ; SEL1 low, HS interrupt on, falling edge
CRB_R   equ     $34             ; SEL2 low; the FS flag only
M_HUD   equ     $F8             ; the status lines: RG6, colour set 1 (artifact)
M_PLAY  equ     $E0             ; the playfield: CG6, colour set 0

; --- memory -----------------------------------------------------------------
DPAGE   equ     $0E             ; the game's direct page, $0E00
RING    equ     $0F00           ; 256 samples, the interrupt's
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
VSAVE   equ     $1000           ; BASIC's $010C-$0118 (low RAM: written with the ROM in)
STACK   equ     $1200
PAGEA   equ     $1200           ; the two screens
PAGEB   equ     $8000           ;   (B only while the ROM is out)
TEXT    equ     $0400           ; the text screen: loading, saving
BG1     equ     $9800-PTOP*32   ; the backgrounds: the playfield's lines only,
BG2     equ     $AB40-PTOP*32   ;   at the same offsets as on a page
TILES   equ     $BE80           ; this tile set: 64 x 28 bytes
TPROP   equ     $C580           ;   each tile's flags
ROOMT   equ     $C5C0           ; this screen's tiles (176)
UBUF    equ     $C680           ; a sprite's rows while it is made (56)
XMUS    equ     $00000          ; the music, made at start-up
XSPR    equ     $C0000          ; the sprites' four positions, made at start-up
XWORLD  equ     $D0000          ; the world (from the data file)
XNOTES  equ     $E0000          ; the music's notes (likewise)
XSROWS  equ     $E2000          ; the sprites' rows (likewise)
XTILES  equ     $E8000          ; the tile sets (likewise)

        include "defs.asm"
        org     $0E00
        include "vars.asm"
dpend   equ     *

; ===========================================================================
        org     $2A00
start   orcc    #$50
        sta     $FFD9           ; SAM R1: 1.79 MHz
        lds     #STACK
        ldx     #$0E00          ; the direct page's variables: all zero
        ldd     #0
st0     std     ,x++
        cmpx    #$0F00
        blo     st0
        tfr     a,dp            ; BASIC's direct page, for DSKCON
        jsr     xmemok
        bcc     st1
        ldx     #s_noxm
        jmp     dkfail
st1     ldx     #$010C          ; keep BASIC's interrupt jump and what follows
        ldu     #VSAVE
        ldb     #13
st2     lda     ,x+
        sta     ,u+
        decb
        bne     st2
        lda     PIA0CA          ; and its PIA settings (for saving)
        sta     ,u+
        lda     PIA0CB
        sta     ,u+
        ldx     #s_load
        jsr     tscreen
        andcc   #$AF            ; BASIC's interrupts on: DSKCON's motor timer
        ldx     #s_file
        jsr     dkload          ; the world, the notes, the sprites, the tiles
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        ldx     #VARLO          ; the variables up in RAM: all zero
st3     clr     ,x+             ;   (before the saved game comes in)
        cmpx    #VARHI
        blo     st3
        clra
        tfr     a,dp
        andcc   #$AF
        jsr     svload          ; the saved game, if there is one
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        sta     $FFDF           ; SAM TY: RAM everywhere
        clr     $FF40           ; the disk motor off
        ldx     #TEXT+32*9+4    ; the loading screen's dots, under its words
        stx     <ldot
        jsr     sprprep         ; the sprites' four positions
        jsr     musprep         ; the music, from its notes
        jsr     ginit           ; things kept from game to game
        jsr     setup           ; the screens, the sound, the interrupt
        jmp     game

; xmemok: carry clear if the extended memory is there (its address steps)
xmemok  lda     #$20
        sta     XM1
        sta     XM2
        lda     XMD
        lda     XM2
        cmpa    #$21
        bne     xo9
        lda     XMD
        lda     XM2
        cmpa    #$22
        bne     xo9
        andcc   #$FE
        rts
xo9     orcc    #1
        rts

; xset: the extended memory's address to A:X (bits 19-16, 15-0)
xset    sta     XM0
        stx     XM1
        rts
; xget: Y bytes from the extended memory at A:X to U
xget    bsr     xset
        ldx     #XMD
        tfr     y,d             ; eight a time round, then the rest
        andb    #7
        stb     <xgr
        tfr     y,d
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        tfr     d,y
        leay    ,y              ; (TFR sets no flags; LEAY sets Z)
        beq     xg2
xg1     lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        leay    -1,y
        bne     xg1
xg2     ldb     <xgr
        beq     xg9
xg3     lda     ,x
        sta     ,u+
        decb
        bne     xg3
xg9     rts

; ---------------------------------------------------------------------------
; setup: the machine as the game has it: the PIAs, the interrupt, the pages
setup   orcc    #$50
        lda     #CRA_X
        sta     PIA0CA
        lda     #CRB_R
        sta     PIA0CB
        lda     #$34
        sta     PIA1CA
        lda     #$3C
        sta     PIA1CB          ; sound on, no FIRQ from CART
        lda     #$FF
        sta     PIA0B
        ldx     #irqcode
        ldu     #$010C
        ldb     #irqend-irqcode
su2     lda     ,x+
        sta     ,u+
        decb
        bne     su2
        jsr     sndinit
        ldx     #SPLTAB
        stx     <sptab
        ldx     #SPLEND         ; (the interrupt starts by looking for the sync)
        stx     <splp
        lda     #1
        sta     <lcnt
        ldx     #PAGEA
        jsr     clrpage
        ldx     #PAGEB
        jsr     clrpage
        jsr     pgreset
        jsr     vsync
        lda     #M_HUD
        sta     VDG
        sta     $FFC0           ; SAM V = 110: 6 KB a screen
        sta     $FFC3
        sta     $FFC5
        lda     #PAGEA/512
        jsr     setf
        clr     <pshow          ; A on the screen, B drawn first
        lda     #1
        jsr     drawon
        clr     <rdy
        rts

; the HS interrupt: a sample a line from the ring (its LDA's operand low
; byte, $0111, is the ring's read index), and the lines counted down to
; the next band's edge, where split changes the mode.  Copied to $010C.
irqcode lda     >PIA0A          ; clear the HS flag
        lda     >RING
        sta     >DAC
        inc     >IRQ_RP
        dec     >lcnt
        beq     irq1
        rti
irq1    jmp     split
irqend

; split: a band's edge: its mode, and the lines to the next, from the table
; (splp).  The last entry (a mode of 0) is the field's end: from there it
; looks for the field sync every line, and at it starts the table again,
; so each field's bands are counted from its own sync.
split   ldx     >splp
        lda     ,x+
        beq     spw
        sta     >VDG
        lda     ,x+
        sta     >lcnt
        stx     >splp
        rti
spw     lda     >PIA0CB         ; the sync yet?
        bmi     spf
        inc     >lcnt           ; (no: look again next line)
        rti
spf     lda     >PIA0B          ; (clears its flag)
        lda     >flipv          ; a drawn page waiting: shown now, at the
        bpl     spf2            ;   sync, so it never tears
        ldx     #$FFC6          ;   (the SAM's display offset, as setf)
        ldb     #7
spf0    lsra
        bcc     spf1
        sta     1,x
        bra     spf1a
spf1    sta     ,x
spf1a   leax    2,x
        decb
        bne     spf0
        clr     >flipv
spf2    inc     >fscnt          ; a field, for the main loop
        lda     >IRQ_RP
        sta     >fsrp
        ldx     >sptab
        lda     ,x+
        sta     >VDG
        lda     ,x+
        sta     >lcnt
        stx     >splp
        rti
; the bands: from the sync, the status lines' mode, and its lines to the
; playfield's top (70 to the picture, and 38); then the playfield's, and its
; lines to just short of the next sync; then look for it
SPLTAB  fcb     M_HUD,262-192+PTOP-1,M_PLAY,189+1-PTOP
SPLEND  fcb     0
; the text pages (title, game over): all in the playfield's mode
SPLTXT  fcb     M_PLAY,262-192+PTOP-1,M_PLAY,189+1-PTOP,0

; clrpage: a page cleared to byte 0 (green; black in the status lines)
clrpage leau    6144,x
        ldd     #0
        ldy     #0
cp1     pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshs    u
        cmpx    ,s++
        bne     cp1
        rts

; vsync: wait for the field sync (giving up after about half a second):
; counted by the interrupt, or with interrupts off its PIA flag watched
vsync   pshs    a,x
        tfr     cc,a
        bita    #$10
        bne     vsy3
        lda     <fscnt
        ldx     #0
vsy1    cmpa    <fscnt
        bne     vsy2
        leax    -1,x
        bne     vsy1
vsy2    puls    a,x,pc
vsy3    lda     PIA0B           ; (its flag cleared)
        ldx     #0
vsy4    lda     PIA0CB
        bmi     vsy2
        leax    -1,x
        bne     vsy4
        bra     vsy2

; setf: the SAM's display offset to A x 512
setf    pshs    x,b
        ldx     #$FFC6
        ldb     #7
sf1     lsra
        bcc     sf2
        sta     1,x
        bra     sf3
sf2     sta     ,x
sf3     leax    2,x
        decb
        bne     sf1
        puls    x,b,pc

; ---------------------------------------------------------------------------
; the field syncs.  fspoll is called often (from mix, which is called from
; everywhere): for each sync the interrupt has counted, a step of the
; rules, and the controls read.  A drawn page goes up at a sync, put there
; by the interrupt itself (flipv); once it is up, the next picture is
; drawn on the other.
fspoll  tst     <rdy            ; the page drawn is up: draw on the other
        beq     fq1
        tst     <flipv
        bmi     fq1
        clr     <rdy
        lda     <pdraw
        sta     <pshow
        eora    #1
        jsr     drawon
fq1     lda     <fscnt
        suba    <fsseen
        beq     fp9
        pshs    a
        adda    <lpend
        sta     <lpend
        puls    a
        adda    <nfield+1
        sta     <nfield+1
        bcc     fp0
        inc     <nfield
fp0     lda     <fscnt
        sta     <fsseen
        jsr     readin
        jmp     sfxtick         ; the sound effect's next step (a field each)
fp9     rts

; fscal: the main loop's field count started where the interrupt's is
fscal   lda     <fscnt
        sta     <fsseen
        rts

; drawon: page A (0 or 1) the one to draw on
drawon  sta     <pdraw
        ldx     #PGADR
        asla
        ldd     a,x
        std     <bpage
        lda     <pdraw
        ldb     #PS_SIZE
        mul
        addd    #PSTATE
        std     <bps
        rts
PGADR   fdb     PAGEA,PAGEB
PGF     fcb     PAGEA/512,PAGEB/512

; pgreset: no page holds anything known
pgreset ldx     #PSTATE
pr1     lda     #$FF
        sta     PS_RV,x
        sta     PS_HV,x
        clr     PS_NR,x
        leax    PS_SIZE,x
        cmpx    #PSTATE+2*PS_SIZE
        bne     pr1
        rts

; ---------------------------------------------------------------------------
; the main loop: a step of the rules for each field gone by, and a picture
; whenever the rules have stepped and the last picture has gone up
game    jsr     totitle         ; the title to start with
        andcc   #$EF            ; interrupts on
        jsr     fscal
mainlp  jsr     mix
        jsr     fspoll          ; (the fields the interrupt has counted)
        lda     <lpend
        beq     ml2
        dec     <lpend
        cmpa    #8              ; (a long way behind: catch up no further)
        blo     ml1
        clr     <lpend
ml1     jsr     rinput
        jsr     rules
        lda     #1
        sta     <fresh
        inc     <nframe+1
        bne     mainlp
        inc     <nframe
        bra     mainlp
ml2     tst     <fresh          ; a picture: the rules have stepped, and the
        beq     mainlp          ;   last one is on the screen
        tst     <rdy
        bne     mainlp
        clr     <fresh
        jsr     picture
        inc     <nrend+1
        bne     ml4
        inc     <nrend
ml4     lda     <pdraw          ; the page drawn: up at the next sync
        ldx     #PGF
        lda     a,x
        ora     #$80
        sta     <flipv
        inc     <rdy
        bra     mainlp

        include "load.asm"
        include "input.asm"
        include "sprite.asm"
        include "screen.asm"
        include "game.asm"
        include "foes.asm"
        include "title.asm"
        include "sound.asm"
        include "data.asm"

s_noxm  fcc     "THE SUNCROWN NEEDS A COCO2 NANO:"
        fcb     13
        fcc     "THERE IS NO EXTENDED MEMORY AT"
        fcb     13
        fcc     "$FF50."
        fcb     0
s_load  fcc     "THE SUNCROWN"
        fcb     13,13
        fcc     "LOADING..."
        fcb     0
s_file  fcc     "SCDATA  DAT"
s_svf   fcc     "SCSAVE  DAT"
progend
        include "gvars.asm"
        end     start
