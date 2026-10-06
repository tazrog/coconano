; ---------------------------------------------------------------------------
; console.asm -- the screen, the keyboard and the line editor
; ---------------------------------------------------------------------------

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

; --- the screen -----------------------------------------------------------
; ASCII to the VDG: $20-$3F gain bit 6 so they draw dark on green like the
; letters, $40-$5F are themselves, and lower case $60-$7F become $00-$1F --
; the same letters reversed, which is how a CoCo 2 shows them.
scrout  ldx     CURPOS
        cmpa    #8
        lbne    scr1
        cmpx    #VIDRAM         ; backspace: never off the top of the screen
        lbeq    scrxit
        lda     #SPACE
        sta     ,-x
        lbra    scrsto
scr1    cmpa    #13
        lbne    scr2
        ; ENTER: blank to the end of the line
scrcr   ldb     CURPOS+1
        andb    #$1F
        subb    #32
        negb                    ; the columns left
        lda     #SPACE
scrcr1  sta     ,x+
        decb
        lbne    scrcr1
        lbra    scrsto
scr2    cmpa    #' '
        lblo    scrxit          ; other controls draw nothing
        lbsr    TOVDG
        sta     ,x+
scrsto  cmpx    #VIDRAM+512
        lblo    scrok
        lbsr    SCROLL
scrok   stx     CURPOS
scrxit  rts

; TOVDG: the printable ASCII A as the VDG shows it
TOVDG   cmpa    #$60
        lblo    tv1
        suba    #$60            ; lower case: reversed upper case
        rts
tv1     cmpa    #$40
        lbhs    tv9
        ora     #$40
tv9     rts
; SCROLL: the screen up a line, the bottom one blank; X = its start
SCROLL  ldx     #VIDRAM
scrl1   ldd     32,x
        std     ,x++
        cmpx    #VIDRAM+512-32
        lblo    scrl1
        ldb     #SPACE
scrl2   stb     ,x+
        cmpx    #VIDRAM+512
        lblo    scrl2
        leax    -32,x
        rts

; CLS on the text screen: the whole screen to spaces, the cursor home.
CLRSCN  ldx     #VIDRAM
        stx     CURPOS
        lda     #SPACE
clr1    sta     ,x+
        cmpx    #VIDRAM+512
        lblo    clr1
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
        bne     pol0
        deca
        ldb     #8
pol0a   sta     ,x+
        decb
        bne     pol0a
        bra     polnil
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
        bhs     pol4b           ; SHIFT-@ is pause
        adda    #$20
        tstb
        bne     pol5
        lda     #$13
        bra     pol5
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

; --- KEYIN: wait for a key, blinking the cursor ------------------------------
KEYIN   pshs    b,x,y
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
; V40 where the line starts on the screen  V42 its length  V43 the cursor
LINEIN  clrb
LINEDT  stb     V42
        stb     V43
        ldx     CURPOS
        stx     V40
        clra
        lbsr    ldraw
led1    lbsr    ldpos                   ; the cursor where it is in the line
        stx     CURPOS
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
        lda     #SPACE
        sta     ,x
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
        stx     CURPOS
        rts
; ldpos / ldat: X the screen cell of the cursor / of position A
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
        cmpx    #VIDRAM+511
        lbls    ldr2
        lbsr    SCROLL
        ldx     V40
        leax    -32,x
        stx     V40
        lbra    ldr1
ldr2    lda     ,s
        lbsr    ldat
        tfr     x,u
        ldx     #LINBUF
        ldb     ,s+
        abx
        negb
        addb    V42
ldr3    lbeq    ldr9
        lda     ,x+
        lbsr    TOVDG
        sta     ,u+
        decb
        lbra    ldr3
ldr9    rts
