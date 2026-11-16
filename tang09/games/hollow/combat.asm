; ===========================================================================
; combat.asm -- the fights, round by round: the same arithmetic as model.py
; and sim.py (which balanced the classes); change one, change the other.
;
; A fight is up to four foes of one kind.  The hero acts (an attack, a
; spell, a potion...), then each foe still standing: breath every third
; round, spells every other, else its attacks, the first hit of each
; carrying its special (poison, paralysis, draining, stealing).
; ===========================================================================

; monent: monster A's entry in U
monent  ldb     #MO_SIZE
        mul
        addd    #MONTAB
        tfr     d,u
        rts

; startfight: A monsters (MO_ in A, how many in B) attack
startfight sta  fmon
        cmpb    #NFOE
        bls     sf1
        ldb     #NFOE
sf1     stb     nfoe
        stb     argc
        sta     argm
        jsr     monent
        ldx     #foes
        clr     cnt
sf2     lda     cnt
        cmpa    nfoe
        bhs     sf3
        lda     fmon
        sta     FO_MON,x
        jsr     foehp
        std     FO_HP,x
        std     FO_MHP,x
        clr     FO_ASLEEP,x
        clr     FO_HELD,x
        lda     MO_AC,u
        sta     FO_AC,x
        leax    FO_SIZE,x
        inc     cnt
        bra     sf2
sf3     cmpx    #foes+NFOE*FO_SIZE
        bhs     sf4
        lda     #$FF
        sta     FO_MON,x
        leax    FO_SIZE,x
        bra     sf3
sf4     ldx     #fhit           ; this fight's bonuses all gone
        ldb     #fwander-fhit
sf5     clr     ,x+
        decb
        bne     sf5
        clr     frnd
        lda     #1
        sta     fight
        sta     dirty
        lda     hclass          ; a thief may take them by surprise
        cmpa    #CL_THIEF
        bne     sf6
        lda     hlev
        ldb     #3
        mul
        addb    #50
        cmpb    #80
        bls     sf5a
        ldb     #80
sf5a    stb     tmp
        lda     #100
        jsr     rnd
        cmpa    tmp
        bhs     sf6
        inc     fsurp
sf6     ldd     #MS_WANDER
        tst     fwander
        bne     sf7
        ldd     #MS_LAIR
sf7     jsr     msg
        lda     MO_FLAGS,u      ; a boss: its description
        bita    #MF_BOSS
        beq     sf8
        ldd     MO_DESC,u
        jsr     msg
sf8     tst     fsurp
        beq     sf9
        ldd     #MS_SURPRISE
        jmp     msg
sf9     rts

; foehp: a new foe's hit points (U at its monster), in D: a boss's fixed,
; else HD d8
foehp   pshs    x
        ldd     MO_BOSSHP,u
        bne     fh9
        lda     MO_HD,u
        sta     cnt2
        ldd     #0
fh1     pshs    d
        lda     #8
        jsr     rnd
        inca
        tfr     a,b
        clra
        addd    ,s++
        dec     cnt2
        bne     fh1
fh9     puls    x,pc

; foesay: "Facing you: two GHOULS (wounded)."
foesay  jsr     alive
        sta     argc
        beq     fs9
        lda     fmon
        sta     argm
        ldd     #MS_FACING
        jmp     msg
fs9     rts

; alive: how many foes still stand, in A
alive   ldx     #foes
        clra
al1     ldb     FO_MON,x
        cmpb    #$FF
        beq     al2
        inca
al2     leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     al1
        tsta
        rts

; target: the first foe standing, in X (Z set if none)
target  ldx     #foes
tg1     lda     FO_MON,x
        cmpa    #$FF
        bne     tg8
        leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     tg1
        clra                    ; (Z set)
        rts
tg8     lda     #1              ; (Z clear)
        rts

; ---------------------------------------------------------------------------
; the hero's numbers
; statv: ability A (0-4), with a ring or amulet's help, in A
statv   ldx     #hstat
        ldb     a,x
        pshs    b
        cmpa    #0              ; STR: a ring of strength
        bne     sv1
        lda     #EF_RSTR
        jsr     wearing
        bcc     sv8
        bra     sv7
sv1     cmpa    #2              ; CON: an amulet of health
        bne     sv2
        lda     #EF_HEALTH
        jsr     wearing
        bcc     sv8
        bra     sv7
sv2     cmpa    #4              ; WIS: an amulet of insight
        bne     sv8
        lda     #EF_INSIGHT
        jsr     wearing
        bcc     sv8
sv7     inc     ,s
        inc     ,s
sv8     puls    a,pc

; statmod: ability A's modifier ((v - 10) / 2, rounded down), in A (signed)
statmod bsr     statv
        suba    #10
        asra
        rts

; wearing: a ring or amulet of effect A worn?  carry set if so (X at it)
wearing pshs    a
        lda     eqr
        bsr     wr1
        bcs     wr9
        lda     eqm
        bsr     wr1
wr9     puls    a,pc
wr1     cmpa    #$FF
        beq     wr8
        ldb     #4
        mul
        addd    #pack
        tfr     d,x
        lda     ,x
        jsr     itent
        lda     IT_EFF,u
        cmpa    2,s             ; (the effect, under the return address)
        bne     wr8
        orcc    #1
        rts
wr8     andcc   #$FE
        rts

; weapon: the weapon in hand: its pack slot in X and entry in U (Z set if none)
weapon  lda     eqw
        cmpa    #$FF
        beq     wp9
        jsr     slotad
        lda     ,x
        jsr     itent
        lda     #1
wp9     rts

; maxhp: the most hit points now (less the drain), in D
maxhp   ldd     hmhp
        subb    hdrain
        sbca    #0
        rts

; spmax: the most spell points, in A (the class table's formula)
spmax   ldb     hclass
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        lda     CL_SPSTAT,x
        cmpa    #$FF
        beq     smx0
        jsr     statmod         ; the ability's modifier
        sta     tmp3
        lda     hclass
        cmpa    #CL_MAGE
        beq     smx1
        cmpa    #CL_CLERIC
        beq     smx2
        lda     hlev            ; the others: level - 1 + mod, from 3rd level
        cmpa    #3
        blo     smx0
        deca
        adda    tmp3
        bra     smx8
smx1    lda     #6              ; mage: 6 + 2 x level + 2 x mod
        bra     smx3
smx2    lda     #2              ; cleric: 2 + 2 x level + 2 x mod
smx3    adda    hlev
        adda    hlev
        adda    tmp3
        adda    tmp3
smx8    tsta
        bpl     smx9
smx0    clra
smx9    pshs    a               ; a ring of wizardry: +4
        lda     #EF_WIZ
        jsr     wearing
        puls    a
        bcc     smx10
        tsta
        beq     smx10
        adda    #4
smx10   rts

; armour: the hero's armour class, in B (and A); against monster fmon
armour  ldb     #10
        stb     tmp3            ; (the total)
        lda     #9              ; DEX's cap
        sta     tmp3+1
        lda     eqa
        cmpa    #$FF
        beq     ar1
        jsr     slotad
        lda     1,x
        anda    #$0F
        adda    tmp3
        sta     tmp3
        lda     ,x
        jsr     itent
        lda     IT_AC,u
        adda    tmp3
        sta     tmp3
        lda     IT_DEXCAP,u
        sta     tmp3+1
ar1     lda     eqs
        cmpa    #$FF
        beq     ar2
        jsr     slotad
        lda     1,x
        anda    #$0F
        adda    tmp3
        sta     tmp3
        lda     ,x
        jsr     itent
        lda     IT_AC,u
        adda    tmp3
        sta     tmp3
ar2     lda     #1              ; DEX, up to the armour's cap
        jsr     statmod
        cmpa    tmp3+1
        ble     ar3
        lda     tmp3+1
ar3     adda    tmp3
        sta     tmp3
        lda     #EF_PROT        ; a ring of protection
        jsr     wearing
        bcc     ar4
        lda     1,x
        anda    #$0F
        bne     ar3a
        lda     #1
ar3a    adda    tmp3
        sta     tmp3
ar4     lda     hclass          ; a thief dodges: 1 + level / 3
        cmpa    #CL_THIEF
        bne     ar5
        lda     hlev
        jsr     div3
        inca
        adda    tmp3
        sta     tmp3
ar5     tst     fight           ; the fight's: shield, bark, scroll; warding
        beq     ar7
        lda     fac
        adda    tmp3
        sta     tmp3
        lda     fmon
        jsr     monent
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD|MF_DEMON
        beq     ar7
        lda     #EF_WARD
        jsr     wearing
        bcc     ar7
        inc     tmp3
        inc     tmp3
ar7     ldb     tmp3
        tfr     b,a
        rts

; div3: A / 3 (A < 64)
div3    clrb
d3a     cmpa    #3
        blo     d3b
        suba    #3
        incb
        bra     d3a
d3b     tfr     b,a
        rts

; tohit: the hero's attack bonus, in A (signed)
tohit   ldb     hclass          ; base: level x num / den
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        lda     hlev
        ldb     CL_BABN,x
        mul
        lda     CL_BABD,x
        sta     ttmp            ; (not tmp: blow keeps its roll there)
        tfr     b,a
        clrb
th1     cmpa    ttmp
        blo     th2
        suba    ttmp
        incb
        bra     th1
th2     stb     tmp3            ; (the base)
        jsr     abilmod         ; + the ability
        adda    tmp3
        sta     tmp3
        jsr     weapon          ; + the weapon's enchantment
        beq     th3
        lda     1,x
        anda    #$0F
        adda    tmp3
        sta     tmp3
th3     lda     fhit
        adda    tmp3
        rts

; abilmod: the ability for the weapon in hand (a missile DEX, a light blade
; the better of STR and DEX, else STR), its modifier in A
abilmod jsr     weapon
        beq     am1
        lda     IT_FLAGS,u
        bita    #IF_MISSILE
        beq     am2
        lda     #1
        jmp     statmod
am2     lda     IT_WK,u
        bita    #WK_LIGHT
        beq     am1
        lda     #1
        jsr     statmod
        pshs    a
        clra
        jsr     statmod
        cmpa    ,s
        bge     am3
        lda     ,s
am3     leas    1,s
        rts
am1     clra
        jmp     statmod

; dmgbonus: the hero's damage bonus with the weapon in hand, in B (signed)
dmgbonus jsr    abilmod         ; the ability
        sta     tmp3
        jsr     weapon
        beq     db5
        lda     1,x             ; the enchantment
        anda    #$0F
        adda    tmp3
        sta     tmp3
        lda     hclass
        cmpa    #CL_THIEF       ; a thief's light blade: + level / 2
        bne     db2
        lda     IT_WK,u
        bita    #WK_LIGHT
        beq     db5
        lda     hlev
        lsra
        adda    tmp3
        sta     tmp3
        bra     db5
db2     cmpa    #CL_RANGER      ; a ranger's bow: + level / 3
        bne     db3
        lda     IT_FLAGS,u
        bita    #IF_MISSILE
        beq     db5
        lda     hlev
        jsr     div3
        adda    tmp3
        sta     tmp3
        bra     db5
db3     cmpa    #CL_FIGHTER     ; a fighter: + level / 5
        bne     db5
        lda     hlev
        clrb
db4     cmpa    #5
        blo     db4a
        suba    #5
        incb
        bra     db4
db4a    addb    tmp3
        stb     tmp3
db5     lda     fdmg
        adda    tmp3
        tfr     a,b
        rts

; attacks: how many blows a round, in B
attacks ldb     #1
        lda     hclass
        cmpa    #CL_FIGHTER
        beq     at1
        cmpa    #CL_PALADIN
        bne     at2
at1     lda     hlev            ; fighters and paladins: two from 7th level
        cmpa    #7
        blo     at8
        incb
        bra     at8
at2     cmpa    #CL_RANGER      ; a ranger with a bow: two
        bne     at3
        pshs    b
        jsr     weapon
        puls    b
        beq     at8
        lda     IT_WK,u
        bita    #WK_BOW
        beq     at8
        incb
        bra     at8
at3     cmpa    #CL_THIEF       ; a thief with a light blade: two from 5th
        bne     at8
        lda     hlev
        cmpa    #5
        blo     at8
        pshs    b
        jsr     weapon
        puls    b
        beq     at8
        lda     IT_WK,u
        bita    #WK_LIGHT
        beq     at8
        incb
at8     addb    fatk            ; haste, a potion of speed
        rts

; ---------------------------------------------------------------------------
; v_attack: ATTACK: the hero's blows this round
v_attack tst    fight
        bne     va1
        ldd     #MS_NOFOE
        jmp     msg
va1     lda     #1
        sta     acted
        jsr     attacks
        stb     cnt2
va2     jsr     target
        beq     va9
        jsr     blow
        tst     fight
        beq     va9
        dec     cnt2
        bne     va2
va9     rts

; blow: one blow at the foe at X
blow    stx     tmp4
        lda     FO_MON,x
        sta     argm
        jsr     monent
        stu     tmp2
        ; Maldrek: only when the bell has rung
        lda     FO_MON,x
        cmpa    #M_MALDREK_THE_HOLLOW_KING
        bne     bl0
        lda     #FL_BELLRUNG
        jsr     flagtst
        bne     bl0
        ldd     #MS_SMOKE
        jmp     msg
bl0     lda     #20             ; the roll
        jsr     rnd
        inca
        sta     tmp
        clr     tmp+1           ; (a critical)
        lda     FO_ASLEEP,x     ; asleep or held: it lands
        ora     FO_HELD,x
        bne     bl2
        lda     tmp
        cmpa    #1
        beq     blmiss
        cmpa    #20
        bne     bl1
        inc     tmp+1
        bra     bl2
bl1     jsr     tohit
        adda    tmp
        ldx     tmp4
        cmpa    FO_AC,x
        blt     blmiss
bl2     jsr     weapon          ; the damage: the dice (twice on a critical)
        beq     bl3
        lda     IT_DN,u
        tst     tmp+1
        beq     bl2a
        asla
bl2a    ldb     IT_DS,u
        jsr     dice
        pshs    d
        jsr     weapon
        clra
        ldb     IT_DP,u
        addd    ,s++
        bra     bl4
bl3     lda     #1              ; bare hands: a d3
        ldb     #3
        jsr     dice
bl4     std     argn
        jsr     dmgbonus
        sex
        addd    argn
        std     argn
        ldu     tmp2            ; a ranger's quarry: +2 on beasts and giants
        lda     hclass
        cmpa    #CL_RANGER
        bne     bl5
        lda     MO_FLAGS,u
        bita    #MF_BEAST|MF_GIANT
        beq     bl5
        ldd     argn
        addd    #2
        std     argn
bl5     jsr     egodmg          ; the weapon's ego
        tst     fsurp           ; a backstab: x (2 + level / 3)
        beq     bl6
        clr     fsurp
        lda     hlev
        jsr     div3
        adda    #2
        sta     tmp
        ldd     argn
        jsr     mul8
        std     argn
        ldd     #MS_BACKSTAB
        jsr     msg
bl6     tst     fsmite          ; a paladin's smite: + level (x2 on evil)
        beq     bl7
        clr     fsmite
        ldb     hlev
        ldu     tmp2
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD|MF_DEMON
        beq     bl6a
        aslb
bl6a    clra
        addd    argn
        std     argn
        ldd     #MS_SMITES
        jsr     msg
bl7     ldu     tmp2            ; a ghost: half from a plain weapon
        lda     MO_FLAGS,u
        bita    #MF_GHOST
        beq     bl8
        jsr     weapon
        beq     bl7a
        lda     1,x
        bne     bl8             ; (enchanted or with an ego: full)
bl7a    ldd     argn
        lsra
        rorb
        std     argn
bl8     ldd     argn            ; at least 1
        bgt     bl9
        ldd     #1
        std     argn
bl9     jsr     weapon          ; vampiric: a third of it back
        beq     bl10
        lda     1,x
        anda    #$F0
        cmpa    #EGO_VAMPIRIC<<4
        bne     bl10
        ldd     argn
        jsr     div3d
        jsr     healby
bl10    ldd     #MS_HIT
        tst     tmp+1
        beq     bl11
        ldd     #MS_CRIT
bl11    jsr     msg
        ldx     tmp4
        ldd     argn
        jmp     wound
blmiss  ldd     #MS_MISS
        jmp     msg

; egodmg: the weapon's ego's damage on top (argn), against the monster at tmp2
egodmg  jsr     weapon
        beq     eg9d
        lda     1,x
        lsra
        lsra
        lsra
        lsra
        beq     eg9d
        ldu     tmp2
        cmpa    #EGO_FLAMING
        bne     eg2d
        lda     MO_FLAGS,u
        bita    #MF_FIRE
        bne     eg9d
        bra     egd6
eg2d    cmpa    #EGO_FROST
        beq     egd6
        cmpa    #EGO_HOLY
        bne     eg3d
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD|MF_DEMON
        beq     eg9d
        lda     #2
        ldb     #6
        bra     egd
eg3d    cmpa    #EGO_VENOM
        bne     eg9d
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD
        bne     eg9d
        lda     #1
        ldb     #4
        bra     egd
egd6    lda     #1
        ldb     #6
egd     jsr     dice
        addd    argn
        std     argn
eg9d    rts

; wound: the foe at X takes D damage (and may die)
wound   clr     FO_ASLEEP,x     ; (that woke it; first: CLR would hide the
        pshs    d               ;   sign of what is left from the BGT)
        ldd     FO_HP,x
        subd    ,s++
        std     FO_HP,x
        bgt     wo9
        jmp     foedies
wo9     rts

; foedies: the foe at X is slain: its experience, its treasure
foedies lda     FO_MON,x
        sta     argm
        ldb     #$FF
        stb     FO_MON,x
        pshs    a
        jsr     monent
        ldd     #MS_DIES
        lda     MO_FLAGS,u
        bita    #MF_UNDEAD
        beq     fd1
        ldd     #MS_DESTROYED
        bra     fd1a
fd1     ldd     #MS_DIES
fd1a    jsr     msg
        ldd     kills
        addd    #1
        std     kills
        puls    a
        jsr     monent
        ldd     MO_XP,u
        jsr     gainxp
        lda     MO_TC,u
        jsr     loot
        jsr     alive
        bne     fd9
        jmp     endfight
fd9     rts

; endfight: the last foe down
endfight clr    fight
        lda     #1
        sta     dirty
        clr     fhit
        clr     fdmg
        clr     fac
        clr     fatk
        tst     fwander
        bne     ef9
        ldx     rsp             ; the room's lair is no more
        lda     ,x
        ora     #RS_DEAD
        sta     ,x
        lda     #VB_KILL
        jsr     hookv
ef9     jmp     here

; gainxp: D more experience, and the levels it brings
gainxp  addd    hxp
        bcc     gx1
        ldd     #$FFFF
gx1     std     hxp
gx2     lda     hlev
        cmpa    #MAXLEV
        bhs     gx9
        ldx     #XPTAB
        asla
        ldd     a,x
        cmpd    hxp
        bhi     gx9
        inc     hlev            ; a level up: hit points, the hit die's average
        ldb     hclass          ;   (rounded up: no bad luck) + CON, 1 at least
        lda     #CL_SIZE
        mul
        addd    #CLASSTAB
        tfr     d,x
        lda     CL_HD,x
        lsra
        inca
        sta     tmp
        lda     #2
        jsr     statmod
        adda    tmp
        bgt     gx3
        lda     #1
gx3     tfr     a,b
        clra
        addd    hmhp
        std     hmhp
        clr     hdrain
        jsr     maxhp
        std     hhp
        jsr     spmax
        sta     hsp
        clra
        ldb     hlev
        std     argn
        ldd     #MS_LEVELUP
        jsr     msg
        lda     #1
        sta     dirty
        bra     gx2
gx9     rts

; healby: D hit points back (up to the most)
healby  addd    hhp
        std     hhp
        jsr     maxhp
        cmpd    hhp
        bhs     hb9
        std     hhp
hb9     lda     #1
        sta     dirty
        rts

; hurt: the hero takes D damage
hurt    std     argn
        ldd     hhp
        subd    argn
        std     hhp
        lda     #1
        sta     dirty
        ldd     hhp
        bgt     hu9
        lda     #1
        sta     dead
hu9     rts

; ---------------------------------------------------------------------------
; foeturn: every foe standing acts
foeturn clr     acted
        ldx     #foes
ft1     stx     tmp4
        lda     FO_MON,x
        cmpa    #$FF
        beq     ft8
        sta     argm
        jsr     monent
        stu     tmp2
        lda     MO_SA,u         ; a troll's wounds close
        cmpa    #SA_REGEN
        bne     ft2
        ldd     FO_HP,x
        addd    #3
        cmpd    FO_MHP,x
        bls     ft1a
        ldd     FO_MHP,x
ft1a    std     FO_HP,x
ft2     tst     FO_ASLEEP,x
        bne     ft8
        tst     FO_HELD,x
        beq     ft3
        dec     FO_HELD,x
        bra     ft8
ft3     jsr     foeact
        tst     dead
        bne     ft9
ft8     ldx     tmp4
        leax    FO_SIZE,x
        cmpx    #foes+NFOE*FO_SIZE
        blo     ft1
        jsr     regenring
        inc     frnd
ft9     rts

; foeact: the foe at tmp4 (monster at tmp2) acts
foeact  ldu     tmp2
        lda     MO_SA,u
        cmpa    #SA_BREATH      ; breath, every third round
        bne     fa2
        lda     frnd
        jsr     mod3
        bne     fa2
        jmp     breath
fa2     cmpa    #SA_SPELL       ; a spell, every other round
        bne     fa3
        lda     frnd
        anda    #1
        beq     fa3
        jmp     fspell
fa3     lda     MO_N,u          ; its attacks
        sta     cnt2
        clr     tmp3            ; (its special not yet used this round)
fa4     jsr     fattack
        tst     dead
        bne     fa9
        dec     cnt2
        bne     fa4
fa9     rts

; mod3: A mod 3, Z set if 0
mod3    cmpa    #3
        blo     m3a
        suba    #3
        bra     mod3
m3a     tsta
        rts

; fattack: one attack of the foe at tmp4 (monster tmp2)
fattack lda     #20
        jsr     rnd
        inca
        sta     tmp
        cmpa    #1
        beq     fat8
        cmpa    #20
        beq     fat1
        ldx     tmp4            ; its attack bonus (the mirror's is its own)
        ldu     tmp2
        lda     MO_ATK,u
        ldb     FO_MON,x
        cmpb    #M_REFLECTION
        bne     fat0
        lda     mirratk
fat0    adda    tmp
        pshs    a
        jsr     armour
        cmpb    ,s+
        bgt     fat8
fat1    ldu     tmp2            ; a hit: its dice, twice on a 20
        ldx     tmp4
        lda     FO_MON,x
        cmpa    #M_REFLECTION
        bne     fat2
        lda     mirrdn
        ldb     mirrds
        bra     fat3
fat2    lda     MO_DN,u
        ldb     MO_DS,u
fat3    pshs    b
        ldb     tmp
        cmpb    #20
        bne     fat4
        asla
fat4    puls    b
        jsr     dice
        ldu     tmp2
        ldx     tmp4
        pshs    d
        lda     FO_MON,x
        cmpa    #M_REFLECTION
        bne     fat5
        ldb     mirrdp
        bra     fat6
fat5    ldb     MO_DP,u
fat6    clra
        addd    ,s++
        bgt     fat7
        ldd     #1
fat7    std     argn
        ldd     #MS_FOEHIT
        jsr     msg
        ldd     argn
        jsr     hurt
        tst     dead
        bne     fat9
        tst     tmp3            ; its special, on its first hit
        bne     fat9
        inc     tmp3
        jmp     special
fat8    ldd     #MS_FOEMISS
        jmp     msg
fat9    rts

; special: the foe's special touch
special ldu     tmp2
        lda     MO_SA,u
        cmpa    #SA_POISON
        bne     sp2
        tst     fpois
        bne     sp9
        lda     #2              ; CON
        jsr     savechk
        bcs     sp9
        ldu     tmp2
        lda     MO_TIER,u       ; (1 + tier / 3)d4
        jsr     div3
        inca
        ldb     #4
        jsr     dice
        std     argn
        ldd     #MS_POISON
        jsr     msg
        ldd     argn
        jmp     hurt
sp2     cmpa    #SA_PARALYZE
        bne     sp3
        lda     hclass          ; paladins from 3rd level: immune
        cmpa    #CL_PALADIN
        bne     sp2a
        lda     hlev
        cmpa    #3
        bhs     sp9
sp2a    tst     ffree           ; (only once a fight)
        bne     sp9
        lda     #4              ; WIS
        jsr     savechk
        bcs     sp9
        inc     ffree
        inc     flost
        ldd     #MS_PARALYZE
        jmp     msg
sp3     cmpa    #SA_DRAIN
        bne     sp4
        lda     #EF_WARD        ; an amulet of warding: immune
        jsr     wearing
        bcs     sp9
        lda     #4
        jsr     savechk
        bcs     sp9
        lda     #4
        jsr     rnd
        inca
        adda    hdrain
        sta     hdrain
        jsr     maxhp           ; (hit points no more than the new most)
        cmpd    hhp
        bhs     sp3a
        std     hhp
sp3a    ldd     #MS_DRAIN
        jmp     msg
sp4     cmpa    #SA_STEAL
        bne     sp9
        lda     #20             ; d20 x tier gold
        jsr     rnd
        inca
        ldu     tmp2
        ldb     MO_TIER,u
        mul
        std     argn
        tst     hgold
        bne     sp4a
        cmpd    hgold+1
        bls     sp4a
        ldd     hgold+1
        std     argn
sp4a    ldd     hgold+1
        subd    argn
        std     hgold+1
        bcc     sp4b
        dec     hgold
sp4b    ldd     argn
        beq     sp9
        ldd     #MS_STEAL
        jmp     msg
sp9     rts

; breath: (hd/2)d6, DEX save for half (a thief: none on a save, half without);
; fire warding halves fire
breath  ldu     tmp2
        lda     MO_HD,u
        lsra
        bne     br1
        lda     #1
br1     ldb     #6
        jsr     dice
        std     argn
        ldd     #MS_BREATH
        jsr     msg
        lda     #1
        jsr     savechk
        bcc     br2
        ldd     argn
        lsra
        rorb
        std     argn
        lda     hclass
        cmpa    #CL_THIEF
        bne     br3
        ldd     #0
        std     argn
        bra     br3
br2     lda     hclass
        cmpa    #CL_THIEF
        bne     br3
        ldd     argn
        lsra
        rorb
        std     argn
br3     ldu     tmp2
        lda     MO_FLAGS,u
        bita    #MF_FIRE
        beq     br4
        tst     ffire
        bne     br3a
        lda     #EF_FIREW
        jsr     wearing
        bcc     br4
br3a    ldd     argn
        lsra
        rorb
        std     argn
br4     ldd     argn
        beq     br9
        ldd     #MS_BURNED
        jsr     msg
        ldd     argn
        jmp     hurt
br9     ldd     #MS_DODGED
        jmp     msg

; fspell: (1 + hd/4)d6, WIS save for half
fspell  ldu     tmp2
        lda     MO_HD,u
        lsra
        lsra
        inca
        ldb     #6
        jsr     dice
        std     argn
        lda     #4
        jsr     savechk
        bcc     fs1
        ldd     argn
        lsra
        rorb
        std     argn
fs1     ldd     #MS_FSPELL
        jsr     msg
        ldd     argn
        jmp     hurt

; savechk: a saving throw on ability A against the fight's (or the level's)
; tier: d20 + level/2 + mod >= 10 + tier; carry set if made
savechk jsr     statmod
        sta     tmp
        lda     hlev
        lsra
        adda    tmp
        sta     tmp
        lda     #20
        jsr     rnd
        inca
        adda    tmp
        sta     tmp
        lda     curlev          ; (the tier: the dungeon level)
        tst     fight
        beq     sc1s
        pshs    a
        lda     fmon
        jsr     monent
        puls    a
        lda     MO_TIER,u
sc1s    adda    #10
        cmpa    tmp
        bgt     sc8s
        orcc    #1
        rts
sc8s    andcc   #$FE
        rts

; regenring: a ring of regeneration's hit point
regenring lda   #EF_REGEN
        jsr     wearing
        bcc     rg9
        ldd     #1
        jmp     healby
rg9     rts

; ---------------------------------------------------------------------------
; doflee: FLEE (or a move in a fight): back the way the hero came
v_flee
doflee  lda     #1
        sta     acted
        tst     finvis          ; invisible: sure
        bne     df2
        lda     hclass          ; a thief: always
        cmpa    #CL_THIEF
        beq     df2
        lda     #1              ; else 50% + 5% a point of DEX
        jsr     statmod
        sta     tmp
        asla
        asla
        adda    tmp
        adda    #50
        sta     tmp
        lda     #100
        jsr     rnd
        cmpa    tmp
        blt     df2
        ldd     #MS_FLEEFAIL
        jmp     msg
df2     clr     finvis
        clr     fight
        clr     acted
        lda     #1
        sta     dirty
        ldd     #MS_FLED
        jsr     msg
        lda     lastroom        ; back where the hero came from
        cmpa    curroom
        bne     df3
        clr     cnt             ; (no way back: any way out)
df2a    ldb     cnt
        jsr     exitok
        bcc     df2b
        inc     cnt
        lda     cnt
        cmpa    #4
        blo     df2a
        rts
df2b    cmpa    #$F0
        bhs     df9
df3     ldb     curroom
        stb     lastroom
        jmp     enter
df9     rts

; ---------------------------------------------------------------------------
; the dice
; rnd: a number 0..A-1, in A (A 0: 0)
rnd     pshs    b
        tsta
        beq     rn9
        pshs    a
        jsr     rnd8
        ldb     ,s+
        mul                     ; (the top byte of the 8x8 product)
rn9     puls    b,pc

; rnd8: a random byte, in A (B kept)
rnd8    pshs    b
        ldd     seed
        lsra
        rorb
        bcc     r81
        eora    #$B4
r81     std     seed
        bne     r82
        ldd     #$ACE1
        std     seed
r82     eora    seed+1
        puls    b,pc

; rndkey: the dice stirred by the moment a key was pressed
rndkey  pshs    a,b
        lda     TIMER+1
        eora    seed
        sta     seed
        jsr     rnd8
        puls    a,b,pc

; rnd16: a number 0..D-1, in D (a random byte's share of D: steps of D/256)
rnd16   std     tmp
        beq     r169
        jsr     rnd8
        sta     tmp2
        ldb     tmp+1
        mul
        tfr     a,b
        clra
        std     tmp3
        lda     tmp2
        ldb     tmp
        mul
        addd    tmp3
r169    rts

; dice: A dice of B sides, their sum in D
dice    sta     dcnt
        stb     dsid
        ldd     #0
        tst     dcnt
        beq     dc9
dc1     pshs    d
        lda     dsid
        jsr     rnd
        inca
        tfr     a,b
        clra
        addd    ,s++
        dec     dcnt
        bne     dc1
dc9     rts

; d4s: B d4s, their sum in D
d4s     tfr     b,a
        ldb     #4
        bra     dice

; mul8: D x tmp (8 bits), in D (no overflow checks; small numbers)
mul8    pshs    d
        lda     1,s
        ldb     tmp
        mul
        pshs    d
        lda     2,s
        ldb     tmp
        mul
        tfr     b,a
        clrb
        addd    ,s++
        leas    2,s
        rts

; div3d: D / 3, in D
div3d   pshs    d
        ldd     #0
        std     tmp
dd1     ldd     ,s
        subd    #3
        bcs     dd2
        std     ,s
        ldd     tmp
        addd    #1
        std     tmp
        bra     dd1
dd2     leas    2,s
        ldd     tmp
        rts
