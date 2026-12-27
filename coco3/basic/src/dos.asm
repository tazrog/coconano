; ---------------------------------------------------------------------------
; nanodos.asm -- NANO DOS 1.0, COCO2 NANO BASIC's disk ROM (8 KB at $C000)
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; COCO2 NANO BASIC cannot run Tandy's Disk Extended Color BASIC: that calls
; 145 places inside Microsoft's ROMs.  This is its own disk system instead,
; written for it, that reads and writes the same RS-DOS disks.  It loads
; from /ROMS in Disk BASIC's place and plugs in the way Disk BASIC does: the
; third command table ($0134) for its keywords, the RAM hooks for files #1
; and #2 on the BASIC's OPEN, PRINT #, INPUT #, CLOSE and EOF.  Keywords are
; numbered as Disk BASIC's, so a program saved by it lists the same here.
;
; It is assembled against one build of the BASIC (../build/nbsyms.asm, from
; tools/nbsyms.py), calling into it by address, and checks at start-up that
; the BASIC in the machine is that build: a mismatched pair says so instead
; of crashing.
;
; The disk: 35 tracks of 18 sectors of 256 bytes.  Track 17 holds the FAT
; (sector 2: a byte for each of the 68 granules -- $FF free, $C0+n the last
; granule of a file with n sectors used, else the next granule) and the
; directory (sectors 3-11: 32-byte entries, first byte 0 deleted, $FF never
; used; name 8, extension 3, type, ASCII flag, first granule, bytes used in
; the last sector 2).  A granule is half a track, 9 sectors; granule g is
; track g/2 (one more from track 17 up), sectors 1-9 or 10-18.
; File layouts, as Disk BASIC writes them: a program is $FF, its length (2),
; then the program; an ASCII one is its listing; machine code is blocks of
; 0, length (2), address (2), the bytes, ending $FF, 0, 0, the run address.
;
; The controller is a WD1793 at $FF48-$FF4B with the drive latch at $FF40,
; worked here by polling DRQ and BUSY with halt disabled: no HALT, no NMI.
; ---------------------------------------------------------------------------


; --- the hardware -------------------------------------------------------------------
DSKREG  equ     $FF40                   ; drive select, motor, density, halt
FDCCMD  equ     $FF48                   ; command / status
FDCTRK  equ     $FF49
FDCSEC  equ     $FF4A
FDCDAT  equ     $FF4B

; --- direct page: DSKCON's, where Disk BASIC keeps them -------------------------------
DCOPC   equ     $EA                     ; 2 read, 3 write
DCDRV   equ     $EB
DCTRK   equ     $EC
DSEC    equ     $ED
DCBPT   equ     $EE                     ; the 256-byte buffer
DCSTA   equ     $F0                     ; the last status
DEFDRV  equ     $F1                     ; DRIVE's default
DFCB    equ     $F2                     ; the file being worked on (2)
DTMP    equ     $F4                     ; scratch (4)
DTRY    equ     $F8                     ; DSKCON's tries left

; --- RAM, $0600-$0DFF (the graphics pages and the program start above it) ------------
DBUF0   equ     $0600                   ; directory and general sector buffer
FATBUF  equ     $0700                   ; a drive's FAT sector
FATDRV  equ     $0800                   ; which drive FATBUF holds, $FF none
DNAMBF  equ     $0801                   ; a file's name (8) and extension (3)
DNAMDV  equ     $080C                   ; ... and drive
DFOUND  equ     $080D                   ; DFIND: the entry's sector, and offset
DFOFF   equ     $080E
DFREES  equ     $080F                   ; ... the first free entry's (0: none)
DFREEO  equ     $0810
DOLDNM  equ     $0811                   ; RENAME: the old name (12)
DNEWNM  equ     $081D                   ; ... and the new (12)
DFIDX   equ     $0829                   ; DFIND: the entry it is at, 0-71
DCIDX   equ     $082A                   ; COPY: the source entry it is at
DCNT    equ     $082B                   ; COPY, KILL: files done; DIR: lines
DCTYP   equ     $082C                   ; COPY: the type and ASCII flag (2)
DWILD   equ     $082E                   ; DFNAMW: 1 "*" "?" allowed, 2 an empty
                                        ; name too; bit 7 set if one was used
DSHOW   equ     $082F                   ; COPY, KILL: name each file (bit 7)
DCSRC   equ     $0C78                   ; COPY: the source's name and drive (12)
DOSTOP  equ     $0E00                   ; the end of NANO DOS's RAM, and where
                                        ; the graphics pages start, as in Disk
                                        ; BASIC: the SAM shows a screen only
                                        ; from a multiple of 512 bytes
        ifne    DOSTOP&$1FF
        error   "the graphics pages must start on a 512-byte boundary"
        endc

; a file control block: 16 bytes, then its sector buffer
FC_MODE equ     0                       ; 0 closed, 1 input, 2 output
FC_DRV  equ     1
FC_DSEC equ     2                       ; its directory entry: sector, offset
FC_DOFF equ     3
FC_FGR  equ     4                       ; first granule
FC_CGR  equ     5                       ; the granule it is in
FC_SEC  equ     6                       ; the sector in that granule, 0-8
FC_PTR  equ     7                       ; the next byte in the buffer (2)
FC_END  equ     9                       ; input: the bytes in the buffer (2)
FC_LAST equ     11                      ; input: the buffer is the last sector
FC_COL  equ     12                      ; output: the column, for PRINT
FC_FULL equ     13                      ; output: 256 bytes not yet written
FC_TYPE equ     14                      ; the file type and ASCII flag
FC_ASC  equ     15
FC_LSB  equ     16                      ; input: the last sector's bytes (2)
FC_BUF  equ     18
FCBSIZ  equ     18+256
FCB0    equ     $0830                   ; the system's: LOAD, SAVE, LOADM...
FCB1    equ     FCB0+FCBSIZ             ; #1
FCB2    equ     FCB1+FCBSIZ             ; #2
FCB3    equ     FCB2+FCBSIZ             ; COPY's second  (ends $0C78)
SYSDEV  equ     15                      ; FCB0's device number

; Disk BASIC's error numbers, after the BASIC's own
ERR_DF  equ     56                      ; disk full
ERR_WP  equ     60                      ; write protected
ERR_FN  equ     62                      ; bad file name
ERR_AE  equ     66                      ; already exists
ERR_NE  equ     52                      ; (the BASIC's) not found
ERR_DN  equ     38                      ; (the BASIC's) bad device number

; --- start-up --------------------------------------------------------------------------
DOSINI
d_st2     ; RAM: NANO DOS's, then the graphics pages, then the program
        ldx     #DBUF0
d_st3     clr     ,x+
        cmpx    #DOSTOP
        blo     d_st3
        lda     #$FF
        sta     FATDRV
        clr     DEFDRV
        lda     #DOSTOP/256
        sta     <GRPRAM
        ; the keywords, in the third command table
        ldx     #COMVE3
        ldu     #d_stbimg
        ldb     #10
d_st4     lda     ,u+
        sta     ,x+
        decb
        bne     d_st4
        ; the hooks
        ldu     #d_hooks
d_st5     ldx     ,u++                    ; the RAM hook
        beq     d_st6
        lda     #$7E                    ; JMP
        sta     ,x+
        ldd     ,u++
        std     ,x
        bra     d_st5
d_st6     rts

d_stbimg  fcb     20                      ; statements $CE-$E1
        fdb     d_stmtab,d_stmdsp
        fcb     6                       ; functions $A2-$A7
        fdb     d_funtab,d_fundsp

d_hooks   fdb     RVEC0,d_hopen
        fdb     RVEC1,d_hdevs
        fdb     RVEC2,d_hprm
        fdb     RVEC3,d_hout
        fdb     RVEC4,d_hin
        fdb     RVEC7,d_hclose
        fdb     RVEC14,d_heof
        fdb     RVEC16,d_herr
        fdb     RVEC18,d_hrun
        fdb     RVEC23,d_hcrun
        fdb     0

; --- keywords: Disk BASIC's, in its order ----------------------------------------------
d_stmtab  fcs     "DIR"
        fcs     "DRIVE"
        fcs     "FIELD"
        fcs     "FILES"
        fcs     "KILL"
        fcs     "LOAD"
        fcs     "LSET"
        fcs     "MERGE"
        fcs     "RENAME"
        fcs     "RSET"
        fcs     "SAVE"
        fcs     "WRITE"
        fcs     "VERIFY"
        fcs     "UNLOAD"
        fcs     "DSKINI"
        fcs     "BACKUP"
        fcs     "COPY"
        fcs     "DSKI$"
        fcs     "DSKO$"
        fcs     "DOS"
d_funtab  fcs     "CVN"
        fcs     "FREE"
        fcs     "LOC"
        fcs     "LOF"
        fcs     "MKN$"
        fcs     "AS"
d_stmjmp  fdb     DIR,DRIVE,FIELD,FILES,KILL,LOAD,LSET,MERGE,RENAME,RSET
        fdb     SAVE,WRITE,VERIFY,UNLOAD,DSKINI,DBACKUP,COPY,DSKI,DSKO,DOS
d_funjmp  fdb     CVN,FREE,LOC,LOF,MKN,d_notyet

; stmdsp: A the token ($CE-), CHARAD on it; into the statement on the next
; character, as the BASIC's own are.  fundsp: B = (token - $80) x 2.
d_stmdsp  cmpa    #$CE+20
        lbhs    SUPDSP                  ; the CoCo 3's
        suba    #$CE
        lsla
        ldx     #d_stmjmp
        ldx     a,x
        pshs    x
        jmp     GETNCH
d_fundsp  cmpb    #2*($A8-$80)
        lbhs    SUPFDS                  ; the CoCo 3's
        subb    #2*($A2-$80)
        ldx     #d_funjmp
        jmp     [b,x]
d_notyet  jmp     SNERR

; --- DSKCON: one sector, DCOPC 2 read / 3 write, of DCDRV/DCTRK/DSEC at DCBPT --
; Four tries; then ?IO ERROR, or ?WP ERROR for a protected disk.  All
; registers kept.
DSKCON  pshs    a
        lbsr    DSKIO
        lda     DCSTA
        beq     d_dkok
        bita    #$40
        beq     d_dkio
        ldb     #ERR_WP
        jmp     ERROR
d_dkio    jmp     IOERR
d_dkok    puls    a,pc

; XDSKCN: DSKCON as programs call it, through [$C004]: Disk BASIC's
; operations -- 0 to track 0, 1 nothing, 2 read, 3 write -- with the
; controller's status in DCSTA (0 all well) and no BASIC error.  Every
; register kept.
XDSKCN  pshs    d,x
        lda     DCOPC
        cmpa    #2
        blo     d_xdk1
        lbsr    DWXDSK                  ; DSKIO, the drive as HDB-DOS has it
        puls    d,x,pc
d_xdk1    clr     DCSTA
        tsta
        bne     d_xdk9
        lbsr    DFUJI                   ; a FujiNet drive has no head
        bcc     d_xdk9
        ldb     DCDRV                   ; restore: the head to track 0
        andb    #3
        ldx     #d_drvbit
        lda     b,x
        ora     #$28
        sta     DSKREG
        clr     FDCCMD                  ; (RESTORE, the fastest stepping)
        lbsr    d_dkdly
        lbsr    d_dkwait
        anda    #$80                    ; not ready
        sta     DCSTA
        clr     DSKREG
d_xdk9    puls    d,x,pc

; DSKIO: the transfer, four tries, the status in DCSTA; registers kept
DSKIO   pshs    d,x
        lbsr    DFUJI                   ; the FujiNet's? (dw.asm)
        bcs     d_dkfd
        lbsr    DWIO
        puls    d,x,pc
d_dkfd    lda     #4
        sta     DTRY
d_dk0     ldb     DCDRV
        andb    #3
        ldx     #d_drvbit
        lda     b,x
        ora     #$28                    ; motor on, double density; no halt
        sta     DSKREG
        lda     FDCTRK                  ; on the right track?
        cmpa    DCTRK
        beq     d_dk1
        lda     DCTRK
        sta     FDCDAT
        lda     #$10                    ; seek
        sta     FDCCMD
        bsr     d_dkwait
d_dk1     lda     DSEC
        sta     FDCSEC
        ldx     DCBPT
        clrb                            ; 256 bytes
        lda     DCOPC
        cmpa    #3
        beq     d_dkw
        lda     #$80                    ; read sector
        sta     FDCCMD
        bsr     d_dkdly
d_dkr1    lda     FDCCMD
        bita    #2                      ; DRQ: a byte
        bne     d_dkr2
        bita    #1                      ; still busy: wait
        bne     d_dkr1
        bra     d_dkend                   ; ended early: an error
d_dkr2    lda     FDCDAT
        sta     ,x+
        decb
        bne     d_dkr1
        bra     d_dkend
d_dkw     lda     #$A0                    ; write sector
        sta     FDCCMD
        bsr     d_dkdly
d_dkw1    lda     FDCCMD
        bita    #2
        bne     d_dkw2
        bita    #1
        bne     d_dkw1
        bra     d_dkend
d_dkw2    lda     ,x+
        sta     FDCDAT
        decb
        bne     d_dkw1
d_dkend   bsr     d_dkwait
        anda    #$DC                    ; not ready, protected, RNF, CRC, lost
        sta     DCSTA
        beq     d_dk9
        dec     DTRY
        bne     d_dk0
d_dk9     clr     DSKREG                  ; motor off
        puls    d,x,pc
d_dkwait  lda     FDCCMD                  ; until not busy; A the status
        bita    #1
        bne     d_dkwait
        rts
d_dkdly   lda     #6                      ; the controller takes a moment to
d_dkd1    deca                            ; show BUSY
        bne     d_dkd1
        rts
d_drvbit  fcb     1,2,4,$40

; DREAD / DWRITE: sector B of track A of drive DCDRV, at X
DREAD   pshs    a
        lda     #2
        bra     d_drw
DWRITE  pshs    a
        lda     #3
d_drw     sta     DCOPC
        puls    a
        sta     DCTRK
        stb     DSEC
        stx     DCBPT
        lbra    DSKCON

; --- the FAT -------------------------------------------------------------------------
; DGETFAT: drive DCDRV's FAT into FATBUF.  It is read every time it is
; wanted -- every change goes straight back to the disk (DPUTFAT), so the
; disk is never behind.  DNEXT alone keeps to the copy it has, for a file being
; read; opening one drops it (DOPENI), as the disk may have been changed: on
; the menu, or in a FujiNet's slot.
DGETFAT pshs    d,x
        lda     #17
        ldb     #2
        ldx     #FATBUF
        bsr     DREAD
        lda     DCDRV
        sta     FATDRV
        puls    d,x,pc
DPUTFAT pshs    d,x
        lda     #17
        ldb     #2
        ldx     #FATBUF
        bsr     DWRITE
        puls    d,x,pc

; DGRAN: granule A to its track (A) and first sector (B)
DGRAN   tfr     a,b
        andb    #1
        beq     d_dg1
        ldb     #9
d_dg1     incb
        lsra
        cmpa    #17
        blo     d_dg2
        inca                            ; track 17 is the directory's
d_dg2     rts

; DALLOC: a free granule, marked the last of its file with no sectors yet,
; the FAT written.  A the granule.  Nearest the directory first, as Disk
; BASIC does: 32 upward, then 31 downward.  ?DF if there is none.
DALLOC  pshs    b,x
        ldx     #FATBUF
        lda     #32
d_da1     ldb     a,x
        cmpb    #$FF
        beq     d_da4
        inca
        cmpa    #68
        blo     d_da1
        lda     #31
d_da2     ldb     a,x
        cmpb    #$FF
        beq     d_da4
        deca
        bpl     d_da2
        ldb     #ERR_DF
        jmp     ERROR
d_da4     ldb     #$C0
        stb     a,x
        bsr     DPUTFAT
        puls    b,x,pc

; DFREEC: free the chain from granule A
DFREEC  pshs    d,x
        ldx     #FATBUF
d_df1     ldb     a,x
        pshs    b
        ldb     #$FF
        stb     a,x
        puls    a
        cmpa    #$C0
        blo     d_df1
        puls    d,x,pc

; --- file names ---------------------------------------------------------------------
; DFNAME: the string expression at CHARAD as a file name: name (up to 8),
; then "." or "/" and an extension (up to 3), then ":" and a drive.  The
; extension is X's 3 bytes when none is given, the drive DEFDRV.  Into
; DNAMBF and DNAMDV, blank-filled.  ?FN if it is not a name.
; DFNAMW: the same, A saying what else may be: 1 a pattern -- "?" any one
; character, "*" the rest of the name or extension -- and 2 also no name at
; all (every name: ":1", ".BAS").  DWILD bit 7 says whether one was used.
; DFNSTR: the same as DFNAMW with the string already evaluated and A in
; DWILD.
DFNAME  clra
DFNAMW  sta     DWILD
        pshs    x
        jsr     FRMSTR
        bra     d_dn00
DFNSTR  pshs    x
d_dn00    jsr     FRESTR                  ; X the text, B its length
        stx     DTMP
        stb     DTMP+2
        ldx     #DNAMBF
        lda     #' '
d_dn0     sta     ,x+
        cmpx    #DNAMBF+11
        blo     d_dn0
        ldu     ,s                      ; the default extension
        ldd     ,u
        std     DNAMBF+8
        lda     2,u
        sta     DNAMBF+10
        lda     DEFDRV
        sta     DNAMDV
        ldu     DTMP                    ; U the text, B left of it
        ldb     DTMP+2
        ldx     #DNAMBF
        tstb
        beq     d_dnbad
d_dn1     tstb                            ; the name
        beq     d_dn9
        lda     ,u
        cmpa    #'.'
        beq     d_dn3
        cmpa    #'/'
        beq     d_dn3
        cmpa    #':'
        beq     d_dn6
        cmpx    #DNAMBF+8
        bhs     d_dnbad
        bsr     d_dnch
        bra     d_dn1
d_dn3     leau    1,u                     ; the extension
        decb
        ldx     #DNAMBF+8
        lda     #' '
        sta     ,x
        sta     1,x
        sta     2,x
d_dn4     tstb
        beq     d_dn9
        lda     ,u
        cmpa    #':'
        beq     d_dn6
        cmpx    #DNAMBF+11
        bhs     d_dnbad
        bsr     d_dnch
        bra     d_dn4
d_dn6     cmpb    #2                      ; ":" and one digit
        bne     d_dnbad
        lda     1,u
        suba    #'0'
        cmpa    #7
        bhi     d_dnbad
        sta     DNAMDV
d_dn9     lda     DNAMBF
        cmpa    #' '
        bne     d_dn9b
        lda     DWILD                   ; no name: every name, if it may
        bita    #2
        beq     d_dnbad
        ora     #$80
        sta     DWILD
        ldx     #DNAMBF
        lda     #'?'
d_dn9a    sta     ,x+
        cmpx    #DNAMBF+8
        blo     d_dn9a
d_dn9b    puls    x,pc
d_dnbad   ldb     #ERR_FN
        jmp     ERROR
d_dnch    lda     ,u+                     ; one character, in upper case
        decb
        cmpa    #'*'
        beq     d_dnstar
        cmpa    #'?'
        bne     d_dnc0
        bsr     d_dnwild
d_dnc0    cmpa    #'a'
        blo     d_dnc1
        cmpa    #'z'
        bhi     d_dnc1
        suba    #$20
d_dnc1    sta     ,x+
        rts
d_dnstar  bsr     d_dnwild                  ; "*": "?" to the end of the part
        lda     #'?'
d_dns1    sta     ,x+
        cmpx    #DNAMBF+8
        beq     d_dns2
        cmpx    #DNAMBF+11
        bne     d_dns1
d_dns2    rts
d_dnwild  pshs    a                       ; a pattern: allowed here?
        lda     DWILD
        beq     d_dnbad
        ora     #$80
        sta     DWILD
        puls    a,pc
d_extbas  fcc     "BAS"
d_extbin  fcc     "BIN"
d_extdat  fcc     "DAT"
d_extany  fcc     "???"

; --- the directory ------------------------------------------------------------------
; DFIND: the first entry on drive DNAMDV that DNAMBF matches ("?" in it
; matches any character).  DFNEXT: the next one after it, from DFIDX.
; Found: C clear, X the entry in DBUF0 (its sector still there), DFOUND and
; DFOFF where it is, DFIDX which.  Not found: C set, and (after DFIND)
; DFREES/DFREEO the first free entry (DFREES 0: none).
DFIND   clr     DFREES
        lda     #$FF
        sta     DFIDX
DFNEXT  lda     DNAMDV
        sta     DCDRV
        lda     DFIDX
        inca
d_fd1     cmpa    #72                     ; A the entry: its sector into DBUF0
        bhs     d_fdno
        sta     DFIDX
        lbsr    d_fdsec
        tfr     a,b
        lda     #17
        ldx     #DBUF0
        jsr     DREAD
        lda     DFIDX                   ; X the entry
        anda    #7
        ldb     #32
        mul
        abx
d_fd2     lda     ,x
        beq     d_fd4                     ; deleted: a free one
        cmpa    #$FF
        beq     d_fd8                     ; never used: the end
        bsr     DMATCH
        beq     d_fdyes
d_fd5     leax    32,x
        lda     DFIDX
        inca
        sta     DFIDX
        bita    #7
        bne     d_fd2
        bra     d_fd1                     ; on to the next sector
d_fd4     bsr     d_fdfree
        bra     d_fd5
d_fd8     bsr     d_fdfree                  ; this and all after it are free
d_fdno    orcc    #1
        rts
d_fdyes   bsr     d_fdsec
        sta     DFOUND
        tfr     x,d
        subd    #DBUF0
        stb     DFOFF
        andcc   #$FE
        rts
d_fdfree  tst     DFREES                  ; remember the first free entry
        bne     d_ff9
        pshs    d
        bsr     d_fdsec
        sta     DFREES
        tfr     x,d
        subd    #DBUF0
        stb     DFREEO
        puls    d
d_ff9     rts
d_fdsec   lda     DFIDX                   ; DFIDX's sector in A
        lsra
        lsra
        lsra
        adda    #3
        rts

; DMATCH: Z set if the entry at X fits the pattern in DNAMBF.  All kept.
DMATCH  pshs    d,x,u
        ldu     #DNAMBF
        ldb     #11
d_dm1     lda     ,u+
        cmpa    #'?'
        beq     d_dm2
        cmpa    ,x
        bne     d_dm9
d_dm2     leax    1,x
        decb
        bne     d_dm1
d_dm9     puls    d,x,u,pc

; DSHOWN: the entry at X's name as NAME.EXT, and a new line.  All kept.
DSHOWN  pshs    d,x
        ldb     #11
d_dsn1    cmpb    #3
        bne     d_dsn2
        lda     #'.'
        jsr     CHROUT
d_dsn2    lda     ,x+
        cmpa    #' '
        beq     d_dsn3
        jsr     CHROUT
d_dsn3    decb
        bne     d_dsn1
        jsr     PRCR
        puls    d,x,pc

; DDIRSEC: the directory sector A of drive DCDRV into DBUF0, X the entry at
; offset B
DDIRSEC pshs    b
        tfr     a,b
        lda     #17
        ldx     #DBUF0
        jsr     DREAD
        puls    b
        abx
        rts
DDIRPUT pshs    d,x                     ; ... and back
        ldb     DFOUND
        lda     #17
        ldx     #DBUF0
        jsr     DWRITE
        puls    d,x,pc

; --- files ---------------------------------------------------------------------------
; DOPENI: open the file DNAMBF for reading in the FCB at X.  ?NE if it is
; not there.  The first sector is read.
DOPENI  stx     DFCB
        lbsr    DFIND
        bcc     d_oi1
        ldb     #ERR_NE
        jmp     ERROR
d_oi1     ldu     DFCB
        lda     11,x                    ; type, ASCII flag
        sta     FC_TYPE,u
        lda     12,x
        sta     FC_ASC,u
        lda     13,x                    ; the first granule
        sta     FC_FGR,u
        sta     FC_CGR,u
        ldd     14,x                    ; the last sector's bytes
        std     FC_LSB,u
        lda     DNAMDV
        sta     FC_DRV,u
        lda     DFOUND
        sta     FC_DSEC,u
        lda     DFOFF
        sta     FC_DOFF,u
        lda     #1
        sta     FC_MODE,u
        lda     #$FF                    ; "before the first": DNEXT reads it
        sta     FC_SEC,u
        sta     FATDRV                  ; the FAT too: the disk may be another one
        lbra    DNEXT

; DNEXT: the next sector of the input file at DFCB into its buffer, with
; FC_END the bytes in it and FC_LAST set if it is the last.  C set if there
; is no next sector.
DNEXT   ldu     DFCB
        lda     FC_DRV,u
        sta     DCDRV
        cmpa    FATDRV
        beq     d_nx0
        jsr     DGETFAT
d_nx0     ldx     #FATBUF
        lda     FC_SEC,u
        inca
        cmpa    #9
        blo     d_nx2
        ldb     FC_CGR,u                ; on into the next granule
        ldb     b,x
        cmpb    #$C0
        bhs     d_nxend
        stb     FC_CGR,u
        clra
d_nx2     sta     FC_SEC,u
        ldb     FC_CGR,u
        ldb     b,x                     ; its FAT entry
        cmpb    #$C0
        blo     d_nx3                     ; not the last granule
        andb    #$0F                    ; the last: how many sectors are used
        cmpb    FC_SEC,u
        bls     d_nxend                   ; past them
d_nx3     clr     FC_LAST,u
        ldd     #256
        std     FC_END,u
        ldb     FC_CGR,u
        ldb     b,x
        cmpb    #$C0
        blo     d_nx4
        andb    #$0F
        decb
        cmpb    FC_SEC,u
        bne     d_nx4
        inc     FC_LAST,u               ; the last sector: its own count
        ldd     FC_LSB,u
        std     FC_END,u
d_nx4     lda     FC_CGR,u
        jsr     DGRAN
        addb    FC_SEC,u
        leax    FC_BUF,u
        jsr     DREAD
        clr     FC_PTR,u
        clr     FC_PTR+1,u
        andcc   #$FE
        rts
d_nxend   lda     #1                      ; nothing more: an empty buffer
        sta     FC_LAST,u
        clr     FC_END,u
        clr     FC_END+1,u
        clr     FC_PTR,u
        clr     FC_PTR+1,u
        orcc    #1
        rts

; DGETC: the next byte of the input file at DFCB in A; C set at the end
DGETC   ldu     DFCB
        ldd     FC_PTR,u
        cmpd    FC_END,u
        blo     d_gc2
        tst     FC_LAST,u
        bne     d_gc9
        lbsr    DNEXT
        bcs     d_gc9
        bra     DGETC
d_gc2     leax    FC_BUF,u
        leax    d,x
        addd    #1
        std     FC_PTR,u
        lda     ,x
        andcc   #$FE
        rts
d_gc9     orcc    #1
        rts

; DOPENO: create the file DNAMBF for writing in the FCB at X, type A, ASCII
; flag B.  A file of that name goes first, as in Disk BASIC.
DOPENO  stx     DFCB
        std     DTMP
        lbsr    DFIND
        bcs     d_oo1
        lbsr    d_dkill                   ; there already: it goes
        lbsr    DFIND                   ; (and the free entry is found)
d_oo1     tst     DFREES
        bne     d_oo2
        ldb     #ERR_DF                 ; the directory is full
        jmp     ERROR
d_oo2     lda     DNAMDV
        sta     DCDRV
        jsr     DGETFAT
        jsr     DALLOC                  ; the first granule
        sta     DTMP+2
        lda     DFREES                  ; the entry
        sta     DFOUND
        ldb     DFREEO
        stb     DFOFF
        lbsr    DDIRSEC
        ldu     #DNAMBF
        ldb     #11
d_oo3     lda     ,u+
        sta     ,x+
        decb
        bne     d_oo3
        ldd     DTMP                    ; type, ASCII flag
        std     ,x++
        lda     DTMP+2
        sta     ,x+
        clr     ,x+                     ; no bytes yet
        clr     ,x+
        ldb     #16                     ; the rest of the entry
d_oo4     clr     ,x+
        decb
        bne     d_oo4
        lbsr    DDIRPUT
        ldu     DFCB
        ldd     DTMP
        std     FC_TYPE,u
        lda     DTMP+2
        sta     FC_FGR,u
        sta     FC_CGR,u
        lda     DNAMDV
        sta     FC_DRV,u
        lda     DFOUND
        sta     FC_DSEC,u
        lda     DFOFF
        sta     FC_DOFF,u
        clr     FC_SEC,u
        clr     FC_PTR,u
        clr     FC_PTR+1,u
        clr     FC_COL,u
        clr     FC_FULL,u
        lda     #2
        sta     FC_MODE,u
        rts

; DPUTC: A to the output file at DFCB.  All registers kept.
DPUTC   pshs    d,x,u
        ldu     DFCB
        tst     FC_FULL,u
        beq     d_pc2
        pshs    a                       ; a full sector: out, and on
        bsr     d_pcwrite
        lda     FC_SEC,u
        inca
        cmpa    #9
        blo     d_pc1
        lda     FC_DRV,u                ; a new granule
        sta     DCDRV
        jsr     DGETFAT
        jsr     DALLOC
        ldx     #FATBUF
        ldb     FC_CGR,u
        sta     b,x                     ; linked from the last
        jsr     DPUTFAT
        sta     FC_CGR,u
        clra
d_pc1     sta     FC_SEC,u
        clr     FC_FULL,u
        puls    a
d_pc2     ldb     FC_PTR+1,u
        leax    FC_BUF,u
        abx                             ; (unsigned: B,X would be signed)
        sta     ,x
        incb
        stb     FC_PTR+1,u
        bne     d_pc3
        inc     FC_FULL,u
d_pc3     inc     FC_COL,u                ; the column, for PRINT's commas
        cmpa    #13
        bne     d_pc4
        clr     FC_COL,u
d_pc4     puls    d,x,u,pc
d_pcwrite lda     FC_DRV,u                ; the buffer to its sector
        sta     DCDRV
        lda     FC_CGR,u
        jsr     DGRAN
        addb    FC_SEC,u
        leax    FC_BUF,u
        jmp     DWRITE

; DCLOSE: close the file at DFCB
DCLOSE  ldu     DFCB
        lda     FC_MODE,u
        clr     FC_MODE,u
        cmpa    #2
        bne     d_cl9                     ; input: nothing to write
        ; the last sector, the FAT's last-granule count, the entry's bytes
        clra
        clrb
        tst     FC_FULL,u
        beq     d_cl1
        ldd     #256
        bra     d_cl2
d_cl1     ldb     FC_PTR+1,u
        beq     d_cl3                     ; nothing in it
d_cl2     std     DTMP
        bsr     d_pcwrite
        lda     FC_SEC,u
        inca
        bra     d_cl4
d_cl3     std     DTMP                    ; an empty file
        lda     FC_SEC,u
d_cl4     ora     #$C0
        pshs    a
        lda     FC_DRV,u
        sta     DCDRV
        jsr     DGETFAT
        ldx     #FATBUF
        ldb     FC_CGR,u
        puls    a
        sta     b,x
        jsr     DPUTFAT
        lda     FC_DSEC,u
        sta     DFOUND
        ldb     FC_DOFF,u
        lbsr    DDIRSEC
        ldd     DTMP
        std     14,x
        lbra    DDIRPUT
d_cl9     rts

; dkill: the file just found by DFIND (X its entry, in DBUF0) goes
d_dkill   lda     13,x
        pshs    a,x
        lda     DNAMDV
        sta     DCDRV
        jsr     DGETFAT
        puls    a,x
        jsr     DFREEC
        jsr     DPUTFAT
        clr     ,x
        lbra    DDIRPUT

; DFCBN: device B (1, 2 or SYSDEV) to its FCB in X; C set if not ours
DFCBN   ldx     #FCB1
        cmpb    #1
        beq     d_fb9
        ldx     #FCB2
        cmpb    #2
        beq     d_fb9
        ldx     #FCB0
        cmpb    #SYSDEV
        beq     d_fb9
        orcc    #1
        rts
d_fb9     andcc   #$FE
        rts

; --- the hooks ----------------------------------------------------------------------
; Each is JSRed from the start of a BASIC routine.  Not ours: RTS, and the
; BASIC carries on.  Ours: the hook does the whole job and returns to the
; routine's caller (LEAS 2,S drops the return into it).

; OPEN "I"|"O",#n,"name": CHARAD on the mode
d_hopen   ldx     CHARAD
        pshs    x
        jsr     FRMSTR
        jsr     FRESTR
        lda     ,x
        pshs    a                       ; the mode
        jsr     CKCOMA
        jsr     GETCCH
        cmpa    #'#'
        bne     d_ho1
        jsr     GETNCH
d_ho1     jsr     FRMNUM
        jsr     INTA0
        cmpd    #1
        blt     d_honot
        cmpd    #2
        bgt     d_honot
        jsr     DFCBN
        tst     FC_MODE,x
        beq     d_ho2
        jmp     AOERR                   ; already open
d_ho2     pshs    x
        jsr     CKCOMA
        ldx     #d_extdat
        lbsr    DFNAME
        puls    x
        puls    a
        leas    4,s                     ; the saved CHARAD, and the hook's return
        anda    #$DF
        cmpa    #'I'
        beq     d_ho3
        cmpa    #'R'                    ; R or D: random
        lbeq    d_ho4
        cmpa    #'D'
        lbeq    d_ho4
        cmpa    #'O'
        lbne    FMERR
        lda     #1                      ; a data file, ASCII
        ldb     #$FF
        lbra    DOPENO
d_ho3     lbra    DOPENI
d_ho4     pshs    x                       ; random: ,record length (256)
        ldd     #256
        pshs    d
        jsr     GETCCH
        cmpa    #','
        lbne    d_ho5
        jsr     GETNCH
        jsr     GETUIN
        cmpd    #256
        lbhi    FCERR
        cmpd    #0
        lbeq    FCERR
        std     ,s
d_ho5     puls    d,x
        lbra    DOPENR
d_honot   leas    1,s                     ; not ours: back as it was
        puls    x
        stx     CHARAD
        rts

; DEVSEL: D the device number
d_hdevs   cmpd    #1
        blt     d_hd9
        cmpd    #2
        bgt     d_hd9
        pshs    d
        jsr     DFCBN
        tst     FC_MODE,x
        puls    d
        bne     d_hd1
        ldb     #44                     ; ?NO: the file is not open
        jmp     ERROR
d_hd1     leas    2,s
        stb     DEVNUM
        jsr     GETCCH
        beq     d_hd9
        lda     #','
        jmp     SYNCHR
d_hd9     rts

; PRTPRM: a file's fields of 16, as wide as it likes, at its own column
d_hprm    pshs    d,x
        ldb     DEVNUM
        jsr     DFCBN
        bcs     d_hp9
        ldd     #$10F0
        std     DEVCFW                  ; DEVCFW, DEVLCF
        lda     FC_COL,x
        ldb     #$FF
        std     DEVPOS                  ; DEVPOS, DEVWID
        puls    d,x
        leas    2,s
        rts
d_hp9     puls    d,x,pc

; CHROUT: a character to file #n
d_hout    pshs    b,x
        ldb     DEVNUM
        jsr     DFCBN
        bcs     d_hu9
        stx     DFCB
        puls    b,x
        jsr     DPUTC                   ; (keeps every register)
        leas    2,s
        rts
d_hu9     puls    b,x,pc

; CASIN: a character from file #n in A, C set at its end
d_hin     ldb     DEVNUM
        jsr     DFCBN
        bcs     d_hi9
        lda     FC_MODE,x
        cmpa    #1
        lbne    FMERR
        stx     DFCB
        lbsr    DGETC
        leas    2,s
d_hi9     rts

; CLOSE [[#]n [,...]]: everything, or each one named
d_hclose  leas    2,s                     ; all of it is ours
        jsr     GETCCH
        bne     d_hc2
        ldx     #FCB1                   ; CLOSE: every file, and the tape
        stx     DFCB
        lbsr    DCLOSE
        ldx     #FCB2
        stx     DFCB
        lbsr    DCLOSE
        jmp     CLOSE1
d_hc2     cmpa    #'#'
        bne     d_hc3
        jsr     GETNCH
d_hc3     jsr     FRMNUM
        jsr     INTA0
        cmpd    #-1
        bne     d_hc4
        jsr     CLOSE1
        bra     d_hc5
d_hc4     jsr     DFCBN
        bcs     d_hc5
        stx     DFCB
        lbsr    DCLOSE
d_hc5     jsr     GETCCH
        cmpa    #','
        bne     d_hc9
        jsr     GETNCH
        bra     d_hc2
d_hc9     rts

; EOF(n): FPA0 n
d_heof    pshs    d,x
        ldd     FPA0+2                  ; (the argument kept for the BASIC's
        pshs    d                       ; own EOF, if it is not a disk file:
        ldd     FPA0                    ; INTA0 works on it in place)
        pshs    d
        lda     FP0EXP
        ldb     FP0SGN
        pshs    d
        jsr     INTA0
        cmpd    #1
        blt     d_he9
        cmpd    #2
        bgt     d_he9
        jsr     DFCBN
        lda     FC_MODE,x
        cmpa    #1
        lbne    FMERR
        stx     DFCB
        ldd     FC_PTR,x                ; anything left in the buffer?
        cmpd    FC_END,x
        blo     d_he1
        tst     FC_LAST,x
        bne     d_he2
        lbsr    DNEXT                   ; the next sector: is there one?
        bcs     d_he2
d_he1     clra
        clrb
        bra     d_he3
d_he2     ldd     #-1
d_he3     leas    6+4+2,s
        jmp     GIVABF
d_he9     puls    d                       ; not ours: the argument back
        sta     FP0EXP
        stb     FP0SGN
        puls    d
        std     FPA0
        puls    d
        std     FPA0+2
        puls    d,x,pc

; ERROR: Disk BASIC's own errors, which the BASIC's table stops short of
d_herr    cmpb    #54
        blo     d_hr9
        clr     DEVNUM
        clr     DIMFLG
        lds     FRETOP
        pshs    b
        lda     #13
        jsr     CRIFNEED
        puls    b
        lda     #'?'
        jsr     CHROUT
        ldx     #d_errtab-54
        abx
        lda     ,x+
        jsr     CHROUT
        lda     ,x
        jsr     CHROUT
        ldx     #ERRMSG
        jsr     STROUT
        jsr     INDIR
        beq     d_hr1
        ldx     #INMSG
        jsr     STROUT
        jsr     PRTLIN
d_hr1     jsr     PRCR
        jmp     OKLOOP
d_hr9     rts
d_errtab  fcc     "BRDFOBWPFNFSAEFOSEVFERHRHP"

; RUN "name": load it, then run it
d_hrun    cmpa    #'M'                    ; RUNM "name": LOADM, and EXEC it
        bne     d_hrq
        leas    2,s
        lbsr    LOADM
        jmp     [EXECJP]
d_hrq     cmpa    #'"'
        bne     d_hr9
        leas    2,s
        ldx     #d_extbas
        lbsr    DFNAME
        lbsr    d_dload
        lbra    d_dorun

; CRUNCH: Disk BASIC users type DSKINI0, DRIVE1, DIR1 -- the statement run
; straight into its drive number.  The BASIC keeps a digit after a keyword
; only for a few of its own (so DO1 can be a name), so before it tokenizes
; the line a space goes in there.  Only where a statement starts -- the
; line's start or after a colon -- so strings, REM and DATA are not touched.
d_hcrun   ldx     CHARAD
        bra     d_hk3
d_hk1     lda     ,x+                     ; on to the next statement
        beq     d_hk9
        cmpa    #'"'
        bne     d_hk2
d_hk1a    lda     ,x+                     ; (through a string)
        beq     d_hk9
        cmpa    #'"'
        bne     d_hk1a
        bra     d_hk1
d_hk2     cmpa    #':'
        bne     d_hk1
d_hk3     lda     ,x                      ; a statement starts: past spaces
        cmpa    #' '
        bne     d_hk4
        leax    1,x
        bra     d_hk3
d_hk4     ldu     #d_dgword                 ; one of them, then a digit?
d_hk5     ldb     ,u+                     ; (each: its length, its letters)
        beq     d_hk1
        pshs    x
        leay    b,u                     ; the next word
d_hk6     lda     ,x+
        cmpa    ,u+
        bne     d_hk7
        decb
        bne     d_hk6
        lda     ,x                      ; all of it: a digit after?
        suba    #'0'
        cmpa    #9
        bhi     d_hk7
        leas    2,s
        bsr     d_hkins
        bra     d_hk1
d_hk7     puls    x
        tfr     y,u
        bra     d_hk5
d_hk9     rts
; hkins: a space at X, the rest of the line moved up one (if it fits)
d_hkins   pshs    x
        tfr     x,u
d_hki1    tst     ,u+                     ; U past the NUL
        bne     d_hki1
        cmpu    #LINBUF+LBUFMX-1
        bhs     d_hki9                    ; no room: leave it
d_hki2    lda     ,-u                     ; up one, from the end down to X
        sta     1,u
        cmpu    ,s
        bhi     d_hki2
        lda     #' '
        sta     ,u
d_hki9    puls    x,pc
d_dgword  fcb     6
        fcc     "DSKINI"
        fcb     5
        fcc     "DRIVE"
        fcb     3
        fcc     "DIR"
        fcb     6
        fcc     "UNLOAD"
        fcb     0

; --- statements ----------------------------------------------------------------------
; DIR [drive | "pattern"]: name, extension, type, ASCII or binary,
; granules, bytes; then the space left.  A pattern is a name with "?" and
; "*" in it, and a drive if it likes: DIR "*.BAS", DIR "G*:1".  On the
; screen it waits for a key each screenful (BREAK stops).
DIR     jsr     GETCCH
        beq     d_di0
        jsr     FRMEVL
        tst     VALTYP
        bne     d_dis                     ; a pattern
        jsr     BYTA0                   ; a drive
        cmpb    #7
        lbhi    FCERR
        tfr     b,a
        bra     d_di01
d_di0     lda     DEFDRV
d_di01    sta     DNAMDV
        ldx     #DNAMBF                 ; every name
        lda     #'?'
d_di02    sta     ,x+
        cmpx    #DNAMBF+11
        blo     d_di02
        bra     d_di1
d_dis     lda     #3
        sta     DWILD
        ldx     #d_extany
        lbsr    DFNSTR
d_di1     lda     DNAMDV
        sta     DCDRV
        jsr     DGETFAT
        clr     DCNT
        lbsr    DFIND
d_di2     lbcs    d_di8
        pshs    x
        jsr     BRKCHK
        ldx     ,s
        ldb     #8                      ; the name
        lbsr    d_diprt
        lda     #' '
        jsr     CHROUT
        ldb     #3                      ; the extension
        lbsr    d_diprt
        lda     #' '
        jsr     CHROUT
        jsr     CHROUT
        ldx     ,s
        lda     11,x                    ; the type
        adda    #'0'
        jsr     CHROUT
        lda     #' '
        jsr     CHROUT
        lda     #'B'
        tst     12,x
        beq     d_di3
        lda     #'A'
d_di3     jsr     CHROUT
        lda     #' '
        jsr     CHROUT
        lda     13,x                    ; granules: along the chain
        ldx     #FATBUF
        clrb
d_di4     incb
        cmpb    #68                     ; (a broken chain ends somewhere)
        bhs     d_di4a
        lda     a,x
        cmpa    #$C0
        blo     d_di4
d_di4a    anda    #$0F                    ; the last granule's sectors
        pshs    d
        clra
        jsr     PRTUNS
        lda     #' '
        ldb     1,s
        cmpb    #10
        bhs     d_di5
        jsr     CHROUT
d_di5     puls    d                       ; the sectors: 9 a granule
        decb
        pshs    a
        lda     #9
        mul
        addb    ,s+
        adca    #0
        ldx     ,s
        subd    #1                      ; the bytes: all but the last sector
        bcs     d_di5a                    ; full, then the last's own count
        addb    14,x                    ; (DTMP 256s, DTMP+2 ones)
        adca    #0
        std     DTMP
        lda     15,x
        bra     d_di5b
d_di5a    clra                            ; none at all
        clrb
        std     DTMP
d_di5b    sta     DTMP+2
        ldb     #8
        lbsr    DPNUM
        jsr     PRCR
        puls    x
        tst     DEVNUM                  ; a screenful: wait for a key
        bne     d_di7
        inc     DCNT
        lda     DCNT
        cmpa    #14
        blo     d_di7
        clr     DCNT
        ldx     #d_moremsg
        jsr     STROUT
        jsr     KEYIN
        cmpa    #3
        lbeq    STOP
        ldb     #7
d_di6     lda     #8                      ; MORE... rubbed out
        jsr     CHROUT
        decb
        bne     d_di6
d_di7     lbsr    DFNEXT
        lbra    d_di2
d_di8     lbsr    DFREEN                  ; then what is left
        pshs    b
        clra
        jsr     PRTUNS
        ldx     #d_freem1
        jsr     STROUT
        puls    b
        lda     #9
        mul
        std     DTMP
        clr     DTMP+2
        clrb
        bsr     DPNUM
        ldx     #d_freem2
        jmp     STROUT
d_diprt   lda     ,x+
        jsr     CHROUT
        decb
        bne     d_diprt
        rts
d_moremsg fcc     "MORE..."
        fcb     0
d_freem1  fcc     " GRANULES FREE ("
        fcb     0
d_freem2  fcc     " BYTES)"
        fcb     13,0

; DPNUM: the 24-bit number in DTMP-DTMP+2 in decimal, right-aligned in B
; columns (0: as it is).  DTMP is lost.
DPNUM   stb     DTMP+3
        lda     #$FF                    ; a mark under the digits
        pshs    a
d_dp1     clra                            ; divide by 10: A the remainder
        ldb     #24
d_dp2     lsl     DTMP+2
        rol     DTMP+1
        rol     DTMP
        rola
        cmpa    #10
        blo     d_dp3
        suba    #10
        inc     DTMP+2
d_dp3     decb
        bne     d_dp2
        adda    #'0'
        pshs    a
        dec     DTMP+3
        lda     DTMP
        ora     DTMP+1
        ora     DTMP+2
        bne     d_dp1
d_dp4     tst     DTMP+3                  ; spaces first
        ble     d_dp5
        lda     #' '
        jsr     CHROUT
        dec     DTMP+3
        bra     d_dp4
d_dp5     puls    a                       ; then the digits
        cmpa    #$FF
        beq     d_dp9
        jsr     CHROUT
        bra     d_dp5
d_dp9     rts

; DFREEN: the free granules in drive DCDRV's FAT (FATBUF), in B
DFREEN  ldx     #FATBUF
        clrb
        lda     #68
        pshs    a
d_fn1     lda     ,x+
        inca                            ; $FF: free
        bne     d_fn2
        incb
d_fn2     dec     ,s
        bne     d_fn1
        puls    a,pc

; (DRIVE is in dw.asm)

; KILL "name": a pattern takes every file it fits, naming each
KILL    lda     #1
        ldx     #d_extbas
        lbsr    DFNAMW
        lda     DWILD
        sta     DSHOW
        clr     DCNT
        lbsr    DFIND
d_ki0     bcc     d_ki1
        tst     DCNT
        bne     d_ki9
        ldb     #ERR_NE
        jmp     ERROR
d_ki1     inc     DCNT
        tst     DSHOW
        bpl     d_ki2
        lbsr    DSHOWN
d_ki2     lbsr    d_dkill
        lbsr    DFNEXT
        bra     d_ki0
d_ki9     rts

; COPY "from" TO "to": a file to another name or drive, type and all.  A
; pattern copies every file it fits, naming each; "?" in "to" (or no name
; at all) keeps that part of each one's name: COPY "*.BAS" TO "*.BAK",
; COPY "*.*" TO ":1".  "to" has the extension of "from" if it gives none.
COPY    lda     #1
        ldx     #d_extbas
        lbsr    DFNAMW
        lda     DWILD
        sta     DSHOW
        ldu     #DOLDNM
        lbsr    d_rnsave
        lda     #TOKTO
        jsr     SYNCHR
        lda     #3
        ldx     #d_extany
        lbsr    DFNAMW
        ldu     #DNEWNM
        lbsr    d_rnsave
        clr     DCNT
        ldx     #DOLDNM
        lbsr    d_rnback
        lbsr    DFIND
d_cp1     bcc     d_cp2
        tst     DCNT
        bne     d_ki9
        ldb     #ERR_NE
        jmp     ERROR
d_cp2     lda     DFIDX                   ; where it is, to go on from
        sta     DCIDX
        inc     DCNT
        tst     DSHOW
        bpl     d_cp2a
        lbsr    DSHOWN
d_cp2a    ldu     #DCSRC                  ; its name
        ldb     #11
d_cp3     lda     ,x+
        sta     ,u+
        decb
        bne     d_cp3
        ldd     ,x                      ; its type and ASCII flag
        std     DCTYP
        lda     DOLDNM+11
        sta     ,u
        ldx     #DCSRC                  ; the new name: the pattern's "?"s
        ldu     #DNEWNM                 ; from the old
        ldy     #DNAMBF
        clr     DTMP                    ; (it differs)
d_cp4     lda     ,u+
        cmpa    #'?'
        bne     d_cp5
        lda     ,x
d_cp5     cmpa    ,x+
        beq     d_cp6
        inc     DTMP
d_cp6     sta     ,y+
        cmpy    #DNAMBF+11
        blo     d_cp4
        lda     ,u                      ; its drive
        sta     ,y
        cmpa    ,x
        bne     d_cp7
        tst     DTMP
        bne     d_cp7
        ldb     #ERR_AE                 ; onto itself
        jmp     ERROR
d_cp7     ldx     #FCB3                   ; the new file
        ldd     DCTYP
        lbsr    DOPENO
        ldx     #DCSRC                  ; the old
        lbsr    d_rnback
        ldx     #FCB0
        lbsr    DOPENI
d_cp8     ldx     #FCB0                   ; every byte across
        stx     DFCB
        lbsr    DGETC
        bcs     d_cp9
        ldx     #FCB3
        stx     DFCB
        lbsr    DPUTC
        bra     d_cp8
d_cp9     lbsr    DCLOSE
        ldx     #FCB3
        stx     DFCB
        lbsr    DCLOSE
        ldx     #DOLDNM                 ; and the next that fits
        lbsr    d_rnback
        lda     DCIDX
        sta     DFIDX
        lbsr    DFNEXT
        lbra    d_cp1

; RENAME "old" TO "new"
RENAME  ldx     #d_extbas
        lbsr    DFNAME
        ldu     #DOLDNM
        bsr     d_rnsave
        lda     #TOKTO
        jsr     SYNCHR
        ldx     #d_extbas
        lbsr    DFNAME
        ldu     #DNEWNM
        bsr     d_rnsave
        lbsr    DFIND                   ; the new name must be free
        bcs     d_rn2
        ldb     #ERR_AE
        jmp     ERROR
d_rn2     ldx     #DOLDNM                 ; the old one must be there
        ldu     #DNAMBF
        ldb     #12
d_rn3     lda     ,x+
        sta     ,u+
        decb
        bne     d_rn3
        lbsr    DFIND
        bcc     d_rn5
        ldb     #ERR_NE
        jmp     ERROR
d_rn5     ldu     #DNEWNM                 ; the new name into its entry
        ldb     #11
d_rn6     lda     ,u+
        sta     ,x+
        decb
        bne     d_rn6
        lbra    DDIRPUT
d_rnsave  ldx     #DNAMBF                 ; DNAMBF and its drive to U
d_rnback1 ldb     #12
d_rns1    lda     ,x+
        sta     ,u+
        decb
        bne     d_rns1
        rts
d_rnback  ldu     #DNAMBF                 ; ... and X's back
        bra     d_rnback1

; LOAD "name"[,R] / LOADM "name"[,offset]
LOAD    cmpa    #'M'
        lbeq    LOADM
        ldx     #d_extbas
        lbsr    DFNAME
        clr     DTMP+3                  ; ,R?  Read before the load: an ASCII
        jsr     GETCCH                  ; one goes through LINBUF and CHARAD
        beq     d_lo1
        jsr     CKCOMA
        cmpa    #'R'
        lbne    SNERR
        jsr     GETNCH
        inc     DTMP+3
d_lo1     bsr     d_dload
        tst     DTMP+3
        beq     d_lo9
d_dorun   ldx     #d_nulbyt                 ; RUN, from the start (A not a quote,
        stx     CHARAD                  ; or RUN's hook would take it for a
        clra                            ; name)
        jmp     RUN
d_lo9     jmp     OKLOOP
d_nulbyt  fcb     0

; dload: the program DNAMBF into memory, in either form
d_dload   ldx     #FCB0
        lbsr    DOPENI
        ldx     #FCB0
        lda     FC_TYPE,x
        lbne    FMERR                   ; not a program
        jsr     NEWPGM
        ldx     #FCB0                   ; (NEWPGM moves X)
        tst     FC_ASC,x
        bne     d_ldasc
        lbsr    DGETC                   ; $FF, the length
        bcs     d_ldbad
        cmpa    #$FF
        bne     d_ldbad
        lbsr    DGETC
        sta     DTMP
        lbsr    DGETC
        sta     DTMP+1
        ldy     TXTTAB
        ldd     DTMP
        addd    TXTTAB
        jsr     ROOM                    ; room for it?
d_ld1     ldd     DTMP
        beq     d_ld2
        subd    #1
        std     DTMP
        lbsr    DGETC
        bcs     d_ldbad
        sta     ,y+
        bra     d_ld1
d_ld2     sty     VARTAB
        jsr     RELINK
        jsr     CLRVAR
        bra     d_ldcls
d_ldbad   jsr     NEWPGM
        jmp     FDERR                   ; bad file data
d_ldasc   lda     #SYSDEV                 ; each line as if typed
        sta     DEVNUM
        bsr     d_merge
        clr     DEVNUM
d_ldcls   ldx     #FCB0
        stx     DFCB
        lbra    DCLOSE
d_merge   jsr     CINLIN                  ; a line from the file into LINBUF
        bcs     d_mg9
        ldx     #LINBUF-1
        stx     CHARAD
        jsr     GETNCH
        bcc     d_merge                   ; no line number: ignored
        jsr     LINNUM
        jsr     CRUNCH
        jsr     INSLIN
        bra     d_merge
d_mg9     rts

; MERGE "name": an ASCII program's lines into the one in memory
MERGE   ldx     #d_extbas
        lbsr    DFNAME
        ldx     #FCB0
        lbsr    DOPENI
        ldx     #FCB0
        tst     FC_ASC,x
        lbeq    FMERR
        lda     #SYSDEV
        sta     DEVNUM
        bsr     d_merge
        clr     DEVNUM
        bsr     d_ldcls
        jmp     OKLOOP

; SAVE "name"[,A] / SAVEM "name",start,end,run
SAVE    cmpa    #'M'
        lbeq    SAVEM
        ldx     #d_extbas
        lbsr    DFNAME
        jsr     GETCCH
        beq     d_sv1
        jsr     CKCOMA
        cmpa    #'A'
        lbne    SNERR
        jsr     GETNCH
        ldx     #FCB0                   ; ASCII: LIST it into the file
        clra
        ldb     #$FF
        lbsr    DOPENO
        lda     #SYSDEV
        sta     DEVNUM
        clra
        clrb
        std     BINVAL
        jsr     LISTAL
        clr     DEVNUM
        bra     d_ldcls
d_sv1     ldx     #FCB0
        clra
        clrb
        lbsr    DOPENO
        lda     #$FF
        lbsr    DPUTC
        ldd     VARTAB                  ; the length
        subd    TXTTAB
        lbsr    DPUTC                   ; (A: the high byte)
        tfr     b,a
        lbsr    DPUTC
        ldx     TXTTAB
d_sv2     cmpx    VARTAB
        lbeq    d_ldcls
        lda     ,x+
        lbsr    DPUTC
        bra     d_sv2

; LOADM "name"[,offset]
LOADM   jsr     GETNCH                  ; past the M
        ldx     #d_extbin
        lbsr    DFNAME
        lbsr    DWML                    ; (from the FujiNet?  dw.asm)
        clra
        clrb
        std     DTMP+2                  ; the offset
        jsr     GETCCH
        beq     d_lm1
        jsr     CKCOMA
        jsr     FRMNUM
        jsr     UINTA0
        std     DTMP+2
d_lm1     ldx     #FCB0
        lbsr    DOPENI
d_lm2     lbsr    DGETC                   ; a block: 0, or the end: $FF
        lbcs    d_ldbad
        tsta
        bne     d_lm5
        bsr     d_lmword                  ; its length
        tfr     d,y
        bsr     d_lmword                  ; its address
        addd    DTMP+2
        tfr     d,x
d_lm3     leay    ,y
        beq     d_lm2
        pshs    x
        lbsr    DGETC
        puls    x
        lbcs    d_ldbad
        sta     ,x+
        leay    -1,y
        bra     d_lm3
d_lm5     cmpa    #$FF
        lbne    d_ldbad
        bsr     d_lmword                  ; (0)
        bsr     d_lmword                  ; where it runs
        addd    DTMP+2
        std     EXECJP
        lbra    d_ldcls
d_lmword  pshs    x,y
        lbsr    DGETC
        sta     DTMP
        lbsr    DGETC
        tfr     a,b
        lda     DTMP
        puls    x,y,pc

; SAVEM "name",start,end,run
SAVEM   jsr     GETNCH                  ; past the M
        ldx     #d_extbin
        lbsr    DFNAME
        bsr     d_smarg                   ; start
        pshs    d
        bsr     d_smarg                   ; end
        pshs    d
        bsr     d_smarg                   ; run
        pshs    d
        ldx     #FCB0
        lda     #2
        clrb
        lbsr    DOPENO
        clra                            ; one block: 0, length, address
        lbsr    DPUTC
        ldd     2,s
        subd    4,s
        addd    #1
        lbsr    DPUTC
        tfr     b,a
        lbsr    DPUTC
        lda     4,s
        lbsr    DPUTC
        lda     5,s
        lbsr    DPUTC
        ldx     4,s
d_sm1     lda     ,x+
        lbsr    DPUTC
        cmpx    2,s
        bls     d_sm1
        lda     #$FF                    ; the end, and where it runs
        lbsr    DPUTC
        clra
        lbsr    DPUTC
        lbsr    DPUTC
        lda     ,s
        lbsr    DPUTC
        lda     1,s
        lbsr    DPUTC
        leas    6,s
        lbra    d_ldcls
d_smarg   jsr     CKCOMA
        jsr     FRMNUM
        jmp     UINTA0

; WRITE [#n,] items: strings in quotes, commas between, a new line after
WRITE   jsr     GETCCH
        cmpa    #'#'
        bne     d_wr1
        jsr     DEVSEL
d_wr1     jsr     GETCCH
        beq     d_wr9
d_wr2     jsr     FRMEVL
        tst     VALTYP
        bne     d_wr4
        jsr     FOUT                    ; a number (X), without its leading space
        lda     ,x
        cmpa    #' '
        bne     d_wr3
        leax    1,x
d_wr3     jsr     STROUT
        bra     d_wr5
d_wr4     lda     #'"'
        jsr     CHROUT
        jsr     FRESTR
        jsr     STRPRT
        lda     #'"'
        jsr     CHROUT
d_wr5     jsr     GETCCH
        cmpa    #','
        bne     d_wr9
        jsr     CHROUT
        jsr     GETNCH
        bra     d_wr2
d_wr9     jsr     PRCR
        clr     DEVNUM
        rts

; VERIFY ON|OFF: writes are always checked by the controller here
VERIFY  jsr     GETCCH
        beq     d_vf9
        jmp     GETNCH
d_vf9     rts

; UNLOAD [drive]: close the files on a drive
UNLOAD  lda     DEFDRV
        jsr     GETCCH
        beq     d_ul1
        jsr     GETBYT
        tfr     b,a
d_ul1     pshs    a
        ldx     #FCB1
        bsr     d_ul2
        ldx     #FCB2
        bsr     d_ul2
        puls    a,pc
d_ul2     lda     FC_DRV,x
        cmpa    2,s
        bne     d_ul9
        stx     DFCB
        lbra    DCLOSE
d_ul9     rts

; DSKINI drive: an empty FAT and directory (the Nano's disk images are
; already formatted; this is what makes one empty)
DSKINI  jsr     GETBYT
        cmpb    #7
        lbhi    FCERR
        stb     DCDRV
        lbsr    DFUJI                   ; a FujiNet's disk has no tracks to
        bcc     d_dki1                  ; format: an empty FAT and directory
        lbsr    DFMT                    ; every track formatted
d_dki1
        ldx     #DBUF0                  ; the FAT and directory: all $FF
        lda     #$FF
d_dsi1    sta     ,x+
        cmpx    #DBUF0+256
        blo     d_dsi1
        ldb     #2                      ; the FAT and the nine directory
d_dsi2    pshs    b                       ; sectors
        lda     #17
        ldx     #DBUF0
        jsr     DWRITE
        puls    b
        incb
        cmpb    #12
        blo     d_dsi2
        lda     #$FF
        sta     FATDRV
        rts

; DFMT: format the disk in drive DCDRV, as Disk BASIC does: 35 tracks, each
; written whole by the WD1793's Write Track from an image built in free
; memory above the arrays -- gaps, then 18 sectors (ID mark, track, side,
; sector, length 1 = 256; data mark, 256 bytes of $FF) in Disk BASIC's
; order, four apart -- by polling, as DSKCON does.
d_fmtord fcb    1,12,5,16,9,2,13,6,17,10,3,14,7,18,11,4,15,8
DFMT    ldx     ARYEND                  ; room for a track's image?
        tfr     x,d
        addd    #6400+64
        lbcs    OMERR
        pshs    d
        cmps    ,s++
        lbls    OMERR
        ldb     DCDRV                   ; the drive: motor on, double density
        ldx     #d_drvbit
        lda     b,x
        ora     #$28
        sta     DSKREG
        lda     #$03                    ; restore: to track 0
        sta     FDCCMD
        lbsr    d_dkdly
        lbsr    d_dkwait
        clr     DTMP                    ; the track
d_fm1     lda     DTMP                    ; seek to it
        sta     FDCDAT
        lda     #$13
        sta     FDCCMD
        lbsr    d_dkdly
        lbsr    d_dkwait
        lbsr    d_fmimg                 ; its image
        lda     #$F4                    ; write track
        sta     FDCCMD
        lbsr    d_dkdly
        ldx     ARYEND
d_fm2     lda     FDCCMD
        bita    #2                      ; DRQ: the next byte
        bne     d_fm3
        bita    #1
        bne     d_fm2
        bra     d_fm4                   ; the track is done
d_fm3     lda     ,x+
        sta     FDCDAT
        bra     d_fm2
d_fm4     anda    #$44                    ; write protected, lost data
        lbne    d_fmerr
        inc     DTMP
        lda     DTMP
        cmpa    #35
        blo     d_fm1
        clr     DSKREG
        rts
d_fmerr   clr     DSKREG
        bita    #$40
        lbeq    IOERR
        ldb     #ERR_WP
        jmp     ERROR
; d_fmimg: track DTMP's image at ARYEND
d_fmimg   ldx     ARYEND
        ldd     #$4E20                  ; gap 4a and the index gap: 32 x $4E
        bsr     d_fmrun
        ldu     #d_fmtord
d_fmi1    ldd     #$000C                  ; a sector: 12 x 0
        bsr     d_fmrun
        ldd     #$F503                  ; 3 x $F5 (the controller's A1s)
        bsr     d_fmrun
        lda     #$FE                    ; the ID mark
        sta     ,x+
        lda     DTMP                    ; track, side 0, sector, 256 bytes
        sta     ,x+
        clr     ,x+
        lda     ,u+
        sta     ,x+
        lda     #1
        sta     ,x+
        lda     #$F7                    ; its CRC
        sta     ,x+
        ldd     #$4E16                  ; gap 2: 22 x $4E
        bsr     d_fmrun
        ldd     #$000C
        bsr     d_fmrun
        ldd     #$F503
        bsr     d_fmrun
        lda     #$FB                    ; the data mark
        sta     ,x+
        ldd     #$FF00                  ; 256 x $FF
        bsr     d_fmrun
        lda     #$F7
        sta     ,x+
        ldd     #$4E18                  ; gap 3: 24 x $4E
        bsr     d_fmrun
        cmpu    #d_fmtord+18
        blo     d_fmi1
        ldd     #$4E00                  ; gap 4b: $4E to the end (256, and
        bsr     d_fmrun                 ; more than enough)
        ldd     #$4E00
d_fmrun   stb     DTMP+1                  ; B x A at X (0: 256)
d_fmr1    sta     ,x+
        dec     DTMP+1
        bne     d_fmr1
        rts

; FREE(drive): the free granules
FREE    jsr     FNARG
        jsr     INTA0
        cmpd    #7
        lbhi    FCERR
        stb     DCDRV
        jsr     DGETFAT
        lbsr    DFREEN
        clra
        jmp     GIVABF

        