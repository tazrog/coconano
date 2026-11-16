; ===========================================================================
; event.asm -- the rooms' hooks and the little scripts they run.
;
; A room's hooks (RM_HOOK, an offset in the level's data) are 7 bytes each:
; a verb (VB_, or VB_FIRST / VB_ENTER / VB_KILL for the first entry, every
; entry, and its lair's death), a key of 4 letters the noun must begin with
; (spaces pad it; a 0 first byte: any noun or none), and the script's offset;
; a verb of 0 ends them.  A script is EV_ codes (defs.asm) in the level's
; data, run by runev until EV_END, EV_DEFAULT or EV_BLOCK.
; ===========================================================================

; hooks: the room's hook for the verb and noun just typed, run; evdone says
; whether the verb's own routine should still run (EVR_DEFAULT)
hooks   lda     verb
        clrb                    ; (the noun matters)
        bra     hk0
; hookv: the room's hook for verb A, any noun
hookv   ldb     #1
hk0     sta     tmp3
        stb     tmp3+1
        lda     #EVR_DEFAULT
        sta     evdone
        ldd     room+RM_HOOK
        beq     hk9
        std     tmp2
hk1     ldd     tmp2
        jsr     xaddrl
        ldx     #nbuf+32
        ldb     #7
        jsr     xread
        lda     nbuf+32
        beq     hk9
        cmpa    tmp3
        bne     hk3
        tst     tmp3+1          ; (pseudo-verbs take any noun)
        bne     hk2
        lda     nbuf+33         ; a key: the noun must begin with it
        beq     hk2
        ldx     #nbuf+33
        jsr     nounis
        bne     hk3
hk2     ldd     nbuf+37
        jmp     runev
hk3     ldd     tmp2
        addd    #7
        std     tmp2
        bra     hk1
hk9     rts

; ---------------------------------------------------------------------------
; runev: the script at level offset D
runev   std     evp+1
        lda     curlev
        sta     evp
        clr     evdone          ; (EVR_DONE unless it says otherwise)
re1     jsr     evb
        cmpa    #EV_GIFT+1
        bhs     re9
        ldx     #EVJ
        asla
        jsr     [a,x]
        tst     evstop
        beq     re1
        clr     evstop
re9     rts

; evb: the script's next byte, in A
evb     ldd     evp+1
        std     xp24+1
        lda     evp
        sta     xp24
        jsr     xget
        pshs    a
        ldd     evp+1
        addd    #1
        std     evp+1
        puls    a,pc
; evw: its next word, in D
evw     bsr     evb
        pshs    a
        bsr     evb
        tfr     a,b
        puls    a,pc

EVJ     fdb     ev_end,ev_print,ev_jnf,ev_jf,ev_jmp,ev_set,ev_clr,ev_give
        fdb     ev_gold,ev_xp,ev_heal,ev_hurt,ev_spawn,ev_secret,ev_goto
        fdb     ev_reveal,ev_jnh,ev_take,ev_jnc,ev_stat,ev_maxhp,ev_ench,ev_win
        fdb     ev_shop,ev_default,ev_block,ev_killroom,ev_mirror,ev_stun
        fdb     ev_jnfight,ev_gofar,ev_healn,ev_gift

ev_end  inc     evstop
        rts
ev_default lda  #EVR_DEFAULT
        sta     evdone
        inc     evstop
        rts
ev_block lda    #EVR_BLOCK
        sta     evdone
        inc     evstop
        rts
ev_print bsr    evw
        jmp     msg
; the jumps: a relative byte after the condition
ev_jmp  bsr     evb
        bra     evrel
ev_jnf  bsr     evb             ; flag, rel: jump if clear
        jsr     flagtst
        pshs    cc
        bsr     evb
        puls    cc
        beq     evrel
        rts
ev_jf   bsr     evb             ; flag, rel: jump if set
        jsr     flagtst
        pshs    cc
        bsr     evb
        puls    cc
        bne     evrel
        rts
ev_jnh  bsr     evb             ; item, rel: jump if not carried
        jsr     hasitem
        pshs    cc
        bsr     evb
        puls    cc
        bcc     evrel
        rts
ev_jnc  bsr     evb             ; class bits, rel: jump if not one of them
        sta     tmp
        lda     hclass
        jsr     bitof
        anda    tmp
        pshs    cc
        bsr     evb
        puls    cc
        beq     evrel
        rts
ev_jnfight bsr  evb             ; rel: jump if no fight
        tst     fight
        beq     evrel
        rts
evrel   tfr     a,b             ; (signed)
        sex
        addd    evp+1
        std     evp+1
        rts
ev_set  bsr     evb
        jmp     flagset
ev_clr  bsr     evb
        jmp     flagclr
ev_give ldx     #nbuf+32        ; an item: to the pack (or the floor)
        ldb     #4
eg1v    pshs    b,x
        jsr     evb
        puls    b,x
        sta     ,x+
        decb
        bne     eg1v
        ldx     #nbuf+32
        jmp     giveit
ev_gold jsr     evw
        std     argn
        jsr     addgold
        ldd     #MS_FINDGOLD
        jmp     msg
ev_xp   jsr     evw
        jmp     gainxp
ev_heal jsr     evb
        tsta
        bne     eh1
        jsr     maxhp           ; all: hit points and spell points
        std     hhp
        jsr     spmax
        sta     hsp
        lda     #1
        sta     dirty
        rts
eh1     tfr     a,b
        clra
        jmp     healby
ev_healn jsr    evb
        tfr     a,b
        clra
        jmp     healby
ev_hurt jsr     evb
        tfr     a,b
        clra
        jmp     hurt
ev_spawn jsr    evb             ; monster, count: they attack (the lair's)
        pshs    a
        jsr     evb
        tfr     a,b
        puls    a
        clr     fwander
        jmp     startfight
ev_secret ldx   rsp             ; this room's hidden door found
        lda     ,x
        ora     #RS_SECRET
        sta     ,x
        jsr     known
        jmp     exits
ev_goto jsr     evb
        ldb     curroom
        stb     lastroom
        jmp     enter
ev_gofar ldb    #LH_FAR
        jsr     lhget
        ldb     curroom
        stb     lastroom
        jmp     enter
ev_reveal jmp   reveal
ev_take jsr     evb
        jsr     hasitem
        bcc     vet9
        jmp     delslot
vet9     rts
ev_stat jsr     evb             ; ability, +n
        pshs    a
        jsr     evb
        puls    b
        ldx     #hstat
        abx
        adda    ,x
        sta     ,x
        lda     #1
        sta     dirty
        rts
ev_maxhp jsr    evb
        tfr     a,b
        clra
        addd    hmhp
        std     hmhp
        lda     #1
        sta     dirty
        rts
ev_ench jsr     evb             ; the weapon in hand: +n, +3 at most
        sta     tmp
        jsr     weapon
        beq     en9e
        lda     1,x
        anda    #$0F
        adda    tmp
        cmpa    #3
        bls     en1e
        lda     #3
en1e    sta     tmp
        lda     1,x
        anda    #$F0
        ora     tmp
        sta     1,x
en9e    rts
ev_win  lda     #1
        sta     won
        inc     evstop
        rts
ev_shop jsr     evb
        rts
ev_killroom clr fight           ; the fight ends: its foes simply gone
        ldx     #foes
ek1     lda     #$FF
        sta     FO_MON,x
        leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     ek1
        ldx     rsp
        lda     ,x
        ora     #RS_DEAD
        sta     ,x
        lda     #1
        sta     dirty
        rts
ev_stun jsr     target          ; the first foe loses a round, and 3 armour
        beq     es9
        lda     #1
        sta     FO_HELD,x
        lda     FO_AC,x
        suba    #3
        sta     FO_AC,x
        lda     #1
        sta     acted
es9     rts
ev_gift jsr     evb             ; gift set: the item for this class
        deca
        ldb     #6
        mul
        addb    hclass
        lslb
        lslb
        ldx     #GIFTTAB
        abx
        jmp     giveit

; ev_mirror: your reflection steps out of the glass: a foe with the hero's
; armour, three quarters of the hit points, its attack less 2, its weapon
ev_mirror lda   #M_REFLECTION
        ldb     #1
        clr     fwander
        jsr     startfight
        jsr     maxhp           ; its hit points
        lsra
        rorb
        std     tmp
        lsra
        rorb
        addd    tmp
        std     foes+FO_HP
        std     foes+FO_MHP
        jsr     armour          ; its armour (without the fight's bonuses)
        stb     foes+FO_AC
        jsr     tohit
        suba    #2
        sta     mirratk
        jsr     weapon          ; its weapon's dice
        beq     emi1
        lda     IT_DN,u
        sta     mirrdn
        lda     IT_DS,u
        sta     mirrds
        jsr     dmgbonus
        stb     mirrdp
        bra     emi2
emi1    lda     #1
        sta     mirrdn
        lda     #3
        sta     mirrds
        clr     mirrdp
emi2    rts
