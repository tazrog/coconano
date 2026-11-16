; ===========================================================================
; disk.asm -- the data files off the disk into the extended memory, and the
; saved game on and off it.
;
; (HOPPER's and PLANET GUARD's loader.)  Disk BASIC's own sector routine
; (DSKCON, through $C004) reads the directory, the FAT and each file's
; sectors one at a time; a data file is records -- an address (3 bytes), a
; count (2), a format byte (0) and the count's bytes, straight into the
; extended memory -- and a count of 0 ends it.
;
; The saved game is HKSAVE.DAT, a granule made by build.py: SAVE writes the
; state (SV_START..SV_END) over its first sectors in place, RESTORE reads
; them back, checking the "HK" at its start.
; ===========================================================================
DCOPC   equ     $EA             ; DSKCON: operation, drive, track, sector,
DCDRV   equ     $EB             ;   buffer, status (BASIC's direct page)
DCTRK   equ     $EC
DSEC    equ     $ED
DCBPT   equ     $EE
DCSTA   equ     $F0
DEFDRV  equ     $095A           ; Disk BASIC's default drive

; dkfind: the directory entry of the file named at X (11 characters): X at
; it in dkbuf, carry clear; carry set if it is not there
dkfind  stx     dk_name
        lda     DEFDRV
        sta     dk_drv
        lda     #3              ; the directory: track 17, sectors 3-11
        sta     dk_sec
df0     lda     #17
        sta     dk_trk
        jsr     dkread
        bcs     kdf9
        ldx     #dkbuf
df1     lda     ,x
        cmpa    #$FF
        beq     kdf9
        ldy     dk_name
        ldb     #11
        pshs    x
kdf2     lda     ,x+
        cmpa    ,y+
        bne     kdf3
        decb
        bne     kdf2
        puls    x
        andcc   #$FE
        rts
kdf3     puls    x
        leax    32,x
        cmpx    #dkbuf+256
        blo     df1
        inc     dk_sec
        lda     dk_sec
        cmpa    #12
        blo     df0
kdf9     orcc    #1
        rts

; dkfat: the FAT (track 17 sector 2) into dkfat
dkfatr  lda     #17
        sta     dk_trk
        lda     #2
        sta     dk_sec
        jsr     dkread
        ldx     #dkbuf
        ldu     #dkfat
dft1    lda     ,x+
        sta     ,u+
        cmpx    #dkbuf+68
        bne     dft1
        rts

; dkload: the data file named at X into the extended memory (carry set and
; said if it could not be)
dkload  jsr     dkfind
        bcc     dl1
        ldd     #MS_NOFILE
        jsr     msg
        orcc    #1
        rts
dl1     lda     13,x            ; first granule
        sta     dk_g
        ldd     14,x            ; bytes in the last sector
        bne     dlf1
        ldd     #256
dlf1    std     dk_last
        jsr     dkfatr
        jsr     dkgran
        clr     dk_state
        clr     dk_hi
dr0     jsr     dknext          ; a sector at a time, to the end
        bcs     dr9
        jsr     dkproc
        lda     dk_state
        cmpa    #2
        bne     dr0
dr9     clr     $FF40           ; the motor off
        andcc   #$FE
        rts

; dkproc: the sector in dkbuf, record by record
dkproc  ldx     #dkbuf
dp0     cmpx    dk_end
        bhs     dp9
        lda     dk_state
        bne     dp4
        lda     ,x+             ; a header byte
        ldb     dk_hi
        ldu     #dk_hdr
        sta     b,u
        incb
        stb     dk_hi
        cmpb    #6
        blo     dp0
        clr     dk_hi
        ldd     dk_hdr+3
        std     dk_cnt
        bne     dp1
        lda     #2              ; a count of 0: the end
        sta     dk_state
dp9     rts
dp1     lda     dk_hdr          ; where it goes: bank $FF a plain RAM address
        cmpa    #$FF            ;   (the title picture), else the data's place:
        beq     dp1r            ;   the extended memory, or (a CoCo 2) the RAM
        tst     realxm          ;   under the ROMs
        beq     dp1b
        sta     XM0
        ldd     dk_hdr+1
        sta     XM1
        stb     XM2
        clr     dk_ram
        bra     dp1x
dp1b    ldd     dk_hdr+1
        tst     dk_hdr
        bne     dp1c
        addd    #TEXTRAM
        bra     dp1d
dp1c    addd    #LVRAM
dp1d    std     dk_wp
        bra     dp1e
dp1r    ldd     dk_hdr+1
        std     dk_wp
dp1e    lda     #1
        sta     dk_ram
dp1x    lda     #1
        sta     dk_state
        bra     dp0
dp4     cmpa    #2
        beq     dp9
        pshs    x               ; the bytes this time: to the record's end or the sector's
        ldd     dk_end
        subd    ,s++
        cmpd    dk_cnt
        bls     dp5a
        ldd     dk_cnt
dp5a    std     dk_n
        tfr     d,y
        tst     dk_ram
        bne     dp5r
        ldu     #XMD
dp5     lda     ,x+             ; as they are
        sta     ,u
        leay    -1,y
        bne     dp5
        bra     dp6
dp5r    ldu     dk_wp           ; into the RAM under the ROMs: all RAM for
        pshs    cc              ;   the copy, interrupts held off
        orcc    #$50
        sta     $FFDF
dp5b    lda     ,x+
        sta     ,u+
        leay    -1,y
        bne     dp5b
        sta     $FFDE
        puls    cc
        stu     dk_wp
dp6     ldd     dk_cnt
        subd    dk_n
        std     dk_cnt
        bne     dp0
        clr     dk_state
        bra     dp0

; dknext: the next sector of the file into dkbuf; carry set if there is none
dknext  tst     dk_left
        bne     dn1
        lda     dk_g            ; this granule is done: the next one
        ldx     #dkfat
        lda     a,x
        cmpa    #$C0
        bhs     dn9
        sta     dk_g
        jsr     dkgran
dn1     jsr     dkread
        inc     dk_sec
        dec     dk_left
        ldx     #dkbuf+256
        stx     dk_end
        tst     dk_left         ; the file's very last sector is part used
        bne     dn2
        lda     dk_g
        ldx     #dkfat
        lda     a,x
        cmpa    #$C0
        blo     dn2
        ldd     #dkbuf
        addd    dk_last
        std     dk_end
dn2     andcc   #$FE
        rts
dn9     orcc    #1
        rts

; dkgran: granule dk_g's track and first sector, and its sectors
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
        ldx     #dkfat
        lda     a,x
        cmpa    #$C0
        blo     dg2
        suba    #$C0
        bra     dg3
dg2     lda     #9
dg3     sta     dk_left
        rts

; dkread: track dk_trk, sector dk_sec into dkbuf (carry set on an error)
dkread  lda     #2
dkrw    bsr     dkop
        bne     dke
        andcc   #$FE
        rts
dke     orcc    #1
        rts
; dkop: DSKCON's operation A on that sector; its status in A (0: done)
dkop    sta     <DCOPC
        lda     dk_drv
        sta     <DCDRV
        lda     dk_trk
        sta     <DCTRK
        lda     dk_sec
        sta     <DSEC
        ldx     #dkbuf
        stx     <DCBPT
        jsr     [$C004]
        lda     <DCSTA
        rts

; ---------------------------------------------------------------------------
; savefind: HKSAVE.DAT's first sector into dk_trk/dk_sec (carry set if the
; disk has none)
savefind ldx    #s_savef
        jsr     dkfind
        bcs     sf9s
        lda     13,x
        sta     dk_g
        jsr     dkfatr
        jsr     dkgran
        andcc   #$FE
sf9s    rts
s_savef fcc     "HKSAVE  DAT"
SAVESEC equ     (SAVELEN+255)/256

; v_save: SAVE
v_save  tst     fight
        beq     vsv1
        ldd     #MS_BUSY
        jmp     msg
vsv1    jsr     savefind
        bcs     vsv8
        ldd     #$484B          ; "HK"
        std     sv_magic
        ldu     #SV_START
        lda     #SAVESEC
        sta     cnt2
vsv2    ldx     #dkbuf          ; a sector's worth into the buffer
vsv3    lda     ,u+
        sta     ,x+
        cmpx    #dkbuf+256
        blo     vsv3
        pshs    u
        lda     #3              ; DSKCON: write
        jsr     dkop
        puls    u
        tsta
        bne     vsv7
        inc     dk_sec
        dec     cnt2
        bne     vsv2
        clr     $FF40
        ldd     #ST_SAVED
        jmp     msg
vsv7    clr     $FF40
        ldd     #ST_SAVE_FAIL
        jmp     msg
vsv8    clr     $FF40
        ldd     #ST_NO_SAVE
        jmp     msg

; restore: the saved game read back (carry set, and said, if there is none)
restore jsr     savefind
        bcs     rst8
        jsr     dkread          ; its first sector: a saved game?
        bcs     rst8
        ldd     dkbuf
        cmpd    #$484B
        bne     rst8
        ldu     #SV_START
        lda     #SAVESEC
        sta     cnt2
rst1    ldx     #dkbuf
rst2    lda     ,x+
        sta     ,u+
        cmpu    #SV_END
        bhs     rst3
        cmpx    #dkbuf+256
        blo     rst2
        inc     dk_sec
        pshs    u
        jsr     dkread
        puls    u
        bcs     rst8
        bra     rst1
rst3    clr     $FF40
        clr     fight
        jsr     vmode
        ldd     #ST_RESTORED
        jsr     msg
        andcc   #$FE
        rts
rst8    clr     $FF40
        ldd     #ST_NO_SAVE
        jsr     msg
        orcc    #1
        rts

; v_restore: RESTORE, then on from where the game was saved
v_restore jsr   restore
        bcs     vrs9r
        lda     curlev
        ldb     curroom
        jmp     golevel
vrs9r   rts
