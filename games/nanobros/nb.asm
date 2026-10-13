; ===========================================================================
; nb.asm -- NANO BROS., a side-scrolling platform game for the CoCo2 Nano
;
; RUN"NANOBROS" LOADMs this at $2A00 and starts it.  Once started it owns
; the machine, except while it reads a level off the disk, when it hands
; Disk BASIC back its ROM, its direct page and its interrupt jump so that
; DSKCON (the ROM's sector routine) can do the reading:
;
;   64K mode (SAM TY), the 6809 at 1.79 MHz (SAM R1), 128 x 192 in four
;   colours (level 1: CG6, green yellow blue red; level 2: RG6 through the
;   artifact filter, black blue orange white), page-flipped between two
;   screens, the sound one sample a scan line off the HS interrupt.
;
; The scrolling.  A CoCo 2 has no hardware scroll, so each level is drawn
; into the extended memory eight times, each a pixel further on: block
; cell (column c, row b) holds its eight positions side by side, 256 bytes,
; at cell number (c*11+b)*256.  A frame draws the screen as 16 x 11 pieces,
; each two bytes by 16 lines, copying only the pieces that are not plain sky
; now or were not on this page before -- the screen's sky is never drawn.
;
; Positions are the arcade's pixels: a block is 16 x 16 of them, the screen
; 256 across (128 pixels here, each two dots wide) and 176 down.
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
CRA_Y   equ     $3D             ; SEL1 high
CRB_0   equ     $34             ; SEL2 low, FS flag only

; --- memory -----------------------------------------------------------------
DPAGE   equ     $0E             ; the game's direct page, $0E00 (BASIC keeps 0)
RING    equ     $0F00           ; 256 samples, the interrupt's
IRQ_RP  equ     $0111           ; where it reads: the low byte of its LDA
STACK   equ     $1200
PAGEA   equ     $1200           ; the two screens
PAGEB   equ     $8000           ;   (B only while the ROM is out)
F_PGA   equ     PAGEA/512
F_PGB   equ     PAGEB/512
TEXT    equ     $0400           ; the text screen: the WORLD screens
MAP     equ     $9800           ; the level: 16 bytes a column (11 rows)
MASKS   equ     $A400           ; [variant][column]: which rows are not sky
FLAGS   equ     $B000           ; what each block does
TGFX    equ     $B040           ; each block: 16 rows of two bytes
ENLIST  equ     $B840           ; enemies: (column, row, kind), $FF ends
PSTA    equ     $B940           ; page A's state (PS_), then page B's
PSTB    equ     $B9C0
BLKBUF  equ     $BA00           ; one cell's 256 bytes, being made
VSAVE   equ     $1000           ; BASIC's $010C-$0118 while the game has them (low RAM: saved with the ROM in)
GPAT    equ     $BD00
GRUN    equ     $BE00           ; each column: plain ground from it, columns
CELLID  equ     $C000           ; each cell (c*11+b): its pair's number (2)
PAIRID  equ     $D100           ; each pair of blocks (64 x 64): its number           ; the ground beside itself: 8 positions x 16 rows
HUDBUF  equ     $BC00           ; the score line's figures, as characters
HUDA    equ     $BC40           ; the figures as on page A (28)
HUDB    equ     $BC60           ;   ... and on page B
TBBUF   equ     $BC28           ; the title's best score, as characters
XLEV    equ     $00000          ; the level, eight times over (cell * 256)
XDAT    equ     $D0000          ; the level file's data, as it came off the disk

; a page's state: what is on it
PS_Q    equ     0               ; the pair column it was drawn from
PS_V    equ     1               ; and the variant
PS_OK   equ     2               ; 0 until it has been drawn once
PS_D    equ     4               ; 16 masks: the rows not sky, as drawn
PS_S    equ     36              ; 16 masks: the rows to draw again anyway
PS_SIZE equ     68

; a level file's data at XDAT (build.py's level_data)
LD_W    equ     3
LD_MODE equ     4
LD_SKY  equ     5
LD_NT   equ     6
LD_FLAGS equ    16
LD_GFX  equ     80
LD_MAP  equ     2128
LD_EN   equ     5200

ROWS    equ     11
F_SOLID equ     1
F_BRICK equ     2
F_QUEST equ     4
F_COIN  equ     8
F_POLE  equ     16
F_EXIT  equ     32
F_MUSH  equ     64
F_MULTI equ     128

; --- the direct page ----------------------------------------------------------
        org     $0E00
fspend  rmb     1               ; field syncs the rules have not yet run for
rdy     rmb     1               ; a drawn page waits for the next sync
fsince  rmb     1               ; field syncs since a page was last shown
fsrp    rmb     1               ; the ring's read index at the last sync
flen    rmb     1               ; lines a field, mod 256 (6 NTSC, 56 PAL)
fskip   rmb     1               ; pictures held back a sync, in a row
hudpend rmb     1               ; the score line to draw again: bit 0 on
                                ;   page A, bit 1 on page B
nfield  rmb     2
ticks   rmb     1
bpage   rmb     2               ; the page being drawn: its address
bstate  rmb     2               ; ... and its state
lev     rmb     1               ; the level being played
lw      rmb     1               ; its columns
lmode   rmb     1               ; its $FF22
lsky    rmb     1               ; its sky byte
lskyw   rmb     2               ; ... twice
camx    rmb     2               ; the camera: the screen's left, arcade pixels
pscr    rmb     2               ; the scroll, in screen pixels (camx / 2)
; the renderer
rq      rmb     1
rv      rmb     1
rv32    rmb     1
rm      rmb     1               ; the screen's pair column
rc      rmb     1               ; the level's column
rcell   rmb     2               ; its first cell number (c * 11)
rmask   rmb     2               ; the rows not sky, now
rneed   rmb     2               ; the rows to draw
rscr    rmb     2               ; the screen address of this column's top piece
rsame   rmb     1
rps     rmb     2               ; this column's page state (bstate + 2m)
rgnd    rmb     1               ; this column's ground rows from GPAT
rgp     rmb     2               ; GPAT, this position
flipn   rmb     1               ; fields a picture is shown for: 2, or 3
fgood   rmb     1               ; pictures to go at 3 before 2 again
fslow   rmb     1               ; pictures in a row too slow for 2
gfast   rmb     1
rb      rmb     1
; building a level
bt1     rmb     1               ; the pair of blocks the cell shows
bt2     rmb     1
blast   rmb     2               ; (unused)
nblk    rmb     2               ; pairs made so far
bb      rmb     1
bc      rmb     1
bw2     rmb     2               ; a row's right half while it shifts
btmp    rmb     2
; the controls (in this order: readin indexes them)
kl      rmb     1
kr      rmb     1
kd      rmb     1
kj      rmb     1
kjp     rmb     1               ; kj last frame
; the hero
hx      rmb     3               ; 1/4096 pixel
hy      rmb     3               ; his feet, 1/4096 pixel, signed
hspd    rmb     2               ; speed, 1/4096 pixel a frame
hvdir   rmb     1               ; the way he moves: 0 right, 1 left
hvy     rmb     2               ; up and down, signed (down +)
hface   rmb     1               ; the way he faces
hgnd    rmb     1               ; standing on something
hrun    rmb     1               ; frames the way has been held
hwant   rmb     1
hwlast  rmb     1
hskid   rmb     1
hjumped rmb     1
hjfast  rmb     1
hmax    rmb     2               ; his top speed in this jump
hholdg  rmb     2
hfallg  rmb     2
hanim   rmb     2
hstep   rmb     1
hpic    rmb     1
hbig    rmb     1
hh      rmb     1               ; his height: 16 or 32
hpx     rmb     2               ; in pixels: his left
hfeet   rmb     2               ; ... the line under his feet
htop    rmb     2
cx      rmb     2               ; cellat's point
cy      rmb     2
cammax  rmb     2
; the bonus room and the pipes to it (the level file's header, 10-14)
lmain   rmb     1               ; the level's columns before the room
wincol  rmb     1               ; the pipe down: its column ($FF: none)
winrow  rmb     1               ;   and its mouth's row
woutcol rmb     1               ; the pipe back up
woutrow rmb     1
lbridge rmb     1               ; the King's bridge's block number (0: none)
inroom  rmb     1               ; he is in the bonus room
wenext  rmb     2               ; the enemy list where it was, going in
hduck   rmb     1               ; big and down: crouched
hclip   rmb     2               ; his picture stops above this line (a pipe)
hlift   rmb     2               ; the lift he stands on (0: none)
gdoor   rmb     2               ; the castle's door, a pixel column
rcamx   rmb     2               ; the camera this frame was drawn with
fresh   rmb     1
; a sprite being drawn
sp_a    rmb     3
sp_h    rmb     1
sp_x    rmb     2
sp_y    rmb     2
sp_s    rmb     1
sp_xb   rmb     1
sp_t    rmb     2
sp_p    rmb     3
sp_n    rmb     1
sp_ymax rmb     2               ; no row of it on this line or below
; the game
wanttitle rmb   1               ; a new game: show the title first
tdraw   rmb     1
fontbox rmb     1               ; the font on the title's red
joymode rmb     1               ; the right joystick steers
kfire   rmb     1               ; the fire button, this frame
score   rmb     3               ; BCD
hiscore rmb     3
coins   rmb     1               ; BCD
lives   rmb     1
htime   rmb     2               ; BCD
htsub   rmb     1
hudchg  rmb     1
hinv    rmb     1               ; frames he cannot be hurt
hdead   rmb     1
hdtim   rmb     1
gstate  rmb     1               ; GS_
gtim    rmb     2
loaded  rmb     1               ; which level's file is in the extended memory
multi   rmb     1               ; coins left in a ten-coin brick
enext   rmb     2               ; the next enemy in the level's list
acur    rmb     2
abump   rmb     1
; the sound
wpos    rmb     1               ; where mix writes in the ring
nunder  rmb     2
nrend   rmb     2               ; pictures drawn               ; times mix found it all but empty
wpos0   rmb     1
mpairs  rmb     1
mtot    rmb     1
mn      rmb     1
mplay   rmb     1               ; the music is playing
mtrk    rmb     2               ; its track: the pattern now, and the start
mtrk0   rmb     2
maddr   rmb     3               ; the next sample
mrem    rmb     2               ; samples left in the pattern
fxon    rmb     1               ; an effect is sounding
fxp     rmb     2               ; its next step
famp    rmb     1               ; its height
fon     rmb     2               ; this step: pairs on, then off (8.8)
foff    rmb     2
fkind   rmb     1               ; 0 square, 1 noise
frun    rmb     2               ; pairs to the square's next edge (8.8)
fst     rmb     1               ; the square is on
fnz     rmb     1               ; the noise table, read on from here
mrest   rmb     1               ; mix: the pairs after the ring's end
mixok   rmb     1               ; the game's sound is going: mkcell mixes
; making the sounds and sprites
needprep rmb    1               ; a level file has just come off the disk
msrc    rmb     3
mdst    rmb     3
mtmp    rmb     3
mleft   rmb     2
mn2     rmb     2
mend    rmb     2
mend0   rmb     2               ; the buffer's end marker
xgr     rmb     1
mpi     rmb     1
mpend   rmb     1
mplev   rmb     1
mthemes rmb     1               ; the tunes made in the extended memory (bits)
sps     rmb     1
spd     rmb     3
spm     rmb     3
sc_c    rmb     1               ; setcell's block
sc_r    rmb     1
; scratch
tmp     rmb     2
tmp2    rmb     2
dpend   equ     *

; ===========================================================================
        org     $2A00
start   orcc    #$50
        sta     $FFD9           ; SAM R1: 1.79 MHz
        clr     >mthemes        ; no tune made yet
        lds     #STACK
        clra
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
        lda     #1
        sta     >lev
        sta     >loaded
        lda     #3
        sta     >lives
        clr     >score
        clr     >score+1
        clr     >score+2
        clr     >hiscore
        clr     >hiscore+1
        clr     >hiscore+2
        clr     >coins
        lda     #1
        sta     >needprep
        sta     >wanttitle
        jsr     wscreen         ; WORLD 1-1, while the level loads
        andcc   #$AF            ; BASIC's interrupts on: DSKCON's motor timer
        ldx     #s_lev1
        jsr     dkload
        orcc    #$50
        jmp     playlev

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

; ---------------------------------------------------------------------------
; a level: build it out of what the disk gave, and play it
playlev orcc    #$50
        lds     #STACK
        lda     #DPAGE
        tfr     a,dp
        clr     <mixok          ; (the ring is not the game's until setup)
        sta     $FFDF           ; SAM TY: RAM everywhere
        sta     $FFD9
        clr     $FF40           ; the disk motor off
        jsr     levcopy         ; the level's data out of XDAT
        tst     <needprep       ; just off the disk: its sprites and music
        beq     pl1
        jsr     sprprep
        jsr     musprep
        clr     <needprep
pl1
        jsr     levbuild        ; drawn eight times into the extended memory
        jsr     setup           ; the screens, the sound, the interrupt
        jmp     game

; ---------------------------------------------------------------------------
; the machine as the game has it: the PIAs, the interrupt, the screens
setup   lda     #CRA_X
        sta     PIA0CA
        lda     #CRB_0
        sta     PIA0CB
        lda     #$34
        sta     PIA1CA
        lda     #$3C
        sta     PIA1CB          ; sound on, no FIRQ from CART
        lda     #$FF
        sta     PIA0B
        clr     <wpos
        clr     <mplay
        clr     <fxon
        ldx     #RING
        clra
su1     sta     ,x+
        cmpx    #RING+256
        bne     su1
        ldx     #irqcode
        ldu     #$010C
        ldb     #irqend-irqcode
su2     lda     ,x+
        sta     ,u+
        decb
        bne     su2
        ; both screens: sky below, the score line above
        ldx     #PAGEA
        jsr     clrpage
        ldx     #PAGEB
        jsr     clrpage
        ldx     #PSTA
        clra
su3     sta     ,x+
        cmpx    #PSTB+PS_SIZE
        bne     su3
        jsr     vsync           ; (the change of screen between pictures)
        lda     <lmode
        sta     VDG
        sta     $FFC0           ; SAM V = 110: 6 KB a screen
        sta     $FFC3
        sta     $FFC5
        lda     #F_PGA
        jsr     setf
        ldd     #PAGEB          ; draw on B first, show A
        std     <bpage
        ldd     #PSTB
        std     <bstate
        clr     <rdy
        clr     <fspend
        clr     <fsince
        lda     #2              ; pictures at 30 a second
        sta     <flipn
        clr     <fgood
        clr     <fslow
        lda     #1              ; the ring is the game's: mix may be called
        sta     <mixok          ;   from anywhere now (mkcell)
        rts

; the HS interrupt: one sample a line, from the ring.  Copied to $010C;
; the LDA's operand low byte ($0111) is the ring's read index.
irqcode lda     >PIA0A          ; clear the HS flag
        lda     >RING
        sta     >DAC
        inc     >IRQ_RP
        rti
irqend

; clrpage: a screen to the level's sky
clrpage leau    6144,x
        stu     <tmp
        ldd     <lskyw
cp1     std     ,x++
        std     ,x++
        std     ,x++
        std     ,x++
        cmpx    <tmp
        bne     cp1
        rts

; vsync: wait for the field sync, the start of the time between pictures, so
; that what follows changes the screen there and not halfway down it (the
; Nano reads the display address live).  For the screen changes outside
; play: into the game and out of it to the text screen.  The sync is taken
; on its falling edge whatever the PIA was set to (BASIC's is the rising),
; and the wait gives up after about half a second.
vsync   pshs    a,x
        lda     PIA0CB
        pshs    a
        anda    #$FD            ; CB1 on its falling edge
        sta     PIA0CB
        lda     PIA0B           ; (a sync from before: not this one)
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

; ---------------------------------------------------------------------------
; the game: the rules every field (60 a second), and a picture whenever the
; last one has been shown
GS_PLAY equ     0
GS_DIE  equ     1               ; lost: his fall, then the next try
GS_FLAG equ     2               ; down the pole, then into the castle
GS_WALK equ     3
GS_TALLY equ    4               ; the time left counted into the score
GS_PIPE equ     5               ; into the exit pipe
GS_TITLE equ    6               ; the title, over the level's first screen
GS_DOWN equ     7               ; down a pipe, to the bonus room
GS_SIDE equ     8               ; into the bonus room's pipe on its side
GS_UP   equ     9               ; up out of the pipe, back in the level
GS_AXE  equ     10              ; the axe: the bridge goes, then the end

game    jsr     hinit
        jsr     ainit
        ldd     #0
        std     <camx
        bsr     camend          ; the camera's furthest: the level's end
        clr     <inroom
        clr     <hduck
        ldd     #192
        std     <hclip
        std     <sp_ymax
        ldd     #$0400          ; 400 units of time
        std     <htime
        lda     #24
        sta     <htsub
        lda     #10
        sta     <multi
        clr     <hinv
        clr     <hdead
        clr     <gstate
        jsr     hudwords
        lda     #1
        sta     <hudchg
        jsr     hudfig
        lda     #1
        sta     <fresh
        tst     <wanttitle      ; a new game: the title first
        beq     gm0
        lda     #GS_TITLE
        sta     <gstate
        lda     #2
        sta     <tdraw          ; (drawn over both pages, once each)
        bra     gm1
gm0     lda     #MU_LEVEL
        jsr     music
gm1     andcc   #$EF            ; interrupts on
        jsr     fscal           ; (where the syncs fall, in lines)
mainlp  jsr     mix             ; (and a page shown at a field sync)
        lda     <fspend
        beq     ml2
        dec     <fspend
        jsr     readin
        jsr     rules
        lda     #1
        sta     <fresh
        bra     mainlp
ml2     tst     <fresh
        beq     mainlp
        tst     <rdy
        bne     mainlp
        clr     <fresh
        ldd     <camx
        std     <rcamx
        lsra
        rorb
        std     <pscr
        jsr     render
        jsr     adraw
        lda     <gstate
        cmpa    #GS_TALLY
        beq     ml3             ; (he is in the castle, or the pipe)
        cmpa    #GS_PIPE
        beq     ml3
        cmpa    #GS_SIDE
        beq     ml3
        jsr     hdraw
ml3     tst     <tdraw          ; the title's box, over this page
        beq     ml3a
        dec     <tdraw
        jsr     tbox
ml3a    jsr     hudpage
        inc     <nrend+1
        bne     ml4
        inc     <nrend
ml4     jsr     fspoll          ; a sync that came while it was drawn: counted
        lda     <fsince         ;   here, so the page waits for the next one
        cmpa    #2              ; drawn in time for 30 a second?
        blo     ml5
        inc     <fslow          ; no: two such in a row, and a steady 20 a
        lda     <fslow          ;   second for a while, not 30 and 20 by
        cmpa    #2              ;   turns, which judders
        blo     ml6
        lda     #3
        sta     <flipn
        lda     #12
        sta     <fgood
        bra     ml6
ml5     clr     <fslow
        tst     <fgood          ; yes: back to 30 after 12 in a row
        beq     ml5a
        dec     <fgood
        bne     ml6
ml5a    lda     #2
        sta     <flipn
ml6     inc     <rdy
        bra     mainlp

; camend: cammax at the level's end (not the bonus room's screen after it)
camend  ldb     <lmain
        lda     #16
        mul
        subd    #256
        std     <cammax
        rts

; rules: one field
rules   jsr     sfxtick
        lda     <gstate
        asla
        ldx     #RULET
        jmp     [a,x]
RULET   fdb     r_play,r_die,r_flag,r_walk,r_tally,r_pipe,r_title
        fdb     r_down,r_side,r_up,r_axe

r_play  jsr     hupd            ; (fspoll between: a page waiting is
        jsr     fspoll          ;   shown at the sync, not a tick late)
        jsr     aupd
        jsr     fspoll
        jsr     htick
        jsr     hcoins          ; coins he touches
        tst     <hdead
        bne     rp8
        jsr     hpos            ; out of the bottom: lost
        ldd     <hfeet
        cmpd    #ROWS*16+24
        ble     rp1
        jsr     hdie
        lda     #60
        sta     <hdtim          ; (no jump: straight to the wait)
        bra     rp8
rp1     jsr     hpole           ; the flagpole?
        jsr     hpipe           ; down the pipe to the bonus room?
        lda     <gstate
        bne     rp9
        jmp     hexit           ; the exit pipe?
rp9     rts
rp8     lda     #GS_DIE
        sta     <gstate
        rts

r_die   jsr     hdying
        lda     <hdtim
        cmpa    #210            ; three and a half seconds
        blo     rd9
        jmp     lifelost
rd9     rts

; the flagpole: down it at 2 lines a frame, then off and to the castle
r_flag  jsr     hpos
        ldd     <hfeet
        cmpd    #8*16
        bge     rf1
        addd    #2
        std     <hfeet
        jmp     sety
rf1     inc     <gtim+1
        lda     <gtim+1
        cmpa    #20
        blo     rf9
        lda     #GS_WALK
        sta     <gstate
        clr     <hface
        clr     <hvdir
        lda     #1
        sta     <hgnd
rf9     rts

; walking into the castle's door, right at walking speed
r_walk  lda     #1
        sta     <kr
        clr     <kl
        clr     <kj
        clr     <kjp
        jsr     hupd
        jsr     hpos
        ldd     <hpx            ; at the door: gone in
        cmpd    <gdoor
        blt     rw9
        lda     #GS_TALLY
        sta     <gstate
rw9     rts

; the time counted into the score, 50 a unit, then the next level
r_tally lda     <htime
        ora     <htime+1
        beq     rt5
        lda     <htime+1
        adda    #$99
        daa
        sta     <htime+1
        lda     <htime
        adca    #$99
        daa
        sta     <htime
        lda     #SC_50
        jsr     addsc
        lda     #FX_TICK
        jmp     sfx
rt5     inc     <gtim+1
        lda     <gtim+1
        cmpa    #120
        blo     rt9
        jmp     nextlev
rt9     rts

; into the exit pipe: a moment, then the level is done
r_pipe  inc     <gtim+1
        lda     <gtim+1
        cmpa    #60
        blo     rpi9
        clr     <gtim+1
        lda     #GS_TALLY
        sta     <gstate
rpi9    rts

; --- the bonus room's pipes ---------------------------------------------------
; r_down: sinking into the pipe, a line a frame, behind its mouth (hclip);
; then the bonus room, dropped in at its top left
r_down  jsr     hpos
        ldd     <hfeet
        addd    #1
        std     <hfeet
        jsr     sety
        inc     <gtim+1
        lda     <gtim+1
        cmpa    <hh             ; all of him in: the room
        bls     rdn9
        jsr     ainit           ; no one follows him down
        ldd     <enext          ; (the enemies' list kept for the way back)
        std     <wenext
        lda     #1
        sta     <inroom
        ldb     <lmain          ; the camera on the room, and kept there
        lda     #16
        mul
        std     <camx
        std     <cammax
        addd    #2*16           ; him: falling in from the top, at its left
        std     <hpx
        jsr     setx
        ldd     #8
        std     <hfeet
        jsr     sety
        ldd     #0
        std     <hspd
        std     <hvy
        clr     <hgnd
        clr     <hjumped
        clr     <hduck
        ldd     #192
        std     <hclip
        clr     <gstate         ; GS_PLAY
rdn9    rts

; r_side: into the room's pipe on its side, then up out of the level's
r_side  inc     <gtim+1
        lda     <gtim+1
        cmpa    #40
        blo     rsd9
        jsr     ainit
        ldd     <wenext         ; the enemies' list as it was, past those
        std     <enext          ;   now behind the camera
        clr     <inroom
        jsr     camend
        ldb     <woutcol        ; him: in the pipe, under its mouth, in the
        lda     #16             ;   middle of it
        mul
        addd    #8
        std     <hpx
        subd    #80             ; the camera: him a third of the way in
        bcc     rsd1
        ldd     #0
rsd1    cmpd    <cammax
        bls     rsd2
        ldd     <cammax
rsd2    std     <camx
        jsr     askip
        jsr     setx
        ldb     <woutrow        ; his feet a height of him under the mouth
        lda     #16
        mul
        std     <hclip
        addd    #16             ; (hclip is a screen line: + the score line)
        std     <hclip
        subd    #16
        addb    <hh
        adca    #0
        std     <hfeet
        jsr     sety
        ldd     #0
        std     <hspd
        std     <hvy
        clr     <gtim+1
        lda     #GS_UP
        sta     <gstate
        lda     #FX_SHRINK      ; (the pipe's sound)
        jmp     sfx
rsd9    rts

; r_up: rising out of the pipe, a line a frame, until he stands on it
r_up    jsr     hpos
        ldd     <hfeet
        subd    #1
        std     <hfeet
        jsr     sety
        ldb     <woutrow
        lda     #16
        mul
        cmpd    <hfeet
        blo     rup9
        std     <hfeet
        jsr     sety
        ldd     #192
        std     <hclip
        lda     #1
        sta     <hgnd
        clr     <gstate         ; GS_PLAY
rup9    rts

; r_axe: the axe: the bridge goes, a block every 4 frames from the axe back,
; and the Lava King with it; then the fanfare, and the end of the world
r_axe   jsr     aupd            ; (the King falls when the bridge under him goes)
        ldd     <gtim
        addd    #1
        std     <gtim
        tst     <gdoor          ; the bridge still going?
        beq     rax5
        lda     <gtim+1
        anda    #3
        bne     rax9
        lda     <gdoor          ; this block: the bridge's?
        ldb     #16
        mul
        addb    <gdoor+1
        adca    #0
        addd    #MAP
        tfr     d,x
        lda     ,x
        cmpa    <lbridge
        bne     rax4
        lda     <gdoor
        sta     <sc_c
        lda     <gdoor+1
        sta     <sc_r
        clra                    ; gone: the dark
        jsr     setcell
        lda     #FX_BUMP
        jsr     sfx
        dec     <gdoor
        rts
rax4    clr     <gdoor          ; all of it gone: now wait
        ldd     #0
        std     <gtim
        rts
rax5    ldd     <gtim
        cmpd    #60
        bne     rax6
        lda     #MU_CLEAR
        jmp     music
rax6    cmpd    #60+360
        blo     rax9
        jmp     wend
rax9    rts

; the title: waiting for the button (the stick's) or the space bar
r_title lda     <kj
        beq     rti9
        tst     <kjp
        bne     rti9
        clr     <wanttitle
        clr     <gstate         ; play
        lda     <kfire          ; started with the button: the stick steers
        sta     <joymode
        ldx     #PSTA+PS_S      ; both pages drawn again in full, every piece,
        bsr     rti5            ;   so the box goes (over the sky too)
        ldx     #PSTB+PS_S
        bsr     rti5
        lda     #MU_LEVEL
        jmp     music
rti9    rts
rti5    ldy     #16             ; all 11 rows of all 16 columns
        ldd     #$07FF
rti6    std     ,x++
        leay    -1,y
        bne     rti6
        rts

; tbox: the title's box on the page being drawn
tbox    ldx     <bpage          ; a box of bricks' red, lines 40-111
        leax    40*32+4,x
        lda     #72
        sta     <tmp2
tb1     ldb     #24
        lda     #$FF            ; red (CG6 colour 3); level 2: white
tb2     sta     ,x+
        decb
        bne     tb2
        leax    8,x
        lda     <tmp2           ; the sound kept going, every 8 lines
        bita    #7
        bne     tb1a
        pshs    x
        jsr     mix
        puls    x
tb1a    dec     <tmp2
        bne     tb1
        inc     <fontbox
        ldx     #TITLES         ; its lines
tb3     ldd     ,x++
        beq     tb9
        addd    <bpage
        pshs    x
        jsr     htext
        jsr     mix
        puls    x
tb4     tst     ,x+             ; past the text
        bne     tb4
        bra     tb3
tb9     ldx     #TBBUF          ; the best score so far, after TOP-
        lda     <hiscore
        jsr     hex2
        lda     <hiscore+1
        jsr     hex2
        lda     <hiscore+2
        jsr     hex2
        clr     ,x
        ldx     #TBBUF
        ldd     <bpage
        addd    #96*32+13
        jsr     htext
        clr     <fontbox
        rts                     ; (the game's start draws both pages afresh)
TITLES  fdb     48*32+11
        fcc     "NANO BROS."
        fcb     0
        fdb     64*32+7
        fcc     "PUSH BUTTON OR SPACE"
        fcb     0
        fdb     80*32+7
        fcc     "ARROWS RUN  UP JUMPS"
        fcb     0
        fdb     96*32+8
        fcc     "TOP- "
        fcb     0
        fdb     0

; hpole: touching the flagpole
hpole   jsr     hpos
        ldd     <hpx
        addd    #8
        std     <cx
        ldd     <hfeet
        subd    #8
        std     <cy
        jsr     cellat
        bita    #F_POLE
        beq     hpo9
        ldd     <cx             ; on the pole: his right side against it
        andb    #$F0
        subd    #6
        std     <hpx
        jsr     setx
        ldd     #0
        std     <hspd
        std     <hvy
        clr     <gtim+1
        ldd     <cx             ; the castle's door: 4 blocks on
        andb    #$F0
        addd    #3*16+8
        std     <gdoor
        lda     #GS_FLAG
        sta     <gstate
        lda     <hfeet          ; the higher, the more points
        cmpa    #0
        lda     #SC_5000
        ldx     <hfeet
        cmpx    #3*16
        blo     hpo1
        lda     #SC_1000
        cmpx    #6*16
        blo     hpo1
        lda     #SC_400
hpo1    jsr     addsc
        lda     #MU_CLEAR
        jmp     music
hpo9    rts

; hexit: walking right into the exit pipe's mouth, on the ground
hexit   tst     <hgnd
        beq     hex9
        tst     <kr
        beq     hex9
        jsr     hpos
        ldd     <hpx
        addd    #14
        std     <cx
        ldd     <hfeet
        subd    #4
        std     <cy
        jsr     cellat
        bita    #F_EXIT
        beq     hex9
        clr     <gtim+1
        tst     <inroom         ; the bonus room's: back to the level
        beq     hex0
        lda     #GS_SIDE
        sta     <gstate
        lda     #FX_SHRINK
        jmp     sfx
hex0    lda     <lbridge        ; the castle's: the axe
        beq     hex1
        ldd     <cx             ; the bridge: from the column before it, the
        lsra                    ;   row under it
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        decb
        stb     <gdoor
        ldd     <cy
        lsrb
        lsrb
        lsrb
        lsrb
        incb
        stb     <gdoor+1
        ldd     #0
        std     <gtim
        lda     #GS_AXE
        sta     <gstate
        clra                    ; the music stops
        jmp     music
hex1    lda     #GS_PIPE
        sta     <gstate
        lda     #MU_CLEAR
        jmp     music
hex9    rts

; hcoins: a coin in the level that he touches is his
hcoins  jsr     hpos
        ldd     <hpx
        addd    #8
        std     <cx
        ldd     <hfeet
        subd    #8
        std     <cy
        bsr     hc1
        tst     <hbig
        beq     hc9
        ldd     <hfeet
        subd    #24
        std     <cy
hc1     jsr     cellat
        bita    #F_COIN
        beq     hc9
        ldd     <cx
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        stb     <sc_c
        ldd     <cy
        lsrb
        lsrb
        lsrb
        lsrb
        stb     <sc_r
        clra
        jsr     setcell
        jsr     addcoin
        lda     #SC_200
        jmp     addsc
hc9     rts

; ---------------------------------------------------------------------------
; lifelost: a life fewer; the level again, or the game is over
lifelost dec    <lives
        lbeq    gameover
        jsr     soundoff
        jsr     wscreen
        jmp     playlev         ; the level's file is still in the extended memory

; nextlev: a level done: the next off the disk; the last done: the end
NLEV    equ     4
nextlev jsr     soundoff
        lda     <lev
        cmpa    #NLEV
        lbeq    theend
        inc     <lev
        lda     <lev
; levload: level A's file off the disk, and played
levload ldx     #s_lev1         ; its name: LEVELn
        pshs    a
        ldb     #11
        deca
        mul
        abx
        puls    a
        bra     diskload

; diskload: level file X off the disk (A: which), then played.  BASIC gets
; back its ROM, its direct page and its interrupt jump while DSKCON reads.
diskload sta    <loaded
        stx     <tmp
        lda     #1
        sta     <needprep
        jsr     wscreen
        orcc    #$50
        ldx     #VSAVE
        ldu     #$010C
        ldb     #13
dk1     lda     ,x+
        sta     ,u+
        decb
        bne     dk1
        lda     #$34            ; BASIC's PIAs: no HS interrupt, FS on
        sta     PIA0CA
        lda     #$37
        sta     PIA0CB
        ldx     <tmp
        sta     $FFDE           ; SAM TY: the ROM back
        clra
        tfr     a,dp
        lds     #STACK
        andcc   #$AF
        jsr     dkload
        orcc    #$50
        jmp     playlev

; soundoff: the interrupt stopped, the sound quiet
soundoff orcc   #$50
        clr     <mixok
        lda     #128
        sta     DAC
        rts

; gameover and theend: a message, a pause, then a new game from the start
gameover jsr    soundoff
        ldx     #s_over
        bra     msgend
theend  jsr     soundoff
        ldx     #s_end
        bra     msgend
wend    jsr     soundoff        ; the world done: the last level's message
        ldx     #s_wend
msgend  ldd     <score          ; the best score kept
        cmpd    <hiscore
        bhi     me1
        blo     me2
        lda     <score+2
        cmpa    <hiscore+2
        bls     me2
me1     ldd     <score
        std     <hiscore
        lda     <score+2
        sta     <hiscore+2
me2     pshs    x
        jsr     txtclr
        puls    x
        ldu     #TEXT+32*7+8
ge1     lda     ,x+
        beq     ge2
        cmpa    #'/'            ; (a / starts a line two down)
        bne     ge1a
        tfr     u,d
        andb    #$E0
        addd    #64+4
        tfr     d,u
        bra     ge1
ge1a    anda    #$3F
        sta     ,u+
        bra     ge1
ge2     ldx     #0              ; about four seconds
ge3     leax    -1,x
        bne     ge3
ge4     leax    -1,x
        bne     ge4
        lda     #3
        sta     <lives
        clr     <score
        clr     <score+1
        clr     <score+2
        clr     <coins
        lda     #1
        sta     <lev
        sta     <wanttitle
        ldx     #s_lev1
        jmp     diskload
s_over  fcc     "  GAME  OVER"
        fcb     0
s_end   fcc     "THANK YOU, NANO!"
        fcb     0
s_wend  fcc     "THANK YOU, NANO!/BUT THE PRINCESS IS/IN ANOTHER CASTLE!"
        fcb     0

; fspoll: a field sync, counted; and the page drawn, shown at it if the
; last was shown flipn syncs ago or more.  So the pictures come at a steady
; 30 a second, or where the screen is too full for that, a steady 20.
; The page changes in the time between pictures: the Nano's display
; address is live, so a change while the picture is out would tear it.
;
; And never late.  The sound's interrupt steps the ring's read index on once
; a line, so how far past the sync the time now is, in lines, is that index
; less where it was at the sync (fsrp, moved on a field's worth, flen, at each
; one).  A page that would go up more than FLATE lines after the sync could
; be going up in the picture, torn, so it waits for the next sync instead --
; but not twice running, so a picture can never stick.
FLATE   equ     60              ; of the 70 lines between pictures
fspoll  lda     PIA0CB
        bpl     fp9
        lda     PIA0B           ; clears the flag
        inc     <fspend
        inc     <fsince
        inc     <nfield+1
        bne     fp1
        inc     <nfield
fp1     lda     <fsrp           ; where the ring's index was at this sync
        adda    <flen
        sta     <fsrp
        tst     <rdy
        beq     fp9
        lda     <fsince
        cmpa    <flipn
        blo     fp9
        lda     IRQ_RP          ; lines since the sync
        suba    <fsrp
        cmpa    #FLATE
        blo     fp2
        lda     <fskip          ; too late: the next sync, unless that was
        bne     fp2             ;   done the last time too
        inc     <fskip
        rts
fp2     clr     <fskip
        clr     <rdy
        clr     <fsince
        jmp     show
fp9     rts

; fscal: where the field syncs fall: the ring's read index at one, and how
; far it goes on to the next (a field's lines, mod 256).  Two syncs waited
; for as closely as the 6809 can, with the sound's interrupt running.
fscal   lda     PIA0B           ; (a sync from before: not this one)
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

; show: the page just drawn on, shown; the other one drawn on next
show    ldd     <bpage
        cmpd    #PAGEA
        bne     sh1
        lda     #F_PGA
        jsr     setf
        ldd     #PAGEB
        std     <bpage
        ldd     #PSTB
        std     <bstate
        rts
sh1     lda     #F_PGB
        jsr     setf
        ldd     #PAGEA
        std     <bpage
        ldd     #PSTA
        std     <bstate
        rts

        include "load.asm"
        include "render.asm"
        include "sprite.asm"
        include "play.asm"
        include "actors.asm"
        include "hud.asm"
        include "sound.asm"
        include "data.asm"

s_noxm  fcc     "NANO BROS. NEEDS A COCO2 NANO: THERE"
        fcb     13
        fcc     "IS NO EXTENDED MEMORY AT $FF50."
        fcb     13,0
s_lev1  fcc     "LEVEL1  DAT"
        fcc     "LEVEL2  DAT"
        fcc     "LEVEL3  DAT"
        fcc     "LEVEL4  DAT"
progend
        end     start
