; ===========================================================================
; screen.asm -- the text screen: words wrapped into the window, --MORE--
; when a screenful has gone by unread, the status line, and the line the
; player types (with the hot keys: CLEAR the map, @ the character sheet).
;
; The window is lines 1-15; line 0 is the status.  Characters go to the
; screen in the 6847's codes: capitals $40-$5F and the rest $60-$7F (dark on
; green); with the T1's lower case on (VDG GM0, POKE 65314,16), small letters
; are $01-$1A, and without it they are shown as capitals.
; ===========================================================================

; cls: the window cleared, the cursor at its top
cls     ldx     #TEXT+TOPLINE*SCRW
        ldd     #$6060
cl1     std     ,x++
        cmpx    #TEXT+512
        blo     cl1
        lda     #TOPLINE
        sta     line
        clr     col
        clr     nlines
        clr     wlen
        rts

; clsall: the whole screen, status line too
clsall  ldx     #TEXT
        ldd     #$6060
ca1     std     ,x++
        cmpx    #TEXT+512
        blo     ca1
        lda     #TOPLINE
        sta     line
        clr     col
        clr     nlines
        clr     wlen
        lda     #1
        sta     dirty
        rts

; vmode: the text mode, lower case as `lower` says
vmode   lda     lower
        beq     vm1
        lda     #$10            ; GM0: the T1's lower case
vm1     sta     VDG
        rts

; scrc: the 6847 code for character A
scrc    cmpa    #'a'
        blo     sc2
        cmpa    #'z'
        bhi     sc9
        tst     lower
        beq     sc1
        suba    #$60            ; true lower case
        rts
sc1     suba    #$20            ; shown as a capital
sc2     cmpa    #$40
        bhs     sc3
        cmpa    #$20
        blo     sc9
        adda    #$40            ; space, digits, punctuation: $60-$7F
        rts
sc3     cmpa    #$60
        bhs     sc9
        rts                     ; capitals $40-$5F as they are
sc9     lda     #$7F            ; (a ?)
        rts

; ---------------------------------------------------------------------------
; putc: character A into the text, word-wrapped.  Control codes: 10 a new
; line, 11 a new paragraph (a blank line); 32 ends a word.
putc    cmpa    #32
        beq     pc_sp
        cmpa    #10
        beq     pc_nl
        cmpa    #11
        beq     pc_par
        ldb     wlen            ; a letter: into the word
        cmpb    #32
        bhs     pc9
        ldx     #wbuf
        sta     b,x
        inc     wlen
pc9     rts
pc_sp   jsr     flushw
        lda     col             ; a space after it, if the line has room
        beq     pc9
        cmpa    #SCRW
        bhs     pc9
        lda     #' '
        jmp     outc
pc_nl   jsr     flushw
        jmp     newl
pc_par  jsr     flushw
        tst     col
        beq     pp1
        jsr     newl
pp1     jmp     newl

; flushw: the word waiting in wbuf onto the screen, on a new line if it will
; not fit on this one
flushw  lda     wlen
        beq     fw9
        adda    col
        cmpa    #SCRW
        bls     fw1
        tst     col
        beq     fw1
        jsr     newl
fw1     ldx     #wbuf
        ldb     wlen
        stb     fwc
fw2     lda     ,x+
        pshs    x
        jsr     outc
        puls    x
        dec     fwc
        bne     fw2
        clr     wlen
fw9     rts

; outc: character A at the cursor; the cursor on (wrapping, but not at a
; word's boundary: putc decides those)
outc    pshs    a
        lda     col
        cmpa    #SCRW
        blo     oc1
        jsr     newl
oc1     ldb     line
        lda     #SCRW
        mul
        addd    #TEXT
        addb    col
        adca    #0
        tfr     d,x
        puls    a
        jsr     scrc
        sta     ,x
        inc     col
        rts

; newl: the cursor to the start of the next line, scrolling the window if
; it is at the bottom; --MORE-- after a screenful
newl    clr     col
        inc     nlines
        lda     line
        cmpa    #BOTLINE
        bhs     nl1
        inc     line
        bra     nl2
nl1     jsr     scroll
nl2     lda     nlines
        cmpa    #BOTLINE-TOPLINE
        blo     nl9
        jsr     more
nl9     rts

; scroll: the window up a line, its bottom line blank
scroll  ldx     #TEXT+(TOPLINE+1)*SCRW
sr1     ldd     ,x
        std     -SCRW,x
        leax    2,x
        cmpx    #TEXT+512
        blo     sr1
        ldx     #TEXT+BOTLINE*SCRW
        ldd     #$6060
sr2     std     ,x++
        cmpx    #TEXT+512
        blo     sr2
        rts

; more: --MORE-- on the bottom line until a key, then gone
more    ldx     #TEXT+BOTLINE*SCRW
        ldu     #s_more
mo1     lda     ,u+
        beq     mo2
        jsr     scrc
        sta     ,x+
        bra     mo1
mo2     lda     #BOTLINE        ; (the cursor after it)
        sta     line
        lda     #8
        sta     col
        jsr     getkey0
        ldx     #TEXT+BOTLINE*SCRW
        ldd     #$6060
mo3     std     ,x++
        cmpx    #TEXT+512
        blo     mo3
        clr     nlines
        lda     #BOTLINE
        sta     line
        clr     col
        rts
s_more  fcc     "--MORE--"
        fcb     0

; endtext: the last word out; the next text starts on a new line
endtext jsr     flushw
        tst     col
        beq     et9
        jsr     newl
et9     rts

; ---------------------------------------------------------------------------
; getkey: wait for a key, its character in A (the cursor blinking where it is)
getkey  jsr     flushw          ; (the last word printed shows before the wait)
        clr     nlines
; getkey0: the wait itself (--MORE-- uses it: it is called from inside flushw)
getkey0 pshs    b,x
gk1     jsr     [POLCAT]
        bne     gk9
        lda     TIMER+1         ; blink the cursor
        anda    #$10
        beq     gk2
        lda     #$8F
        bra     gk3
gk2     lda     #$60
gk3     ldb     line
        pshs    a
        lda     #SCRW
        mul
        addd    #TEXT
        addb    col
        adca    #0
        tfr     d,x
        puls    a
        ldb     col
        cmpb    #SCRW
        bhs     gk1
        sta     ,x
        bra     gk1
gk9     pshs    a               ; (the cursor off)
        ldb     line
        lda     #SCRW
        mul
        addd    #TEXT
        addb    col
        adca    #0
        tfr     d,x
        ldb     col
        cmpb    #SCRW
        bhs     gk10
        ldb     #$60
        stb     ,x
gk10    puls    a
        jsr     rndkey          ; (the dice stir with every key)
        puls    b,x,pc

; ---------------------------------------------------------------------------
; getline: a line typed after "> ", into inbuf (capitals, 0 at its end).
; CLEAR gives "MAP" and @ "CHAR" at once, without ENTER.
getline jsr     endtext
        jsr     status
        clr     nlines
        lda     #'>'
        jsr     outc
        lda     #' '
        jsr     outc
        clr     cnt2            ; letters typed
gl1     jsr     getkey
        cmpa    #13
        beq     gl8
        cmpa    #12             ; CLEAR: the map
        beq     glmap
        cmpa    #'@'            ; @: the character sheet
        beq     glchar
        cmpa    #8              ; left arrow: rub out
        beq     glbs
        cmpa    #'a'
        blo     gl2
        cmpa    #'z'
        bhi     gl1
        suba    #$20
gl2     cmpa    #' '
        blo     gl1
        cmpa    #'_'
        bhi     gl1
        ldb     cnt2
        cmpb    #28
        bhs     gl1
        ldx     #inbuf
        sta     b,x
        inc     cnt2
        jsr     outc
        bra     gl1
glbs    tst     cnt2
        beq     gl1
        dec     cnt2
        dec     col
        lda     #' '
        jsr     outc
        dec     col
        bra     gl1
gl8     ldb     cnt2
        ldx     #inbuf
        clr     b,x
        jsr     newl
        clr     nlines
        rts
glmap   ldx     #s_map
        bra     glh
glchar  ldx     #s_char
glh     ldu     #inbuf
glh1    lda     ,x+
        sta     ,u+
        bne     glh1
        jsr     newl
        clr     nlines
        rts
s_map   fcc     "MAP"
        fcb     0
s_char  fcc     "CHAR"
        fcb     0

; askyn: a key, Y or N (carry set for Y)
askyn   jsr     endtext
ay1     jsr     getkey
        cmpa    #'Y'
        beq     ay2
        cmpa    #'y'
        beq     ay2
        cmpa    #'N'
        beq     ay3
        cmpa    #'n'
        beq     ay3
        bra     ay1
ay2     orcc    #1
        rts
ay3     andcc   #$FE
        rts

; ---------------------------------------------------------------------------
; status: line 0: HP, SP, armour, level, gold, the dungeon's level
status  tst     hlev            ; (no hero yet: nothing to show)
        bne     st00
        rts
st00    ldx     #TEXT+SCRW
        stx     slim
        ldx     #TEXT
        lda     #$60
st0     sta     ,x+
        cmpx    #TEXT+SCRW
        blo     st0
        ldx     #TEXT
        stx     tmp4
        ldu     #s_hp
        jsr     stxt
        ldd     hhp
        jsr     sdec
        lda     #'/'
        jsr     schr
        jsr     maxhp
        jsr     sdec
        jsr     spmax
        tsta
        beq     st1
        ldu     #s_sp
        jsr     stxt
        clra
        ldb     hsp
        jsr     sdec
        lda     #'/'
        jsr     schr
        jsr     spmax
        tfr     a,b
        clra
        jsr     sdec
st1     ldu     #s_ac
        jsr     stxt
        jsr     armour
        clra
        jsr     sdec
        ldu     #s_lv
        jsr     stxt
        clra
        ldb     hlev
        jsr     sdec
        ldu     #s_dl
        jsr     stxt
        clra
        ldb     curlev
        jsr     sdec
        tst     lower           ; (inverse, unless the T1 makes that lower case)
        bne     st9
        ldx     #TEXT
st2     lda     ,x
        anda    #$BF
        sta     ,x+
        cmpx    #TEXT+SCRW
        blo     st2
st9     clr     dirty
        rts
s_hp    fcc     "HP "
        fcb     0
s_sp    fcc     " SP "
        fcb     0
s_ac    fcc     " AC "
        fcb     0
s_lv    fcc     " LV "
        fcb     0
s_dl    fcc     " DEPTH "
        fcb     0
; stxt: the text at U onto the status line at tmp4; schr a character;
; sdec D in decimal
stxt    lda     ,u+
        beq     sx9
        bsr     schr
        bra     stxt
sx9     rts
schr    ldx     tmp4
        cmpx    slim
        bhs     sh9
        pshs    a
        jsr     scrc
        sta     ,x+
        stx     tmp4
        puls    a
sh9     rts
sdec    jsr     dec5
        ldu     #nbuf
        bra     stxt

; dec5: D in decimal, without leading zeros, at nbuf (0 ends it)
dec5    ldx     #nbuf
        ldu     #p10
        clr     nzf             ; (a digit printed yet)
d51     pshs    d
        clr     ndig
d52     ldd     ,s
        subd    ,u
        bcs     d53
        std     ,s
        inc     ndig
        bra     d52
d53     puls    d
        pshs    a
        lda     ndig
        bne     d54
        tst     nzf
        bne     d54
        cmpu    #p10+8          ; (the units are always shown)
        bne     d55
d54     adda    #'0'
        sta     ,x+
        inc     nzf
d55     puls    a
        leau    2,u
        cmpu    #p10+10
        blo     d51
        clr     ,x
        rts
p10     fdb     10000,1000,100,10,1
