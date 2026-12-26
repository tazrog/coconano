; ---------------------------------------------------------------------------
; console.asm -- the screen, the keyboard and the line editor
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; --- CHROUT: send A to the current device ---------------------------------
; Preserves every register.  Device 0 is the screen, -2 the printer, -1 the
; cassette; a disk BASIC takes the others through the RAM hook.
CHROUT  jsr     RVEC3           ; hook: a DOS sees every character first
        pshs    b,x,a
        ldb     DEVNUM
        incb
        lbeq    chrcas          ; -1
        incb
        lbeq    chrlpt          ; -2
        lbsr    scrout
        puls    a,x,b,pc
chrcas  lbsr    casout
        puls    a,x,b,pc
chrlpt  lbsr    lptout
        puls    a,x,b,pc

; --- the screen: cells ----------------------------------------------------------
; The text screen is a run of cells, numbered from 0 at the top left across
; and down: 32 x 16 on the VDG's screen at $0400, or with WIDTH 40 or 80
; the GIME's, 24 rows of character and attribute at physical $6C000
; (text3.asm).  Everything that writes on the screen goes through these, so
; PRINT, the line editor and LIST work the same on all three.
;   SCOLS  B the columns            SCELLS D the cells
;   CURIDX D the cursor's cell      SETIDX the cursor to cell D
;   SPUT   character A into cell X  SCROLL the screen up a line
; Each keeps every register it does not return in.
SCOLS   ldb     H.WIDTH
        lbne     sco1
        ldb     #32
sco1    rts
; SCOLN: B the cursor's column (A kept)
SCOLN   tst     H.WIDTH
        lbne    sco2
        ldb     CURPOS+1
        andb    #$1F
        rts
sco2    ldb     H.CURX
        rts
SCELLS  tst     H.WIDTH
        lbne    HCELLS
        ldd     #512
        rts
CURIDX  tst     H.WIDTH
        lbne    HCURID
        ldd     CURPOS
        subd    #VIDRAM
        rts
SETIDX  tst     H.WIDTH
        lbne    HSETID
        pshs    d
        addd    #VIDRAM
        std     CURPOS
        puls    d,pc
SPUT    tst     H.WIDTH
        lbne    HSPUT
        pshs    a
        lbsr    TOVDG
        sta     VIDRAM,x
        puls    a,pc
SCROLL  tst     H.WIDTH
        lbne    HSCRL
        pshs    d,x
        ldx     #VIDRAM
scrl1   ldd     32,x
        std     ,x++
        cmpx    #VIDRAM+512-32
        lblo     scrl1
        ldb     #SPACE
scrl2   stb     ,x+
        cmpx    #VIDRAM+512
        lblo     scrl2
        puls    d,x,pc

; scrout: A to the screen, at the cursor.  A backspace rubs out the
; character before it (never off the top); ENTER blanks the rest of the
; line and goes to the next; other controls draw nothing.
scrout  pshs    a
        lbsr    CURIDX
        tfr     d,x
        lda     ,s
        cmpa    #8
        lbne     scr1
        leax    ,x                      ; backspace: never off the top
        lbeq     scrx
        leax    -1,x
        lda     #' '
        lbsr     SPUT
        lbra     scrsto
scr1    cmpa    #13
        lbne     scr2
        lbsr    SCOLS                   ; ENTER: blanks to the end of the line
        clra
        pshs    d
        tfr     x,d
scr1a   subd    ,s                      ; (the column: the cell mod the columns)
        lbhs     scr1a
        addd    ,s++
        pshs    b
        lbsr    SCOLS
        subb    ,s+                     ; the columns left
        lda     #' '
scr1b   lbsr     SPUT
        leax    1,x
        decb
        lbne     scr1b
        lbra     scrsto
scr2    cmpa    #' '
        lblo     scrx                    ; other controls draw nothing
        lbsr     SPUT
        leax    1,x
scrsto  tfr     x,d                     ; off the bottom: up a line
        pshs    d
        lbsr    SCELLS
        cmpd    ,s++
        lbhi     scrok
        lbsr     SCROLL
        lbsr    SCOLS
        negb
        sex
        leax    d,x
scrok   tfr     x,d
        lbsr     SETIDX
scrx    puls    a,pc

; TOVDG: the printable ASCII A as the VDG shows it: $20-$3F gain bit 6 so
; they draw dark on green like the letters, $40-$5F are themselves, and
; lower case $60-$7F become $00-$1F -- the same letters reversed, which is
; how a CoCo shows them on its 32-column screen.
TOVDG   cmpa    #$60
        lblo     tv1
        suba    #$60
        rts
tv1     cmpa    #$40
        lbhs     tv9
        ora     #$40
tv9     rts

; CLRSCN: the whole screen blank, the cursor home
CLRSCN  tst     H.WIDTH
        lbne    HCLRS
        ldx     #VIDRAM
        stx     CURPOS
        lda     #SPACE
clr1    sta     ,x+
        cmpx    #VIDRAM+512
        lblo     clr1
        rts

; --- the keyboard ------------------------------------------------------------
; POLCAT: Z clear and the character in A if a key has just gone down, Z set
; if not.  Scans all eight columns; a key counts once, until it is let go.
; KEYBUF holds each column's rows as last read (1 = up, as the PIA gives
; them, so a program that fills it with $FF just forgets the keys held), so
; held keys do not repeat and two keys pressed together both register.
; BREAK is 3, ENTER 13, CLEAR 12, the arrows 94 (up) 10 (down) 8 (left)
; 9 (right).
POLCAT  pshs    b,x
        leas    -2,s            ; 0,s column  1,s SHIFT
        ldx     #KEYBUF
        clr     PIA0B           ; first every column at once: with nothing
        lda     PIA0A           ; down -- nearly always, and BASIC asks
        ora     #$80            ; before every statement -- every key is
        inca                    ; up, and that is the whole answer
        lbne     pol0
        deca
        ldb     #8
pol0a   sta     ,x+
        decb
        lbne     pol0a
        lbra     polnil
pol0    ldb     #$FE            ; column 0 low
pol1    stb     PIA0B
        lda     PIA0A
        ora     #$80            ; bit 7 is the joystick, not a key
        pshs    a               ; the rows now
        coma                    ; down now ...
        anda    ,x              ; ... and up last time
        sta     ,-s
        lda     1,s
        sta     ,x+             ; remember this column
        lda     ,s+             ; the new keys
        leas    1,s
        tsta
        lbne    pol2            ; a new key
        orcc    #1
        rolb                    ; next column
        lbcs    pol1
        ; nothing
polnil  lbsr    KBOFF
        clra
        leas    2,s
        puls    b,x,pc
        ; A has the new rows of column (X - KEYBUF - 1), B the column mask
pol2    pshs    a
        lbsr    KBOFF
        lda     #$7F            ; SHIFT: column 7, row 6
        sta     PIA0B
        lda     PIA0A
        coma
        anda    #$40
        sta     2,s             ; SHIFT (A is on the stack above it)
        lbsr    KBOFF
        tfr     x,d
        subd    #KEYBUF+1
        stb     1,s             ; column 0-7
        puls    a
        clrb                    ; row number from the lowest set bit
pol3    lsra
        lbcs    pol4
        incb
        lbra    pol3
pol4    lda     #8
        mul
        addb    ,s              ; matrix position row*8+column
        cmpb    #55             ; SHIFT itself is not a key
        lbeq    polnone
        ldx     #KEYTAB
        lda     b,x
        tst     1,s
        lbeq    pol5
        cmpb    #27             ; shifted: a letter is its small letter,
        lbhs     pol4b           ; SHIFT-@ is pause
        adda    #$20
        tstb
        lbne     pol5
        lda     #$13
        lbra     pol5
pol4b   ldx     #KEYSHT-27      ; the rest from the table
        lda     b,x
        cmpa    #$FF            ; SHIFT-0: upper/lower case
        lbne    pol5
        com     CASFLG
        lbra    polnone
pol5    tst     CASFLG          ; lower case mode: letters swap case
        lbne    pol6
        cmpa    #'A'
        lblo    pol6
        cmpa    #'Z'
        lbhi    pol6
        tst     1,s
        lbne    pol6
        adda    #$20
pol6    leas    2,s
        tsta                    ; Z clear: a key
        puls    b,x,pc
polnone leas    2,s
        clra
        puls    b,x,pc

; the matrix, row by row: position row*8+column
KEYTAB  fcc     "@ABCDEFG"
        fcc     "HIJKLMNO"
        fcc     "PQRSTUVW"
        fcc     "XYZ"
        fcb     94,10,8,9,32
        fcc     "01234567"
        fcc     "89:;,-./"
        fcb     13,12,3,0,0,0,0,0
KEYSHT  fcb     95,91,21,93,32  ; shifted, from position 27 (the letters
                                ; before it are worked out)
        fcb     $FF
        fcc     "!"
        fcb     34
        fcc     "#$%&'"
        fcc     "()*+<=>?"
        fcb     13,92,3,0,0,0,0,0

; --- KEYIN: wait for a key, the cursor blinking ------------------------------------
KEYIN   pshs    b,x,y
        tst     H.WIDTH
        lbne    HKEYIN
        ldx     CURPOS
        ldb     ,x              ; what is under the cursor
        pshs    b
key1    lda     #CURSCH
        sta     ,x
        lbsr    kwait
        lbne    key9
        ldb     ,s
        stb     ,x
        lbsr    kwait
        lbeq    key1
key9    puls    b
        stb     ,x
        puls    b,x,y,pc
; poll for a while; Z clear and A the key if one came
kwait   ldy     #1200
kw1     jsr     [$A000]
        lbne    kw2
        leay    -1,y
        lbne    kw1
kw2     rts

; --- LINEIN: read a line into LINBUF, edited where it stands on the screen ---
; Typing goes in at the cursor.  Left (and a PC's Backspace) rubs out the
; character before it; SHIFT-left and right move it; CLEAR (a PC's Home)
; goes to the start and down to the end; ENTER takes the whole line, BREAK
; abandons it (C set).  The line is NUL terminated, and X points one byte
; BEFORE it on return, as the interpreter's GETNCH expects.  LINEDT: the
; same, starting with the B characters already in LINBUF.
; V40 the cell the line starts in  V42 its length  V43 the cursor in it
LINEIN  clrb
LINEDT  stb     V42
        stb     V43
        lbsr    CURIDX
        std     V40
        clra
        lbsr    ldraw
led1    lbsr    ldpos                   ; the cursor where it is in the line
        tfr     x,d
        lbsr    SETIDX
        jsr     KEYIN
        ldb     V43
        cmpa    #3
        lbeq    ledbrk
        cmpa    #13
        lbeq    ledend
        cmpa    #21                     ; SHIFT-left
        lbne    led2
        tstb
        lbeq    led1
        dec     V43
        lbra    led1
led2    cmpa    #9                      ; right
        lbne    led3
        cmpb    V42
        lbhs    led1
        inc     V43
        lbra    led1
led3    cmpa    #12                     ; CLEAR: the start
        lbne    led4
        clr     V43
        lbra    led1
led4    cmpa    #10                     ; down: the end
        lbne    led5
        lda     V42
        sta     V43
        lbra    led1
led5    cmpa    #8                      ; rub out
        lbne    led7
        tstb
        lbeq    led1
        decb
        stb     V43
        ldx     #LINBUF                 ; the rest closes up
        abx
        negb
        addb    V42
        decb
led6    lbeq    led6a
        lda     1,x
        sta     ,x+
        decb
        lbra    led6
led6a   dec     V42
        lda     V43
        lbsr    ldraw
        lda     V42                     ; and the cell it leaves
        lbsr    ldat
        lda     #' '
        lbsr    SPUT
        lbra    led1
led7    cmpa    #' '                    ; a character, put in
        lblo    led1
        ldb     V42
        cmpb    #LBUFMX
        lbhs    led1
        pshs    a
        ldx     #LINBUF                 ; the rest moves along
        abx
        subb    V43
led8    lbeq    led9
        lda     ,-x
        sta     1,x
        decb
        lbra    led8
led9    puls    a
        sta     ,x
        inc     V42
        lda     V43
        inc     V43
        lbsr    ldraw
        lbra    led1
ledend  ldx     #LINBUF                 ; ENTER: the cursor after the line
        ldb     V42
        abx
        clr     ,x
        lbsr    ldend
        lbsr    PRCR
        ldx     #LINBUF-1
        lbra    CLCRTS
ledbrk  lbsr    ldend
        lbra    SECRTS
ldend   lda     V42
        lbsr    ldat
        tfr     x,d
        lbra    SETIDX
; ldpos / ldat: X the cell of the cursor / of position A in the line
ldpos   lda     V43
ldat    ldx     V40
        pshs    a
        ldb     ,s+
        abx
        rts
; ldraw: the line from position A to its end on the screen, the screen
; scrolling first if the line would run off its bottom
ldraw   pshs    a
ldr1    lda     V42
        lbsr    ldat
        lbsr    SCELLS
        pshs    d
        cmpx    ,s++
        lblo    ldr2
        lbsr    SCROLL
        lbsr    SCOLS
        clra
        pshs    d
        ldd     V40
        subd    ,s++
        std     V40
        lbra    ldr1
ldr2    lda     ,s
        lbsr    ldat
        clra
        ldb     ,s+
        pshs    b
        addd    #LINBUF
        tfr     d,u
        puls    b
        negb
        addb    V42
ldr3    lbeq    ldr9
        lda     ,u+
        lbsr    SPUT
        leax    1,x
        decb
        lbra    ldr3
ldr9    rts
