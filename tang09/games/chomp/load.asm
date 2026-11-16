; ===========================================================================
; load.asm -- CHOMPD.DAT into the extended memory, through DSKCON
;
; Run first, while Disk BASIC is still in the ROM: its own sector routine
; (DSKCON, through the vector at $C004) reads the directory, the FAT and the
; file's sectors one at a time.  That is many times quicker than LOADM, which
; takes a file a byte at a time through BASIC's file system.
;
; The file is records: format (0 bytes, 1 siren deltas, 2 effect deltas),
; an extended-memory address (3), a count (2: bytes, or samples), the
; payload.  A delta record is a sample whole, then two 4-bit steps (-8..7)
; a byte, high first; a sample s goes in as 130+4s (siren) or 4s (effect).
; The record that writes "CHOMP" at 0 comes last, so a load cut short does
; not look like a load done.
; ===========================================================================
DCOPC   equ     $EA             ; DSKCON: operation, drive, track, sector,
DCDRV   equ     $EB             ;   buffer, status
DCTRK   equ     $EC
DSEC    equ     $ED
DCBPT   equ     $EE
DCSTA   equ     $F0
DEFDRV  equ     $095A           ; DECB's default drive

DKBUF   equ     $0E00           ; a sector (the graphics pages BASIC set aside)
DKFAT   equ     $0F00           ; the FAT
DKV     equ     $0F80           ; this loader's variables
dk_drv  equ     DKV
dk_trk  equ     DKV+1
dk_sec  equ     DKV+2
dk_p    equ     DKV+3           ; next byte in DKBUF
dk_end  equ     DKV+5
dk_g    equ     DKV+7           ; this granule
dk_left equ     DKV+8           ; its sectors still to read
dk_last equ     DKV+9           ; bytes in the file's last sector (2)
dk_cnt  equ     DKV+11          ; this record's count (2)
dk_cur  equ     DKV+13
dk_byt  equ     DKV+14
dk_bias equ     DKV+15
dk_fmt  equ     DKV+16
dk_state equ    DKV+17          ; 0 a header, 1 raw bytes, 2 a delta's first, 3 deltas
dk_hi   equ     DKV+18          ; header bytes so far
dk_hdr  equ     DKV+19          ; 6
dk_acc  equ     DKV+25          ; the delta output, as it stands
dk_n    equ     DKV+26
dk_take equ     DKV+27          ; 2

; xmemok: carry clear if the extended memory is there (a pattern at $F0000
; reads back)
xmemok  lda     #$0F
        sta     XM0
        clr     XM1
        clr     XM2
        lda     #$A5
        sta     XMD
        lda     #$5A
        sta     XMD
        lda     #$0F
        sta     XM0
        clr     XM1
        clr     XM2
        lda     XMD
        cmpa    #$A5
        bne     xo1
        lda     XMD
        cmpa    #$5A
        bne     xo1
        andcc   #$FE
        rts
xo1     orcc    #1
        rts

; dkload: the whole file into the extended memory
dkload  lda     DEFDRV
        sta     dk_drv
        ; the directory: track 17, sectors 3-11, eight entries each
        lda     #3
        sta     dk_sec
dl0     lda     #17
        sta     dk_trk
        jsr     dkread
        ldx     #DKBUF
dl1     lda     ,x
        cmpa    #$FF
        beq     dknf            ; the end of the directory
        ldy     #dkname
        ldb     #11
        pshs    x
dl2     lda     ,x+
        cmpa    ,y+
        bne     dl3
        decb
        bne     dl2
        puls    x
        bra     dlfound
dl3     puls    x
        leax    32,x
        cmpx    #DKBUF+256
        blo     dl1
        inc     dk_sec
        lda     dk_sec
        cmpa    #12
        blo     dl0
dknf    ldx     #s_nofile
        jmp     dkfail
dlfound lda     13,x            ; first granule
        sta     dk_g
        ldd     14,x            ; bytes in the last sector
        bne     dlf1
        ldd     #256
dlf1    std     dk_last
        lda     #17             ; the FAT: track 17 sector 2
        sta     dk_trk
        lda     #2
        sta     dk_sec
        jsr     dkread
        ldx     #DKBUF
        ldu     #DKFAT
dlf2    lda     ,x+
        sta     ,u+
        cmpx    #DKBUF+68
        bne     dlf2
        jsr     dkgran          ; the first granule's place
        jsr     dktabs
        clr     dk_state
        clr     dk_hi
dr0     jsr     dknext          ; a sector at a time, to the end
        bcs     dr9
        jsr     dkproc
        bra     dr0
dr9     rts

; the two step tables: for a byte b, 4 x its high nibble's step and 4 x its
; low one's, each laid out so that (table middle + b as a signed offset)
; finds b's entry -- the 6809's B,R indexing is signed
dktabs  ldx     #TABHI
        ldy     #TABLO
        clrb
dt1     tfr     b,a
        asra
        asra
        anda    #$FC            ; 4 x the high nibble, signed
        sta     b,x
        tfr     b,a
        asla
        asla
        asla
        asla
        asra
        asra                    ; 4 x the low nibble, signed
        sta     b,y
        incb
        bne     dt1
        rts
TABHI   equ     $1080           ; 256 bytes round each middle
TABLO   equ     $1180

; dkproc: what is in DKBUF, from the start to dk_end
dkproc  ldx     #DKBUF
dp0     cmpx    dk_end
        lbhs    dp9
        lda     dk_state
        beq     dph
        cmpa    #1
        beq     dpr
        cmpa    #2
        beq     dpd0
        ; 3: delta bytes, two samples each
        jsr     dkn
        lda     dk_acc
        ldu     #TABHI
        ldy     #TABLO
dpd1    ldb     ,x+
        adda    b,u
        sta     XMD
        adda    b,y
        sta     XMD
        dec     dk_n
        bne     dpd1
        sta     dk_acc
        jsr     dkrem
        bra     dp0
dpr     jsr     dkn             ; raw bytes
        ldb     dk_n
dpr1    lda     ,x+
        sta     XMD
        decb
        bne     dpr1
        jsr     dkrem
        bra     dp0
dpd0    lda     ,x+             ; a delta record's first sample, whole
        asla
        asla
        adda    dk_bias
        sta     XMD
        sta     dk_acc
        lda     #3
        sta     dk_state
        ldd     dk_cnt
        subd    #1
        std     dk_cnt
        bne     dp0
        clr     dk_state
        bra     dp0
dph     lda     ,x+             ; a header byte
        ldb     dk_hi
        ldu     #dk_hdr
        sta     b,u
        incb
        stb     dk_hi
        cmpb    #6
        blo     dp0
        clr     dk_hi
        lda     dk_hdr+1        ; the record begins
        sta     XM0
        lda     dk_hdr+2
        sta     XM1
        lda     dk_hdr+3
        sta     XM2
        ldd     dk_hdr+4
        std     dk_cnt
        beq     dp0
        lda     dk_hdr
        bne     dph1
        lda     #1
        sta     dk_state
        bra     dp0
dph1    ldb     #130
        cmpa    #1
        beq     dph2
        clrb
dph2    stb     dk_bias
        lda     #2
        sta     dk_state
        bra     dp0
dp9     rts

; dkn: dk_n = the bytes to take now: what is left of the record, or of the
; sector, whichever is fewer (256 is kept as 0, which a DEC/BNE loop takes
; as 256)
dkn     pshs    x
        ldd     dk_end
        subd    ,s++
        cmpd    dk_cnt
        bls     dkn1
        ldd     dk_cnt
dkn1    std     dk_take
        stb     dk_n
        rts
; dkrem: the record has dk_take fewer bytes left; at 0 the next is a header
dkrem   ldd     dk_cnt
        subd    dk_take
        std     dk_cnt
        bne     dkr1
        clr     dk_state
dkr1    rts

; dknext: the next sector of the file into DKBUF; carry set if there is none
dknext  tst     dk_left
        bne     dn1
        lda     dk_g            ; this granule is done: the next one
        ldx     #DKFAT
        lda     a,x
        cmpa    #$C0
        bhs     dn9             ; it was the last
        sta     dk_g
        jsr     dkgran
dn1     jsr     dkread
        inc     dk_sec
        dec     dk_left
        ldx     #DKBUF
        stx     dk_p
        leax    256,x
        stx     dk_end
        ; the file's very last sector is only partly used
        tst     dk_left
        bne     dn2
        lda     dk_g
        ldx     #DKFAT
        lda     a,x
        cmpa    #$C0
        blo     dn2
        ldd     #DKBUF
        addd    dk_last
        std     dk_end
dn2     andcc   #$FE
        rts
dn9     orcc    #1
        rts

; dkgran: granule dk_g's track and first sector, and how many sectors of it
dkgran  lda     dk_g
        lsra
        cmpa    #17
        blo     dg1
        inca                    ; the directory track is skipped
dg1     sta     dk_trk
        lda     dk_g
        anda    #1
        ldb     #9
        mul
        incb
        stb     dk_sec
        lda     dk_g
        ldx     #DKFAT
        lda     a,x
        cmpa    #$C0
        blo     dg2
        suba    #$C0            ; the last granule: this many sectors used
        bra     dg3
dg2     lda     #9
dg3     sta     dk_left
        rts

; dkread: track dk_trk, sector dk_sec into DKBUF
dkread  lda     #2
        sta     <DCOPC
        lda     dk_drv
        sta     <DCDRV
        lda     dk_trk
        sta     <DCTRK
        lda     dk_sec
        sta     <DSEC
        ldx     #DKBUF
        stx     <DCBPT
        jsr     [$C004]
        lda     <DCSTA
        bne     dkerr
        rts
dkerr   ldx     #s_dkerr
; dkfail: say so on BASIC's screen and stop
dkfail  lda     ,x+
        beq     dkf1
        jsr     [$A002]
        bra     dkfail
dkf1    bra     dkf1

dkname  fcc     "CHOMPD  DAT"
s_nofile fcc    "CHOMP: CHOMPD.DAT IS NOT ON THE DISK"
        fcb     13,0
s_dkerr fcc     "CHOMP: A DISK ERROR READING CHOMPD.DAT"
        fcb     13,0
s_noxm  fcc     "CHOMP NEEDS A COCO2 NANO: THERE IS NO"
        fcb     13
        fcc     "EXTENDED MEMORY AT $FF50."
        fcb     13,0
