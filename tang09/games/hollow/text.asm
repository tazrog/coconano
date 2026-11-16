; ===========================================================================
; text.asm -- the words: every string is in the extended memory, packed by
; build.py, and printed from there.
;
; A string is a run of bytes ending with 0.  $20-$7E are themselves; $80-$FF
; each stand for a pair of bytes (BPEPAIRS, 128 of them, any of which may
; themselves be pairs); below $20:
;   10 new line   11 new paragraph
;    1 the hero's name     2 the hero's class
;    3 the monster (argm)  4 the monster, counted (argc: "a GHOUL", "two GHOULS")
;    5 the item (argi)     6 the number argn   7 the number argn2
;   14 the direction (argd)  15 the spell (args)
;
; A string's number (16 bits): below $8000 one of the shared ones, whose
; address is at 3 x its number in the extended memory; $8000 and up, an
; offset into the current level's data (at $n0000).
;
; pstr prints one; with `tobuf` set it goes into nbuf instead of to the
; screen (for building item names, and matching what the player typed).
; ===========================================================================

; xaddr: string D's address into xp24
xaddr   tsta
        bmi     xa2
        pshs    d               ; a shared one: its address from the index
        aslb
        rola
        addd    ,s++            ; x 3
        stb     xp24+2
        sta     xp24+1
        lda     #0
        adca    #0
        sta     xp24
        jsr     xseek           ; (its 3 bytes: kept on the stack, not in a
        jsr     xnext           ;   tmp a caller may be using)
        pshs    a
        jsr     xnext
        pshs    a
        jsr     xnext
        sta     xp24+2
        puls    a,b
        stb     xp24
        sta     xp24+1
        rts
xa2     anda    #$7F            ; a level's: its region, + the offset
        std     xp24+1
        lda     curlev
        sta     xp24
        rts

; xseek: ready to read at xp24: on a Nano the extended memory's port set
; there; on a CoCo 2, its place in the RAM under the ROMs (the shared text
; at TEXTRAM, the level now loaded at LVRAM)
xseek   tst     realxm
        beq     xs2
        lda     xp24
        sta     XM0
        lda     xp24+1
        sta     XM1
        lda     xp24+2
        sta     XM2
        rts
xs2     ldd     xp24+1
        tst     xp24
        bne     xs3
        addd    #TEXTRAM
        bra     xs4
xs3     addd    #LVRAM
xs4     std     xptr
        rts

; xnext: the next byte (xseek first), xp24 on.  On a CoCo 2 the ROMs are
; switched out (SAM TY) for the moment it takes, interrupts held off.
xnext   tst     realxm
        beq     xn1
        lda     XMD
        bra     xn2
xn1     pshs    cc,x
        orcc    #$50
        ldx     xptr
        sta     $FFDF           ; all RAM
        lda     ,x+
        sta     $FFDE           ; the ROMs back
        stx     xptr
        puls    cc,x
xn2     inc     xp24+2
        bne     xn9
        inc     xp24+1
        bne     xn9
        inc     xp24
xn9     rts

; xget: the byte at xp24, from wherever the port is (xseek, then xnext)
xget    bsr     xseek
        bra     xnext

; xread: B bytes from xp24 to X
xread   pshs    b
        bsr     xseek
        puls    b
xr1     pshs    b
        bsr     xnext
        sta     ,x+
        puls    b
        decb
        bne     xr1
        rts

; xaddrl: level offset D (in the current level) into xp24
xaddrl  std     xp24+1
        lda     curlev
        sta     xp24
        rts

; ---------------------------------------------------------------------------
; pstr: string D printed (or into nbuf, with tobuf set).  Strings may print
; strings (a name inside a message): each keeps its own base on the pair
; stack, and the outer one's place in the extended memory comes back after.
pstr    pshs    d,x,y,u
        lda     xp24            ; the outer string's place
        ldx     xp24+1
        pshs    a,x
        ldx     dsp             ; this string's base on the pair stack
        pshs    x
        ldd     5,s
        jsr     xaddr
        jsr     xseek
ps1     ldx     dsp             ; a byte: from the pair stack, or the string
        cmpx    ,s
        bls     ps2
        lda     ,-x
        stx     dsp
        bra     ps3
ps2     jsr     xnext
        tsta
        beq     ps9
ps3     tsta
        bpl     ps4
        anda    #$7F            ; a pair: its second byte waits, its first is next
        tfr     a,b
        aslb                    ; (unsigned: abx, never a,x)
        ldx     #BPEPAIRS
        abx
        ldd     ,x
        ldx     dsp
        cmpx    #dstk+38
        bhs     ps3a            ; (too deep: cannot happen)
        stb     ,x+
        stx     dsp
ps3a    bra     ps3
ps4     jsr     emit
        bra     ps1
ps9     puls    x               ; (the base)
        puls    a,x             ; the outer string's place back
        sta     xp24
        stx     xp24+1
        jsr     xseek
        puls    d,x,y,u,pc

; emit: one character of a string: to the screen, or the buffer; or a code
emit    cmpa    #16
        bhs     em8
        cmpa    #10
        beq     em8
        cmpa    #11
        beq     em8
        cmpa    #1
        beq     e_name
        cmpa    #2
        beq     e_class
        cmpa    #3
        beq     e_mon
        cmpa    #12
        beq     e_monc
        cmpa    #4
        beq     e_cnt
        cmpa    #5
        beq     e_item
        cmpa    #6
        beq     e_num
        cmpa    #7
        beq     e_num2
        cmpa    #14
        beq     e_dir
        cmpa    #15
        beq     e_spell
        rts
em8     tst     tobuf
        bne     em9
        jmp     putc
em9     ldx     nbp             ; into the buffer
        cmpx    nbe
        bhs     em10
        cmpa    #11
        bne     em11
        lda     #' '
em11    sta     ,x+
        stx     nbp
em10    rts
e_name  ldx     #hname
        jmp     emitz
e_class ldb     hclass
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        ldd     CL_NAME,x
        jmp     pstr
e_mon   ldx     #ARTLO          ; "the GHOUL", "your REFLECTION", "SER CORVANE"
        bra     emart
e_monc  ldx     #ARTUP          ; "The GHOUL" ...
emart   lda     argm
        pshs    x
        jsr     monent
        puls    x
        lda     MO_ART,u
        asla
        ldd     a,x
        beq     ema1
        jsr     pstr
ema1    lda     argm
        jmp     monname
ARTLO   fdb     0,MS_THE,MS_YOUR
ARTUP   fdb     0,MS_THEC,MS_YOURC
e_cnt   lda     argc            ; one: "a GHOUL", "an IMP" (a boss: by its name)
        cmpa    #1
        bhi     ec1
        lda     argm
        jsr     monent
        lda     MO_ART,u
        cmpa    #1
        bne     e_mon
        lda     MO_FLAGS,u
        bita    #MF_BOSS
        bne     e_mon
        ldd     MO_NAME,u       ; a vowel first: "an"
        jsr     strbuf2
        ldd     #MS_A
        lda     nbuf2
        cmpa    #'A'
        beq     ec0
        cmpa    #'E'
        beq     ec0
        cmpa    #'I'
        beq     ec0
        cmpa    #'O'
        beq     ec0
        cmpa    #'U'
        bne     ec0a
ec0     ldd     #MS_AN
        bra     ec0b
ec0a    ldd     #MS_A
ec0b    jsr     pstr
        lda     argm
        jmp     monname
ec1     ldx     #NUMWORDS       ; "two ", "three " ...
        asla
        ldd     a,x
        jsr     pstr
        lda     argm
        jmp     monplur
e_item  ldx     #argi
        jmp     itemname
e_num   ldd     argn
        jmp     emitn
e_num2  ldd     argn2
        jmp     emitn
e_dir   ldb     argd
        ldx     #DIRNAMES
        aslb
        abx
        ldd     ,x
        jmp     pstr
e_spell ldb     args
        lda     #SP_SIZE
        mul
        addd    #SPELLTAB
        tfr     d,x
        ldd     SP_NAME,x
        jmp     pstr

; emitz: the 0-ended text at X, a character at a time
emitz   lda     ,x+
        beq     ez9
        pshs    x
        jsr     em8
        puls    x
        bra     emitz
ez9     rts

; emitn: a number (D) as digits through emit, without using nbuf
emitn   ldu     #p10
        clr     nzf
ten1     pshs    d
        clr     ndig
en2     ldd     ,s
        subd    ,u
        bcs     en3
        std     ,s
        inc     ndig
        bra     en2
en3     puls    d
        pshs    d
        lda     ndig
        bne     en4
        tst     nzf
        bne     en4
        cmpu    #p10+8
        bne     en5
en4     adda    #'0'
        pshs    u
        jsr     em8
        puls    u
        inc     nzf
en5     puls    d
        leau    2,u
        cmpu    #p10+10
        blo     ten1
        rts

; ---------------------------------------------------------------------------
; msg: shared string D, then the end of the paragraph's line
msg     jsr     pstr
        jmp     endtext
; say: shared string D, ending the line (the same; kept for readability)
say     equ     msg

; prdec: D in decimal into the text
prdec   jsr     emitn
        rts

; monname: monster A's name; monplur its plural
monname ldb     #MO_SIZE
        mul
        addd    #MONTAB
        tfr     d,x
        ldd     MO_NAME,x
        jmp     pstr
monplur ldb     #MO_SIZE
        mul
        addd    #MONTAB
        tfr     d,x
        ldd     MO_PLUR,x
        jmp     pstr

; ---------------------------------------------------------------------------
; itemname: the name of the item at X (4 bytes), into the text: "+2 FLAMING
; LONGSWORD", "WAND OF FROST (5)", "DIARY PAGE (3)", or a named treasure
itemname pshs   x
        lda     ,x              ; its table entry
        jsr     itent
        stu     itmp
        puls    x
        lda     1,x             ; an enchantment: "+n "
        anda    #$0F
        beq     in1
        pshs    a,x
        lda     #'+'
        jsr     em8
        puls    a
        adda    #'0'
        jsr     em8
        lda     #' '
        jsr     em8
        puls    x
in1     ldu     itmp
        lda     IT_CLASS,u      ; a weapon's ego before its name
        cmpa    #IC_WEAPON
        bne     in2
        lda     1,x
        lsra
        lsra
        lsra
        lsra
        beq     in2
        pshs    x
        ldx     #EGOW
        asla
        ldd     a,x
        jsr     pstr
        lda     #' '
        jsr     em8
        puls    x
in2     ldu     itmp
        pshs    x
        ldd     IT_NAME,u
        jsr     pstr
        puls    x
        ldu     itmp            ; an armour's ego after it
        lda     IT_CLASS,u
        cmpa    #IC_ARMOR
        beq     in3
        cmpa    #IC_SHIELD
        bne     in4
in3     lda     1,x
        lsra
        lsra
        lsra
        lsra
        beq     in4
        pshs    x
        pshs    a
        lda     #' '
        jsr     em8
        puls    a
        ldx     #EGOA
        asla
        ldd     a,x
        jsr     pstr
        puls    x
in4     ldb     3,x             ; a stack: how many
        beq     in4a
        incb
        bra     in5
in4a    ldu     itmp            ; charges, or the page's number
        lda     IT_CLASS,u
        cmpa    #IC_WAND
        beq     in4b
        lda     IT_EFF,u
        cmpa    #EF_PAGE
        bne     in9
in4b    ldb     2,x
in5     pshs    b
        lda     #' '
        jsr     em8
        lda     #'('
        jsr     em8
        puls    b
        clra
        jsr     emitn
        lda     #')'
        jsr     em8
in9     rts

; itent: item id A's table entry in U
itent   ldb     #IT_SIZE
        mul
        addd    #ITEMTAB
        tfr     d,u
        rts

; ---------------------------------------------------------------------------
; tonbuf: the item at X's name built in nbuf (0-ended, capitals)
tonbuf  pshs    x
        ldx     #nbuf+38
        stx     nbe
        ldx     #nbuf
        stx     nbp
        lda     #1
        sta     tobuf
        puls    x
        jsr     itemname
        clr     tobuf
        ldx     nbp
        clr     ,x
        ldx     #nbuf           ; capitals (lower case from the text: up)
tb1     lda     ,x
        beq     tb9
        cmpa    #'a'
        blo     tb2
        cmpa    #'z'
        bhi     tb2
        suba    #$20
        sta     ,x
tb2     leax    1,x
        bra     tb1
tb9     rts

; strbuf2: the first letter of string D, in nbuf2 (without disturbing nbuf)
strbuf2 pshs    d
        lda     tobuf
        ldx     nbp
        ldu     nbe
        pshs    a,x,u
        ldx     #nbuf2+38
        stx     nbe
        ldx     #nbuf2
        stx     nbp
        lda     #1
        sta     tobuf
        ldd     5,s
        jsr     pstr
        puls    a,x,u
        sta     tobuf
        stx     nbp
        stu     nbe
        puls    d,pc

; strbuf: string D into nbuf, the same way (for matching monster names)
strbuf  pshs    d
        ldx     #nbuf+38
        stx     nbe
        ldx     #nbuf
        stx     nbp
        lda     #1
        sta     tobuf
        puls    d
        jsr     pstr
        clr     tobuf
        ldx     nbp
        clr     ,x
        ldx     #nbuf
        bra     tb1
