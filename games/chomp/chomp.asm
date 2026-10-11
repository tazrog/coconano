; ===========================================================================
; chomp.asm -- CHOMP, an arcade maze game for the CoCo2 Nano
;
; Runs under Disk Extended Color BASIC: RUN"CHOMP" loads the extended
; memory and then this, at $3000.  Once started it owns the machine:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1 -- the Nano's picture
;   keeps going at double speed, which a real CoCo 2's does not), PMODE 4 in
;   artifact colours, page-flipped between two screens, the sound from the
;   6-bit DAC one sample a scan line off the HS interrupt, and the sprites,
;   the maze and every sound read out of the Nano's extended memory.
;
; The game is the arcade one's rules: its maze, its speeds level by level,
; its ghosts' targets and their one-tile-ahead choices, scatter and chase,
; the ghost house's dot counters and timer, Elroy, the fruit, the tunnel.
; Positions are in the arcade's own pixels (the maze is 224 x 248 of them)
; and only the drawing scales them: 1:1 across, 3/4 down.
;
; Logic runs every field (60 a second); the picture is drawn every other one
; into the back page and shown at the next field sync.
; ===========================================================================
        pragma  autobranchlength
        setdp   0

; --- the machine ------------------------------------------------------------
PIA0A   equ     $FF00           ; keyboard rows, comparator (bit 7), buttons
PIA0CA  equ     $FF01           ; HS interrupt; CA2 = analogue switch SEL1
PIA0B   equ     $FF02           ; keyboard columns
PIA0CB  equ     $FF03           ; FS flag; CB2 = SEL2
DAC     equ     $FF20           ; bits 7-2 the DAC, bit 1 RS-232 out
PIA1CA  equ     $FF21
VDG     equ     $FF22
PIA1CB  equ     $FF23           ; CB2 = sound on
XM0     equ     $FF50           ; extended memory: address 19-16
XM1     equ     $FF51           ;                  15-8
XM2     equ     $FF52           ;                  7-0 (starts a fetch)
XMD     equ     $FF53           ; data, stepping on

CRA_X   equ     $35             ; SEL1 low, HS interrupt on, falling edge
CRA_Y   equ     $3D             ; SEL1 high
CRB_0   equ     $34             ; SEL2 low, FS flag only, falling edge

; --- memory -----------------------------------------------------------------
RING    equ     $0400           ; 256 samples, the interrupt's
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
TILES   equ     $0500           ; the tile map, 32 x 31, live (dots go)
LISTA   equ     $0900           ; what to restore on page A: count, then
LISTB   equ     $0A00           ;   (offset 2, width, rows) entries
ACTORS  equ     $0B00           ; Pac-Man and the four ghosts, 16 bytes each
XBUF    equ     $0C00           ; 256 bytes of scratch
PAGEA   equ     $0E00
BGBUF   equ     $8000           ; the clean screen: maze, dots, text
FXRAM   equ     $B000           ; the munch's two halves, copied out of xmem
PAGEB   equ     $9800
F_PGA   equ     PAGEA/512
F_PGB   equ     PAGEB/512
LISTMAX equ     62

MAZE_Y  equ     6               ; the maze's first line on the screen
SCORE_L equ     0               ; the score line

; an actor
A_X     equ     0               ; arcade pixels: x 0-255 (224-255 the tunnel's
A_Y     equ     1               ;   hidden run), y 0-247
A_DIR   equ     2               ; 0 up 1 left 2 down 3 right
A_NEXT  equ     3               ; ghosts: the way out of the next tile
A_ACC   equ     4               ; speed, fraction of a pixel
A_STATE equ     5               ; ghosts: GS_
A_FR    equ     6               ; frightened (blue)
A_CNT   equ     7               ; the ghost house's dot counter
A_TX    equ     8               ; target tile (signed)
A_TY    equ     9
A_ID    equ     10              ; 0 Pac-Man 1 red 2 pink 3 cyan 4 orange
A_MOVED equ     11              ; Pac-Man: pixels moved, for his mouth
A_PTS   equ     12              ; just eaten: the points frame shown, or 0
A_HOME  equ     13              ; its x in the house
ASIZE   equ     16

GS_HOUSE equ    0               ; in the house, bobbing
GS_LEAVE equ    1               ; on its way out
GS_ACT  equ     2               ; in the maze
GS_EYES equ     3               ; eaten: eyes going home
GS_ENTER equ    4               ; eyes going down into the house

T_WALL  equ     1
T_DOOR  equ     2
T_DOT   equ     4
T_PILL  equ     8
T_SLOW  equ     16
T_NOUP  equ     32
T_HOUSE equ     64

ST_TITLE equ    0
ST_READY equ    1
ST_PLAY equ     2
ST_DIE  equ     3
ST_LEVEL equ    4
ST_OVER equ     5

HOUSE_X equ     112             ; the house's middle, and its door
DOOR_Y  equ     92              ; the tile row above the door (11)
HOUSE_Y equ     116             ; the middle of the house (row 14)

; --- the direct page ----------------------------------------------------------
        org     $0000
fspend  rmb     1               ; field syncs not yet run
rdy     rmb     1               ; a finished back page, to show at the next
bflag   rmb     1               ; 0: drawing on A (B shown); 1: on B
bpage   rmb     2               ; the page being drawn on
blist   rmb     2               ; its restore list
norect  rmb     1               ; draw without recording (static art)
seed    rmb     2
ticks   rmb     1               ; counts fields
; the mixer
wpos    rmb     1
mpairs  rmb     1
mrem    rmb     1
mk      rmb     1
mtmp    rmb     2               ; the mixer's own scratch
mp_s    rmb     3               ; mkphb: source, destination, bytes left, this block
mp_d    rmb     3
mp_n    rmb     2
mp_k    rmb     2
sir_a   rmb     3
sir_l   rmb     2
sir_la  rmb     3
sir_ll  rmb     2
sir_id  rmb     1
eff_a   rmb     3
eff_l   rmb     2
eff_pri rmb     1
eff_ram rmb     1               ; the effect is the munch, from main RAM
eff_p   rmb     2               ; ... and its next byte there
munch   rmb     1
; drawing
sx      rmb     1               ; colour pixel across (signed)
shalf   rmb     1               ; ... and half of one more (8-shift frames)
sy      rmb     1               ; line
dsh     rmb     1
dw      rmb     1
dr      rmb     1
dcol    rmb     1
dlim    rmb     1
doff    rmb     2
xa      rmb     3
pho     rmb     3               ; the phase-B offset (0 in phase A)
phase   rmb     1
ecnt    rmb     1
ew      rmb     1
er      rmb     1
tc      rmb     1               ; text: column, line, colour
tl      rmb     1
tcolr   rmb     1
tp      rmb     2
tq      rmb     2
shown   rmb     12              ; the score line's digits as drawn
; input
joymode rmb     1               ; 1: joystick, 0: keys
indir   rmb     1               ; this field's direction, $FF none
dmask   rmb     1               ; every way held now: bit n for way n
pmask   rmb     1               ; ... and the field before
pdir    rmb     1               ; the way chosen from them last, $FF none
fire    rmb     1               ; fire or space held
kbits   rmb     1               ; other keys: 1 A, 2 BREAK
lastk   rmb     1
want    rmb     1               ; Pac-Man's wanted way
wkeep   rmb     1               ; the last way asked for
wtim    rmb     1               ; ... and how many more fields it holds
; the game
gstate  rmb     1
stim    rmb     2               ; the state's timer
level   rmb     1
lvrow   rmb     2               ; this level's LEVELS row
lives   rmb     1
score   rmb     3               ; BCD
hiscore rmb     3
extra   rmb     1               ; the extra life given
scorechg rmb    1
dotsleft rmb    1
eaten   rmb     1               ; dots eaten this level
ppause  rmb     1               ; Pac-Man's stop after a dot
frz     rmb     1               ; everything stopped (a ghost eaten)
mph     rmb     1               ; scatter/chase phase 0-7
mtim    rmb     2
chase   rmb     1
frt     rmb     2               ; frightened frames left
flashat rmb     2               ; frightened frames left when flashing starts
white   rmb     1               ; the frightened are flashing white now
geat    rmb     1               ; ghosts eaten on this energizer
gmode   rmb     1               ; the global dot counter is on (after a death)
gcnt    rmb     1
dtim    rmb     2               ; fields since a dot
elroy   rmb     1
elsusp  rmb     1
fruit   rmb     1               ; the fruit is out
ftim    rmb     2
fpop    rmb     1               ; fields to show the fruit's points
fpopf   rmb     1
pilltog rmb     1
upblink rmb     1
pacvis  rmb     1
gvis    rmb     1
dieframe rmb    1
noren   rmb     1               ; no drawing (the title, the level's flash)
rlen    rmb     2               ; how long READY! stays
first   rmb     1               ; the game's first READY!
schp    rmb     2               ; this level's scatter/chase schedule
lastf   rmb     1
phbmade rmb     1               ; the phase-B copy is made (the first S does it)
; ghost choices
ntx     rmb     1
nty     rmb     1
nflags  rmb     1
ctx     rmb     1
cty     rmb     1
cand    rmb     1
ctry    rmb     1
bdir    rmb     1
best    rmb     2
tmp     rmb     2
tmp2    rmb     2
ptx     rmb     1
pty     rmb     1
spd     rmb     2
steps   rmb     1
gi      rmb     1
; a field's CPU time, for tuning: interrupt samples while waiting
idle    rmb     2
idlelast rmb    2
nrend   rmb     2               ; pictures drawn
nunder  rmb     2               ; times the mixer found the ring run dry
nfield  rmb     2               ; field syncs seen
nskip   rmb     1               ; fields the picture waited: the last one not shown yet
fresh   rmb     1               ; the rules have run since the last picture
dbg_rp  rmb     1
dpend   equ     *

; ===========================================================================
        org     $3000
start   sta     $FFD9           ; SAM R1: 1.79 MHz (the load goes quicker too)
        jsr     xmemok          ; the extended memory: there?
        bcc     st0
        ldx     #s_noxm
        jmp     dkfail
st0     jsr     sigok           ; and our things in it already (run again)?
        beq     st0a
        ldx     #s_load
st0b    lda     ,x+
        beq     st0c
        jsr     [$A002]
        bra     st0b
st0c    jsr     dkload          ; no: from CHOMPD.DAT, while BASIC is here to help
        jsr     sigok
        beq     st0a
        ldx     #s_dkerr
        jmp     dkfail
st0a    orcc    #$50            ; no interrupts while we set up
        lds     #$0400
        clra
        tfr     a,dp
        sta     $FFDF           ; SAM TY: RAM everywhere
        sta     $FFD9           ; SAM R1: 1.79 MHz
        clr     $FF40           ; the disk motor off
        lda     #CRA_X
        sta     PIA0CA
        lda     #CRB_0
        sta     PIA0CB
        lda     #$34
        sta     PIA1CA          ; cassette motor off, no FIRQ from CD
        lda     #$3C
        sta     PIA1CB          ; sound on, no FIRQ from CART
        lda     #$FF
        sta     PIA0B
        ; clear the direct page
        ldx     #0
st1     clr     ,x+
        cmpx    #dpend
        blo     st1
        ; the sample ring: silence
        ldx     #RING
        lda     #130
st2     sta     ,x+
        cmpx    #RING+256
        bne     st2
        jsr     cachefx         ; the munch into main RAM
        ; the interrupt handler, in BASIC's IRQ jump at $010C
        ldx     #irqcode
        ldu     #$010C
        ldb     #irqend-irqcode
st3     lda     ,x+
        sta     ,u+
        decb
        bne     st3
        ; the screen: PMODE 4, colour set 1 (artifact colours), page A
        jsr     clrall
        lda     #$F8
        sta     VDG
        sta     $FFC0           ; SAM V = 110
        sta     $FFC3
        sta     $FFC5
        lda     #F_PGA
        jsr     setf
        ldd     #PAGEB          ; draw on B first
        std     <bpage
        ldd     #LISTB
        std     <blist
        lda     #1
        sta     <bflag
        ldd     #$ACE1
        std     <seed
        ; the sound: silence, no effect, then interrupts on
        lda     #$FF
        sta     <sir_id
        lda     #S_SILENCE
        jsr     siren
        andcc   #$EF            ; IRQ on (FIRQ stays masked)
        jmp     title

; the HS interrupt: one sample a line, from the ring.  Copied to $010C; the
; LDA's operand low byte ($0111) is the ring's read index.
irqcode lda     >PIA0A          ; clear the HS flag
        lda     >RING           ; the sample (operand patched as it goes)
        sta     >DAC
        inc     >IRQ_RP
        rti
irqend

; SAM display offset: A = address / 512
setf    ldx     #$FFC6
        ldb     #7
sf1     lsra
        bcc     sf2
        sta     1,x
        bra     sf3
sf2     sta     ,x
sf3     leax    2,x
        decb
        bne     sf1
        rts

; clear both pages and the clean screen
clrall  ldx     #PAGEA
        ldd     #0
ca1     std     ,x++
        cmpx    #PAGEA+6144
        bne     ca1
        ldx     #BGBUF
ca2     std     ,x++
        cmpx    #PAGEB+6144
        bne     ca2
        clr     LISTA
        clr     LISTB
        rts

; sigok: Z set if the extended memory starts "CHOMP" and our version
sigok   clr     XM0
        clr     XM1
        clr     XM2
        ldx     #sig
sg1     lda     XMD
        cmpa    ,x+
        bne     sg9
        cmpx    #sig+6
        bne     sg1
sg9     rts
sig     fcc     "CHOMP"
        fcb     VERSION
s_load  fcc     "CHOMP: LOADING THE SOUND AND PICTURES"
        fcb     13,0

; copy the clean screen onto both pages, and show A
showbg  ldx     #BGBUF
        ldu     #PAGEA
        ldy     #PAGEB
sb1     ldd     ,x++
        std     ,u++
        std     ,y++
        cmpx    #BGBUF+6144
        bne     sb1
        clr     LISTA
        clr     LISTB
        rts

; the phase-B graphics: a copy of phase A with blue and orange swapped,
; 256 bytes at a time through XBUF
mkphb   lda     #GFXA>>16
        sta     <mp_s
        ldd     #GFXA&$FFFF
        std     <mp_s+1
        lda     #GFXB>>16
        sta     <mp_d
        ldd     #GFXB&$FFFF
        std     <mp_d+1
        ldd     #GFXLEN
        std     <mp_n
mp1     ldd     <mp_n
        beq     mp9
        cmpd    #256
        bls     mp2
        ldd     #256
mp2     std     <mp_k
        lda     <mp_s
        sta     XM0
        lda     <mp_s+1
        sta     XM1
        lda     <mp_s+2
        sta     XM2
        ldx     #XBUF
        ldy     #SWAPTAB
        ldu     <mp_k
mp3     lda     XMD
        tfr     a,b
        clra
        lda     d,y
        sta     ,x+
        leau    -1,u
        cmpu    #0
        bne     mp3
        lda     <mp_d
        sta     XM0
        lda     <mp_d+1
        sta     XM1
        lda     <mp_d+2
        sta     XM2
        ldx     #XBUF
        ldu     <mp_k
mp4     lda     ,x+
        sta     XMD
        leau    -1,u
        cmpu    #0
        bne     mp4
        ldd     <mp_s+1
        addd    <mp_k
        std     <mp_s+1
        bcc     mp5
        inc     <mp_s
mp5     ldd     <mp_d+1
        addd    <mp_k
        std     <mp_d+1
        bcc     mp6
        inc     <mp_d
mp6     ldd     <mp_n
        subd    <mp_k
        std     <mp_n
        jsr     mix
        bra     mp1
mp9     rts

; ===========================================================================
; sound

; fspoll: a field sync?  Count it, and show a finished page at once: it is
; the blanking now.  Cheap, so the long stretches of the rules call it.
fspoll  lda     PIA0CB
        bpl     fp9
        lda     PIA0B           ; clears the flag
        inc     <fspend
        inc     <nfield+1
        bne     fp1
        inc     <nfield
fp1     tst     <rdy
        beq     fp9
        jsr     flip
fp9     rts

; mix: fill the ring up to just short of where the interrupt reads.  The
; samples come in pairs (each stream sample written twice).  Also watches
; field sync.  Each fill costs a few hundred cycles to set up however little
; it writes, so it waits until MIXMIN pairs are free: the ring holds 256
; lines, so that still leaves it over three-quarters full.
MIXMIN  equ     32
mix     bsr     fspoll
mx0     lda     IRQ_RP
        suba    <wpos
        deca
        lsra
        cmpa    #MIXMIN
        bhs     mx1
        rts
mx1     cmpa    #127
        bne     mx1a
        inc     <nunder+1
        bne     mx1a
        inc     <nunder
mx1a    sta     <mpairs
        ; pass 1: the siren channel, a loop
        sta     <mrem
        ldb     <wpos
        ldx     #RING
        abx
        lda     <sir_a
        sta     XM0
        lda     <sir_a+1
        sta     XM1
        lda     <sir_a+2
        sta     XM2
m1a     tfr     x,d             ; pairs to the ring's end
        negb
        lsrb
        bne     m1b
        ldb     #128
m1b     cmpb    <mrem
        bls     m1c
        ldb     <mrem
m1c     tst     <sir_l          ; and to the loop's end
        bne     m1d0
        cmpb    <sir_l+1
        bls     m1d0
        ldb     <sir_l+1
m1d0    tst     <eff_ram        ; and to the munch's end, if it is playing
        beq     m1d
        tst     <eff_l
        bne     m1d
        cmpb    <eff_l+1
        bls     m1d
        ldb     <eff_l+1
m1d     stb     <mk
        tst     <eff_ram
        bne     m1r
        lsrb                    ; two pairs a time round the loop
        bcc     m1e0
        lda     XMD
        sta     ,x+
        sta     ,x+
        tstb
        beq     m1e9
m1e0
m1e     lda     XMD
        sta     ,x
        sta     1,x
        lda     XMD
        sta     2,x
        sta     3,x
        leax    4,x
        decb
        bne     m1e
m1e9
m1q     cmpx    #RING+256
        bne     m1f
        ldx     #RING
m1f     ldb     <mk
        clra
        std     <mtmp
        ldd     <sir_a+1
        addd    <mtmp
        std     <sir_a+1
        bcc     m1g
        inc     <sir_a
m1g     ldd     <sir_l
        subd    <mtmp
        std     <sir_l
        bne     m1h
        ldd     <sir_la+1       ; round again
        std     <sir_a+1
        lda     <sir_la
        sta     <sir_a
        ldd     <sir_ll
        std     <sir_l
        lda     <sir_a
        sta     XM0
        lda     <sir_a+1
        sta     XM1
        lda     <sir_a+2
        sta     XM2
m1h     lda     <mrem
        suba    <mk
        sta     <mrem
        bne     m1a
        bra     m2
; The munch -- the wa-ka on every dot, so the effect playing most of the time
; -- is mixed in during this pass, out of main RAM, rather than in a second
; pass through the extended memory.  The port is one stream at a time, so
; the second pass costs its own setup and a read-add-write of every sample.
m1r     pshs    y
        ldy     <eff_p
        lsrb
        bcc     m1r0
        lda     XMD
        adda    ,y+
        sta     ,x+
        sta     ,x+
        tstb
        beq     m1r9
m1r0
m1r1    lda     XMD
        adda    ,y+
        sta     ,x
        sta     1,x
        lda     XMD
        adda    ,y+
        sta     2,x
        sta     3,x
        leax    4,x
        decb
        bne     m1r1
m1r9    sty     <eff_p
        puls    y
        ldb     <mk
        clra
        std     <mtmp
        ldd     <eff_l
        subd    <mtmp
        std     <eff_l
        bne     m1q
        clr     <eff_ram        ; it is over
        clr     <eff_pri
        bra     m1q
        ; pass 2: any other effect, added in, once
m2      tst     <eff_ram
        bne     m2z
        ldd     <eff_l
        beq     m2z
        lda     <mpairs
        sta     <mrem
        ldb     <wpos
        ldx     #RING
        abx
        lda     <eff_a
        sta     XM0
        lda     <eff_a+1
        sta     XM1
        lda     <eff_a+2
        sta     XM2
m2a     tfr     x,d
        negb
        lsrb
        bne     m2b
        ldb     #128
m2b     cmpb    <mrem
        bls     m2c
        ldb     <mrem
m2c     tst     <eff_l
        bne     m2d
        cmpb    <eff_l+1
        bls     m2d
        ldb     <eff_l+1
m2d     stb     <mk
        lsrb
        bcc     m2e0
        lda     XMD
        adda    ,x
        sta     ,x+
        sta     ,x+
        tstb
        beq     m2e9
m2e0
m2e     lda     XMD
        adda    ,x
        sta     ,x
        sta     1,x
        lda     XMD
        adda    2,x
        sta     2,x
        sta     3,x
        leax    4,x
        decb
        bne     m2e
m2e9
        cmpx    #RING+256
        bne     m2f
        ldx     #RING
m2f     ldb     <mk
        clra
        std     <mtmp
        ldd     <eff_a+1
        addd    <mtmp
        std     <eff_a+1
        bcc     m2g
        inc     <eff_a
m2g     ldd     <eff_l
        subd    <mtmp
        std     <eff_l
        bne     m2h
        clr     <eff_pri        ; it is over
        bra     m2z
m2h     lda     <mrem
        suba    <mk
        sta     <mrem
        bne     m2a
m2z     lda     <mpairs
        asla
        adda    <wpos
        sta     <wpos
        rts

; siren: A = a looping sound, played from its start if it is not already on
siren   cmpa    <sir_id
        beq     sr9
        sta     <sir_id
        ldb     #8
        mul
        ldx     #SOUNDS
        leax    d,x
        lda     ,x
        sta     <sir_a
        sta     <sir_la
        ldd     1,x
        std     <sir_a+1
        std     <sir_la+1
        ldd     3,x
        std     <sir_l
        std     <sir_ll
sr9     rts

; effect: A = a sound, B = its importance; a less important one already
; playing gives way, a more important one does not
effect  cmpb    <eff_pri
        blo     ef9
        stb     <eff_pri
        clr     <eff_ram
        ldx     #FXRAM          ; the munch's halves are in main RAM
        cmpa    #S_MUNCH1
        beq     ef2
        cmpa    #S_MUNCH2
        bne     ef3
        ldd     #FXRAM
        addd    SOUNDS+8*S_MUNCH1+3
        tfr     d,x
        lda     #S_MUNCH2
ef2     stx     <eff_p
        inc     <eff_ram
ef3     ldb     #8
        mul
        ldx     #SOUNDS
        leax    d,x
        lda     ,x
        sta     <eff_a
        ldd     1,x
        std     <eff_a+1
        ldd     3,x
        std     <eff_l
ef9     rts

; cachefx: the munch's two halves (one after the other in the extended
; memory) into main RAM at FXRAM, for the mixer's one-pass path
cachefx ldx     #SOUNDS+8*S_MUNCH1
        lda     ,x
        sta     XM0
        lda     1,x
        sta     XM1
        lda     2,x
        sta     XM2
        ldd     3,x
        addd    SOUNDS+8*S_MUNCH2+3
        tfr     d,y
        ldu     #FXRAM
cf1     lda     XMD
        sta     ,u+
        leay    -1,y
        bne     cf1
        rts

P_MUNCH equ     1
P_FRUIT equ     2
P_EXTRA equ     3
P_GHOST equ     4
P_BIG   equ     5               ; dying, the tune

; stop the effect
quiet   clr     <eff_l
        clr     <eff_l+1
        clr     <eff_pri
        clr     <eff_ram
        rts

        include "load.asm"
        include "draw.asm"
        include "game.asm"
        include "data.asm"
codeend
        end     start
