; ===========================================================================
; sw.asm -- SWARM, a convoy of aliens and one ship, for the CoCo2 Nano
;
; RUN"SWARM" LOADMs this at $2A00 and starts it.  It reads its sounds, its
; compiled sprites and its turned aliens off the disk into the extended
; memory (Disk BASIC's DSKCON does the reading), and the hall of fame from
; its own file, and from then on owns the machine:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1), 256 x 192 in the
;   artifact colours (RG6, colour set 1: black, blue, orange and white, 128
;   colour pixels across), drawn on three screens in turn, the sound one
;   sample a scan line off the HS interrupt.
;
; The rules step 30 times a second (every second field, or 3 in 5 at 50 Hz),
; and a picture is drawn after each step, as fast as the machine allows:
; the third screen means drawing never waits for one to go up.  The convoy
; is compiled code (the fast part: forty-six aliens at once); an alien out
; of it, turned to the way it flies, is copied in from the extended memory.
;
; At the end of a game good enough for the hall of fame the game gives the
; machine back to Disk BASIC for a moment and writes the table to the disk.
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
MODE    equ     $F8             ; RG6, colour set 1: the artifact colours

; --- memory -----------------------------------------------------------------
DPAGE   equ     $0E             ; the game's direct page, $0E00
RING    equ     $0F00           ; 256 samples, the interrupt's
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
VSAVE   equ     $1000           ; BASIC's $010C-$0118
STACK   equ     $1200
PAGEA   equ     $1200           ; the three screens
PAGEB   equ     $8000           ;   (B and C only while the ROM is out)
PAGEC   equ     $D000
TEXT    equ     $0400           ; the text screen, for the loading and saving
SPRB    equ     $9800           ; the compiled sprites (from the extended memory)
XSPR    equ     $F0000          ; where they wait in the extended memory
XBLT    equ     $E0000          ; the turned aliens and explosions, phase A
XBLTB   equ     $E8000          ;   and B
XHUM    equ     $F8000          ; the hum's pages (copied to HUMP)

; --- the screen ---------------------------------------------------------------
PTOP    equ     16              ; the playfield: lines 16-183 (the scores above,
PBOT    equ     184             ;   the lives and the flags below)
SHIPY   equ     168             ; the ship's top line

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
        ldd     #0              ;   machine leaves this memory as it was, so
st0     std     ,x++            ;   that a flag such as nowave holds junk)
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
        jsr     dkload          ; the sounds, the sprites, the tables
        jsr     hsload          ; the hall of fame, from its own file
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        sta     $FFDF           ; SAM TY: RAM everywhere
        clr     $FF40           ; the disk motor off
        jsr     hicopy          ; the sprites and the tables into place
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
        tfr     x,d
        sta     XM1
        stb     XM2
        rts

; hicopy: the compiled sprites to SPRB from the extended memory; the
; variables up in RAM cleared
hicopy  lda     #XSPR>>16
        ldx     #XSPR&$FFFF
        bsr     xset
        ldx     #SPRB
        ldy     #SPRLEN
        bsr     xcopy
        lda     #XHUM>>16
        ldx     #XHUM&$FFFF
        bsr     xset
        ldx     #HUMP
        ldy     #HUMLEN
        bsr     xcopy
        ldx     #VARLO          ; the variables up in RAM: all zero
hc1     clr     ,x+
        cmpx    #VARHI
        blo     hc1
        rts
xcopy   ldu     #XMD
xc1     lda     ,u
        sta     ,x+
        leay    -1,y
        bne     xc1
        rts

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
        ldx     #PAGEA
        jsr     clrpage
        ldx     #PAGEB
        jsr     clrpage
        ldx     #PAGEC
        jsr     clrpage
        jsr     pgreset         ; no page holds anything yet
        jsr     vsync           ; (the change of screen between pictures)
        lda     #MODE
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
        lda     #1
        sta     <fpat
        clr     <fpat5
        rts

; the HS interrupt: one sample a line, from the ring.  Copied to $010C;
; the LDA's operand low byte ($0111) is the ring's read index.
irqcode lda     >PIA0A          ; clear the HS flag
        lda     >RING
        sta     >DAC
        inc     >IRQ_RP
        rti
irqend

; clrpage: a screen to black
clrpage leau    6144,x
        ldd     #0
        ldy     #0
cp1     pshu    d,y             ; (U runs down from the page's end)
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
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y         ; 256 bytes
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
; everywhere): at each sync it reads the controls, counts a step of the rules
; every second field (at 50 Hz 3 steps in 5 fields: 2, 2, 1), and puts a page
; that is ready on the screen -- but only if it would go up in the time
; between pictures: the ring's read index says how many lines it is since
; the sync (it steps a line at a time), and a page that would go up more than
; FLATE lines after it waits for the next sync, though never twice running.
FLATE   equ     60
fspoll  lda     PIA0CB
        bpl     fp9
        lda     PIA0B           ; clears the flag
        jsr     readin          ; (the controls, every field)
        jsr     humfield        ; (the hum's throb)
        inc     <nfield+1
        bne     fp0
        inc     <nfield
fp0     dec     <fpat           ; the rules' next step?
        bne     fp1
        inc     <lpend
        lda     #2
        ldb     <flen
        cmpb    #20             ; 50 Hz: 2, 2, 1
        blo     fp0a
        inc     <fpat5
        ldb     <fpat5
        cmpb    #3
        blo     fp0a
        clr     <fpat5
        lda     #1
fp0a    sta     <fpat
fp1     lda     <fsrp
        adda    <flen
        sta     <fsrp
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

; fscal: where the field syncs fall: the ring's read index at one, and how
; far it goes on to the next (a field's lines, mod 256)
fscal   lda     PIA0B
fsc1    lda     PIA0CB
        bpl     fsc1
        lda     PIA0B
        ldb     IRQ_RP
        stb     <fsrp
fsc2    lda     PIA0CB
        bpl     fsc2
        lda     PIA0B
        ldb     IRQ_RP
        tfr     b,a
        subb    <fsrp
        stb     <flen
        sta     <fsrp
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
; the page that is neither on the screen nor waiting (one waiting already is
; let go: this one is newer)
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
        jsr     rinput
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
        include "alien.asm"
        include "title.asm"
        include "sound.asm"
        include "data.asm"

s_noxm  fcc     "SWARM NEEDS A COCO2 NANO:"
        fcb     13
        fcc     "THERE IS NO EXTENDED MEMORY AT"
        fcb     13
        fcc     "$FF50."
        fcb     0
s_load  fcc     "SWARM"
        fcb     13,13
        fcc     "LOADING..."
        fcb     0
s_file  fcc     "SWDATA  DAT"
s_hsf   fcc     "SWSCORESDAT"
progend
        include "gvars.asm"
        end     start
