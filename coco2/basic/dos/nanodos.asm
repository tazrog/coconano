; ---------------------------------------------------------------------------
; nanodos.asm -- NANO DOS 1.0, COCO2 NANO BASIC's disk ROM (8 KB at $C000)
; ---------------------------------------------------------------------------
; Copyright (C) 2026 the CoCo2 Nano project.  MIT licence (see ../../LICENSE).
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

        include "nbsyms.asm"            ; the BASIC's symbols (build/)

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

        org     $C000
        fcc     "DK"                    ; a disk ROM: the Nano does not
                                        ; autostart it as a cartridge
        bra     start                   ; $C002, where the BASIC jumps
        fcc     "ND"                    ; $C004: what it looks for
        fcb     1,0                     ; the version
        ; The Nano's FPGA takes an 8 KB file in /ROMS for its disk ROM when
        ; the name begins with D (so this builds as disknano.rom) and these
        ; words are in it.  Without them it drops the ROM from the cartridge
        ; slot, ejects the disks and will not mount one.
        fcc     "DISK EXTENDED"

; --- start-up --------------------------------------------------------------------------
start   ldx     #$8000                  ; is this the BASIC we were built for?
        clra
        clrb
st1     addb    ,x+
        adca    #0
        cmpx    #$C000
        bne     st1
        cmpd    #BASSUM
        beq     st2
        ldx     #wrongm                 ; no: say so, and stay out of the way
        jsr     STROUT
st0     sync
        bra     st0
st2     ; RAM: NANO DOS's, then the graphics pages, then the program
        ldx     #DBUF0
st3     clr     ,x+
        cmpx    #DOSTOP
        blo     st3
        lda     #$FF
        sta     FATDRV
        clr     DEFDRV
        lda     #DOSTOP/256
        sta     GRPRAM
        ldx     #DOSTOP+1+4*$600        ; four pages, as the BASIC starts
        stx     TXTTAB
        jsr     NEWPGM
        ; the keywords, in the third command table
        ldx     #COMVE3
        ldu     #stbimg
        ldb     #10
st4     lda     ,u+
        sta     ,x+
        decb
        bne     st4
        ; the hooks
        ldu     #hooks
st5     ldx     ,u++                    ; the RAM hook
        beq     st6
        lda     #$7E                    ; JMP
        sta     ,x+
        ldd     ,u++
        std     ,x
        bra     st5
st6     ldx     #banner
        jsr     STROUT
        andcc   #$AF
        jmp     OKLOOP

wrongm  fcc     "NANO DOS DOES NOT MATCH THIS BASIC"
        fcb     13,0
banner  fcc     "NANO DOS 1.0"
        fcb     13,0

stbimg  fcb     20                      ; statements $CE-$E1
        fdb     stmtab,stmdsp
        fcb     6                       ; functions $A2-$A7
        fdb     funtab,fundsp

hooks   fdb     RVEC0,hopen
        fdb     RVEC1,hdevs
        fdb     RVEC2,hprm
        fdb     RVEC3,hout
        fdb     RVEC4,hin
        fdb     RVEC7,hclose
        fdb     RVEC14,heof
        fdb     RVEC16,herr
        fdb     RVEC18,hrun
        fdb     RVEC23,hcrun
        fdb     0

; --- keywords: Disk BASIC's, in its order ----------------------------------------------
stmtab  fcs     "DIR"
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
funtab  fcs     "CVN"
        fcs     "FREE"
        fcs     "LOC"
        fcs     "LOF"
        fcs     "MKN$"
        fcs     "AS"
stmjmp  fdb     DIR,DRIVE,notyet,notyet,KILL,LOAD,notyet,MERGE,RENAME,notyet
        fdb     SAVE,WRITE,VERIFY,UNLOAD,DSKINI,notyet,COPY,notyet,notyet,notyet
funjmp  fdb     notyet,FREE,notyet,notyet,notyet,notyet

; stmdsp: A the token ($CE-), CHARAD on it; into the statement on the next
; character, as the BASIC's own are.  fundsp: B = (token - $80) x 2.
stmdsp  suba    #$CE
        cmpa    #20
        lbhs    SNERR
        lsla
        ldx     #stmjmp
        ldx     a,x
        pshs    x
        jmp     GETNCH
fundsp  subb    #2*($A2-$80)
        cmpb    #2*6
        lbhs    SNERR
        ldx     #funjmp
        jmp     [b,x]
notyet  jmp     SNERR

; --- DSKCON: one sector, DCOPC 2 read / 3 write, of DCDRV/DCTRK/DSEC at DCBPT --
; Four tries; then ?IO ERROR, or ?WP ERROR for a protected disk.  All
; registers kept.
DSKCON  pshs    d,x
        lda     #4
        sta     DTRY
dk0     ldb     DCDRV
        ldx     #drvbit
        lda     b,x
        ora     #$28                    ; motor on, double density; no halt
        sta     DSKREG
        lda     FDCTRK                  ; on the right track?
        cmpa    DCTRK
        beq     dk1
        lda     DCTRK
        sta     FDCDAT
        lda     #$10                    ; seek
        sta     FDCCMD
        bsr     dkwait
dk1     lda     DSEC
        sta     FDCSEC
        ldx     DCBPT
        clrb                            ; 256 bytes
        lda     DCOPC
        cmpa    #3
        beq     dkw
        lda     #$80                    ; read sector
        sta     FDCCMD
        bsr     dkdly
dkr1    lda     FDCCMD
        bita    #2                      ; DRQ: a byte
        bne     dkr2
        bita    #1                      ; still busy: wait
        bne     dkr1
        bra     dkend                   ; ended early: an error
dkr2    lda     FDCDAT
        sta     ,x+
        decb
        bne     dkr1
        bra     dkend
dkw     lda     #$A0                    ; write sector
        sta     FDCCMD
        bsr     dkdly
dkw1    lda     FDCCMD
        bita    #2
        bne     dkw2
        bita    #1
        bne     dkw1
        bra     dkend
dkw2    lda     ,x+
        sta     FDCDAT
        decb
        bne     dkw1
dkend   bsr     dkwait
        anda    #$DC                    ; not ready, protected, RNF, CRC, lost
        sta     DCSTA
        beq     dk9
        dec     DTRY
        bne     dk0
        clr     DSKREG
        bita    #$40
        beq     dkio
        ldb     #ERR_WP
        jmp     ERROR
dkio    jmp     IOERR
dk9     clr     DSKREG                  ; motor off
        puls    d,x,pc
dkwait  lda     FDCCMD                  ; until not busy; A the status
        bita    #1
        bne     dkwait
        rts
dkdly   lda     #6                      ; the controller takes a moment to
dkd1    deca                            ; show BUSY
        bne     dkd1
        rts
drvbit  fcb     1,2,4,$40

; DREAD / DWRITE: sector B of track A of drive DCDRV, at X
DREAD   pshs    a
        lda     #2
        bra     drw
DWRITE  pshs    a
        lda     #3
drw     sta     DCOPC
        puls    a
        sta     DCTRK
        stb     DSEC
        stx     DCBPT
        lbra    DSKCON

; --- the FAT -------------------------------------------------------------------------
; DGETFAT: drive DCDRV's FAT into FATBUF.  It is read every time it is
; wanted -- every change goes straight back to the disk (DPUTFAT), so the
; disk is never behind and no copy can go stale.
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
        beq     dg1
        ldb     #9
dg1     incb
        lsra
        cmpa    #17
        blo     dg2
        inca                            ; track 17 is the directory's
dg2     rts

; DALLOC: a free granule, marked the last of its file with no sectors yet,
; the FAT written.  A the granule.  Nearest the directory first, as Disk
; BASIC does: 32 upward, then 31 downward.  ?DF if there is none.
DALLOC  pshs    b,x
        ldx     #FATBUF
        lda     #32
da1     ldb     a,x
        cmpb    #$FF
        beq     da4
        inca
        cmpa    #68
        blo     da1
        lda     #31
da2     ldb     a,x
        cmpb    #$FF
        beq     da4
        deca
        bpl     da2
        ldb     #ERR_DF
        jmp     ERROR
da4     ldb     #$C0
        stb     a,x
        bsr     DPUTFAT
        puls    b,x,pc

; DFREEC: free the chain from granule A
DFREEC  pshs    d,x
        ldx     #FATBUF
df1     ldb     a,x
        pshs    b
        ldb     #$FF
        stb     a,x
        puls    a
        cmpa    #$C0
        blo     df1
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
        bra     dn00
DFNSTR  pshs    x
dn00    jsr     FRESTR                  ; X the text, B its length
        stx     DTMP
        stb     DTMP+2
        ldx     #DNAMBF
        lda     #' '
dn0     sta     ,x+
        cmpx    #DNAMBF+11
        blo     dn0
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
        beq     dnbad
dn1     tstb                            ; the name
        beq     dn9
        lda     ,u
        cmpa    #'.'
        beq     dn3
        cmpa    #'/'
        beq     dn3
        cmpa    #':'
        beq     dn6
        cmpx    #DNAMBF+8
        bhs     dnbad
        bsr     dnch
        bra     dn1
dn3     leau    1,u                     ; the extension
        decb
        ldx     #DNAMBF+8
        lda     #' '
        sta     ,x
        sta     1,x
        sta     2,x
dn4     tstb
        beq     dn9
        lda     ,u
        cmpa    #':'
        beq     dn6
        cmpx    #DNAMBF+11
        bhs     dnbad
        bsr     dnch
        bra     dn4
dn6     cmpb    #2                      ; ":" and one digit
        bne     dnbad
        lda     1,u
        suba    #'0'
        cmpa    #3
        bhi     dnbad
        sta     DNAMDV
dn9     lda     DNAMBF
        cmpa    #' '
        bne     dn9b
        lda     DWILD                   ; no name: every name, if it may
        bita    #2
        beq     dnbad
        ora     #$80
        sta     DWILD
        ldx     #DNAMBF
        lda     #'?'
dn9a    sta     ,x+
        cmpx    #DNAMBF+8
        blo     dn9a
dn9b    puls    x,pc
dnbad   ldb     #ERR_FN
        jmp     ERROR
dnch    lda     ,u+                     ; one character, in upper case
        decb
        cmpa    #'*'
        beq     dnstar
        cmpa    #'?'
        bne     dnc0
        bsr     dnwild
dnc0    cmpa    #'a'
        blo     dnc1
        cmpa    #'z'
        bhi     dnc1
        suba    #$20
dnc1    sta     ,x+
        rts
dnstar  bsr     dnwild                  ; "*": "?" to the end of the part
        lda     #'?'
dns1    sta     ,x+
        cmpx    #DNAMBF+8
        beq     dns2
        cmpx    #DNAMBF+11
        bne     dns1
dns2    rts
dnwild  pshs    a                       ; a pattern: allowed here?
        lda     DWILD
        beq     dnbad
        ora     #$80
        sta     DWILD
        puls    a,pc
extbas  fcc     "BAS"
extbin  fcc     "BIN"
extdat  fcc     "DAT"
extany  fcc     "???"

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
fd1     cmpa    #72                     ; A the entry: its sector into DBUF0
        bhs     fdno
        sta     DFIDX
        lbsr    fdsec
        tfr     a,b
        lda     #17
        ldx     #DBUF0
        jsr     DREAD
        lda     DFIDX                   ; X the entry
        anda    #7
        ldb     #32
        mul
        abx
fd2     lda     ,x
        beq     fd4                     ; deleted: a free one
        cmpa    #$FF
        beq     fd8                     ; never used: the end
        bsr     DMATCH
        beq     fdyes
fd5     leax    32,x
        lda     DFIDX
        inca
        sta     DFIDX
        bita    #7
        bne     fd2
        bra     fd1                     ; on to the next sector
fd4     bsr     fdfree
        bra     fd5
fd8     bsr     fdfree                  ; this and all after it are free
fdno    orcc    #1
        rts
fdyes   bsr     fdsec
        sta     DFOUND
        tfr     x,d
        subd    #DBUF0
        stb     DFOFF
        andcc   #$FE
        rts
fdfree  tst     DFREES                  ; remember the first free entry
        bne     ff9
        pshs    d
        bsr     fdsec
        sta     DFREES
        tfr     x,d
        subd    #DBUF0
        stb     DFREEO
        puls    d
ff9     rts
fdsec   lda     DFIDX                   ; DFIDX's sector in A
        lsra
        lsra
        lsra
        adda    #3
        rts

; DMATCH: Z set if the entry at X fits the pattern in DNAMBF.  All kept.
DMATCH  pshs    d,x,u
        ldu     #DNAMBF
        ldb     #11
dm1     lda     ,u+
        cmpa    #'?'
        beq     dm2
        cmpa    ,x
        bne     dm9
dm2     leax    1,x
        decb
        bne     dm1
dm9     puls    d,x,u,pc

; DSHOWN: the entry at X's name as NAME.EXT, and a new line.  All kept.
DSHOWN  pshs    d,x
        ldb     #11
dsn1    cmpb    #3
        bne     dsn2
        lda     #'.'
        jsr     CHROUT
dsn2    lda     ,x+
        cmpa    #' '
        beq     dsn3
        jsr     CHROUT
dsn3    decb
        bne     dsn1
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
        bcc     oi1
        ldb     #ERR_NE
        jmp     ERROR
oi1     ldu     DFCB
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
        lbra    DNEXT

; DNEXT: the next sector of the input file at DFCB into its buffer, with
; FC_END the bytes in it and FC_LAST set if it is the last.  C set if there
; is no next sector.
DNEXT   ldu     DFCB
        lda     FC_DRV,u
        sta     DCDRV
        cmpa    FATDRV
        beq     nx0
        jsr     DGETFAT
nx0     ldx     #FATBUF
        lda     FC_SEC,u
        inca
        cmpa    #9
        blo     nx2
        ldb     FC_CGR,u                ; on into the next granule
        ldb     b,x
        cmpb    #$C0
        bhs     nxend
        stb     FC_CGR,u
        clra
nx2     sta     FC_SEC,u
        ldb     FC_CGR,u
        ldb     b,x                     ; its FAT entry
        cmpb    #$C0
        blo     nx3                     ; not the last granule
        andb    #$0F                    ; the last: how many sectors are used
        cmpb    FC_SEC,u
        bls     nxend                   ; past them
nx3     clr     FC_LAST,u
        ldd     #256
        std     FC_END,u
        ldb     FC_CGR,u
        ldb     b,x
        cmpb    #$C0
        blo     nx4
        andb    #$0F
        decb
        cmpb    FC_SEC,u
        bne     nx4
        inc     FC_LAST,u               ; the last sector: its own count
        ldd     FC_LSB,u
        std     FC_END,u
nx4     lda     FC_CGR,u
        jsr     DGRAN
        addb    FC_SEC,u
        leax    FC_BUF,u
        jsr     DREAD
        clr     FC_PTR,u
        clr     FC_PTR+1,u
        andcc   #$FE
        rts
nxend   lda     #1                      ; nothing more: an empty buffer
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
        blo     gc2
        tst     FC_LAST,u
        bne     gc9
        lbsr    DNEXT
        bcs     gc9
        bra     DGETC
gc2     leax    FC_BUF,u
        leax    d,x
        addd    #1
        std     FC_PTR,u
        lda     ,x
        andcc   #$FE
        rts
gc9     orcc    #1
        rts

; DOPENO: create the file DNAMBF for writing in the FCB at X, type A, ASCII
; flag B.  A file of that name goes first, as in Disk BASIC.
DOPENO  stx     DFCB
        std     DTMP
        lbsr    DFIND
        bcs     oo1
        lbsr    dkill                   ; there already: it goes
        lbsr    DFIND                   ; (and the free entry is found)
oo1     tst     DFREES
        bne     oo2
        ldb     #ERR_DF                 ; the directory is full
        jmp     ERROR
oo2     lda     DNAMDV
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
oo3     lda     ,u+
        sta     ,x+
        decb
        bne     oo3
        ldd     DTMP                    ; type, ASCII flag
        std     ,x++
        lda     DTMP+2
        sta     ,x+
        clr     ,x+                     ; no bytes yet
        clr     ,x+
        ldb     #16                     ; the rest of the entry
oo4     clr     ,x+
        decb
        bne     oo4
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
        beq     pc2
        pshs    a                       ; a full sector: out, and on
        bsr     pcwrite
        lda     FC_SEC,u
        inca
        cmpa    #9
        blo     pc1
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
pc1     sta     FC_SEC,u
        clr     FC_FULL,u
        puls    a
pc2     ldb     FC_PTR+1,u
        leax    FC_BUF,u
        abx                             ; (unsigned: B,X would be signed)
        sta     ,x
        incb
        stb     FC_PTR+1,u
        bne     pc3
        inc     FC_FULL,u
pc3     inc     FC_COL,u                ; the column, for PRINT's commas
        cmpa    #13
        bne     pc4
        clr     FC_COL,u
pc4     puls    d,x,u,pc
pcwrite lda     FC_DRV,u                ; the buffer to its sector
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
        bne     cl9                     ; input: nothing to write
        ; the last sector, the FAT's last-granule count, the entry's bytes
        clra
        clrb
        tst     FC_FULL,u
        beq     cl1
        ldd     #256
        bra     cl2
cl1     ldb     FC_PTR+1,u
        beq     cl3                     ; nothing in it
cl2     std     DTMP
        bsr     pcwrite
        lda     FC_SEC,u
        inca
        bra     cl4
cl3     std     DTMP                    ; an empty file
        lda     FC_SEC,u
cl4     ora     #$C0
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
cl9     rts

; dkill: the file just found by DFIND (X its entry, in DBUF0) goes
dkill   lda     13,x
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
        beq     fb9
        ldx     #FCB2
        cmpb    #2
        beq     fb9
        ldx     #FCB0
        cmpb    #SYSDEV
        beq     fb9
        orcc    #1
        rts
fb9     andcc   #$FE
        rts

; --- the hooks ----------------------------------------------------------------------
; Each is JSRed from the start of a BASIC routine.  Not ours: RTS, and the
; BASIC carries on.  Ours: the hook does the whole job and returns to the
; routine's caller (LEAS 2,S drops the return into it).

; OPEN "I"|"O",#n,"name": CHARAD on the mode
hopen   ldx     CHARAD
        pshs    x
        jsr     FRMSTR
        jsr     FRESTR
        lda     ,x
        pshs    a                       ; the mode
        jsr     CKCOMA
        jsr     GETCCH
        cmpa    #'#'
        bne     ho1
        jsr     GETNCH
ho1     jsr     FRMNUM
        jsr     INTA0
        cmpd    #1
        blt     honot
        cmpd    #2
        bgt     honot
        jsr     DFCBN
        tst     FC_MODE,x
        beq     ho2
        jmp     AOERR                   ; already open
ho2     pshs    x
        jsr     CKCOMA
        ldx     #extdat
        lbsr    DFNAME
        puls    x
        puls    a
        leas    4,s                     ; the saved CHARAD, and the hook's return
        anda    #$DF
        cmpa    #'I'
        beq     ho3
        cmpa    #'O'
        lbne    FMERR
        lda     #1                      ; a data file, ASCII
        ldb     #$FF
        lbra    DOPENO
ho3     lbra    DOPENI
honot   leas    1,s                     ; not ours: back as it was
        puls    x
        stx     CHARAD
        rts

; DEVSEL: D the device number
hdevs   cmpd    #1
        blt     hd9
        cmpd    #2
        bgt     hd9
        pshs    d
        jsr     DFCBN
        tst     FC_MODE,x
        puls    d
        bne     hd1
        ldb     #44                     ; ?NO: the file is not open
        jmp     ERROR
hd1     leas    2,s
        stb     DEVNUM
        jsr     GETCCH
        beq     hd9
        lda     #','
        jmp     SYNCHR
hd9     rts

; PRTPRM: a file's fields of 16, as wide as it likes, at its own column
hprm    pshs    d,x
        ldb     DEVNUM
        jsr     DFCBN
        bcs     hp9
        ldd     #$10F0
        std     DEVCFW                  ; DEVCFW, DEVLCF
        lda     FC_COL,x
        ldb     #$FF
        std     DEVPOS                  ; DEVPOS, DEVWID
        puls    d,x
        leas    2,s
        rts
hp9     puls    d,x,pc

; CHROUT: a character to file #n
hout    pshs    b,x
        ldb     DEVNUM
        jsr     DFCBN
        bcs     hu9
        stx     DFCB
        puls    b,x
        jsr     DPUTC                   ; (keeps every register)
        leas    2,s
        rts
hu9     puls    b,x,pc

; CASIN: a character from file #n in A, C set at its end
hin     ldb     DEVNUM
        jsr     DFCBN
        bcs     hi9
        lda     FC_MODE,x
        cmpa    #1
        lbne    FMERR
        stx     DFCB
        lbsr    DGETC
        leas    2,s
hi9     rts

; CLOSE [[#]n [,...]]: everything, or each one named
hclose  leas    2,s                     ; all of it is ours
        jsr     GETCCH
        bne     hc2
        ldx     #FCB1                   ; CLOSE: every file, and the tape
        stx     DFCB
        lbsr    DCLOSE
        ldx     #FCB2
        stx     DFCB
        lbsr    DCLOSE
        jmp     CLOSE1
hc2     cmpa    #'#'
        bne     hc3
        jsr     GETNCH
hc3     jsr     FRMNUM
        jsr     INTA0
        cmpd    #-1
        bne     hc4
        jsr     CLOSE1
        bra     hc5
hc4     jsr     DFCBN
        bcs     hc5
        stx     DFCB
        lbsr    DCLOSE
hc5     jsr     GETCCH
        cmpa    #','
        bne     hc9
        jsr     GETNCH
        bra     hc2
hc9     rts

; EOF(n): FPA0 n
heof    pshs    d,x
        jsr     INTA0
        cmpd    #1
        blt     he9
        cmpd    #2
        bgt     he9
        jsr     DFCBN
        lda     FC_MODE,x
        cmpa    #1
        lbne    FMERR
        stx     DFCB
        ldd     FC_PTR,x                ; anything left in the buffer?
        cmpd    FC_END,x
        blo     he1
        tst     FC_LAST,x
        bne     he2
        lbsr    DNEXT                   ; the next sector: is there one?
        bcs     he2
he1     clra
        clrb
        bra     he3
he2     ldd     #-1
he3     leas    4+2,s
        jmp     GIVABF
he9     puls    d,x,pc

; ERROR: Disk BASIC's own errors, which the BASIC's table stops short of
herr    cmpb    #54
        blo     hr9
        clr     DEVNUM
        clr     DIMFLG
        lds     FRETOP
        pshs    b
        lda     #13
        jsr     CRIFNEED
        puls    b
        lda     #'?'
        jsr     CHROUT
        ldx     #errtab-54
        abx
        lda     ,x+
        jsr     CHROUT
        lda     ,x
        jsr     CHROUT
        ldx     #ERRMSG
        jsr     STROUT
        jsr     INDIR
        beq     hr1
        ldx     #INMSG
        jsr     STROUT
        jsr     PRTLIN
hr1     jsr     PRCR
        jmp     OKLOOP
hr9     rts
errtab  fcc     "BRDFOBWPFNFSAEFOSEVFER"

; RUN "name": load it, then run it
hrun    cmpa    #'"'
        bne     hr9
        leas    2,s
        ldx     #extbas
        lbsr    DFNAME
        lbsr    dload
        lbra    dorun

; CRUNCH: Disk BASIC users type DSKINI0, DRIVE1, DIR1 -- the statement run
; straight into its drive number.  The BASIC keeps a digit after a keyword
; only for a few of its own (so DO1 can be a name), so before it tokenizes
; the line a space goes in there.  Only where a statement starts -- the
; line's start or after a colon -- so strings, REM and DATA are not touched.
hcrun   ldx     CHARAD
        bra     hk3
hk1     lda     ,x+                     ; on to the next statement
        beq     hk9
        cmpa    #'"'
        bne     hk2
hk1a    lda     ,x+                     ; (through a string)
        beq     hk9
        cmpa    #'"'
        bne     hk1a
        bra     hk1
hk2     cmpa    #':'
        bne     hk1
hk3     lda     ,x                      ; a statement starts: past spaces
        cmpa    #' '
        bne     hk4
        leax    1,x
        bra     hk3
hk4     ldu     #dgword                 ; one of them, then a digit?
hk5     ldb     ,u+                     ; (each: its length, its letters)
        beq     hk1
        pshs    x
        leay    b,u                     ; the next word
hk6     lda     ,x+
        cmpa    ,u+
        bne     hk7
        decb
        bne     hk6
        lda     ,x                      ; all of it: a digit after?
        suba    #'0'
        cmpa    #9
        bhi     hk7
        leas    2,s
        bsr     hkins
        bra     hk1
hk7     puls    x
        tfr     y,u
        bra     hk5
hk9     rts
; hkins: a space at X, the rest of the line moved up one (if it fits)
hkins   pshs    x
        tfr     x,u
hki1    tst     ,u+                     ; U past the NUL
        bne     hki1
        cmpu    #LINBUF+LBUFMX-1
        bhs     hki9                    ; no room: leave it
hki2    lda     ,-u                     ; up one, from the end down to X
        sta     1,u
        cmpu    ,s
        bhi     hki2
        lda     #' '
        sta     ,u
hki9    puls    x,pc
dgword  fcb     6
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
        beq     di0
        jsr     FRMEVL
        tst     VALTYP
        bne     dis                     ; a pattern
        jsr     BYTA0                   ; a drive
        cmpb    #3
        lbhi    FCERR
        tfr     b,a
        bra     di01
di0     lda     DEFDRV
di01    sta     DNAMDV
        ldx     #DNAMBF                 ; every name
        lda     #'?'
di02    sta     ,x+
        cmpx    #DNAMBF+11
        blo     di02
        bra     di1
dis     lda     #3
        sta     DWILD
        ldx     #extany
        lbsr    DFNSTR
di1     lda     DNAMDV
        sta     DCDRV
        jsr     DGETFAT
        clr     DCNT
        lbsr    DFIND
di2     lbcs    di8
        pshs    x
        jsr     BRKCHK
        ldx     ,s
        ldb     #8                      ; the name
        lbsr    diprt
        lda     #' '
        jsr     CHROUT
        ldb     #3                      ; the extension
        lbsr    diprt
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
        beq     di3
        lda     #'A'
di3     jsr     CHROUT
        lda     #' '
        jsr     CHROUT
        lda     13,x                    ; granules: along the chain
        ldx     #FATBUF
        clrb
di4     incb
        cmpb    #68                     ; (a broken chain ends somewhere)
        bhs     di4a
        lda     a,x
        cmpa    #$C0
        blo     di4
di4a    anda    #$0F                    ; the last granule's sectors
        pshs    d
        clra
        jsr     PRTUNS
        lda     #' '
        ldb     1,s
        cmpb    #10
        bhs     di5
        jsr     CHROUT
di5     puls    d                       ; the sectors: 9 a granule
        decb
        pshs    a
        lda     #9
        mul
        addb    ,s+
        adca    #0
        ldx     ,s
        subd    #1                      ; the bytes: all but the last sector
        bcs     di5a                    ; full, then the last's own count
        addb    14,x                    ; (DTMP 256s, DTMP+2 ones)
        adca    #0
        std     DTMP
        lda     15,x
        bra     di5b
di5a    clra                            ; none at all
        clrb
        std     DTMP
di5b    sta     DTMP+2
        ldb     #8
        lbsr    DPNUM
        jsr     PRCR
        puls    x
        tst     DEVNUM                  ; a screenful: wait for a key
        bne     di7
        inc     DCNT
        lda     DCNT
        cmpa    #14
        blo     di7
        clr     DCNT
        ldx     #moremsg
        jsr     STROUT
        jsr     KEYIN
        cmpa    #3
        lbeq    STOP
        ldb     #7
di6     lda     #8                      ; MORE... rubbed out
        jsr     CHROUT
        decb
        bne     di6
di7     lbsr    DFNEXT
        lbra    di2
di8     lbsr    DFREEN                  ; then what is left
        pshs    b
        clra
        jsr     PRTUNS
        ldx     #freem1
        jsr     STROUT
        puls    b
        lda     #9
        mul
        std     DTMP
        clr     DTMP+2
        clrb
        bsr     DPNUM
        ldx     #freem2
        jmp     STROUT
diprt   lda     ,x+
        jsr     CHROUT
        decb
        bne     diprt
        rts
moremsg fcc     "MORE..."
        fcb     0
freem1  fcc     " GRANULES FREE ("
        fcb     0
freem2  fcc     " BYTES)"
        fcb     13,0

; DPNUM: the 24-bit number in DTMP-DTMP+2 in decimal, right-aligned in B
; columns (0: as it is).  DTMP is lost.
DPNUM   stb     DTMP+3
        lda     #$FF                    ; a mark under the digits
        pshs    a
dp1     clra                            ; divide by 10: A the remainder
        ldb     #24
dp2     lsl     DTMP+2
        rol     DTMP+1
        rol     DTMP
        rola
        cmpa    #10
        blo     dp3
        suba    #10
        inc     DTMP+2
dp3     decb
        bne     dp2
        adda    #'0'
        pshs    a
        dec     DTMP+3
        lda     DTMP
        ora     DTMP+1
        ora     DTMP+2
        bne     dp1
dp4     tst     DTMP+3                  ; spaces first
        ble     dp5
        lda     #' '
        jsr     CHROUT
        dec     DTMP+3
        bra     dp4
dp5     puls    a                       ; then the digits
        cmpa    #$FF
        beq     dp9
        jsr     CHROUT
        bra     dp5
dp9     rts

; DFREEN: the free granules in drive DCDRV's FAT (FATBUF), in B
DFREEN  ldx     #FATBUF
        clrb
        lda     #68
        pshs    a
fn1     lda     ,x+
        inca                            ; $FF: free
        bne     fn2
        incb
fn2     dec     ,s
        bne     fn1
        puls    a,pc

; DRIVE n: the drive used when a name gives none
DRIVE   jsr     GETBYT
        cmpb    #3
        lbhi    FCERR
        stb     DEFDRV
        rts

; KILL "name": a pattern takes every file it fits, naming each
KILL    lda     #1
        ldx     #extbas
        lbsr    DFNAMW
        lda     DWILD
        sta     DSHOW
        clr     DCNT
        lbsr    DFIND
ki0     bcc     ki1
        tst     DCNT
        bne     ki9
        ldb     #ERR_NE
        jmp     ERROR
ki1     inc     DCNT
        tst     DSHOW
        bpl     ki2
        lbsr    DSHOWN
ki2     lbsr    dkill
        lbsr    DFNEXT
        bra     ki0
ki9     rts

; COPY "from" TO "to": a file to another name or drive, type and all.  A
; pattern copies every file it fits, naming each; "?" in "to" (or no name
; at all) keeps that part of each one's name: COPY "*.BAS" TO "*.BAK",
; COPY "*.*" TO ":1".  "to" has the extension of "from" if it gives none.
COPY    lda     #1
        ldx     #extbas
        lbsr    DFNAMW
        lda     DWILD
        sta     DSHOW
        ldu     #DOLDNM
        lbsr    rnsave
        lda     #TOKTO
        jsr     SYNCHR
        lda     #3
        ldx     #extany
        lbsr    DFNAMW
        ldu     #DNEWNM
        lbsr    rnsave
        clr     DCNT
        ldx     #DOLDNM
        lbsr    rnback
        lbsr    DFIND
cp1     bcc     cp2
        tst     DCNT
        bne     ki9
        ldb     #ERR_NE
        jmp     ERROR
cp2     lda     DFIDX                   ; where it is, to go on from
        sta     DCIDX
        inc     DCNT
        tst     DSHOW
        bpl     cp2a
        lbsr    DSHOWN
cp2a    ldu     #DCSRC                  ; its name
        ldb     #11
cp3     lda     ,x+
        sta     ,u+
        decb
        bne     cp3
        ldd     ,x                      ; its type and ASCII flag
        std     DCTYP
        lda     DOLDNM+11
        sta     ,u
        ldx     #DCSRC                  ; the new name: the pattern's "?"s
        ldu     #DNEWNM                 ; from the old
        ldy     #DNAMBF
        clr     DTMP                    ; (it differs)
cp4     lda     ,u+
        cmpa    #'?'
        bne     cp5
        lda     ,x
cp5     cmpa    ,x+
        beq     cp6
        inc     DTMP
cp6     sta     ,y+
        cmpy    #DNAMBF+11
        blo     cp4
        lda     ,u                      ; its drive
        sta     ,y
        cmpa    ,x
        bne     cp7
        tst     DTMP
        bne     cp7
        ldb     #ERR_AE                 ; onto itself
        jmp     ERROR
cp7     ldx     #FCB3                   ; the new file
        ldd     DCTYP
        lbsr    DOPENO
        ldx     #DCSRC                  ; the old
        lbsr    rnback
        ldx     #FCB0
        lbsr    DOPENI
cp8     ldx     #FCB0                   ; every byte across
        stx     DFCB
        lbsr    DGETC
        bcs     cp9
        ldx     #FCB3
        stx     DFCB
        lbsr    DPUTC
        bra     cp8
cp9     lbsr    DCLOSE
        ldx     #FCB3
        stx     DFCB
        lbsr    DCLOSE
        ldx     #DOLDNM                 ; and the next that fits
        lbsr    rnback
        lda     DCIDX
        sta     DFIDX
        lbsr    DFNEXT
        lbra    cp1

; RENAME "old" TO "new"
RENAME  ldx     #extbas
        lbsr    DFNAME
        ldu     #DOLDNM
        bsr     rnsave
        lda     #TOKTO
        jsr     SYNCHR
        ldx     #extbas
        lbsr    DFNAME
        ldu     #DNEWNM
        bsr     rnsave
        lbsr    DFIND                   ; the new name must be free
        bcs     rn2
        ldb     #ERR_AE
        jmp     ERROR
rn2     ldx     #DOLDNM                 ; the old one must be there
        ldu     #DNAMBF
        ldb     #12
rn3     lda     ,x+
        sta     ,u+
        decb
        bne     rn3
        lbsr    DFIND
        bcc     rn5
        ldb     #ERR_NE
        jmp     ERROR
rn5     ldu     #DNEWNM                 ; the new name into its entry
        ldb     #11
rn6     lda     ,u+
        sta     ,x+
        decb
        bne     rn6
        lbra    DDIRPUT
rnsave  ldx     #DNAMBF                 ; DNAMBF and its drive to U
rnback1 ldb     #12
rns1    lda     ,x+
        sta     ,u+
        decb
        bne     rns1
        rts
rnback  ldu     #DNAMBF                 ; ... and X's back
        bra     rnback1

; LOAD "name"[,R] / LOADM "name"[,offset]
LOAD    cmpa    #'M'
        lbeq    LOADM
        ldx     #extbas
        lbsr    DFNAME
        clr     DTMP+3                  ; ,R?  Read before the load: an ASCII
        jsr     GETCCH                  ; one goes through LINBUF and CHARAD
        beq     lo1
        jsr     CKCOMA
        cmpa    #'R'
        lbne    SNERR
        jsr     GETNCH
        inc     DTMP+3
lo1     bsr     dload
        tst     DTMP+3
        beq     lo9
dorun   ldx     #nulbyt                 ; RUN, from the start (A not a quote,
        stx     CHARAD                  ; or RUN's hook would take it for a
        clra                            ; name)
        jmp     RUN
lo9     jmp     OKLOOP
nulbyt  fcb     0

; dload: the program DNAMBF into memory, in either form
dload   ldx     #FCB0
        lbsr    DOPENI
        ldx     #FCB0
        lda     FC_TYPE,x
        lbne    FMERR                   ; not a program
        jsr     NEWPGM
        ldx     #FCB0                   ; (NEWPGM moves X)
        tst     FC_ASC,x
        bne     ldasc
        lbsr    DGETC                   ; $FF, the length
        bcs     ldbad
        cmpa    #$FF
        bne     ldbad
        lbsr    DGETC
        sta     DTMP
        lbsr    DGETC
        sta     DTMP+1
        ldy     TXTTAB
        ldd     DTMP
        addd    TXTTAB
        jsr     ROOM                    ; room for it?
ld1     ldd     DTMP
        beq     ld2
        subd    #1
        std     DTMP
        lbsr    DGETC
        bcs     ldbad
        sta     ,y+
        bra     ld1
ld2     sty     VARTAB
        jsr     RELINK
        jsr     CLRVAR
        bra     ldcls
ldbad   jsr     NEWPGM
        jmp     FDERR                   ; bad file data
ldasc   lda     #SYSDEV                 ; each line as if typed
        sta     DEVNUM
        bsr     merge
        clr     DEVNUM
ldcls   ldx     #FCB0
        stx     DFCB
        lbra    DCLOSE
merge   jsr     CINLIN                  ; a line from the file into LINBUF
        bcs     mg9
        ldx     #LINBUF-1
        stx     CHARAD
        jsr     GETNCH
        bcc     merge                   ; no line number: ignored
        jsr     LINNUM
        jsr     CRUNCH
        jsr     INSLIN
        bra     merge
mg9     rts

; MERGE "name": an ASCII program's lines into the one in memory
MERGE   ldx     #extbas
        lbsr    DFNAME
        ldx     #FCB0
        lbsr    DOPENI
        ldx     #FCB0
        tst     FC_ASC,x
        lbeq    FMERR
        lda     #SYSDEV
        sta     DEVNUM
        bsr     merge
        clr     DEVNUM
        bsr     ldcls
        jmp     OKLOOP

; SAVE "name"[,A] / SAVEM "name",start,end,run
SAVE    cmpa    #'M'
        lbeq    SAVEM
        ldx     #extbas
        lbsr    DFNAME
        jsr     GETCCH
        beq     sv1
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
        bra     ldcls
sv1     ldx     #FCB0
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
sv2     cmpx    VARTAB
        lbeq    ldcls
        lda     ,x+
        lbsr    DPUTC
        bra     sv2

; LOADM "name"[,offset]
LOADM   jsr     GETNCH                  ; past the M
        ldx     #extbin
        lbsr    DFNAME
        clra
        clrb
        std     DTMP+2                  ; the offset
        jsr     GETCCH
        beq     lm1
        jsr     CKCOMA
        jsr     FRMNUM
        jsr     UINTA0
        std     DTMP+2
lm1     ldx     #FCB0
        lbsr    DOPENI
lm2     lbsr    DGETC                   ; a block: 0, or the end: $FF
        lbcs    ldbad
        tsta
        bne     lm5
        bsr     lmword                  ; its length
        tfr     d,y
        bsr     lmword                  ; its address
        addd    DTMP+2
        tfr     d,x
lm3     leay    ,y
        beq     lm2
        pshs    x
        lbsr    DGETC
        puls    x
        lbcs    ldbad
        sta     ,x+
        leay    -1,y
        bra     lm3
lm5     cmpa    #$FF
        lbne    ldbad
        bsr     lmword                  ; (0)
        bsr     lmword                  ; where it runs
        addd    DTMP+2
        std     EXECJP
        lbra    ldcls
lmword  pshs    x,y
        lbsr    DGETC
        sta     DTMP
        lbsr    DGETC
        tfr     a,b
        lda     DTMP
        puls    x,y,pc

; SAVEM "name",start,end,run
SAVEM   jsr     GETNCH                  ; past the M
        ldx     #extbin
        lbsr    DFNAME
        bsr     smarg                   ; start
        pshs    d
        bsr     smarg                   ; end
        pshs    d
        bsr     smarg                   ; run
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
sm1     lda     ,x+
        lbsr    DPUTC
        cmpx    2,s
        bls     sm1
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
        lbra    ldcls
smarg   jsr     CKCOMA
        jsr     FRMNUM
        jmp     UINTA0

; WRITE [#n,] items: strings in quotes, commas between, a new line after
WRITE   jsr     GETCCH
        cmpa    #'#'
        bne     wr1
        jsr     DEVSEL
wr1     jsr     GETCCH
        beq     wr9
wr2     jsr     FRMEVL
        tst     VALTYP
        bne     wr4
        jsr     FOUT                    ; a number (X), without its leading space
        lda     ,x
        cmpa    #' '
        bne     wr3
        leax    1,x
wr3     jsr     STROUT
        bra     wr5
wr4     lda     #'"'
        jsr     CHROUT
        jsr     FRESTR
        jsr     STRPRT
        lda     #'"'
        jsr     CHROUT
wr5     jsr     GETCCH
        cmpa    #','
        bne     wr9
        jsr     CHROUT
        jsr     GETNCH
        bra     wr2
wr9     jsr     PRCR
        clr     DEVNUM
        rts

; VERIFY ON|OFF: writes are always checked by the controller here
VERIFY  jsr     GETCCH
        beq     vf9
        jmp     GETNCH
vf9     rts

; UNLOAD [drive]: close the files on a drive
UNLOAD  lda     DEFDRV
        jsr     GETCCH
        beq     ul1
        jsr     GETBYT
        tfr     b,a
ul1     pshs    a
        ldx     #FCB1
        bsr     ul2
        ldx     #FCB2
        bsr     ul2
        puls    a,pc
ul2     lda     FC_DRV,x
        cmpa    2,s
        bne     ul9
        stx     DFCB
        lbra    DCLOSE
ul9     rts

; DSKINI drive: an empty FAT and directory (the Nano's disk images are
; already formatted; this is what makes one empty)
DSKINI  jsr     GETBYT
        cmpb    #3
        lbhi    FCERR
        stb     DCDRV
        ldx     #DBUF0
        lda     #$FF
dsi1    sta     ,x+
        cmpx    #DBUF0+256
        blo     dsi1
        ldb     #2                      ; the FAT and the nine directory
dsi2    pshs    b                       ; sectors
        lda     #17
        ldx     #DBUF0
        jsr     DWRITE
        puls    b
        incb
        cmpb    #12
        blo     dsi2
        lda     #$FF
        sta     FATDRV
        rts

; FREE(drive): the free granules
FREE    jsr     FNARG
        jsr     INTA0
        cmpd    #3
        lbhi    FCERR
        stb     DCDRV
        jsr     DGETFAT
        lbsr    DFREEN
        clra
        jmp     GIVABF

        ; NANO DOS must not reach $E000
        ifgt    *-$E000
        error   "NANO DOS is past 8 KB"
        endc
