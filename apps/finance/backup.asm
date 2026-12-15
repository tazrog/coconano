; ===========================================================================
; backup.asm -- B on the summary: the whole ledger copied to the disk in
; another drive, and brought back from it.
;
; A backup is every file of the ledger (FINCAT, FINPAY, each FINyyyy)
; written to one drive by saveall itself, in its backup mode, plus
; FINBAK.DAT, a header that says when and how much.  FINBAK.DAT is written
; FIRST: a drive that has it is never read as part of the ledger when the
; drives are looked through (scanall), so a backup left in a drive -- even
; one that failed part way -- can never be mixed into the ledger.
;
; Drives 0-3 are the machine's own; with the FujiNet Fast edition's Becker
; port, 4-7 are a FujiNet's drives #0-#3 -- DriveWire's drives 0-3
; (dwio.asm).  UP goes over to them, DOWN back; LEFT and RIGHT go round
; the four, and a digit 0-3 picks one of the kind shown.
;
; A restore reads a backup with the loader itself (ldbody) and then marks
; every file changed, so S writes it back where the ledger lives, and the
; years the backup does not have go from there.  Until S, the disks are as
; they were: leaving without saving undoes it.
; ===========================================================================

; bkscr: the backup screen
bkscr   jsr     scanall         ; (a disk may have been changed since)
        jsr     motoff
        lda     #1              ; the drive offered: the first backup, else 1
        sta     bkdrv
        clra
bk0     ldx     #drvbak
        tst     a,x
        bne     bk0b
        inca
        cmpa    #8
        blo     bk0
        bra     bkd
bk0b    sta     bkdrv
bkd     jsr     scanall         ; (looked at afresh each time: a disk can be
        jsr     motoff          ;   put in from the Nano's menu meanwhile)
        jsr     bkdraw
bk1     jsr     getkey
        cmpa    #K_BRK
        beq     bk9
        cmpa    #K_LEFT
        beq     bkl
        cmpa    #K_RIGHT
        beq     bkr
        cmpa    #K_UP
        beq     bkup
        cmpa    #'#'
        beq     bkup
        cmpa    #K_DOWN
        beq     bkdn
        cmpa    #'0'            ; a digit, 0-3: that drive of the kind shown
        blo     bk2
        cmpa    #'3'
        bhi     bk2
        suba    #'0'
        ldb     bkdrv
        andb    #4
        pshs    b
        ora     ,s+
        sta     bkdrv
        bra     bkd
bkup    ldb     bkdrv           ; UP: the FujiNet's drives #0-#3
        cmpb    #4
        bhs     bk1
        jsr     dwhere
        bne     bk1
        addb    #4
        stb     bkdrv
        bra     bkd
bkdn    ldb     bkdrv           ; DOWN: back to the machine's drives 0-3
        cmpb    #4
        blo     bk1
        subb    #4
        stb     bkdrv
        bra     bkd
bk2     jsr     upcase
        cmpa    #'B'
        lbeq    bkback
        cmpa    #'R'
        lbeq    bkrest
        bra     bk1
bk9     rts
bkl     lda     bkdrv           ; LEFT / RIGHT: round the four of its kind
        deca
        bra     bkar1
bkr     lda     bkdrv
        inca
bkar1   ldb     bkdrv
        andb    #4
        anda    #3
        pshs    b
        ora     ,s+
        sta     bkdrv
        bra     bkd

; bkdraw: the screen, and bk_st what the chosen drive holds:
;   0 nothing answers  1 the ledger's own files  2 a backup  3 neither
bkdraw  lda     #T_BAK
        jsr     ttl
        lda     #2
        ldb     #1
        jsr     at
        ldx     #s_bk1
        jsr     puts
        lda     #3
        ldb     #1
        jsr     at
        ldx     #s_bk2
        jsr     puts
        lda     #5
        ldb     #1
        jsr     at
        ldx     #s_bkdrv
        jsr     puts
        lda     #5
        ldb     #9
        jsr     at
        lda     #'<'
        jsr     putc
        lda     bkdrv
        cmpa    #4
        blo     bkd1
        lda     #'#'
        jsr     putc
        lda     bkdrv
        suba    #4              ; #0-#3
bkd1    adda    #'0'
        jsr     putc
        lda     #'>'
        jsr     putc
        jsr     dwhere          ; DriveWire: how to choose it
        bne     bkd2
        lda     #11
        ldb     #1
        jsr     at
        ldx     #s_bkdw
        jsr     puts
bkd2
        jsr     bkwhat
        lda     #7
        ldb     #1
        jsr     at
        lda     bk_st
        bne     bkw1
        ldx     #s_bknone       ; 0
        jsr     puts
        bra     bkw9
bkw1    cmpa    #1
        bne     bkw2
        ldx     #s_bkown        ; 1
        jsr     puts
        lda     #8
        ldb     #1
        jsr     at
        ldx     #s_bkown2
        jsr     puts
        bra     bkw9
bkw2    cmpa    #2
        bne     bkw3
        ldx     #s_bkis         ; 2: when, and how much
        jsr     puts
        ldd     FHDR+4
        jsr     fmtdate
        jsr     puts
        lda     #':'
        jsr     putc
        lda     #8
        ldb     #3
        jsr     at
        ldd     FHDR+6
        jsr     prnum
        ldx     #s_bkents
        jsr     puts
        lda     FHDR+8
        cmpa    #$FF
        beq     bkw9
        ldx     #s_bkfrom
        jsr     puts
        lda     FHDR+8
        jsr     pryear
        ldx     #s_bkto
        jsr     puts
        lda     FHDR+9
        jsr     pryear
        bra     bkw9
bkw3    ldx     #s_bkfree       ; 3
        jsr     puts
bkw9    ldx     #s_bkfoot
        jsr     footer
        rts

; bkwhat: bk_st for drive bkdrv (and, for a backup, its FINBAK header in
; FHDR)
bkwhat  pshs    d,x
        clr     bk_st
        ldb     bkdrv           ; DriveWire: not in scanall's look, so here
        cmpb    #4
        blo     bkt0
        stb     dk_drv
        ldx     #drvok
        clr     b,x
        ldx     #drvbak
        clr     b,x
        jsr     rdfat
        bcs     bkt0
        ldx     #drvok
        ldb     dk_drv
        lda     #1
        sta     b,x
        ldx     #sebak
        jsr     scandir
bkt0
        ldx     #drvok
        ldb     bkdrv
        tst     b,x
        beq     bkt9
        lda     #2
        ldx     #drvbak
        tst     b,x
        beq     bkt1
        sta     bk_st
        stb     dk_drv          ; its header
        lda     #XB_SCR
        sta     fdst
        clr     fdst+1
        clr     fdst+2
        ldx     #s_fbak
        jsr     fread
        bcc     bkt9
        clr     FHDR+6          ; (unreadable: nothing to say)
        clr     FHDR+7
        lda     #$FF
        sta     FHDR+8
        bra     bkt9
bkt1    clr     bk_led          ; the ledger's own files there?
        stb     dk_drv
        jsr     rdfat
        bcs     bkt9
        ldx     #seled
        jsr     scandir
        bcs     bkt9
        lda     #3
        tst     bk_led
        beq     bkt2
        lda     #1
bkt2    sta     bk_st
bkt9    jsr     motoff
        puls    d,x,pc
; seled: the entry at X: any file of a ledger sets bk_led
seled   pshs    d,x,u
        ldu     #s_fcat
        jsr     cmp11
        beq     sld1
        ldu     #s_fpay
        jsr     cmp11
        beq     sld1
        jsr     fyear
        bcs     sld9
sld1     lda     #1
        sta     bk_led
sld9     puls    d,x,u,pc

; B: the ledger, as it is in memory, backed up to drive bkdrv
bkback  lda     bk_st
        bne     bkb1
        ldx     #s_bknod
        bra     bkmsg
bkb1    cmpa    #1
        bne     bkb2
        ldx     #s_bknoown
        bra     bkmsg
bkb2    ldx     #s_bkq          ; (a backup there already: replace it?)
        cmpa    #2
        bne     bkb3
        ldx     #s_bkqre
bkb3    jsr     ask
        lbcs    bkd
        ldx     #s_bking
        jsr     status
        jsr     dobackup
        bcc     bkb4
        jsr     dkerr
        jmp     bkd
bkb4    ldx     #s_bkdone
bkmsg   jsr     status
        jsr     getkey
        jmp     bkd

; R: the ledger in memory replaced by the backup on drive bkdrv
bkrest  lda     bk_st
        cmpa    #2
        beq     bkr1
        ldx     #s_bknob
        bra     bkmsg
bkr1    ldx     #s_rsq
        jsr     ask
        lbcs    bkd
        ldx     #s_rsing
        jsr     status
        jsr     dorestore
        bcc     bkr2
        ldx     #s_rsbad
        tst     dk_err
        beq     bkmsg
        jsr     dkerr
        jmp     bkd
bkr2    ldx     #s_rsdone
        bra     bkmsg

; dobackup: the backup made on drive bkdrv; carry set (dk_err why) if not
dobackup pshs   d,x,y,u
        ldx     #byr            ; the years a backup there has already
dob0    clr     ,x+
        cmpx    #byr+128
        blo     dob0
        lda     bkdrv
        sta     dk_drv
        jsr     rdfat
        bcs     dobio
        ldx     #seyr
        jsr     scandir
        bcs     dobio
        ldx     #FHDR           ; FINBAK.DAT first: from now on, a backup
        jsr     hdrclr
        ldd     #$4642          ; "FB"
        std     FHDR
        lda     #1
        sta     FHDR+2
        ldd     workdate
        std     FHDR+4
        ldd     nrec
        std     FHDR+6
        lda     #$FF            ; its first and last years
        sta     FHDR+8
        sta     FHDR+9
        ldd     nrec
        beq     dob1
        ldd     #0
        jsr     recdate
        lsra
        sta     FHDR+8
        ldd     nrec
        subd    #1
        jsr     recdate
        lsra
        sta     FHDR+9
dob1    clr     fdlen
        clr     fdlen+1
        clr     fdlen+2
        lda     #XB_SCR
        sta     fsrc
        clr     fsrc+1
        clr     fsrc+2
        lda     bkdrv
        sta     dk_drv
        ldx     #s_fbak
        jsr     fwrite
        bcs     dober
        ldx     #drvbak
        ldb     bkdrv
        lda     #1
        sta     b,x
        sta     bkmode          ; then every file, by saveall
        jsr     saveall
        pshs    cc
        clr     bkmode
        jsr     motoff
        puls    cc
        puls    d,x,y,u,pc
dobio   lda     #1
        sta     dk_err
dober   jsr     motoff
        orcc    #1
        puls    d,x,y,u,pc

; dorestore: the ledger read from the backup on drive bkdrv, in place of
; the one in memory, and everything marked to be saved.  Carry set if it
; could not be read in full (dk_err 0) or at all (dk_err 1).
dorestore pshs  d,x,y,u
        clr     dk_err
        ldx     #byr            ; the backup's years
dor0    clr     ,x+
        cmpx    #byr+128
        blo     dor0
        lda     bkdrv
        sta     dk_drv
        jsr     rdfat
        bcs     dorio
        ldx     #seyr
        jsr     scandir
        bcs     dorio
        lda     catdrv          ; where the ledger itself lives, kept
        sta     lvtab
        lda     paydrv
        sta     lvtab+1
        ldx     #ydrv
        ldu     #lvtab+2
dor1    lda     ,x+
        sta     ,u+
        cmpx    #ydrv+128
        blo     dor1
        ldd     workdate
        std     lvdate
        lda     bkdrv           ; and the loader pointed at the backup
        sta     catdrv
        sta     paydrv
        ldx     #ydrv
        ldu     #byr
dor2    lda     #$FF
        tst     ,u+
        beq     dor3
        lda     bkdrv
dor3    sta     ,x+
        cmpx    #ydrv+128
        blo     dor2
        clr     loaderr
        jsr     ldbody
        jsr     motoff
        lda     lvtab           ; the ledger's own drives again
        sta     catdrv
        lda     lvtab+1
        sta     paydrv
        ldx     #lvtab+2
        ldu     #ydrv
dor4    lda     ,x+
        sta     ,u+
        cmpu    #ydrv+128
        blo     dor4
        ldd     lvdate          ; (today is still today)
        std     workdate
        lda     #1              ; all of it to be saved
        sta     rstpend         ;   (by S: no autosave)
        sta     catdirty
        sta     paydirty
        sta     dirty
        ldx     #ydirty
dor5    sta     ,x+
        cmpx    #ydirty+128
        blo     dor5
        jsr     sortcats
        jsr     flclear
        clr     en_nrecent
        clr     en_dset
        tst     loaderr
        bne     dorbad
        andcc   #$FE
        puls    d,x,y,u,pc
dorio   lda     #1
        sta     dk_err
dorbad  jsr     motoff
        orcc    #1
        puls    d,x,y,u,pc

s_bk1   fcc     "A backup copies the whole ledger to the disk in"
        fcb     0
s_bk2   fcc     "another drive. Restore brings a backup back."
        fcb     0
s_bkdrv fcc     "Drive"
        fcb     0
s_bknone fcc    "Nothing answers in this drive."
        fcb     0
s_bkown fcc     "This disk has the ledger's own files on it."
        fcb     0
s_bkown2 fcc    "Put a backup disk in another drive."
        fcb     0
s_bkis  fcc     "A backup made "
        fcb     0
s_bkents fcc    " entries"
        fcb     0
s_bkfrom fcc    ", "
        fcb     0
s_bkto  fcc     " to "
        fcb     0
s_bkfree fcc    "No backup on this disk yet."
        fcb     0
s_bkdw  fcc     "UP: the FujiNet's drives #0-#3. DOWN: 0-3."
        fcb     0
s_bkfoot fcc    "{<} {>} drive {B}ack up {R}estore {BREAK} back"
        fcb     0
s_bknod fcc     "There is no disk in that drive. (a key)"
        fcb     0
s_bknoown fcc   "Not onto the ledger's own disk. (a key)"
        fcb     0
s_bkq   fcc     "Back up the ledger to this disk? (Y/N)"
        fcb     0
s_bkqre fcc     "Replace this backup with the ledger? (Y/N)"
        fcb     0
s_bking fcc     "Backing up..."
        fcb     0
s_bkdone fcc    "Backed up. (a key)"
        fcb     0
s_bknob fcc     "There is no backup in that drive. (a key)"
        fcb     0
s_rsq   fcc     "Replace the ledger with this backup? (Y/N)"
        fcb     0
s_rsing fcc     "Restoring..."
        fcb     0
s_rsdone fcc    "Restored. S on the summary saves it. (a key)"
        fcb     0
s_rsbad fcc     "The backup could not be read in full. (a key)"
        fcb     0
