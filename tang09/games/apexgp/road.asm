* =============================================================================
* road.asm -- a picture, into the frame buffer <back:
*   the sky (a fill), the mountains (one copy from the panorama), the road (a
*   copy a row from the templates), the cars and signs far to near (keyed
*   copies), the player's car or its explosion
* =============================================================================

STRIPE          EQU     $10             ; the kerbs' stripes: 16 units each
CHKLEN          EQU     24              ; the start line's chequers: 24 units deep

render          LDA     <back
                STA     <fb
* the sky above the mountains
                STA     BLT_DST
                LDD     #0
                STD     BLT_DST+1
                LDD     #320*PANY
                STD     BLT_W
                LDD     #1
                STD     BLT_H
                LDA     #SKY0
                STA     BLT_FILL
                LDA     #BLT_FILLOP
                JSR     blitgo
* the mountains: column bgx/64 of the panorama, from the copy that is aligned
                LDD     <bgx
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                ANDA    #3
                STD     <tmp            ; 0-1023
                ANDB    #3
                LDA     #3
                MUL
                LDX     #PANOTAB
                ABX
                LDD     <tmp
                ANDB    #$FC
                ADDD    1,X
                STD     BLT_SRC+1
                LDA     ,X
                ADCA    #0
                STA     BLT_SRC
                LDA     <fb
                STA     BLT_DST
                LDD     #PANY*320
                STD     BLT_DST+1
                LDD     #320
                STD     BLT_W
                STD     BLT_DSTRIDE
                LDD     #PANH
                STD     BLT_H
                LDD     #PANW
                STD     BLT_SSTRIDE
                LDA     #BLT_COPY
                JSR     blitgo
                LDA     <state
                BNE     @nologo
                LDX     #LOGOIMG
                LDD     #160-LOGOW/2
                STD     <osx
                LDD     #12
                STD     <otop
                JSR     blitimg
@nologo         JSR     road
                JSR     objects
* the player's car, or what is left of it
                LDA     <crash
                BEQ     @car
                LDA     #100
                SUBA    <crash
                LSRA
                LSRA
                LSRA
                CMPA    #8
                BHS     @done
                LDB     #5
                MUL
                LDX     #BOOMIMG
                ABX
                LDD     #112
                STD     <osx
                LDD     #108
                STD     <otop
                JMP     blitimg
@car            CLR     <cnt            ; the frame: straight, left, right
                LDA     <steer
                CMPA    #-40
                BGE     @c1
                LDA     #2
                STA     <cnt
@c1             CMPA    #40
                BLE     @c2
                LDA     #4
                STA     <cnt
@c2             LDD     <spd            ; the tyres turn
                BEQ     @c3
                LDA     <ppos+1
                ANDA    #8
                BEQ     @c3
                INC     <cnt
@c3             LDB     <cnt
                LDA     #5
                MUL
                LDX     #PLAYIMG
                ABX
                LDD     #124
                STD     <osx
                LDD     #140
                STD     <otop
                TST     <offroad        ; shaken about on the grass
                BEQ     @c4
                LDD     <spd
                BEQ     @c4
                LDA     <vbcnt
                ANDA    #2
                BEQ     @c4
                LDD     #139
                STD     <otop
@c4             JMP     blitimg
@done           RTS

* --- the road, from the foot (dy 108) up to the horizon (dy 1) ---------------------
road            CLR     <rx
                CLR     <rx+1
                CLR     <rx+2
                LDD     #0
                STD     <rdx
                LDD     #320
                STD     BLT_W
                LDD     #1
                STD     BLT_H
                LDA     #NR
                STA     <dy
@row            LDB     <dy             ; Y = dy x 2, for the word tables
                CLRA
                LSLB
                ROLA
                TFR     D,Y
* where on the track this row is, and the bend there
                LDD     ZRT,Y
                ADDD    <ppos
                ANDA    #$7F
                STD     <tp
                LSLB
                ROLA
                TFR     A,B
                LDX     #CURV
                ABX
                LDB     ,X
                SEX
                STD     <cv
* which template: the start line's chequers, or the stripes' phase
                LDD     <tp
                CMPD    #CHKLEN
                BHS     @str
                ANDB    #8
                LSRB
                LSRB
                LSRB
                ADDB    #2
                BRA     @set
@str            LDB     <tp+1
                ANDB    #STRIPE
                BEQ     @set
                LDB     #1
@set            STB     <setidx
* the player's place across moves the road the other way, by the row's scale
                LDD     SCT,Y
                STD     MUL_B
                LDD     <px
                BPL     @pp
                COMA
                COMB
                ADDD    #1
                STD     MUL_A
                LDD     MUL_P
                COMA
                COMB
                ADDD    #1
                BRA     @ps
@pp             STD     MUL_A
                LDD     MUL_P
@ps             STD     <pshift
                LDD     <rx
                ADDD    #160
                SUBD    <pshift
                STD     <cen
                STD     CENT,Y
* the template's column: 640 - (cen AND NOT 3), kept to the template
                ANDB    #$FC
                STD     <tmp
                LDD     #640
                SUBD    <tmp
                BGE     @c1
                LDD     #0
                BRA     @c2
@c1             CMPD    #960
                BLE     @c2
                LDD     #960
@c2             STD     <tmp
                LDA     <setidx
                LSLA
                LSLA
                LDB     <cen+1
                ANDB    #3
                STB     <tmp+2
                ADDA    <tmp+2
                LSLA
                LDX     #IDXOFF
                LDD     A,X
                ADDD    <tmp
                STD     <tmp
                LDB     <dy
                LDA     #3
                MUL
                LDX     #RADR
                LEAX    D,X
                LDD     1,X
                ADDD    <tmp
                STD     BLT_SRC+1
                LDA     ,X
                ADCA    #0
                STA     BLT_SRC
                LDB     <dy
                ADDB    #HY
                CLRA
                LSLB
                ROLA
                LDX     #ROWOFF
                LDD     D,X
                STD     BLT_DST+1
                LDA     <fb
                STA     BLT_DST
                LDA     #BLT_COPY
                JSR     blitgo
* the bend: the slope grows by the curve, the middle by the slope
                LDD     <rdx
                ADDD    <cv
                STD     <rdx
                LDD     <rx+1
                ADDD    <rdx
                STD     <rx+1
                LDA     <rdx
                BMI     @neg
                LDA     <rx
                ADCA    #0
                BRA     @st
@neg            LDA     <rx
                ADCA    #$FF
@st             STA     <rx
                DEC     <dy
                LBNE    @row
                RTS

* --- the other cars and the signs ----------------------------------------------------
* gathered into OBJS, the farthest first, then drawn
objects         CLR     <nobj
                LDU     #RIV
                LDA     #NRIV
                STA     <cnt
@riv            TST     R_ON,U
                BEQ     @rn
                LDD     R_D,U
                BMI     @rn
                CMPD    #8100
                BHS     @rn
                STD     <od
                LDA     R_TYPE,U
                STA     <otype
                LDD     R_X,U
                STD     <ox
                JSR     addobj
@rn             LEAU    16,U
                DEC     <cnt
                BNE     @riv
                LDU     #SIGNS
                LDY     #NSIGN
@sg             LDD     ,U
                SUBD    <ppos
                ANDA    #$7F
                CMPD    #8100
                BHS     @sn
                STD     <od
                LDA     2,U
                STA     <otype
                LDD     3,U
                STD     <ox
                JSR     addobj
@sn             LEAU    5,U
                LEAY    -1,Y
                BNE     @sg
* draw them
                LDU     #OBJS
@dr             TST     <nobj
                BEQ     @x
                LDD     ,U
                STD     <od
                LDA     2,U
                STA     <otype
                LDD     3,U
                STD     <ox
                PSHS    U
                JSR     drawobj
                PULS    U
                LEAU    6,U
                DEC     <nobj
                BRA     @dr
@x              RTS

* od, otype, ox into OBJS, kept in order of d, largest first
addobj          LDA     <nobj
                CMPA    #MAXOBJ
                BHS     @x
                LDB     #6
                MUL
                LDX     #OBJS
                LEAX    D,X
@mv             CMPX    #OBJS
                BEQ     @put
                LDD     -6,X
                CMPD    <od
                BHS     @put
                STD     ,X
                LDD     -4,X
                STD     2,X
                LDA     -2,X
                STA     4,X
                LEAX    -6,X
                BRA     @mv
@put            LDD     <od
                STD     ,X
                LDA     <otype
                STA     2,X
                LDD     <ox
                STD     3,X
                INC     <nobj
@x              RTS

* one car or sign: od units ahead of the player's car, ox across, otype
drawobj         LDD     <od
                ADDD    #ZCAR
                CMPD    #2048
                BHS     @far
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LDX     #DYA
                BRA     @g
@far            LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LSRA
                RORB
                LDX     #DYB
@g              ABX
                LDB     ,X
                BEQ     @x
                STB     <dy
                LDX     #SIZT
                ABX
                LDB     ,X
                PSHS    B
                LDA     <otype
                LDB     #NSIZE
                MUL
                ADDB    ,S+
                ADCA    #0
                STD     <tmp
                LSLB
                ROLA
                LSLB
                ROLA
                ADDD    <tmp
                LDX     #IMGTAB
                LEAX    D,X
* across: the road's middle on that row, plus ox at the row's scale
                LDB     <dy
                CLRA
                LSLB
                ROLA
                TFR     D,Y
                LDD     SCT,Y
                STD     MUL_B
                LDD     <ox
                BPL     @pp
                COMA
                COMB
                ADDD    #1
                STD     MUL_A
                LDD     MUL_P
                COMA
                COMB
                ADDD    #1
                BRA     @ps
@pp             STD     MUL_A
                LDD     MUL_P
@ps             ADDD    CENT,Y
                STD     <osx
                LDB     3,X             ; less half its width
                LSRB
                CLRA
                STD     <tmp
                LDD     <osx
                SUBD    <tmp
                STD     <osx
* down: its foot on the row
                LDB     <dy
                ADDB    #HY+1
                CLRA
                SUBB    4,X
                SBCA    #0
                STD     <otop
                JMP     blitimg
@x              RTS

* --- a picture (X: address 3, w, h) at osx, otop, clipped to the screen, keyed --------
blitimg         LDA     ,X
                STA     <osrc
                LDD     1,X
                STD     <osrc+1
                LDA     3,X
                STA     <ow
                STA     <tmp2+1         ; the picture's own width (its stride)
                CLR     <tmp2
                LDA     4,X
                STA     <oh
* left
                LDD     <osx
                BPL     @l1
                COMA
                COMB
                ADDD    #1              ; columns off the left
                CMPD    <tmp2
                LBHS    @x
                PSHS    B
                LDA     <ow
                SUBA    ,S
                STA     <ow
                PULS    B
                CLRA
                ADDD    <osrc+1
                STD     <osrc+1
                LDA     <osrc
                ADCA    #0
                STA     <osrc
                LDD     #0
                STD     <osx
* right
@l1             LDD     <osx
                CMPD    #320
                LBGE    @x
                LDB     <ow
                CLRA
                ADDD    <osx
                SUBD    #320
                BLE     @t
                PSHS    B
                LDA     <ow
                SUBA    ,S+
                STA     <ow
* top
@t              LDD     <otop
                BPL     @t1
                COMA
                COMB
                ADDD    #1              ; rows off the top
                CMPB    <oh
                LBHS    @x
                PSHS    B
                LDA     <oh
                SUBA    ,S
                STA     <oh
                PULS    A               ; src += rows x stride
                LDB     <tmp2+1
                MUL
                ADDD    <osrc+1
                STD     <osrc+1
                LDA     <osrc
                ADCA    #0
                STA     <osrc
                LDD     #0
                STD     <otop
@t1             LDD     <otop
                CMPD    #180
                BGE     @x
                LDB     <oh
                CLRA
                ADDD    <otop
                SUBD    #180
                BLE     @go
                PSHS    B
                LDA     <oh
                SUBA    ,S+
                STA     <oh
@go             LDA     <osrc
                STA     BLT_SRC
                LDD     <osrc+1
                STD     BLT_SRC+1
                LDD     <otop
                LSLB
                ROLA
                LDX     #ROWOFF
                LDD     D,X
                ADDD    <osx
                STD     BLT_DST+1
                LDA     <fb
                STA     BLT_DST
                LDB     <ow
                CLRA
                STD     BLT_W
                LDB     <oh
                STD     BLT_H
                LDD     <tmp2
                STD     BLT_SSTRIDE
                LDD     #320
                STD     BLT_DSTRIDE
                CLRA
                STA     BLT_FILL        ; the transparent colour
                LDA     #BLT_KEYED
                JMP     blitgo
@x              RTS
