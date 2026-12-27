; ---------------------------------------------------------------------------
; boot3.asm -- SUPER COCO NANO BASIC: the CoCo 3 at reset
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; A CoCo 3 comes out of reset with the GIME's registers clear: the MMU off
; (the CPU sees blocks $38-$3F), ROM mode, and the 16K internal + 16K
; external map, so this code -- in the internal ROM's first half -- is what
; runs.  It sets the GIME up, copies the whole ROM into the RAM under it and
; leaves the machine in all-RAM mode, as every CoCo 3 BASIC runs, so that
; programs may patch BASIC where it stands.
;
; The copy has to be done a word at a time with the map switched between
; reads and writes: in ROM mode the GIME takes reads of blocks $3C-$3F from
; the ROM and drops writes there, and in RAM mode the code doing the copy
; would vanish from under itself.  So a short loop is put in low RAM and run
; from there.
;
; A warm start (the reset button with a program running that has set RSTFLG
; and RSTVEC, BASIC included) finds BASIC already in the RAM and goes
; straight back to RAM mode.

RESET   orcc    #$50
        lds     #$0400                  ; (below the text screen; RAM all along)
        ldx     #MMUTSK                 ; the MMU's registers before the MMU
        ldd     #$3839                  ; is on: both tasks blocks $38-$3F
b3_rs1     std     ,x++
        addd    #$0202
        cmpx    #MMUTSK+8
        blo     b3_rs1
        ldd     #$3839
b3_rs1a    std     ,x++
        addd    #$0202
        cmpx    #MMUTSK+16
        blo     b3_rs1a
        clr     INIT1                   ; task 0, the timer on the line rate
        lda     #G0ROM32                ; the MMU on, 32K of internal ROM
        sta     INIT0
        clr     IRQENR                  ; none of the GIME's interrupts
        clr     FIRQENR
        clra
        tfr     a,dp
        ; the two routines that must run from low RAM go to $0200
        ldx     #b3_cpyimg
        ldu     #$0200
b3_rs4     lda     ,x+
        sta     ,u+
        cmpx    #b3_cpyend
        blo     b3_rs4
        ; a warm start?  RSTFLG $55 and RSTVEC pointing at a NOP, as on any
        ; CoCo -- and BASIC's own copy still in the RAM (in ROM mode the RAM
        ; under $8000 up cannot be read: wchk looks in RAM mode)
        lda     RSTFLG
        cmpa    #$55
        bne     b3_rs3
        jsr     $0200+b3_wchk-b3_cpyimg
        cmpd    #$5343                  ; "SC": the copy is there
        bne     b3_rs3
        ldx     RSTVEC
        lda     ,x
        cmpa    #$12                    ; NOP
        bne     b3_rs3
        lbsr    GIMEST                  ; the GIME as BASIC keeps it
        sta     SAMTY+1                 ; RAM mode
        jmp     [RSTVEC]
b3_rs3     ; a cold start: copy the ROM into the RAM below it
        ldd     H.FNDRV                 ; drives 0-3 the FujiNet's stay so:
        cmpd    #$464E                  ; its CONFIG ends in a cold start
        bne     b3_rs3a
        lda     $FF41                   ; (if there is a Becker port still)
        anda    #$FD
        bne     b3_rs3a
        lda     #$46
        bra     b3_rs3b
b3_rs3a    clra
        clrb
b3_rs3b    pshs    d
        jsr     $0200                   ; returns in RAM mode
        ldx     #$FE00                  ; the constant page's variables: none
b3_rs5     clr     ,x+                     ; yet (the vectors are set by COLD)
        cmpx    #FEVECS
        blo     b3_rs5
        puls    d
        std     H.FNDRV
        lbsr    GIMEST
        lbra    COLD
; the copy loop, run at $0200: ROM to RAM, $8000-$FDFF
b3_cpyimg  ldx     #$8000
b3_cpy1    stb     SAMTY                   ; ROM: read a word
        ldu     ,x
        stb     SAMTY+1                 ; RAM: write it
        stu     ,x++
        cmpx    #$FE00
        blo     b3_cpy1
        rts
b3_wchk    clr     SAMTY+1                 ; RAM mode: BASIC's signature
        ldd     SIGADR
        clr     SAMTY                   ; ROM mode again
        rts
b3_cpyend

; GIMEST: the GIME's registers as BASIC runs: the MMU on, task 0 holding
; blocks $38-$3F, the 32-column COCO-compatible screen, the palette loaded.
; In the shadows at $FE00 a program can read what was written.
GIMEST  lda     #G0ROM32
        sta     INIT0
        sta     H.INIT0
        clr     INIT1
        clr     IRQENR
        clr     FIRQENR
        lbsr    VIDCC                   ; the video registers: COCO mode
; PALSET: the palette loaded with CoCo-compatible colours, for a composite
; monitor (H.MONTY 0, as Tandy's BASIC starts) or an RGB one (1)
PALSET  ldx     #PALIMG
        ldu     #PALREG
        tst     H.MONTY
        beq     b3_gs1
        leax    16,x                    ; (the RGB table)
b3_gs1     ldb     #16
b3_gs2     lda     ,x+
        sta     ,u+
        decb
        bne     b3_gs2
        rts

; VIDCC: the GIME's video in COCO mode, the screen where the SAM puts it in
; the top 64K (block $38 up): what a CoCo 2 program expects
VIDCC   lda     #G0ROM32
        sta     INIT0
        sta     H.INIT0
        ldd     #0
        std     VMODE                   ; $FF98/$FF99
        sta     VBORD
        sta     VSCRL
        ldd     #$E000
        std     VOFFS                   ; $FF9D/$FF9E: physical $70000
        clr     HOFFS
        rts

; The palettes, as every CoCo 3 BASIC loads them -- slots 0-7 the 6847's
; eight colours, 8-11 the two-colour graphics', 12-15 the text's -- for a
; composite monitor, and then for an RGB one.  (The CoCo 3 Nano draws a slot
; still holding one of these in the 6847's own colour.)
PALIMG  fcb     $12,$24,$0B,$07,$3F,$1F,$09,$26,$00,$12,$00,$3F,$00,$12,$00,$26
        fcb     $12,$36,$09,$24,$3F,$1B,$2D,$26,$00,$12,$00,$3F,$00,$12,$00,$26

; FIRQ from the cartridge slot's CART line: a Program Pak starts.  As on a
; CoCo 3, the machine goes back to ROM mode with the 16K internal + 16K
; external map, so the cartridge appears at $C000 with this BASIC at
; $8000-$BFFF beneath it for its calls through $A000 (and to the places in
; it that mscompat.asm keeps where Microsoft's are).  Nothing that lives
; above $C000 may stay hooked in: the disk system's RAM hooks are undone.
; (This code is in the first 16K, so it is the same in ROM as in RAM.)
CARTGO  lda     PIA1B                   ; clear the flag
        ldu     #$C000
CARTX   lds     #LINBUF+LBUFMX-1        ; (start the cartridge at U)
        clr     RSTFLG                  ; its reset is a cold start
        ldx     #RVEC0
        lda     #$39                    ; RTS
b3_cg1     sta     ,x+
        cmpx    #RVEC0+3*RVECS
        blo     b3_cg1
        clr     COMVE3                  ; no disk keywords
        clr     COMVE3+5
        clr     H.WIDTH                 ; the 32-column screen
        lbsr    VIDCC
        lda     #G0ROM16
        sta     INIT0
        sta     H.INIT0
        sta     SAMTY                   ; ROM mode
        jmp     ,u

; DKCHK: at a cold start, a cartridge that begins "DK" starts itself at
; $C002, as Color BASIC has always allowed (Downland does it, and asks for
; no CART interrupt).  Disk BASIC begins that way too, and so do the DOSes
; made from it (HDB-DOS ...): they are known by what follows, DSKCON's
; vectors, the second ($C006) pointing at its parameters, $00EA.  This
; BASIC has its own disk system, so one of those in the slot is left alone.
; Returns with the machine as it was if nothing starts.
DKCHK   lda     #G0ROM16                ; the cartridge at $C000
        sta     INIT0
        sta     SAMTY                   ; ROM mode
        ldd     $C000
        cmpd    #$444B                  ; "DK"
        bne     b3_dk9
        ldd     $C006
        cmpd    #$00EA                  ; a Disk BASIC
        beq     b3_dk9
        ldu     #$C002
        bra     CARTX
b3_dk9     lda     #G0ROM32
        sta     INIT0
        sta     SAMTY+1                 ; RAM mode again
        rts
