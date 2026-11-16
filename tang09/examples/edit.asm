* edit.asm -- EDIT, a full-screen text editor for TangOS
*
*   EDIT file          edit a text file (a new one if it is not there)
*
*   arrows, Home/End, PgUp/PgDn    move           Ctrl-S  save
*   Enter, Bsp, Del, Tab           edit           Ctrl-Q  quit (Esc too)
*   Ctrl-Y                         delete the line
*
* The text lives in a gap buffer from the end of the program to $BFFF (about
* 42 KB): the text before the cursor at the bottom, the text after it at the
* top, and the free space -- the gap -- between them, so typing is just a
* store.  Files are read with any line ending (CR is dropped, a tab becomes
* spaces to the next multiple of 8) and written with LF.  Lines longer than
* the screen scroll sideways.
*
*   python3 tools/as09.py examples/edit.asm -o EDIT.BIN     (in /BIN on the card)

                INCLUDE "../include/tang09.inc"

ROWS            EQU     44              ; text rows; row 44 is the status line
BUFE            EQU     RAMTOP          ; the buffer ends at $BFFF
A_TEXT          EQU     $07
A_STAT          EQU     $70             ; black on grey
A_MSG           EQU     $1E             ; yellow on blue
LF              EQU     $0A

* direct page 0 (programs start with DP = 0)
                ORG     $0000
gs              RMB     2               ; gap start: the cursor
ge              RMB     2               ; gap end: the text after the cursor
cline           RMB     2               ; cursor line, from 0
tline           RMB     2               ; line at the top of the screen
lstart          RMB     2               ; where the cursor's line starts
ccol            RMB     2               ; cursor column
hoff            RMB     2               ; columns scrolled off to the left
gcol            RMB     2               ; column Up/Down aim for ($FFFF: none)
width           RMB     1               ; 160 or 80 columns
full            RMB     1               ; redraw every line
dirty           RMB     1               ; changed since the last save
msg             RMB     2               ; a message for the status line
row             RMB     1
tmp             RMB     2
cnt             RMB     2
num             RMB     2
digs            RMB     1
fname           RMB     64

                SETDP   0
                ORG     $1000
start           LDY     #fname          ; the file name, the first word
                LDB     #63
@n              LDA     ,X
                BEQ     @e
                CMPA    #' '
                BEQ     @e
                STA     ,Y+
                LEAX    1,X
                DECB
                BNE     @n
@e              CLR     ,Y
                LDA     fname
                BNE     @go
                LDX     #s_use
                JMP     OS_PUTS         ; and back to the prompt
@go             LDA     #160
                LDB     VID_CTRL        ; MODE 80 or 160?
                BITB    #VC_WIDE
                BEQ     @w
                LDA     #80
@w              STA     <width
                LDX     #textend
                STX     <gs
                LDX     #BUFE
                STX     <ge
                LDD     #0
                STD     <cline
                STD     <tline
                STD     <hoff
                STD     <msg
                CLR     <dirty
                LDD     #$FFFF
                STD     <gcol
                JSR     load
                BCC     @ok
                LDX     <msg            ; too big to edit
                JSR     OS_PUTS
                LDA     #13
                JMP     OS_PUTC
@ok             JSR     OS_CLS
                LDA     #1
                STA     <full

* the main loop: show, then one key
loop            JSR     view
                JSR     OS_GETC
                LDX     #0
                STX     <msg
                CMPA    #K_UP
                BEQ     do_up
                CMPA    #K_DOWN
                BEQ     do_down
                CLR     <gcol           ; anything else forgets the column
                CLR     <gcol+1
                COM     <gcol
                COM     <gcol+1
                CMPA    #K_LEFT
                LBEQ    do_left
                CMPA    #K_RIGHT
                LBEQ    do_right
                CMPA    #K_HOME
                LBEQ    do_home
                CMPA    #K_END
                LBEQ    do_end
                CMPA    #K_PGUP
                LBEQ    do_pgup
                CMPA    #K_PGDN
                LBEQ    do_pgdn
                CMPA    #K_ENTER
                LBEQ    do_enter
                CMPA    #K_BS
                LBEQ    do_bs
                CMPA    #K_DEL
                LBEQ    do_del
                CMPA    #K_TAB
                LBEQ    do_tab
                CMPA    #$13            ; Ctrl-S
                LBEQ    do_save
                CMPA    #$11            ; Ctrl-Q
                LBEQ    do_quit
                CMPA    #K_ESC
                LBEQ    do_quit
                CMPA    #$19            ; Ctrl-Y
                LBEQ    do_kill
                CMPA    #$20
                BLO     loop
                CMPA    #$7E
                BHI     loop
                JSR     insert
                BRA     loop

do_up            BSR     upline
                BRA     loop
do_down          BSR     downline
                LBRA    loop
do_pgup          LDB     #ROWS-1
@l              PSHS    B
                BSR     upline
                PULS    B
                DECB
                BNE     @l
                LBRA    loop
do_pgdn          LDB     #ROWS-1
@l              PSHS    B
                BSR     downline
                PULS    B
                DECB
                BNE     @l
                LBRA    loop

* the goal column: where Up and Down try to land
setgcol         LDD     <gcol
                CMPD    #$FFFF
                BNE     @d
                JSR     curcol
                STD     <gcol
@d              RTS

upline          LDD     <cline
                BEQ     @d
                BSR     setgcol
                JSR     home
                JSR     left            ; onto the end of the line above
                JSR     home
                BRA     tocol
@d              RTS

downline        BSR     setgcol
                JSR     endl
                LDX     <ge
                CMPX    #BUFE
                BEQ     @d              ; the last line
                JSR     right           ; over the new line
                BRA     tocol
@d              RTS

* right along this line, up to gcol characters
tocol           LDD     <gcol
                STD     <cnt
@l              LDD     <cnt
                BEQ     @d
                LDX     <ge
                CMPX    #BUFE
                BEQ     @d
                LDA     ,X
                CMPA    #LF
                BEQ     @d
                JSR     right
                LDD     <cnt
                SUBD    #1
                STD     <cnt
                BRA     @l
@d              RTS

do_left          BSR     left
                JMP     loop
do_right         BSR     right
                JMP     loop
do_home          BSR     home
                JMP     loop
do_end           BSR     endl
                JMP     loop

* move the cursor one character left / right (the gap moves with it)
left            LDX     <gs
                CMPX    #textend
                BEQ     @d
                LDA     ,-X
                STX     <gs
                LDX     <ge
                STA     ,-X
                STX     <ge
                CMPA    #LF
                BNE     @d
                LDD     <cline
                SUBD    #1
                STD     <cline
@d              RTS

right           LDX     <ge
                CMPX    #BUFE
                BEQ     @d
                LDA     ,X+
                STX     <ge
                LDX     <gs
                STA     ,X+
                STX     <gs
                CMPA    #LF
                BNE     @d
                LDD     <cline
                ADDD    #1
                STD     <cline
@d              RTS

home            LDX     <gs
                CMPX    #textend
                BEQ     @d
                LDA     -1,X
                CMPA    #LF
                BEQ     @d
                BSR     left
                BRA     home
@d              RTS

endl            LDX     <ge
                CMPX    #BUFE
                BEQ     @d
                LDA     ,X
                CMPA    #LF
                BEQ     @d
                BSR     right
                BRA     endl
@d              RTS

* type A at the cursor
insert          LDX     <gs
                CMPX    <ge
                BEQ     @full
                STA     ,X+
                STX     <gs
                LDB     #1
                STB     <dirty
                RTS
@full           LDX     #s_full
                STX     <msg
                RTS

do_enter         LDA     #LF
                BSR     insert
                LDX     <msg            ; (unless it did not fit)
                BNE     @d
                LDD     <cline
                ADDD    #1
                STD     <cline
                LDA     #1
                STA     <full
@d              JMP     loop

do_tab           BSR     curcol          ; spaces to the next multiple of 8
                ANDB    #7
                NEGB
                ADDB    #8
@l              PSHS    B
                LDA     #' '
                BSR     insert
                PULS    B
                DECB
                BNE     @l
                JMP     loop

do_bs            LDX     <gs
                CMPX    #textend
                BEQ     @d
                LDA     ,-X
                STX     <gs
                LDB     #1
                STB     <dirty
                CMPA    #LF
                BNE     @d
                STB     <full
                LDD     <cline
                SUBD    #1
                STD     <cline
@d              JMP     loop

do_del           LDX     <ge
                CMPX    #BUFE
                BEQ     @d
                LDA     ,X+
                STX     <ge
                LDB     #1
                STB     <dirty
                CMPA    #LF
                BNE     @d
                STB     <full
@d              JMP     loop

* Ctrl-Y: the whole line goes (with its new line)
do_kill          JSR     home
                LDX     <ge
@l              CMPX    #BUFE
                BEQ     @e
                LDA     ,X+
                CMPA    #LF
                BNE     @l
@e              STX     <ge
                LDA     #1
                STA     <dirty
                STA     <full
                JMP     loop

* D = the cursor's column; lstart = where its line starts
curcol          LDX     <gs
@l              CMPX    #textend
                BEQ     @s
                LDA     -1,X
                CMPA    #LF
                BEQ     @s
                LEAX    -1,X
                BRA     @l
@s              STX     <lstart
                LDD     <gs
                SUBD    <lstart
                STD     <ccol
                RTS

* ---------------------------------------------------------------------------
* the screen
* ---------------------------------------------------------------------------
* put the cursor's line in view, draw what changed, the status line, the cursor
view            BSR     curcol
                LDD     <cline          ; above the top?
                CMPD    <tline
                BHS     @a
                STD     <tline
                BRA     @f
@a              SUBD    #ROWS-1         ; below the bottom?
                BLS     @h
                CMPD    <tline
                BLS     @h
                STD     <tline
@f              LDA     #1
                STA     <full
@h              LDD     <ccol           ; sideways: left of the window?
                CMPD    <hoff
                BHS     @r
                ANDB    #$F0            ; (in steps of 16)
                BRA     @sh
@r              SUBD    <hoff           ; right of it?
                TSTA
                BNE     @rs
                CMPB    <width
                BLO     @draw
@rs             LDD     <ccol
                SUBB    <width
                SBCA    #0
                ADDD    #16
                ANDB    #$F0
@sh             STD     <hoff
                LDA     #1
                STA     <full
@draw           LDA     #A_TEXT
                STA     VID_ATTR
                TST     <full
                BEQ     @one
                CLR     <full
                LDD     <cline          ; the top line: back from this one
                SUBD    <tline
                STD     <cnt
                LDX     <lstart
@b              LDD     <cnt
                BEQ     @all
                SUBD    #1
                STD     <cnt
                LEAX    -1,X            ; over the LF before this line
@bl             CMPX    #textend
                BEQ     @b
                LDA     -1,X
                CMPA    #LF
                BEQ     @b
                LEAX    -1,X
                BRA     @bl
@all            CLR     <row
@al             BSR     drawline
                INC     <row
                LDA     <row
                CMPA    #ROWS
                BLO     @al
                BRA     @st
@one            LDD     <cline
                SUBD    <tline
                STB     <row
                LDX     <lstart
                BSR     drawline
@st             JSR     status
                LDD     <cline
                SUBD    <tline
                TFR     B,A
                LDB     <ccol+1
                SUBB    <hoff+1
                JMP     OS_SETCUR

* draw the line at X on screen row <row; X comes back at the next line
* (or BUFE).  It steps over the gap.
drawline        LDA     <row
                LDB     #160
                MUL
                STD     VID_ADDR
                LDD     <hoff
                STD     <tmp            ; columns still to skip
                LDB     <width          ; B = columns left to fill
@c              CMPX    <gs
                BNE     @g
                LDX     <ge
@g              CMPX    #BUFE
                BEQ     @pad
                LDA     ,X+
                CMPA    #LF
                BEQ     @pad
                PSHS    D
                LDD     <tmp
                BEQ     @put
                SUBD    #1
                STD     <tmp
                PULS    D
                BRA     @c
@put            PULS    D
                TSTB
                BEQ     @c              ; past the right edge
                STA     VID_DATA
                DECB
                BRA     @c
@pad            TSTB
                BEQ     @d
                LDA     #' '
@p              STA     VID_DATA
                DECB
                BNE     @p
@d              RTS

* the status line: name, position, changed, keys -- or a message
status          LDA     #ROWS
                LDB     #160
                MUL
                STD     VID_ADDR
                LDB     <width
                STB     <digs           ; (columns left, counted by sput)
                LDX     <msg
                BEQ     @n
                LDA     #A_MSG
                STA     VID_ATTR
                LDA     #' '
                BSR     sput
                BSR     sstr
                BRA     @pad
@n              LDA     #A_STAT
                STA     VID_ATTR
                LDA     #' '
                BSR     sput
                LDX     #fname
                BSR     sstr
                LDX     #s_line
                BSR     sstr
                LDD     <cline
                ADDD    #1
                BSR     sdec
                LDX     #s_col
                BSR     sstr
                LDD     <ccol
                ADDD    #1
                BSR     sdec
                TST     <dirty
                BEQ     @k
                LDX     #s_mod
                BSR     sstr
@k              LDX     #s_keys
                BSR     sstr
@pad            LDA     #' '
@p              BSR     sput
                TST     <digs
                BNE     @p
                LDA     #A_TEXT
                STA     VID_ATTR
                RTS

* one character onto the status line (while there is room)
sput            TST     <digs
                BEQ     @d
                STA     VID_DATA
                DEC     <digs
@d              RTS
sstr            LDA     ,X+
                BEQ     @d
                BSR     sput
                BRA     sstr
@d              RTS
* D in decimal, no leading zeros
sdec            STD     <num
                LDX     #pow10
                CLR     <tmp            ; a digit printed yet?
@p              LDA     #'0'
                STA     <tmp+1
                LDD     <num
@s              CMPD    ,X
                BLO     @o
                SUBD    ,X
                INC     <tmp+1
                BRA     @s
@o              STD     <num
                LDA     <tmp+1
                CMPA    #'0'
                BNE     @y
                TST     <tmp
                BNE     @y
                CMPX    #pow10+8        ; the units digit always shows
                BNE     @nx
@y              STA     <tmp
                BSR     sput
@nx             LEAX    2,X
                CMPX    #pow10+10
                BLO     @p
                RTS
pow10           FDB     10000,1000,100,10,1

* ---------------------------------------------------------------------------
* files
* ---------------------------------------------------------------------------
* read fname into the buffer (none: a new file).  C=1 if it does not fit
load            LDX     #fname
                JSR     OS_FOPEN
                BCC     @op
                LDX     #s_new
                STX     <msg
                ANDCC   #$FE
                RTS
@op             JSR     OS_FSIZE        ; X = the 32-bit size
                LDD     ,X
                BNE     @big
                LDD     #BUFE
                SUBD    #textend
                CMPD    2,X
                BLO     @big
                LDD     #BUFE           ; read it to the top of the buffer
                SUBD    2,X
                STD     <tmp
                LDY     2,X
                LDX     <tmp
                JSR     OS_FREAD
                JSR     OS_FCLOSE
                TFR     Y,D
                ADDD    <tmp
                STD     <cnt            ; the end of what was read
                LDX     <tmp            ; X reads, Y writes (from the bottom)
                LDY     #textend
                CLRB                    ; B = the column, for tabs
@l              CMPX    <cnt
                BHS     @e
                LDA     ,X+
                CMPA    #$0D
                BEQ     @l
                CMPA    #$09
                BEQ     @tab
                CMPA    #LF
                BNE     @c
                LDB     #-1
@c              PSHS    X               ; no room left?
                CMPY    ,S++
                BHS     @big2
                STA     ,Y+
                INCB
                BRA     @l
@tab            LDA     #' '
@t              PSHS    X
                CMPY    ,S++
                BHS     @big2
                STA     ,Y+
                INCB
                BITB    #7
                BNE     @t
                BRA     @l
@e              STY     <gs             ; the text is below the gap: move it
                LDX     #BUFE           ; above, so the cursor starts at the top
@m              CMPY    #textend
                BEQ     @me
                LDA     ,-Y
                STA     ,-X
                BRA     @m
@me             STX     <ge
                LDX     #textend
                STX     <gs
                ANDCC   #$FE
                RTS
@big            JSR     OS_FCLOSE
@big2           LDX     #s_big
                STX     <msg
                ORCC    #1
                RTS

* write the buffer to fname.  C=1 if it failed (msg says why)
save            LDX     #fname
                JSR     OS_FCREATE
                BCS     @err
                LDD     <gs             ; the text before the cursor ...
                SUBD    #textend
                TFR     D,Y
                LDX     #textend
                JSR     OS_FWRITE
                BCS     @wr
                LDD     #BUFE           ; ... and after it
                SUBD    <ge
                TFR     D,Y
                LDX     <ge
                JSR     OS_FWRITE
                BCS     @wr
                JSR     OS_FCLOSE
                BCS     @wr
                CLR     <dirty
                LDX     #s_saved
                STX     <msg
                ANDCC   #$FE
                RTS
@wr             JSR     OS_FCLOSE
                LDX     #s_wrerr
@err            STX     <msg            ; TangOS's own message
                ORCC    #1
                RTS

do_save          BSR     save
                JMP     loop

do_quit          TST     <dirty
                BEQ     @out
                LDX     #s_ask
                STX     <msg
                JSR     view
                JSR     OS_GETC
                LDX     #0
                STX     <msg
                ANDA    #$DF            ; upper case
                CMPA    #'N'
                BEQ     @out
                CMPA    #'Y'
                LBNE    loop
                BSR     save
                LBCS    loop
@out            JSR     OS_CLS
                RTS

s_use           FCN     "EDIT file      (a new file if it is not there)\r"
s_line          FCN     "   Line "
s_col           FCN     "  Col "
s_mod           FCN     "   (changed)"
s_keys          FCN     "     ^S save  ^Q quit  ^Y delete line"
s_new           FCN     "New file"
s_big           FCN     "EDIT: that file is too big for its 42 KB buffer"
s_full          FCN     "The buffer is full"
s_saved         FCN     "Saved"
s_wrerr         FCN     "Write error"
s_ask           FCN     "Save the changes first?  Y = save and quit, N = quit without saving, other keys = back"

textend         EQU     *               ; the buffer starts here
                END     start
