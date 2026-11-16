; ===========================================================================
; backup.asm -- B on the summary: the whole ledger copied into the folder
; BACKUP inside the ledger's own (/LEDGER/BACKUP), and brought back from it.
;
; A backup is every file of the ledger (FINCAT, FINPAY, each FINyyyy)
; written there by saveall itself, in its backup mode, then FINBAK.DAT, a
; header that says when and how much.  FINBAK.DAT goes first of all and
; comes back last, so a backup that stopped part way is never taken for
; one: Restore needs it.
;
; A restore reads the backup with the loader itself (ldbody) and then marks
; every file changed, so S writes it back as the ledger, and the years the
; backup does not have go from there.  Until S, the card is as it was:
; leaving without saving undoes it.
; ===========================================================================

; bkscr: the backup screen
bkscr   jsr     bkdraw
        ldx     bkmsgp          ; what was done, if anything (no key)
        beq     bk1
        jsr     status
        ldd     #0
        std     bkmsgp
bk1     jsr     getkey
        cmpa    #K_BRK
        beq     bk9
        jsr     upcase
        cmpa    #'B'
        lbeq    bkback
        cmpa    #'R'
        lbeq    bkrest
        bra     bk1
bk9     rts

; bkdraw: the screen, and bk_st: 2 if there is a backup (its FINBAK header
; in FHDR), else 0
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
        ldx     #s_bkdir
        jsr     puts
        lda     #A_HEAD
        jsr     colour
        ldx     #bakpath
        jsr     puts
        jsr     normal
        jsr     bkwhat
        lda     #7
        ldb     #1
        jsr     at
        lda     bk_st
        bne     bkw2
        ldx     #s_bkfree
        jsr     puts
        bra     bkw9
bkw2    ldx     #s_bkis         ; when, and how much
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
bkw9    ldx     #s_bkfoot
        jmp     footer

; bkwhat: bk_st 2 if the backup folder has a whole backup (FINBAK.DAT, its
; header in FHDR), else 0
bkwhat  pshs    d,x
        clr     bk_st
        ldx     #bakpath
        stx     curdir
        lda     #XB_SCR
        sta     fdst
        clr     fdst+1
        clr     fdst+2
        ldx     #s_fbak
        jsr     fread
        bcs     bkt9
        ldd     FHDR
        cmpd    #$4642          ; "FB"
        bne     bkt9
        lda     #2
        sta     bk_st
bkt9    ldx     #dirpath
        stx     curdir
        puls    d,x,pc

; B: the ledger, as it is in memory, backed up
bkback  ldx     #s_bkq
        lda     bk_st
        beq     bkb3
        ldx     #s_bkqre        ; (a backup there already: replace it?)
bkb3    jsr     ask
        lbcs    bkscr
        ldx     #s_bking
        jsr     status
        jsr     dobackup
        bcc     bkb4
        jsr     dkerr
        bra     bkmsg
bkb4    ldx     #s_bkdone
bkmsg   stx     bkmsgp          ; (said on the screen drawn again)
        jmp     bkscr

; R: the ledger in memory replaced by the backup
bkrest  lda     bk_st
        bne     bkr1
        ldx     #s_bknob
        bra     bkmsg
bkr1    ldx     #s_rsq
        jsr     ask
        lbcs    bkscr
        ldx     #s_rsing
        jsr     status
        jsr     dorestore
        bcc     bkr2
        ldx     #s_rsbad
        tst     dk_err
        beq     bkmsg
        jsr     dkerr
        bra     bkmsg
bkr2    ldx     #s_rsdone
        bra     bkmsg

; dobackup: the backup made; carry set (dk_err why) if not
dobackup pshs   d,x,y,u
        ldx     #byr            ; (any year without entries is deleted
        lda     #1              ;   from it, if it is there)
dob0    sta     ,x+
        cmpx    #byr+128
        blo     dob0
        ldx     #bakpath        ; the old FINBAK.DAT goes first: until the
        stx     curdir          ;   new one is written, there is no backup
        ldx     #s_fbak
        jsr     fkill
        lda     #1              ; every file, by saveall
        sta     bkmode
        jsr     saveall
        clr     bkmode
        bcs     dober
        ldx     #FHDR           ; then FINBAK.DAT: it is whole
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
        ldx     #bakpath
        stx     curdir
        ldx     #s_fbak
        jsr     fwrite
        pshs    cc
        ldx     #dirpath
        stx     curdir
        puls    cc
        bcs     dober
        andcc   #$FE
        puls    d,x,y,u,pc
dober   ldx     #dirpath
        stx     curdir
        orcc    #1
        puls    d,x,y,u,pc

; dorestore: the ledger read from the backup, in place of the one in
; memory, and everything marked to be saved.  Carry set if it could not be
; read in full (dk_err 0) or at all (dk_err 1).
dorestore pshs  d,x,y,u
        clr     dk_err
        ldd     workdate        ; (today is still today)
        std     lvdate
        clr     loaderr
        ldx     #bakpath
        stx     curdir
        jsr     ldbody
        ldx     #dirpath
        stx     curdir
        ldd     lvdate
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
        ldx     #ydrv           ; (and any year the ledger has a file of
dor6    clr     ,x+             ;   that the backup does not: deleted)
        cmpx    #ydrv+128
        blo     dor6
        jsr     sortcats
        jsr     flclear
        clr     en_nrecent
        clr     en_dset
        tst     loaderr
        bne     dorbad
        andcc   #$FE
        puls    d,x,y,u,pc
dorbad  orcc    #1
        puls    d,x,y,u,pc

s_bk1   fcc     "A backup copies the whole ledger to a folder on"
        fcb     0
s_bk2   fcc     "the card. Restore brings the backup back."
        fcb     0
s_bkdir fcc     "Folder: "
        fcb     0
s_bkis  fcc     "A backup made "
        fcb     0
s_bkents fcc    " entries"
        fcb     0
s_bkfrom fcc    ", "
        fcb     0
s_bkto  fcc     " to "
        fcb     0
s_bkfree fcc    "No backup there yet."
        fcb     0
s_bkfoot fcc    "{B}ack up  {R}estore  {Esc} back"
        fcb     0
s_bkq   fcc     "Back up the ledger? (Y/N)"
        fcb     0
s_bkqre fcc     "Replace the backup with the ledger? (Y/N)"
        fcb     0
s_bking fcc     "Backing up..."
        fcb     0
s_bkdone fcc    "Backed up."
        fcb     0
s_bknob fcc     "There is no backup to restore."
        fcb     0
s_rsq   fcc     "Replace the ledger with the backup? (Y/N)"
        fcb     0
s_rsing fcc     "Restoring..."
        fcb     0
s_rsdone fcc    "Restored. S on the summary saves it."
        fcb     0
s_rsbad fcc     "The backup could not be read in full."
        fcb     0
