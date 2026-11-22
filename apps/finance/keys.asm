; ===========================================================================
; keys.asm -- the keyboard (its own scan of the matrix, the arrows repeating
; while held) and the one-line field editor every form uses.
; ===========================================================================

; getkey: wait for a key; A its code.  B, X, Y, U kept.
getkey  pshs    b,x
gk1     jsr     inkey
        beq     gk1
        cmpa    #K_CAPS         ; SHIFT-0: the capitals lock, on or off
        bne     gk2
        com     capslk
        jsr     shcaps
        bra     gk1
gk2     inc     nkeys
        puls    b,x,pc

; shcaps: CAPS in the title bar while the capitals lock is on.  The cursor
; and the inverse setting are kept.
shcaps  pshs    d,x
        ldd     currow
        pshs    d
        lda     inv
        pshs    a
        lda     #1
        sta     inv
        clra
        ldb     #COLS-16
        jsr     at
        ldx     #s_caps
        tst     capslk
        bne     shk1
        ldx     #s_nocaps
shk1    jsr     puts
        puls    a
        sta     inv
        puls    d
        std     currow
        puls    d,x,pc
s_caps  fcc     "CAPS"
        fcb     0
s_nocaps fcc    "    "
        fcb     0

; tick: frames counts the fields as they begin (60 a second)
tick    tst     PIA0BC
        bpl     tk9
        tst     PIA0B           ; (clears the flag)
        inc     frames+1
        bne     tk9
        inc     frames
tk9     rts

; kpoll: the keyboard looked at if a new field has begun since the last
; look, a key that has gone down kept for inkey (up to 8 waiting).  Long
; jobs call this as they go, so keys typed meanwhile are not lost.
; All registers kept.
kpoll   pshs    d,x
        jsr     tick
        ldd     frames
        cmpd    kframe
        beq     kp9
        std     kframe
        jsr     kscan
        tsta
        beq     kp9
        ldb     kq_n
        cmpb    #8
        bhs     kp9
        ldx     #kq
        sta     b,x
        inc     kq_n
kp9     puls    d,x,pc

; inkey: A a key and Z clear, or A 0 and Z set.  The keyboard is looked at
; once a field (a key that bounces counts once); an arrow held down comes
; again after a third of a second, then 15 times a second.
inkey   pshs    b,x,y
        jsr     kpoll
        tst     kq_n
        bne     ikq
        lda     lastk           ; nothing new: the repeating key still down?
        beq     iknone
        ldx     lastkp
        ldy     #kcols
        ldb     ,x              ; (its column number)
        lda     b,y
        anda    2,x
        bne     ikup            ; (a 1: up)
        ldd     frames
        subd    ktime
        cmpd    kdelay
        blo     iknone
        ldd     frames
        std     ktime
        ldd     #4
        std     kdelay
        lda     lastk
        puls    b,x,y,pc
ikq     lda     kq              ; the first waiting key
        ldx     #kq
        ldb     #7
ikq1    pshs    a
        lda     1,x
        sta     ,x+
        puls    a
        decb
        bne     ikq1
        dec     kq_n
        bra     iknew
ikup    clr     lastk
iknone  clra
        puls    b,x,y,pc
iknew   clr     lastk           ; a new key: one that repeats?
        ldx     #rptkeys
ik1     ldb     3,x
        beq     ik3
        cmpa    3,x
        beq     ik2
        leax    4,x
        bra     ik1
ik2     sta     lastk
        stx     lastkp
        ldd     frames
        std     ktime
        ldd     #20
        std     kdelay
        lda     lastk
ik3     tsta
        puls    b,x,y,pc
; column number, (unused), row bit, key
rptkeys fcb     3,0,$08,K_UP
        fcb     4,0,$08,K_DOWN
        fcb     5,0,$08,K_LEFT
        fcb     6,0,$08,K_RIGHT
        fcb     3,0,$08,K_SUP
        fcb     4,0,$08,K_SDOWN
        fcb     5,0,$08,K_SLEFT
        fcb     6,0,$08,K_SRIGHT
        fcb     0,0,0,0

; kscan: every column looked at; A the key that has just gone down (with
; SHIFT, its shifted code), or 0.  kcols keeps each column's rows (1 up).
kscan   pshs    b,x,y
        clr     ks_key
        clr     ks_col
        lda     #$7F            ; SHIFT: column 7, row 6 (0 when down)
        sta     PIA0B
        lda     PIA0A
        anda    #$40
        sta     ks_shift
        ldx     #kcols
        ldb     #$FE            ; column 0 low
ks1     stb     PIA0B
        lda     PIA0A
        ora     #$80            ; (bit 7 is the joystick)
        sta     ks_now
        coma
        anda    ,x              ; down now and up before: new
        sta     ks_new
        lda     ks_now
        sta     ,x+
        tst     ks_key          ; (the first new key found is the one)
        bne     ks4
        lda     ks_new
        cmpx    #kcols+8        ; (SHIFT itself is not a key)
        bne     ks2
        anda    #$BF
ks2     tsta
        beq     ks4
        clr     ks_row          ; its row: the lowest bit
ks3     lsra
        bcs     ks3b
        inc     ks_row
        bra     ks3
ks3b    lda     ks_row
        lsla
        lsla
        lsla
        adda    ks_col
        ldy     #ktab
        tst     ks_shift
        bne     ks3c
        ldy     #ktabs
ks3c    lda     a,y
        sta     ks_key
ks4     inc     ks_col
        orcc    #1
        rolb
        bcs     ks1
        lda     #$FF
        sta     PIA0B
        lda     ks_key
        puls    b,x,y,pc
; the matrix, position row*8+column, and shifted
ktab    fcc     "@ABCDEFG"
        fcc     "HIJKLMNO"
        fcc     "PQRSTUVW"
        fcc     "XYZ"
        fcb     K_UP,K_DOWN,K_LEFT,K_RIGHT,32
        fcc     "01234567"
        fcc     "89:;,-./"
        fcb     K_ENTER,K_CLEAR,K_BRK,0,0,0,0,0
ktabs   fcc     "@abcdefg"
        fcc     "hijklmno"
        fcc     "pqrstuvw"
        fcc     "xyz"
        fcb     K_SUP,K_SDOWN,K_SLEFT,K_SRIGHT,32
        fcb     K_CAPS
        fcc     "!"
        fcb     34
        fcc     "#$%&'"
        fcc     "()*+<=>?"
        fcb     K_ENTER,K_CLEAR,K_BRK,0,0,0,0,0

; upcase: A in capitals
upcase  cmpa    #'a'
        blo     uc9
        cmpa    #'z'
        bhi     uc9
        suba    #32
uc9     rts

; kcase: letter A as a PC keyboard gives it.  The CoCo gives a capital for
; a key alone and a small letter with SHIFT; a PC the other way round, and
; the Nano's keyboard is a PC's: a key alone is a small letter, SHIFT a
; capital, and the capitals lock (SHIFT-0, as on the CoCo) turns both round
; again, as Caps Lock does.
kcase   cmpa    #'A'
        blo     kc9
        cmpa    #'z'
        bhi     kc9
        cmpa    #'Z'
        bls     kc1
        cmpa    #'a'
        blo     kc9
kc1     tst     capslk
        bne     kc9
        eora    #$20
kc9     rts

; yesno: wait for Y or N (or BREAK, as N); carry clear for Y
yesno   jsr     getkey
        jsr     upcase
        cmpa    #'Y'
        beq     yn1
        cmpa    #'N'
        beq     yn2
        cmpa    #K_BRK
        bne     yesno
yn2     orcc    #1
        rts
yn1     andcc   #$FE
        rts

; ---------------------------------------------------------------------------
; The field editor.  A field is described by f_row, f_col, f_w (columns
; shown), f_max (characters kept), f_mode and f_buf (the 0-ended text).
;   f_mode 0 text: letters as a PC types them (see kcase)
;          1 an amount: digits . , $
;          2 a date: digits / .  (- is left to the caller)
;          3 text, the same as 0
; f_fresh set: the first character typed replaces what is there.
;
; edshow draws it with a cursor block; edkey takes key A: it returns Z set
; if it used the key (the text may have changed: f_chg), else Z clear and
; the key in A for the caller (ENTER, BREAK, the arrows, anything the
; field does not take).

edshow  pshs    d,x
        lda     f_row
        ldb     f_col
        jsr     at
        ldx     f_buf
        jsr     strlen
        cmpb    f_w             ; longer than the field: its end is shown
        blo     es1
        subb    f_w
        incb
        abx
es1     ldb     f_w
        decb
        jsr     putsn           ; the text, padded
        lda     #32             ; and the cursor after it
        ldx     f_buf
        jsr     strlen
        cmpb    f_w
        blo     es2
        ldb     f_w
        decb
es2     addb    f_col
        stb     curcol
        lda     #1
        sta     inv
        lda     #32
        jsr     putc
        clr     inv
        puls    d,x,pc

; edhide: the field drawn without its cursor
edhide  pshs    d,x
        lda     f_row
        ldb     f_col
        jsr     at
        ldx     f_buf
        ldb     f_w
        jsr     putsn
        puls    d,x,pc

edkey   pshs    b,x
        clr     f_chg
        cmpa    #K_LEFT         ; rub out
        bne     ek1
        clr     f_fresh
        ldx     f_buf
        jsr     strlen
        tstb
        beq     ek8
        decb
        clr     b,x
        bra     ek8c
ek1     cmpa    #K_CLEAR        ; all of it
        bne     ek2
        clr     [f_buf]
        clr     f_fresh
        bra     ek8c
ek2     cmpa    #32
        blo     ek9
        cmpa    #K_UP
        beq     ek9
        cmpa    #K_SUP
        beq     ek9
        cmpa    #K_SDOWN
        beq     ek9
        cmpa    #K_SRIGHT
        beq     ek9
        cmpa    #127
        bhs     ek9
        jsr     edok            ; does this field take it?
        bcs     ek9
        tst     f_fresh
        beq     ek3
        clr     [f_buf]
        clr     f_fresh
ek3     ldx     f_buf
        jsr     strlen
        cmpb    f_max
        bhs     ek8
        pshs    b               ; text: the letter's case as typed
        ldb     f_mode
        beq     ek3t
        cmpb    #3
        bne     ek3n
ek3t    jsr     kcase
ek3n    puls    b
ek4     sta     b,x
        incb
        clr     b,x
ek8c    lda     #1
        sta     f_chg
ek8     clra                    ; Z set: used
        puls    b,x,pc
ek9     andcc   #$FB            ; Z clear: the caller's
        puls    b,x,pc

; edok: carry clear if character A suits the field
edok    pshs    a
        ldb     f_mode
        cmpb    #1
        beq     eo1
        cmpb    #2
        beq     eo2
eok     andcc   #$FE            ; text takes anything printable
        puls    a,pc
eo1     cmpa    #'.'
        beq     eok
        cmpa    #'-'            ; (the ledger's own amounts take it in
        beq     eok             ;   front; anywhere else it is refused)
        cmpa    #','
        beq     eok
        cmpa    #'$'
        beq     eok
eo1d    cmpa    #'0'
        blo     eno
        cmpa    #'9'
        bls     eok
eno     orcc    #1
        puls    a,pc
eo2     cmpa    #'/'
        beq     eok
        cmpa    #'.'
        beq     eok
        bra     eo1d

; edit: a whole field edited until a key it does not take; A that key
edit    jsr     edshow
        jsr     getkey
        jsr     edkey
        beq     edit
        jsr     edhide
        rts

; dedit: a date field edited as edit does, but the arrows step it: A '+'
; for Right (a day on), '-' for Left (a day back), '>' for Up (a month
; on) and '<' for Down (a month back).  Left is also the CoCo's rub-out
; key (a PC's Backspace and Left both arrive as it), so it steps the day
; only while the field holds a whole date not typed over yet (f_fresh);
; once a date is being typed, it rubs out as before.
dedit   jsr     edshow
        jsr     getkey
        cmpa    #K_RIGHT
        beq     dde1
        cmpa    #K_UP
        beq     dde4
        cmpa    #K_DOWN
        beq     dde5
        cmpa    #K_LEFT
        bne     dde3
        tst     f_fresh
        bne     dde2
dde3    jsr     edkey
        beq     dedit
        jmp     edhide          ; (A kept)
dde1    lda     #'+'
        jmp     edhide
dde2    lda     #'-'
        jmp     edhide
dde4    lda     #'>'
        jmp     edhide
dde5    lda     #'<'
        jmp     edhide

; strcpy: the string at X to U (with its 0); X, U left past them
strcpy  pshs    a
sc1     lda     ,x+
        sta     ,u+
        bne     sc1
        puls    a,pc

; strcpyn: at most B characters of X to U, then a 0
strcpyn pshs    d,x,u
        tstb
        beq     scn9
scn1    lda     ,x+
        beq     scn9
        sta     ,u+
        decb
        bne     scn1
scn9    clr     ,u
        puls    d,x,u,pc
