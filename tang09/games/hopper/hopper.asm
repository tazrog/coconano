; ===========================================================================
; hopper.asm -- HOPPER, a frog's way home, for the CoCo Nano
;
; RUN"HOPPER" LOADMs this at $2A00 and starts it.  It reads its pictures and
; its music's notes off the disk into the extended memory (Disk BASIC's
; DSKCON does the reading), and the hall of fame from its own file; makes
; the music from its notes; and from then on owns the machine:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1), the screen 6 KB
;   (SAM V 6), drawn on three pages in turn, the sound a sample a scan line
;   off the HS interrupt.
;
; The screen is in bands, each in its own VDG mode, as the arcade's picture
; is in its own colours: the score line and the road in the artifact
; colours (black, blue, orange, white), the homes and the river in colour
; set 0 (green, yellow, blue, red), the two sidewalks in colour set 1 (buff,
; cyan, magenta, orange), and the frogs left and the time green on black.
; The HS interrupt counts the lines from each field sync and changes the
; mode where a band begins (see split).
;
; The rules step every field (60 a second), and a picture is drawn after
; each step as fast as the machine allows: the third page means drawing
; never waits for one to go up.
; ===========================================================================
        pragma  autobranchlength
        setdp   $0E

; --- the machine ------------------------------------------------------------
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

CRA_X   equ     $35             ; SEL1 low, HS interrupt on, falling edge: a stick's X
CRA_Y   equ     $3D             ; SEL1 high: its Y
CRB_R   equ     $34             ; SEL2 low: the right stick; FS flag only
CRB_L   equ     $3C             ; SEL2 high: the left

; the bands' modes ($FF22)
M_ART   equ     $F8             ; RG6, white set: the artifact colours
M_S0    equ     $E0             ; CG6, colour set 0
M_S1    equ     $E8             ; CG6, colour set 1
M_MONO  equ     $F0             ; RG6, green set

; --- memory -----------------------------------------------------------------
DPAGE   equ     $0E             ; the game's direct page, $0E00
RING    equ     $0F00           ; 256 samples, the interrupt's
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
VSAVE   equ     $1000           ; BASIC's $010C-$0118
STACK   equ     $1200
PAGEA   equ     $1200           ; the three pages
PAGEB   equ     $8000           ;   (B and C only while the ROM is out)
PAGEC   equ     $D000
TEXT    equ     $0400           ; the text screen, for the loading and saving
OBJB    equ     $9800           ; the lane things' pictures (from the extended memory)
XRAMI   equ     $F0000          ;   where they wait there

; --- the screen -------------------------------------------------------------
ROWH    equ     12              ; a row's lines
RB      equ     ROWH*32         ; a row's bytes (384)
HOMEROW equ     2
MEDROW  equ     8
STARTROW equ    14
HUDROW  equ     15

        include "config.asm"
        include "defs.asm"
        org     $0E00
        include "vars.asm"
dpend   equ     *

; ===========================================================================
        org     $2A00
start   orcc    #$50
        sta     $FFD9           ; SAM R1: 1.79 MHz
        lds     #STACK
        ldx     #$0E00          ; the direct page's variables: all zero (the
        ldd     #0              ;   machine leaves memory as it was)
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
        ldx     #s_load
        jsr     tscreen
        andcc   #$AF            ; BASIC's interrupts on: DSKCON's motor timer
        ldx     #s_file
        jsr     dkload          ; the pictures, the music's notes
        jsr     hsload          ; the hall of fame, from its own file
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        sta     $FFDF           ; SAM TY: RAM everywhere
        clr     $FF40           ; the disk motor off
        ldx     #VARLO          ; the variables up in RAM: all zero
st3     clr     ,x+
        cmpx    #VARHI
        blo     st3
        jsr     musprep         ; the music, made from its notes
        jsr     hicopy          ; the lane things' pictures into place
        jsr     ginit           ; things kept from game to game
        jsr     setup           ; the pages, the sound, the interrupt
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
        tfr     x,d
        sta     XM1
        stb     XM2
        rts

; xget: Y bytes from the extended memory at A:X to U
xget    bsr     xset
        ldx     #XMD
xg1     lda     ,x
        sta     ,u+
        leay    -1,y
        bne     xg1
        rts

; hicopy: the lane things' pictures and the still rows to OBJB
hicopy  lda     #XRAMI>>16
        ldx     #XRAMI&$FFFF
        ldu     #OBJB
        ldy     #OBJEND-OBJB
        bra     xget

; ---------------------------------------------------------------------------
; the machine as the game has it: the PIAs, the interrupt, the screens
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
        jsr     sndinit
        ldx     #irqcode
        ldu     #$010C
        ldb     #irqend-irqcode
su2     lda     ,x+
        sta     ,u+
        decb
        bne     su2
        ldx     #SPLTAB         ; the bands: the playfield's
        stx     <sptab
        ldx     #SPLEND         ; (the interrupt starts by looking for the sync)
        stx     <splp
        lda     #1
        sta     <lcnt
        ldx     #PAGEA
        jsr     clrpage
        ldx     #PAGEB
        jsr     clrpage
        ldx     #PAGEC
        jsr     clrpage
        jsr     pgreset         ; no page holds anything yet
        jsr     vsync           ; (the change of screen between pictures)
        lda     #M_ART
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
        clr     <lpend
        rts

; the HS interrupt: one sample a line, from the ring.  Copied to $010C;
; the LDA's operand low byte ($0111) is the ring's read index.  It also
; counts the lines to the next band's edge (lcnt), and there split changes
; the VDG's mode.
irqcode lda     >PIA0A          ; clear the HS flag
        lda     >RING
        sta     >DAC
        inc     >IRQ_RP
        dec     >lcnt
        beq     irq1
        rti
irq1    jmp     split
irqend

; split: a band's edge: its mode, and the lines to the next edge, from the
; table (splp).  The last entry (a mode of 0) is the field's end: from
; there it looks for the field sync every line, and at it starts the table
; again -- so each field's bands are counted from its own sync, whatever
; happened the field before.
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
        inc     >fscnt          ; a field, for the main loop
        lda     >IRQ_RP
        sta     >fsrp
        ldx     >sptab          ; the bands' modes: the playfield's, or all one
        lda     ,x+             ;   (the top band's mode, then the lines to
        sta     >VDG            ;   the first edge)
        lda     ,x+
        sta     >lcnt
        stx     >splp
        rti

; clrpage: a page to black
clrpage leau    6144,x
        ldd     #0
        ldy     #0
cp1     pshu    d,y             ; (U runs down from the page's end: 64 bytes
        pshu    d,y             ;   a time round)
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshs    u
        cmpx    ,s++
        bne     cp1
        rts

; vsync: wait for the field sync (on its falling edge), giving up after
; about half a second: so that a change of screen happens between pictures
vsync   pshs    a,x
        lda     PIA0CB
        pshs    a
        anda    #$FD
        sta     PIA0CB
        lda     PIA0B
        ldx     #0
vsy1    lda     PIA0CB
        bmi     vsy2
        leax    -1,x
        bne     vsy1
vsy2    lda     PIA0B
        puls    a
        sta     PIA0CB
        puls    a,x,pc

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
; everywhere): at each sync it reads the controls, counts a step of the
; rules, and puts a page that is ready on the screen -- but only if it
; would go up in the time between pictures: the ring's read index says how
; many lines it is since the sync, and a page that would go up more than
; FLATE lines after it waits for the next sync, though never twice running.
FLATE   equ     60
fspoll  lda     <fscnt          ; fields since the last look (the interrupt
        suba    <fsseen         ;   counts them at the sync)
        beq     fp9
        pshs    a
        adda    <lpend          ; a step of the rules for each
        sta     <lpend
        puls    a
        adda    <nfield+1
        sta     <nfield+1
        bcc     fp0
        inc     <nfield
fp0     lda     <fscnt
        sta     <fsseen
        jsr     readin          ; (the controls, every field)
        tst     <rdy
        beq     fp9
        lda     IRQ_RP          ; lines since the sync
        suba    <fsrp
        cmpa    #FLATE
        blo     fp2
        lda     <fskip
        bne     fp2
        inc     <fskip
        rts
fp2     clr     <fskip
        clr     <rdy
        jmp     show
fp9     rts

; fscal: the main loop's field count started where the interrupt's is
fscal   lda     <fscnt
        sta     <fsseen
        clr     <fskip
        rts

; show: the page waiting, shown
show    lda     <ppend
        sta     <pshow
        ldx     #PGF
        lda     a,x
        jmp     setf

; drawon: page A (0-2) the one to draw on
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

; ready: the page just drawn waits for the next sync; the next is drawn on
; the page that is neither on the screen nor waiting
ready   lda     <pdraw
        sta     <ppend
        lda     #1
        sta     <rdy
        lda     #3
        suba    <pshow
        suba    <ppend
        bra     drawon
PGADR   fdb     PAGEA,PAGEB,PAGEC
PGF     fcb     PAGEA/512,PAGEB/512,PAGEC/512

; ---------------------------------------------------------------------------
; the main loop: a step of the rules whenever one is due, and a picture
; whenever the rules have stepped and the last picture has gone up
game    jsr     totitle         ; the attract screens to start with
        andcc   #$EF            ; interrupts on
        jsr     fscal
mainlp  jsr     mix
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
ml2     tst     <fresh
        beq     mainlp
        clr     <fresh
        jsr     picture
        inc     <nrend+1
        bne     ml4
        inc     <nrend
ml4     jsr     fspoll          ; a sync that came while it was drawn: counted
        jsr     ready           ;   now, so the page waits for the next one
        bra     mainlp

        include "load.asm"
        include "input.asm"
        include "draw.asm"
        include "game.asm"
        include "critters.asm"
        include "title.asm"
        include "sound.asm"
        include "rowcopy.asm"
        include "data.asm"

s_noxm  fcc     "HOPPER NEEDS A COCO NANO:"
        fcb     13
        fcc     "THERE IS NO EXTENDED MEMORY AT"
        fcb     13
        fcc     "$FF50."
        fcb     0
s_load  fcc     "HOPPER"
        fcb     13,13
        fcc     "LOADING..."
        fcb     0
s_file  fcc     "HOPDATA DAT"
s_hsf   fcc     "HOPSCOREDAT"
progend
        include "gvars.asm"
        end     start
