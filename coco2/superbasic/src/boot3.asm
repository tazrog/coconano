; ---------------------------------------------------------------------------
; boot3.asm -- SUPER COCO2 NANO BASIC: the CoCo 2 at reset
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The BASIC is two ROMs, as a CoCo 2's always were: 16K at $8000-$BFFF and
; 16K (less the I/O page) in the cartridge window at $C000-$FEFF, holding
; the disk system and the graphics.  It runs from ROM, in SAM map type 0.
;
; A game cartridge takes the second ROM's place.  Nothing a cartridge calls
; (the $A000 vectors, mscompat.asm's addresses) may then reach above $C000;
; and BASIC itself does not start without its second half.

RESET   orcc    #$50
        lds     #LINBUF+LBUFMX-1        ; (clear of $03F0 up, which is kept)
        sta     SAMTY                   ; ROM mode, and the normal speed
        sta     SAMR1
        sta     $FFDD                   ; 64K RAM chips (the Nano needs no
        clra                            ; telling; a real CoCo 2's SAM does)
        tfr     a,dp
        lbsr    PART2                   ; the second half there?
        bne     b3_cold
        lda     RSTFLG                  ; a warm start?  RSTFLG $55 and
        cmpa    #$55                    ; RSTVEC at a NOP, as on any CoCo
        bne     b3_cold
        ldx     RSTVEC
        lda     ,x
        cmpa    #$12
        bne     b3_cold
        jmp     [RSTVEC]
b3_cold clr     H.FNML
        ldd     H.FNDRV                 ; drives 0-3 the FujiNet's stay so:
        cmpd    #$464E                  ; its CONFIG ends in a cold start
        bne     b3_cl1
        lda     $FF41                   ; (if there is a Becker port still)
        anda    #$FD
        beq     b3_cl2
b3_cl1  clr     H.FNDRV
        clr     H.FNDRV+1
b3_cl2  lbra    COLD

; PART2: Z set if the second ROM is in the cartridge window, whole and from
; the same build as this one (tools/split.py stamps the two alike).  From
; $E000 it is in the RAM, where a program can have written over it: so its
; bytes there are added up, a tenth of a second, against its header's sum.
PART2   ldd     DOSSIG
        cmpd    #$5332                  ; "S2"
        bne     b3_p29
        ldd     DOSSIG+2
        cmpd    BLDID
        bne     b3_p29
        ldx     #$E000
        ldd     #0
b3_p21  addb    ,x+
        adca    #0
        cmpx    #$FF00
        blo     b3_p21
        cmpd    DOSSUM
b3_p29  rts

; FIRQ from the cartridge slot's CART line: a Program Pak starts.  The disk
; system's RAM hooks and keywords go: they live above $C000.
CARTGO  lda     PIA1B                   ; clear the flag
        ldu     #$C000
CARTX   lds     #LINBUF+LBUFMX-1        ; (start the cartridge at U)
        clr     RSTFLG                  ; its reset is a cold start
        ldx     #RVEC0
        lda     #$39                    ; RTS
b3_cg1  sta     ,x+
        cmpx    #RVEC0+3*RVECS
        blo     b3_cg1
        clr     COMVE3                  ; no disk keywords
        clr     COMVE3+5
        jmp     ,u

; DKCHK: at a cold start, just before the disk system is started.  The
; second ROM there: on with it.  Otherwise a cartridge that begins "DK"
; starts at $C002, as Color BASIC has always allowed (Downland), unless it
; is a Disk BASIC ($C006 pointing at its parameters, $00EA), which needs
; Microsoft's BASIC under it.  Any other starts itself, by FIRQ; and if
; nothing does, say what is missing.
DKCHK   lbsr    PART2
        beq     b3_p29
        ldd     $C000
        cmpd    #$444B                  ; "DK"
        bne     b3_dk1
        ldd     $C006
        cmpd    #$00EA
        beq     b3_dk1
        ldu     #$C002
        bra     CARTX
b3_dk1  andcc   #$BF                    ; a cartridge may start now
        ldx     #0                      ; (half a second for it to)
b3_dk2  leax    -1,x
        bne     b3_dk2
        ldx     #b3_nomsg
        lbsr    STROUT
b3_dk3  bra     b3_dk3
b3_nomsg
        fcc     "SUPER COCO2 NANO BASIC"
        fcb     13,13
        fcc     "ITS SECOND ROM IS MISSING, FROM"
        fcb     13
        fcc     "ANOTHER BUILD, OR WRITTEN OVER."
        fcb     13,13
        fcc     "PUT COCOBAS.ROM AND DSUPER.ROM"
        fcb     13
        fcc     "IN /ROMS/COCO2 ON THE CARD, NO"
        fcb     13
        fcc     "OTHERS, AND DO A HARD RESET."
        fcb     13,0
