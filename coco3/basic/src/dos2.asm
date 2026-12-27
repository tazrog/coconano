; ---------------------------------------------------------------------------
; dos2.asm -- the rest of Disk BASIC: random files (OPEN "R", FIELD, LSET,
; RSET, GET #, PUT #, CVN, MKN$, LOC, LOF), BACKUP, DSKI$, DSKO$, DOS,
; FILES
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; A random file is a run of records, each the record length (256 unless
; OPEN gives one, up to 256), record r at byte (r-1) x the length.  Its
; record buffer comes from a 256-byte pool at $0D00 (Disk BASIC's FILES
; 2,256); FIELD points string variables into it, LSET and RSET fill them,
; PUT writes it to a record and GET reads one into it.  As Disk BASIC has
; them: LOC is the record the next GET or PUT without a number takes (1 to
; begin with), LOF the last record there is, a GET past it is ?IE, and a
; record in a gap never written holds what the disk held.
RPOOL   equ     $0D00
RPOOLN  equ     256
FC_RLEN equ     FC_END                  ; a random file's record length (2)
FC_RBUF equ     FC_COL                  ; ... its record buffer (2)
FC_REC  equ     FC_LSB                  ; ... the next record (2)
ERR_OB  equ     58                      ; out of buffer space
ERR_BR  equ     54                      ; bad record number
ERR_FO  equ     68                      ; field overflow
ERR_SE  equ     70                      ; set to a string not fielded
ERR_IE  equ     46                      ; input past the end
R.OFS   equ     $0C90                   ; a record's byte offset (3)
R.LEFT  equ     $0C93                   ; ... the bytes of it still to go (2)
R.END   equ     $0C95                   ; ... where it ends (3)
R.SIZ   equ     $0C98                   ; the file's size (3)
R.GR    equ     $0C9B                   ; granules to step over
R.SEC   equ     $0C9C                   ; the sector in the granule
R.TS    equ     $0C9E                   ; the sector in the buffer: track, sector
R.LB    equ     $0CA0                   ; the last sector's bytes (2)
R.FLG   equ     $0CA2                   ; 0 GET, 1 PUT

; DOPENR: OPEN "R" (or "D") for the file DNAMBF in the FCB at X, records of
; D bytes: opened if it is there, made if not
DOPENR  stx     DFCB
        pshs    d
        lbsr    ralloc                  ; its record buffer
        pshs    x
        lbsr    DFIND
        lbcc    d_or1
        ldx     DFCB                    ; not there: made, empty
        lda     #1                      ; (a data file; its ASCII flag $FF,
        ldb     #$FF                    ; as Disk BASIC sets it)
        lbsr    DOPENO
        lbra    d_or2
d_or1   ldu     DFCB                    ; there: its entry
        lda     13,x
        sta     FC_FGR,u
        lda     DNAMDV
        sta     FC_DRV,u
        lda     DFOUND
        sta     FC_DSEC,u
        lda     DFOFF
        sta     FC_DOFF,u
d_or2   ldu     DFCB
        puls    x                       ; (set now: DOPENO clears these)
        stx     FC_RBUF,u
        puls    d
        std     FC_RLEN,u
        lda     #3
        sta     FC_MODE,u
        ldd     #1
        std     FC_REC,u
        rts
; ralloc: X a record buffer of D bytes from the pool: at its start, or
; after the other random file's.  ?OB if it does not fit.
ralloc  pshs    d
        ldx     #RPOOL
        ldu     #FCB1                   ; the other open random file
        cmpu    DFCB
        lbne    d_ra1
        ldu     #FCB2
d_ra1   lda     FC_MODE,u
        cmpa    #3
        lbne    d_ra2
        ldd     FC_RBUF,u               ; it is at the start: after it
        cmpd    #RPOOL
        lbne    d_ra2
        addd    FC_RLEN,u
        tfr     d,x
d_ra2   tfr     x,d
        addd    ,s
        cmpd    #RPOOL+RPOOLN
        lbhi    d_raob
        ldd     FC_RLEN,u               ; (overlapping the other one?)
        lda     FC_MODE,u
        cmpa    #3
        lbne    d_ra9
        cmpx    FC_RBUF,u
        lbhs    d_ra9
        tfr     x,d
        addd    ,s
        cmpd    FC_RBUF,u
        lbhi    d_raob
d_ra9   puls    d,pc
d_raob  ldb     #ERR_OB
        jmp     ERROR

; rfcb: the random file #n at CHARAD: X and DFCB its FCB.  ?FM if it is
; not open for random access
rfcb    jsr     GETCCH
        cmpa    #'#'
        lbne    d_rf1
        jsr     GETNCH
d_rf1   jsr     FRMNUM
        jsr     INTA0
        jsr     DFCBN
        lbcs    BNERR
        stx     DFCB
        lda     FC_MODE,x
        cmpa    #3
        lbne    FMERR
        rts
BNERR   ldb     #ERR_DN                 ; ?DN: no such file number
        jmp     ERROR

; --- FIELD #n, length AS name$ [, length AS name$ ...] --------------------------------
FIELD   lbsr    rfcb
        clra
        clrb
        pshs    d                       ; the place in the record
d_fl1   jsr     GETCCH
        cmpa    #','
        lbne    d_fl9
        jsr     GETNCH
        jsr     GETBYT                  ; the length
        clra
        pshs    d
        addd    2,s
        ldx     DFCB
        cmpd    FC_RLEN,x
        lbhi    d_flfo
        std     2,s
        jsr     GETCCH                  ; AS ($FF $A7)
        cmpa    #$FF
        lbne    SNERR
        jsr     GETNCH
        cmpa    #$A7
        lbne    SNERR
        jsr     GETNCH
        jsr     PTRGET
        jsr     CHKSTR
        puls    d                       ; its length
        stb     ,x
        clr     1,x
        clr     4,x
        ldu     DFCB
        ldd     ,s                      ; its place: the end less the length
        subb    ,x
        sbca    #0
        addd    FC_RBUF,u
        std     2,x
        lbra    d_fl1
d_fl9   puls    d,pc
d_flfo  ldb     #ERR_FO
        jmp     ERROR

; --- LSET / RSET name$ = string: into a fielded string, padded with spaces ----------
LSET    clra
        fcb     $8C
RSET    lda     #1
        pshs    a
        jsr     PTRGET
        jsr     CHKSTR
        ldd     2,x                     ; fielded: in the pool
        cmpd    #RPOOL
        lblo    d_lsse
        cmpd    #RPOOL+RPOOLN
        lbhs    d_lsse
        pshs    x
        lda     #TOKEQ
        jsr     SYNCHR
        jsr     FRMSTR
        jsr     FRESTR                  ; B characters at X
        puls    u                       ; the field's descriptor
        lda     ,u                      ; its length
        pshs    a,b
        ldu     2,u                     ; and place
        cmpb    ,s                      ; longer than the field: cut
        lbls    d_ls1
        ldb     ,s
        stb     1,s
d_ls1   tst     2,s                     ; RSET: the spaces first
        lbeq    d_ls2
        lbsr    d_lspad
d_ls2   ldb     1,s                     ; the characters
        lbeq    d_ls3
d_ls2a  lda     ,x+
        sta     ,u+
        decb
        lbne    d_ls2a
d_ls3   tst     2,s                     ; LSET: the spaces after
        lbne    d_ls9
        lbsr    d_lspad
d_ls9   leas    3,s
        rts
d_lspad ldb     2+0,s                   ; (the field's length - the string's)
        subb    2+1,s
        lbeq    d_lsp9
        lda     #' '
d_lsp1  sta     ,u+
        decb
        lbne    d_lsp1
d_lsp9  rts
d_lsse  ldb     #ERR_SE
        jmp     ERROR

; --- GET #n[,record] / PUT #n[,record] (from GET and PUT on a "#") ----------------
RGET    clra
        fcb     $8C
RPUT    lda     #1
        sta     R.FLG
        lbsr    rfcb
        ldd     FC_REC,x                ; the record: the next, or given
        pshs    d
        jsr     GETCCH
        cmpa    #','
        lbne    d_rg1
        jsr     GETNCH
        jsr     GETUIN
        std     ,s
d_rg1   puls    d
        cmpd    #0
        lbeq    d_rgbr
        ldx     DFCB
        addd    #1
        std     FC_REC,x
        subd    #2                      ; its offset: (record - 1) x length
        pshs    d
        lda     1,s
        ldb     FC_RLEN+1,x
        mul
        std     R.OFS+1
        clr     R.OFS
        lda     ,s
        ldb     FC_RLEN+1,x
        mul
        addb    R.OFS+1
        adca    #0
        stb     R.OFS+1
        sta     R.OFS
        tst     FC_RLEN,x               ; (a length of 256: the record x 256)
        lbeq    d_rg2
        ldd     ,s
        std     R.OFS
        clr     R.OFS+2
d_rg2   leas    2,s
        lbsr    d_rend                  ; where it ends
        tst     R.FLG                   ; GET: is it all in the file?
        lbne    d_rg3
        lbsr    d_rcmp
        lbhi    d_rgie
d_rg3   ldx     DFCB
        ldd     FC_RLEN,x
        std     R.LEFT
        ldu     FC_RBUF,x
d_rg4   ldd     R.OFS                   ; the sector it is in, read
        pshs    u
        lbsr    d_rsec
        puls    u
        ldx     DFCB
        leax    FC_BUF,x
        ldb     R.OFS+2                 ; the place in it
        abx
        negb                            ; the bytes left in this sector
        clra
        tstb
        lbne    d_rg5
        inca                            ; (256)
d_rg5   cmpd    R.LEFT
        lbls    d_rg6
        ldd     R.LEFT
d_rg6   pshs    d
        tfr     d,y
d_rg7   tst     R.FLG
        lbne    d_rg8
        lda     ,x+                     ; GET: the file's to the buffer
        sta     ,u+
        lbra    d_rg8a
d_rg8   lda     ,u+                     ; PUT: the buffer's to the file
        sta     ,x+
d_rg8a  leay    -1,y
        lbne    d_rg7
        tst     R.FLG                   ; PUT: the sector back
        lbeq    d_rg8b
        lbsr    d_rwsec
d_rg8b  ldd     ,s                      ; on through the record
        addd    R.OFS+1
        std     R.OFS+1
        lda     R.OFS
        adca    #0
        sta     R.OFS
        ldd     R.LEFT
        subd    ,s++
        std     R.LEFT
        lbne    d_rg4
        tst     R.FLG                   ; PUT: the file at least this long
        lbne    d_rgrow
        rts
d_rgbr  ldb     #ERR_BR
        jmp     ERROR
d_rgie  ldb     #ERR_IE
        jmp     ERROR

; d_rend: R.END = R.OFS + the record length
d_rend  ldx     DFCB
        ldd     R.OFS+1
        addd    FC_RLEN,x
        std     R.END+1
        lda     R.OFS
        adca    #0
        sta     R.END
        rts
; d_rcmp: R.END against the file's size: the flags as CMP leaves them
d_rcmp  lbsr    d_fsize
        lda     R.END
        cmpa    R.SIZ
        lbne    d_rc9
        ldd     R.END+1
        cmpd    R.SIZ+1
d_rc9   rts
; d_fsize: R.SIZ the file's size: the sectors of its granules, the last
; granule's count, the last sector's bytes from its entry.  X kept.
d_fsize pshs    x
        ldx     DFCB
        lda     FC_DRV,x
        sta     DCDRV
        jsr     DGETFAT
        ldu     #FATBUF
        clra
        clrb
        std     R.SIZ                   ; (counting sectors in R.SIZ, R.SIZ+1)
        lda     FC_FGR,x
d_fs1   ldb     a,u
        cmpb    #$C0
        lbhs    d_fs2
        pshs    b
        ldd     R.SIZ
        addd    #9
        std     R.SIZ
        puls    a
        lbra    d_fs1
d_fs2   clr     R.SIZ+2
        andb    #$0F                    ; the last granule's sectors
        lbeq    d_fs9
        decb                            ; all but the last of them whole
        clra
        addd    R.SIZ
        std     R.SIZ                   ; (sectors x 256: as the top bytes)
        lda     FC_DSEC,x               ; and the last sector's bytes
        sta     DFOUND
        ldb     FC_DOFF,x
        lbsr    DDIRSEC
        ldd     14,x
        addd    R.SIZ+1
        std     R.SIZ+1
        lda     R.SIZ
        adca    #0
        sta     R.SIZ
d_fs9   puls    x,pc

; d_rsec: the file's sector D (its number from the first) into the FCB's
; buffer; for a PUT, granules are made and linked on to reach it
d_rsec  pshs    d
        ldx     DFCB
        lda     FC_DRV,x
        sta     DCDRV
        jsr     DGETFAT
        ldd     ,s                      ; the granule: the sector / 9
        clr     R.GR
d_rse1  cmpd    #9
        lblo    d_rse2
        subd    #9
        inc     R.GR
        lbra    d_rse1
d_rse2  stb     R.SEC                   ; the sector in it
        ldu     #FATBUF
        lda     FC_FGR,x
d_rse3  tst     R.GR
        lbeq    d_rse5
        ldb     a,u                     ; the next granule
        cmpb    #$C0
        lblo    d_rse4
        pshs    a                       ; none: a new one, linked on (only a
        jsr     DALLOC                  ; PUT comes here: a GET was checked)
        tfr     a,b
        puls    a
        stb     a,u
        jsr     DPUTFAT
d_rse4  tfr     b,a
        dec     R.GR
        lbra    d_rse3
d_rse5  jsr     DGRAN
        addb    R.SEC
        std     R.TS
        ldx     DFCB
        leax    FC_BUF,x
        jsr     DREAD
        puls    d,pc
; d_rwsec: the FCB's buffer back to its sector
d_rwsec pshs    d,x
        ldd     R.TS
        ldx     DFCB
        leax    FC_BUF,x
        jsr     DWRITE
        puls    d,x,pc
; d_rgrow: after a PUT: the file made as long as the record's end, if it
; was shorter -- its last granule's sector count and last sector's bytes
d_rgrow lbsr    d_rcmp
        lbls    d_rgr9
        ldd     R.END                   ; sectors: the end / 256, rounded up
        tst     R.END+2
        lbeq    d_rgr1
        addd    #1
d_rgr1  pshs    d
        ldb     R.END+2                 ; the last one's bytes: 1-256
        clra
        tstb
        lbne    d_rgr2
        inca
d_rgr2  std     R.LB
        puls    d                       ; the last granule's sectors:
        subd    #1                      ; ((sectors - 1) mod 9) + 1
d_rgr3  cmpd    #9
        lblo    d_rgr4
        subd    #9
        lbra    d_rgr3
d_rgr4  incb
        orb     #$C0
        pshs    b
        ldx     DFCB                    ; into the FAT, at the last granule
        lda     FC_DRV,x
        sta     DCDRV
        jsr     DGETFAT
        ldu     #FATBUF
        lda     FC_FGR,x
d_rgr5  ldb     a,u
        cmpb    #$C0
        lbhs    d_rgr6
        tfr     b,a
        lbra    d_rgr5
d_rgr6  puls    b
        stb     a,u
        jsr     DPUTFAT
        lda     FC_DSEC,x               ; and the bytes, into its entry
        sta     DFOUND
        ldb     FC_DOFF,x
        lbsr    DDIRSEC
        ldd     R.LB
        std     14,x
        lbsr    DDIRPUT
d_rgr9  rts

; --- LOC(n) / LOF(n); CVN(s$) / MKN$(n) ----------------------------------------------
; For a random file LOC is the next record, LOF the last there is; for a
; sequential one, sectors.
LOC     lbsr    d_fnf
        ldb     FC_MODE,x
        cmpb    #3
        lbne    d_lc1
        ldd     FC_REC,x
        lbra    d_lc9
d_lc1   clra
        ldb     FC_SEC,x
d_lc9   jmp     GIVUBF
LOF     lbsr    d_fnf
        lbsr    d_fsize                 ; the size / the record length
        clr     FPA0                    ; (the 24 bits, a 32-bit whole number)
        ldd     R.SIZ
        std     FPA0+1
        lda     R.SIZ+2
        sta     FPA0+3
        lda     #$A0
        sta     FP0EXP
        clr     FP0SGN
        clr     FPSBYT
        jsr     NORM
        jsr     FA0TA1                  ; FPA1 the size
        ldx     DFCB
        ldd     #256
        lda     FC_MODE,x
        cmpa    #3
        lbne    d_lf1
        ldd     FC_RLEN,x
d_lf1   jsr     GIVUBF
        jsr     FDIV
        jmp     FINT
; d_fnf: (n) a file: X and DFCB its FCB, open
d_fnf   jsr     FNARG
        jsr     INTA0
        jsr     DFCBN
        lbcs    BNERR
        stx     DFCB
        tst     FC_MODE,x
        lbeq    d_fnno
        rts
d_fnno  ldb     #44                     ; ?NO
        jmp     ERROR
CVN     jsr     FNARG0
        jsr     FRESTR                  ; five bytes: a packed number
        cmpb    #5
        lblo    FCERR
        clr     VALTYP
        jmp     LDFPA0
MKN     jsr     FNARG
        ldb     #5
        jsr     STRALC
        pshs    x
        jsr     STFPA0
        puls    x
        ldb     #5
        jmp     MAKTMP
; FNARG0: (string)
FNARG0  jsr     CKLPAR
        jsr     FRMSTR
        jmp     CKRPAR

; --- DSKI$ drive,track,sector,a$,b$ / DSKO$ drive,track,sector,a$,b$ -------------------
; A sector as two strings of 128: read into a$ and b$, or written from them
DSKI    lbsr    d_dkts                  ; drive, track, sector
        ldx     #DBUF0
        jsr     DREAD
        ldx     #DBUF0
        lbsr    d_dih
        ldx     #DBUF0+128
d_dih   pshs    x                       ; ,a$: the 128 bytes at X
        jsr     CKCOMA
        jsr     PTRGET
        jsr     CHKSTR
        pshs    x
        ldb     #128
        jsr     STRALC
        pshs    x
        tfr     x,u
        ldx     4,s
        ldb     #128
d_dih1  lda     ,x+
        sta     ,u+
        decb
        lbne    d_dih1
        puls    x
        ldb     #128
        jsr     MAKTMP
        puls    x
        jsr     LETSTR
        puls    x,pc
DSKO    lbsr    d_dkts
        pshs    d
        ldx     #DBUF0
        lbsr    d_doh
        ldx     #DBUF0+128
        lbsr    d_doh
        puls    d
        ldx     #DBUF0
        jmp     DWRITE
d_doh   pshs    x                       ; ,a$: up to 128 of it into X, NULs
        jsr     CKCOMA                  ; after
        jsr     FRMSTR
        jsr     FRESTR
        ldu     ,s
        lda     #128
d_doh1  tstb
        lbeq    d_doh2
        pshs    a
        lda     ,x+
        sta     ,u+
        puls    a
        decb
        lbra    d_doh3
d_doh2  clr     ,u+
d_doh3  deca
        lbne    d_doh1
        puls    x,pc
d_dkts  jsr     GETBYT                  ; drive
        cmpb    #7
        lbhi    FCERR
        stb     DCDRV
        jsr     COMBYT                  ; track
        cmpb    #34
        lbhi    FCERR
        pshs    b
        jsr     COMBYT                  ; sector
        tstb
        lbeq    FCERR
        cmpb    #18
        lbhi    FCERR
        puls    a
        rts

; --- BACKUP from [TO to] -------------------------------------------------------------
; Every sector of the disk in drive "from" onto the one in "to".  With one
; drive (or "to" left out), the disks are changed between tracks: the
; machine asks for each one.
DBACKUP jsr     GETBYT
        cmpb    #7
        lbhi    FCERR
        stb     G.TMP
        stb     G.TMP+1
        jsr     GETCCH
        cmpa    #TOKTO
        lbne    d_bk1
        jsr     GETNCH
        jsr     GETBYT
        cmpb    #7
        lbhi    FCERR
        stb     G.TMP+1
d_bk1   clr     G.TMP+2                 ; the track
d_bk2   lda     G.TMP
        cmpa    G.TMP+1
        lbne    d_bk3
        ldx     #d_bksrc                ; one drive: the source disk, please
        lbsr    d_bkask
d_bk3   lda     G.TMP                   ; the track into memory: above the
        sta     DCDRV                   ; arrays, if there is room
        lbsr    d_bkbuf
        ldb     #1
d_bk4   lda     G.TMP+2
        jsr     DREAD
        leax    256,x
        incb
        cmpb    #18
        lbls    d_bk4
        lda     G.TMP
        cmpa    G.TMP+1
        lbne    d_bk5
        ldx     #d_bkdst
        lbsr    d_bkask
d_bk5   lda     G.TMP+1                 ; and out
        sta     DCDRV
        lbsr    d_bkbuf
        ldb     #1
d_bk6   lda     G.TMP+2
        jsr     DWRITE
        leax    256,x
        incb
        cmpb    #18
        lbls    d_bk6
        inc     G.TMP+2
        lda     G.TMP+2
        cmpa    #35
        lblo    d_bk2
        rts
d_bkbuf ldx     ARYEND                  ; X the track's buffer: 18 x 256
        tfr     x,d
        addd    #18*256+64
        lbcs    OMERR
        pshs    d
        cmps    ,s++
        lbls    OMERR
        rts
d_bkask jsr     STROUT                  ; the message, then ENTER
d_bka1  jsr     [$A000]
        lbeq    d_bka1
        cmpa    #3
        lbeq    STOP
        cmpa    #13
        lbne    d_bka1
        jmp     PRCR
d_bksrc fcc     "INSERT SOURCE DISKETTE AND"
        fcb     13
        fcc     "PRESS 'ENTER'"
        fcb     0
d_bkdst fcc     "INSERT DESTINATION DISKETTE AND"
        fcb     13
        fcc     "PRESS 'ENTER'"
        fcb     0

; --- DOS [n]: boot from the disk in drive n, 0 if none given ---------------------------
; Track 34 into $2600; if it starts "OS" it runs from $2602 (OS-9's boot).
; On a FujiNet's drive, 4-7, a disk with no such track starts from its
; AUTOEXEC.BAS instead, with that drive made DRIVE's, as HDB-DOS does it:
; DOS 4 is FujiNet's CONFIG when nothing is mounted in the first slot.
DOS     clr     DCDRV
        jsr     GETCCH
        lbeq    d_ds0
        jsr     GETBYT
        cmpb    #7
        lbhi    FCERR
        stb     DCDRV
d_ds0
        ldx     #$2600
        ldb     #1
d_ds1   lda     #34
        jsr     DREAD
        leax    256,x
        incb
        cmpb    #18
        lbls    d_ds1
        ldd     $2600
        cmpd    #$4F53                  ; "OS"
        lbne    d_dsno
        jmp     DWBOOT                  ; $2602 (dw.asm)
d_dsno  jmp     DWAUTO                  ; (dw.asm)

; --- FILES n[,size] ----------------------------------------------------
; Two files, and a pool of 256 for their records, are what there are:
; FILES asks for no more than that.
FILES   jsr     GETBYT
        cmpb    #2
        lbhi    FCERR
        jsr     GETCCH
        cmpa    #','
        lbne    d_fi9
        jsr     GETNCH
        jsr     GETUIN
        cmpd    #RPOOLN
        lbhi    OMERR
d_fi9   rts
