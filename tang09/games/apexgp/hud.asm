* =============================================================================
* hud.asm -- the text layer (80 x 45 cells of 16 x 16, see-through), the
* sound, the hall of fame
* =============================================================================

QL1             EQU     64              ; a lap under this (s) is pole; 3 s a place after

C_WHITE         EQU     $01
C_YEL           EQU     $02
C_RED           EQU     $03
C_CYAN          EQU     $04
C_GREEN         EQU     $05
C_ORANGE        EQU     $06
C_GREY          EQU     $0B

* --- text ------------------------------------------------------------------------------
* A = row, B = column: where the next characters go
at              PSHS    B
                LDB     #160
                MUL
                ADDB    ,S+
                ADCA    #0
                STD     VID_ADDR
                RTS
* A = colour (on see-through)
ink             STA     VID_ATTR
                RTS
* X = string, 0-terminated
puts            LDA     ,X+
                BEQ     @x
                STA     VID_DATA
                BRA     puts
@x              RTS
* A = 0-255, three places, spaces in front
putd3           LDB     #' '
                STB     <tmp2+2
                LDB     #100
                BSR     @dig
                LDB     #10
                BSR     @dig
                ADDA    #'0'
                STA     VID_DATA
                RTS
@dig            CLR     <tmp2+3
@l              PSHS    B
                CMPA    ,S+
                BLO     @o
                PSHS    B
                SUBA    ,S+
                INC     <tmp2+3
                BRA     @l
@o              LDB     <tmp2+3
                BNE     @n
                LDB     <tmp2+2
                STB     VID_DATA
                RTS
@n              ADDB    #'0'
                STB     VID_DATA
                LDB     #'0'
                STB     <tmp2+2         ; zeros from now on
                RTS
* A = 0-99, two places with a leading zero
putd2           LDB     #'0'
@l              CMPA    #10
                BLO     @o
                SUBA    #10
                INCB
                BRA     @l
@o              STB     VID_DATA
                ADDA    #'0'
                STA     VID_DATA
                RTS
* X = 3 bytes of BCD: six digits
putbcd          LDB     #3
@l              LDA     ,X
                LSRA
                LSRA
                LSRA
                LSRA
                ADDA    #'0'
                STA     VID_DATA
                LDA     ,X+
                ANDA    #$0F
                ADDA    #'0'
                STA     VID_DATA
                DECB
                BNE     @l
                RTS

* the whole text layer blank
txtclr          LDD     #0
                STD     VID_ADDR
                CLRA
                STA     VID_ATTR
                LDX     #45*160
                LDA     #' '
@l              STA     VID_DATA
                LEAX    -1,X
                BNE     @l
                RTS

* the title's panel: rows 14-26 dark blue
band            LDA     #14
@r              PSHS    A
                CLRB
                JSR     at
                LDA     #$80
                STA     VID_ATTR
                LDB     #80
                JSR     spaces
                PULS    A
                INCA
                CMPA    #27
                BLO     @r
                RTS

* X = message, Y = second line (or 0), D = frames
setmsg          STX     <msg
                STY     <msg2
                STD     <msgt
                RTS

* A = row: X's string in the middle of it, the rest blank (X = 0: all blank)
centre          PSHS    X
                CLRB
                JSR     at
                PULS    X
                CLRB
                CMPX    #0
                BEQ     @go
                PSHS    X
@n              TST     ,X+
                BEQ     @m
                INCB
                BRA     @n
@m              PULS    X
@go             STB     <tmp2           ; its length
                LDA     #80
                SUBA    <tmp2
                LSRA
                STA     <tmp2+1         ; spaces before it
                TFR     A,B
                BSR     spaces
                CMPX    #0
                BEQ     @t
                JSR     puts
@t              LDA     #80
                SUBA    <tmp2
                SUBA    <tmp2+1
                TFR     A,B
* B spaces
spaces          LDA     #' '
@s              TSTB
                BEQ     @x
                STA     VID_DATA
                DECB
                BRA     @s
@x              RTS

* D = 0-999: three places, a space in front of a number under 100
putk            CLR     <tmp2+3
@h              CMPD    #100
                BLO     @o
                SUBD    #100
                INC     <tmp2+3
                BRA     @h
@o              TFR     B,A
                LDB     <tmp2+3
                BEQ     @sp
                ADDB    #'0'
                STB     VID_DATA
                JMP     putd2
@sp             JMP     putd3x
* A = 0-99 as two places, a space for a leading zero
putd3x          LDB     #' '
                STB     VID_DATA
                CMPA    #10
                LBHS    putd2
                STB     VID_DATA
                ADDA    #'0'
                STA     VID_DATA
                RTS

* --- what the text layer shows each picture -----------------------------------------------
hud             LDA     <state
                CMPA    #ST_ENTRY
                LBEQ    entryhud
* the scores, always
                LDA     #1
                LDB     #2
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_top
                JSR     puts
                LDA     #C_WHITE
                JSR     ink
                LDX     #top
                JSR     putbcd
                LDA     #1
                LDB     #54
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_score
                JSR     puts
                LDA     #C_WHITE
                JSR     ink
                LDX     #score
                JSR     putbcd
                LDA     <state
                LBEQ    titlehud
* the time, the lap, the speed, the gear
                LDA     #1
                LDB     #33
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_time
                JSR     puts
                LDA     #C_WHITE
                LDB     <tleft
                CMPB    #10
                BHI     @tc
                LDA     <vbcnt          ; the last seconds flash red
                ANDA    #16
                BEQ     @tw
                LDA     #C_RED
                BRA     @tc
@tw             LDA     #C_WHITE
@tc             JSR     ink
                LDA     <tleft
                JSR     putd3
                LDA     #3
                LDB     #2
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_lap
                JSR     puts
                LDA     #C_WHITE
                JSR     ink
                LDA     <lapmin
                ADDA    #'0'
                STA     VID_DATA
                LDA     #$27            ; '
                STA     VID_DATA
                LDA     <lapsec
                JSR     putd2
                LDA     #$22            ; "
                STA     VID_DATA
                LDX     #hund           ; hundredths
                LDB     <lapfr
                LDA     B,X
                JSR     putd2
                LDA     #3
                LDB     #54
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_speed
                JSR     puts
                LDA     #C_WHITE
                JSR     ink
                LDD     <kmh
                JSR     putk
@k2             LDX     #s_km
                JSR     puts
                LDA     #C_GREEN
                LDX     #s_lo
                TST     <gear
                BEQ     @g
                LDA     #C_ORANGE
                LDX     #s_hi
@g              JSR     ink
                JSR     puts
* the race: place and lap
                LDA     <state
                CMPA    #ST_RACE
                BLO     @nr
                CMPA    #ST_FIN
                BHI     @nr
                JSR     racepos_c
                LDA     #5
                LDB     #2
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_pos
                JSR     puts
                LDA     #C_WHITE
                JSR     ink
                LDA     <racepos
                ADDA    #'0'
                STA     VID_DATA
                LDA     #5
                LDB     #54
                JSR     at
                LDA     #C_YEL
                JSR     ink
                LDX     #s_lapn
                JSR     puts
                LDA     #C_WHITE
                JSR     ink
                LDA     <ncross
                INCA
                CMPA    #NLAPS
                BLS     @l1
                LDA     #NLAPS
@l1             ADDA    #'0'
                STA     VID_DATA
                LDA     #'/'
                STA     VID_DATA
                LDA     #'0'+NLAPS
                STA     VID_DATA
@nr             JSR     msgs
* the start lights
                LDA     #13
                LDB     #32
                JSR     at
                TST     <lamps
                BNE     @l0
                LDB     #16
                JMP     spaces
@l0             CLRB
@lp             LDA     #C_GREEN
                PSHS    B
                LDB     <lamps
                CMPB    #5
                PULS    B
                BEQ     @ld
                LDA     #C_GREY
                CMPB    <lamps
                BHS     @ld
                LDA     #C_RED
@ld             JSR     ink
                LDA     #$DB
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                LDA     #' '
                STA     VID_DATA
                INCB
                CMPB    #4
                BLO     @lp
                RTS

* the message lines
msgs            LDA     #C_YEL
                JSR     ink
                LDX     <msg
                LDA     #9
                JSR     centre
                LDA     #C_WHITE
                JSR     ink
                LDX     <msg2
                LDA     #11
                JMP     centre

* the title: press start, the keys, by turns the hall of fame
titlehud        TST     <hiview
                BNE     @hof
                LDA     #$80+C_WHITE
                JSR     ink
                LDX     #t_push
                LDA     <vbcnt
                ANDA    #32
                BNE     @p
                LDX     #0
@p              LDA     #15
                JSR     centre
                LDA     #$80+C_CYAN
                JSR     ink
                LDX     #t_keys1
                LDA     #19
                JSR     centre
                LDX     #t_keys2
                LDA     #21
                JSR     centre
                LDX     #t_keys3
                LDA     #23
                JSR     centre
                LDA     #$87
                JSR     ink
                LDX     #t_copy
                LDA     #25
                JMP     centre
@hof            LDA     #$80+C_YEL
                JSR     ink
                LDX     #t_best
                LDA     #15
                JSR     centre
                CLR     <cnt
@e              LDA     <cnt
                LSLA
                ADDA    #18
                LDB     #31
                JSR     at
                LDA     #$80+C_WHITE
                JSR     ink
                LDA     <cnt
                ADDA    #'1'
                STA     VID_DATA
                LDA     #' '
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                LDB     <cnt
                LDA     #6
                MUL
                LDX     #HISC
                ABX
                JSR     putbcd
                LDA     #' '
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                LDA     #$80+C_CYAN
                JSR     ink
                LDB     #3
@i              LDA     ,X+
                STA     VID_DATA
                DECB
                BNE     @i
                INC     <cnt
                LDA     <cnt
                CMPA    #5
                BLO     @e
                RTS

* --- the sound ---------------------------------------------------------------------------
* each step: the engine on voices 0 and 1, the tyres on 2, the grass on 3,
* unless a script is playing on that voice
sound           LDA     <state
                BEQ     @mute
                CMPA    #ST_ENTRY
                BEQ     @mute
                TST     <crash
                BNE     @mute
                LDD     <kmh            ; the engine: its note from the revs in the gear
                LSRA
                RORB
                TST     <gear
                BNE     @hi
                LDA     #10
                MUL
                ADDD    #100
                BRA     @f
@hi             LDA     #5
                MUL
                ADDD    #120
@f              STD     SND_V0
                LSRA
                RORB
                ADDD    #3
                TST     <v1n
                BNE     @v1
                STD     SND_V1
                LDD     #70*256+$40     ; volume 70, square a quarter on
                STD     SND_V1+2
@v1             LDA     #WAVE_SAW
                STA     SND_V0+3
                LDA     #95
                LDB     <ctl
                BITB    #K_ACC
                BEQ     @v
                LDA     #140
@v              STA     SND_V0+2
                BRA     @tyre
@mute           CLRA
                STA     SND_V0+2
                TST     <v1n
                BNE     @tyre
                STA     SND_V1+2
* the tyres squeal in a hard bend or under hard braking
@tyre           TST     <v2n
                BNE     @grass
                CLRA
                TST     <crash
                BNE     @t0
                TST     <offroad
                BNE     @t0
                LDB     <state
                BEQ     @t0
                LDB     <drift
                CMPB    #20
                BHS     @t1
                LDB     <ctl
                BITB    #K_BRK
                BEQ     @t0
                LDD     <kmh
                CMPD    #90
                BLO     @t0x
@t1             LDA     <vbcnt
                ANDA    #7
                LDB     #48
                MUL
                ADDD    #1700
                STD     SND_V2
                LDA     #WAVE_TRI
                STA     SND_V2+3
                LDA     #70
@t0             STA     SND_V2+2
                BRA     @grass
@t0x            CLRA
                STA     SND_V2+2
* the grass rumbles
@grass          TST     <v3n
                BNE     @scr
                CLRA
                TST     <offroad
                BEQ     @g0
                LDB     <state
                BEQ     @g0
                LDD     <kmh
                CMPD    #5
                BLO     @g0x
                LDX     #500
                LDA     <vbcnt
                ANDA    #4
                BEQ     @g1
                LDX     #800
@g1             STX     SND_V3
                LDA     #WAVE_NOISE
                STA     SND_V3+3
                LDA     #80
@g0             STA     SND_V3+2
                BRA     @scr
@g0x            CLRA
                STA     SND_V3+2
* the scripts
@scr            LDU     #SND_V1
                LDY     #v1p
                BSR     voice
                LDU     #SND_V2
                LDY     #v2p
                BSR     voice
                LDU     #SND_V3
                LDY     #v3p
* a script on voice U, its pointer and count at Y: steps of FREQ (2), volume,
* wave, frames; FREQ $FFFF ends it
voice           LDA     2,Y
                BEQ     @x
                DECA
                STA     2,Y
                BNE     @x
                LDX     ,Y
                LDD     ,X
                CMPD    #$FFFF
                BEQ     @end
                STD     ,U
                LDD     2,X
                STD     2,U
                LDA     4,X
                STA     2,Y
                LEAX    5,X
                STX     ,Y
@x              RTS
@end            CLRA
                STA     2,U
                STA     2,Y
                RTS

sfx1            STX     <v1p
                LDA     #1
                STA     <v1n
                RTS
sfx2            STX     <v2p
                LDA     #1
                STA     <v2n
                RTS
sfx3            STX     <v3p
                LDA     #1
                STA     <v3n
                RTS
* X = two scripts: voices 1 and 2
jingle          PSHS    X
                LDX     ,X
                BSR     sfx1
                PULS    X
                LDX     2,X
                BRA     sfx2

* --- the hall of fame ------------------------------------------------------------------
hiload          LDX     #hidef
                LDU     #HISC
                LDB     #30
@c              LDA     ,X+
                STA     ,U+
                DECB
                BNE     @c
                LDX     #hiname
                JSR     OS_FOPEN
                BCS     @top
                LDX     #HIBUF
                LDY     #32
                JSR     OS_FREAD
                JSR     OS_FCLOSE
                CMPY    #32
                BNE     @top
                LDD     HIBUF
                CMPD    #'A'*256+'G'
                BNE     @top
                LDX     #HIBUF+2
                LDU     #HISC
                LDB     #30
@d              LDA     ,X+
                STA     ,U+
                DECB
                BNE     @d
@top            LDD     HISC
                STD     <top
                LDA     HISC+2
                STA     <top+2
                RTS

hisave          LDD     #'A'*256+'G'
                STD     HIBUF
                LDX     #HISC
                LDU     #HIBUF+2
                LDB     #30
@c              LDA     ,X+
                STA     ,U+
                DECB
                BNE     @c
                LDX     #hiname
                JSR     OS_FCREATE
                BCS     @x
                LDX     #HIBUF
                LDY     #32
                JSR     OS_FWRITE
                JSR     OS_FCLOSE
@x              RTS

* the score into the hall of fame? C = 1: yes, the entry made (letters to come)
hicheck         CLR     <hpos
                LDX     #HISC
@e              LDD     <score
                CMPD    ,X
                BHI     @in
                BLO     @n
                LDA     <score+2
                CMPA    2,X
                BHI     @in
@n              LEAX    6,X
                INC     <hpos
                LDA     <hpos
                CMPA    #5
                BLO     @e
                CLRA                    ; C = 0
                RTS
@in             LDU     #HISC+24        ; the ones below move down
                PSHS    X
@m              CMPU    ,S
                BLS     @put
                LDD     -6,U
                STD     ,U
                LDD     -4,U
                STD     2,U
                LDD     -2,U
                STD     4,U
                LEAU    -6,U
                BRA     @m
@put            PULS    X
                LDD     <score
                STD     ,X
                LDA     <score+2
                STA     2,X
                LDD     #'A'*256+' '
                STD     3,X
                LDA     #' '
                STA     5,X
                CLR     <hlet
                ORCC    #1
                RTS

* the letters: left and right change it, fire / space / ENTER takes it
do_entry        LDA     <hlet
                LDB     <hpos
                PSHS    A
                LDA     #6
                MUL
                ADDB    ,S+
                ADDB    #3
                LDX     #HISC
                ABX                     ; X = the letter
                LDA     <newk
                BITA    #K_L
                BEQ     @r
                LDA     ,X
                JSR     letdn
                STA     ,X
@r              LDA     <newk
                BITA    #K_R
                BEQ     @t
                LDA     ,X
                JSR     letup
                STA     ,X
@t              LDA     <newk
                BITA    #K_START+K_GEAR
                BEQ     @w
                LDX     #s_tick
                JSR     sfx2
                INC     <hlet
                LDA     <hlet
                CMPA    #3
                BHS     @done
@w              LDD     <stimer         ; a minute at most
                CMPD    #3600
                BLO     @x
@done           JSR     hisave
                JSR     txtclr
                LDA     #1
                STA     <hiview
                JMP     title
@x              RTS

letters         FCC     "ABCDEFGHIJKLMNOPQRSTUVWXYZ ."
NLET            EQU     28
letup           PSHS    X
                LDX     #letters
@f              CMPA    ,X+
                BNE     @f
                CMPX    #letters+NLET
                BLO     @o
                LDX     #letters
@o              LDA     ,X
                PULS    X,PC
letdn           PSHS    X
                LDX     #letters
@f              CMPA    ,X+
                BNE     @f
                LEAX    -2,X
                CMPX    #letters
                BHS     @o
                LDX     #letters+NLET-1
@o              LDA     ,X
                PULS    X,PC

entryhud        LDA     #C_YEL
                JSR     ink
                LDX     #e_1
                LDA     #8
                JSR     centre
                LDA     #C_WHITE
                JSR     ink
                LDX     #e_2
                LDA     #11
                JSR     centre
                CLR     <cnt
@e              LDA     <cnt
                LSLA
                ADDA    #16
                LDB     #31
                JSR     at
                LDA     #C_WHITE
                JSR     ink
                LDA     <cnt
                ADDA    #'1'
                STA     VID_DATA
                LDA     #' '
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                LDB     <cnt
                LDA     #6
                MUL
                LDX     #HISC
                ABX
                JSR     putbcd
                LDA     #' '
                STA     VID_DATA
                STA     VID_DATA
                STA     VID_DATA
                CLRB
@i              LDA     #C_CYAN
                PSHS    B
                LDB     <cnt
                CMPB    <hpos
                PULS    B
                BNE     @c
                CMPB    <hlet
                BNE     @c
                LDA     <vbcnt          ; the letter being chosen flashes
                ANDA    #16
                BEQ     @c0
                LDA     #C_YEL
                BRA     @c
@c0             LDA     #C_RED
@c              JSR     ink
                LDA     ,X+
                STA     VID_DATA
                INCB
                CMPB    #3
                BLO     @i
                INC     <cnt
                LDA     <cnt
                CMPA    #5
                BLO     @e
                RTS

HIBUF           EQU     $03A0           ; 32 bytes: 'AG' and the five entries
hiname          FCN     "APEXGP.HI"
hidef           FCB     $03,$00,$00,'A','P','X'
                FCB     $02,$50,$00,'T','A','N'
                FCB     $02,$00,$00,'N','A','N'
                FCB     $01,$50,$00,'O','6','8'
                FCB     $01,$00,$00,'G','P','9'

* --- the words ---------------------------------------------------------------------------
s_top           FCN     "TOP "
s_score         FCN     "SCORE "
s_time          FCN     "TIME "
s_lap           FCN     "LAP "
s_speed         FCN     "SPEED "
s_km            FCN     " KM  "
s_lo            FCN     "LO"
s_hi            FCN     "HI"
s_pos           FCN     "POS "
s_lapn          FCN     "LAP   "
m_qual          FCN     "QUALIFYING LAP"
m_qual2         FCN     "ONE LAP AGAINST THE CLOCK FOR YOUR PLACE ON THE GRID"
m_go            FCN     "GO !"
m_place         FCN     "GRID PLACE 0"
m_placeb        FCN     "NOW FOR THE RACE: FOUR LAPS"
m_notq          FCN     "NOT QUALIFIED"
m_race          FCN     "THE RACE - WAIT FOR THE GREEN"
m_ext           FCN     "MORE TIME !"
m_fin           FCN     "CHEQUERED FLAG !"
m_fin2          FCN     "200 POINTS FOR EVERY SECOND LEFT"
m_tup           FCN     "TIME IS UP"
m_over          FCN     "GAME OVER"
t_push          FCN     "PRESS ENTER, SPACE OR FIRE TO RACE"
t_keys1         FCN     "LEFT / RIGHT  STEER       UP or Z  ACCELERATE"
t_keys2         FCN     "DOWN or X  BRAKE          SPACE  GEAR LO / HI"
t_keys3         FCN     "JOYSTICK: STEER, FIRE TO GO, UP HI GEAR, DOWN LO"
t_copy          FCN     "APEX GP FOR THE TANG09     ESC QUITS"
t_best          FCN     "BEST DRIVERS"
e_1             FCN     "A PLACE AMONG THE BEST DRIVERS !"
e_2             FCN     "LEFT / RIGHT A LETTER, SPACE OR FIRE TAKES IT"
* the lap clock's frames as hundredths
hund            FCB     0,1,3,5,6,8,10,11,13,15,16,18,20,21,23,25,26,28,30,31
                FCB     33,35,36,38,40,41,43,45,46,48,50,51,53,55,56,58,60,61,63,65
                FCB     66,68,70,71,73,75,76,78,80,81,83,85,86,88,90,91,93,95,96,98

* --- the sounds: FREQ (Hz x 1.365), volume, wave, frames ---------------------------------
SQ              EQU     WAVE_SQUARE
SQ4             EQU     WAVE_SQUARE+$40
TR              EQU     WAVE_TRI
SW              EQU     WAVE_SAW
NZ              EQU     WAVE_NOISE
s_beep          FDB     601
                FCB     110,SQ,22
                FDB     $FFFF
s_go            FDB     1201
                FCB     120,SQ,50
                FDB     $FFFF
s_pass          FDB     2048
                FCB     60,SQ4,3
                FDB     2730
                FCB     60,SQ4,3
                FDB     3413
                FCB     50,SQ4,4
                FDB     $FFFF
s_tick          FDB     1800
                FCB     70,SQ,3
                FDB     $FFFF
s_warn          FDB     1400
                FCB     80,SQ,5
                FDB     $FFFF
s_crash         FDB     3000
                FCB     230,NZ,8
                FDB     2400
                FCB     200,NZ,8
                FDB     1800
                FCB     160,NZ,12
                FDB     1300
                FCB     120,NZ,14
                FDB     900
                FCB     80,NZ,18
                FDB     600
                FCB     45,NZ,24
                FDB     $FFFF
s_crash2        FDB     546
                FCB     130,SW,6
                FDB     410
                FCB     120,SW,6
                FDB     300
                FCB     100,SW,8
                FDB     200
                FCB     80,SW,10
                FDB     140
                FCB     60,SW,14
                FDB     $FFFF
* notes
N_C4            EQU     357
N_D4            EQU     401
N_E4            EQU     450
N_F4            EQU     477
N_G4            EQU     535
N_A4            EQU     601
N_B4            EQU     675
N_C5            EQU     714
N_D5            EQU     802
N_E5            EQU     900
N_F5            EQU     954
N_G5            EQU     1070
N_A5            EQU     1201
N_B5            EQU     1349
N_C6            EQU     1429
REST            EQU     0
* the start of a game: a fanfare
j_start         FDB     js_1,js_2
js_2            FDB     N_G4
                FCB     110,SQ4,7
                FDB     N_C5
                FCB     110,SQ4,7
                FDB     N_E5
                FCB     110,SQ4,7
                FDB     N_G5
                FCB     110,SQ4,14
                FDB     N_E5
                FCB     110,SQ4,7
                FDB     N_G5
                FCB     120,SQ4,28
                FDB     REST
                FCB     0,SQ,4
                FDB     N_A5
                FCB     110,SQ4,7
                FDB     N_G5
                FCB     110,SQ4,7
                FDB     N_E5
                FCB     110,SQ4,7
                FDB     N_C6
                FCB     120,SQ4,36
                FDB     $FFFF
js_1            FDB     N_C4
                FCB     90,TR,14
                FDB     N_E4
                FCB     90,TR,14
                FDB     N_G4
                FCB     90,TR,14
                FDB     N_C5
                FCB     90,TR,28
                FDB     REST
                FCB     0,TR,4
                FDB     N_F4
                FCB     90,TR,14
                FDB     N_G4
                FCB     90,TR,14
                FDB     N_C5
                FCB     100,TR,36
                FDB     $FFFF
* qualified
j_qual          FDB     jq_1,jq_2
jq_2            FDB     N_E5
                FCB     100,SQ4,6
                FDB     N_D5
                FCB     100,SQ4,6
                FDB     N_E5
                FCB     100,SQ4,6
                FDB     N_G5
                FCB     110,SQ4,12
                FDB     N_C6
                FCB     110,SQ4,24
                FDB     $FFFF
jq_1            FDB     N_C4
                FCB     90,TR,18
                FDB     N_G4
                FCB     90,TR,12
                FDB     N_C5
                FCB     90,TR,24
                FDB     $FFFF
* more time
j_ext           FDB     je_1,je_2
je_2            FDB     N_A5
                FCB     110,SQ4,8
                FDB     N_D5
                FCB     110,SQ4,16
                FDB     $FFFF
je_1            FDB     $FFFF
* the finish
j_fin           FDB     jf_1,jf_2
jf_2            FDB     N_C5
                FCB     110,SQ4,8
                FDB     N_C5
                FCB     110,SQ4,8
                FDB     N_D5
                FCB     110,SQ4,8
                FDB     N_E5
                FCB     110,SQ4,16
                FDB     N_C5
                FCB     110,SQ4,8
                FDB     N_E5
                FCB     110,SQ4,8
                FDB     N_G5
                FCB     120,SQ4,24
                FDB     N_E5
                FCB     110,SQ4,8
                FDB     N_G5
                FCB     110,SQ4,8
                FDB     N_C6
                FCB     120,SQ4,48
                FDB     $FFFF
jf_1            FDB     N_C4
                FCB     90,TR,24
                FDB     N_G4
                FCB     90,TR,24
                FDB     N_A4
                FCB     90,TR,24
                FDB     N_E4
                FCB     90,TR,24
                FDB     N_F4
                FCB     90,TR,16
                FDB     N_G4
                FCB     90,TR,16
                FDB     N_C4
                FCB     100,TR,48
                FDB     $FFFF
