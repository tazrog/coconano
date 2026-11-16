* =============================================================================
* APEX GP -- a grand prix for the Tang09
*
* A racing game in the style of the early-80s arcade racers: one circuit seen
* from just behind the car, a qualifying lap against the clock, then a race of
* four laps from the grid place it earned.  The circuit, the cars, the
* pictures, the sounds and the name are this game's own.
*
* The screen is the 320 x 180 bitmap at 8 bpp, drawn by the blitter into two
* frame buffers in turn, with the text layer (80 x 45, transparent) on top
* for the scores and the messages.  See README.md.
*
*   apexgp.asm  start-up, loading, the road's templates, the main loop
*   road.asm    drawing a picture: sky, mountains, road, cars and signs
*   play.asm    the rules: the car, the other cars, laps and time, the states
*   hud.asm     the text layer, the sound, the hall of fame
* =============================================================================

                INCLUDE "../../include/tang09.inc"

* --- the direct page: variables -----------------------------------------------
                ORG     $0000
vbcnt           RMB     1               ; vertical blanks (the IRQ counts)
lastvb          RMB     1
nsteps          RMB     1
nrend           RMB     1               ; pictures drawn (to measure the speed)
flipreq         RMB     1               ; the IRQ shows flipadr's buffer, clears this
flipadr         RMB     1               ; high byte of the frame buffer ($10 / $20)
back            RMB     1               ; the buffer being drawn
savesp          RMB     2
savectl         RMB     1
state           RMB     1
stimer          RMB     2               ; frames in this state
* the player's car
ppos            RMB     2               ; units round the track (0-32767)
pfrac           RMB     1
px              RMB     2               ; across: -1024..1024 is the road
spd             RMB     2               ; km/h x 64
kmh             RMB     2
gear            RMB     1               ; 0 LO, 1 HI
steer           RMB     1               ; signed
crash           RMB     1               ; frames of explosion left
offroad         RMB     1
pcurv           RMB     1               ; the bend under the car
drift           RMB     1
lapcross        RMB     1               ; crossed the line this step
lastseg         RMB     1
ncross          RMB     1               ; times over the line
bgx             RMB     2               ; mountains, 1/64 pixel
* input
keys            RMB     1
pkeys           RMB     1
newk            RMB     1
joyx            RMB     1
analog          RMB     1
joygear         RMB     1
demo            RMB     1               ; the autopilot drives
ctl             RMB     1               ; what the car is told: K_ACC, K_BRK
* time
tleft           RMB     1               ; seconds left
tfrm            RMB     1
lapfr           RMB     1
lapsec          RMB     1
lapmin          RMB     1
timeon          RMB     1               ; the clocks run
lapon           RMB     1
score           RMB     3               ; BCD
top             RMB     3
qplace          RMB     1               ; grid place 1-8
racepos         RMB     1
msg             RMB     2               ; the message shown, 0 = none
msg2            RMB     2
msgt            RMB     2               ; frames it stays
lamps           RMB     1               ; start lights: 0 off, 1-4 red, 5 green
seed            RMB     2
bonus           RMB     1
* drawing
fb              RMB     1
dy              RMB     1
tp              RMB     2
rx              RMB     3               ; the road's middle, 1/256 pixel (24 bits)
rdx             RMB     2
cv              RMB     2
cen             RMB     2
pshift          RMB     2
setidx          RMB     1
nobj            RMB     1
ow              RMB     1
oh              RMB     1
osx             RMB     2
otop            RMB     2
osrc            RMB     3
odst            RMB     2
ox              RMB     2
od              RMB     2
otype           RMB     1
tb              RMB     3               ; the template builder
fx              RMB     2
fw              RMB     2
fc              RMB     1
fs              RMB     1
fa              RMB     1
fend            RMB     2
tmp             RMB     4
tmp2            RMB     4
cnt             RMB     1
* sound
v1p             RMB     2               ; script players for voices 1-3
v1n             RMB     1
v2p             RMB     2
v2n             RMB     1
v3p             RMB     2
v3n             RMB     1
squeal          RMB     1
* the hall of fame entry
hpos            RMB     1               ; which entry (0-4)
hlet            RMB     1               ; which letter (0-2)
hiview          RMB     1
fontsaved       RMB     1
dpend           EQU     *               ; build.py checks this is under $100

CENT            EQU     $0100           ; the road's middle per row, 109 words
OBJS            EQU     $0200           ; things to draw: d(2) type(1) x(2) pad(1)
MAXOBJ          EQU     32
RIV             EQU     $0300           ; the other cars, 16 bytes each
NRIV            EQU     7
HISC            EQU     $0380           ; hall of fame: 5 x (3 BCD + 3 letters)
* a car's fields
R_POS           EQU     0
R_FRAC          EQU     2
R_LAP           EQU     3
R_X             EQU     4
R_TX            EQU     6
R_SPD           EQU     8
R_TSPD          EQU     10
R_TYPE          EQU     12
R_ON            EQU     13
R_D             EQU     14

* states
ST_TITLE        EQU     0
ST_QREADY       EQU     1
ST_QUAL         EQU     2
ST_QRES         EQU     3
ST_GRID         EQU     4
ST_RACE         EQU     5
ST_FIN          EQU     6
ST_OVER         EQU     7
ST_ENTRY        EQU     8

* keys
K_L             EQU     $01
K_R             EQU     $02
K_ACC           EQU     $04
K_BRK           EQU     $08
K_GEAR          EQU     $10
K_START         EQU     $20
K_QUIT          EQU     $40

SLOT5           EQU     $A000
FONTSAVE        EQU     $9000           ; TangOS's font, 4 KB           ; the window the loader reads through

* =============================================================================
                ORG     $1000
start           STS     <savesp
                CLR     <fontsaved
                LDA     SYS_CTRL
                STA     <savectl
                ORA     #SYS_SPEED_8M1  ; the fastest the 6809 goes
                STA     SYS_CTRL
                JSR     OS_CLS
                LDX     #s_load
                JSR     OS_PUTS
* the pictures, into the SDRAM from page 8 through slot 5
                LDX     #datname
                JSR     OS_FOPEN
                BCC     @open
                LDX     #datname2
                JSR     OS_FOPEN
                BCC     @open
                LDX     #s_nodat
                JSR     OS_PUTS
                LDB     #5
                LDA     #0
                STD     MMU_SLOT5
                LDA     <savectl
                STA     SYS_CTRL
                RTS
@open           LDD     #8
@page           STD     MMU_SLOT5
                PSHS    D
                LDX     #SLOT5
                LDY     #8192
                JSR     OS_FREAD
                LDA     #'.'
                JSR     OS_PUTC
                PULS    D
                CMPY    #8192
                BNE     @eof
                ADDD    #1
                CMPD    #8+DATPAGES
                BLO     @page
@eof            JSR     OS_FCLOSE
                LDD     #5
                STD     MMU_SLOT5
                JSR     hiload
                JSR     templates
* the mountains, four copies a byte apart (so every copy the game makes is aligned)
                CLR     <cnt
@pan            LDB     <cnt
                LDA     #3
                MUL
                LDX     #PANOTAB
                ABX
                LDA     ,X
                STA     BLT_DST
                LDD     1,X
                STD     BLT_DST+1
                LDD     #PANSRC&$FFFF
                ADDB    <cnt
                ADCA    #0
                STD     BLT_SRC+1
                LDA     #PANSRC>>16
                ADCA    #0
                STA     BLT_SRC
                LDD     #PANW-4
                STD     BLT_W
                LDD     #PANH
                STD     BLT_H
                LDD     #PANW
                STD     BLT_SSTRIDE
                STD     BLT_DSTRIDE
                LDA     #BLT_COPY
                JSR     blitgo
                INC     <cnt
                LDA     <cnt
                CMPA    #4
                BLO     @pan
* both frame buffers black
                LDA     #$10
                JSR     clrfb
                LDA     #$20
                JSR     clrfb
* the palette
                LDD     #VR_PALETTE
                STD     VID_ADDR
                LDX     #PALETTE
                LDY     #256
@pal            LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                STA     VID_DATA
                LEAY    -1,Y
                BNE     @pal
* the font, bold for the scores (TangOS's own is kept, and put back at the end)
                LDD     #VR_FONT
                STD     VID_ADDR
                LDX     #FONTSAVE
@fs             LDA     VID_DATA
                STA     ,X+
                CMPX    #FONTSAVE+4096
                BLO     @fs
                LDD     #VR_FONT
                STD     VID_ADDR
                LDX     #FONTSAVE
@fb             LDA     ,X+
                LSRA
                ORA     -1,X
                STA     VID_DATA
                CMPX    #FONTSAVE+4096
                BLO     @fb
                LDA     #1
                STA     <fontsaved
* the screen: the bitmap 320 x 180, the text layer over it, see-through
                JSR     txtclr
                LDD     #320
                STD     VID_STRIDE
                LDA     #$10
                STA     VID_BASE
                CLRA
                STA     VID_BASE+1
                STA     VID_BASE+2
                STA     VID_SCROLL
                STA     VID_CURCTL
                STA     VID_BACKDROP
                STA     VID_TXTPAL
                LDA     #VC_WIDE+VC_TRANSP+VC_AUTOATTR
                STA     VID_CTRL
                LDA     #VM_TEXT+VM_BITMAP+VM_8BPP+VM_320
                STA     VID_MODE
                CLRA
                STA     KBD_CTRL        ; no key repeat
                LDA     #$20
                STA     <back
* the vertical blank interrupt
                LDX     #irq
                STX     $FA06
                LDA     #IRQ_VBL
                STA     SYS_IRQSTAT
                STA     SYS_IRQEN
                ANDCC   #$EF
                LDD     #$1234
                STD     <seed
                JSR     title
                LDA     <vbcnt
                STA     <lastvb

* --- the main loop: catch the rules up with the clock, draw, show -------------
main            LDA     <vbcnt
                SUBA    <lastvb
                BEQ     main
                CMPA    #4
                BLS     @n
                LDA     #4
@n              STA     <nsteps
                LDA     <vbcnt
                STA     <lastvb
@s              JSR     step
                DEC     <nsteps
                BNE     @s
                JSR     render
                JSR     hud
                INC     <nrend
                LDA     <back
                STA     <flipadr
                LDA     #1
                STA     <flipreq
                LDA     <back
                EORA    #$30
                STA     <back
@f              TST     <flipreq        ; not drawing over what is on show
                BNE     @f
                BRA     main

* the vertical blank: count it, and show the buffer the main loop finished
irq             LDA     SYS_IRQSTAT
                ANDA    #IRQ_VBL
                BEQ     @x
                STA     SYS_IRQSTAT
                INC     >vbcnt
                LDA     >flipreq
                BEQ     @x
                LDA     >flipadr
                STA     VID_BASE
                CLRA
                STA     >flipreq
@x              RTI

* back to TangOS
quit            ORCC    #$50
                LDS     >savesp
                CLRA
                STA     SYS_IRQEN
                CLRB
                LDX     #SND_V0+2
@q              STA     ,X              ; every voice silent
                LEAX    4,X
                INCB
                CMPB    #4
                BLO     @q
                LDA     #1
                STA     KBD_CTRL
                LDA     #$FF
                STA     SYS_IRQSTAT
                LDA     >savectl
                STA     SYS_CTRL
                CLRA
                TFR     A,DP
                TST     <fontsaved
                BEQ     @nf
                LDD     #VR_FONT
                STD     VID_ADDR
                LDX     #FONTSAVE
@fr             LDA     ,X+
                STA     VID_DATA
                CMPX    #FONTSAVE+4096
                BLO     @fr
@nf             JSR     OS_RESETVID
                JSR     OS_CLS
                RTS

* --- the blitter --------------------------------------------------------------
* A = the operation: wait for the last one, then start this one
blitgo          LDB     BLT_CTRL
                BMI     blitgo
                STA     BLT_CTRL
                RTS
blitwait        LDB     BLT_CTRL
                BMI     blitwait
                RTS

* A = $10 / $20: a frame buffer black
clrfb           STA     BLT_DST
                LDD     #0
                STD     BLT_DST+1
                LDD     #57600
                STD     BLT_W
                LDD     #1
                STD     BLT_H
                LDA     #INKC
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                BRA     blitgo

* --- the road's templates ---------------------------------------------------------
* For each road row dy and each of the 16 kinds (set s 0-3 x alignment a 0-3) a
* 1280-byte row: grass, the kerbs, the asphalt, the lines (s 0, 1: the two
* phases of the stripes) or the chequers (s 2, 3: the start line), the road's
* middle at 640 + a.  A picture's road row is then one aligned 320-byte copy.
templates       LDA     #1
                STA     <dy
@row            CLR     <fs
@set            CLR     <fa
@al             JSR     tmplrow
                INC     <fa
                LDA     <fa
                CMPA    #4
                BLO     @al
                INC     <fs
                LDA     <fs
                CMPA    #4
                BLO     @set
                LDA     <dy
                ANDA    #7
                BNE     @nd
                LDA     #'.'
                JSR     OS_PUTC
@nd             INC     <dy
                LDA     <dy
                CMPA    #NR+1
                BLO     @row
                JMP     blitwait

* one template row: dy, fs, fa
tmplrow         LDB     <dy             ; tb = RADR[dy] + IDXOFF[fs*4+fa]
                LDA     #3
                MUL
                LDX     #RADR
                LEAX    D,X
                LDA     <fs
                LSLA
                LSLA
                ADDA    <fa
                LSLA
                LDU     #IDXOFF
                LDD     A,U
                ADDD    1,X
                STD     <tb+1
                LDA     ,X
                ADCA    #0
                STA     <tb
                LDD     #1
                STD     BLT_H
* the grass
                LDD     #0
                STD     <fx
                LDD     #1280
                STD     <fw
                LDA     <fs
                ANDA    #1
                LDX     #grassc
                LDA     A,X
                STA     <fc
                JSR     tfill
* the kerbs: the whole road in the kerb's colour
                LDX     #HWT
                LDB     <dy
                ABX
                LDB     ,X              ; hw
                CLRA
                STD     <tmp
                LDD     #640
                ADDB    <fa
                SUBD    <tmp
                STD     <fx             ; 640 + a - hw
                LDD     <tmp
                LSLB
                ROLA
                STD     <fw
                LDA     <fs
                ANDA    #1
                LDX     #kerbc
                LDA     A,X
                STA     <fc
                JSR     tfill
* the asphalt inside them
                LDX     #KWT
                LDB     <dy
                ABX
                LDB     ,X
                CLRA
                STD     <tmp2           ; kw
                LDD     <fx
                ADDD    <tmp2
                STD     <fx
                LDD     <fw
                SUBD    <tmp2
                SUBD    <tmp2
                LBLE    @x
                STD     <fw
                ADDD    <fx
                STD     <fend           ; where the asphalt ends
                LDA     <fs
                CMPA    #2
                LBHS    @chk
                ANDA    #1
                LDX     #asphc
                LDA     A,X
                STA     <fc
                JSR     tfill
* the edge lines, and the lane lines in the first phase
                LDX     #LWT
                LDB     <dy
                ABX
                LDB     ,X
                LBEQ    @x
                CLRA
                STD     <fw
                LDA     #LINEC
                STA     <fc
                LDX     #GAPT
                LDB     <dy
                ABX
                LDB     ,X
                CLRA
                STD     <tmp2           ; gap
                LDD     <fx
                ADDD    <tmp2
                STD     <fx
                JSR     tfill
                LDD     <fend
                SUBD    <tmp2
                SUBD    <fw
                STD     <fx
                JSR     tfill
                TST     <fs
                BNE     @x
                LDX     #THIRDT
                LDB     <dy
                ABX
                LDB     ,X
                CLRA
                STD     <tmp2
                LDD     #640
                ADDB    <fa
                ADCA    #0
                SUBD    <tmp2
                STD     <fx
                LDD     <fw
                LSRA
                RORB
                STD     <tmp
                LDD     <fx
                SUBD    <tmp
                STD     <fx
                JSR     tfill
                LDD     <tmp2
                LSLB
                ROLA
                ADDD    <fx
                STD     <fx
                JSR     tfill
@x              RTS
* the chequers: squares of QWT across, starting black or white by the set
@chk            LDX     #QWT
                LDB     <dy
                ABX
                LDB     ,X
                CLRA
                STD     <tmp2           ; q
                LDA     <fs
                ANDA    #1
                STA     <cnt
@sq             LDD     <fend
                SUBD    <fx
                BLE     @x
                CMPD    <tmp2
                BLS     @w
                LDD     <tmp2
@w              STD     <fw
                LDX     #chkc
                LDA     <cnt
                LDA     A,X
                STA     <fc
                JSR     tfill
                LDA     <cnt
                EORA    #1
                STA     <cnt
                LDD     <fx
                ADDD    <tmp2
                STD     <fx
                BRA     @sq

* fill fw bytes from tb + fx with fc (one row)
tfill           LDD     <tb+1
                ADDD    <fx
                STD     BLT_DST+1
                LDA     <tb
                ADCA    #0
                STA     BLT_DST
                LDD     <fw
                STD     BLT_W
                LDA     <fc
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                JMP     blitgo

grassc          FCB     GRASS0,GRASS1
kerbc           FCB     KERB0,KERB1
asphc           FCB     ASPH0,ASPH1
chkc            FCB     CHK0,CHK1

datname         FCN     "APEXGP.DAT"
datname2        FCN     "/GAMES/APEXGP.DAT"
s_load          FCC     "APEX GP"
                FCB     13
                FCN     "Loading"
s_nodat         FCB     13
                FCN     "APEXGP.DAT is not here: put it in the same folder as APEXGP.BIN\r"

                INCLUDE "road.asm"
                INCLUDE "play.asm"
                INCLUDE "hud.asm"
                INCLUDE "build/tables.asm"
progend         EQU     *               ; build.py checks this is under $A000
                END     start
