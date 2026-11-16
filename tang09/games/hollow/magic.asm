; ===========================================================================
; magic.asm -- spells, the classes' own powers, potions, scrolls, wands,
; food and the diary; resting; and what the other verbs do when no room's
; hook takes them (PRAY, RING, SAY, PULL, PICK, BASH...).
; ===========================================================================

; ---- spells -----------------------------------------------------------------------
; spent: may the hero cast spell A (SPELLTAB index)?  carry clear if so, and
; X at its entry
cancast pshs    a
        ldb     #SP_SIZE
        mul
        addd    #SPELLTAB
        tfr     d,x
        ldb     hclass
        lda     b,x             ; (SP_LV is at offset 0: the level each class learns it)
        beq     cc8
        cmpa    hlev
        bhi     cc8
        puls    a
        andcc   #$FE
        rts
cc8     puls    a
        orcc    #1
        rts

; v_cast: CAST a spell (CAST alone: the spells known)
v_cast  ldd     nounp
        bne     vc1c
        jmp     spelllist
vc1c    clr     args            ; find it: the noun the start of its name
vc2c    lda     args
        cmpa    #NSPELL
        bhs     vc8c
        jsr     cancast
        bcs     vc3c
        ldd     SP_NAME,x
        jsr     strbuf
        ldx     nounp           ; the noun: the start of nbuf, 3 letters at least
        ldu     #nbuf
        clr     cnt
vc2d    lda     ,x+
        beq     vc2e
        cmpa    ,u+
        bne     vc3c
        inc     cnt
        bra     vc2d
vc2e    lda     cnt
        cmpa    #3
        bhs     vc4c
vc3c    inc     args
        bra     vc2c
vc8c    ldd     #MS_NOSPELL
        jmp     msg
vc4c    lda     args            ; the spell points?
        jsr     cancast
        lda     SP_COST,x
        cmpa    hsp
        bls     vc5c
        ldd     #MS_NOSP
        jmp     msg
vc5c    lda     SP_EFF,x        ; a fighting spell needs a fight (all but
        cmpa    #SE_CURE        ;   cure, heal and teleport, which come last)
        bhs     vc6c
        tst     fight
        bne     vc6c
        ldd     #MS_NOFOE
        jmp     msg
vc6c    lda     hsp
        suba    SP_COST,x
        sta     hsp
        lda     #1
        sta     dirty
        sta     acted
        lda     SP_EFF,x
        pshs    a
        ldd     #MS_CAST
        jsr     msg
        puls    b
        ldx     #SPELLJ
        aslb
        abx
        jmp     [,x]

; (in SE_ order: build.py's)
SPELLJ  fdb     se_missile,se_sleep,se_shield,se_fireball,se_haste,se_lightning
        fdb     se_disint,se_bless,se_bark,se_hold,se_smite,se_flame,se_volley
        fdb     se_cure,se_heal,se_teleport

; spelllist: the spells known, and their cost
spelllist jsr   spmax
        tsta
        bne     sl1
        ldd     #MS_NOMAGIC
        jmp     msg
sl1     ldd     #MS_SPELLS
        jsr     msg
        clr     args
sl2     lda     args
        cmpa    #NSPELL
        bhs     sl9
        jsr     cancast
        bcs     sl3
        clra
        ldb     SP_COST,x
        std     argn
        pshs    x
        ldd     #MS_SPELLLN
        jsr     pstr
        puls    x
        ldd     SP_TEXT,x
        jsr     msg
sl3     inc     args
        bra     sl2
sl9     rts

; the spells' effects (X at the spell; the fight on, if it needs one)
se_missile lda  hlev            ; 2 + level/2 darts (8 at most) of d4+1
        lsra
        adda    #2
        cmpa    #8
        bls     sm1
        lda     #8
sm1     sta     cnt2
        ldd     #0
        std     argn
sm2     lda     #4
        jsr     rnd
        adda    #2
        tfr     a,b
        clra
        addd    argn
        std     argn
        dec     cnt2
        bne     sm2
        jsr     target
        jmp     spellhit        ; (missiles never miss)

se_sleep lda    #4              ; 2d4 + level hit dice of the weaker foes
        ldb     #4
        jsr     dice
        addb    hlev
        stb     tmp3            ; (the budget)
        ldx     #foes
ssl1    lda     FO_MON,x
        cmpa    #$FF
        beq     ssl3
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD|MF_MINDLESS|MF_BOSS
        bne     ssl3
        lda     MO_HD,u
        cmpa    tmp3
        bhi     ssl3
        ldb     hlev
        incb
        pshs    b
        cmpa    ,s+
        bhi     ssl3
        nega
        adda    tmp3
        sta     tmp3
        lda     #1
        sta     FO_ASLEEP,x
ssl3    leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     ssl1
        ldd     #MS_SLEEPS
        jmp     msg

se_shield lda   #6
        bra     acbonus
se_bark lda     #3
acbonus adda    fac
        sta     fac
        lda     #1
        sta     dirty
        ldd     #MS_ACUP
        jmp     msg

se_fireball lda #1               ; level d6 (10 at most) on each, fire
        sta     tmp4+1
        lda     hlev
        cmpa    #10
        bls     sfb1
        lda     #10
sfb1    ldb     #6
        bra     allfoes

se_flame lda    hlev            ; level d6 (12 at most) on each
        cmpa    #12
        bls     sfl1
        lda     #12
sfl1    ldb     #6
        clr     tmp4+1
        bra     allfoes

se_volley clr   tmp4+1          ; 2d6 + level on each
        lda     #2
        ldb     #6
        jsr     dice
        addb    hlev
        adca    #0
        std     argn
        bra     allfixed

; allfoes: A dice of B sides on every foe (tmp4+1: fire)
allfoes sta     tmp3
        stb     tmp3+1
        ldx     #foes
alf1    lda     FO_MON,x
        cmpa    #$FF
        beq     alf2
        pshs    x
        lda     tmp3
        ldb     tmp3+1
        jsr     dice
        std     argn
        puls    x
        jsr     spellhit
alf2    leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     alf1
        rts
; allfixed: argn on every foe
allfixed ldx    #foes
afx1    lda     FO_MON,x
        cmpa    #$FF
        beq     afx2
        ldd     argn
        pshs    d,x
        jsr     spellhit
        puls    d,x
        std     argn
afx2    leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     afx1
        rts

se_haste inc    fatk
        ldd     #MS_HASTE
        jmp     msg

se_lightning lda hlev           ; level d10 (12 at most) on one
        cmpa    #12
        bls     slt1
        lda     #12
slt1    ldb     #10
        jsr     dice
        std     argn
        clr     tmp4+1
        jsr     target
        jsr     dodge
        jmp     spellhit

se_disint lda   #10             ; 10d6 + level on one
        ldb     #6
        jsr     dice
        addb    hlev
        adca    #0
        std     argn
        clr     tmp4+1
        jsr     target
        jsr     dodge
        jmp     spellhit

se_teleport clr fight           ; to the level's entry
        ldd     #MS_TELEPORT
        jsr     msg
        ldb     #LH_ENTRY
        jsr     lhget
        sta     lastroom
        jmp     enter

se_cure lda     #8              ; d8 + level
        jsr     rnd
        inca
        adda    hlev
        tfr     a,b
        clra
        jsr     healby
        ldd     #MS_HEALED
        jmp     msg

se_heal lda     #4              ; 4d8 + level, and the drain undone
        ldb     #8
        jsr     dice
        addb    hlev
        adca    #0
        clr     hdrain
        jsr     healby
        ldd     #MS_HEALED
        jmp     msg

se_bless lda    fhit
        adda    #2
        sta     fhit
        ldd     #MS_BLESSED
        jmp     msg

se_hold jsr     target          ; one foe, unless it is mindless or too strong
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_MINDLESS|MF_BOSS
        bne     sh8
        lda     #20
        jsr     rnd
        inca
        adda    MO_HD,u
        sta     tmp
        lda     hlev
        adda    #10
        cmpa    tmp
        bls     sh8
        lda     #4
        jsr     rnd
        inca
        sta     FO_HELD,x
        ldd     #MS_HELD
        jmp     msg
sh8     ldd     #MS_RESISTS
        jmp     msg

se_smite lda    #8              ; d8 + level, twice on undead and demons
        jsr     rnd
        inca
        adda    hlev
        tfr     a,b
        clra
        std     argn
        jsr     target
        lda     FO_MON,x
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD|MF_DEMON
        beq     ssm1
        ldd     argn
        aslb
        rola
        std     argn
ssm1    clr     tmp4+1
        jsr     dodge
        jmp     spellhit

; dodge: a foe not a boss turns aside half of a spell, one time in four
dodge   pshs    x
        lda     FO_MON,x
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_BOSS
        bne     dg9
        lda     #4
        jsr     rnd
        tsta
        bne     dg9
        ldd     argn
        lsra
        rorb
        std     argn
dg9     puls    x,pc

; spellhit: argn of spell damage on the foe at X (tmp4+1: fire, which the
; fiery shrug off); the Hollow King only once the bell has rung
spellhit lda    FO_MON,x
        cmpa    #$FF
        beq     shx9
        sta     argm
        cmpa    #M_MALDREK_THE_HOLLOW_KING
        bne     shx1
        lda     #FL_BELLRUNG
        pshs    x
        jsr     flagtst
        puls    x
        bne     shx1
        ldd     #MS_SMOKE
        jmp     msg
shx1    tst     tmp4+1
        beq     shx2
        lda     FO_MON,x
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_FIRE
        beq     shx2
        ldd     #MS_NOBURN
        jmp     msg
shx2    pshs    x
        ldd     #MS_SPHIT
        jsr     msg
        puls    x
        ldd     argn
        jmp     wound
shx9    rts

; ---- the classes' own powers -----------------------------------------------------
; v_rally: a fighter's second wind: d10 + level, once a rest
v_rally lda     hclass
        cmpa    #CL_FIGHTER
        bne     notyou
        tst     hrally
        beq     spentp
        clr     hrally
        lda     #10
        jsr     rnd
        inca
        adda    hlev
        tfr     a,b
        clra
        jsr     healby
        lda     #1
        sta     acted
        ldd     #MS_RALLY
        jmp     msg
notyou  ldd     #MS_NOTYOU
        jmp     msg
spentp  ldd     #MS_SPENT
        jmp     msg

; v_smite: a paladin's smite on the next blow, then the blows (twice a rest)
v_smite lda     hclass
        cmpa    #CL_PALADIN
        bne     notyou
        tst     fight
        bne     vsm1
        ldd     #MS_NOFOE
        jmp     msg
vsm1    tst     hsmite
        beq     spentp
        dec     hsmite
        inc     fsmite
        jmp     v_attack

; v_lay: a paladin's hands: 3 x level + 4, once a rest
v_lay   lda     hclass
        cmpa    #CL_PALADIN
        bne     notyou
        tst     hlay
        beq     spentp
        clr     hlay
        lda     hlev
        ldb     #3
        mul
        addd    #4
        jsr     healby
        lda     #1
        sta     acted
        ldd     #MS_LAY
        jmp     msg

; v_turn: a cleric turns the dead (2 spell points): those of fewer hit dice
; than the cleric's level fall to dust, those up to 3 more flee.  TURN with
; another noun is PULL (a lever, a wheel)
v_turn  ldd     nounp
        beq     vt1
        ldx     nounp
        ldu     #s_undead
        jsr     wordeq
        beq     vt1
        jmp     v_pull
vt1     lda     hclass
        cmpa    #CL_CLERIC
        bne     notyou
        tst     fight
        bne     vt2
        ldd     #MS_NOFOE
        jmp     msg
vt2     lda     hsp
        cmpa    #2
        bhs     vt3
        ldd     #MS_NOSP
        jmp     msg
vt3     suba    #2
        sta     hsp
        lda     hlev
turnas  sta     tmp3            ; (turn as level tmp3: the scroll's is 10)
        lda     #1
        sta     acted
        sta     dirty
        ldd     #MS_TURN
        jsr     msg
        ldx     #foes
vt4     lda     FO_MON,x
        cmpa    #$FF
        beq     vt8
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD
        beq     vt8
        bita    #MF_BOSS
        bne     vt8
        lda     MO_HD,u
        cmpa    tmp3
        bhi     vt5
        pshs    x               ; dust: as if slain
        ldd     #9999
        jsr     wound
        puls    x
        bra     vt8
vt5     suba    #3
        cmpa    tmp3
        bhi     vt8
        lda     FO_MON,x        ; flees: gone, nothing gained
        sta     argm
        lda     #$FF
        sta     FO_MON,x
        pshs    x
        ldd     #MS_FLEES
        jsr     msg
        puls    x
vt8     leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     vt4
        jsr     alive
        bne     vt9
        tst     fight
        beq     vt9
        jmp     endfight
vt9     rts
s_undead fcc    "UNDEAD"
        fcb     0

; ---- using things -------------------------------------------------------------------
; v_use: USE (DRINK, EAT, READ, THROW, ZAP) something
v_use   jsr     packarg
        bcs     vu9
        stx     tmp4
        jsr     argitem
        lda     ,x
        jsr     itent
        ldb     IT_EFF,u
        beq     vu8
        ldx     #USEJ
        aslb
        abx
        jmp     [,x]
vu8     ldd     #MS_NOUSE
        jmp     msg
vu9     rts

; the uses, in EF_ order (build.py's EF list)
USEJ    fdb     u_none,u_heal,u_gheal,u_pstr,u_hero,u_speed,u_invis,u_anti
        fdb     u_restore,u_pfire,u_holyw,u_sfire,u_slight,u_map,u_stele,u_sprot
        fdb     u_sturn,u_wmiss,u_wfrost,u_wsleep,u_wlight,u_worn,u_worn,u_worn
        fdb     u_worn,u_worn,u_worn,u_worn,u_worn,u_ration,u_page,u_bell,u_key
        fdb     u_none
u_worn  ldd     #MS_WEARIT
        jmp     msg
u_key   jsr     lockedhere      ; a key: the locked door here, if it is the one
        bcs     uk9
        ldb     #LH_KEY
        jsr     lhget
        cmpa    argi
        bne     uk8
        ldd     #MS_UNLOCK
        jsr     msg
        jmp     openall
uk8     ldd     #MS_USEKEY
        jmp     msg
uk9     rts

; used: the item at tmp4 is gone (a potion drunk, a scroll read)
used    ldx     tmp4
        jsr     delslot
        lda     #1
        sta     acted
        sta     dirty
        rts

; the uses, by effect (EF_): build.py lays USEJ out in EF_ order
u_heal  bsr     used
        lda     #2
        ldb     #8
        jsr     dice
        addd    #4
        bra     uheal
u_gheal bsr     used
        lda     #6
        ldb     #8
        jsr     dice
        addd    #10
uheal   jsr     healby
        ldd     #MS_HEALED
        jmp     msg
u_pstr  bsr     used
        inc     fhit
        inc     fhit
        inc     fdmg
        inc     fdmg
        ldd     #MS_STRONG
        jmp     msg
u_hero  bsr     used
        inc     fhit
        inc     fhit
        ldd     #10
        jsr     healby
        ldd     #MS_HERO
        jmp     msg
u_speed bsr     used
        inc     fatk
        ldd     #MS_HASTE
        jmp     msg
u_invis bsr     used
        lda     #1
        sta     finvis
        ldd     #MS_INVIS
        jmp     msg
u_anti  bsr     used
        lda     #1
        sta     fpois
        lda     #4
        jsr     rnd
        inca
        tfr     a,b
        clra
        jsr     healby
        ldd     #MS_ANTIDOTE
        jmp     msg
u_restore bsr   used
        clr     hdrain
        lda     #2
        ldb     #8
        jsr     dice
        bra     uheal
u_pfire bsr     used
        lda     #1
        sta     ffire
        ldd     #MS_FIREW
        jmp     msg
u_holyw tst     fight           ; holy water: thrown at the dead or a demon
        bne     uhw1
        ldd     #MS_NOFOE
        jmp     msg
uhw1    jsr     used
        jsr     target
        lda     FO_MON,x
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD|MF_DEMON
        bne     uhw2
        ldd     #MS_SPLASH
        jmp     msg
uhw2    lda     #2
        ldb     #6
        jsr     dice
        addd    #2
        std     argn
        clr     tmp4+1
        jsr     target
        jmp     spellhit
u_sfire tst     fight           ; the scrolls
        beq     unofoe
        jsr     used
        lda     #1
        sta     tmp4+1
        lda     #6
        ldb     #6
        jmp     allfoes
unofoe  ldd     #MS_NOFOE
        jmp     msg
u_slight tst    fight
        beq     unofoe
        jsr     used
        lda     #8
        ldb     #6
        jsr     dice
        std     argn
        clr     tmp4+1
        jsr     target
        jsr     dodge
        jmp     spellhit
u_map   jsr     used
        jsr     reveal
        ldd     #MS_MAPPED
        jmp     msg
u_stele jsr     used
        jmp     se_teleport
u_sprot tst     fight
        beq     unofoe
        jsr     used
        lda     #3
        jmp     acbonus
u_sturn tst     fight
        beq     unofoe
        jsr     used
        lda     #10
        jmp     turnas
u_wmiss jsr     zap             ; the wands
        bcs     uz9
        lda     #3
        ldb     #4
        jsr     dice
        addd    #3
        std     argn
        jsr     target
        jmp     spellhit
u_wfrost jsr    zap
        bcs     uz9
        lda     #5
        ldb     #8
        jsr     dice
        std     argn
        clr     tmp4+1
        jsr     target
        jsr     dodge
        jmp     spellhit
u_wsleep jsr    zap
        bcs     uz9
        lda     #8
        sta     tmp3
        lda     hlev            ; (as an 8th level mage)
        pshs    a
        lda     #8
        sta     hlev
        jsr     se_sleep
        puls    a
        sta     hlev
        rts
u_wlight jsr    zap
        bcs     uz9
        clr     tmp4+1
        lda     #4
        ldb     #6
        jmp     allfoes
uz9     rts
; zap: a wand's charge used; carry set (and said) if it has none, or no foe
zap     tst     fight
        bne     zp1
        ldd     #MS_NOFOE
        jsr     msg
        orcc    #1
        rts
zp1     ldx     tmp4
        tst     2,x
        bne     zp2
        ldd     #MS_EMPTYWAND
        jsr     msg
        orcc    #1
        rts
zp2     dec     2,x
        lda     #1
        sta     acted
        ldd     #MS_ZAP
        jsr     msg
        andcc   #$FE
        rts
u_ration jsr    used            ; food
        lda     #6
        jsr     rnd
        adda    #3
        tfr     a,b
        clra
        jsr     healby
        ldd     #MS_EAT
        jmp     msg
u_page  ldx     tmp4            ; a page of the diary: read
        ldb     2,x
        decb
        clra
        aslb
        addd    #DIARYSTR
        tfr     d,x
        ldd     ,x
        jmp     msg
u_bell  ldd     #MS_RINGBELL    ; the bell: ringing (a hook does it where it matters)
        jmp     msg
u_none  ldd     #MS_NOUSE
        jmp     msg

; ---------------------------------------------------------------------------
; v_rest: REST until healed, if nothing is near (a band may come instead)
v_rest  lda     room+RM_MON     ; not in a lair whose monsters live
        cmpa    #$FF
        beq     vrs1
        ldx     rsp
        lda     ,x
        bita    #RS_DEAD
        bne     vrs1
        ldd     #MS_NOREST
        jmp     msg
vrs1    ldd     #MS_RESTING
        jsr     msg
        ldb     curlev          ; (20 + 2 x level)% a band comes
        lslb
        addb    #20
        stb     tmp
        lda     #100
        jsr     rnd
        cmpa    tmp
        bhs     vrs2
        ldd     #MS_WOKEN
        jsr     msg
        jmp     wander
vrs2    jsr     maxhp
        std     hhp
        jsr     spmax
        sta     hsp
        lda     #1
        sta     hrally
        sta     hlay
        sta     dirty
        lda     #2
        sta     hsmite
        ldd     #MS_RESTED
        jmp     msg

; ---------------------------------------------------------------------------
; the verbs a room's hook usually takes; here, what they do anywhere else
v_pray  ldd     #MS_PRAY
        jmp     msg
v_ring  lda     #I_SANCTUM_BELL
        jsr     hasitem
        bcs     vrg1
        ldd     #MS_NOBELL
        jmp     msg
vrg1    ldd     #MS_RINGBELL
        jmp     msg
v_say   ldd     #MS_SAID
        jmp     msg
v_pull  ldd     #MS_NOPULL
        jmp     msg
v_forge ldd     #MS_NOFORGE
        jmp     msg
v_ride  ldd     #MS_NORIDE
        jmp     msg
v_talk  tst     fight
        beq     vtk1
        lda     fmon
        sta     argm
        ldd     #MS_NOANSWER
        jmp     msg
vtk1    ldd     #MS_NOONE
        jmp     msg

; v_unlock: UNLOCK (OPEN a door): the locked doors here, with the key
v_unlock jsr    lockedhere
        bcs     vul9
        ldb     #LH_KEY
        jsr     lhget
        jsr     hasitem
        bcs     vul1
        ldd     #MS_NOKEY
        jmp     msg
vul1    jsr     argitem
        ldd     #MS_UNLOCK
        jsr     msg
        jmp     openall
vul9    rts

; v_pick: PICK a lock (thieves: 60% + 3% a level)
v_pick  lda     hclass
        cmpa    #CL_THIEF
        lbne    notyou
        jsr     lockedhere
        bcs     vpk9
        lda     hlev
        ldb     #3
        mul
        addb    #60
        stb     tmp
        lda     #100
        jsr     rnd
        cmpa    tmp
        bhs     vpk8
        ldd     #MS_PICKED
        jsr     msg
        jmp     openall
vpk8    ldd     #MS_PICKFAIL
        jmp     msg
vpk9    rts

; v_bash: BASH a locked door: d20 + STR's modifier, 16 or more
v_bash  jsr     lockedhere
        bcs     vbs9
        clra
        jsr     statmod
        sta     tmp
        lda     #20
        jsr     rnd
        inca
        adda    tmp
        cmpa    #16
        blt     vbs8
        ldd     #MS_BASHED
        jsr     msg
        jmp     openall
vbs8    ldd     #MS_BASHFAIL
        jsr     msg
        ldd     #2
        jmp     hurt
vbs9    rts

; lockedhere: a locked door here still shut?  carry set (and said) if not
lockedhere lda  room+RM_LOCK
        beq     lh8
        ldx     rsp
        lda     ,x
        bita    #RS_OPEN
        bne     lh8
        andcc   #$FE
        rts
lh8     ldd     #MS_NOLOCK
        jsr     msg
        orcc    #1
        rts

; openall: this room's locked door open, both sides of it
openall clr     cnt
oa1     ldb     cnt
        jsr     dirbit
        bita    room+RM_LOCK
        beq     oa2
        ldx     #room+RM_EX
        ldb     cnt
        lda     b,x
        sta     tmp+1
        jsr     opendoor
oa2     inc     cnt
        lda     cnt
        cmpa    #6
        blo     oa1
        rts

; reveal: the whole level on the map
reveal  ldb     #LH_NROOM
        jsr     lhget
        sta     cnt2
        clr     cnt
rv1     lda     cnt
        jsr     rstate
        lda     ,x
        ora     #RS_KNOWN
        sta     ,x
        inc     cnt
        lda     cnt
        cmpa    cnt2
        blo     rv1
        rts

; ---------------------------------------------------------------------------
; flagtst: story flag A: Z clear if set
flagtst pshs    a
        lsra
        lsra
        lsra
        ldx     #flags
        leax    a,x
        lda     ,s+
        anda    #7
        jsr     bitof
        anda    ,x
        rts
; flagset: story flag A set
flagset pshs    a
        lsra
        lsra
        lsra
        ldx     #flags
        leax    a,x
        lda     ,s+
        anda    #7
        jsr     bitof
        ora     ,x
        sta     ,x
        rts
; flagclr
flagclr pshs    a
        lsra
        lsra
        lsra
        ldx     #flags
        leax    a,x
        lda     ,s+
        anda    #7
        jsr     bitof
        coma
        anda    ,x
        sta     ,x
        rts
; bitof: 1 << A, in A
bitof   ldb     #1
bo1     tsta
        beq     bo9
        aslb
        deca
        bra     bo1
bo9     tfr     b,a
        rts

; ---------------------------------------------------------------------------
; v_score
v_score ldd     hxp
        std     argn
        ldd     kills
        std     argn2
        ldd     #MS_SCORE
        jsr     msg
        jmp     goldtext

; v_help
v_help  ldd     #ST_HELP
        jmp     msg

; v_case: lower case on or off
v_case  lda     #1
        eora    lower
        sta     lower
        jsr     vmode
        jsr     clsall
        jsr     status
        ldd     #MS_CASE
        jsr     msg
        lda     #1
        jmp     describe

; v_quit
v_quit  ldd     #ST_QUIT_ASK
        jsr     pstr
        jsr     askyn
        bcc     vq9
        jmp     start
vq9     rts
