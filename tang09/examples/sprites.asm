* sprites.asm -- hardware sprites, joystick and keyboard
*
* Eight balls bounce around a 320 x 180 bitmap (4 x 4 pixels, so it fills the
* 1280 x 720 screen from 57 KB).  Ball 0 follows the right joystick (or
* gamepad 1); the arrow keys move it too.  Esc goes back to TangOS.

                INCLUDE "../include/tang09.inc"

NBALL           EQU     8
FB              EQU     $100000

                ORG     $1000
start           JSR     OS_CLS
* the ball pattern: a 16 x 16 disc, shaded, pattern 0
                LDD     #VR_PATTERN
                STD     VID_ADDR
                LDX     #ball
                LDY     #256
@pat            LDA     ,X+
                STA     VID_DATA
                LEAY    -1,Y
                BNE     @pat
* background: horizontal colour bars, 320 x 180 at 8 bpp, one blitter fill each
                CLR     bar
@bars           LDA     bar
                LDB     #10             ; 10 lines a bar
                MUL
                STD     MUL_A
                LDD     #320
                STD     MUL_B
                LDD     MUL_P+2
                STD     BLT_DST+1
                LDA     MUL_P+1
                ADDA    #FB>>16
                STA     BLT_DST
                LDD     #320
                STD     BLT_W
                STD     BLT_DSTRIDE
                LDD     #10
                STD     BLT_H
                LDA     bar
                ADDA    #232            ; the grey ramp
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                STA     BLT_CTRL
@bw             LDA     BLT_CTRL
                BMI     @bw
                INC     bar
                LDA     bar
                CMPA    #18
                BNE     @bars
                LDD     #320            ; the bitmap is 320 bytes a line
                STD     VID_STRIDE
* the balls: positions, speeds, colours (each sprite has its own copy of
* the pattern, so every ball can have a different colour: the pattern's
* pixel values are offset by the sprite's own palette slot)
                LDX     #balls
                LDB     #NBALL
                LDY     #0
@init           TFR     Y,D
                LSLB
                LSLB
                LSLB
                LSLB
                LSLB
                ADDB    #80
                CLRA
                STD     ,X              ; x
                TFR     Y,D
                LSLB
                LSLB
                LSLB
                LSLB
                ADDB    #60
                CLRA
                STD     2,X             ; y
                TFR     Y,D
                ANDB    #3
                INCB
                STB     4,X             ; dx
                TFR     Y,D
                ANDB    #1
                INCB
                STB     5,X             ; dy
                LEAX    6,X
                LEAY    1,Y
                CMPY    #NBALL
                BNE     @init
                LDA     #VM_TEXT+VM_BITMAP+VM_SPRITES+VM_8BPP+VM_320
                STA     VID_MODE
                LDA     #VC_AUTOATTR+VC_TRANSP
                STA     VID_CTRL
                LDA     #$0F
                JSR     OS_SETATTR
                LDX     #msg
                JSR     OS_PUTS

* --- the frame loop -----------------------------------------------------------
frame           LDA     SYS_FRAME       ; wait for the next frame
@w              CMPA    SYS_FRAME
                BEQ     @w
                JSR     OS_CHKKEY
                BEQ     @nokey
                CMPA    #K_ESC
                LBEQ    quit
                CMPA    #K_LEFT
                BNE     @k1
                LDD     balls
                SUBD    #8
                STD     balls
@k1             CMPA    #K_RIGHT
                BNE     @k2
                LDD     balls
                ADDD    #8
                STD     balls
@k2             CMPA    #K_UP
                BNE     @k3
                LDD     balls+2
                SUBD    #8
                STD     balls+2
@k3             CMPA    #K_DOWN
                BNE     @nokey
                LDD     balls+2
                ADDD    #8
                STD     balls+2
@nokey          LDA     JOY_STAT        ; ball 0 follows the stick, if there is one
                BEQ     @move
                LDB     JOY0_X          ; x = 32 + JOY0_X * 1248 / 256 (about x5)
                LDA     #5
                MUL
                STD     balls
                LDB     JOY0_Y
                LDA     #11             ; y = JOY0_Y * 704/256 (about x2.75)
                MUL
                LSRA
                RORB
                LSRA
                RORB
                STD     balls+2
* move the other balls, bouncing off the edges
@move           LDX     #balls+6
                LDB     #NBALL-1
@mb             PSHS    B
                LDB     4,X
                SEX
                ADDD    ,X
                STD     ,X
                CMPD    #0
                BGT     @x1
                NEG     4,X
@x1             CMPD    #1264
                BLT     @x2
                NEG     4,X
@x2             LDB     5,X
                SEX
                ADDD    2,X
                STD     2,X
                CMPD    #0
                BGT     @y1
                NEG     5,X
@y1             CMPD    #704
                BLT     @y2
                NEG     5,X
@y2             LEAX    6,X
                PULS    B
                DECB
                BNE     @mb
* write the sprite table: X+32, Y+32 (the hardware's offset), pattern 0
                LDD     #VR_SPRITE
                STD     VID_ADDR
                LDX     #balls
                LDB     #NBALL
@st             PSHS    B
                LDD     ,X
                ADDD    #32
                STA     VID_DATA
                STB     VID_DATA
                LDD     2,X
                ADDD    #32
                STA     VID_DATA
                STB     VID_DATA
                CLRA                    ; (not CLR VID_DATA: CLR reads first, and
                STA     VID_DATA        ;  a read moves VID_ADDR on too) pattern 0
                LDA     #SPR_ON+SPR_X2
                STA     VID_DATA
                CLRA
                STA     VID_DATA
                STA     VID_DATA
                LEAX    6,X
                PULS    B
                DECB
                BNE     @st
                LBRA    frame

quit            CLR     VID_MODE        ; sprites off before TangOS takes over
                LDD     #1280
                STD     VID_STRIDE
                JSR     OS_CLS
                RTS

msg             FCN     "  Sprites: arrows or the joystick move the first ball.  Esc to quit."
bar             RMB     1
balls           RMB     6*NBALL         ; x(2) y(2) dx dy

* 16 x 16, 0 = transparent; reds from the colour cube
ball            FCB     0,0,0,0,0,196,196,196,196,196,196,0,0,0,0,0
                FCB     0,0,0,196,196,203,203,203,203,203,196,196,196,0,0,0
                FCB     0,0,196,203,203,210,210,210,210,203,203,196,196,196,0,0
                FCB     0,196,203,210,217,224,224,217,210,210,203,203,196,196,196,0
                FCB     0,196,203,210,224,231,231,224,210,210,203,203,196,196,196,0
                FCB     196,203,210,217,224,231,231,224,217,210,203,203,196,196,160,160
                FCB     196,203,210,217,224,224,224,217,210,210,203,196,196,196,160,160
                FCB     196,203,210,210,217,217,217,210,210,203,203,196,196,160,160,160
                FCB     196,203,203,210,210,210,210,210,203,203,196,196,196,160,160,160
                FCB     196,196,203,203,203,203,203,203,203,196,196,196,160,160,160,160
                FCB     196,196,196,203,203,203,203,196,196,196,196,160,160,160,160,160
                FCB     0,196,196,196,196,196,196,196,196,196,160,160,160,160,124,0
                FCB     0,196,196,196,196,196,196,196,160,160,160,160,160,124,124,0
                FCB     0,0,196,160,160,160,160,160,160,160,160,160,124,124,0,0
                FCB     0,0,0,160,160,160,160,160,160,160,124,124,124,0,0,0
                FCB     0,0,0,0,0,124,124,124,124,124,124,0,0,0,0,0
                END     start
