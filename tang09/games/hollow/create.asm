; ===========================================================================
; create.asm -- the title, the tale so far, and the hero: a name, a calling,
; abilities rolled (and rolled again if the player likes), the calling's kit.
; ===========================================================================

; title: the title screen, the lower-case question, new game or restored
title   jsr     clsall
        clr     lower
        jsr     vmode
        ldd     #ST_LOWER_ASK   ; the T1's lower case?
        jsr     pstr
        jsr     askyn
        bcc     ti1
        lda     #1
        sta     lower
ti1     jsr     vmode
        jsr     clsall
        ldd     #MS_NEWORLOAD   ; a saved game?
        jsr     pstr
ti2     jsr     getkey
        cmpa    #'R'
        beq     ti3
        cmpa    #'r'
        beq     ti3
        cmpa    #'N'
        beq     ti4
        cmpa    #'n'
        beq     ti4
        bra     ti2
ti3     jsr     endtext
        jsr     restore
        bcc     ti9             ; (restored: on with it)
ti4     jsr     newhero
        andcc   #$FE
        rts
ti9     orcc    #1              ; carry set: a game restored
        rts

; newhero: the tale so far, then the hero made
newhero jsr     clsall
        ldd     #ST_INTRO
        jsr     msg
        ldd     #MS_ANYKEY
        jsr     pstr
        jsr     endtext
        jsr     getkey
        jsr     clsall
nh1     ldd     #ST_NAME_ASK    ; a name
        jsr     msg
        jsr     getline
        lda     inbuf
        beq     nh1
        ldx     #inbuf
        ldu     #hname
        ldb     #11
nh2     lda     ,x+
        sta     ,u+
        beq     nh3
        decb
        bne     nh2
        clr     ,u
nh3     jsr     clsall          ; a calling
        ldd     #ST_CLASS_ASK
        jsr     msg
        clr     cnt
nh4     lda     cnt
        ldb     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        pshs    x
        clra
        ldb     cnt
        incb
        std     argn
        ldd     #MS_CLASSLN     ; "n. NAME"
        jsr     pstr
        puls    x
        pshs    x
        ldd     CL_NAME,x
        jsr     pstr
        lda     #':'
        jsr     putc
        lda     #' '
        jsr     putc
        puls    x
        ldd     CL_BLURB,x
        jsr     msg
        inc     cnt
        lda     cnt
        cmpa    #6
        blo     nh4
        ldd     #MS_CHOOSE
        jsr     pstr
        jsr     endtext
nh5     jsr     getkey
        cmpa    #'1'
        blo     nh5
        cmpa    #'6'
        bhi     nh5
        suba    #'1'
        sta     hclass
nh6     jsr     rollstats       ; abilities
        jsr     clsall
        ldd     #ST_STATS_HELP
        jsr     msg
        jsr     showstats
nh7     jsr     getkey
        cmpa    #13
        beq     nh8
        cmpa    #'R'
        beq     nh6
        cmpa    #'r'
        beq     nh6
        bra     nh7
nh8     lda     #1              ; the rest of the hero
        sta     hlev
        ldb     hclass
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        lda     CL_HD,x         ; hit points: the die's most + 6 + CON
        adda    #6
        sta     tmp
        lda     #2
        jsr     statmod
        adda    tmp
        tfr     a,b
        clra
        std     hmhp
        std     hhp
        jsr     spmax
        sta     hsp
        lda     #20             ; gold: 20 + d20
        jsr     rnd
        adda    #21
        sta     hgold+2
        lda     #1
        sta     hrally
        sta     hlay
        lda     #2
        sta     hsmite
        jsr     kit
        jsr     clsall
        ldd     #ST_READY
        jsr     msg
        rts

; rollstats: 5 abilities of 4d6 (the lowest die dropped), the best given to
; the calling's most needed (CL_PRIME's order)
rollstats ldx   #nbuf
        clr     cnt
rs1     jsr     roll4d6
        sta     ,x+
        inc     cnt
        lda     cnt
        cmpa    #5
        blo     rs1
        ldb     #4              ; sort them, biggest first (a bubble sort)
rs2     ldx     #nbuf
        lda     #4
        sta     cnt
rs3     lda     ,x
        cmpa    1,x
        bhs     rs4
        pshs    a
        lda     1,x
        sta     ,x
        puls    a
        sta     1,x
rs4     leax    1,x
        dec     cnt
        bne     rs3
        decb
        bne     rs2
        ldb     hclass          ; given out in the calling's order
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB+CL_PRIME
        tfr     d,u
        ldx     #nbuf
        clr     cnt
rs5     ldb     ,u+             ; the next ability in order: the next best roll
        lda     ,x+
        pshs    x
        ldx     #hstat
        sta     b,x
        puls    x
        inc     cnt
        lda     cnt
        cmpa    #5
        blo     rs5
        rts

; roll4d6: 4d6 with the lowest dropped, in A
roll4d6 pshs    x
        clr     tmp             ; sum
        lda     #7
        sta     tmp+1           ; lowest
        lda     #4
        sta     cnt2
r4a     lda     #6
        jsr     rnd
        inca
        cmpa    tmp+1
        bhs     r4b
        sta     tmp+1
r4b     adda    tmp
        sta     tmp
        dec     cnt2
        bne     r4a
        lda     tmp
        suba    tmp+1
        puls    x,pc

; showstats: "STR 16  DEX 12 ..."
showstats clr   cnt
ss1s    lda     cnt
        ldx     #STATNAME
        asla
        ldd     a,x
        jsr     pstr
        lda     #' '
        jsr     putc
        lda     cnt
        ldx     #hstat
        ldb     a,x
        clra
        jsr     emitn
        lda     #' '
        jsr     putc
        inc     cnt
        lda     cnt
        cmpa    #5
        blo     ss1s
        jmp     endtext

; kit: the calling's starting kit into the pack, and the best of it worn
kit     ldb     hclass
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        ldx     CL_KIT,x        ; a list of items (4 bytes), 0 ends it
kt1     lda     ,x
        beq     kt2
        pshs    x
        jsr     additem
        puls    x
        leax    4,x
        bra     kt1
kt2     ldx     #pack           ; wear and wield the first of each that will do
kt3     lda     ,x
        beq     kt8
        pshs    x
        jsr     itent
        lda     IT_CLASS,u
        cmpa    #IC_WEAPON
        bne     kt4
        lda     eqw
        cmpa    #$FF
        bne     kt7
        jsr     canuse
        bcs     kt7
        ldx     ,s
        jsr     slotof
        sta     eqw
        bra     kt7
kt4     cmpa    #IC_ARMOR
        bne     kt5
        lda     eqa
        cmpa    #$FF
        bne     kt7
        ldx     ,s
        jsr     slotof
        sta     eqa
        bra     kt7
kt5     cmpa    #IC_SHIELD
        bne     kt7
        lda     eqs
        cmpa    #$FF
        bne     kt7
        ldx     ,s
        jsr     slotof
        sta     eqs
kt7     puls    x
kt8     leax    4,x
        cmpx    #pack+NPACK*4
        blo     kt3
        rts
