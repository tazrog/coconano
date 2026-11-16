; ===========================================================================
; apex.asm -- APEX, a grand prix on one track, for the CoCo Nano
;
; RUN"APEX" LOADMs this at $2A00 and starts it.  It reads its pictures off
; the disk into the extended memory (Disk BASIC's DSKCON does the reading),
; and the hall of fame from its own file; and from then on owns the machine:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1), the screen 128 x 96 in
;   four colours (VDG CG3, SAM V 4: 3 KB), drawn on three pages in turn, the
;   sound a sample a scan line off the HS interrupt, from a page the game
;   picks.
;
; The screen is in two bands: the score lines, the sky and the mountains in
; colour set 1 (buff, cyan, magenta, orange), the road from the horizon down
; in colour set 0 (green, yellow, blue, red).  The HS interrupt counts the
; lines from each field sync and changes the set at the horizon.
;
; The rules step every field (60 a second), and a picture is drawn after
; each step as fast as the machine allows: the road a row at a time from
; its templates, then the cars and the signs from the far ones in, then
; the player's car.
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

M_S0    equ     $C0             ; CG3, colour set 0
M_S1    equ     $C8             ; CG3, colour set 1

; --- memory -----------------------------------------------------------------
DPAGE   equ     $0E             ; the game's direct page, $0E00
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
VSAVE   equ     $1000           ; BASIC's $010C-$0118
STACK   equ     $1200
PAGEA   equ     $1200           ; the three pages
PAGEB   equ     $1E00
PAGEC   equ     $8000           ;   (C only while the ROM is out)
PGSIZE  equ     3072
TEXT    equ     $0400           ; the text screen, for the loading and saving
HIRAM   equ     $8C00           ; the road's rows, the mountains (from the
XRAMI   equ     $F0000          ;   extended memory, where they wait)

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
        jsr     dkload          ; the pictures, the road's rows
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
        jsr     hicopy          ; the road's rows and the mountains into place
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

; hicopy: the road's rows and the mountains, from the extended memory
hicopy  lda     #XRAMI>>16
        sta     XM0
        ldd     #XRAMI&$FFFF
        std     XM1
        ldx     #HIRAM
        ldu     #XMD
hc1     lda     ,u
        sta     ,x+
        cmpx    #HIEND
        blo     hc1
        lda     #XPAN>>16       ; the mountains, up by the game
        sta     XM0
        ldd     #XPAN&$FFFF
        std     XM1
        ldx     #PANRAM
hc2     lda     ,u
        sta     ,x+
        cmpx    #PANEND
        blo     hc2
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
        ldx     #irqcode
        ldu     #$010C
        ldb     #irqend-irqcode
su2     lda     ,x+
        sta     ,u+
        decb
        bne     su2
        jsr     sndinit         ; (its page into the interrupt's LDA)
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
        ldx     #PAGEC
        jsr     clrpage
        jsr     pgreset         ; no page holds anything yet
        jsr     vsync           ; (the change of screen between pictures)
        lda     #M_S1
        sta     VDG
        sta     $FFC0           ; SAM V = 100: 3 KB a screen, rows two lines high
        sta     $FFC2
        sta     $FFC5
        lda     #PAGEA/512
        jsr     setf
        clr     <pshow          ; A on the screen, B drawn first
        lda     #1
        jsr     drawon
        clr     <rdy
        clr     <lpend
        rts

; the HS interrupt: one sample a line, from the sound's page.  Copied to
; $010C; the LDA's operand is the page ($0110) and the index in it ($0111).  It also
; counts the lines to the next band's edge (lcnt), and there split changes
; the VDG's mode.
irqcode lda     >PIA0A          ; clear the HS flag
        lda     >$0F00          ; (its page and index: sound.asm)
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
; again -- so each field's bands are counted from its own sync.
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
        ldx     >sptab
        lda     ,x+
        sta     >VDG
        lda     ,x+
        sta     >lcnt
        stx     >splp
        rti

; clrpage: a page: the sky cyan down to the mountains, the rest green
clrpage leau    PGSIZE,x
        ldd     #0
        ldy     #0
cp1     pshu    d,y
        pshu    d,y
        pshu    d,y
        pshu    d,y
        pshs    u
        cmpx    ,s++
        bne     cp1
        ldd     #$5555
        leau    PANROW*32,x
cp2     std     ,x++
        pshs    u
        cmpx    ,s++
        bne     cp2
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
        lda     <nfield+1       ; (the controls, every other field)
        lsra
        bcs     fp1
        jsr     readin
fp1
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

; show: the page waiting, shown, and its bands with it
show    lda     <ppend
        sta     <pshow
        ldb     #PS_SIZE
        mul
        addd    #PSTATE
        tfr     d,x
        ldx     PS_SPT,x
        stx     <sptab
        lda     <pshow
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

; pgreset: no page holds anything (the score lines and the mountains to
; draw again on each)
pgreset ldx     #PSTATE
pr1     lda     #$FF
        sta     PS_BGX,x
        sta     PS_BGX+1,x
        leau    PS_HUD,x
        ldb     #32
pr2     sta     ,u+
        decb
        bne     pr2
        leax    PS_SIZE,x
        cmpx    #PSTATE+3*PS_SIZE
        blo     pr1
        rts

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
        include "road.asm"
        include "objects.asm"
        include "text.asm"
        include "game.asm"
        include "title.asm"
        include "sound.asm"
        include "data.asm"

s_noxm  fcc     "APEX NEEDS A COCO NANO:"
        fcb     13
        fcc     "THERE IS NO EXTENDED MEMORY AT"
        fcb     13
        fcc     "$FF50."
        fcb     0
s_load  fcc     "APEX"
        fcb     13,13
        fcc     "LOADING..."
        fcb     0
s_file  fcc     "APEXDATADAT"
s_hsf   fcc     "APEXSCORDAT"
progend
        include "gvars.asm"
        end     start
