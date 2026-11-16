* gfxdemo.asm -- 1280 x 720 in 256 colours, with text over it
*
* Shows the blitter filling rectangles, the CPU plotting pixels through an
* MMU window, the hardware multiplier, and the text layer on top of the
* bitmap with a see-through background.  Any key goes back to TangOS.

                INCLUDE "../include/tang09.inc"

FB              EQU     $100000         ; frame buffer 0 (PAGE_FB0)
WIN             EQU     $4000           ; MMU slot 2 is our window onto it
WINSLOT         EQU     MMU_SLOT2

                ORG     $1000
start           JSR     OS_CLS
* clear the frame buffer: one blitter fill
                LDA     #FB>>16
                STA     BLT_DST
                CLR     BLT_DST+1
                CLR     BLT_DST+2
                LDD     #1280
                STD     BLT_W
                STD     BLT_DSTRIDE
                LDD     #720
                STD     BLT_H
                LDA     #16             ; black from the cube
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                STA     BLT_CTRL
                JSR     bwait
* 216 cube colours as stripes, 5 x 300 pixels each, from x = 100, y = 120
                LDA     #16
                STA     colour
                LDD     #FB+120*1280+100
                STD     dst+1
                LDA     #(FB+120*1280+100)>>16
                STA     dst
@stripe         LDA     dst
                STA     BLT_DST
                LDD     dst+1
                STD     BLT_DST+1
                LDD     #5
                STD     BLT_W
                LDD     #300
                STD     BLT_H
                LDD     #1280
                STD     BLT_DSTRIDE
                LDA     colour
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                STA     BLT_CTRL
                JSR     bwait
                LDD     dst+1           ; next stripe 5 pixels right
                ADDD    #5
                STD     dst+1
                LDA     dst
                ADCA    #0
                STA     dst
                INC     colour
                LDA     colour
                CMPA    #232
                BNE     @stripe
* 24 greys as squares along the bottom
                LDA     #232
                STA     colour
                LDD     #FB+500*1280+100
                STD     dst+1
                LDA     #(FB+500*1280+100)>>16
                STA     dst
@grey           LDA     dst
                STA     BLT_DST
                LDD     dst+1
                STD     BLT_DST+1
                LDD     #40
                STD     BLT_W
                STD     BLT_H
                LDA     colour
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                STA     BLT_CTRL
                JSR     bwait
                LDD     dst+1
                ADDD    #45
                STD     dst+1
                LDA     dst
                ADCA    #0
                STA     dst
                INC     colour
                BNE     @grey
* a diagonal line in white, one pixel at a time through the MMU window
                LDD     #0
                STD     py
@line           LDD     py
                STD     MUL_A
                LDD     #1280
                STD     MUL_B
                LDD     MUL_P+2         ; y * 1280 + x (x = y + 280)
                ADDD    py
                STD     dst+1
                LDA     MUL_P+1
                ADCA    #0
                STA     dst
                LDD     dst+1
                ADDD    #280
                STD     dst+1
                LDA     dst
                ADCA    #FB>>16
                STA     dst
                JSR     plot
                LDD     py
                ADDD    #1
                STD     py
                CMPD    #720
                BNE     @line
* show it: bitmap on, text on top with a see-through background
                LDA     #VM_TEXT+VM_BITMAP+VM_8BPP+VM_1280
                STA     VID_MODE
                LDA     #VC_AUTOATTR+VC_TRANSP
                STA     VID_CTRL
                LDA     #$0F
                JSR     OS_SETATTR
                LDA     #2
                LDB     #4
                JSR     OS_SETCUR
                LDX     #msg
                JSR     OS_PUTS
                JSR     OS_GETC
                JSR     OS_CLS
                RTS                     ; TangOS puts text mode back

* plot colour 15 at the SDRAM address in dst (3 bytes)
plot            LDD     dst             ; page = address >> 13
                LSRA                    ; (D = address bits 23-8)
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                STD     WINSLOT         ; bits 23-13
                LDD     dst+1
                ANDA    #$1F
                ADDD    #WIN
                TFR     D,X
                LDA     #15
                STA     ,X
                RTS

bwait           LDA     BLT_CTRL
                BMI     bwait
                RTS

msg             FCN     "Tang09: 1280 x 720, 256 colours from 16.7 million.  Text on top.  Press a key."
colour          RMB     1
dst             RMB     3
py              RMB     2
                END     start
