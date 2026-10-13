; ===========================================================================
; load.asm -- a level off the disk, and the level built in the extended memory
;
; dkload runs with Disk BASIC's ROM in and the direct page at 0, as BASIC
; left it: the ROM's own sector routine (DSKCON, through $C004) reads the
; directory, the FAT and the file's sectors one at a time, and the file's
; records go straight into the extended memory.  A record is an address (3
; bytes), a count (2) and the bytes; a count of 0 ends the file.  Its own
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
dk_state equ    DKV+11          ; 0 a header, 1 its bytes, 2 done
dk_hi   equ     DKV+12          ; header bytes so far
dk_hdr  equ     DKV+13          ; 5
dk_name equ     DKV+18          ; the file's name (2)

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
        cmpb    #5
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
        sta     >dk_state
        bra     dp0
dp4     cmpa    #2
        beq     dp9
        ldu     #XMD
dp5     lda     ,x+             ; the record's bytes
        sta     ,u
        ldd     >dk_cnt
        subd    #1
        std     >dk_cnt
        beq     dp6
        cmpx    >dk_end
        blo     dp5
        rts
dp6     clr     >dk_state
        bra     dp0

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
dkfail  pshs    x
        jsr     txtclr
        puls    x
        ldu     #TEXT+32*7
dkf0    lda     ,x+
        beq     dkf1
        cmpa    #13
        beq     dkf2
        anda    #$3F            ; light on dark
        sta     ,u+
        bra     dkf0
dkf2    tfr     u,d
        addd    #31
        andb    #$E0
        tfr     d,u
        bra     dkf0
dkf1    bra     dkf1

s_nofile fcc    "NANO BROS.: A LEVEL FILE IS NOT"
        fcb     13
        fcc     "ON THE DISK IN THE DEFAULT DRIVE."
        fcb     0
s_dkerr fcc     "NANO BROS.: A DISK ERROR WHILE"
        fcb     13
        fcc     "READING A LEVEL."
        fcb     0

; ---------------------------------------------------------------------------
; the text screen: black, for the WORLD screens and the messages
txtclr  ldx     #TEXT
        lda     #$80            ; a black block
tc1     sta     ,x+
        cmpx    #TEXT+512
        bne     tc1
        jsr     vsync           ; (the change of screen between pictures)
        clr     VDG             ; text, colour set 0
        sta     $FFC0           ; SAM V = 000
        sta     $FFC2
        sta     $FFC4
        lda     #TEXT/512
        jmp     setf

; wscreen: WORLD 1-n, while a level loads
wscreen jsr     txtclr
        ldx     #s_world
        ldu     #TEXT+32*7+11
ws1     lda     ,x+
        beq     ws2
        anda    #$3F
        sta     ,u+
        bra     ws1
ws2     lda     >lev
        adda    #'0'
        anda    #$3F
        sta     -1,u
        rts
s_world fcc     "WORLD 1-0"
        fcb     0

; ---------------------------------------------------------------------------
; levcopy: the level's data out of the extended memory into its places
levcopy lda     #XDAT>>16
        ldx     #LD_W
        jsr     xset
        lda     XMD
        sta     <lw
        lda     XMD
        sta     <lmode
        lda     XMD
        sta     <lsky
        sta     <lskyw
        sta     <lskyw+1
        lda     #XDAT>>16       ; the bonus room: where it starts, the pipes
        ldx     #10
        jsr     xset
        ldx     #lmain          ; (and the bridge's block)
        ldb     #6
lc1     lda     XMD
        sta     ,x+
        decb
        bne     lc1
        lda     #XDAT>>16
        ldx     #LD_FLAGS
        ldu     #FLAGS
        ldy     #64+2048        ; the flags, then the blocks (TGFX follows)
        jsr     xget
        lda     #XDAT>>16
        ldx     #LD_MAP
        ldu     #MAP
        ldy     #192*16
        jsr     xget
        lda     #XDAT>>16
        ldx     #LD_EN
        ldu     #ENLIST
        ldy     #256
        jmp     xget

; xset: the port to A:X.  xget: Y bytes from A:X to U
xset    sta     XM0
        stx     XM1
        rts
xget    bsr     xset
        ldx     #XMD
        tfr     y,d             ; eight a time round, then the rest
        andb    #7
        stb     <xgr
        tfr     y,d
        lsra
        rorb
        lsra
        rorb
        lsra
        rorb
        tfr     d,y
        leay    ,y              ; (TFR sets no flags; LEAY sets Z)
        beq     xg2
xg1     lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        lda     ,x
        sta     ,u+
        leay    -1,y
        bne     xg1
xg2     ldb     <xgr
        beq     xg9
xg3     lda     ,x
        sta     ,u+
        decb
        bne     xg3
xg9     rts

; ---------------------------------------------------------------------------
; levbuild: every cell that is not plain sky, drawn in its eight positions
; into the extended memory, and the masks that say which they are.
;
; A cell (column c, row b) shows, in position v, pixels v..7 of block
; (c, b) and 0..v-1 of the one to its right.  Its 256 bytes are the eight
; positions, 32 bytes each: 16 rows of two bytes.  Cells are made a row at
; a time, so the long runs of one pair of blocks (the ground) are made once
; and written again.
levbuild ldx    #MASKS
        ldd     #0
lb0     std     ,x++
        cmpx    #MASKS+8*384
        bne     lb0
        ldx     #PAIRID         ; no pair of blocks made yet
        ldd     #$FFFF
lb0a    std     ,x++
        cmpx    #PAIRID+8192
        bne     lb0a
        ldd     #0
        std     <nblk
        clr     <bt1            ; pair 0: the sky beside itself (the
        clr     <bt2            ;   renderer knows sky by it)
        clr     <bc
        clr     <bb
        jsr     cellset
        clr     <bb
lb1     clr     <bc             ; a row
lb2     ldb     <bc             ; the pair of blocks: (c, b) and (c+1, b)
        lda     #16
        mul
        addb    <bb
        adca    #0
        addd    #MAP
        tfr     d,x
        lda     ,x
        sta     <bt1
        clr     <bt2
        ldb     <bc
        incb
        cmpb    <lw
        bhs     lb3
        lda     16,x
        sta     <bt2
lb3     jsr     cellset         ; its pair's number, made if new
        lda     <bt1
        ora     <bt2
        beq     lb9             ; plain sky: no rows in the masks
        ; the masks: position 0 shows only the left block
        ldb     <bb
        aslb
        ldx     #BITS
        ldd     b,x
        std     <btmp
        ldb     <bc
        clra
        aslb
        rola
        addd    #MASKS
        tfr     d,x
        tst     <bt1
        beq     lb6
        ldd     ,x
        ora     <btmp
        orb     <btmp+1
        std     ,x
lb6     leax    384,x
        lda     #7
        sta     <tmp
lb7     ldd     ,x
        ora     <btmp
        orb     <btmp+1
        std     ,x
        leax    384,x
        dec     <tmp
        bne     lb7
lb9     inc     <bc
        lda     <bc
        cmpa    <lw
        lblo    lb2
        inc     <bb
        lda     <bb
        cmpa    #ROWS
        lblo    lb1
        ; the columns whose two ground rows are plain ground, and the next
        ; column's too: bit 15 of their masks, and the renderer copies those
        ; rows from GPAT
        clr     <bc
lg1     ldb     <bc
        incb
        cmpb    <lw
        bhs     lg9
        lda     <bc
        ldb     #16
        mul
        addd    #MAP+9
        tfr     d,x
        lda     ,x
        anda    1,x
        anda    16,x
        anda    17,x
        cmpa    #2
        bne     lg8
        lda     ,x
        ora     1,x
        ora     16,x
        ora     17,x
        cmpa    #2
        bne     lg8
        ldb     <bc
        clra
        aslb
        rola
        addd    #MASKS
        tfr     d,x
        ldb     #8
lg2     lda     ,x
        ora     #$80
        sta     ,x
        leax    384,x
        decb
        bne     lg2
lg8     inc     <bc
        bra     lg1
lg9     ldx     #GRUN           ; each column's run of plain ground, from
        ldb     <lw             ;   the right: for the renderer's check
        abx                     ;   that it is all across the screen
        clra
lg10    leax    -1,x
        decb
        stb     <bc
        pshs    a
        lda     #16
        mul
        addd    #MAP+9
        tfr     d,u
        puls    a
        ldb     ,u
        cmpb    #2
        bne     lg11
        ldb     1,u
        cmpb    #2
        bne     lg11
        inca
        bne     lg12
        deca                    ; (255 at most)
        bra     lg12
lg11    clra
lg12    sta     ,x
        ldb     <bc
        bne     lg10
        lda     #2              ; the ground beside itself, every position,
        sta     <bt1            ;   for the renderer's plain-ground rows
        sta     <bt2
        jsr     mkcell
        ldx     #BLKBUF
        ldu     #GPAT
lb10    ldd     ,x++
        std     ,u++
        cmpx    #BLKBUF+256
        bne     lb10
        rts

; cellset: cell (bc, bb) shows pair (bt1, bt2): the pair's number, its 256
; bytes made in the extended memory the first time it is met
cellset ldb     <bt1
        lda     #64
        mul
        addb    <bt2
        adca    #0
        aslb
        rola
        addd    #PAIRID
        tfr     d,x
        ldd     ,x
        cmpd    #$FFFF
        bne     cs1
        ldd     <nblk           ; new: the next number
        std     ,x
        std     <btmp
        addd    #1
        std     <nblk
        jsr     mkcell
        tst     <mixok          ; (in play: the sound kept going)
        beq     cs0a
        jsr     mix
cs0a    lda     <btmp           ; its bytes at number * 256
        sta     XM0
        ldb     <btmp+1
        stb     XM1
        clr     XM2
        ldx     #BLKBUF
        ldu     #XMD
        ldb     #64
cs0     lda     ,x+
        sta     ,u
        lda     ,x+
        sta     ,u
        lda     ,x+
        sta     ,u
        lda     ,x+
        sta     ,u
        decb
        bne     cs0
        ldd     <btmp
cs1     pshs    d               ; and the cell has it
        ldb     <bc
        lda     #ROWS
        mul
        addb    <bb
        adca    #0
        aslb
        rola
        addd    #CELLID
        tfr     d,x
        puls    d
        std     ,x
        rts

; ---------------------------------------------------------------------------
; setcell: block (column sc_c, row sc_r) becomes block A, in play: the map,
; the two cells that show it (its own and the one to its left), their masks,
; and both pages told to draw them
setcell pshs    a
        ldb     <sc_c
        lda     #16
        mul
        addb    <sc_r
        adca    #0
        addd    #MAP
        tfr     d,x
        puls    a
        sta     ,x
        lda     <sc_c
        beq     sc1
        deca                    ; the cell to its left first
        bsr     remake
sc1     jsr     mix             ; (the sound kept going between)
        lda     <sc_c
        bsr     remake
        jmp     mix

; remake: cell (column A, row sc_r) again: its pair, its masks, the pages
remake  sta     <bc
        lda     <sc_r
        sta     <bb
        ldb     <bc
        lda     #16
        mul
        addb    <bb
        adca    #0
        addd    #MAP
        tfr     d,x
        lda     ,x
        sta     <bt1
        clr     <bt2
        ldb     <bc
        incb
        cmpb    <lw
        bhs     rm1
        lda     16,x
        sta     <bt2
rm1     jsr     cellset         ; (sky now: pair 0)
        ldb     <bb             ; its masks: position 0 from the left block,
        aslb                    ;   1-7 from either
        ldx     #BITS
        ldd     b,x
        std     <btmp
        ldb     <bc
        clra
        aslb
        rola
        addd    #MASKS
        tfr     d,x
        ldd     ,x
        coma
        comb
        ora     <btmp
        orb     <btmp+1
        coma
        comb                    ; the bit cleared ...
        tst     <bt1
        beq     rm2
        ora     <btmp           ; ... and set if the block is not sky
        orb     <btmp+1
rm2     std     ,x
        lda     #7
        sta     <tmp
rm3     leax    384,x
        ldd     ,x
        coma
        comb
        ora     <btmp
        orb     <btmp+1
        coma
        comb
        tst     <bt1
        bne     rm4
        tst     <bt2
        beq     rm5
rm4     ora     <btmp
        orb     <btmp+1
rm5     std     ,x
        dec     <tmp
        bne     rm3
        ; both pages: draw the piece again, if it is on the screen there
        ldx     #PSTA
        bsr     rm6
        ldx     #PSTB
rm6     lda     <bc
        suba    PS_Q,x
        bcs     rm9             ; left of what that page shows
        cmpa    #16
        bhs     rm9
        asla
        leax    a,x
        ldd     PS_S,x
        ora     <btmp
        orb     <btmp+1
        std     PS_S,x
rm9     rts

; mkcell: blocks bt1 and bt2 side by side, in their eight positions, into
; BLKBUF: position v at v*32, row r at r*2
mkcell  ldb     <bt1
        lda     #32
        mul
        addd    #TGFX
        tfr     d,x
        ldb     <bt2
        lda     #32
        mul
        addd    #TGFX
        tfr     d,u
        ldy     #BLKBUF+128
        lda     #16
        sta     <tmp2
mk1     ldd     ,u++            ; the right block's row
        std     <bw2
        ldd     ,x++            ; the left block's row
        std     -128,y
        bsr     sh2
        std     -96,y
        bsr     sh2
        std     -64,y
        bsr     sh2
        std     -32,y
        bsr     sh2
        std     ,y
        bsr     sh2
        std     32,y
        bsr     sh2
        std     64,y
        bsr     sh2
        std     96,y
        leay    2,y
        lda     <tmp2           ; in play, the sound kept going every 4 rows
        bita    #3
        bne     mk2
        tst     <mixok
        beq     mk2
        pshs    x,y,u
        jsr     mix
        puls    x,y,u
mk2     dec     <tmp2
        bne     mk1
        rts
; sh2: A:B:bw2 two bits left (one pixel)
sh2     asl     <bw2+1
        rol     <bw2
        rolb
        rola
        asl     <bw2+1
        rol     <bw2
        rolb
        rola
        rts

; a row's bit in a mask (big-endian: rows 8-10 in the high byte)
BITS    fdb     $0001,$0002,$0004,$0008,$0010,$0020,$0040,$0080
        fdb     $0100,$0200,$0400
