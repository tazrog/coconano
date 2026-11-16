; ===========================================================================
; world.asm -- the levels, their rooms, moving about, looking, searching,
; traps, chests, wandering monsters, and the map.
;
; A level's data sits in the extended memory at $n0000 (n its number), read
; off the disk the first time the level is reached and kept there after.
; Each room's record is read from there into `room` when it is entered; its
; state (seen, its lair dead, its chest opened, ...) is in RSTATE, two bytes
; a room for every level, and goes into a saved game.
; ===========================================================================

; lhget: byte B of the current level's header, in A
lhget   clra
        std     xp24+1
        lda     curlev
        sta     xp24
        jmp     xget
; lhword: word B of it, in D
lhword  bsr     lhget
        pshs    a
        jsr     xnext
        tfr     a,b
        puls    a
        rts

; getroom: room A's record into `room`
getroom pshs    a
        ldb     #RM_SIZE
        mul
        addd    #LH_ROOMS
        std     xp24+1
        lda     curlev
        sta     xp24
        ldx     #room
        ldb     #RM_SIZE
        jsr     xread
        puls    a,pc

; rstate: room A's state on this level: its address in X
rstate  pshs    a,b
        ldb     curlev
        decb
        lda     #NRMAX
        mul
        addb    ,s              ; + the room (pshs a,b leaves A on top)
        adca    #0
        lslb
        rola
        addd    #RSTATE
        tfr     d,x
        puls    a,b,pc

; ---------------------------------------------------------------------------
; golevel: to level A, room B ($FF: its entry, $FE: its stair down), loading
; the level's data if it is not in the extended memory yet; its chapter's
; words the first time it is reached
golevel pshs    a,b
        tst     realxm          ; a CoCo 2: one level in the RAM at a time
        bne     gv0
        cmpa    lvram
        beq     gv1
        jsr     loadlev
        lda     ,s
        sta     lvram
        bra     gv1
gv0     jsr     xlvbit          ; a Nano: each level loaded once
        anda    xlv,x
        bne     gv1
        lda     ,s
        jsr     loadlev
        lda     ,s
        jsr     xlvbit
        ora     xlv,x
        sta     xlv,x
gv1     lda     ,s
        sta     curlev
        jsr     lvbit           ; the first time here: its chapter
        anda    lvseen,x
        bne     gv2
        jsr     lvbit
        ora     lvseen,x
        sta     lvseen,x
        jsr     cls
        ldb     #LH_CHAP
        jsr     lhword
        jsr     pstr
        lda     #11
        jsr     putc
        ldb     #LH_ARRIVE
        jsr     lhword
        jsr     pstr
        lda     #11
        jsr     putc
gv2     clr     fight
        lda     1,s             ; the room
        cmpa    #$FF
        bne     gv3
        ldb     #LH_ENTRY
        jsr     lhget
        bra     gv4
gv3     cmpa    #$FE
        bne     gv4
        ldb     #LH_STAIR
        jsr     lhget
gv4     leas    2,s
        sta     lastroom
        jmp     enter

; lvbit / xlvbit: the bit for level curlev (lvbit) or A (xlvbit) in A, and
; its byte's offset in X (0 or 1)
lvbit   lda     curlev
xlvbit  ldx     #0
        deca
        cmpa    #8
        blo     lb1
        suba    #8
        leax    1,x
lb1     ldb     #1
lb2     tsta
        beq     lb3
        aslb
        deca
        bra     lb2
lb3     tfr     b,a
        rts

; loadlev: level A's file off the disk into the extended memory
loadlev pshs    a
        ldd     #MS_LOADING
        jsr     msg
        puls    a
        ldx     #s_levf         ; "HKLEV00 DAT", its number in
        ldu     #nbuf
        ldb     #11
ll1     pshs    a
        lda     ,x+
        sta     ,u+
        puls    a
        decb
        bne     ll1
        clrb                    ; tens and units
ll2     cmpa    #10
        blo     ll3
        suba    #10
        incb
        bra     ll2
ll3     adda    #'0'
        sta     nbuf+6
        addb    #'0'
        stb     nbuf+5
        ldx     #nbuf
        jmp     dkload
s_levf  fcc     "HKLEV00 DAT"

; ---------------------------------------------------------------------------
; enter: into room A of this level: described, its hooks run, then its
; trap, its lair, or a wandering band
enter   sta     curroom
        jsr     getroom
        jsr     rstate
        stx     rsp
        lda     ,x
        ora     #RS_SEEN
        sta     ,x
        jsr     known
        jsr     endtext
        lda     #1
        jsr     describe
        ldx     rsp             ; its first-time hook
        lda     ,x
        bita    #RS_FIRST
        bne     en1
        ora     #RS_FIRST
        sta     ,x
        lda     #VB_FIRST
        jsr     hookv
en1     lda     #VB_ENTER
        jsr     hookv
        tst     fight           ; (a hook may have started one)
        bne     en9
        tst     won
        bne     en9
        jsr     trapchk
        tst     dead
        bne     en9
        lda     room+RM_MON     ; the lair
        cmpa    #$FF
        beq     en9
        ldx     rsp
        lda     ,x
        bita    #RS_DEAD
        bne     en9
        lda     room+RM_MON
        ldb     room+RM_CNT
        clr     fwander
        jmp     startfight
en9     rts

; known: the rooms this one's doors lead to go on the map, as ? if unseen
known   clr     cnt
kn1     ldb     cnt
        jsr     exitok
        bcs     kn2
        cmpa    #$F0
        bhs     kn2
        jsr     rstate
        ldb     ,x
        orb     #RS_KNOWN
        stb     ,x
kn2     inc     cnt
        lda     cnt
        cmpa    #6
        blo     kn1
        rts

; exitok: exit B (0-5) of this room: the room it leads to in A, carry clear
; if it can be seen (it exists and is not still hidden)
exitok  ldx     #room+RM_EX
        lda     b,x
        cmpa    #$FF
        beq     eo8
        pshs    a
        jsr     dirbit
        bita    room+RM_HIDE
        beq     eo1
        ldx     rsp
        lda     ,x
        bita    #RS_SECRET
        beq     eo7
eo1     puls    a
        andcc   #$FE
        rts
eo7     puls    a
eo8     orcc    #1
        rts

; dirbit: the bit for direction B in A
dirbit  lda     #1
db1     tstb
        beq     db9
        asla
        decb
        bra     db1
db9     rts

; ---------------------------------------------------------------------------
; describe: the room (A 1: in full; 0: only what is here and the way out)
describe pshs   a
        jsr     endtext
        tst     ,s
        beq     ds2
        ldd     room+RM_NAME    ; its name, a line of its own
        jsr     pstr
        lda     #10
        jsr     putc
        lda     room+RM_KIND
        bita    #RK_SPEC
        beq     ds1
        ldd     room+RM_DESC
        jsr     pstr
        bra     ds1a
ds1     ldb     #LH_SA          ; three sentences from the level's banks
        lda     room+RM_SA
        jsr     sentence
        ldb     #LH_SB
        lda     room+RM_SB
        jsr     sentence
        ldb     #LH_SC
        lda     room+RM_SC
        jsr     sentence
ds1a    jsr     endtext
ds2     puls    a
        jsr     here            ; what is lying here
        lda     room+RM_KIND    ; a chest
        bita    #RK_CHEST
        beq     ds3
        ldx     rsp
        lda     ,x
        ldd     #MS_CHEST
        bita    #RS_CHEST
        beq     ds2a
        ldd     #MS_CHESTOPEN
ds2a    jsr     msg
ds3     tst     fight
        beq     ds4
        jsr     foesay
ds4     jmp     exits

; sentence: sentence A of the bank whose table is at header word B
sentence pshs   a
        jsr     lhword
        addd    #0
        std     tmp
        puls    b
        clra
        lslb
        rola
        addd    tmp
        std     xp24+1
        lda     curlev
        sta     xp24
        jsr     xget
        pshs    a
        jsr     xnext
        tfr     a,b
        puls    a
        jsr     pstr
        lda     #' '
        jmp     putc

; exits: "Exits: north, east, down (locked)."
exits   ldd     #MS_EXITS
        jsr     pstr
        clr     cnt
        clr     cnt2            ; how many printed
ex1     ldb     cnt
        jsr     exitok
        bcs     ex3
        tst     cnt2
        beq     ex2
        lda     #','
        jsr     putc
        lda     #' '
        jsr     putc
ex2     inc     cnt2
        lda     cnt
        sta     argd
        ldd     #MS_DIR
        jsr     pstr
        ldb     cnt             ; locked?
        jsr     dirbit
        bita    room+RM_LOCK
        beq     ex3
        ldx     rsp
        lda     ,x
        bita    #RS_OPEN
        bne     ex3
        ldd     #MS_LOCKEDX
        jsr     pstr
ex3     inc     cnt
        lda     cnt
        cmpa    #6
        blo     ex1
        tst     cnt2
        bne     ex4
        ldd     #MS_NONE
        jsr     pstr
ex4     lda     #'.'
        jsr     putc
        jmp     endtext

; ---------------------------------------------------------------------------
; v_look: LOOK, or LOOK AT (EXAMINE) something
v_look  ldd     nounp
        beq     vl1
        jmp     v_exam
vl1     lda     #1
        jmp     describe

; v_move: N S E W U D
v_move  ldb     verb
        decb
        stb     argd
        ldx     #room+RM_EX
        lda     b,x
        cmpa    #$FF
        beq     mv_no
        sta     tmp+1
        jsr     dirbit          ; hidden, and not found?
        sta     tmp
        bita    room+RM_HIDE
        beq     mv1
        ldx     rsp
        lda     ,x
        bita    #RS_SECRET
        beq     mv_no
mv1     lda     tmp             ; locked?
        bita    room+RM_LOCK
        beq     mv3
        ldx     rsp
        lda     ,x
        bita    #RS_OPEN
        bne     mv3
        ldb     #LH_KEY         ; the key: carried?
        jsr     lhget
        jsr     hasitem
        bcs     mv2
        ldd     #MS_LOCKED
        jmp     msg
mv2     jsr     argitem
        ldd     #MS_UNLOCK
        jsr     msg
        jsr     opendoor
mv3     lda     tmp+1
        cmpa    #$FE            ; the stairs
        beq     mvlev
        lda     curroom
        sta     lastroom
        lda     tmp+1
        jsr     enter
        jmp     aftermove
mv_no   ldd     #MS_NOWAY
        jmp     msg
mvlev   ldb     argd
        cmpb    #4
        beq     mvup
        lda     curlev          ; down: the next level's entry
        inca
        ldb     #$FF
        jmp     golevel
mvup    lda     curlev          ; up: the level above's stair
        deca
        ldb     #$FE
        jmp     golevel

; opendoor: the locked door just opened, on both its sides
opendoor ldx    rsp
        lda     ,x
        ora     #RS_OPEN
        sta     ,x
        lda     tmp+1
        cmpa    #$F0
        bhs     od9
        jsr     rstate
        lda     ,x
        ora     #RS_OPEN
        sta     ,x
od9     rts

; aftermove: a move made: the time passes, a ring heals, a band may come
aftermove ldd   turns
        addd    #1
        std     turns
        jsr     regenring
        tst     fight
        bne     am9
        tst     dead
        bne     am9
        lda     room+RM_KIND    ; never at a stair or a merchant's
        bita    #RK_ENTRY|RK_STAIR|RK_SHOP|RK_BOSS
        bne     am9
        lda     #10
        jsr     rnd
        tsta
        bne     am9
; wander: a band of the level's wandering monsters comes
wander  jsr     wandmon
        cmpa    #$FF
        beq     am9
        sta     fmon
        jsr     groupsize
        decb                    ; (wandering bands are smaller)
        bne     wa1
        incb
wa1     lda     #1
        sta     fwander
        lda     fmon
        jmp     startfight
am9     rts

; wandmon: one of this level's wandering monsters, at random, in A ($FF none)
wandmon ldb     #LH_WAND
        jsr     lhget           ; count them
        clr     cnt
        ldx     #nbuf
wm1     cmpa    #$FF
        beq     wm2
        sta     ,x+
        inc     cnt
        lda     cnt
        cmpa    #6
        bhs     wm2
        jsr     xnext
        bra     wm1
wm2     lda     cnt
        beq     wm9
        jsr     rnd
        ldx     #nbuf
        lda     a,x
        rts
wm9     lda     #$FF
        rts

; groupsize: how many of monster A in a band, in B
groupsize pshs  a
        jsr     monent
        lda     MO_GROUP,u
        anda    #$0F            ; hi
        sta     tmp
        lda     MO_GROUP,u
        lsra
        lsra
        lsra
        lsra                    ; lo
        sta     tmp+1
        lda     tmp
        suba    tmp+1
        inca
        jsr     rnd
        adda    tmp+1
        tfr     a,b
        puls    a,pc

; ---------------------------------------------------------------------------
; trapchk: the room's trap, if it has one still set
trapchk lda     room+RM_TRAP
        beq     tc9
        ldx     rsp
        lda     ,x
        bita    #RS_TRAP
        bne     tc9
        ora     #RS_TRAP
        sta     ,x
        lda     hclass          ; a thief may see it in time
        cmpa    #CL_THIEF
        bne     tc2
        lda     #100
        jsr     rnd
        pshs    a
        lda     hlev
        ldb     #5
        mul
        addb    #50
        cmpb    ,s+
        bls     tc2
        ldd     #MS_TRAPSEEN
        jsr     msg
        ldb     curlev
        lda     #10
        mul
        jmp     gainxp
tc2     lda     room+RM_TRAP    ; it goes off: its kind, then the damage
        ldx     #TRAPMSG
        deca
        asla
        ldd     a,x
        jsr     msg
        ldb     curlev          ; (level)d4, half if a DEX save is made
        jsr     d4s
        pshs    d
        lda     #1
        jsr     savechk
        puls    d
        bcc     tc3
        lsra
        rorb
        pshs    d
        ldd     #MS_HALF
        jsr     msg
        puls    d
tc3     jmp     hurt
tc9     rts

; ---------------------------------------------------------------------------
; v_search: SEARCH: hidden doors, a trap
v_search ldd    #MS_SEARCH
        jsr     msg
        lda     room+RM_HIDE    ; a hidden door here?
        beq     vs8
        ldx     rsp
        lda     ,x
        bita    #RS_SECRET
        bne     vs8
        lda     hclass          ; thieves 75%, others 35% + 5% a point of WIS
        cmpa    #CL_THIEF
        bne     vs1
        ldb     #75
        bra     vs2
vs1     lda     #4
        jsr     statmod         ; (signed: 35 + 5 x the modifier)
        sta     tmp
        asla
        asla
        adda    tmp
        adda    #35
        tfr     a,b
vs2     stb     tmp
        lda     #100
        jsr     rnd
        cmpa    tmp
        bhs     vs8
        ldx     rsp
        lda     ,x
        ora     #RS_SECRET
        sta     ,x
        jsr     known
        ldd     #MS_FOUNDDOOR
        jsr     msg
        jmp     exits
vs8     ldd     #MS_NOTHING
        jsr     msg
        lda     #8              ; searching takes time
        jsr     rnd
        tsta
        bne     vs9
        jmp     wander
vs9     rts

; ---------------------------------------------------------------------------
; v_map: the map of what has been seen of this level
v_map   jsr     clsall
        ldx     #TEXT+512
        stx     slim
        ldx     #TEXT+SCRW      ; its title
        stx     tmp4
        ldb     #LH_TITLE
        jsr     lhword
        jsr     strbuf
        ldu     #nbuf
        jsr     stxt
        ldb     #LH_NROOM
        jsr     lhget
        sta     cnt2
        clr     cnt
vm2     lda     cnt
        jsr     getroom
        jsr     rstate
        lda     ,x
        bita    #RS_SEEN|RS_KNOWN
        beq     vm8
        sta     tmp3            ; its state
        lda     room+RM_XY      ; its place on the screen: x*3+1, line y*2+2
        lsra
        lsra
        lsra
        lsra
        ldb     #3
        mul
        incb
        stb     tmp
        lda     room+RM_XY
        anda    #$0F
        asla
        adda    #2
        ldb     #SCRW
        mul
        addb    tmp
        adca    #0
        addd    #TEXT
        tfr     d,u
        jsr     mapsym          ; its symbol
        jsr     scrc
        sta     ,u
        lda     tmp3
        bita    #RS_SEEN
        beq     vm8
        ldb     #2              ; its doors east and south
        jsr     mapdoor
        bcs     vm3
        sta     1,u
        sta     2,u
vm3     ldb     #1
        jsr     mapdoor
        bcs     vm8
        cmpa    #'-'
        bne     vm4
        lda     #':'
vm4     jsr     scrc
        sta     SCRW,u
vm8     inc     cnt
        lda     cnt
        cmpa    cnt2
        blo     vm2
        lda     curroom         ; (the room record back)
        jsr     getroom
        ldx     #TEXT+15*SCRW   ; the key
        stx     tmp4
        ldu     #s_mapkey
        jsr     stxt
        lda     #BOTLINE        ; (the cursor out of the way)
        sta     line
        lda     #31
        sta     col
        jsr     getkey
        jsr     clsall
        jsr     status
        lda     #1
        jmp     describe
s_mapkey fcc    "@YOU <UP >DOWN ?UNSEEN +LOCKED"
        fcb     0

; mapsym: the symbol for the room in `room` (state in tmp3), in A
mapsym  lda     cnt
        cmpa    curroom
        bne     ms1
        lda     #'@'
        rts
ms1     lda     tmp3
        bita    #RS_SEEN
        bne     ms2
        lda     #'?'
        rts
ms2     lda     room+RM_KIND
        bita    #RK_ENTRY
        beq     ms3
        lda     #'<'
        rts
ms3     bita    #RK_STAIR
        beq     ms4
        lda     #'>'
        rts
ms4     bita    #RK_SHOP
        beq     ms5
        lda     #'$'
        rts
ms5     lda     #'#'
        rts

; mapdoor: the door of `room` in direction B, as seen on the map: '-' (in
; screen code), '+' if locked; carry set if there is none to show
mapdoor pshs    u
        ldx     #room+RM_EX
        lda     b,x
        cmpa    #$F0
        bhs     md8
        pshs    b
        jsr     dirbit
        sta     tmp2
        puls    b
        bita    room+RM_HIDE
        beq     md1
        lda     tmp3
        bita    #RS_SECRET
        beq     md8
md1     lda     tmp2
        bita    room+RM_LOCK
        beq     md2
        lda     tmp3
        bita    #RS_OPEN
        bne     md2
        lda     #'+'
        bra     md3
md2     lda     #'-'
md3     cmpb    #1
        beq     md4             ; (south: the caller makes it ':')
        jsr     scrc
md4     puls    u
        andcc   #$FE
        rts
md8     puls    u
        orcc    #1
        rts

; ---------------------------------------------------------------------------
; v_open: OPEN a chest (or a door: a hook's business, or the key's)
v_open  lda     room+RM_KIND
        bita    #RK_CHEST
        beq     vo8
        ldx     rsp
        lda     ,x
        bita    #RS_CHEST
        beq     vo1
        ldd     #MS_CHESTOPEN
        jmp     msg
vo1     ora     #RS_CHEST
        sta     ,x
        lda     room+RM_KIND    ; trapped?
        bita    #RK_CTRAP
        beq     vo3
        lda     hclass
        cmpa    #CL_THIEF
        bne     vo2
        lda     #100
        jsr     rnd
        pshs    a
        lda     hlev
        ldb     #3
        mul
        addb    #60
        cmpb    ,s+
        bls     vo2
        ldd     #MS_DISARM
        jsr     msg
        bra     vo3
vo2     ldd     #MS_CHESTTRAP
        jsr     msg
        ldb     curlev
        jsr     d4s
        jsr     hurt
        tst     dead
        bne     vo9
vo3     ldd     #MS_OPENCHEST
        jsr     msg
        lda     #4              ; its treasure: class 4 loot, onto the floor
        jsr     loot
        jsr     here
vo9     rts
vo8     ldd     #MS_NOOPEN
        jmp     msg
