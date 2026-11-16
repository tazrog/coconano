; ===========================================================================
; disk.asm -- the ledger's files on the SD card, through TangOS.
;
; They are in one folder (dirpath: /LEDGER unless LEDGER was given another):
;   FINCAT.DAT    the categories and settings
;   FINPAY.DAT    the payees
;   FINyyyy.DAT   one year's transactions (FIN2026.DAT ...), in date order
; and a backup (backup.asm) is the same files in its BACKUP folder, with
; FINBAK.DAT, written last, to say it is whole.  Each file begins with a
; 16-byte header; the formats are the CoCo Nano's, byte for byte, so a
; ledger brought over from its disks (import_dsk.py) reads as it was.
;
; Only what changed is written again.  A file is written whole under the
; name .NEW, then the old one is deleted and the new one renamed to it --
; so if the power goes part way, the old copy (or, after the delete, the
; new one, which the loader looks for too) is still there.
; ===========================================================================

; mkpath: PATH = the folder (curdir), "/", and the 8.3 name at X ("NAME
; EXT", 11 characters).  With dk_new set the extension is NEW.  X kept.
mkpath  pshs    d,x,y,u
        ldu     #PATH
        ldy     curdir
mp1     lda     ,y+
        beq     mp2
        sta     ,u+
        bra     mp1
mp2     lda     #'/'
        sta     ,u+
        bsr     name83
        clr     ,u
        puls    d,x,y,u,pc
; name83: the 11-character name at X to U as NAME.EXT (U left past it)
name83  pshs    b,x
        ldb     #8
n83a    lda     ,x+
        cmpa    #32
        beq     n83b
        sta     ,u+
n83b    decb
        bne     n83a
        lda     #'.'
        sta     ,u+
        tst     dk_new
        beq     n83c
        ldx     #s_xnew
n83c    ldb     #3
n83d    lda     ,x+
        cmpa    #32
        beq     n83e
        sta     ,u+
n83e    decb
        bne     n83d
        puls    b,x,pc
s_xnew   fcc     "NEW"

; fread: the file named at X: its first HDRLEN bytes to FHDR, the rest into
; the extended memory at fdst (3 bytes).  fsize its length (3 bytes), fsum
; the 16-bit sum of the bytes after the header.  Carry set if it is not
; there (dk_err 0) or cannot be read (dk_err 1).  A file left as .NEW by a
; save that stopped part way is read if the .DAT is not there.
fread   pshs    d,x,y,u
        clr     dk_err
        clr     dk_new
        jsr     mkpath
        ldx     #PATH
        jsr     OS_FOPEN
        bcc     frd1
        inc     dk_new          ; then NAME.NEW
        ldx     2,s
        jsr     mkpath
        clr     dk_new
        ldx     #PATH
        jsr     OS_FOPEN
        bcs     frd9
frd1    jsr     OS_FSIZE        ; its size: 3 bytes are plenty
        lda     ,x
        bne     frd8
        ldd     1,x
        std     fsize
        lda     3,x
        sta     fsize+2
        ldx     #FHDR
        ldy     #HDRLEN
        jsr     OS_FREAD
        bcs     frd8
        cmpy    #HDRLEN
        bne     frd8
        ldx     #fdst
        jsr     xput3
        ldd     #0
        std     fsum
frd2    ldx     #IOBUF          ; the rest, 256 at a time
        ldy     #256
        jsr     OS_FREAD
        bcs     frd8
        cmpy    #0
        beq     frd7
        pshs    y
        jsr     xwrblk
        puls    y
        ldd     fsum            ; summed
frd3    addb    ,x+
        adca    #0
        leay    -1,y
        bne     frd3
        std     fsum
        bra     frd2
frd7    jsr     OS_FCLOSE
        andcc   #$FE
        puls    d,x,y,u,pc
frd8    jsr     OS_FCLOSE
        lda     #1
        sta     dk_err
frd9    orcc    #1
        puls    d,x,y,u,pc

; fwrite: the file named at X: FHDR, then fdlen (3) bytes of the extended
; memory from fsrc (3).  Carry set on a failure: dk_err 5, dk_msg TangOS's
; message.
fwrite  pshs    d,x,y,u
        clr     dk_err
        jsr     mkdirs
        clr     dk_new          ; NAME.NEW first -- if TangOS can rename
        lda     OS_RENAME       ;   (its jump table has OS_RENAME: a JMP;
        cmpa    #$7E            ;   a TangOS from before it does not, and
        bne     fw0             ;   then the file is written in place)
        inc     dk_new
fw0     lda     dk_new
        sta     dk_safe
        jsr     mkpath
        clr     dk_new
        ldx     #PATH
        jsr     OS_FCREATE
        bcs     fwre
        ldx     #FHDR
        ldy     #HDRLEN
        jsr     OS_FWRITE
        bcs     fwre2
        ldx     #fsrc
        jsr     xput3
        ldd     fdlen+1
        std     dk_rem+1
        lda     fdlen
        sta     dk_rem
fwr1     lda     dk_rem          ; the data, 256 at a time
        bne     fwr2
        ldd     dk_rem+1
        beq     fwr4
        cmpd    #256
        bls     fwr3
fwr2     ldd     #256
fwr3     tfr     d,y
        pshs    y
        ldd     dk_rem+1
        subd    ,s
        std     dk_rem+1
        bcc     fwr3a
        dec     dk_rem
fwr3a    puls    y
        ldx     #IOBUF
        jsr     xrdblk
        jsr     OS_FWRITE
        bcs     fwre2
        bra     fwr1
fwr4     jsr     OS_FCLOSE
        bcs     fwre3
        tst     dk_safe
        bne     fwr5
        ldx     2,s             ; written in place: a NAME.NEW left by an
        lda     #1              ;   old save goes
        sta     dk_new
        jsr     mkpath
        clr     dk_new
        ldx     #PATH
        jsr     OS_FDELETE
        andcc   #$FE
        puls    d,x,y,u,pc
fwr5    ldx     2,s             ; the old one goes (if it is there) ...
        jsr     mkpath
        ldx     #PATH
        jsr     OS_FDELETE
        ldx     2,s             ; ... and the new one takes its name
        ldu     #FNEW
        jsr     name83
        clr     ,u
        lda     #1
        sta     dk_new
        jsr     mkpath
        clr     dk_new
        ldx     #PATH
        ldy     #FNEW
        jsr     OS_RENAME
        bcs     fwre
        andcc   #$FE
        puls    d,x,y,u,pc
fwre2    jsr     OS_FCLOSE
fwre3    ldx     #s_wfail
        bra     fwre4
fwre     cmpx    #OSROM          ; (TangOS's messages are in its ROM:
        blo     fwre3           ;   anything else is not one)
        cmpx    #$F000
        bhs     fwre3
fwre4    stx     dk_msg
        lda     #5
        sta     dk_err
        orcc    #1
        puls    d,x,y,u,pc

s_wfail fcc     "Could not write it: is the card full?"
        fcb     13,0

; fkill: the file named at X deleted (no matter if it is not there)
fkill   pshs    d,x,y,u
        clr     dk_new
        jsr     mkpath
        ldx     #PATH
        jsr     OS_FDELETE
        andcc   #$FE
        puls    d,x,y,u,pc

; mkdirs: the ledger's folder made if it is not there, and every folder on
; the way to it (and the backup's, when that is the one written)
mkdirs  pshs    d,x,y,u
        ldx     #dirpath
        bsr     mkdirp
        ldx     curdir
        cmpx    #dirpath
        beq     mkd9
        bsr     mkdirp
mkd9    puls    d,x,y,u,pc
; mkdirp: each folder of the path at X made, from the top (those there
; already are left as they are)
mkdirp  pshs    x
        leau    1,x             ; (a / at the start is the root)
mkp1    lda     ,u
        beq     mkp3
        cmpa    #'/'
        bne     mkp2
        clr     ,u              ; the path up to here
        ldx     ,s
        pshs    u
        jsr     OS_MKDIR
        puls    u
        lda     #'/'
        sta     ,u
mkp2    leau    1,u
        bra     mkp1
mkp3    ldx     ,s              ; and the whole of it
        jsr     OS_MKDIR
        puls    x,pc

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

; loadall: the whole ledger from its folder
loadall ldx     #dirpath
        stx     curdir
; ldbody: the ledger read from the folder curdir (loadall, and a restore
; from a backup).  ydrv: 0 for each year there is a file of, $FF if none.
ldbody  jsr     defcats         ; the categories
        lda     #XB_SCR
        sta     fdst
        clr     fdst+1
        clr     fdst+2
        ldx     #s_fcat
        jsr     fread
        bcs     la2
        ldd     FHDR
        cmpd    #$4643          ; "FC"
        bne     la2b
        lda     #XB_SCR         ; to CATS
        ldx     #0
        jsr     xset
        ldx     #CATS
la1a    jsr     xrda
        sta     ,x+
        cmpx    #CATS+CATLEN*MAXCAT
        blo     la1a
        ldd     FHDR+4
        std     workdate
        clr     catdirty
        bra     la3
la2     tst     dk_err          ; not there: a new ledger
        beq     la3
la2b    lda     #1
        sta     loaderr
la3     ldd     #0              ; the payees
        std     npay
        lda     #XB_PAY
        sta     fdst
        clr     fdst+1
        clr     fdst+2
        ldx     #s_fpay
        jsr     fread
        bcs     la4
        ldd     FHDR
        cmpd    #$4650          ; "FP"
        bne     la4b
        ldd     FHDR+3
        cmpd    #MAXPAY
        bhi     la4b
        std     npay
        bra     la5
la4     tst     dk_err
        beq     la5
la4b    lda     #1
        sta     loaderr
la5     ldd     #0              ; every year, in order
        std     nrec
        clr     la_y
la6     lda     la_y
        ldx     #ydrv
        ldb     #$FF
        stb     a,x
        jsr     yname
        ldd     nrec            ; to the end of what is loaded
        ldx     #fdst
        jsr     recaddr
        ldx     #FNAME
        jsr     fread
        bcs     la8
        lda     la_y
        ldx     #ydrv
        clr     a,x
        ldd     FHDR
        cmpd    #$4659          ; "FY"
        bne     la8b
        ldd     FHDR+4          ; the count, checked against the length
        addd    nrec
        cmpd    #MAXREC
        bhi     la8b
        ldd     FHDR+4
        ldx     #ycnt3
        jsr     recaddr
        ldd     ycnt3+1
        addd    #HDRLEN
        cmpd    fsize+1
        bne     la8b
        ldd     fsum            ; the checksum (fread kept it)
        cmpd    FHDR+6
        beq     la7
        lda     #1
        sta     loaderr
la7     ldd     nrec
        addd    FHDR+4
        std     nrec
        bra     la9
la8     tst     dk_err
        beq     la9
la8b    lda     #1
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
xs3     jsr     xrdb
        clra
        addd    xs_s
        std     xs_s
        bra     xs1
xs9     ldd     xs_s
        puls    x,y,pc

; saveall: everything changed written back.  Carry set if something could
; not be (dk_err says why); what was written is no longer marked.
; With bkmode set it is a BACKUP instead: every file written, into the
; backup's folder, and nothing marked as saved (backup.asm).
saveall pshs    d,x,y,u
        clr     sv_bad
        ldx     #dirpath
        tst     bkmode
        beq     sv0
        ldx     #bakpath
sv0     stx     curdir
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
        lda     #XB_SCR
        ldx     #0
        jsr     xset
        ldx     #CATS
sv1     lda     ,x+
        jsr     xwra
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
        jsr     fwrite
        bcs     svbad2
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
        jsr     fwrite
        bcs     svbad3
        tst     bkmode
        bne     sv3
        clr     paydirty
sv3     clr     sv_y            ; the years
sv4     lda     sv_y
        tst     bkmode
        bne     sv4b
        ldx     #ydirty
        tst     a,x
        lbeq    sv9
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
        lbeq    sv9
        ldx     #FNAME
        jsr     fkill
        lbra    sv9
sv4c    ldx     #ydrv
        lda     sv_y
        ldb     a,x
        bmi     sv8
        ldx     #FNAME
        jsr     fkill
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
        ldx     #FNAME
        jsr     fwrite
        bcs     svbad
        tst     bkmode
        bne     sv9
        ldx     #ydrv
        lda     sv_y
        clr     a,x
sv8     tst     bkmode
        bne     sv9
        ldx     #ydirty
        lda     sv_y
        clr     a,x
sv9     inc     sv_y
        lda     sv_y
        cmpa    #128
        lblo    sv4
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
        ldx     #dirpath
        stx     curdir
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
svbad2  lda     dk_err
        sta     sv_bad
        lbra    sv2
svbad3  lda     dk_err
        sta     sv_bad
        lbra    sv3

; hdrclr: the 16 bytes at X cleared
hdrclr  pshs    b,x
        ldb     #HDRLEN
hc1     clr     ,x+
        decb
        bne     hc1
        puls    b,x,pc
