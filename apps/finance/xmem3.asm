; ===========================================================================
; xmem3.asm -- the CoCo 3 edition's extended memory: on a CoCo 3 Nano the
; Nano's port itself (xmtest finds it and makes the routines below jump to
; the port's own); on a real CoCo 3 with 512K, the port done with the
; GIME's MMU.
;
; The program keeps using the port's 20-bit addresses (defs.asm's banks),
; so everything above this is the same as on the Nano.  Here an address is
; a virtual block (bits 19-13: 0-127) and a place in it; XMAP gives each
; virtual block the physical 8K block that holds it, and a read or a write
; maps that block into the window ($2000-$3FFF) and steps on, to the next
; block at the end of one.
;
; What 512K has room for (MAXREC3 17408):
;   transactions $00000-$21FFF   17 blocks   physical $00-$10
;   the list     $80000-$887FF    5          $11-$15
;   payees       $A0000-$AFFFF    8          $16-$1D
;   sort A       $B0000-$C55FF   11          $1E-$28
;   sort B       $D0000-$E55FF   11          $29-$2F, $37, $39, $3C, $3D
;   scratch      $F0000-$F1FFF    1          $3E (and every block not
;                                            listed, so nothing can stray)
; The rest of the 512K: $30-$33 the program, $34-$36 the screen, $38
; $3A $3B the program's low memory, $3F left alone (the GIME's vectors).
; ===========================================================================

XSCRB   equ     $3E

XMAP    fcb     $00,$01,$02,$03,$04,$05,$06,$07         ; 0-7    transactions
        fcb     $08,$09,$0A,$0B,$0C,$0D,$0E,$0F         ; 8-15
        fcb     $10,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB   ; 16
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 24-31
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 32-39
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 40-47
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 48-55
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 56-63
        fcb     $11,$12,$13,$14,$15,XSCRB,XSCRB,XSCRB   ; 64-71  the list
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 72-79
        fcb     $16,$17,$18,$19,$1A,$1B,$1C,$1D         ; 80-87  payees
        fcb     $1E,$1F,$20,$21,$22,$23,$24,$25         ; 88-95  sort A
        fcb     $26,$27,$28,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB       ; 96-103
        fcb     $29,$2A,$2B,$2C,$2D,$2E,$2F,$37         ; 104-111 sort B
        fcb     $39,$3C,$3D,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB       ; 112-119
        fcb     XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB,XSCRB ; 120-127 scratch

; xmtest: carry clear if there is room.  On a CoCo 3 Nano, the Nano's port
; when it has 2 MB or more (xport); otherwise 512K.
xmtest  jsr     xprobe
        bcs     xmt0
        lda     #$FF            ; the port: how big?
        sta     XM0
        lda     XM0
        clr     XM0
        cmpa    #$1F
        blo     xmt0            ; (1 MB: the firmware from before; the MMU then)
        jsr     xmsize          ; the sort buffers above the first megabyte
        lda     #1
        sta     xport
        jsr     xpatch
        andcc   #$FE
        rts
xmt0    lda     #XB_SRA1        ; the 512K: the banks of old, 17,408 entries
        sta     xbsrta
        lda     #XB_SRB1
        sta     xbsrtb
        ldd     #MAXREC3
        std     maxrec
        std     maxsort
        jmp     xm512

; xprobe: carry clear if the Nano's port answers, found by reading alone
; (on a real CoCo 3 $FF50-$FF53 may be a disk controller's, so nothing is
; written there): its low address byte steps on with each read of $FF53.
xprobe  pshs    a
        lda     XM2
        sta     xa2
        lda     XMD
        inc     xa2
        lda     XM2
        cmpa    xa2
        bne     xpr9
        lda     XMD
        inc     xa2
        lda     XM2
        cmpa    xa2
        bne     xpr9
        andcc   #$FE
        puls    a,pc
xpr9    orcc    #1
        puls    a,pc

; xpatch: the routines below made the port's, each its first bytes a JMP
xpatch  pshs    d,x,u
        ldu     #xptab
xpa1    ldx     ,u++
        beq     xpa9
        lda     #$7E            ; JMP
        sta     ,x
        ldd     ,u++
        std     1,x
        bra     xpa1
xpa9    puls    d,x,u,pc
xptab   fdb     xrda,pxrda,xrdb,pxrdb,xwra,pxwra,xwrb,pxwrb
        fdb     xfix,pxfix,xrdn,pxrdn,xwrn,pxwrn,xget3,pxget3
        fdb     0

; the port's own: as the MMU's routines, registers and flags the same
pxrda   lda     XMD
        rts
pxrdb   ldb     XMD
        rts
pxwra   sta     XMD
        rts
pxwrb   stb     XMD
        rts
pxfix   pshs    cc,a
        lda     xa0
        sta     XM0
        lda     xa1
        sta     XM1
        lda     xa2
        sta     XM2             ; (last: it fetches)
        puls    cc,a,pc
pxrdn   pshs    d,y
pxr1    lda     XMD
        sta     ,x+
        leay    -1,y
        bne     pxr1
        puls    d,y,pc
pxwrn   pshs    d,y
pxw1    lda     ,x+
        sta     XMD
        leay    -1,y
        bne     pxw1
        puls    d,y,pc
pxget3  pshs    a
        lda     XM0
        sta     ,x
        lda     XM1
        sta     1,x
        lda     XM2
        sta     2,x
        puls    a,pc

; xm512: carry clear if there is 512K.  On a 128K CoCo 3 the blocks below
; $30 are the same memory as those from $30: a byte written to block $00
; shows in block $30, the program's own $8000 (put back at once).
xm512   pshs    a
        clr     MMUW            ; block $00 in the window
        lda     $8000           ; (block $30)
        coma
        sta     WIN
        coma
        cmpa    $8000
        beq     xmt1
        sta     $8000           ; it changed: 128K (and it is put back)
        lda     #PB_SCR
        sta     MMUW
        orcc    #1
        puls    a,pc
xmt1    andcc   #$FE
        puls    a,pc

; xfix: the address xa0-xa2 (as the port's XM0-XM2) to the block and the
; place in it.  All registers and the flags kept.
xfix    pshs    cc,d,x
        lda     xa0
        ldb     xa1
        lsra                    ; the virtual block: bits 19-13
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        andb    #$7F
        stb     xvb
        ldx     #XMAP
        lda     b,x
        sta     xpb
        lda     xa1             ; the place: bits 12-0, in the window
        anda    #$1F
        ora     #WIN/256
        ldb     xa2
        std     xp
        puls    cc,d,x,pc

; xnext: on to the start of the next block.  All registers kept.
xnext   pshs    cc,b,x
        ldx     #WIN
        stx     xp
        ldb     xvb
        incb
        andb    #$7F
        stb     xvb
        ldx     #XMAP
        ldb     b,x
        stb     xpb
        puls    cc,b,x,pc

; xrda / xrdb: the next byte into A / B.  xwra / xwrb: A / B out.  The
; flags as LDA/STA leave them; the carry and every other register kept.
xrda    pshs    cc,x
        lda     xpb
        sta     MMUW
        ldx     xp
        lda     ,x+
        cmpx    #WINEND
        bhs     xra2
        stx     xp
        puls    cc
        tsta
        puls    x,pc
xra2    jsr     xnext
        puls    cc
        tsta
        puls    x,pc

xrdb    pshs    cc,x
        ldb     xpb
        stb     MMUW
        ldx     xp
        ldb     ,x+
        cmpx    #WINEND
        bhs     xrb2
        stx     xp
        puls    cc
        tstb
        puls    x,pc
xrb2    jsr     xnext
        puls    cc
        tstb
        puls    x,pc

xwra    pshs    cc,b,x
        ldb     xpb
        stb     MMUW
        ldx     xp
        sta     ,x+
        cmpx    #WINEND
        bhs     xwa2
        stx     xp
        puls    cc
        tsta
        puls    b,x,pc
xwa2    jsr     xnext
        puls    cc
        tsta
        puls    b,x,pc

xwrb    pshs    cc,a,x
        lda     xpb
        sta     MMUW
        ldx     xp
        stb     ,x+
        cmpx    #WINEND
        bhs     xwb2
        stx     xp
        puls    cc
        tstb
        puls    a,x,pc
xwb2    jsr     xnext
        puls    cc
        tstb
        puls    a,x,pc

; xrdn: Y bytes (not 0) from the extended memory to X.  xwrn: Y bytes from
; X out to it.  X left past them; D, U and Y kept.
xrdn    pshs    d,y,u
        ldb     xpb
        stb     MMUW
        ldu     xp
xrn1    lda     ,u+
        sta     ,x+
        cmpu    #WINEND
        blo     xrn2
        jsr     xnext
        ldu     xp
        ldb     xpb
        stb     MMUW
xrn2    leay    -1,y
        bne     xrn1
        stu     xp
        puls    d,y,u,pc
xwrn    pshs    d,y,u
        ldb     xpb
        stb     MMUW
        ldu     xp
xwn1    lda     ,x+
        sta     ,u+
        cmpu    #WINEND
        blo     xwn2
        jsr     xnext
        ldu     xp
        ldb     xpb
        stb     MMUW
xwn2    leay    -1,y
        bne     xwn1
        stu     xp
        puls    d,y,u,pc

; xset: bank A, address X
xset    sta     xa0
        stx     xa1
        jmp     xfix

; xget3 / xput3: the address to and from the 3 bytes at X
xget3   pshs    d
        ldd     xp              ; bits 12-0
        anda    #$1F
        stb     2,x
        pshs    a
        ldb     xvb             ; bits 19-13
        lslb
        lslb
        lslb
        lslb
        lslb
        orb     ,s+
        stb     1,x
        ldb     xvb
        lsrb
        lsrb
        lsrb
        stb     ,x
        puls    d,pc
xput3   pshs    d
        lda     ,x
        sta     xa0
        ldd     1,x
        std     xa1
        jsr     xfix
        puls    d,pc
