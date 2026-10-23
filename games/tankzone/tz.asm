; ===========================================================================
; tz.asm -- TANK ZONE, a battlefield in green vectors for the CoCo2 Nano
;
; RUN"TANKZONE" LOADMs this at $2A00 and starts it.  It reads its sounds
; and tables off the disk into the extended memory (Disk BASIC's DSKCON
; does the reading), turns every model round in the extended memory, and
; from then on owns the machine:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1), 256 x 192 green on
;   black (RG6, colour set 0) page-flipped between two screens, the sound
;   one sample a scan line off the HS interrupt.
;
; The game runs as the arcade's did, fifteen times a second: every fourth
; field the rules take one step (three fields and then four, a fifth slower,
; at 50 Hz), and the picture is drawn from where things then are.  Each
; picture is wire-frame lines: the horizon, the skyline round it (90 degrees
; of it across the screen), and the battlefield's objects in a 45 degree
; view, every edge of each drawn as the arcade drew them, through each
; other.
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

CRA_X   equ     $35             ; SEL1 low, HS interrupt on, falling edge
CRA_Y   equ     $3D             ; SEL1 high: a stick's up and down
CRB_R   equ     $34             ; SEL2 low: the right stick; FS flag only
CRB_L   equ     $3C             ; SEL2 high: the left
MODE    equ     $F0             ; RG6, colour set 0: green on black

; --- memory -----------------------------------------------------------------
DPAGE   equ     $0E             ; the game's direct page, $0E00
RING    equ     $0F00           ; 256 samples, the interrupt's
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
VSAVE   equ     $1000           ; BASIC's $010C-$0118
STACK   equ     $1200
PAGEA   equ     $1200           ; the two screens
PAGEB   equ     $8000           ;   (B and C only while the ROM is out)
PAGEC   equ     $D000
F_PGA   equ     PAGEA/512
TEXT    equ     $0400           ; the text screen, for the loading
VBUF    equ     $9800           ; the object being drawn: its points
VSZ     equ     11              ;   a point: sx sy code X Y Z
V_SX    equ     0
V_SY    equ     2
V_CODE  equ     4
V_X     equ     5
V_Y     equ     7
V_Z     equ     9
RECIP   equ     $A000           ; 65536 * 309 / Z, Z in eighths (4096 of them)
PSTATE  equ     $9A00           ; each page: its lines drawn, the HUD on it
GYT     equ     $C000           ; EYE * 309 / Z: the ground's line below the horizon
XRCP    equ     $70000          ; the reciprocals, as read off the disk
XROT    equ     $80000          ; every model turned to each of 256 angles

; --- the view -----------------------------------------------------------------
VT      equ     48              ; the play window: lines 48-191, as the
VB      equ     191             ;   arcade's bottom three quarters
HOR0    equ     96              ; the horizon, at the screen's middle
EYE     equ     190             ; the eye's height above the ground
ZNEAR   equ     320             ; the near plane
ZFAR    equ     $7AFF           ; the far plane (the arcade's)

; --- the direct page ----------------------------------------------------------
        org     $0E00
fspend  rmb     1               ; field syncs not yet counted for the rules
rdy     rmb     1               ; a drawn page waits for the next sync
fsince  rmb     1               ; field syncs since a page was last shown
fsrp    rmb     1               ; the ring's read index at the last sync
flen    rmb     1               ; lines a field, mod 256 (6 NTSC, 56 PAL)
fskip   rmb     1
fpat    rmb     1               ; fields to the rules' next step
fpat5   rmb     1               ; (50 Hz: 3 3 3 3 4, round again)
lpend   rmb     1               ; steps of the rules to run
fresh   rmb     1               ; the rules have stepped: a picture to draw
nfield  rmb     2
nframe  rmb     2               ; the rules' steps
nrend   rmb     2               ; pictures drawn
bpage   rmb     2               ; the page being drawn: its address
bps     rmb     2               ; ... and its state (PSTATE)
pshow   rmb     1               ; the pages (0-2): on the screen,
ppend   rmb     1               ;   waiting to go on at the next sync,
pdraw   rmb     1               ;   and being drawn
; a line
lx0     rmb     1
ly0     rmb     1
lx1     rmb     1
ly1     rmb     1
ldy     rmb     1
lcnt    rmb     1
lfrac   rmb     1
lmode   rmb     1               ; 0 draw, 1 rub out
; a line before it is clipped (signed, 16 bits)
px0     rmb     2
py0     rmb     2
px1     rmb     2
py1     rmb     2
oc0     rmb     1
oc1     rmb     1
clt     rmb     1               ; the clip window's top line (VT, or 0)
; muldiv
mda     rmb     2
mdb     rmb     2
mdc     rmb     2
mdp     rmb     4
mds     rmb     1
; projection
rh      rmb     1
rl      rmb     1
mxh     rmb     1
mxl     rmb     1
macc    rmb     2
mt      rmb     2
; the camera
plx     rmb     2               ; the player: where, and which way
plz     rmb     2
plh     rmb     2               ; 65536 a turn, clockwise from north
csin    rmb     1               ; its sine and cosine (127 = 1)
ccos    rmb     1
uview   rmb     2               ; the skyline under the screen's middle
hor     rmb     1               ; the horizon's line, now
hshake  rmb     1               ; how far down a knock has thrown it
ymin    rmb     1               ; the view's lines drawn on this page
ymax    rmb     1
; an object being drawn
ox      rmb     2
oz      rmb     2
oy      rmb     2               ; its height off the ground
oyaw    rmb     2
omod    rmb     2               ; its model
odx     rmb     2
odz     rmb     2
xc      rmb     2               ; its middle, as the eye sees it
zc      rmb     2
yc      rmb     2
orad    rmb     2               ; how far it reaches from its middle
nv      rmb     1
ne      rmb     1
vX      rmb     2
vY      rmb     2
vZ      rmb     2
cnt     rmb     1
eptr    rmb     2
; the controls
klt     rmb     1               ; the left tread: 1 on, $FF back, 0
krt     rmb     1
kfire   rmb     1
kfirep  rmb     1
kstart  rmb     1
joymode rmb     1               ; the sticks steer (else the keyboard)
tmp     rmb     2
tmp2    rmb     2
tmp3    rmb     2
tmp4    rmb     2
        include "vars.asm"
dpend   equ     *

; ===========================================================================
        org     $2A00
start   orcc    #$50
        sta     $FFD9           ; SAM R1: 1.79 MHz
        lds     #STACK
        ldx     #$0E00          ; the direct page's variables: all zero (the
        ldd     #0              ;   machine leaves this memory as it was)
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
        jsr     dkload          ; the sounds and the tables
        orcc    #$50
        lda     #DPAGE
        tfr     a,dp
        sta     $FFDF           ; SAM TY: RAM everywhere
        clr     $FF40           ; the disk motor off
        ldx     #$9B00          ; and the game's own, up in RAM (only now that
        ldd     #0              ;   the ROM is out of the way)
st3     std     ,x++
        cmpx    #gvend
        blo     st3
        ldx     #s_prep
        jsr     tscreen
        jsr     rcpcopy         ; the reciprocals into $A000
        jsr     gymake          ; the ground's table from them
        jsr     rotall          ; the models, turned round
        jsr     ginit           ; the scores, once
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

; rcpcopy: the reciprocal table from the extended memory
rcpcopy lda     #XRCP>>16
        ldx     #0
        bsr     xset
        ldx     #RECIP
rc1     lda     XMD
        ldb     XMD
        std     ,x++
        cmpx    #RECIP+2*4096
        blo     rc1
        rts

; gymake: GYT[i] = EYE * RECIP[i] / 65536
gymake  ldx     #RECIP
        ldu     #GYT
gy1     lda     #EYE
        ldb     1,x
        mul
        sta     <tmp
        lda     #EYE
        ldb     ,x
        mul
        addb    <tmp
        adca    #0
        sta     ,u+
        leax    2,x
        cmpx    #RECIP+2*4096
        blo     gy1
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
        ldx     #PSTATE         ; no page shows anything known yet
        lda     #$FF
su3     sta     ,x+
        cmpx    #PSTATE+3*PS_SIZE
        bne     su3
        clr     PSTATE+PS_YMAX
        clr     PSTATE+PS_SIZE+PS_YMAX
        clr     PSTATE+2*PS_SIZE+PS_YMAX
        jsr     vsync           ; (the change of screen between pictures)
        lda     #MODE
        sta     VDG
        sta     $FFC0           ; SAM V = 110: 6 KB a screen
        sta     $FFC3
        sta     $FFC5
        lda     #F_PGA
        jsr     setf
        clr     <pshow          ; A on the screen, B drawn first
        lda     #1
        jsr     drawon
        clr     <rdy
        clr     <fspend
        clr     <fsince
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
        stu     <tmp
        ldd     #0
cp1     std     ,x++
        std     ,x++
        std     ,x++
        std     ,x++
        cmpx    <tmp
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
; everywhere): at each sync it counts a field, a step of the rules every
; fourth one (at 50 Hz three, and a fourth every fifth step), and puts a page
; that is ready on the screen -- but only if it would go up in the time
; between pictures: the ring's read index says how many lines it is since
; the sync (it steps a line at a time), and a page that would go up more than
; FLATE lines after it waits for the next sync, though never twice running.
FLATE   equ     60
fspoll  lda     PIA0CB
        bpl     fp9
        lda     PIA0B           ; clears the flag
        jsr     readin          ; (the controls, every field)
        inc     <fsince
        inc     <nfield+1
        bne     fp0
        inc     <nfield
fp0     dec     <fpat           ; the rules' next step?
        bne     fp1
        inc     <lpend
        lda     #4
        ldb     <flen
        cmpb    #20             ; 50 Hz: 3, 3, 3, 3, 4
        blo     fp0a
        lda     #3
        inc     <fpat5
        ldb     <fpat5
        cmpb    #5
        blo     fp0a
        clr     <fpat5
        lda     #4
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
        clr     <fsince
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
game    jsr     newgame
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
        include "line.asm"
        include "view.asm"
        include "hud.asm"
        include "pic.asm"
        include "game.asm"
        include "hiscore.asm"
        include "sound.asm"
        include "data.asm"

s_noxm  fcc     "TANK ZONE NEEDS A COCO2 NANO:"
        fcb     13
        fcc     "THERE IS NO EXTENDED MEMORY AT"
        fcb     13
        fcc     "$FF50."
        fcb     0
s_load  fcc     "TANK ZONE"
        fcb     13,13
        fcc     "LOADING..."
        fcb     0
s_prep  fcc     "TANK ZONE"
        fcb     13,13
        fcc     "PREPARING THE BATTLEFIELD..."
        fcb     0
s_file  fcc     "TZDATA  DAT"
progend
        include "gvars.asm"
        end     start
