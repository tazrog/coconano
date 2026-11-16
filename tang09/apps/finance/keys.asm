; ===========================================================================
; keys.asm -- the keyboard (TangOS's queue, its keys turned into the program's
; codes) and the one-line field editor every form uses.
; ===========================================================================

; getkey: wait for a key; A its code.  B, X, Y, U kept.
getkey  pshs    b,x
gk1     jsr     inkey
        beq     gk1
        inc     nkeys
        puls    b,x,pc

; shcaps: (TangOS keeps Caps Lock itself: nothing to show)
shcaps  rts

; kpoll: (the Tang09's keyboard queues keys itself: nothing to do)
kpoll   rts

; inkey: A a key and Z clear, or A 0 and Z set.  TangOS gives ASCII and
; its own codes for the other keys (repeating while held); here they become
; the program's (defs.asm).
inkey   pshs    b,x
        clr     karrow
        jsr     OS_CHKKEY
        beq     ik0
        cmpa    #$80            ; the arrows and the rest
        blo     ik2
        ldx     #ikmap
ik1     ldb     ,x++
        beq     ik0
        cmpb    #$FF
        beq     ik0
        cmpa    -2,x
        bne     ik1
        lda     -1,x
        inc     karrow          ; (an arrow, not Backspace: dedit)
        bra     ik9
ik2     cmpa    #$1B            ; Esc: BREAK
        bne     ik3
        lda     #K_BRK
ik3     cmpa    #$7F            ; Delete: CLEAR
        bne     ik9
        lda     #K_CLEAR
ik9     tsta
        puls    b,x,pc
ik0     clra
        puls    b,x,pc
ikmap   fcb     $80,K_UP
        fcb     $81,K_DOWN
        fcb     $82,K_LEFT
        fcb     $83,K_RIGHT
        fcb     $84,K_CLEAR     ; Home
        fcb     $86,K_SUP       ; Page Up
        fcb     $87,K_SDOWN     ; Page Down
        fcb     $85,K_SDOWN     ; End
        fcb     $91,K_F1
        fcb     $FF

; upcase: A in capitals
upcase  cmpa    #'a'
        blo     uc9
        cmpa    #'z'
        bhi     uc9
        suba    #32
uc9     rts

; kcase: letter A as typed.  (On the CoCo it had to be turned round; TangOS
; gives a PC keyboard's letters as they are, Caps Lock included.)
kcase   rts                     ; (TangOS gives letters as typed)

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

; dedit: a date field edited as edit does, but the arrows step its day:
; A '+' for Up or Right, '-' for Down or Left.  (Backspace, which comes as
; K_LEFT too, still rubs out.)
dedit   jsr     edshow
        jsr     getkey
        cmpa    #K_UP
        beq     dde1
        cmpa    #K_DOWN
        beq     dde2
        tst     karrow
        beq     dde3
        cmpa    #K_RIGHT
        beq     dde1
        cmpa    #K_LEFT
        beq     dde2
dde3    jsr     edkey
        beq     dedit
        jmp     edhide          ; (A kept)
dde1    lda     #'+'
        jmp     edhide
dde2    lda     #'-'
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
