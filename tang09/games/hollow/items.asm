; ===========================================================================
; items.asm -- the pack, what lies on the floor, getting and dropping,
; equipping, the treasure that monsters and chests leave, the merchant, and
; the character sheet.
;
; An item is 4 bytes: its id (I_, the entry in ITEMTAB; 0 is nothing), its
; enchantment (low nibble) and ego (high), its charges (a wand) or number (a
; diary page), and how many more of it there are (potions, scrolls, food,
; gems and treasures stack in one slot: 0 is just the one).  The pack holds NPACK of them; eqw..eqm are the
; pack slots of what is wielded and worn ($FF nothing).  What lies about is
; a room's fixed items (in the level's data, taken ones marked in the room's
; state) and the `floor` list (dropped things and treasure: level, room,
; item).
; ===========================================================================

; ---- helpers ------------------------------------------------------------------
; hasitem: is item id A in the pack?  carry set if so, X at its slot
hasitem ldx     #pack
hi1     cmpa    ,x
        beq     hi8
        leax    4,x
        cmpx    #pack+NPACK*4
        blo     hi1
        andcc   #$FE
        rts
hi8     orcc    #1
        rts

; argitem: the item at X into argi (one of it: what is said, or dropped)
argitem ldd     ,x
        std     argi
        lda     2,x
        sta     argi+2
        clr     argi+3
        rts

; slotof: the pack slot number (0-23) of the item at X, in A
slotof  tfr     x,d
        subd    #pack
        lsrb
        lsrb
        tfr     b,a
        rts

; slotad: pack slot A's address in X ($FF: X 0)
slotad  cmpa    #$FF
        beq     sa9
        ldb     #4
        mul
        addd    #pack
        tfr     d,x
        rts
sa9     ldx     #0
        rts

; additem: the item at X into the pack (carry set if it is full); a thing
; that stacks joins its fellows' slot, up to 99
additem pshs    x
        lda     ,x
        jsr     stackq
        bcc     ad0
        ldx     ,s
        ldu     #pack
ads1    lda     ,u
        cmpa    ,x
        bne     ads2
        ldd     1,u
        cmpd    1,x
        bne     ads2
        lda     3,u
        adda    3,x
        inca
        cmpa    #99
        bhs     ads2
        sta     3,u
        puls    x
        andcc   #$FE
        rts
ads2    leau    4,u
        cmpu    #pack+NPACK*4
        blo     ads1
ad0     ldu     #pack
ad1     tst     ,u
        beq     ad2
        leau    4,u
        cmpu    #pack+NPACK*4
        blo     ad1
        puls    x
        orcc    #1
        rts
ad2     puls    x
        ldd     ,x
        std     ,u
        ldd     2,x
        std     2,u
        andcc   #$FE
        rts

; giveit: item at X into the pack, or onto the floor if the pack is full
; (and say which)
giveit  jsr     argitem
        jsr     additem
        bcs     gi1
        ldd     #MS_GOTIT
        jmp     msg
gi1     jsr     tofloor
        ldd     #MS_PACKFULL2
        jmp     msg

; tofloor: argi onto the floor here
tofloor ldx     #floor
tf1     tst     ,x
        beq     tf2
        leax    6,x
        cmpx    #floor+NFLOOR*6
        blo     tf1
        ldx     #floor          ; (full: the oldest goes)
tf2     lda     curlev
        sta     ,x
        lda     curroom
        sta     1,x
        ldd     argi
        std     2,x
        ldd     argi+2
        std     4,x
        rts

; stackq: does item id A stack (a potion, scroll, gem, treasure or food)?
; carry set if so
stackq  jsr     itent
        lda     IT_CLASS,u
        cmpa    #IC_POTION
        blo     sq9
        cmpa    #IC_FOOD
        bhi     sq9
        cmpa    #IC_WAND
        beq     sq9
        orcc    #1
        rts
sq9     andcc   #$FE
        rts

; delslot: pack slot at X emptied (unequipped first); of a stack, one taken
delslot tst     3,x
        beq     dls0
        dec     3,x
        rts
dls0    pshs    x
        jsr     slotof
        ldx     #eqw
        ldb     #5
ds1i    cmpa    ,x
        bne     ds2i
        clr     ,x
        dec     ,x              ; ($FF)
ds2i    leax    1,x
        decb
        bne     ds1i
        puls    x
        clr     ,x
        clr     1,x
        clr     2,x
        clr     3,x
        rts

; ---- matching what was typed ---------------------------------------------------
; matchit: does the noun name the item at X?  (each word of its name tried:
; the noun the start of it, 3 letters at least, or all of it)  Z set if so
matchit pshs    x
        jsr     tonbuf
        puls    x
        ldu     #nbuf
mt1     lda     ,u              ; the next word of the name
        beq     mt8
        cmpa    #' '
        bne     mt2
        leau    1,u
        bra     mt1
mt2     pshs    u
        ldy     nounp
        clr     mcnt
mt3     lda     ,y+
        beq     mt5             ; the noun ended
        cmpa    ,u+
        bne     mt6
        inc     mcnt
        bra     mt3
mt5     lda     ,u              ; whole word, or 3 letters of it
        beq     mt7
        cmpa    #' '
        beq     mt7
        cmpa    #'('
        beq     mt7
        lda     mcnt
        cmpa    #3
        bhs     mt7
mt6     puls    u               ; not this word: the next
mt6a    lda     ,u
        beq     mt8
        cmpa    #' '
        beq     mt1
        leau    1,u
        bra     mt6a
mt7     puls    u
        orcc    #4
        rts
mt8     andcc   #$FB
        rts

; findpack: the first pack item the noun names: X at it, carry clear; carry
; set if none
findpack ldx    #pack
fp1     tst     ,x
        beq     fp2
        pshs    x
        jsr     matchit
        puls    x
        beq     fp8
fp2     leax    4,x
        cmpx    #pack+NPACK*4
        blo     fp1
        orcc    #1
        rts
fp8     andcc   #$FE
        rts

; ---- what lies here ---------------------------------------------------------------
; fixedn: this room's fixed item n (cnt), as it is for this hero, copied to
; argi; carry set if there is no such item or it has been taken
fixedn  ldd     room+RM_ITEM
        beq     fx8
        pshs    d
        lda     cnt
        ldb     #4
        mul
        addd    ,s++
        jsr     xaddrl
        ldx     #argi
        ldb     #4
        jsr     xread
        lda     argi
        beq     fx8             ; (the end of the list)
        cmpa    #$FF
        beq     fx8
        ldx     rsp             ; taken?
        ldb     cnt
        jsr     dirbit
        bita    1,x
        bne     fx7
        lda     argi            ; a class gift: what it is for this class
        cmpa    #I_CLASSGIFT
        bne     fx6
        lda     argi+2          ; set 1-3: GIFTTAB + ((set-1) x 6 + class) x 4
        deca
        ldb     #6
        mul
        addb    hclass
        lslb
        lslb
        ldx     #GIFTTAB
        abx
        jsr     argitem
fx6     andcc   #$FE
        rts
fx7     andcc   #$FE            ; taken: say so with A 0
        clr     argi
        rts
fx8     orcc    #1
        rts

; here: "Lying here: ..." -- the fixed items not taken, and the floor's
here    clr     cnt2            ; how many listed
        clr     cnt
he1     jsr     fixedn
        bcs     he3
        tst     argi
        beq     he2
        jsr     he_one
he2     inc     cnt
        lda     cnt
        cmpa    #8
        blo     he1
he3     ldx     #floor
he4     lda     ,x
        cmpa    curlev
        bne     he5
        lda     1,x
        cmpa    curroom
        bne     he5
        pshs    x
        leax    2,x
        jsr     argitem
        jsr     he_one
        puls    x
he5     leax    6,x
        cmpx    #floor+NFLOOR*6
        blo     he4
        tst     cnt2
        beq     he9
        lda     #'.'
        jsr     putc
        jmp     endtext
he9     rts
he_one  tst     cnt2            ; one item in the list
        bne     ho1
        ldd     #MS_HERE
        jsr     pstr
        bra     ho2
ho1     lda     #','
        jsr     putc
        lda     #' '
        jsr     putc
ho2     inc     cnt2
        ldx     #argi
        jmp     itemname

; ---------------------------------------------------------------------------
; v_get: GET something (or ALL)
v_get   ldd     nounp
        bne     vg1
        ldd     #MS_GETWHAT
        jmp     msg
vg1     ldx     nounp
        ldu     #s_all
        jsr     wordeq
        beq     vgall
        jsr     getone
        bcc     vg9
        ldd     #MS_NOTHERE
        jmp     msg
vg9     rts
vgall   clr     tmp3            ; how many taken
vga1    jsr     getany
        bcs     vga2
        inc     tmp3
        tst     tmp3+1          ; (stop if the pack filled)
        beq     vga1
vga2    tst     tmp3
        bne     vg9
        ldd     #MS_NOTHERE
        jmp     msg
s_all   fcc     "ALL"
        fcb     0

; getone: the item here the noun names, into the pack; carry set if none
getone  clr     cnt             ; the fixed ones
go1     jsr     fixedn
        bcs     go4
        tst     argi
        beq     go3
        ldx     #argi
        jsr     matchit
        beq     gofix
go3     inc     cnt
        lda     cnt
        cmpa    #8
        blo     go1
go4     ldx     #floor          ; the floor's
go5     lda     ,x
        cmpa    curlev
        bne     go6
        lda     1,x
        cmpa    curroom
        bne     go6
        pshs    x
        leax    2,x
        jsr     matchit
        puls    x
        beq     goflr
go6     leax    6,x
        cmpx    #floor+NFLOOR*6
        blo     go5
        orcc    #1
        rts
gofix   ldx     #argi           ; take fixed item cnt
        jsr     additem
        bcs     gofull
        ldx     rsp
        ldb     cnt
        jsr     dirbit
        ora     1,x
        sta     1,x
        bra     gook
goflr   pshs    x
        leax    2,x
        jsr     argitem
        jsr     additem
        puls    x
        bcs     gofull
        clr     ,x
gook    ldd     #MS_TAKEN
        jsr     msg
        andcc   #$FE
        rts
gofull  ldd     #MS_PACKFULL
        jsr     msg
        lda     #1
        sta     tmp3+1
        andcc   #$FE
        rts

; getany: the first thing lying here, into the pack (GET ALL); carry set if none
getany  clr     tmp3+1
        clr     cnt
ga1     jsr     fixedn
        bcs     ga3
        tst     argi
        bne     gofix
        inc     cnt
        lda     cnt
        cmpa    #8
        blo     ga1
ga3     ldx     #floor
ga4     lda     ,x
        cmpa    curlev
        bne     ga5
        lda     1,x
        cmpa    curroom
        beq     goflr
ga5     leax    6,x
        cmpx    #floor+NFLOOR*6
        blo     ga4
        orcc    #1
        rts

; v_drop: DROP something
v_drop  jsr     packarg
        bcs     vd9
        jsr     argitem
        jsr     delslot
        jsr     tofloor
        ldd     #MS_DROPPED
        jmp     msg
vd9     rts

; packarg: the pack item the noun names (X, carry clear), or a message and
; carry set
packarg ldd     nounp
        bne     pk1
        ldd     #MS_WHICH
        jsr     msg
        orcc    #1
        rts
pk1     jsr     findpack
        bcc     pk9
        ldd     #MS_NOTCARRIED
        jsr     msg
        orcc    #1
pk9     rts

; ---------------------------------------------------------------------------
; v_equip: EQUIP (WIELD, WEAR) something
v_equip jsr     packarg
        bcs     ve9
        stx     tmp4
        jsr     argitem
        lda     ,x
        jsr     itent
        lda     IT_CLASS,u
        cmpa    #IC_WEAPON
        beq     ve_w
        cmpa    #IC_ARMOR
        beq     ve_a
        cmpa    #IC_SHIELD
        beq     ve_s
        cmpa    #IC_RING
        beq     ve_r
        cmpa    #IC_AMULET
        beq     ve_m
        ldd     #MS_CANTEQUIP
        jmp     msg
ve_w    jsr     canuse
        bcs     ve_no
        ldx     tmp4
        jsr     slotof
        sta     eqw
        lda     IT_FLAGS,u      ; two hands: the shield comes off
        bita    #IF_TWO
        beq     ve_ok
        lda     #$FF
        sta     eqs
        bra     ve_ok
ve_a    jsr     canuse
        bcs     ve_no
        ldx     tmp4
        jsr     slotof
        sta     eqa
        bra     ve_ok
ve_s    jsr     canuse
        bcs     ve_no
        lda     eqw             ; not with a weapon in both hands
        jsr     slotad
        beq     ve_s1
        lda     ,x
        jsr     itent
        lda     IT_FLAGS,u
        bita    #IF_TWO
        beq     ve_s1
        ldd     #MS_TWOHAND
        jmp     msg
ve_s1   ldx     tmp4
        jsr     slotof
        sta     eqs
        bra     ve_ok
ve_r    ldx     tmp4
        jsr     slotof
        sta     eqr
        bra     ve_ok
ve_m    ldx     tmp4
        jsr     slotof
        sta     eqm
ve_ok   ldd     #MS_EQUIPPED
        jsr     msg
        lda     #1
        sta     dirty
        sta     acted
        lda     hsp             ; (spell points may now be over the most)
        pshs    a
        jsr     spmax
        cmpa    ,s+
        bhs     ve9
        sta     hsp
ve9     rts
ve_no   ldd     #MS_CANTUSE
        jmp     msg

; canuse: may this hero's class use the item whose entry is at U?  carry set if not
canuse  ldb     hclass
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        lda     IT_CLASS,u
        cmpa    #IC_WEAPON
        bne     cu2
        lda     IT_WK,u
        anda    CL_WEAP,x
        beq     cu8
        bra     cu7
cu2     cmpa    #IC_ARMOR
        bne     cu3
        lda     IT_KIND,u
        cmpa    CL_ARMOR,x
        bhi     cu8
        bra     cu7
cu3     cmpa    #IC_SHIELD
        bne     cu7
        tst     CL_SHIELD,x
        beq     cu8
cu7     andcc   #$FE
        rts
cu8     orcc    #1
        rts

; v_remove: REMOVE something worn or wielded
v_remove jsr    packarg
        bcs     vr9
        jsr     argitem
        jsr     slotof
        ldx     #eqw
        ldb     #5
vr1     cmpa    ,x
        beq     vr2
        leax    1,x
        decb
        bne     vr1
        ldd     #MS_NOTWORN
        jmp     msg
vr2     clr     ,x
        dec     ,x
        lda     #1
        sta     dirty
        ldd     #MS_REMOVED
        jmp     msg
vr9     rts

; ---------------------------------------------------------------------------
; v_inv: the pack
v_inv   jsr     endtext
        ldd     #MS_PACK
        jsr     msg
        clr     cnt2
        ldx     #pack
vi1     tst     ,x
        beq     vi4
        pshs    x
        inc     cnt2
        ldd     #MS_DASH
        jsr     pstr
        ldx     ,s
        jsr     itemname
        ldx     ,s              ; worn or wielded?
        jsr     slotof
        ldx     #eqw
        ldb     #5
vi2     cmpa    ,x
        beq     vi3
        leax    1,x
        decb
        bne     vi2
        bra     vi3a
vi3     ldd     #MS_INUSE
        jsr     pstr
vi3a    jsr     endtext
        puls    x
vi4     leax    4,x
        cmpx    #pack+NPACK*4
        blo     vi1
        tst     cnt2
        bne     vi5
        ldd     #MS_EMPTY
        jsr     msg
vi5     lda     hgold           ; gold
        bne     vi6
        ldd     hgold+1
        beq     vi9
vi6     jsr     goldtext
vi9     rts

; goldtext: "Gold: n"
goldtext ldd    #MS_GOLD
        jsr     pstr
        jsr     prgold
        jmp     endtext

; prgold: the gold (24 bits) in decimal
prgold  lda     hgold           ; (above 65535: in thousands, rounded down)
        beq     pg1
        ldd     hgold
        lsra
        rorb
        lsra
        rorb                    ; /1024 near enough: shown as "nK"
        jsr     emitn
        lda     #'K'
        jmp     em8
pg1     ldd     hgold+1
        jmp     emitn

; addgold: D more gold
addgold addd    hgold+1
        std     hgold+1
        bcc     ag9
        inc     hgold
ag9     rts

; ---------------------------------------------------------------------------
; v_char: the character sheet
v_char  jsr     clsall
        jsr     status
        ldd     #MS_SHEET1      ; "NAME the CLASS, level n"
        clra
        ldb     hlev
        std     argn
        ldd     #MS_SHEET1
        jsr     msg
        ldd     hxp             ; experience, and the next level's
        std     argn
        ldb     hlev
        cmpb    #MAXLEV
        bhs     vc1
        ldx     #XPTAB
        aslb
        abx
        ldd     ,x
        std     argn2
        ldd     #MS_SHEETXP
        bra     vc2
vc1     ldd     #MS_SHEETXPM
vc2     jsr     msg
        ldx     #hstat          ; the abilities
        ldu     #STATNAME
        clr     cnt
vc3     lda     cnt
        ldx     #STATNAME
        asla
        ldd     a,x
        jsr     pstr
        lda     #' '
        jsr     putc
        lda     cnt
        jsr     statv
        tfr     a,b
        clra
        jsr     emitn
        lda     #' '
        jsr     putc
        inc     cnt
        lda     cnt
        cmpa    #5
        blo     vc3
        jsr     endtext
        jsr     tohit           ; to hit, damage, attacks
        tfr     a,b
        sex
        std     argn
        jsr     attacks
        clra
        std     argn2
        ldd     #MS_SHEETHIT
        jsr     pstr
        jsr     dmgtext
        ldd     #MS_SHEETATK
        jsr     msg
        ; what is in hand and worn
        ldx     #MS_WIELD
        lda     eqw
        jsr     sheetslot
        ldx     #MS_WEAR
        lda     eqa
        jsr     sheetslot
        ldx     #MS_SHLD
        lda     eqs
        jsr     sheetslot
        ldx     #MS_RINGS
        lda     eqr
        jsr     sheetslot
        ldx     #MS_AMUL
        lda     eqm
        jsr     sheetslot
        jsr     goldtext
        jsr     treasure        ; gems and treasures, and their worth
        jsr     magicitems      ; the rest of the magic carried
        ldd     #MS_ANYKEY
        jsr     pstr
        jsr     endtext
        jsr     getkey
        jsr     clsall
        jsr     status
        jmp     v_inv

; sheetslot: "Weapon: name" (X the label's string, A the pack slot)
sheetslot pshs  a
        tfr     x,d
        jsr     pstr
        puls    a
        jsr     slotad
        beq     ss8
        jsr     itemname
        jmp     endtext
ss8     ldd     #MS_NOTHINGT
        jmp     msg

; treasure: "Treasure: n gems and treasures worth m gold."
treasure ldd    #0
        std     argn2
        clr     argn
        clr     argn+1
        ldx     #pack
tr1     lda     ,x
        beq     tr2
        pshs    x
        jsr     itent
        lda     IT_CLASS,u
        cmpa    #IC_GEM
        beq     tr1a
        cmpa    #IC_ART
        bne     tr1b
tr1a    ldb     3,x             ; (each of a stack)
        incb
tr1c    pshs    b
        ldd     argn
        addd    #1
        std     argn
        ldd     IT_VAL,u
        addd    argn2
        std     argn2
        puls    b
        decb
        bne     tr1c
tr1b    puls    x
tr2     leax    4,x
        cmpx    #pack+NPACK*4
        blo     tr1
        ldd     argn
        beq     tr9
        ldd     #MS_TREASURE
        jmp     msg
tr9     rts

; magicitems: "Magic carried: ..." -- potions, scrolls, wands, rings and
; amulets not in use, and the quest's things
magicitems clr  cnt2
        ldx     #pack
mi1     lda     ,x
        beq     mi4
        pshs    x
        jsr     itent
        lda     IT_CLASS,u
        cmpa    #IC_POTION
        blo     mi3
        cmpa    #IC_GEM
        beq     mi3
        cmpa    #IC_ART
        beq     mi3
        cmpa    #IC_FOOD
        beq     mi3
        tst     cnt2
        bne     mi2
        ldd     #MS_MAGIC
        jsr     pstr
        bra     mi2a
mi2     lda     #','
        jsr     putc
        lda     #' '
        jsr     putc
mi2a    inc     cnt2
        ldx     ,s
        jsr     itemname
mi3     puls    x
mi4     leax    4,x
        cmpx    #pack+NPACK*4
        blo     mi1
        tst     cnt2
        beq     mi9
        lda     #'.'
        jsr     putc
        jmp     endtext
mi9     rts

; dmgtext: the damage the weapon in hand does, "1D8+3"
dmgtext lda     eqw
        jsr     slotad
        bne     dt1
        ldd     #MS_FISTS
        jmp     pstr
dt1     pshs    x
        lda     ,x
        jsr     itent
        lda     IT_DN,u
        adda    #'0'
        jsr     em8
        lda     #'D'
        jsr     em8
        ldb     IT_DS,u
        clra
        jsr     emitn
        puls    x
        jsr     dmgbonus        ; the bonus on top
        tstb
        beq     dt9
        bmi     dt2
        pshs    b
        lda     #'+'
        jsr     em8
        puls    b
        clra
        jmp     emitn
dt2     pshs    b
        lda     #'-'
        jsr     em8
        puls    b
        negb
        clra
        jmp     emitn
dt9     rts

; ---------------------------------------------------------------------------
; v_exam: LOOK AT / EXAMINE something: the room's scenery, an item here or
; carried, a monster in the fight
v_exam  ldd     nounp
        bne     vx1
        jmp     vl1
vx1     ldd     room+RM_SCEN    ; the scenery
        beq     vx4
        std     tmp2
vx2     ldd     tmp2
        jsr     xaddrl
        ldx     #nbuf+32
        ldb     #6
        jsr     xread
        tst     nbuf+32
        beq     vx4
        ldx     #nbuf+32
        jsr     nounis
        beq     vx3
        ldd     tmp2
        addd    #6
        std     tmp2
        bra     vx2
vx3     ldd     nbuf+36
        jmp     msg
vx4     jsr     findpack        ; carried
        bcs     vx5
        jmp     describeit
vx5     jsr     getlook         ; lying here
        bcs     vx6
        ldx     #argi
        jmp     describeit
vx6     tst     fight           ; a foe
        beq     vx8
        lda     fmon
        jsr     monent
        ldd     MO_DESC,u
        jmp     msg
vx8     ldd     #MS_NOSEE
        jmp     msg

; getlook: the item here the noun names, copied to argi (carry set: none)
getlook clr     cnt
gl1i    jsr     fixedn
        bcs     gl3i
        tst     argi
        beq     gl2i
        ldx     #argi
        jsr     matchit
        beq     gl8i
gl2i    inc     cnt
        lda     cnt
        cmpa    #8
        blo     gl1i
gl3i    ldx     #floor
gl4i    lda     ,x
        cmpa    curlev
        bne     gl5i
        lda     1,x
        cmpa    curroom
        bne     gl5i
        pshs    x
        leax    2,x
        jsr     matchit
        puls    x
        bne     gl5i
        leax    2,x
        jsr     argitem
gl8i    andcc   #$FE
        rts
gl5i    leax    6,x
        cmpx    #floor+NFLOOR*6
        blo     gl4i
        orcc    #1
        rts

; describeit: the item at X described: its own words if it has them, else
; what it is (a weapon's damage, an armour's protection, a thing's worth)
describeit jsr  argitem
        lda     ,x
        jsr     itent
        ldd     IT_DESC,u
        beq     di1
        jmp     msg
di1     lda     IT_CLASS,u
        cmpa    #IC_WEAPON
        bne     di2
        clra
        ldb     IT_DN,u
        std     argn
        ldb     IT_DS,u
        std     argn2
        ldd     #MS_ISWEAPON
        bra     di9
di2     cmpa    #IC_ARMOR
        beq     di3
        cmpa    #IC_SHIELD
        bne     di4
di3     ldb     argi+1          ; its protection, and its enchantment
        andb    #$0F
        addb    IT_AC,u
        clra
        std     argn
        ldd     #MS_ISARMOR
        bra     di9
di4     jsr     itemval
        std     argn
        ldd     #MS_ISWORTH
di9     jmp     msg

; itemval: argi's worth in gold, in D
itemval lda     argi
        jsr     itent
        ldd     IT_VAL,u
        std     tmp
        lda     argi+1
        anda    #$0F
        beq     iv1
        ldx     #ENCHVAL
        asla
        ldd     a,x
        addd    tmp
        std     tmp
iv1     lda     argi+1
        anda    #$F0
        beq     iv2
        ldd     tmp
        addd    #1000
        std     tmp
iv2     ldd     tmp
        rts
ENCHVAL fdb     0,300,1200,3000,5000

; ---------------------------------------------------------------------------
; loot: treasure of class A (0-6) at this level, onto the floor here (gold
; straight into the purse), and said
loot    sta     tmp4            ; (the class)
        ldx     #TCCHANCE
        lda     a,x
        sta     tmp4+1
        lda     #100
        jsr     rnd
        cmpa    tmp4+1
        lbhs    lo9
        lda     tmp4            ; gold: (10 x level)d1 + 5 x level, or for a
        cmpa    #6              ;   boss 50 x level + (100 x level)d1
        beq     lo1
        lda     curlev
        ldb     #10
        mul
        jsr     rnd16
        pshs    d
        lda     curlev
        ldb     #5
        mul
        addd    ,s++
        bra     lo2
lo1     lda     curlev
        ldb     #100
        mul
        jsr     rnd16
        pshs    d
        lda     curlev
        ldb     #50
        mul
        addd    ,s++
lo2     addd    #1
        std     argn
        lda     hclass          ; thieves find a quarter more
        cmpa    #CL_THIEF
        bne     lo3
        ldd     argn
        lsra
        rorb
        lsra
        rorb
        addd    argn
        std     argn
lo3     ldd     argn
        jsr     addgold
        ldd     #MS_FINDGOLD
        jsr     msg
        lda     tmp4            ; the items: 1, or 2 (class 4-5), or 3 (6)
        ldb     #1
        cmpa    #4
        blo     lo4
        incb
        cmpa    #6
        blo     lo4
        incb
lo4     stb     cnt2
        clr     cnt
lo5     lda     cnt             ; (after the first, half the time, unless a boss's)
        beq     lo6
        lda     tmp4
        cmpa    #6
        beq     lo6
        lda     #2
        jsr     rnd
        tsta
        beq     lo7
lo6     lda     cnt             ; a boss's first: a weapon, armour or jewel
        bne     lo6a
        lda     tmp4
        cmpa    #6
        bne     lo6a
        lda     #3
        jsr     rnd
        adda    #LK_WEAPON
        bra     lo6b
lo6a    jsr     lootkind
lo6b    jsr     genitem
        tst     argi
        beq     lo7
        jsr     tofloor
        ldd     #MS_FINDITEM
        jsr     msg
lo7     inc     cnt
        lda     cnt
        cmpa    cnt2
        blo     lo5
lo9     rts

; lootkind: the kind of a random item, in A (LK_)
lootkind lda    #100
        jsr     rnd
        ldx     #LOOTODDS
        clrb
lk1     cmpa    ,x+
        blo     lk2
        incb
        bra     lk1
lk2     tfr     b,a
        rts

; genitem: a random item of kind A for this level, into argi (argi 0: none)
genitem clr     argi+1
        clr     argi+2
        clr     argi+3
        cmpa    #LK_RATION
        bne     gn1
        lda     #I_RATION
        sta     argi
        rts
gn1     cmpa    #LK_GEM
        beq     gngem
        cmpa    #LK_ART
        beq     gnart
        ldx     #LOOTLISTS      ; the kind's list: (id, tier) pairs, $FF ends
        suba    #LK_POTION
        asla
        ldx     a,x
        stx     tmp2
        clr     tmp3            ; usable only? (weapons and armour, 3 in 4)
        cmpa    #(LK_WEAPON-LK_POTION)*2
        beq     gn2
        cmpa    #(LK_ARMOR-LK_POTION)*2
        bne     gn3
gn2     lda     #4
        jsr     rnd
        tsta
        beq     gn3
        inc     tmp3
gn3     jsr     gncount         ; how many will do
        tsta
        bne     gn4
        tst     tmp3            ; none usable: any will do
        beq     gn9
        clr     tmp3
        jsr     gncount
        tsta
        beq     gn9
gn4     jsr     rnd             ; that many: pick one
        sta     gtmp
        jsr     gnpick
        sta     argi
        jsr     itent           ; enchanted?
        lda     IT_CLASS,u
        cmpa    #IC_WAND
        bne     gn5
        lda     IT_DS,u         ; a wand's charges: lo..hi (in DN, DS)
        suba    IT_DN,u
        inca
        jsr     rnd
        adda    IT_DN,u
        sta     argi+2
        rts
gn5     cmpa    #IC_RING
        beq     gn6
        cmpa    #IC_WEAPON
        beq     gn6
        cmpa    #IC_ARMOR
        beq     gn6
        cmpa    #IC_SHIELD
        bne     gn8
gn6     jsr     enchroll
        sta     argi+1
        lda     IT_EFF,u        ; a ring of protection is at least +1
        cmpa    #EF_PROT
        bne     gn7
        tst     argi+1
        bne     gn7
        inc     argi+1
gn7     jsr     egoroll
gn8     rts
gn9     clr     argi
        rts
gngem   ldx     #GEMTOP
        ldb     #I_GEM0
        bra     gng1
gnart   ldx     #ARTTOP
        ldb     #I_ART0
gng1    stb     tmp
        lda     curlev          ; top = TOP[level]; one of the 6 below it
        lda     a,x
        sta     tmp+1
        suba    #6
        bpl     gng2
        clra
gng2    sta     tmp2
        lda     tmp+1
        suba    tmp2
        jsr     rnd
        adda    tmp2
        adda    tmp
        sta     argi
        rts

; gncount: how many in the list at tmp2 have tier <= the level (and, with
; tmp3 set, may be used by this hero), in A
gncount ldx     tmp2
        clr     gtmp
gc1     lda     ,x
        cmpa    #$FF
        beq     gc9
        lda     1,x
        cmpa    curlev
        bhi     gc2
        jsr     gcok
        bcs     gc2
        inc     gtmp
gc2     leax    2,x
        bra     gc1
gc9     lda     gtmp
        rts
; gcok: the entry at X allowed?  (tmp3: only usable ones)
gcok    tst     tmp3
        beq     gk7
        pshs    x
        lda     ,x
        jsr     itent
        jsr     canuse
        puls    x
        rts
gk7     andcc   #$FE
        rts
; gnpick: the gtmp'th allowed one, its id in A
gnpick  ldx     tmp2
gp1     lda     1,x
        cmpa    curlev
        bhi     gp2
        jsr     gcok
        bcs     gp2
        tst     gtmp
        beq     gp8
        dec     gtmp
gp2     leax    2,x
        bra     gp1
gp8     lda     ,x
        rts

; enchroll: an enchantment for this level, in A
enchroll lda    #100
        jsr     rnd
        ldb     curlev
        cmpb    #2
        bhi     er1
        cmpa    #30             ; levels 1-2: +1 30%
        blo     er_1
        bra     er_0
er1     cmpb    #5
        bhi     er2
        cmpa    #25             ; 3-5: +2 25%, +1 50%
        blo     er_2
        cmpa    #75
        blo     er_1
        bra     er_0
er2     cmpb    #8
        bhi     er3
        cmpa    #20             ; 6-8: +3 20%, +2 40%, else +1
        blo     er_3
        cmpa    #60
        blo     er_2
        bra     er_1
er3     cmpa    #50             ; 9-10: +3 half, else +2
        blo     er_3
er_2    lda     #2
        rts
er_3    lda     #3
        rts
er_1    lda     #1
        rts
er_0    clra
        rts

; egoroll: maybe an ego for argi (weapons: level x 5%; armour: level x 3%)
egoroll lda     argi
        jsr     itent
        lda     IT_CLASS,u
        ldb     #5
        cmpa    #IC_WEAPON
        beq     eg1
        ldb     #3
        cmpa    #IC_ARMOR
        bne     eg9
eg1     lda     curlev
        mul
        stb     tmp
        lda     #100
        jsr     rnd
        cmpa    tmp
        bhs     eg9
        lda     IT_CLASS,u
        cmpa    #IC_WEAPON
        bne     eg2
        lda     #NEGOW-1
        bra     eg3
eg2     lda     #NEGOA-1
eg3     jsr     rnd
        inca
        asla
        asla
        asla
        asla
        ora     argi+1
        sta     argi+1
eg9     rts

; ---------------------------------------------------------------------------
; the merchant
; v_list: LIST what is for sale
v_list  jsr     shopchk
        bcs     vls9
        ldd     #MS_WARES
        jsr     msg
        clr     cnt
        ldx     tmp2
vls1    lda     ,x
        beq     vls8
        pshs    x
        inc     cnt
        clra
        ldb     cnt
        std     argn
        lda     ,x
        sta     argi
        clr     argi+1
        clr     argi+2
        clr     argi+3
        ldd     1,x
        std     argn2
        ldd     #MS_WARE
        jsr     msg
        puls    x
        leax    3,x
        bra     vls1
vls8    ldd     #MS_BUYSELL
        jmp     msg
vls9    rts

; shopchk: a merchant here?  carry clear and tmp2 at her stock list if so
shopchk lda     room+RM_KIND
        bita    #RK_SHOP
        beq     shc8
        ldb     #LH_SHOP
        jsr     lhget
        deca
        ldx     #SHOPTAB
        asla
        ldd     a,x
        std     tmp2
        andcc   #$FE
        rts
shc8    ldd     #MS_NOSHOP
        jsr     msg
        orcc    #1
        rts

; v_buy: BUY n, or BUY name
v_buy   jsr     shopchk
        bcs     vb9
        ldd     nounp
        bne     vb1
        jmp     v_list
vb1     ldx     nounp           ; a number?
        lda     ,x
        cmpa    #'1'
        blo     vb4
        cmpa    #'9'
        bhi     vb4
        suba    #'1'
        ldx     tmp2
vb2     tst     ,x
        beq     vb8
        tsta
        beq     vb5
        deca
        leax    3,x
        bra     vb2
vb4     ldx     tmp2            ; a name
vb4a    lda     ,x
        beq     vb8
        sta     argi
        clr     argi+1
        clr     argi+2
        clr     argi+3
        pshs    x
        ldx     #argi
        jsr     matchit
        puls    x
        beq     vb5
        leax    3,x
        bra     vb4a
vb5     lda     ,x              ; this one: afford it?
        sta     argi
        clr     argi+1
        clr     argi+2
        clr     argi+3
        ldd     1,x
        std     argn
        tst     hgold
        bne     vb6
        cmpd    hgold+1
        bls     vb6
        ldd     #MS_TOOPOOR
        jmp     msg
vb6     ldx     #argi
        jsr     additem
        bcc     vb7
        ldd     #MS_PACKFULL
        jmp     msg
vb7     ldd     hgold+1
        subd    argn
        std     hgold+1
        bcc     vb7a
        dec     hgold
vb7a    ldd     #MS_BOUGHT
        jmp     msg
vb8     ldd     #MS_NOTSOLD
        jmp     msg
vb9     rts

; v_sell: SELL something: gems and treasures for their worth, the rest for half
v_sell  jsr     shopchk
        bcs     vs9s
        jsr     packarg
        bcs     vs9s
        stx     tmp4
        jsr     argitem
        lda     ,x
        jsr     itent
        lda     IT_CLASS,u
        cmpa    #IC_KEY
        bhs     vs8s            ; (keys and the quest's things: not for sale)
        jsr     itemval
        std     argn
        lda     IT_CLASS,u
        cmpa    #IC_GEM
        beq     vs1s
        cmpa    #IC_ART
        beq     vs1s
        ldd     argn
        lsra
        rorb
        std     argn
vs1s    ldd     argn
        jsr     addgold
        ldx     tmp4
        jsr     delslot
        ldd     #MS_SOLD
        jmp     msg
vs8s    ldd     #MS_WONTBUY
        jmp     msg
vs9s    rts
