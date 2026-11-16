; ===========================================================================
; load.asm -- the data file off the disk, and the hall of fame on and off it
;
; (TANK ZONE's and NANO BROS.'s loader.)  dkload runs with Disk BASIC's ROM
; in and the direct page at 0, as BASIC left it: the ROM's own sector routine
; (DSKCON, through $C004) reads the directory, the FAT and the file's sectors
; one at a time, and the file's records go straight into the extended memory.
; A record is an address (3 bytes), a count (2), a format (1) and the count's
; bytes; a count of 0 ends the file.  Format 0 is the bytes as they are;
; format 3 a sound, half rate, packed: its first level whole, then 4-bit
; steps (STEPS in sounds.py, x 4 in DHI/DLO), high nibble first.  Each level
; goes in twice as fast as it came: after the mean of it and the one before
; (level x 4 + 2: bit 1 keeps the RS-232 line idle for the Nano's printer).
;
; The hall of fame is a file of its own, PGSCORES.DAT, a sector long: found
; at start-up (hsload), and written back in place, through DSKCON again, when
; a game puts a new name in it (hswrite).  Its own variables use full
; addresses, so none of this cares where the direct page is.
; ===========================================================================
DCOPC   equ     $EA             ; DSKCON: operation, drive, track, sector,
DCDRV   equ     $EB             ;   buffer, status (BASIC's direct page)
DCTRK   equ     $EC
DSEC    equ     $ED
DCBPT   equ     $EE
DCSTA   equ     $F0
DEFDRV  equ     $095A           ; Disk BASIC's default drive

DKBUF   equ     $1200           ; a sector (page A is not on show)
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
dk_hi   equ     DKV+12          ;   first level, 4 its steps; header bytes so far
dk_hdr  equ     DKV+13          ; 6
dk_name equ     DKV+19          ; the file's name (2)
dk_n    equ     DKV+21          ; bytes this time (2)
dk_acc  equ     DKV+23          ; the sound's level, as written (x4, + 2)
dk_k    equ     DKV+24
dk_prv  equ     DKV+25
dk_new  equ     DKV+26

; dkfind: the directory entry of the file named at X (11 characters, as in
; the directory): X at it in DKBUF, carry clear; carry set if it is not there
dkfind  stx     >dk_name
        lda     >DEFDRV
        sta     >dk_drv
        lda     #3              ; the directory: track 17, sectors 3-11
        sta     >dk_sec
df0     lda     #17
        sta     >dk_trk
        jsr     dkread
        ldx     #DKBUF
df1     lda     ,x
        cmpa    #$FF
        beq     df9             ; the end of the directory
        ldy     >dk_name
        ldb     #11
        pshs    x
df2     lda     ,x+
        cmpa    ,y+
        bne     df3
        decb
        bne     df2
        puls    x
        andcc   #$FE
        rts
df3     puls    x
        leax    32,x
        cmpx    #DKBUF+256
        blo     df1
        inc     >dk_sec
        lda     >dk_sec
        cmpa    #12
        blo     df0
df9     orcc    #1
        rts

; dkfat: the FAT (track 17 sector 2) into DKFAT
dkfat   lda     #17
        sta     >dk_trk
        lda     #2
        sta     >dk_sec
        jsr     dkread
        ldx     #DKBUF
        ldu     #DKFAT
dft1    lda     ,x+
        sta     ,u+
        cmpx    #DKBUF+68
        bne     dft1
        rts

; dkload: the file named at X into the extended memory
dkload  jsr     dkfind
        bcc     dl1
        ldx     #s_nofile
        jmp     dkfail
dl1     lda     13,x            ; first granule
        sta     >dk_g
        ldd     14,x            ; bytes in the last sector
        bne     dlf1
        ldd     #256
dlf1    std     >dk_last
        jsr     dkfat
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
dps0    lda     ,x+             ; a sound's first level: twice
        asla
        asla
        ora     #2
        sta     >dk_acc
        sta     XMD
        sta     XMD
        lda     #4
        sta     >dk_state
        ldd     >dk_cnt
        subd    #1
        std     >dk_cnt
        bne     dp0
        clr     >dk_state
        bra     dp0
dps1    tfr     y,d             ; its steps: two a byte, each level twice as
        stb     >dk_k           ;   fast (at most a sector: 1-256)
        lda     >dk_acc
        ldy     #DHI
        ldu     #DLO
dps2    ldb     ,x+
        sta     >dk_prv
        adda    b,y             ; the first of the two
        sta     >dk_new
        adda    >dk_prv         ; the mean of it and the one before
        rora
        ora     #2
        sta     >XMD
        lda     >dk_new
        sta     >XMD
        sta     >dk_prv
        adda    b,u             ; the second
        sta     >dk_new
        adda    >dk_prv
        rora
        ora     #2
        sta     >XMD
        lda     >dk_new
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
        bsr     dkop
        bne     dkerr
        rts
; dkop: DSKCON's operation A on that sector; its status in A (0: done)
dkop    sta     <DCOPC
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
        rts
dkerr   ldx     #s_dkerr
; dkfail: say so on the text screen and stop
dkfail  jsr     tscreen
dkf1    bra     dkf1

; ---------------------------------------------------------------------------
; The hall of fame's sector: "PGHF", then the ten best (3 bytes of score in
; BCD and 3 letters each), then a byte that makes the whole sector sum to 0.
HS_N    equ     10
HS_SZ   equ     6

; hsload: the hall of fame off the disk, if it is there and whole; where its
; sector is, for writing it back (hs_trk 0: nowhere, it is not on the disk)
hsload  clr     >hs_trk
        ldx     #s_hsf
        jsr     dkfind
        bcs     hl9
        lda     13,x            ; its granule: the sector it starts on
        sta     >dk_g
        jsr     dkfat
        jsr     dkgran
        lda     >dk_trk
        sta     >hs_trk
        lda     >dk_sec
        sta     >hs_sec
        lda     >dk_drv
        sta     >hs_drv
        jsr     dkread
        ldx     #DKBUF          ; whole?
        clra
hl1     adda    ,x+
        cmpx    #DKBUF+256
        bne     hl1
        tsta
        bne     hl9
        ldd     DKBUF
        cmpd    #$5047          ; "PG"
        bne     hl9
        ldd     DKBUF+2
        cmpd    #$4846          ; "HF"
        bne     hl9
        ldx     #DKBUF+4        ; it is: the table from it
        ldu     #HSTAB
hl2     lda     ,x+
        sta     ,u+
        cmpu    #HSTAB+HS_N*HS_SZ
        bne     hl2
hl9     clr     $FF40
        rts

; hswrite: the hall of fame back onto its sector (ROM in, direct page 0)
hswrite lda     >hs_trk
        beq     hw9
        ldx     #DKBUF
hw0     clr     ,x+
        cmpx    #DKBUF+256
        bne     hw0
        ldd     #$5047
        std     DKBUF
        ldd     #$4846
        std     DKBUF+2
        ldx     #HSTAB
        ldu     #DKBUF+4
hw1     lda     ,x+
        sta     ,u+
        cmpx    #HSTAB+HS_N*HS_SZ
        bne     hw1
        ldx     #DKBUF          ; the sum to 0, in the last byte
        clra
hw2     adda    ,x+
        cmpx    #DKBUF+255
        bne     hw2
        nega
        sta     ,x
        lda     >hs_trk
        sta     >dk_trk
        lda     >hs_sec
        sta     >dk_sec
        lda     >hs_drv
        sta     >dk_drv
        lda     #3              ; DSKCON: write (a failure, say a write-protected
        jsr     dkop            ;   disk, only means the table is not kept)
        sta     >hs_err
hw9     clr     $FF40
        rts

s_nofile fcc    "PLANET GUARD: PGDATA.DAT IS NOT"
        fcb     13
        fcc     "ON THE DISK IN THE DEFAULT DRIVE."
        fcb     0
s_dkerr fcc     "PLANET GUARD: A DISK ERROR."
        fcb     0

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
