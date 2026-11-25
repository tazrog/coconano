* diag.asm -- DIAG: Tang09 hardware diagnostics
*
*   1  Joysticks  both DIN sockets (or a USB gamepad): X and Y live, the
*                 range each axis reached, FIRE 1 and FIRE 2 with a press
*                 count (a switch that bounces counts more than once) and a
*                 tone per button
*   2  Video      colour bars, colour ramps, geometry grid, fine detail at
*                 1 bpp, solid fields, the three larger pixel sizes, and the
*                 text font and colours
*   3  RAM        all 8 MB of SDRAM, 1024 pages of 8 KB, through MMU slot 5:
*                 a pattern unique to every word, read back, then its
*                 complement written downwards and read back, pass after
*                 pass until Esc.  The program moves its own page to page
*                 1023 while the rest is tested, then tests that one too.
*
*   python3 tools/as09.py apps/diag/diag.asm -o build/DIAG.BIN
*   (make diag; make card puts it in /BIN)

                PRAGMA  autobranchlength
                INCLUDE "../../include/tang09.inc"

WIN             EQU     $A000           ; MMU slot 5: the RAM test's window
WEND            EQU     $C000
WINSLOT         EQU     MMU_SLOT5
NPAGES          EQU     1024

* joystick descriptor (one per socket)
J_COL           EQU     0               ; panel column
J_REG           EQU     1               ; 2: address of its X register (Y next)
J_F1            EQU     3               ; JOY_BTN bit of FIRE 1
J_F2            EQU     4               ; ... of FIRE 2
J_NAME          EQU     5               ; 2: panel title
J_V1            EQU     7               ; 2: sound voice for FIRE 1
J_V2            EQU     9               ; 2: ... for FIRE 2
J_OROW          EQU     11              ; where the cursor was drawn
J_OCOL          EQU     12
J_MINX          EQU     13
J_MAXX          EQU     14
J_MINY          EQU     15
J_MAXY          EQU     16
J_CNT1          EQU     17              ; 2: FIRE 1 presses
J_CNT2          EQU     19              ; 2: FIRE 2 presses
J_LAST          EQU     21              ; JOY_BTN last frame

                ORG     $1000
start           LDA     SYS_CTRL
                ANDA    #$7F
                STA     savectl
                LDX     #MMU
                LDY     #savemmu
                LDB     #16
@m              LDA     ,X+
                STA     ,Y+
                DECB
                BNE     @m
                LDA     #$50
                STA     sndon

* ===========================================================================
* the menu
* ===========================================================================
menu            JSR     txtmode
                LDA     #$07
                JSR     clrtxt
                CLRA
                LDX     #t_main
                JSR     tbar
                JSR     prat
                FCB     2,2
                FCN     "Hardware version "
                LDA     SYS_VER         ; BCD: $10 is 1.0
                LSRA
                LSRA
                LSRA
                LSRA
                ADDA    #'0'
                STA     VID_DATA
                LDA     #'.'
                STA     VID_DATA
                LDA     SYS_VER
                ANDA    #$0F
                ADDA    #'0'
                STA     VID_DATA
                LDX     #s_sdram
                JSR     pr
                LDA     SYS_RAMMB
                JSR     pdec3
                LDX     #s_mb
                JSR     pr
                LDA     SYS_CTRL
                ANDA    #$06
                LSLA                    ; speed * 4: four-byte strings
                LDX     #s_speeds
                LEAX    A,X
                JSR     pr
                LDX     #s_mhz
                JSR     pr
                JSR     prat
                FCB     3,2
                FCN     "Keyboard bridge "
                LDX     #s_nolink
                LDA     KBD_STAT
                BPL     @k
                LDX     #s_link
@k              JSR     pr
                LDX     #s_joys
                JSR     pr
                LDA     JOY_STAT
                ANDA    #3
                LSLA
                LDX     #srctab
                LDX     A,X
                JSR     pr

                JSR     prat
                FCB     7,4
                FCN     "1   Joysticks   both sockets: X, Y, FIRE 1 and FIRE 2"
                JSR     prat
                FCB     9,4
                FCN     "2   Video       bars, ramps, geometry, fine detail, fields, pixel sizes"
                JSR     prat
                FCB     11,4
                FCN     "3   RAM         all 8 MB of SDRAM, pass after pass until Esc"
                JSR     prat
                FCB     14,4
                FCN     "Esc back to TangOS"
                LDA     #$08
                STA     VID_ATTR
                JSR     prat
                FCB     17,4
                FCN     "The RAM test overwrites everything in SDRAM (the frame buffers too)."
                JSR     prat
                FCB     18,4
                FCN     "Programs on the SD card are not touched."
                LDA     #$07
                STA     VID_ATTR
@key            JSR     OS_GETC
                CMPA    #'1'
                BNE     @2
                JSR     joytest
                BRA     menu
@2              CMPA    #'2'
                BNE     @3
                JSR     vidtest
                BRA     menu
@3              CMPA    #'3'
                BNE     @e
                JSR     ramtest
                BRA     menu
@e              CMPA    #K_ESC
                BNE     @key
* back to TangOS: everything as it was
                JSR     sndoff
                JSR     txtmode
                LDA     savectl
                STA     SYS_CTRL
                LDD     savemmu+10
                STD     WINSLOT
                JSR     OS_RESETVID
                JSR     OS_CLS
                RTS

s_sdram         FCN     "    SDRAM "
s_mb            FCN     " MB    CPU "
s_mhz           FCN     " MHz"
s_speeds        FCN     "1.8"
                FCN     "4.0"
                FCN     "5.4"
                FCN     "8.1"
s_link          FCN     "linked      "
s_nolink        FCN     "not linked  "
s_joys          FCN     "Joysticks: "

* ===========================================================================
* text helpers (80 x 45 text, VRAM written straight through VID_DATA)
* ===========================================================================

* text mode as the menus use it: 80 columns, standard palette
txtmode         LDA     #VM_TEXT
                STA     VID_MODE
                LDA     #VC_WIDE+VC_AUTOATTR
                STA     VID_CTRL
                CLR     VID_PALHI
                CLR     VID_TXTPAL
                CLR     VID_BACKDROP
                CLR     VID_SCROLL
                CLR     VID_CURCTL
                LDA     #FB_HI
                STA     VID_BASE
                CLR     VID_BASE+1
                CLR     VID_BASE+2
                LDD     #1280
                STD     VID_STRIDE
                JMP     stdpal
FB_HI           EQU     $10             ; frame buffer 0 at $100000

* A = attribute: every cell a space in it
clrtxt          PSHS    D,X
                STA     VID_ATTR
                CLR     VID_SCROLL
                LDD     #0
                STD     VID_ADDR
                LDX     #45*160
                LDA     #' '
@c              STA     VID_DATA
                LEAX    -1,X
                BNE     @c
                PULS    D,X,PC

* A = row, B = column -> VID_ADDR
at              PSHS    D
                LDB     #160
                MUL
                ADDB    1,S
                ADCA    #0
                STD     VID_ADDR
                PULS    D,PC

* X = string (0-terminated), at VID_ADDR in VID_ATTR's colours
pr              PSHS    A,X
@l              LDA     ,X+
                BEQ     @d
                STA     VID_DATA
                BRA     @l
@d              PULS    A,X,PC

* JSR prat / FCB row,col / FCN "text"
prat            PSHS    D,X
                LDX     4,S
                LDD     ,X++
                BSR     at
@l              LDA     ,X+
                BEQ     @d
                STA     VID_DATA
                BRA     @l
@d              STX     4,S
                PULS    D,X,PC

* A = character, B = count (1-255)
rep             STA     VID_DATA
                DECB
                BNE     rep
                RTS

* title bar: A = row, X = title
tbar            PSHS    D,X
                CLRB
                BSR     at
                LDB     #$1F
                STB     VID_ATTR
                LDB     #160
                LDA     #' '
                BSR     rep
                LDA     ,S
                LDB     #1
                BSR     at
                BSR     pr
                LDA     #$07
                STA     VID_ATTR
                PULS    D,X,PC

* A as two hex digits
phex2           PSHS    A
                LSRA
                LSRA
                LSRA
                LSRA
                BSR     @n
                LDA     ,S
                ANDA    #$0F
                BSR     @n
                PULS    A,PC
@n              ADDA    #'0'
                CMPA    #'9'
                BLS     @o
                ADDA    #7
@o              STA     VID_DATA
                RTS

* D as four hex digits
phex4           PSHS    D
                BSR     phex2
                LDA     1,S
                BSR     phex2
                PULS    D,PC

* A, 0-255, right-aligned in 3 columns
pdec3           PSHS    D
                TFR     A,B
                CLRA
                LDA     #3
                STA     dwid
                CLRA
                BSR     pdec
                PULS    D,PC

* D, right-aligned in 5 columns
pdec5           PSHS    A
                LDA     #5
                STA     dwid
                PULS    A
* D unsigned, no blanks before it
pdecl           PSHS    A
                CLRA
                STA     dwid
                PULS    A
* D unsigned, right-aligned in dwid columns (0: as wide as it is)
pdec            PSHS    D,X,Y
                LDX     #dbuf
                LDY     #dtab
@dg             CLR     ,X
@s              SUBD    ,Y
                BLO     @r
                INC     ,X
                BRA     @s
@r              ADDD    ,Y++
                LEAX    1,X
                CMPY    #dtab+8
                BNE     @dg
                STB     ,X              ; the units
                LDX     #dbuf
                LDB     #5
@a              LDA     ,X
                ADDA    #'0'
                STA     ,X+
                DECB
                BNE     @a
                LDX     #dbuf           ; leading zeros to blanks
                LDB     #4
@z              LDA     ,X
                CMPA    #'0'
                BNE     @p
                LDA     #' '
                STA     ,X+
                DECB
                BNE     @z
@p              LDB     dwid
                BNE     @w
                LDB     #5              ; as wide as it is
                LDX     #dbuf
@t              LDA     ,X
                CMPA    #' '
                BNE     @o
                LEAX    1,X
                DECB
                BRA     @t
@w              LDB     #5
                SUBB    dwid
                LDX     #dbuf
                ABX
                LDB     dwid
@o              LDA     ,X+
                STA     VID_DATA
                DECB
                BNE     @o
                PULS    D,X,Y,PC
dtab            FDB     10000,1000,100,10

* X = a 16-bit counter: one more, stopping at 65535
inc16           PSHS    D
                LDD     ,X
                ADDD    #1
                BEQ     @s
                STD     ,X
@s              PULS    D,PC

* the power-on palette: 16 PC colours, the 6x6x6 cube, 24 greys
stdpal          PSHS    D,X
                LDD     #VR_PALETTE
                STD     VID_ADDR
                LDX     #pal16
                LDB     #16
@p              LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                STA     VID_DATA
                DECB
                BNE     @p
                CLR     pr_r
@r              CLR     pr_g
@g              CLR     pr_b
@b              LDX     #lv
                LDB     pr_r
                LDA     B,X
                STA     VID_DATA
                LDB     pr_g
                LDA     B,X
                STA     VID_DATA
                LDB     pr_b
                LDA     B,X
                STA     VID_DATA
                STA     VID_DATA
                INC     pr_b
                LDA     pr_b
                CMPA    #6
                BNE     @b
                INC     pr_g
                LDA     pr_g
                CMPA    #6
                BNE     @g
                INC     pr_r
                LDA     pr_r
                CMPA    #6
                BNE     @r
                LDA     #8
@y              STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                ADDA    #10
                CMPA    #248
                BNE     @y
                PULS    D,X,PC
pal16           FCB     $00,$00,$00, $00,$00,$AA, $00,$AA,$00, $00,$AA,$AA
                FCB     $AA,$00,$00, $AA,$00,$AA, $AA,$55,$00, $AA,$AA,$AA
                FCB     $55,$55,$55, $55,$55,$FF, $55,$FF,$55, $55,$FF,$FF
                FCB     $FF,$55,$55, $FF,$55,$FF, $FF,$FF,$55, $FF,$FF,$FF
lv              FCB     0,95,135,175,215,255

* JSR setpal / FCB index,r,g,b
setpal          PSHS    D,X
                LDX     4,S
                LDB     ,X+
                CLRA
                LSLB
                ROLA
                LSLB
                ROLA
                ADDD    #VR_PALETTE
                STD     VID_ADDR
                LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                STA     VID_DATA
                STX     4,S
                PULS    D,X,PC

* ===========================================================================
* 1  joysticks
* ===========================================================================
joytest         JSR     txtmode
                LDA     #$07
                JSR     clrtxt
                CLRA
                LDX     #t_joy
                JSR     tbar
                LDU     #stk1
                JSR     jinit
                JSR     jbox
                LDU     #stk0
                JSR     jinit
                JSR     jbox
                LDA     #$08
                STA     VID_ATTR
                JSR     prat
                FCB     34,3
                FCN     "Move each stick to its corners: X and Y should reach about 0 and 255,"
                JSR     prat
                FCB     35,3
                FCN     "and come back near 128 when let go.  The cursor turns red for FIRE 1,"
                JSR     prat
                FCB     36,3
                FCN     "green for FIRE 2, cyan for both.  Each press should count once: a count"
                JSR     prat
                FCB     37,3
                FCN     "that jumps by more than one is a bouncing switch."
                LDA     #$07
                STA     VID_ATTR
                JSR     prat
                FCB     40,3
                FCN     "R  reset ranges and counts     S  sound on/off     Esc  menu"
* tones: right socket 523 and 784 Hz, left 659 and 1047 Hz (FREQ = Hz x 1.365)
                LDD     #714
                STD     SND_V0
                LDD     #900
                STD     SND_V1
                LDD     #1070
                STD     SND_V2
                LDD     #1429
                STD     SND_V3
                CLR     SND_V0+3
                CLR     SND_V1+3
                CLR     SND_V2+3
                CLR     SND_V3+3
                JSR     sndoff
joyl            LDA     SYS_FRAME       ; once a frame
@w              CMPA    SYS_FRAME
                BEQ     @w
                LDU     #stk1
                JSR     jupd
                LDU     #stk0
                JSR     jupd
                LDA     #$07
                STA     VID_ATTR
                JSR     prat
                FCB     2,3
                FCN     "Source: "
                LDA     JOY_STAT
                ANDA    #3
                LSLA
                LDX     #srctab
                LDX     A,X
                JSR     pr
                JSR     prat
                FCB     3,3
                FCN     "JOY_BTN $"
                LDA     JOY_BTN
                JSR     phex2
                LDX     #s_jstat
                JSR     pr
                LDA     JOY_STAT
                JSR     phex2
                JSR     prat
                FCB     2,60
                FCN     "Sound "
                LDX     #s_off
                TST     sndon
                BEQ     @so
                LDX     #s_on
@so             JSR     pr
                JSR     OS_CHKKEY
                BEQ     joyl
                CMPA    #K_ESC
                BEQ     @q
                ANDA    #$DF            ; upper case
                CMPA    #'R'
                BNE     @s
                LDU     #stk0
                JSR     jreset
                LDU     #stk1
                JSR     jreset
                BRA     joyl
@s              CMPA    #'S'
                BNE     joyl
                LDA     sndon
                EORA    #$50
                STA     sndon
                BRA     joyl
@q              JMP     sndoff

s_jstat         FCN     "  JOY_STAT $"
s_on            FCN     "on "
s_off           FCN     "off"
srctab          FDB     s_src0,s_src1,s_src2,s_src3
s_src0          FCN     "none (no sticks, no gamepad)"
s_src1          FCN     "joysticks (the ADC answers) "
s_src2          FCN     "USB gamepad                 "
s_src3          FCN     "joysticks and a gamepad     "

sndoff          CLR     SND_V0+2
                CLR     SND_V1+2
                CLR     SND_V2+2
                CLR     SND_V3+2
                RTS

* U = a socket: cursor in the middle, ranges and counts cleared
jinit           LDA     #6+8
                STA     J_OROW,U
                LDA     J_COL,U
                ADDA    #1+16
                STA     J_OCOL,U
jreset          LDD     #$FF00
                STA     J_MINX,U
                STB     J_MAXX,U
                STA     J_MINY,U
                STB     J_MAXY,U
                LDD     #0
                STD     J_CNT1,U
                STD     J_CNT2,U
                CLR     J_LAST,U
                RTS

* U = a socket: its panel
jbox            LDA     #$0E
                STA     VID_ATTR
                LDA     #4
                LDB     J_COL,U
                JSR     at
                LDX     J_NAME,U
                JSR     pr
                LDA     #$07
                STA     VID_ATTR
                LDA     #5
                LDB     J_COL,U
                JSR     at
                LDA     #$DA
                STA     VID_DATA
                LDA     #$C4
                LDB     #32
                JSR     rep
                LDA     #$BF
                STA     VID_DATA
                LDA     #6
                STA     jr
@r              LDA     jr
                LDB     J_COL,U
                JSR     at
                LDA     #$07
                STA     VID_ATTR
                LDA     #$B3
                STA     VID_DATA
                CLR     jc
@c              LDA     jr
                SUBA    #6
                LDB     jc
                JSR     bgch
                INC     jc
                LDA     jc
                CMPA    #32
                BNE     @c
                LDA     #$07
                STA     VID_ATTR
                LDA     #$B3
                STA     VID_DATA
                INC     jr
                LDA     jr
                CMPA    #22
                BNE     @r
                LDA     #22
                LDB     J_COL,U
                JSR     at
                LDA     #$C0
                STA     VID_DATA
                LDA     #$C4
                LDB     #32
                JSR     rep
                LDA     #$D9
                STA     VID_DATA
                LDA     #24
                LDB     J_COL,U
                JSR     at
                LDA     #'X'
                STA     VID_DATA
                LDA     #25
                LDB     J_COL,U
                JSR     at
                LDA     #'Y'
                STA     VID_DATA
                LDA     #26
                LDB     J_COL,U
                JSR     at
                LDA     #'X'
                STA     VID_DATA
                LDA     #27
                LDB     J_COL,U
                JSR     at
                LDA     #'Y'
                STA     VID_DATA
                LDA     #31
                LDB     J_COL,U
                JSR     at
                LDX     #s_presses
                JSR     pr
                RTS
s_presses       FCN     "  presses     presses"

* A = row, B = column inside the box: its background character
bgch            CMPA    #8
                BEQ     @d
                CMPB    #16
                BEQ     @d
                LDA     #$07
                STA     VID_ATTR
                LDA     #' '
                STA     VID_DATA
                RTS
@d              LDA     #$08
                STA     VID_ATTR
                LDA     #$FA
                STA     VID_DATA
                RTS

* U = a socket: read it and show it
jupd            LDX     J_REG,U
                LDA     ,X
                STA     jx
                LDA     1,X
                STA     jy
                LDA     JOY_BTN
                STA     jb
                LDA     jx
                CMPA    J_MINX,U
                BHS     @a
                STA     J_MINX,U
@a              CMPA    J_MAXX,U
                BLS     @b
                STA     J_MAXX,U
@b              LDA     jy
                CMPA    J_MINY,U
                BHS     @c
                STA     J_MINY,U
@c              CMPA    J_MAXY,U
                BLS     @d
                STA     J_MAXY,U
* the cursor: the old cell back to its background, then the new one
@d              LDA     J_OROW,U
                LDB     J_OCOL,U
                JSR     at
                LDA     J_OROW,U
                SUBA    #6
                LDB     J_OCOL,U
                SUBB    J_COL,U
                DECB
                JSR     bgch
                LDA     jy
                LSRA
                LSRA
                LSRA
                LSRA
                ADDA    #6
                STA     J_OROW,U
                LDB     jx
                LSRB
                LSRB
                LSRB
                ADDB    J_COL,U
                INCB
                STB     J_OCOL,U
                JSR     at
                LDB     #$0E            ; yellow, red FIRE 1, green FIRE 2, cyan both
                LDA     jb
                BITA    J_F1,U
                BEQ     @e
                LDB     #$0C
@e              BITA    J_F2,U
                BEQ     @f
                LDB     #$0A
                BITA    J_F1,U
                BEQ     @f
                LDB     #$0B
@f              STB     VID_ATTR
                LDA     #$DB
                STA     VID_DATA
* the numbers
                LDA     #$07
                STA     VID_ATTR
                LDA     #24
                LDB     J_COL,U
                ADDB    #2
                JSR     at
                LDA     jx
                LDB     J_MINX,U
                STB     jmn
                LDB     J_MAXX,U
                STB     jmx
                JSR     jnums
                LDA     #25
                LDB     J_COL,U
                ADDB    #2
                JSR     at
                LDA     jy
                LDB     J_MINY,U
                STB     jmn
                LDB     J_MAXY,U
                STB     jmx
                JSR     jnums
                LDA     #26
                LDB     J_COL,U
                ADDB    #2
                JSR     at
                LDA     jx
                JSR     jbar
                LDA     #27
                LDB     J_COL,U
                ADDB    #2
                JSR     at
                LDA     jy
                JSR     jbar
* the buttons
                LDA     #29
                LDB     J_COL,U
                JSR     at
                LDB     #$07
                LDA     jb
                BITA    J_F1,U
                BEQ     @g
                LDB     #$4F
@g              STB     VID_ATTR
                LDX     #s_fire1
                JSR     pr
                LDA     #$07
                STA     VID_ATTR
                LDA     #' '
                STA     VID_DATA
                STA     VID_DATA
                LDB     #$07
                LDA     jb
                BITA    J_F2,U
                BEQ     @h
                LDB     #$2F
@h              STB     VID_ATTR
                LDX     #s_fire2
                JSR     pr
* presses: buttons down now that were up last frame
                LDA     J_LAST,U
                COMA
                ANDA    jb
                STA     jt
                BITA    J_F1,U
                BEQ     @i
                LEAX    J_CNT1,U
                JSR     inc16
@i              LDA     jt
                BITA    J_F2,U
                BEQ     @j
                LEAX    J_CNT2,U
                JSR     inc16
@j              LDA     jb
                STA     J_LAST,U
                LDA     #$07
                STA     VID_ATTR
                LDA     #30
                LDB     J_COL,U
                ADDB    #3
                JSR     at
                LDD     J_CNT1,U
                JSR     pdec5
                LDA     #30
                LDB     J_COL,U
                ADDB    #15
                JSR     at
                LDD     J_CNT2,U
                JSR     pdec5
* a tone while a button is held
                LDX     J_V1,U
                CLRB
                LDA     jb
                BITA    J_F1,U
                BEQ     @k
                LDB     sndon
@k              STB     2,X
                LDX     J_V2,U
                CLRB
                LDA     jb
                BITA    J_F2,U
                BEQ     @l
                LDB     sndon
@l              STB     2,X
                RTS

* A = value, jmn/jmx = its range: "128 $80   min   0  max 255"
jnums           PSHS    A
                JSR     pdec3
                LDA     #' '
                STA     VID_DATA
                LDA     #'$'
                STA     VID_DATA
                PULS    A
                JSR     phex2
                LDX     #s_min
                JSR     pr
                LDA     jmn
                JSR     pdec3
                LDX     #s_max
                JSR     pr
                LDA     jmx
                JMP     pdec3

* A = value: a 32-cell bar
jbar            LSRA
                LSRA
                LSRA
                INCA
                PSHS    A
                LDB     #$0B
                STB     VID_ATTR
                TFR     A,B
                LDA     #$DB
                JSR     rep
                LDB     #32
                SUBB    ,S+
                BEQ     @x
                LDA     #$08
                STA     VID_ATTR
                LDA     #$B0
                JSR     rep
@x              LDA     #$07
                STA     VID_ATTR
                RTS

s_fire1         FCN     "[ FIRE 1 ]"
s_fire2         FCN     "[ FIRE 2 ]"
s_min           FCN     "   min "
s_max           FCN     "  max "
s_left          FCN     "LEFT socket  (JOY1, gamepad 2)"
s_right         FCN     "RIGHT socket  (JOY0, gamepad 1)"

* the two sockets: left on the left of the screen, right on the right
stk1            FCB     3
                FDB     JOY1_X
                FCB     $02,$08
                FDB     s_left,SND_V1,SND_V3
                RMB     11
stk0            FCB     43
                FDB     JOY0_X
                FCB     $01,$04
                FDB     s_right,SND_V0,SND_V2
                RMB     11

* ===========================================================================
* 2  video
* ===========================================================================
vidtest         LDX     #vtab
@n              LDY     ,X++
                BEQ     @d
                STX     vtp
                JSR     ,Y
                LDX     vtp
                CMPA    #K_ESC
                BNE     @n
@d              RTS                     ; the menu puts text mode back
vtab            FDB     scr_bars,scr_ramp,scr_grid,scr_fine,scr_field,scr_size,scr_font,0

* a key for the next screen; H hides and shows the label
vkey            JSR     OS_GETC
                CMPA    #'H'
                BEQ     @h
                CMPA    #'h'
                BNE     @r
@h              LDA     VID_MODE
                EORA    #VM_TEXT
                STA     VID_MODE
                BRA     vkey
@r              RTS

* show the bitmap: A = depth and pixel size, fbstride = bytes per line
bmode           PSHS    A
                JSR     stdpal
                LDA     #FB_HI
                STA     VID_BASE
                CLR     VID_BASE+1
                CLR     VID_BASE+2
                LDD     fbstride
                STD     VID_STRIDE
                CLR     VID_PALHI
                LDA     #VC_WIDE+VC_TRANSP+VC_AUTOATTR
                STA     VID_CTRL
                LDA     #$0F            ; background 0: see-through
                JSR     clrtxt
                PULS    A
                ORA     #VM_TEXT+VM_BITMAP
                STA     VID_MODE
                LDA     #$1F
                STA     VID_ATTR
                RTS

* JSR rcti / FDB x,y,w,h / FCB colour: a filled rectangle
rcti            LDX     ,S
                LDD     ,X++
                STD     rx
                LDD     ,X++
                STD     ry
                LDD     ,X++
                STD     rw
                LDD     ,X++
                STD     rh
                LDA     ,X+
                STA     rc
                STX     ,S
* the rectangle rx, ry, rw (bytes), rh in colour rc, by the blitter
rect            LDD     ry
                STD     MUL_A
                LDD     fbstride
                STD     MUL_B
                LDD     MUL_P+2
                ADDD    rx
                STD     BLT_DST+1
                LDA     MUL_P+1
                ADCA    #FB_HI
                STA     BLT_DST
                LDD     rw
                STD     BLT_W
                LDD     rh
                STD     BLT_H
                LDD     fbstride
                STD     BLT_DSTRIDE
                LDA     rc
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                STA     BLT_CTRL
@w              LDA     BLT_CTRL
                BMI     @w
                RTS

* --- 1: colour bars ----------------------------------------------------------
scr_bars        LDD     #1280
                STD     fbstride
                JSR     rcti
                FDB     0,0,160,480
                FCB     231             ; white
                JSR     rcti
                FDB     160,0,160,480
                FCB     226             ; yellow
                JSR     rcti
                FDB     320,0,160,480
                FCB     51              ; cyan
                JSR     rcti
                FDB     480,0,160,480
                FCB     46              ; green
                JSR     rcti
                FDB     640,0,160,480
                FCB     201             ; magenta
                JSR     rcti
                FDB     800,0,160,480
                FCB     196             ; red
                JSR     rcti
                FDB     960,0,160,480
                FCB     21              ; blue
                JSR     rcti
                FDB     1120,0,160,480
                FCB     16              ; black
* black, the 24 greys, white
                JSR     rcti
                FDB     0,480,40,120
                FCB     16
                JSR     rcti
                FDB     1240,480,40,120
                FCB     231
                LDD     #40
                STD     rx
                LDD     #50
                STD     rw
                LDA     #232
                STA     rc
@g              JSR     rect
                LDD     rx
                ADDD    #50
                STD     rx
                INC     rc
                BNE     @g
* black level: squares at 8, 18 and 28 on black, and one white
                JSR     rcti
                FDB     0,600,1280,120
                FCB     16
                JSR     rcti
                FDB     160,620,160,80
                FCB     232
                JSR     rcti
                FDB     400,620,160,80
                FCB     233
                JSR     rcti
                FDB     640,620,160,80
                FCB     234
                JSR     rcti
                FDB     960,620,160,80
                FCB     231
                LDA     #VM_8BPP+VM_1280
                JSR     bmode
                JSR     prat
                FCB     2,2
                FCN     " 1/7  COLOUR BARS   any key: next   H: hide this   Esc: menu "
                LDA     #$07
                STA     VID_ATTR
                JSR     prat
                FCB     44,10
                FCN     "the three dark squares should each be just visible on the black"
                JMP     vkey

* --- 2: ramps: red, green, blue, grey in 60 steps --------------------------
scr_ramp        LDD     #1280
                STD     fbstride
                JSR     rcti
                FDB     0,0,1280,720
                FCB     0
                LDA     #16
                STA     rc
                LDD     #0
                STD     ry
                LDD     #21
                STD     rw
                LDD     #180
                STD     rh
@row            LDD     #10
                STD     rx
@col            JSR     rect
                INC     rc
                LDD     rx
                ADDD    #21
                STD     rx
                CMPD    #10+21*60
                BNE     @col
                LDD     ry
                ADDD    #180
                STD     ry
                CMPD    #720
                BNE     @row
                LDA     #VM_8BPP+VM_1280
                JSR     bmode
* palette 16-255: four ramps of 60, level = i x 255 / 59
                LDD     #VR_PALETTE+16*4
                STD     VID_ADDR
                LDY     #bandm
@b              CLR     ri
@i              LDB     ri
                CLRA
                STD     MUL_A
                LDD     #1107
                STD     MUL_B
                LDA     MUL_P+2
                TFR     A,B
                ANDA    ,Y
                STA     VID_DATA
                TFR     B,A
                ANDA    1,Y
                STA     VID_DATA
                TFR     B,A
                ANDA    2,Y
                STA     VID_DATA
                STA     VID_DATA
                INC     ri
                LDA     ri
                CMPA    #60
                BNE     @i
                LEAY    3,Y
                CMPY    #bandm+12
                BNE     @b
                JSR     prat
                FCB     2,2
                FCN     " 2/7  RAMPS: steps even, the grey with no tint "
                JMP     vkey
bandm           FCB     $FF,0,0, 0,$FF,0, 0,0,$FF, $FF,$FF,$FF

* --- 3: geometry: an 80-pixel grid, the edge lines, the centre in red ------
scr_grid        LDD     #1280
                STD     fbstride
                JSR     rcti
                FDB     0,0,1280,720
                FCB     16
                LDA     #231
                STA     rc
                LDD     #0
                STD     ry
                LDD     #1
                STD     rw
                LDD     #720
                STD     rh
                LDD     #0
@v              STD     rx
                JSR     rect
                LDD     rx
                ADDD    #80
                CMPD    #1280
                BNE     @v
                LDD     #1279
                STD     rx
                JSR     rect
                LDD     #0
                STD     rx
                LDD     #1280
                STD     rw
                LDD     #1
                STD     rh
                LDD     #0
@h              STD     ry
                JSR     rect
                LDD     ry
                ADDD    #80
                CMPD    #720
                BNE     @h
                LDD     #719
                STD     ry
                JSR     rect
                JSR     rcti
                FDB     640,0,1,720
                FCB     196
                JSR     rcti
                FDB     0,360,1280,1
                FCB     196
                LDA     #VM_8BPP+VM_1280
                JSR     bmode
                JSR     prat
                FCB     2,2
                FCN     " 3/7  GEOMETRY: square cells, all four edge lines on the screen "
                JMP     vkey

* --- 4: fine detail, 1 bpp at 1280 x 720 -----------------------------------
* Four bands of 320 pixels: a one-pixel checkerboard, one-pixel vertical
* lines, two-pixel vertical lines, one-pixel horizontal lines.  Drawn with a
* stride of two lines, so even rows and odd rows are filled apart.
scr_fine        LDD     #320
                STD     fbstride
                JSR     rcti
                FDB     0,0,40,360
                FCB     $AA
                JSR     rcti
                FDB     160,0,40,360
                FCB     $55
                JSR     rcti
                FDB     40,0,40,360
                FCB     $AA
                JSR     rcti
                FDB     200,0,40,360
                FCB     $AA
                JSR     rcti
                FDB     80,0,40,360
                FCB     $CC
                JSR     rcti
                FDB     240,0,40,360
                FCB     $CC
                JSR     rcti
                FDB     120,0,40,360
                FCB     $FF
                JSR     rcti
                FDB     280,0,40,360
                FCB     $00
                LDD     #160
                STD     fbstride
                LDA     #VM_1BPP+VM_1280
                JSR     bmode
                JSR     setpal
                FCB     254,0,0,0
                JSR     setpal
                FCB     255,255,255,255
                LDA     #$FE
                STA     VID_PALHI
                JSR     prat
                FCB     2,2
                FCN     " 4/7  FINE DETAIL: every line sharp and even, no shimmer "
                JMP     vkey

* --- 5: solid fields --------------------------------------------------------
scr_field       LDX     #fldtab
@n              STX     vfp
                LDA     ,X
                BEQ     @x
                STA     fcol
                LDD     #1280
                STD     fbstride
                JSR     rcti
                FDB     0,0,1280,720
                FCB     0
                LDA     fcol            ; (rcti took colour 0: fill again)
                STA     rc
                JSR     rect
                LDA     #VM_8BPP+VM_1280
                JSR     bmode
                JSR     prat
                FCB     2,2
                FCN     " 5/7  FIELD: "
                LDX     vfp
                LDX     1,X
                JSR     pr
                JSR     vkey
                CMPA    #K_ESC
                BEQ     @r
                LDX     vfp
                LEAX    3,X
                BRA     @n
@x              CLRA
@r              RTS
fldtab          FCB     231
                FDB     s_white
                FCB     196
                FDB     s_red
                FCB     46
                FDB     s_green
                FCB     21
                FDB     s_blue
                FCB     16
                FDB     s_black
                FCB     0
s_white         FCN     "WHITE  look for dark or coloured pixels "
s_red           FCN     "RED "
s_green         FCN     "GREEN "
s_blue          FCN     "BLUE "
s_black         FCN     "BLACK  look for lit pixels "

* --- 6: the pixel sizes: 640 x 360, 320 x 180, 160 x 90 --------------------
* The same 16 x 9 checkerboard in each, with a one-pixel border.
scr_size        LDX     #sztab
@n              STX     vfp
                LDA     ,X
                BEQ     @x
                STA     smode
                LDD     1,X
                STD     sw
                STD     fbstride
                LDD     3,X
                STD     sh
                LDA     5,X
                STA     scell
                LDA     6,X
                STA     scol
                LDD     #0
                STD     rx
                STD     ry
                LDD     sw
                STD     rw
                LDD     sh
                STD     rh
                LDA     #16
                STA     rc
                JSR     rect
                LDB     scell
                CLRA
                STD     rw
                STD     rh
                LDA     scol
                STA     rc
                CLR     cj
@j              CLR     ci
@i              LDA     ci
                ADDA    cj
                BITA    #1
                BEQ     @k
                LDA     ci
                LDB     scell
                MUL
                STD     rx
                LDA     cj
                LDB     scell
                MUL
                STD     ry
                JSR     rect
@k              INC     ci
                LDA     ci
                CMPA    #16
                BNE     @i
                INC     cj
                LDA     cj
                CMPA    #9
                BNE     @j
                LDA     #231            ; the border
                STA     rc
                LDD     #0
                STD     rx
                STD     ry
                LDD     sw
                STD     rw
                LDD     #1
                STD     rh
                JSR     rect
                LDD     sh
                SUBD    #1
                STD     ry
                JSR     rect
                LDD     #0
                STD     ry
                LDD     #1
                STD     rw
                LDD     sh
                STD     rh
                JSR     rect
                LDD     sw
                SUBD    #1
                STD     rx
                JSR     rect
                LDA     smode
                ORA     #VM_8BPP
                JSR     bmode
                JSR     prat
                FCB     2,2
                FCN     " 6/7  PIXEL SIZE "
                LDX     vfp
                LDX     7,X
                JSR     pr
                JSR     vkey
                CMPA    #K_ESC
                BEQ     @r
                LDX     vfp
                LEAX    9,X
                BRA     @n
@x              CLRA
@r              RTS
*               mode, width, height, cell, colour, label
sztab           FCB     VM_640
                FDB     640,360
                FCB     40,21
                FDB     s_640
                FCB     VM_320
                FDB     320,180
                FCB     20,46
                FDB     s_320
                FCB     VM_160
                FDB     160,90
                FCB     10,196
                FDB     s_160
                FCB     0
s_640           FCN     "640 x 360: 2 x 2 screen pixels "
s_320           FCN     "320 x 180: 4 x 4 screen pixels "
s_160           FCN     "160 x 90: 8 x 8 screen pixels "

* --- 7: text: 160 columns, the font and the 256 colour pairs ---------------
scr_font        LDA     #VM_TEXT
                STA     VID_MODE
                LDA     #VC_AUTOATTR
                STA     VID_CTRL
                JSR     stdpal
                LDA     #$07
                JSR     clrtxt
                CLRA
                LDX     #t_font
                JSR     tbar
                JSR     prat
                FCB     2,4
                FCN     "  0 1 2 3 4 5 6 7 8 9 A B C D E F"
                JSR     prat
                FCB     2,50
                FCN     "bg/fg 0  1  2  3  4  5  6  7  8  9  A  B  C  D  E  F"
                CLR     ci
@r              LDA     ci
                ADDA    #4
                LDB     #4
                JSR     at
                LDA     #$0E
                STA     VID_ATTR
                LDA     ci
                JSR     hexd
                LDA     #' '
                STA     VID_DATA
                LDA     #$07
                STA     VID_ATTR
                LDA     ci              ; the characters ci*16 ...
                LSLA
                LSLA
                LSLA
                LSLA
                LDB     #16
@c              STA     VID_DATA
                PSHS    A
                LDA     #' '
                STA     VID_DATA
                PULS    A
                INCA
                DECB
                BNE     @c
                LDA     ci              ; the colours: background ci
                ADDA    #4
                LDB     #50
                JSR     at
                LDA     #$0E
                STA     VID_ATTR
                LDA     ci
                JSR     hexd
                LDA     #' '
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                LDA     ci
                LSLA
                LSLA
                LSLA
                LSLA
@f              STA     VID_ATTR
                LDB     #'A'
                STB     VID_DATA
                LDB     #'a'
                STB     VID_DATA
                LDB     #' '
                STB     VID_DATA
                INCA
                BITA    #$0F
                BNE     @f
                INC     ci
                LDA     ci
                CMPA    #16
                BNE     @r
* a line in each of the 15 colours
                LDA     #1
                STA     ci
@l              STA     VID_ATTR
                ADDA    #21
                LDB     #4
                JSR     at
                LDX     #s_fox
                JSR     pr
                INC     ci
                LDA     ci
                CMPA    #16
                BNE     @l
                LDA     #$07
                STA     VID_ATTR
                JSR     prat
                FCB     39,4
                FCN     "Box drawing: "
                LDA     #$B0
                LDB     #48
@bx             STA     VID_DATA
                INCA
                DECB
                BNE     @bx
                LDA     #$1F
                STA     VID_ATTR
                JSR     prat
                FCB     42,4
                FCN     " 7/7  TEXT: 160 x 45 characters of 8 x 16, the font and the colour pairs.   Any key: back to the menu "
                JMP     vkey
s_fox           FCN     "The quick brown fox jumps over the lazy dog.  0123456789  !@#$%^&*()[]{}<>"

* A = 0-15 as one hex digit
hexd            ADDA    #'0'
                CMPA    #'9'
                BLS     @o
                ADDA    #7
@o              STA     VID_DATA
                RTS

* ===========================================================================
* 3  RAM
* ===========================================================================
ramtest         JSR     txtmode
                LDA     #$07
                JSR     clrtxt
                CLRA
                LDX     #t_ram
                JSR     tbar
                LDA     #$08
                STA     VID_ATTR
                JSR     prat
                FCB     2,2
                FCN     "All 8 MB: 1024 pages of 8 KB, one at a time through MMU slot 5 ($A000)."
                JSR     prat
                FCB     3,2
                FCN     "Every word gets a value unique to its address and the pass, and every page"
                JSR     prat
                FCB     4,2
                FCN     "is written before any is read back: two addresses on one cell show up too."
                LDA     #$07
                STA     VID_ATTR
                JSR     prat
                FCB     6,2
                FCN     "Pass"
                JSR     prat
                FCB     7,2
                FCN     "Phase"
                JSR     prat
                FCB     8,2
                FCN     "Page"
                JSR     prat
                FCB     8,20
                FCN     "of 1023"
                JSR     prat
                FCB     11,2
                FCN     "Seconds"
                JSR     prat
                FCB     12,2
                FCN     "Errors"
                JSR     prat
                FCB     12,22
                FCN     "right on a second read:"
                JSR     prat
                FCB     13,2
                FCN     "Bad bits    even bytes $      odd bytes $"
                JSR     prat
                FCB     15,2
                FCN     "First errors:"
                JSR     prat
                FCB     26,2
                FCN     "Esc  stop"
                LDD     #0
                STD     errs
                STD     flaky
                STD     secs
                STD     salt
                CLR     badhi
                CLR     badlo
                CLR     nshown
                CLR     fsub
                CLR     stop
                CLR     noesc
                LDD     #1
                STD     pass
                LDA     SYS_FRAME
                STA     lastfr
                LDA     savectl         ; full speed for the test
                ANDA    #$79
                ORA     #SYS_SPEED_8M1
                STA     SYS_CTRL
* move the program out of the way, and leave out the pages it is in
                JSR     reloc
                LDX     #excl
                LDB     #128
@z              CLR     ,X+
                DECB
                BNE     @z
                CLRB
@x              PSHS    B
                JSR     codepg
                JSR     exbit
                ORA     ,X
                STA     ,X
                PULS    B
                INCB
                CMPB    #NCODE
                BNE     @x
* passes until Esc
@pass           LDA     #1
                STA     phase
@ph             JSR     runph
                TST     stop
                BNE     @stop
                INC     phase
                LDA     phase
                CMPA    #5
                BNE     @ph
                LDD     pass
                ADDD    #1
                STD     pass
                LDD     salt
                ADDD    #$3C5B
                STD     salt
                BRA     @pass
* the program back where it was, then a pass over the page it borrowed
@stop           JSR     prat
                FCB     26,2
                FCN     "         "
                TST     moved
                BEQ     @fin
                JSR     unreloc
                BCC     @back
                JSR     prat
                FCB     24,2
                FCN     "Could not copy the program back to its own page: it stays in page 1023."
                BRA     @fin
@back           LDX     #excl
                LDB     #128
                LDA     #$FF
@o              STA     ,X+
                DECB
                BNE     @o
                CLRB
@y              PSHS    B
                LDD     #1023
                SUBB    ,S
                SBCA    #0
                JSR     exbit
                COMA
                ANDA    ,X
                STA     ,X
                PULS    B
                INCB
                CMPB    #NCODE
                BNE     @y
                LDA     #1
                STA     noesc
                STA     phase
@q              JSR     runph
                INC     phase
                LDA     phase
                CMPA    #5
                BNE     @q
@fin            LDA     savectl
                STA     SYS_CTRL
                LDD     savemmu+10
                STD     WINSLOT
                LDD     pass            ; passes finished
                SUBD    #1
                STD     pass
                LDA     #26
                LDB     #2
                JSR     at
                LDD     errs
                BNE     @bad
                LDD     pass
                BEQ     @none
                LDA     #$0A
                STA     VID_ATTR
                LDX     #s_pass
                JSR     pr
                LDD     pass
                JSR     pdecl
                LDX     #s_passes
                JSR     pr
                BRA     @k
@none           LDA     #$0E
                STA     VID_ATTR
                LDX     #s_nopass
                JSR     pr
                BRA     @k
@bad            LDA     #$0C
                STA     VID_ATTR
                LDX     #s_fail
                JSR     pr
                LDD     errs
                JSR     pdecl
                LDX     #s_errors
                JSR     pr
@k              LDA     #$07
                STA     VID_ATTR
                JSR     prat
                FCB     28,2
                FCN     "Any key: back to the menu"
                JMP     OS_GETC

s_pass          FCN     "PASS: no errors in "
s_passes        FCN     " full pass(es) over all 8 MB"
s_nopass        FCN     "Stopped before a full pass: no errors so far"
s_fail          FCN     "FAIL: "
s_errors        FCN     " errors (see above)"

* one phase (1 write up, 2 read up, 3 complement down, 4 read down) over
* every page not left out
runph           LDA     #7
                LDB     #14
                JSR     at
                LDB     phase
                DECB
                LSLB
                LDX     #phtab
                LDX     B,X
                JSR     pr
                LDA     #6
                LDB     #14
                JSR     at
                LDD     pass
                JSR     pdec5
                LDA     #9
                LDB     #14
                JSR     at
                LDA     #$08
                STA     VID_ATTR
                LDA     #$B0
                LDB     #64
                JSR     rep
                LDA     #$07
                STA     VID_ATTR
                LDD     #0
                STD     page
@p              LDD     page            ; the progress bar: a cell per 16 pages
                ANDB    #$0F
                BNE     @np
                LDA     #$0B
                STA     VID_ATTR
                LDD     page
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                ADDB    #14
                LDA     #9
                JSR     at
                LDA     #$DB
                STA     VID_DATA
                LDA     #$07
                STA     VID_ATTR
@np             LDD     page
                JSR     exbit
                BITA    ,X
                BNE     @next
                LDD     page
                STD     WINSLOT
                STD     MUL_A           ; tag = page x $9E37 + salt
                LDD     #$9E37
                STD     MUL_B
                LDD     MUL_P+2
                ADDD    salt
                STD     tag
                LDA     phase
                CMPA    #3
                BHS     @dn
                LDD     tag
                ADDD    #WIN
                TFR     D,U
                LDA     phase
                CMPA    #1
                BNE     @v1
                JSR     wrup
                BRA     @st
@v1             JSR     vfup
                BRA     @st
@dn             LDD     tag
                ADDD    #WEND-2
                COMA
                COMB
                TFR     D,U
                LDA     phase
                CMPA    #3
                BNE     @v2
                JSR     wrdn
                BRA     @st
@v2             JSR     vfdn
@st             JSR     rstat
                TST     noesc
                BNE     @next
                JSR     OS_CHKKEY
                BEQ     @next
                CMPA    #K_ESC
                BNE     @next
                LDA     #1
                STA     stop
                RTS
@next           LDD     page
                ADDD    #1
                STD     page
                CMPD    #NPAGES
                BNE     @p
                RTS
phtab           FDB     s_ph1,s_ph2,s_ph3,s_ph4
s_ph1           FCN     "1/4  write          "
s_ph2           FCN     "2/4  read back      "
s_ph3           FCN     "3/4  write inverted "
s_ph4           FCN     "4/4  read back      "

* the window, upwards: U = the first word's value, +2 for each word after
wrup            LDX     #WIN
@l              STU     ,X++
                LEAU    2,U
                STU     ,X++
                LEAU    2,U
                STU     ,X++
                LEAU    2,U
                STU     ,X++
                LEAU    2,U
                CMPX    #WEND
                BNE     @l
                RTS
vfup            LDX     #WIN
@l              CMPU    ,X++
                BNE     @e
@c              LEAU    2,U
                CMPX    #WEND
                BNE     @l
                RTS
@e              LEAY    -2,X
                JSR     ramerr
                BRA     @c
* downwards: U = the last word's value, +2 for each word below
wrdn            LDX     #WEND
@l              STU     ,--X
                LEAU    2,U
                STU     ,--X
                LEAU    2,U
                STU     ,--X
                LEAU    2,U
                STU     ,--X
                LEAU    2,U
                CMPX    #WIN
                BNE     @l
                RTS
vfdn            LDX     #WEND
@l              CMPU    ,--X
                BNE     @e
@c              LEAU    2,U
                CMPX    #WIN
                BNE     @l
                RTS
@e              TFR     X,Y
                JSR     ramerr
                BRA     @c

* a word read wrong: Y = its address in the window, U = what was written
ramerr          PSHS    D,X,Y,U
                STU     want
                LDD     ,Y              ; read it again
                STD     got
                LDX     #errs
                JSR     inc16
                CMPD    want
                BNE     @hard
                LDX     #flaky
                JSR     inc16
                BRA     @show
@hard           LDA     got
                EORA    want
                ORA     badhi
                STA     badhi
                LDA     got+1
                EORA    want+1
                ORA     badlo
                STA     badlo
@show           LDA     nshown
                CMPA    #8
                BHS     @x
                INC     nshown
                ADDA    #16
                LDB     #4
                JSR     at
                LDA     #'$'            ; the physical address
                STA     VID_DATA
                LDD     page
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                TFR     B,A
                JSR     phex2
                LDB     page+1
                ANDB    #7
                LSLB
                LSLB
                LSLB
                LSLB
                LSLB
                STB     etmp
                LDD     4,S             ; Y from the stack (A B X Y U)
                SUBD    #WIN
                ORA     etmp
                JSR     phex4
                LDX     #s_wrote
                JSR     pr
                LDD     want
                JSR     phex4
                LDD     got
                CMPD    want
                BEQ     @fl
                LDX     #s_read
                JSR     pr
                LDD     got
                JSR     phex4
                BRA     @x
@fl             LDX     #s_flaky
                JSR     pr
@x              PULS    D,X,Y,U,PC
s_wrote         FCN     "  wrote $"
s_read          FCN     "  read $"
s_flaky         FCN     "  read wrong once, right when read again"

* the status lines
rstat           LDA     #8
                LDB     #14
                JSR     at
                LDD     page
                JSR     pdec5
                LDA     SYS_FRAME       ; seconds, from the 60 Hz frame count
                TFR     A,B
                SUBA    lastfr
                STB     lastfr
                ADDA    fsub
@t              CMPA    #60
                BLO     @u
                SUBA    #60
                LDX     #secs
                JSR     inc16
                BRA     @t
@u              STA     fsub
                LDA     #11
                LDB     #14
                JSR     at
                LDD     secs
                JSR     pdec5
                LDA     #12
                LDB     #14
                JSR     at
                LDD     errs
                JSR     pdec5
                LDA     #12
                LDB     #46
                JSR     at
                LDD     flaky
                JSR     pdec5
                LDA     #13
                LDB     #26
                JSR     at
                LDA     badhi
                JSR     phex2
                LDA     #13
                LDB     #43
                JSR     at
                LDA     badlo
                JMP     phex2

* D = page -> X = its byte in excl, A = its bit
exbit           PSHS    B
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LDX     #excl
                ABX
                PULS    B
                ANDB    #7
                LDA     #1
@l              TSTB
                BEQ     @d
                LSLA
                DECB
                BRA     @l
@d              RTS

* B = one of the program's slots -> D = the page to leave out of the test
codepg          TST     moved
                BEQ     @o
                PSHS    B
                LDD     #1023
                SUBB    ,S+
                SBCA    #0
                RTS
@o              LDX     #savemmu
                LSLB
                LDD     B,X
                RTS

* X = a slot's address: copy its 8 KB into the window and check the copy.
* C=1 if the copy is wrong.  Registers and the (on-chip) stack only.
copyp           PSHS    X
                LDY     #WIN
@c              LDD     ,X++
                STD     ,Y++
                CMPY    #WEND
                BNE     @c
                PULS    X
                LDY     #WIN
@v              LDD     ,X++
                CMPD    ,Y++
                BNE     @b
                CMPY    #WEND
                BNE     @v
                ANDCC   #$FE
                RTS
@b              ORCC    #1
                RTS

* Move the program's slots 0..NCODE-1 to pages 1023, 1022...: copy, check,
* then point the slot at the copy, which carries on running the same code.
* Nothing is written to memory between a copy and its switch.
reloc           CLRB
@s              PSHS    B
                LDD     #1023
                SUBB    ,S
                SBCA    #0
                STD     WINSLOT
                LDA     ,S
                LSLA
                LSLA
                LSLA
                LSLA
                LSLA
                CLRB
                TFR     D,X
                JSR     copyp
                BCS     @bad
                LDD     WINSLOT
                PSHS    D
                LDB     2,S
                LSLB
                LDX     #MMU
                ABX
                PULS    D
                STD     ,X
                PULS    B
                INCB
                CMPB    #NCODE
                BNE     @s
                LDA     #1
                STA     moved
                RTS
@bad            PULS    B               ; the slots already moved go back
@u              TSTB                    ; (their own pages are untouched)
                BEQ     @f
                DECB
                PSHS    B
                LSLB
                LDX     #savemmu
                LDD     B,X
                PSHS    D
                LDB     2,S
                LSLB
                LDX     #MMU
                ABX
                PULS    D
                STD     ,X
                PULS    B
                BRA     @u
@f              CLR     moved
                RTS

* and back: each slot's copy into its own page, then the slot back to it.
* C=1 if a copy failed (that slot stays on the borrowed page).
unreloc         CLRB
@s              PSHS    B
                LSLB
                LDX     #savemmu
                LDD     B,X
                STD     WINSLOT
                LDA     ,S
                LSLA
                LSLA
                LSLA
                LSLA
                LSLA
                CLRB
                TFR     D,X
                JSR     copyp
                BCS     @bad
                LDD     WINSLOT
                PSHS    D
                LDB     2,S
                LSLB
                LDX     #MMU
                ABX
                PULS    D
                STD     ,X
                PULS    B
                INCB
                CMPB    #NCODE
                BNE     @s
                ANDCC   #$FE
                RTS
@bad            PULS    B
                ORCC    #1
                RTS

t_main          FCN     "TANG09 DIAGNOSTICS"
t_joy           FCN     "JOYSTICKS                                                    Esc: menu"
t_ram           FCN     "RAM TEST: 8 MB SDRAM"
t_font          FCN     "TEXT: the font (characters $00-$FF) and the 16 x 16 colour pairs"

* ===========================================================================
* variables
* ===========================================================================
savectl         RMB     1
savemmu         RMB     16
sndon           RMB     1
dwid            RMB     1
dbuf            RMB     5
pr_r            RMB     1
pr_g            RMB     1
pr_b            RMB     1
jr              RMB     1
jc              RMB     1
jx              RMB     1
jy              RMB     1
jb              RMB     1
jt              RMB     1
jmn             RMB     1
jmx             RMB     1
vtp             RMB     2
vfp             RMB     2
fcol            RMB     1
fbstride        RMB     2
rx              RMB     2
ry              RMB     2
rw              RMB     2
rh              RMB     2
rc              RMB     1
ri              RMB     1
smode           RMB     1
sw              RMB     2
sh              RMB     2
scell           RMB     1
scol            RMB     1
ci              RMB     1
cj              RMB     1
pass            RMB     2
phase           RMB     1
page            RMB     2
tag             RMB     2
salt            RMB     2
errs            RMB     2
flaky           RMB     2
want            RMB     2
got             RMB     2
etmp            RMB     1
badhi           RMB     1
badlo           RMB     1
nshown          RMB     1
stop            RMB     1
noesc           RMB     1
moved           RMB     1
secs            RMB     2
fsub            RMB     1
lastfr          RMB     1
excl            RMB     128             ; a bit per page: 1 = leave it out
progend         EQU     *
NCODE           EQU     ((progend-1)>>13)+1     ; MMU slots the program is in

                END     start
