; ===========================================================================
; load.asm -- TANK ZONE's sounds and tables off the disk, into the extended memory
;
; (NANO BROS.'s loader.)
; dkload runs with Disk BASIC's ROM in and the direct page at 0, as BASIC
; left it: the ROM's own sector routine (DSKCON, through $C004) reads the
; directory, the FAT and the file's sectors one at a time, and the file's
; records go straight into the extended memory.  A record is an address (3
; bytes), a count (2), a format (1) and the count's bytes; a count of 0 ends
; the file.  Format 0 is the bytes as they are; 1 and 2 are a sound, packed
; two samples a byte: its first sample whole (a level), then 4-bit steps, high
; nibble first, each -8..7 levels; written out as level * 4, plus 2 for
; format 1 (channel A's, which keeps the RS-232 line idle).  Its own
; variables use full addresses, so it does not care where the direct page is.
; ===========================================================================
DCOPC   equ     $EA             ; DSKCON: operation, drive, track, sector,
DCDRV   equ     $EB             ;   buffer, status (BASIC's direct page)
DCTRK   equ     $EC
DSEC    equ     $ED
DCBPT   equ     $EE
DCSTA   equ     $F0
DEFDRV  equ     $095A           ; Disk BASIC's default drive

DKBUF   equ     $1200           ; a sector (page A is not on show yet)
DKFAT   equ     $1300
DKV     equ     $1380
dk_drv  equ     DKV
dk_trk  equ     DKV+1
dk_sec  equ     DKV+2
dk_end  equ     DKV+3           ; the end of the sector's bytes (2)
dk_g    equ     DKV+5           ; this granule
dk_left equ     DKV+6           ; its sectors still to read
dk_last equ     DKV+7           ; bytes in the file's last sector (2)
dk_cnt  equ     DKV+9           ; this record's bytes left (2)
dk_state equ    DKV+11          ; 0 a header, 1 its bytes, 2 done, 3 a sound's
dk_hi   equ     DKV+12          ;   first sample, 4 its steps; header bytes so far
dk_hdr  equ     DKV+13          ; 6
dk_name equ     DKV+19          ; the file's name (2)
dk_n    equ     DKV+21          ; bytes this time (2)
dk_acc  equ     DKV+23          ; the sound's level, as written (x4, + 2)
dk_k    equ     DKV+24

; dkload: the file named at X (11 characters, as in the directory) into
; the extended memory
dkload  stx     >dk_name
        lda     >DEFDRV
        sta     >dk_drv
        lda     #3              ; the directory: track 17, sectors 3-11
        sta     >dk_sec
dl0     lda     #17
        sta     >dk_trk
        jsr     dkread
        ldx     #DKBUF
dl1     lda     ,x
        cmpa    #$FF
        beq     dknf            ; the end of the directory
        ldy     >dk_name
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
        inc     >dk_sec
        lda     >dk_sec
        cmpa    #12
        blo     dl0
dknf    ldx     #s_nofile
        jmp     dkfail
dlfound lda     13,x            ; first granule
        sta     >dk_g
        ldd     14,x            ; bytes in the last sector
        bne     dlf1
        ldd     #256
dlf1    std     >dk_last
        lda     #17             ; the FAT: track 17 sector 2
        sta     >dk_trk
        lda     #2
        sta     >dk_sec
        jsr     dkread
        ldx     #DKBUF
        ldu     #DKFAT
dlf2    lda     ,x+
        sta     ,u+
        cmpx    #DKBUF+68
        bne     dlf2
        jsr     dkgran
        clr     >dk_state
        clr     >dk_hi
dr0     jsr     dknext          ; a sector at a time, to the end
        bcs     dr9
        jsr     dkproc
        lda     >dk_state
        cmpa    #2
        bne     dr0
dr9     clr     $FF40           ; the motor off
        rts

; dkproc: the sector in DKBUF, record by record
dkproc  ldx     #DKBUF
dp0     cmpx    >dk_end
        bhs     dp9
        lda     >dk_state
        bne     dp4
        lda     ,x+             ; a header byte
        ldb     >dk_hi
        ldu     #dk_hdr
        sta     b,u
        incb
        stb     >dk_hi
        cmpb    #6
        blo     dp0
        clr     >dk_hi
        ldd     >dk_hdr+3
        std     >dk_cnt
        bne     dp1
        lda     #2              ; a count of 0: the end
        sta     >dk_state
dp9     rts
dp1     lda     >dk_hdr
        sta     XM0
        ldd     >dk_hdr+1
        std     XM1             ; $FF51, then $FF52
        lda     #1
        ldb     >dk_hdr+5
        beq     dp2
        lda     #3
dp2     sta     >dk_state
        bra     dp0
dp4     cmpa    #2
        beq     dp9
        cmpa    #3
        beq     dps0
        ; the bytes this time: to the record's end or the sector's
        pshs    x
        ldd     >dk_end
        subd    ,s++
        cmpd    >dk_cnt
        bls     dp5a
        ldd     >dk_cnt
dp5a    std     >dk_n
        tfr     d,y
        lda     >dk_state
        cmpa    #4
        beq     dps1
        ldu     #XMD
dp5     lda     ,x+             ; as they are
        sta     ,u
        leay    -1,y
        bne     dp5
dp6     ldd     >dk_cnt
        subd    >dk_n
        std     >dk_cnt
        bne     dp0
        clr     >dk_state
        bra     dp0
dps0    lda     ,x+             ; a sound's first sample
        asla
        asla
        ldb     >dk_hdr+5
        cmpb    #1
        bne     dps0a
        ora     #2
dps0a   sta     >dk_acc
        sta     XMD
        lda     #4
        sta     >dk_state
        ldd     >dk_cnt
        subd    #1
        std     >dk_cnt
        bne     dp0
        clr     >dk_state
        bra     dp0
dps1    pshs    x               ; its steps: two a byte
        tfr     y,d
        stb     >dk_k           ; (at most a sector: 1-256)
        puls    x
        lda     >dk_acc
        ldy     #DHI
        ldu     #DLO
dps2    ldb     ,x+
        adda    b,y
        sta     >XMD
        adda    b,u
        sta     >XMD
        dec     >dk_k
        bne     dps2
        sta     >dk_acc
        bra     dp6

; dknext: the next sector of the file into DKBUF; carry set if there is none
dknext  tst     >dk_left
        bne     dn1
        lda     >dk_g           ; this granule is done: the next one
        ldx     #DKFAT
        lda     a,x
        cmpa    #$C0
        bhs     dn9             ; it was the last
        sta     >dk_g
        jsr     dkgran
dn1     jsr     dkread
        inc     >dk_sec
        dec     >dk_left
        ldx     #DKBUF+256
        stx     >dk_end
        tst     >dk_left        ; the file's very last sector is part used
        bne     dn2
        lda     >dk_g
        ldx     #DKFAT
        lda     a,x
        cmpa    #$C0
        blo     dn2
        ldd     #DKBUF
        addd    >dk_last
        std     >dk_end
dn2     andcc   #$FE
        rts
dn9     orcc    #1
        rts

; dkgran: granule dk_g's track and first sector, and how many sectors of it
dkgran  lda     >dk_g
        lsra
        cmpa    #17
        blo     dg1
        inca                    ; the directory track is skipped
dg1     sta     >dk_trk
        lda     >dk_g
        anda    #1
        ldb     #9
        mul
        incb
        stb     >dk_sec
        lda     >dk_g
        ldx     #DKFAT
        lda     a,x
        cmpa    #$C0
        blo     dg2
        suba    #$C0            ; the last granule: this many sectors used
        bra     dg3
dg2     lda     #9
dg3     sta     >dk_left
        rts

; dkread: track dk_trk, sector dk_sec into DKBUF (direct page 0 here)
dkread  lda     #2
        sta     <DCOPC
        lda     >dk_drv
        sta     <DCDRV
        lda     >dk_trk
        sta     <DCTRK
        lda     >dk_sec
        sta     <DSEC
        ldx     #DKBUF
        stx     <DCBPT
        jsr     [$C004]
        lda     <DCSTA
        bne     dkerr
        rts
dkerr   ldx     #s_dkerr
; dkfail: say so on the text screen and stop
dkfail  jsr     tscreen
dkf1    bra     dkf1

s_nofile fcc    "TANK ZONE: TZDATA.DAT IS NOT"
        fcb     13
        fcc     "ON THE DISK IN THE DEFAULT DRIVE."
        fcb     0
s_dkerr fcc     "TANK ZONE: A DISK ERROR WHILE"
        fcb     13
        fcc     "READING TZDATA.DAT."
        fcb     0

; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; tscreen: the text screen, black, with the message at X (13 a new line)
tscreen pshs    x
        ldx     #TEXT
        lda     #$80            ; a black block
ts1     sta     ,x+
        cmpx    #TEXT+512
        bne     ts1
        jsr     vsync
        clr     VDG             ; text, colour set 0
        sta     $FFC0           ; SAM V = 000
        sta     $FFC2
        sta     $FFC4
        lda     #TEXT/512
        jsr     setf
        puls    x
        ldu     #TEXT+32*6+2
ts2     lda     ,x+
        beq     ts9
        cmpa    #13
        beq     ts3
        anda    #$3F
        sta     ,u+
        bra     ts2
ts3     tfr     u,d
        addd    #32
        andb    #$E0
        addd    #2
        tfr     d,u
        bra     ts2
ts9     rts


