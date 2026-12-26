; ---------------------------------------------------------------------------
; cassette.asm -- the cassette: bits, blocks, and the statements that use it
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The tape format is the CoCo's, so that tapes written here load on any
; CoCo and theirs load here.  Each bit is one full cycle of a tone: 2400 Hz
; for a 1, 1200 Hz for a 0, least significant bit first.  A block is
;     $55 ... (leader)   $3C (sync)   type   length   data   checksum   $55
; with the checksum the sum of type, length and data.  Types: 0 the file's
; name block, 1 data, $FF the end of the file.  A name block holds the name
; (8 characters), the file type (0 BASIC, 1 data, 2 machine code), $FF if
; ASCII, $FF if the blocks have gaps between them, and the exec and load
; addresses.
;
; Reading times each half cycle of the cassette input bit (PIA1 PA0) with a
; 16-cycle loop, counts below CMPMID being the short halves of a 1.  A bit
; is two halves of the same length; in the leader, two that differ mean
; the reader has been looking at the wrong half, and it slips by one.

; --- the motor ------------------------------------------------------------
CASON   lda     PIA1AC                  ; CA2 high
        ora     #8
        sta     PIA1AC
        ldx     #0                      ; ~0.5 s for the deck to come up to
cdly    leax    -1,x                    ; speed (64K x 8 cycles)
        bne     cdly
        rts
CASOFF  lda     PIA1AC
        anda    #$F7
        sta     PIA1AC
        andcc   #$AF                    ; interrupts back on
        rts

; MOTOR ON|OFF
MOTOR   cmpa    #TOKOFF
        beq     mot1
        lda     #TOKON
        lbsr    SYNCHR
        lbra    CASON
mot1    jsr     GETNCH
        bra     CASOFF

; --- reading -----------------------------------------------------------------
; RDHALF: time to the next change of the cassette input.  A = 1 for a short
; half (a 1), 0 for a long one; B the count, 2 added for the time it takes
; to get here from the last edge.  2400 Hz halves count about 12, 1200 Hz
; ones about 23.
RDHALF  ldb     #2
rh1     incb                            ; 16 cycles a time round
        lda     PIA1A
        eora    CBTPHA
        lsra
        bcc     rh1
        com     CBTPHA                  ; the level it changed to
rhcls   cmpb    CMPMID
        lda     #0
        rola
        rts

; RDBIT: C = the next bit.  The first half is only waited through: the
; time spent since the last bit (storing a byte, the checksum) comes out of
; it.  The second half, timed from the edge in the middle, decides.
RDBIT   bsr     RDHALF
        bsr     RDHALF
        lsra
        rts
; SYNCBT: the same, but making sure of the step: two halves that differ
; mean the reader is a half out, so it slips one.  Used in the leader.
SYNCBT  bsr     RDHALF
syb1    addb    #3                      ; it started late: the time since
        bsr     rhcls                   ; the last bit came out of it
        pshs    a
        bsr     RDHALF
        cmpa    ,s+
        bne     syb1
        lsra
        rts

; RDBYTE: A = the next byte, least significant bit first
RDBYTE  lda     #$80                    ; a marker bit: when it falls out, 8 done
        pshs    a
rby1    bsr     RDBIT
        ror     ,s
        bcc     rby1
        puls    a,pc

; CSRDON: the motor on, and into the leader
CSRDON  orcc    #$50
        lbsr    CASON
        ; 64 bits of alternating leader in a row
        ldd     #$4000                  ; 0,s the count, 1,s the last bit
        pshs    d
crd1    bsr     SYNCBT
        lda     #0
        rola
        tfr     a,b
        eora    1,s                     ; 1 if it alternates
        stb     1,s
        tsta
        bne     crd2
        lda     #64                     ; not alternating: start again
        sta     ,s
        bra     crd1
crd2    dec     ,s
        bne     crd1
        puls    d,pc

; BLKIN: read a block into CBUFAD.  BLKTYP and BLKLEN are set, and CSRERR:
; 0 fine, 1 a checksum error, 2 a byte that would not store (not RAM).  Z
; set if fine.
BLKIN   orcc    #$50
        clr     CSRERR
        clra                            ; find the sync byte, bit by bit
        pshs    a
bk1     bsr     RDBIT
        ror     ,s
        lda     ,s
        cmpa    #$3C
        bne     bk1
        leas    1,s
        bsr     RDBYTE
        sta     BLKTYP
        bsr     RDBYTE
        sta     BLKLEN
        adda    BLKTYP
        sta     CCKSUM
        ldx     CBUFAD
        ldb     BLKLEN
        beq     bk3
bk2     pshs    b
        bsr     RDBYTE
        sta     ,x
        cmpa    ,x+
        beq     bk2a
        lda     #2
        sta     CSRERR
bk2a    adda    CCKSUM
        sta     CCKSUM
        puls    b
        decb
        bne     bk2
bk3     bsr     RDBYTE
        cmpa    CCKSUM
        beq     bk9
        tst     CSRERR
        bne     bk9
        inc     CSRERR
bk9     tst     CSRERR
        rts

; --- writing --------------------------------------------------------------------
; WRBYTE: A to tape, each bit one cycle through the DAC.  All kept.
WRBYTE  pshs    a,b,x
        pshs    a                       ; a copy to shift
        ldb     #8
wb1     lsr     ,s
        ldx     #42                     ; 1200 Hz
        bcc     wb2
        ldx     #19                     ; 2400 Hz
wb2     lda     #$FE
        bsr     whalf
        lda     #$02
        bsr     whalf
        decb
        bne     wb1
        puls    a
        puls    a,b,x,pc
whalf   sta     PIA1A
        pshs    x
wh1     leax    -1,x
        bne     wh1
        puls    x,pc

; WRTLDR: the motor on, and the leader
WRTLDR  orcc    #$50
        lbsr    CASON
        ldx     SYNCLN
wl1     lda     #$55
        bsr     WRBYTE
        leax    -1,x
        bne     wl1
        rts

; BLKOUT: write the block at CBUFAD: BLKTYP, BLKLEN
BLKOUT  orcc    #$50
        lda     #$55
        bsr     WRBYTE
        lda     #$3C
        bsr     WRBYTE
        lda     BLKTYP
        bsr     WRBYTE
        lda     BLKLEN
        bsr     WRBYTE
        adda    BLKTYP
        sta     CCKSUM
        ldx     CBUFAD
        ldb     BLKLEN
        beq     bo2
bo1     lda     ,x+
        bsr     WRBYTE
        adda    CCKSUM
        sta     CCKSUM
        decb
        bne     bo1
bo2     lda     CCKSUM
        bsr     WRBYTE
        lda     #$55
        bra     WRBYTE

; --- files --------------------------------------------------------------------
; CFNAME: an optional "name" into CFNBUF: its length, then 8 characters
; padded with spaces.  Length 0: any file.
CFNAME  ldx     #CFNBUF+1
        ldd     #$0820
cfn1    stb     ,x+                     ; spaces
        deca
        bne     cfn1
        clr     CFNBUF
        jsr     GETCCH
        beq     cfn9
        cmpa    #','
        beq     cfn9
        lbsr    FRMSTR
        lbsr    FRESTR                  ; X = the name, B its length
        cmpb    #8
        bls     cfn2
        ldb     #8
cfn2    stb     CFNBUF
        ldu     #CFNBUF+1
        exg     x,u
        lbra    MEMMOV                  ; B bytes from U to X
cfn9    rts

; NAMBLD: find the name block of the file named in CFNBUF (any, if none)
; on a cleared screen, showing S while searching (flashing at each block)
; and F and the name when it is found.  NAMBLK: the same, showing nothing.
; The block is left at CASBUF.
NAMBLD  lbsr    CLRSCN
        ldx     #VIDRAM+10              ; printing carries on after the name
        stx     CURPOS
        lda     #'S'
        sta     VIDRAM
        sta     CPERTM                  ; CPERTM: showing it
        fcb     $8C                     ; CMPX #: skip the CLR
NAMBLK  clr     CPERTM
        lbsr    CBFSET
        lbsr    CSRDON
nb2     tst     CPERTM
        beq     nb2a
        lda     VIDRAM                  ; the S flashes
        eora    #$40
        sta     VIDRAM
nb2a    lbsr    BLKIN
        bne     nb2                     ; a bad block: keep looking
        tst     BLKTYP
        bne     nb2                     ; not a name block
        tst     CPERTM
        beq     nb4
        ldx     #VIDRAM+2               ; the name
        ldu     #CASBUF
        ldb     #8
nb3     lda     ,u+
        cmpa    #$40                    ; as the screen shows it
        bhs     nb3a
        ora     #$40
nb3a    sta     ,x+
        decb
        bne     nb3
nb4     ldb     CFNBUF
        beq     nb8                     ; any file will do
        ldx     #CASBUF
        ldu     #CFNBUF+1
nb5     lda     ,x+
        cmpa    ,u+
        bne     nb2
        decb
        bne     nb5
nb8     tst     CPERTM
        beq     nb9
        lda     #'F'                    ; found
        sta     VIDRAM
nb9     lbra    CASOFF

; the name block's fields
NBTYPE  equ     CASBUF+8
NBASCI  equ     CASBUF+9
NBGAP   equ     CASBUF+10
NBEXEC  equ     CASBUF+11
NBLOAD  equ     CASBUF+13

; CLOAD ["name"]  /  CLOADM ["name"][,offset]
CLOAD   cmpa    #'M'
        beq     CLOADM
        lbsr    CFNAME
        lbsr    NAMBLD
        lda     NBTYPE
        lbne    FMERR                   ; only a BASIC program
        tst     NBASCI
        bne     cldasc
        ; a tokenized program: the data blocks straight to TXTTAB
        lbsr    NEWPGM
        ldx     TXTTAB
        lbsr    RDFILE
        stx     VARTAB
        lbsr    RELINK
        lbsr    CLRVAR
        lbra    OKLOOP
cldasc  ; an ASCII program: each line entered as if typed
        lbsr    NEWPGM
        lda     #-1
        sta     DEVNUM
        lda     #1
        sta     FILSTA
        clr     CINCTR
        clr     CINBFL
cla1    lbsr    CINLIN                  ; a line from the tape into LINBUF
        bcs     cla9                    ; the end
        ldx     #LINBUF-1
        stx     CHARAD
        jsr     GETNCH
        bcc     cla1                    ; no line number: ignored
        lbsr    LINNUM
        lbsr    CRUNCH
        lbsr    INSLIN
        bra     cla1
cla9    clr     DEVNUM
        clr     FILSTA
        lbra    OKLOOP

CLOADM  jsr     GETNCH
        lbsr    CFNAME
        ldx     #0                      ; the offset
        jsr     GETCCH
        beq     clm1
        lbsr    COMNUM
        lbsr    UINTA0
        tfr     d,x
clm1    pshs    x
        lbsr    NAMBLD
        lda     NBTYPE
        cmpa    #2
        lbne    FMERR
        ldd     NBEXEC
        addd    ,s
        std     EXECJP
        ldd     NBLOAD
        addd    ,s++
        tfr     d,x
        bsr     RDFILE
        lbra    CASOFF

; RDFILE: the file's data blocks into memory from X, to its end block.  X
; is left after the last byte.  ?IO on a bad block.
RDFILE  pshs    x
        lbsr    CSRDON
rf1     ldx     ,s
        stx     CBUFAD
        lbsr    BLKIN
        lbne    IOERR
        lda     BLKTYP
        bmi     rf9                     ; the end block
        stx     ,s                      ; (BLKIN leaves X past the data)
        bra     rf1
rf9     lbsr    CASOFF
        puls    x,pc

; CSAVE ["name"][,A]  /  CSAVEM "name",start,end,exec
CSAVE   cmpa    #'M'
        beq     CSAVEM
        lbsr    CFNAME
        clrb                            ; binary
        jsr     GETCCH
        beq     csv1
        lbsr    CKCOMA
        lda     #'A'
        lbsr    SYNCHR
        decb                            ; ASCII
csv1    clra                            ; a BASIC program
        tstb
        bne     csvasc
        lbsr    WRNAME
        ldx     TXTTAB
        ldd     VARTAB
        bra     WRFILE
csvasc  ; LIST it to the tape as a data file
        lbsr    WRNAME
        lda     #-1
        sta     DEVNUM
        lda     #2
        sta     FILSTA
        clr     CINCTR
        clra
        clrb
        std     BINVAL
        lbsr    LISTAL
        lbra    CLOSE1

CSAVEM  jsr     GETNCH
        lbsr    CFNAME
        bsr     cmarg                   ; start
        pshs    d
        bsr     cmarg                   ; end
        pshs    d
        bsr     cmarg                   ; exec
        std     NBEXEC
        ldd     2,s
        std     NBLOAD
        lda     #2
        clrb
        bsr     WRNAM2
        puls    d
        addd    #1                      ; the end is inclusive
        puls    x
        bra     WRFILE
cmarg   lbsr    COMNUM
        lbra    UINTA0

; WRNAME: the name block for file type A, B = $FF for ASCII: leader, block,
; then the motor stops for the gap.  WRNAM2 keeps the exec and load
; addresses already set.
WRNAME  ldx     #0
        stx     NBEXEC
        stx     NBLOAD
WRNAM2  sta     NBTYPE
        stb     NBASCI
        stb     NBGAP                   ; ASCII files are written in gaps
        ldx     #CASBUF
        ldu     #CFNBUF+1
        ldb     #8
wn1     lda     ,u+
        sta     ,x+
        decb
        bne     wn1
        lbsr    CBFSET
        clr     BLKTYP
        lda     #15
        sta     BLKLEN
        lbsr    WRTLDR
        lbsr    BLKOUT
        lbra    CASOFF

; WRFILE: memory from X up to D as data blocks of 255, then the end block
WRFILE  pshs    d
        pshs    x
        lbsr    WRTLDR
        puls    x
wf1     stx     CBUFAD
        ldd     ,s
        pshs    x
        subd    ,s++                    ; what is left
        tsta
        bne     wf2
        tstb
        beq     wf3
        cmpb    #255
        bls     wf2a
wf2     ldb     #255
wf2a    stb     BLKLEN
        lda     #1
        sta     BLKTYP
        lbsr    BLKOUT                  ; (X is left past the block)
        bra     wf1
wf3     leas    2,s
WREND   lda     #$FF                    ; the end block
        sta     BLKTYP
        clr     BLKLEN
        lbsr    BLKOUT
        lbra    CASOFF

; SKIPF ["name"]: past the named file (or the next one) on the tape
SKIPF   lbsr    CFNAME
        lbsr    NAMBLD
        lbsr    CSRDON
sk1     lbsr    CBFSET
        lbsr    BLKIN
        lda     BLKTYP
        bpl     sk1
        lbra    CASOFF

; --- data files: OPEN "I"|"O",#-1,"name" -------------------------------------
OPEN    jsr     RVEC0                   ; hook
        lbsr    FRMSTR
        lbsr    FRESTR
        lda     ,x                      ; I or O
        pshs    a
        lbsr    CKCOMA
        lda     #'#'
        lbsr    SYNCHR
        lbsr    FRMNUM
        lbsr    INTM1
        lbne    FCERR                   ; only the cassette here
        lbsr    CKCOMA
        lbsr    CFNAME
        tst     FILSTA
        lbne    AOERR
        puls    a
        cmpa    #'I'
        beq     OPNIN
        cmpa    #'O'
        lbne    FMERR
        lda     #1                      ; a data file, ASCII, in gaps
        ldb     #$FF
        lbsr    WRNAME
        lda     #2
        sta     FILSTA
        clr     CINCTR
        rts
OPNIN   lbsr    NAMBLK
        lda     #1
        sta     FILSTA
        clr     CINCTR
        clr     CINBFL
        rts

; CLOSE [[#]n [,[#]n ...]]: -1 (or none given) the cassette file: an
; output file's last block and its end block.  Other devices hold nothing.
CLOSE   jsr     RVEC7                   ; hook
        jsr     GETCCH
        beq     CLOSE1                  ; CLOSE: all of them
clo1    cmpa    #'#'
        bne     clo2
        jsr     GETNCH
clo2    lbsr    FRMNUM
        lbsr    INTM1
        bne     clo3
        bsr     CLOSE1
clo3    lbsr    CCHCOM
        bne     cl9
        jsr     GETNCH
        bra     clo1
CLOSE1  lda     FILSTA
        clr     FILSTA
        clr     DEVNUM
        cmpa    #2
        bne     cl9
        bsr     cflush
        lbsr    WRTLDR
        lbra    WREND
cl9     rts
; cflush: the buffered characters as a data block (in its own gap)
cflush  ldb     CINCTR
        beq     cl9
        stb     BLKLEN
        lda     #1
        sta     BLKTYP
        lbsr    CBFSET
        lbsr    WRTLDR
        lbsr    BLKOUT
        clr     CINCTR
        lbra    CASOFF

; casout: A into the output buffer, a block written when it fills
casout  ldb     FILSTA
        cmpb    #2
        lbne    FMERR
        ldx     #CASBUF
        ldb     CINCTR
        sta     b,x
        incb
        stb     CINCTR
        cmpb    #255
        beq     cflush
        rts

; CASIN: the next character from the input file in A; C set at the end.
; B and X are not kept.  A disk ROM reads its own files through the hook.
CASIN   jsr     RVEC4                   ; hook
        lda     FILSTA
        cmpa    #1
        lbne    FMERR
        tst     CINBFL
        bne     ci8
        ldb     CINCTR
        bne     ci2
        ; the next block
        lbsr    CBFSET
        stx     CINPTR
        lbsr    CSRDON
        lbsr    BLKIN
        lbne    IOERR
        lbsr    CASOFF
        ldb     BLKLEN
        stb     CINCTR
        lda     BLKTYP
        bpl     CASIN
        com     CINBFL                  ; the end block
ci8     lbra    SECRTS
ci2     ldx     CINPTR
        lda     ,x+
        stx     CINPTR
        dec     CINCTR
        lbra    CLCRTS

; CINLIN: a line from the cassette into LINBUF, NUL terminated.  C set if
; the file had ended.
CINLIN  ldx     #LINBUF
cil1    pshs    x
        bsr     CASIN
        puls    x
        bcs     cil8
        cmpa    #13
        beq     cil9
        cmpx    #LINBUF+LBUFMX
        bhs     cil1
        sta     ,x+
        bra     cil1
cil8    cmpx    #LINBUF                 ; a last line without its CR
        beq     cil10
cil9    clr     ,x
        lbra    CLCRTS
cil10   lbra    SECRTS

; EOF(-1): -1 when nothing more can be read
EOF     lbsr    FNARG
        jsr     RVEC14                  ; hook
        lbsr    INTM1
        lbne    FCERR
        lda     FILSTA
        cmpa    #1
        lbne    FMERR
        tst     CINCTR
        bne     eof0
        tst     CINBFL
        bne     eof1
        lbsr    CASIN                   ; fetch the next block
        bcs     eof1
        inc     CINCTR                  ; and put the character back
        ldx     CINPTR
        leax    -1,x
        stx     CINPTR
eof0    clrb
        bra     eof2
eof1    ldb     #$FF
eof2    sex
        lbra    GIVABF
