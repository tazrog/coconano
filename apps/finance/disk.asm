; ===========================================================================
; disk.asm -- RS-DOS files read and written straight through the WD1793
; (polled, as NANO DOS does it), so the program works the same under Disk
; Extended Color BASIC or NANO DOS and needs neither once it runs.
;
; The ledger's files, on any of drives 0-3:
;   FINCAT.DAT    the categories and settings
;   FINPAY.DAT    the payees
;   FINyyyy.DAT   one year's transactions (FIN2026.DAT ...), in date order
;   FINBAK.DAT    only on a BACKUP: the disk holds a copy of the whole
;                 ledger (backup.asm), so nothing on it is ever taken for
;                 the ledger itself when the drives are looked through
; Each begins with a 16-byte header.  Only what changed is written again;
; a year that no longer fits on its disk moves to another drive.
;
; Writing a file: the data goes into granules that are free on the disk
; (the old copy's granules are freed only afterwards, if there is room),
; then the FAT, then the directory entry -- so a failure part way leaves
; the old copy as it was.
; ===========================================================================

; secio: sector dk_sec of track dk_trk of drive dk_drv (4-7: a FujiNet's
; DriveWire drives #0-#3, for a backup), to or from X:
; A 2 read, 3 write.  Carry set on a failure (dk_st the controller's status).
secio   pshs    d,x,y
        sta     dk_op
        ldb     dk_drv          ; drives 4-7: FujiNet's #0-#3 (dwio.asm)
        cmpb    #4
        lbhs    dwsec
        lda     #3
        sta     dk_try
sio0    pshs    cc
        orcc    #$50            ; (nothing between the bytes)
        ldb     dk_drv
        ldx     #drvbit
        lda     b,x
        ora     #$28            ; motor on, double density, no halt
 ifdef COCO3
        ldb     dk_op           ; (writing past track 21: precompensated,
        cmpb    #3              ;   as Disk BASIC does)
        bne     sio0p
        ldb     dk_trk
        cmpb    #22
        blo     sio0p
        ora     #$10
sio0p
 endc
        sta     DSKREG
 ifdef COCO3
        jsr     fdreal          ; a real drive: up to speed, its own track
 endc
        lda     dk_trk          ; seek (a Nano's drive is there at once)
        sta     FDCDAT
        lda     #$10
        sta     FDCCMD
        jsr     fddly
        jsr     fdwait
        bcs     sioto
 ifdef COCO3
        jsr     fdmoved
 endc
        lda     dk_sec
        sta     FDCSEC
        ldx     3,s             ; the buffer (past CC)
        clrb
        lda     dk_op
        cmpa    #3
        beq     siow
        lda     #$80            ; read
 ifdef COCO3
        ora     dk_e
 endc
        sta     FDCCMD
        jsr     fddly
        ldy     #0
sir2    lda     FDCCMD
        bita    #2
        bne     sir3
        bita    #1
        beq     sioend
        leay    -1,y
        bne     sir2
        bra     sioto
sir3    lda     FDCDAT
        sta     ,x+
        decb
        bne     sir2
        bra     sioend
siow    lda     #$A0            ; write
 ifdef COCO3
        ora     dk_e
 endc
        sta     FDCCMD
        jsr     fddly
siw1    ldy     #0
siw2    lda     FDCCMD
        bita    #2
        bne     siw3
        bita    #1
        beq     sioend
        leay    -1,y
        bne     siw2
        bra     sioto
siw3    lda     ,x+
        sta     FDCDAT
        decb
        bne     siw1
sioend  jsr     fdwait
        bcs     sioto
        anda    #$DC            ; not ready, protected, not found, CRC, lost
        sta     dk_st
        puls    cc
        tsta
        beq     sio9
        bmi     sio8            ; not ready: no use trying again
        dec     dk_try
        bne     sio0
sio8
 ifdef COCO3
        ldb     dk_drv          ; (where the head is: found again next time)
        ldx     #dk_tt
        lda     #$FF
        sta     b,x
 endc
        orcc    #1
        puls    d,x,y,pc
sio9    andcc   #$FE
        puls    d,x,y,pc
sioto   lda     #$D0            ; no answer: stop it
        sta     FDCCMD
        lda     #$80
        sta     dk_st
        puls    cc
        bra     sio8
drvbit  fcb     1,2,4,$40

; fdwait: until the controller is not busy; A its status, carry set if it
; never stops
fdwait  pshs    y
        ldy     #0
fw1_d     lda     FDCCMD
        bita    #1
        beq     fw2_d
        leay    -1,y
        bne     fw1_d
        orcc    #1
        puls    y,pc
fw2_d     andcc   #$FE
        puls    y,pc
fddly   pshs    a               ; the controller takes a moment to show BUSY
        lda     #12
fdd1    deca
        bne     fdd1
        puls    a,pc

motoff  clr     DSKREG
 ifdef COCO3
        pshs    d
        tst     dk_spun         ; (when it stopped: still turning for a
        beq     mo1             ;   while, so no wait if it starts again
        ldd     frames          ;   soon)
        std     dk_offat
        clr     dk_spun
        lda     #1
        sta     dk_wason
mo1     puls    d
 endc
        rts

 ifdef COCO3
; The CoCo 3 edition is for real drives too, which the Nano's are not:
; fdreal: before a seek, the motor up to speed (half a second, once it has
; been off for two) and the controller's track register set to where this drive's
; head is (one controller, up to four drives); a drive not known yet goes
; to track 0 first.  fdmoved: after it, dk_e the head's settling time ($04,
; the E flag) for the read or write if the head moved, and the place kept.
fdreal  pshs    d,x
        tst     dk_spun
        bne     fdr2
        tst     dk_wason        ; stopped less than two seconds ago: still
        beq     fdr0            ;   up to speed
        ldd     frames
        subd    dk_offat
        cmpd    #120
        blo     fdr1b
fdr0    ldd     frames
        addd    #30
        std     dk_spt
fdr1    jsr     tick
        ldd     frames
        subd    dk_spt
        bmi     fdr1
fdr1b   inc     dk_spun
fdr2    ldb     dk_drv
        ldx     #dk_tt
        lda     b,x
        cmpa    #$FF
        bne     fdr3
        lda     #$00            ; restore: to track 0
        sta     FDCCMD
        jsr     fddly
        jsr     fdwait2
        lda     #$FF            ; (and it moved)
        sta     dk_lt
        clra
        ldb     dk_drv
        sta     b,x
fdr3    sta     FDCTRK
        puls    d,x,pc
fdmoved pshs    d,x
        clr     dk_e
        ldb     dk_drv
        ldx     #dk_tt
        lda     b,x
        cmpa    dk_trk
        bne     fdm1
        cmpb    dk_ld
        bne     fdm1
        lda     dk_lt
        cmpa    dk_trk
        beq     fdm2
fdm1    lda     #$04
        sta     dk_e
fdm2    lda     dk_trk
        sta     b,x
        sta     dk_lt
        stb     dk_ld
        puls    d,x,pc
; fdwait2: fdwait for longer (a restore from track 39 takes a quarter of a
; second at 6 ms a step)
fdwait2 pshs    b
        ldb     #4
fw2a    jsr     fdwait
        bcc     fw2b
        decb
        bne     fw2a
fw2b    puls    b,pc
 endc

; rdsec / wrsec: sector dk_trk/dk_sec to or from X
rdsec   pshs    a
        lda     #2
        jsr     secio
        puls    a,pc
wrsec   pshs    a
        lda     #3
        jsr     secio
        puls    a,pc

; rdfat / wrfat: the FAT (track 17 sector 2) and FATBUF
rdfat   pshs    x
        lda     #17
        sta     dk_trk
        lda     #2
        sta     dk_sec
        ldx     #FATBUF
        jsr     rdsec
        puls    x,pc
wrfat   pshs    x
        lda     #17
        sta     dk_trk
        lda     #2
        sta     dk_sec
        ldx     #FATBUF
        jsr     wrsec
        puls    x,pc

; dfind: the file named at X (11 characters) on drive dk_drv.  Carry clear:
; DIRBUF holds its sector (dk_dsec), U its entry.  Carry set: not there
; (dk_err 1 if the disk could not be read), and dk_fsec/dk_foff a free
; entry (dk_fsec 0 if none).
dfind   pshs    d,x,y
        stx     dk_name
        clr     dk_fsec
        clr     dk_err
        lda     #3
        sta     dk_dsec
dfn1    lda     #17
        sta     dk_trk
        lda     dk_dsec
        sta     dk_sec
        ldx     #DIRBUF
        jsr     rdsec
        bcs     dfnerr
        ldu     #DIRBUF
dfn2    lda     ,u
        beq     dfnfree
        cmpa    #$FF
        beq     dfnend
        ldx     dk_name         ; this one?
        pshs    u
        ldb     #11
dfn3    lda     ,x+
        cmpa    ,u+
        bne     dfn4
        decb
        bne     dfn3
        puls    u
        andcc   #$FE
        puls    d,x,y,pc
dfn4    puls    u
        bra     dfn5
dfnfree jsr     dfnote
dfn5    leau    32,u
        cmpu    #DIRBUF+256
        blo     dfn2
        inc     dk_dsec
        lda     dk_dsec
        cmpa    #12
        blo     dfn1
        bra     dfn9
dfnend  jsr     dfnote          ; the end: this entry is free
dfn9    orcc    #1
        puls    d,x,y,pc
dfnerr  lda     #1
        sta     dk_err
        bra     dfn9
dfnote  tst     dk_fsec         ; the first free entry
        bne     dnt9
        lda     dk_dsec
        sta     dk_fsec
        tfr     u,d
        subd    #DIRBUF
        stb     dk_foff
dnt9    rts

; gtrk: granule A's track in dk_trk and first sector in dk_sec
gtrk    pshs    a
        lsra
        cmpa    #17
        blo     gt1
        inca                    ; (the directory's track is passed over)
gt1     sta     dk_trk
        lda     ,s
        anda    #1
        ldb     #9
        mul
        incb
        stb     dk_sec
        puls    a,pc

; freechain: granule A and those after it marked free in FATBUF
freechain pshs  d,x
        ldx     #FATBUF
        ldb     #68             ; (a broken chain cannot go on for ever)
        stb     fc_n
fch1    cmpa    #68
        bhs     fch9
        ldb     a,x             ; the next
        pshs    b
        ldb     #$FF
        stb     a,x
        puls    a
        cmpa    #$C0
        bhs     fch9
        dec     fc_n
        bne     fch1
fch9    puls    d,x,pc

; nfree: B the free granules in FATBUF
nfree   pshs    a,x
        ldx     #FATBUF
        clrb
nf1     lda     ,x+
        cmpa    #$FF
        bne     nf2
        incb
nf2     cmpx    #FATBUF+68
        blo     nf1
        puls    a,x,pc

; ---------------------------------------------------------------------------
; fread: the file named at X from drive dk_drv: its first HDRLEN bytes to
; FHDR, the rest into the extended memory at fdst (3 bytes).  fsize its
; length (3 bytes).  Carry set if it is not there or cannot be read.
fread   pshs    d,x,y,u
        jsr     dfind
        bcs     frd9
        lda     13,u            ; first granule, bytes in the last sector
        sta     dk_g
        ldd     14,u
        std     dk_last
        jsr     rdfat
        bcs     frd9
        ldx     #fdst
        jsr     xput3
        clr     fsize
        ldd     #0
        std     fsize+1
        std     fsum
        ldd     #FHDR
        std     dk_hp           ; where the header goes
        lda     #69
        sta     dk_guard
frd1    dec     dk_guard
        beq     frd9
        lda     dk_g
        cmpa    #68
        bhs     frd9
        jsr     gtrk
        ldx     #FATBUF
        lda     a,x
        sta     dk_next
        ldb     #9              ; sectors in this granule
        cmpa    #$C0
        blo     frd2
        tfr     a,b
        andb    #$3F
frd2    stb     dk_left
        beq     frd8
frd3    ldx     #SECBUF
        jsr     rdsec
        bcs     frd9
        lda     dk_left         ; bytes in this sector
        cmpa    #1
        bne     frd4a
        lda     dk_next
        cmpa    #$C0
        blo     frd4a
        ldd     dk_last         ; the file's last sector
        bra     frd4
frd4a   ldd     #256
frd4    std     dk_n
        addd    fsize+1
        std     fsize+1
        bcc     frd4b
        inc     fsize
frd4b   ldu     #SECBUF         ; the header's bytes first
        ldy     dk_n
        beq     frd7
        ldx     dk_hp
frd5    cmpx    #FHDR+HDRLEN
        bhs     frd6
        lda     ,u+
        sta     ,x+
        leay    -1,y
        bne     frd5
        stx     dk_hp
        bra     frd7
frd6    stx     dk_hp
        ldx     fsum            ; then the data, summed as it goes
 ifdef COCO3
        pshs    x,u             ; (out in one go, then summed)
        tfr     u,x
        jsr     xwrn
        puls    x,u
frd6b   ldb     ,u+
        abx
        leay    -1,y
        bne     frd6b
 else
frd6b   ldb     ,u+
        XWRB       
        abx
        leay    -1,y
        bne     frd6b
 endc
        stx     fsum
frd7    inc     dk_sec
        dec     dk_left
        bne     frd3
frd8    lda     dk_next
        cmpa    #$C0
        bhs     frdok
        sta     dk_g
        bra     frd1
frdok   jsr     motoff
        andcc   #$FE
        puls    d,x,y,u,pc
frd9    jsr     motoff
        orcc    #1
        puls    d,x,y,u,pc

; ---------------------------------------------------------------------------
; fwrite: the file named at X to drive dk_drv: FHDR, then fdlen (3) bytes
; of the extended memory from fsrc (3).  Carry set on a failure, dk_err:
;   1 the disk cannot be read or written, 2 it is full, 3 its directory
;   is full, 4 it is write protected
fwrite  pshs    d,x,y,u
        stx     dk_wname
        clr     dk_err
        ldd     fdlen+1         ; the total: header + data
        addd    #HDRLEN
        std     dk_tot+1
        lda     fdlen
        adca    #0
        sta     dk_tot
        ldd     dk_tot          ; sectors = (total + 255) / 256
        tst     dk_tot+2
        beq     fw0
        addd    #1
fw0     std     dk_nsec
        bne     fw0b
        ldd     #1
        std     dk_nsec
fw0b    clr     dk_ngr          ; granules
        ldd     dk_nsec
fw0c    inc     dk_ngr
        subd    #9
        bhi     fw0c
        addd    #9
        stb     dk_lastn        ; sectors in the last granule
        jsr     rdfat
        bcs     fwio
        ldx     dk_wname
        jsr     dfind
        bcc     fwx1
        tst     dk_err
        bne     fwio
        lda     dk_fsec         ; a new file: a free entry
        beq     fwdir
        sta     dk_dsec
        ldb     dk_foff
        stb     dk_doff
        lda     #$FF
        sta     dk_old
        bra     fwx2
fwx1      tfr     u,d             ; there already: its old chain
        subd    #DIRBUF
        stb     dk_doff
        lda     13,u
        sta     dk_old
fwx2      jsr     nfree           ; room without the old copy's granules?
        cmpb    dk_ngr
        bhs     fw3
        lda     dk_old          ; no: free them first
        cmpa    #$FF
        beq     fwfull
        jsr     freechain
        lda     #$FF
        sta     dk_old
        jsr     nfree
        cmpb    dk_ngr
        blo     fwfull
fw3     ldx     #FATBUF         ; choose the granules: the free ones nearest
        ldu     #glist          ;   the directory track, out and in in turn
        clr     dk_i
        ldy     #gorder
fw3a    lda     dk_i
        cmpa    dk_ngr
        bhs     fw4
        lda     ,y+
        ldb     a,x
        cmpb    #$FF
        bne     fw3a
        sta     ,u+
        ldb     #$FE            ; (taken)
        stb     a,x
        inc     dk_i
        bra     fw3a
fw4     ldx     #fsrc           ; the data, granule by granule
        jsr     xput3
        ldd     #FHDR
        std     dk_hp
        ldd     dk_tot+1
        std     dk_rem+1
        lda     dk_tot
        sta     dk_rem
        clr     dk_i
fw5     ldb     dk_i
        ldx     #glist
        lda     b,x
        jsr     gtrk
        ldb     #9
        incb
        lda     dk_i
        inca
        cmpa    dk_ngr
        bne     fw5a
        ldb     dk_lastn
        incb
fw5a    decb
        stb     dk_left
fw6     jsr     fillsec
        ldx     #SECBUF
        jsr     wrsec
        bcs     fwwr
        inc     dk_sec
        dec     dk_left
        bne     fw6
        inc     dk_i
        lda     dk_i
        cmpa    dk_ngr
        blo     fw5
        ldx     #FATBUF         ; the chain in the FAT
        ldu     #glist
        clr     dk_i
fw7     ldb     dk_i
        lda     b,u             ; this granule
        incb
        cmpb    dk_ngr
        beq     fw7a
        ldb     b,u             ; points at the next
        bra     fw7b
fw7a    ldb     dk_lastn
        orb     #$C0
fw7b    stb     a,x
        inc     dk_i
        lda     dk_i
        cmpa    dk_ngr
        blo     fw7
        lda     dk_old          ; the old copy's granules free now
        cmpa    #$FF
        beq     fw8
        jsr     freechain
fw8     jsr     wrfat
        bcs     fwwr
        lda     #17             ; and the directory entry
        sta     dk_trk
        lda     dk_dsec
        sta     dk_sec
        ldx     #DIRBUF
        jsr     rdsec
        bcs     fwio
        ldb     dk_doff         ; (0-224: not a signed offset)
        clra
        ldu     #DIRBUF
        leau    d,u
        ldx     dk_wname
        ldb     #11
fw9     lda     ,x+
        sta     ,u+
        decb
        bne     fw9
        lda     #1              ; a data file
        sta     ,u+
        clr     ,u+             ; (binary)
        lda     glist
        sta     ,u+
        ldd     dk_nsec         ; bytes in the last sector
        subd    #1
        tfr     b,a
        clrb
        pshs    d
        ldd     dk_tot+1
        subd    ,s++
        std     ,u++
        ldb     #16
fw10    clr     ,u+
        decb
        bne     fw10
        lda     #17
        sta     dk_trk
        lda     dk_dsec
        sta     dk_sec
        ldx     #DIRBUF
        jsr     wrsec
        bcs     fwwr
        jsr     motoff
        andcc   #$FE
        puls    d,x,y,u,pc
fwwr    lda     dk_st           ; protected?
        bita    #$40
        beq     fwio
        lda     #4
        bra     fwe
fwio    lda     #1
        bra     fwe
fwfull  lda     #2
        bra     fwe
fwdir   lda     #3
fwe     sta     dk_err
        jsr     motoff
        orcc    #1
        puls    d,x,y,u,pc

; the order granules are taken in: from the directory outwards
gorder  fcb     32,33,34,35,31,30,36,37,29,28,38,39,27,26,40,41
        fcb     25,24,42,43,23,22,44,45,21,20,46,47,19,18,48,49
        fcb     17,16,50,51,15,14,52,53,13,12,54,55,11,10,56,57
        fcb     9,8,58,59,7,6,60,61,5,4,62,63,3,2,64,65,1,0,66,67

; fillsec: SECBUF from FHDR, then the port, then zeros (dk_rem counting down)
fillsec pshs    d,x,y,u
        ldx     #SECBUF
        ldu     dk_hp
        ldy     #256
fs1_d     lda     dk_rem          ; anything left?
        bne     fs2_d
        ldd     dk_rem+1
        beq     fs5
fs2_d     ldd     dk_rem+1
        subd    #1
        std     dk_rem+1
        bcc     fs2a_d
        dec     dk_rem
fs2a_d    cmpu    #FHDR+HDRLEN
        bhs     fs3_d
        lda     ,u+
        bra     fs4_d
fs3_d     XRDA       
fs4_d     sta     ,x+
        leay    -1,y
        bne     fs1_d
        stu     dk_hp
        puls    d,x,y,u,pc
fs5     clr     ,x+
        leay    -1,y
        bne     fs5
        stu     dk_hp
        puls    d,x,y,u,pc

; fkill: the file named at X taken off drive dk_drv (carry set if it could
; not be; not there is no failure)
fkill   pshs    d,x,u
        jsr     rdfat
        bcs     fk8
        jsr     dfind
        bcs     fk7
        lda     13,u
        clr     ,u
        jsr     freechain
        jsr     wrfat
        bcs     fk8
        lda     #17
        sta     dk_trk
        lda     dk_dsec
        sta     dk_sec
        ldx     #DIRBUF
        jsr     wrsec
        bcs     fk8
fk7     jsr     motoff
        andcc   #$FE
        puls    d,x,u,pc
fk8     jsr     motoff
        orcc    #1
        puls    d,x,u,pc

; ---------------------------------------------------------------------------
; the ledger's files

; yname: FNAME = "FINyyyy DAT" for year A (0-127)
yname   pshs    d,x,u
        ldx     #s_finx
        ldu     #FNAME
        ldb     #11
yn0     lda     ,x+
        sta     ,u+
        decb
        bne     yn0
        lda     ,s
        tfr     a,b
        clra
        addd    #2000
        std     pn32+2
        ldd     #0
        std     pn32
        ldx     #pn32
        jsr     utoa
        ldd     dgt+6
        std     FNAME+3
        ldd     dgt+8
        std     FNAME+5
        puls    d,x,u,pc
s_finx  fcc     "FIN0000 DAT"
s_fcat  fcc     "FINCAT  DAT"
s_fpay  fcc     "FINPAY  DAT"
s_fbak  fcc     "FINBAK  DAT"

; scanall: which drives answer, and where every file of the ledger is.
; Drives 0-3, then, with the FujiNet Fast edition's Becker port, FujiNet's
; DriveWire drives #0-#3 (4-7): a ledger kept on a FujiNet disk is found
; there, read from there and saved back there.  The machine's own drives
; come first: a file on both is taken from the machine's.  If FujiNet does
; not answer at all (none plugged in), the rest of its drives are not
; asked, so the look costs one wait, not four.
scanall pshs    d,x,y,u
        clr     dwdead
        ldx     #drvok          ; (all eight: unasked is "not there")
        ldb     #16
sa0b    clr     ,x+
        decb
        bne     sa0b
        lda     #4
        sta     ndrv
        jsr     dwhere
        bne     sa0c
        lda     #8
        sta     ndrv
sa0c    ldx     #ydrv
        lda     #$FF
sa0     sta     ,x+
        cmpx    #ydrv+128
        blo     sa0
        sta     catdrv
        sta     paydrv
        clr     dk_drv
sa1     ldx     #drvok
        ldb     dk_drv
        clr     b,x
        ldx     #drvbak
        clr     b,x
        jsr     rdfat           ; does it answer?
        bcs     sa8
        ldx     #drvok
        ldb     dk_drv
        lda     #1
        sta     b,x
        ldx     #sebak          ; a backup?  then none of it is the ledger
        jsr     scandir
        bcs     sa8
        ldx     #drvbak
        ldb     dk_drv
        tst     b,x
        bne     sa8
        ldx     #sentry
        jsr     scandir
sa8     inc     dk_drv
        lda     dk_drv
        cmpa    ndrv
        blo     sa1
        jsr     motoff
        puls    d,x,y,u,pc

; scandir: every entry in drive dk_drv's directory given in turn to the
; routine at X (the entry at X; it keeps U).  Carry set if the directory
; cannot be read.
scandir pshs    d,x,y,u
        stx     sd_fn
        lda     #3
        sta     dk_dsec
scd2     lda     #17
        sta     dk_trk
        lda     dk_dsec
        sta     dk_sec
        ldx     #DIRBUF
        jsr     rdsec
        bcs     scd9
        ldu     #DIRBUF
scd3     lda     ,u
        cmpa    #$FF
        beq     scd8
        tsta
        beq     scd7
        tfr     u,x
        jsr     [sd_fn]
scd7     leau    32,u
        cmpu    #DIRBUF+256
        blo     scd3
        inc     dk_dsec
        lda     dk_dsec
        cmpa    #12
        blo     scd2
scd8     andcc   #$FE
scd9     puls    d,x,y,u,pc

; sebak: the entry at X: FINBAK.DAT marks drive dk_drv as a backup
sebak   pshs    b,x,u
        ldu     #s_fbak
        jsr     cmp11
        bne     sb9
        ldx     #drvbak
        ldb     dk_drv
        lda     #1
        sta     b,x
sb9     puls    b,x,u,pc

; seyr: the entry at X: a year's file marks that year in byr
seyr    pshs    d,x
        jsr     fyear
        bcs     sy9
        ldx     #byr
        lda     #1
        sta     b,x
sy9     puls    d,x,pc

; sentry: the directory entry at X: one of the ledger's?
sentry  pshs    x,u
        ldu     #s_fcat
        jsr     cmp11
        bne     se1
        lda     catdrv
        bpl     se9
        lda     dk_drv
        sta     catdrv
        bra     se9
se1     ldu     #s_fpay
        jsr     cmp11
        bne     se2
        lda     paydrv
        bpl     se9
        lda     dk_drv
        sta     paydrv
        bra     se9
se2     jsr     fyear
        bcs     se9
        ldx     #ydrv
        lda     b,x
        bpl     se9             ; (the first drive found keeps it)
        lda     dk_drv
        sta     b,x
se9     puls    x,u,pc

; fyear: carry clear if the entry at X is a year's file, FINyyyy.DAT: B
; the year less 2000.  X kept.
fyear   pshs    a,x
        ldd     ,x              ; FINdddd DAT
        cmpd    #$4649          ; "FI"
        bne     fy9
        lda     2,x
        cmpa    #'N'
        bne     fy9
        ldd     7,x
        cmpd    #$2044          ; " D"
        bne     fy9
        ldd     9,x
        cmpd    #$4154          ; "AT"
        bne     fy9
        ldd     #0              ; the year
        std     pdacc
        leax    3,x
        ldb     #4
se3     lda     ,x+
        suba    #'0'
        cmpa    #9
        bhi     fy9
        pshs    a,b
        ldd     pdacc
        lslb
        rola
        std     pdacc
        lslb
        rola
        lslb
        rola
        addd    pdacc
        addb    ,s
        adca    #0
        std     pdacc
        puls    a,b
        decb
        bne     se3
        ldd     pdacc
        subd    #2000
        bcs     fy9
        cmpd    #127
        bhi     fy9
        andcc   #$FE
        puls    a,x,pc
fy9     orcc    #1
        puls    a,x,pc
; cmp11: Z set if the 11 bytes at X and U are the same
cmp11   pshs    d,x,u
        ldb     #11
c11     lda     ,x+
        cmpa    ,u+
        bne     c119
        decb
        bne     c11
c119    puls    d,x,u,pc

; loadall: the whole ledger off the disks.  Messages on row A as it goes.
loadall jsr     scanall
        lda     catdrv          ; the data drive: the categories', or the
        bpl     la1             ;   first drive that answers (and is not a
        clra                    ;   backup)
la0     ldx     #drvok
        tst     a,x
        beq     la0b
        ldx     #drvbak
        tst     a,x
        beq     la1
la0b    inca
        cmpa    ndrv
        blo     la0
        clra
la1     sta     datadrv
; ldbody: the ledger read from where catdrv, paydrv and ydrv say its files
; are (loadall, and a restore from a backup)
ldbody  jsr     defcats         ; the categories
        lda     catdrv
        bmi     la3
        sta     dk_drv
        lda     #XB_SCR
        clr     fdst+1
        clr     fdst+2
        sta     fdst
        ldx     #s_fcat
        jsr     fread
        bcs     la2
        ldd     FHDR
        cmpd    #$4643          ; "FC"
        bne     la2
        lda     #XB_SCR         ; to CATS
        ldx     #0
        jsr     xset
        ldx     #CATS
la1a    XRDA       
        sta     ,x+
        cmpx    #CATS+CATLEN*MAXCAT
        blo     la1a
        ldd     FHDR+4
        std     workdate
        clr     catdirty
        bra     la3
la2     lda     #1              ; (could not: loaded again as new)
        sta     loaderr
la3     ldd     #0              ; the payees
        std     npay
        lda     paydrv
        bmi     la5
        sta     dk_drv
        lda     #XB_PAY
        sta     fdst
        clr     fdst+1
        clr     fdst+2
        ldx     #s_fpay
        jsr     fread
        bcs     la4
        ldd     FHDR
        cmpd    #$4650          ; "FP"
        bne     la4
        ldd     FHDR+3
        cmpd    #MAXPAY
        bhi     la4
        std     npay
        bra     la5
la4     lda     #1
        sta     loaderr
la5     ldd     #0              ; every year, in order
        std     nrec
        clr     la_y
la6     lda     la_y
        ldx     #ydrv
        ldb     a,x
        bmi     la9
        stb     dk_drv
        jsr     yname
        ldd     nrec            ; to the end of what is loaded
        ldx     #fdst
        jsr     recaddr
        ldx     #FNAME
        jsr     fread
        bcs     la8
        ldd     FHDR
        cmpd    #$4659          ; "FY"
        bne     la8
        ldd     FHDR+4          ; the count, checked against the length
        addd    nrec
        bcs     la8
        cmpd    maxrec
        bhi     la8
        ldd     FHDR+4
        ldx     #ycnt3
        jsr     recaddr
        ldd     ycnt3+1
        addd    #HDRLEN
        cmpd    fsize+1
        bne     la8
        ldd     fsum            ; the checksum (fread kept it)
        cmpd    FHDR+6
        beq     la7
        lda     #1
        sta     loaderr
la7     ldd     nrec
        addd    FHDR+4
        std     nrec
        bra     la9
la8     lda     #1
        sta     loaderr
la9     inc     la_y
        lda     la_y
        cmpa    #128
        blo     la6
        rts

; xsum: D the 16-bit sum of fdlen (3) bytes of the extended memory from fsrc
xsum    pshs    x,y
        ldx     #fsrc
        jsr     xput3
        ldd     fdlen+1
        std     xs_n+1
        lda     fdlen
        sta     xs_n
        ldd     #0
        std     xs_s
xs1     lda     xs_n
        bne     xs2
        ldd     xs_n+1
        beq     xs9
xs2     ldd     xs_n+1
        subd    #1
        std     xs_n+1
        bcc     xs3
        dec     xs_n
xs3     XRDB       
        clra
        addd    xs_s
        std     xs_s
        bra     xs1
xs9     ldd     xs_s
        puls    x,y,pc

; saveall: everything changed written back.  Carry set if something could
; not be (dk_err says why); what was written is no longer marked.
; With bkmode set it is a BACKUP instead: every file written, to drive
; bkdrv only, and nothing marked as saved (backup.asm).
saveall pshs    d,x,y,u
        clr     sv_bad
        lda     catdirty
        ora     bkmode
        beq     sv2
        ldx     #FHDR           ; the categories: through the scratch bank
        jsr     hdrclr
        ldd     #$4643
        std     FHDR
        lda     #1
        sta     FHDR+2
        ldd     workdate
        std     FHDR+4
        lda     css
        sta     FHDR+6
        lda     #XB_SCR
        ldx     #0
        jsr     xset
        ldx     #CATS
sv1     lda     ,x+
        XWRA       
        cmpx    #CATS+CATLEN*MAXCAT
        blo     sv1
        lda     #XB_SCR
        sta     fsrc
        clr     fsrc+1
        clr     fsrc+2
        clr     fdlen
        ldd     #CATLEN*MAXCAT
        std     fdlen+1
        ldx     #s_fcat
        ldu     #catdrv
        jsr     wanydrv
        bcs     sv2
        tst     bkmode
        bne     sv2
        clr     catdirty
sv2     lda     paydirty
        ora     bkmode
        beq     sv3
        ldx     #FHDR
        jsr     hdrclr
        ldd     #$4650
        std     FHDR
        lda     #1
        sta     FHDR+2
        ldd     npay
        std     FHDR+3
        lda     #XB_PAY
        sta     fsrc
        clr     fsrc+1
        clr     fsrc+2
        ldd     npay            ; npay * 32 bytes
        ldx     #fdlen
        jsr     recaddr         ; (*8)
        lsl     fdlen+2
        rol     fdlen+1
        rol     fdlen
        lsl     fdlen+2
        rol     fdlen+1
        rol     fdlen
        ldx     #s_fpay
        ldu     #paydrv
        jsr     wanydrv
        bcs     sv3
        tst     bkmode
        bne     sv3
        clr     paydirty
sv3     clr     sv_y            ; the years
sv4     lda     sv_y
        tst     bkmode
        bne     sv4b
        ldx     #ydirty
        tst     a,x
        beq     sv9
sv4b    jsr     yname
        tfr     a,b             ; its transactions: lo to hi
        stb     dy
        lda     #1
        sta     dm
        sta     dd
        jsr     dpack
        jsr     lbound
        std     sv_lo
        inc     dy              ; to the next year's first (2127: the end --
        bpl     sv4d            ;   year 128 would pack as 2000 again)
        ldd     nrec
        bra     sv4e
sv4d    jsr     dpack
        jsr     lbound
sv4e    subd    sv_lo
        std     sv_cnt
        bne     sv5
        tst     bkmode          ; none: the file goes
        beq     sv4c
        ldx     #byr            ;   (from the backup, if it has one)
        lda     sv_y
        tst     a,x
        beq     sv9
        lda     bkdrv
        sta     dk_drv
        ldx     #FNAME
        jsr     fkill
        bcs     svbad
        bra     sv9
sv4c    ldx     #ydrv
        lda     sv_y
        ldb     a,x
        bmi     sv8
        stb     dk_drv
        ldx     #FNAME
        jsr     fkill
        bcs     svbad
        ldx     #ydrv
        lda     sv_y
        ldb     #$FF
        stb     a,x
        bra     sv8
sv5     ldd     sv_lo
        ldx     #fsrc
        jsr     recaddr
        ldd     sv_cnt
        ldx     #fdlen
        jsr     recaddr
        ldx     #FHDR
        jsr     hdrclr
        ldd     #$4659
        std     FHDR
        lda     #1
        sta     FHDR+2
        lda     sv_y
        sta     FHDR+3
        ldd     sv_cnt
        std     FHDR+4
        jsr     xsum
        std     FHDR+6
        lda     sv_y
        ldx     #ydrv
        leau    a,x
        ldx     #FNAME
        jsr     wanydrv
        bcs     sv9
sv8     tst     bkmode
        bne     sv9
        ldx     #ydirty
        lda     sv_y
        clr     a,x
sv9     inc     sv_y
        lda     sv_y
        cmpa    #128
        blo     sv4
        jsr     motoff
        clr     dirty           ; still something to save?
        lda     catdirty
        ora     paydirty
        sta     dirty
        ldx     #ydirty
sv10    lda     ,x+
        ora     dirty
        sta     dirty
        cmpx    #ydirty+128
        blo     sv10
        tst     sv_bad
        bne     sv11
        tst     bkmode          ; the ledger itself written: a restore
        bne     sv10b           ;   is kept now
        clr     rstpend
sv10b   andcc   #$FE
        puls    d,x,y,u,pc
sv11    lda     sv_bad
        sta     dk_err
        orcc    #1
        puls    d,x,y,u,pc
svbad   lda     dk_err
        sta     sv_bad
        bra     sv9

; wanydrv: fwrite the file named at X, to the drive in [U] if it has one,
; else the data drive; if that disk is full, to any other drive that has
; room (and then the old copy goes).  [U] is the drive it ends up on.
; Carry set if it could not be written anywhere (sv_bad set too).
wanydrv pshs    d,x,y,u
        tst     bkmode          ; a backup: drive bkdrv, and only there
        beq     wa0
        lda     bkdrv
        sta     dk_drv
        jsr     fwrite
        bcs     wa9
        andcc   #$FE
        puls    d,x,y,u,pc
wa0     lda     ,u
        bpl     wa1
        lda     datadrv
wa1     sta     wa_first
        sta     dk_drv
        jsr     fwrite
        bcc     wa8
        lda     dk_err
        cmpa    #2              ; full (or its directory): another drive
        blo     wa9
        cmpa    #3
        bhi     wa9
        clr     wa_d
wa2     lda     wa_d
        cmpa    wa_first
        beq     wa3
        ldx     #drvok
        tst     a,x
        beq     wa3
        ldx     #drvbak         ; (never onto a backup)
        tst     a,x
        bne     wa3
        sta     dk_drv
        ldx     2,s
        jsr     fwrite
        bcc     wa5
wa3     inc     wa_d
        lda     wa_d
        cmpa    ndrv
        blo     wa2
        bra     wa9
wa5     lda     [6,s]           ; written elsewhere: the old copy goes
        bmi     wa6
        sta     dk_drv
        ldx     2,s
        jsr     fkill
wa6     lda     wa_d
        sta     [6,s]
        andcc   #$FE
        puls    d,x,y,u,pc
wa8     lda     wa_first
        sta     [6,s]
        andcc   #$FE
        puls    d,x,y,u,pc
wa9     lda     dk_err
        sta     sv_bad
        orcc    #1
        puls    d,x,y,u,pc

; hdrclr: the 16 bytes at X cleared
hdrclr  pshs    b,x
        ldb     #HDRLEN
hc1     clr     ,x+
        decb
        bne     hc1
        puls    b,x,pc
