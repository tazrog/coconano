; ===========================================================================
; parse.asm -- what the player typed: words, the verb, and what to do.
;
; A line is cut into up to four words (the little ones -- THE, A, AT, TO,
; WITH and so on -- dropped), the first looked up in VERBTAB (every verb and
; its other words: GET, TAKE; ATTACK, KILL, HIT...).  Then the room's hooks
; have their say (event.asm), and if they leave it to the default, the verb's
; own routine runs.  In a fight only some verbs may be used, and a move is
; an attempt to flee.
; ===========================================================================

; parse: inbuf into words; the verb into verb, the first other word at nounp
parse   ldx     #words          ; the words, cleared
pa0     clr     ,x+
        cmpx    #words+4*12
        blo     pa0
        clr     nwords
        clr     verb
        ldd     #0
        std     nounp
        ldx     #inbuf
pa1     lda     ,x              ; skip spaces
        beq     pa8
        cmpa    #' '
        bne     pa2
        leax    1,x
        bra     pa1
pa2     lda     nwords          ; a word: into words[n]
        cmpa    #4
        bhs     pa8
        ldb     #12
        mul
        addd    #words
        tfr     d,u
        clr     cnt
pa3     lda     ,x
        beq     pa4
        cmpa    #' '
        beq     pa4
        ldb     cnt
        cmpb    #11
        bhs     pa3a
        sta     ,u+
        inc     cnt
pa3a    leax    1,x
        bra     pa3
pa4     clr     ,u
        pshs    x
        lda     nwords          ; a little word: forget it (but not the verb's)
        beq     pa5
        ldb     #12
        mul
        addd    #words
        tfr     d,u
        jsr     noise
        bcs     pa6
pa5     inc     nwords
        puls    x
        bra     pa1
pa6     clr     ,u              ; (forgotten)
        puls    x
        bra     pa1
pa8     lda     nwords
        beq     pa9
        ldx     #words          ; the verb
        jsr     findverb
        sta     verb
        lda     nwords
        cmpa    #2
        blo     pa9
        ldd     #words+12
        std     nounp
        lda     verb            ; LOOK AT something: EXAMINE it
        cmpa    #VB_LOOK
        bne     pa8a
        lda     #VB_EXAMINE
        sta     verb
pa8a    cmpa    #VB_PICK        ; PICK UP something: GET it
        bne     pa9
        ldx     #words+12
        ldu     #s_up
        jsr     wordeq
        bne     pa9
        lda     #VB_GET
        sta     verb
        ldd     #words+24
        std     nounp
        lda     nwords
        cmpa    #3
        bhs     pa9
        ldd     #0
        std     nounp
pa9     rts
s_up    fcc     "UP"
        fcb     0

; v_go: GO (WALK, CLIMB) a way
v_go    ldx     nounp
        beq     vgo8
        jsr     findverb
        cmpa    #VB_D
        bhi     vgo8
        tsta
        beq     vgo8
        sta     verb
        jmp     v_move
vgo8    ldd     #MS_NOWAY
        jmp     msg

; noise: is the word at U a little one to drop?  carry set if so
noise   ldx     #NOISE
no1     tst     ,x
        beq     no9
        jsr     wordeq
        beq     no8
no2     tst     ,x+             ; to the next in the list
        bne     no2
        bra     no1
no8     orcc    #1
        rts
no9     andcc   #$FE
        rts
NOISE   fcc     "THE"
        fcb     0
        fcc     "A"
        fcb     0
        fcc     "AN"
        fcb     0
        fcc     "AT"
        fcb     0
        fcc     "TO"
        fcb     0
        fcc     "WITH"
        fcb     0
        fcc     "ON"
        fcb     0
        fcc     "IN"
        fcb     0
        fcc     "INTO"
        fcb     0
        fcc     "FROM"
        fcb     0
        fcc     "MY"
        fcb     0
        fcc     "SOME"
        fcb     0
        fcb     0

; wordeq: the 0-ended word at U the same as the one at X?  Z set if so
wordeq  pshs    x,u
we1     lda     ,x+
        cmpa    ,u+
        bne     we9
        tsta
        bne     we1
we9     puls    x,u,pc

; findverb: the verb (VB_) of the word at X, 0 if none.  VERBTAB: a length,
; the letters, the verb; a length of 0 ends it.  An exact match first; failing
; that, for a word of 4 letters or more, the start of one (NORT for NORTH)
findverb clr    fvpre
        bsr     fv0
        tsta
        bne     fv99
        inc     fvpre
        bsr     fv0
fv99    rts
fv0     ldu     #VERBTAB
fv1     ldb     ,u
        beq     fv9
        pshs    x,u
        leau    1,u
        clr     cnt
fv2     lda     ,x+
        beq     fv4             ; the word ended
        cmpa    ,u+
        bne     fv5
        inc     cnt
        decb
        bne     fv2
        lda     ,x              ; the table's word ended: so must the typed one
        bne     fv5
        bra     fv6
fv4     tst     fvpre           ; the typed word ended first: a start only on
        beq     fv5             ;   the second pass, and of 4 letters at least
        lda     cnt
        cmpa    #4
        blo     fv5
fv6     puls    x,u
        ldb     ,u
        leau    1,u
        lda     b,u
        rts
fv5     puls    x,u
        ldb     ,u
        leau    b,u
        leau    2,u
        bra     fv1
fv9     clra
        rts

; nounis: the noun (the first word after the verb) begins with the 4 letters
; at X (spaces pad shorter keys)?  Z set if so.  No noun: never.
nounis  ldu     nounp
        beq     ni8
        ldb     #4
ni1     lda     ,x+
        cmpa    #' '
        beq     ni7             ; (the key ended: matched so far)
        cmpa    ,u+
        bne     ni8
        decb
        bne     ni1
ni7     orcc    #4
        rts
ni8     andcc   #$FB
        rts

; ---------------------------------------------------------------------------
; command: carry out the line just parsed
command tst     nwords          ; (an empty line: nothing)
        bne     co0
        rts
co0     lda     verb
        bne     co1
        ldd     #MS_HUH         ; not a verb
        jmp     msg
co1     tst     fight           ; in a fight: only some will do
        beq     co3
        ldx     #FIGHTVERBS
co2     lda     ,x+
        beq     co2a
        cmpa    verb
        beq     co3
        bra     co2
co2a    lda     verb            ; a move: an attempt to flee
        cmpa    #VB_D
        bhi     co2b
        jmp     doflee
co2b    ldd     #MS_BUSY
        jmp     msg
co3     jsr     hooks           ; the room's own
        lda     evdone
        cmpa    #EVR_DEFAULT
        beq     co4
        rts
co4     ldb     verb
        decb
        ldx     #VERBJ
        aslb
        abx
        jmp     [,x]

; the verbs that may be used in a fight
FIGHTVERBS fcb  VB_ATTACK,VB_CAST,VB_DRINK,VB_USE,VB_READ,VB_EAT,VB_FLEE,VB_LOOK
        fcb     VB_EXAMINE,VB_INV,VB_CHAR,VB_MAP,VB_HELP,VB_RALLY,VB_SMITE,VB_LAY
        fcb     VB_TURN,VB_RING,VB_EQUIP,VB_THROW,VB_SAY,VB_QUIT,VB_SCORE,VB_CASE,0

; ---------------------------------------------------------------------------
; the main loop
mainlp  jsr     getline
        jsr     parse
        jsr     command
        tst     dead
        bne     ml8
        tst     won
        bne     ml9
        tst     fight           ; a fight under way: their turn, if the hero acted
        beq     mainlp
        tst     acted
        beq     mainlp
        jsr     foeturn
        tst     dead
        bne     ml8
        bra     mainlp
ml8     jmp     death
ml9     jmp     victory
