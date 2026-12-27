; ---------------------------------------------------------------------------
; gfx3.asm -- the HSCREEN statements; GET and PUT, HBUFF, HGET and HPUT
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; HSCREEN n: 0 the text screen again; 1 320x192 in 4 colours, 2 in 16,
; 3 640x192 in 2, 4 in 4.  The screen is cleared and put on view.
HSCREEN lbsr    GETBYT
        cmpb    #4
        lbhi    FCERR
        stb     H.HMODE
        tstb
        lbeq    TXTMOD
        lbsr    HSURF
        ldb     H.HBG                   ; cleared, in the background colour
        lbsr    SETWC
        lbsr    g3_hfill
; HSMODE: the HSCREEN on view
HSMODE  lda     #2
        sta     G.SHOW
        lda     #G0GIME
        sta     INIT0
        sta     H.INIT0
        ldx     #HSRES-1
        ldb     H.HMODE
        lda     #$80                    ; graphics, a row a line
        ldb     b,x
        std     VMODE
        ldd     #$C000                  ; $60000 / 8
        std     VOFFS
        clr     VSCRL
        clr     HOFFS
        clr     VBORD
        rts

; HCLS [colour]: the HSCREEN in the colour (else the background)
HCLS    lbsr    HSURF
        ldb     H.HBG
        jsr     GETCCH
        lbeq     g3_hc1
        lbsr    GETBYT
g3_hc1     lbsr    SETWC
; hfill: the whole HSCREEN in G.ACOL, block by block
g3_hfill   lda     #$30
g3_hf1     lbsr    MAPWIN
        ldx     #WINDOW
        ldb     G.ACOL
g3_hf2     stb     ,x+
        cmpx    #WINDOW+$2000
        lblo     g3_hf2
        inca
        cmpa    #$34
        lblo     g3_hf1
        lbra    GDONE

; HCOLOR [fore][,back]
HCOLOR  cmpa    #','
        lbeq     g3_hco1
        lbsr    GETBYT
        stb     H.HFG
g3_hco1    lbsr    CCHCOM
        lbne     g3_hco9
        jsr     GETNCH
        lbsr    GETBYT
        stb     H.HBG
g3_hco9    rts

; HSET (x,y[,colour]) / HRESET (x,y)
HSET    ldb     #1
        fcb     $8C
HRESET  ldb     #0
        stb     SETFLG
        lbsr    HSURF
        lbsr    GETXY
        stx     GX
        std     GY
        std     G.HY                    ; (the last point)
        stx     G.HX
        ldb     H.HBG
        tst     SETFLG
        lbeq     g3_hs3
        ldb     H.HFG
        lbsr    CCHCOM
        lbne     g3_hs3
        jsr     GETNCH
        lbsr    GETBYT
g3_hs3     lbsr    CKRPAR
        lbsr    SETWC
        lbsr    GPLOT
        lbra    GDONE

; HPOINT(x,y): the dot's colour
HPOINT  lbsr    HSURF
        lbsr    GETPT
        stx     GX
        std     GY
        lbsr    GREAD
        lbsr    GDONE
        tfr     a,b
        lbra    GIVBYT

; --- rectangles: GET, PUT, HGET, HPUT ---------------------------------------------------
; As Extended BASIC does it, found by running it: GET keeps the bytes that
; the rectangle's dots fall in, row after row -- or with G the dots
; themselves, packed from the left one; PUT puts the kept dots at the
; rectangle's left dot exactly, ceil(width / dots-a-byte) bytes a row,
; acted on: PSET as they are, PRESET inverted, AND, OR, or NOT (the screen
; inverted).  HGET and HPUT keep and put whole bytes, as GET without G.  Each row goes through
; CASBUF: an HSCREEN and an HBUFF buffer (or an array out in the far RAM)
; are both reached through the one window.
; GRECT: (x1,y1)-(x2,y2) into R.X1, R.W, R.H, R.BOX, R.STR, R.OFF, R.Y
GRECT   lbsr    GETPT
        lbsr    SURF
        lda     #TOKMIN
        lbsr    SYNCHR
        lbsr    GETPT
        lbsr    SURF2
        ldd     GX                      ; in order
        cmpd    GX2
        lble    g3_gr2a
        ldx     GX2
        std     GX2
        stx     GX
g3_gr2a ldd     GY
        cmpd    GY2
        lble    g3_gr2b
        ldx     GY2
        std     GY2
        stx     GY
g3_gr2b ldd     GX
        std     R.X1
        ldd     GY
        std     R.Y
        ldd     GX2                     ; width
        subd    GX
        addd    #1
        std     R.W
        addb    G.MSK                   ; packed: (width + dots a byte - 1)
        adca    #0                      ; / dots a byte
        lbsr    g3_shr
        std     R.STR
        ldd     GY2                     ; rows
        subd    GY
        addd    #1
        std     R.H
        ldd     GX2                     ; the box: x2's byte - x1's + 1
        lbsr    g3_shr
        pshs    d
        ldd     GX
        lbsr    g3_shr
        pshs    d
        ldd     2,s
        subd    ,s
        addd    #1
        std     R.BOX
        lda     GY+1                    ; the first row's first byte
        ldb     G.BPR
        mul
        addd    ,s++
        std     R.OFF
        leas    2,s
        rts
; g3_shr: D / the dots a byte (a shift by G.SHF)
g3_shr  pshs    d
        ldb     G.SHF
        pshs    b
g3_sh1  lsr     1,s
        ror     2,s
        dec     ,s
        lbne    g3_sh1
        leas    1,s
        puls    d,pc
; g3_rsiz: D the bytes kept: the box's x the rows, or the dots packed
g3_rsiz tst     R.BXM                   ; whole bytes: HGET, HPUT
        lbne    g3_rs0
        tst     R.ACT
        lbne    g3_rs1
        tst     R.G
        lbne    g3_rs1
g3_rs0  ldd     R.BOX
        lda     R.H+1                   ; (rows, 0-191: one byte)
        mul                             ; (bytes a row: one byte too)
        rts
g3_rs1  lda     R.W+1                   ; width x rows (dots), rounded up to
        ldb     R.H+1                   ; bytes: wide ones split into two
        mul
        pshs    d
        lda     R.W
        ldb     R.H+1
        mul
        tfr     b,a
        clrb
        addd    ,s++
        addb    G.MSK
        adca    #0
        lbra    g3_shr

; GROWIO: the row's box between the surface and CASBUF.  A 0 reads it into
; CASBUF; else writes CASBUF onto it: 1 as it is (PSET), 2 inverted
; (PRESET), 3 ANDed, 4 ORed, 5 the screen inverted (NOT).  Y bytes.
GROWIO  pshs    a
        ldd     R.OFF
        lbsr    SBSET
        ldu     #CASBUF
g3_gw1  lda     ,s
        lbne    g3_gw2
        lda     ,x                      ; read
        sta     ,u+
        lbra    g3_gw8
g3_gw2  ldb     ,u+
        lbsr    g3_act
        stb     ,x
g3_gw8  lbsr    SBNEXT
        leay    -1,y
        lbne    g3_gw1
        puls    a,pc
; g3_act: action A on new bits B against the screen's at X (all the byte's
; dots, or a dot's value with ,x pointing at a byte holding the screen's):
; the result in B
g3_act  deca
        lbeq    g3_ac9                  ; PSET
        deca
        lbne    g3_ac1
        comb                            ; PRESET
        rts
g3_ac1  deca
        lbne    g3_ac2
        andb    ,x                      ; AND
        rts
g3_ac2  deca
        lbne    g3_ac3
        orb     ,x                      ; OR
        rts
g3_ac3  ldb     ,x                      ; NOT
        comb
g3_ac9  rts
; SBSET: X the surface's byte at offset D (mapped in for an HSCREEN);
; SBNEXT: X on to the next (into the next block when it must)
SBSET   tst     G.KIND
        lbne    g3_sb1
        addd    BEGGRP
        tfr     d,x
        rts
g3_sb1  pshs    a
        lsra
        lsra
        lsra
        lsra
        lsra
        adda    #$30
        lbsr    MAPWIN
        puls    a
        anda    #$1F
        adda    #WINDOW/256
        tfr     d,x
        rts
SBNEXT  leax    1,x
        tst     G.KIND
        lbeq    g3_sn9
        cmpx    #WINDOW+$2000
        lblo    g3_sn9
        lda     H.WINB
        inca
        lbsr    MAPWIN
        ldx     #WINDOW
g3_sn9  rts

; --- the kept bytes: in an array, out in the far RAM, or in an HBUFF buffer --
; KRD: kept byte X (from the first) into A.  KWR: A into kept byte X.
; Both keep every other register.
KRD     pshs    b,x,y
        lbsr    g3_kptr
        lda     ,x
        puls    b,x,y,pc
KWR     pshs    a,b,x,y
        lbsr    g3_kptr
        lda     ,s
        sta     ,x
        lda     R.KIND                  ; out in the far RAM: written back
        cmpa    #1
        lbne    g3_kw9
        lbsr    XSET
        ldx     #R.KB
        ldy     #1
        lbsr    XWR
g3_kw9  puls    a,b,x,y,pc
; g3_kptr: X the kept byte X (out in the far RAM: a copy in R.KB; in a
; buffer: in the window)
g3_kptr tfr     x,d
        addd    R.SRC
        tst     R.KIND
        lbne    g3_kp1
        tfr     d,x                     ; here
        rts
g3_kp1  lda     R.KIND
        cmpa    #2
        lbeq    g3_kp2
        tfr     x,d                     ; out there: from the array's start
        addd    R.FAR+1
        std     FARADR+1
        lda     R.FAR
        adca    #0
        sta     FARADR
        lbsr    XSET
        ldx     #R.KB
        ldy     #1
        lbsr    XRD
        ldx     #R.KB
        rts
g3_kp2  tfr     x,d                     ; a buffer: in the window
        addd    R.SRC
        addd    #WINDOW
        pshs    d
        lda     #HBUFBK
        lbsr    MAPWIN
        puls    x,pc

; RROW: the row (R.Y, at R.OFF) between the surface and the kept bytes,
; R.IDX counting them.  A GET without G: the box's bytes, through CASBUF.
; Else the dots, packed, one by one: R.IDX their number from the first.
RROW    lda     R.ACT
        lbeq    g3_rr0
        tst     R.BXM                   ; HPUT: the box's bytes, kept ...
        lbeq    g3_rr3
        ldx     R.IDX
        ldu     #CASBUF
        ldy     R.BOX
g3_rrb  lbsr    KRD
        sta     ,u+
        leax    1,x
        leay    -1,y
        lbne    g3_rrb
        stx     R.IDX
        lda     R.ACT                   ; ... onto the screen's
        ldy     R.BOX
        lbra    GROWIO
g3_rr0  tst     R.G
        lbne    g3_rr3
        ldy     R.BOX                   ; GET: the box's bytes ...
        lbsr    GROWIO
        ldx     R.IDX                   ; ... kept
        ldu     #CASBUF
        ldy     R.BOX
g3_rr1  lda     ,u+
        lbsr    KWR
        leax    1,x
        leay    -1,y
        lbne    g3_rr1
        stx     R.IDX
        rts
g3_rr3  tst     R.ACT                   ; PUT: byte by byte, shifted
        lbne    g3_pr
        ldd     R.Y                     ; GET ,G: dot by dot
        std     GY
        ldd     R.X1
        std     GX
        ldd     R.W
        std     GCNT
g3_rr4  ldd     R.IDX                   ; the kept dot: its byte, and mask
        lbsr    g3_shr
        tfr     d,x
        ldb     R.IDX+1
        andb    G.MSK
        ldu     G.MTAB
        ldb     b,u
        lbsr    KRD
        pshs    a,b                     ; GET ,G: the screen's dot into it
        lbsr    GREAD
        tfr     a,b
        lda     G.ALL
        mul
        andb    1,s
        orb     ,s
        tfr     b,a
        leas    2,s
        lbsr    KWR
g3_rr8  ldd     R.IDX                   ; the next dot
        addd    #1
        std     R.IDX
        ldd     GX
        addd    #1
        std     GX
        ldd     GCNT
        subd    #1
        std     GCNT
        lbne    g3_rr4
        rts

; g3_pr: PUT's row: the kept dots from R.IDX on, wherever they start in
; their byte, shifted to where the rectangle's left dot is in its own, and
; acted on a byte at a time -- the first and last through a mask.
g3_pr   ldb     R.IDX+1                 ; the first kept dot's bit in its byte
        lbsr    g3_bit
        stb     V41
        ldb     R.X1+1                  ; the left dot's, and the first mask
        lbsr    g3_bit
        stb     V42
        lda     #$FF
        tstb
        lbeq    g3_pr2
g3_pr1  lsra
        decb
        lbne    g3_pr1
g3_pr2  sta     V43
        ldd     R.X1                    ; the right dot's: the last mask
        addd    R.W
        subd    #1
        andb    G.MSK
        ldu     G.MTAB
        ldb     b,u                     ; (its lowest bit, and all above)
        andb    G.ALL
        negb
        stb     V44
        ldd     R.IDX                   ; the kept dots' first byte
        lbsr    g3_shr
        tfr     d,x
        ldd     R.IDX                   ; (and the next row's first dot)
        addd    R.W
        std     R.IDX
        lda     R.KIND
        lbeq    g3_pr3
        tfr     x,d                     ; out in the far RAM: brought in, to
        addd    R.FAR+1                 ; CASBUF
        std     FARADR+1
        lda     R.FAR
        adca    #0
        sta     FARADR
        lbsr    XSET
        ldx     #CASBUF+1
        ldy     R.BOX
        leay    1,y
        lbsr    XRD
        ldu     #CASBUF+1
        lbra    g3_pr4
g3_pr3  tfr     x,d
        addd    R.SRC
        tfr     d,u
g3_pr4  ldb     V41                     ; the shift left, 0-7; from a byte back
        subb    V42                     ; if it would be to the right
        lbpl    g3_pr5
        addb    #8
        leau    -1,u
g3_pr5  clra
        std     V40
        ldd     R.OFF
        lbsr    SBSET
        ldy     R.BOX
g3_pr6  ldd     ,u+                     ; the next eight bits of it
        pshs    y
        ldy     V40                     ; (V41: the count; V40 is 0)
        lbeq    g3_pr8
g3_pr7  aslb
        rola
        leay    -1,y
        lbne    g3_pr7
g3_pr8  puls    y
        tfr     a,b
        lda     R.ACT
        lbsr    g3_act                  ; acted on, in B
        lda     V43                     ; the mask: the first's, then all
        cmpy    #1
        lbne    g3_pr9
        anda    V44                     ; ... and the last's
g3_pr9  sta     V45
        lda     #$FF
        sta     V43
        eorb    ,x
        andb    V45
        eorb    ,x
        stb     ,x+
        leay    -1,y
        lbne    g3_pr6
        rts
; g3_bit: dot B's place in its byte, in bits
g3_bit  andb    G.MSK
        lda     G.SHF
        cmpa    #3
        lbeq    g3_bi9
        aslb                            ; (four colours: two bits a dot)
g3_bi9  rts

; the action word after PUT / HPUT, into A (1-5; PSET if none)
GACTN   lda     #1
        pshs    a
        lbsr    CCHCOM
        lbne    g3_ga9
        jsr     GETNCH
        ldb     #1
        cmpa    #TOKPST
        lbeq    g3_ga8
        incb
        cmpa    #TOKPRS
        lbeq    g3_ga8
        incb
        cmpa    #TOKAND
        lbeq    g3_ga8
        incb
        cmpa    #TOKOR
        lbeq    g3_ga8
        incb
        cmpa    #TOKNOT
        lbne    SNERR
g3_ga8  stb     ,s
        jsr     GETNCH
g3_ga9  puls    a,pc

; RNEXT: the next row down
RNEXT   ldd     R.OFF
        addb    G.BPR
        adca    #0
        std     R.OFF
        ldd     R.Y
        addd    #1
        std     R.Y
        ldd     R.H
        subd    #1
        std     R.H
        rts

; GET (x1,y1)-(x2,y2),array[,G] / PUT (x1,y1)-(x2,y2),array[,action]: the
; rectangle of the PMODE screen to and from a number array's elements
GET     cmpa    #'#'                    ; GET #n: a random file's record
        lbeq    RGET
        clra
        lbra    g3_gt0
PUT     cmpa    #'#'
        lbeq    RPUT
        lda     #1
g3_gt0  sta     R.ACT
        clr     R.G
        clr     R.BXM
        lbsr    PMSURF
        lbsr    GRECT
        lbsr    CKCOMA
        lbsr    GARRAY
        tst     R.ACT
        lbeq    g3_gt1
        lbsr    GACTN                   ; PUT's action
        sta     R.ACT
        lbra    g3_gt2
g3_gt1  lbsr    CCHCOM                  ; GET's G
        lbne    g3_gt2
        jsr     GETNCH
        cmpa    #'G'
        lbne    SNERR
        com     R.G
        jsr     GETNCH
g3_gt2  lbsr    g3_rsiz                 ; room enough in the array?
        cmpd    G.TMP+8
        lbhi    FCERR
; RECT: the rectangle a row at a time
RECT    ldd     #0
        std     R.IDX
        tst     R.ACT                   ; GET ,G / HGET: the kept bytes 0 first
        lbne    g3_re2
        tst     R.G
        lbeq    g3_re2
        lbsr    g3_rsiz
        tfr     d,y
        ldx     #0
        clra
g3_re1  cmpy    #0
        lbeq    g3_re2
        lbsr    KWR
        leax    1,x
        leay    -1,y
        lbra    g3_re1
g3_re2  lbsr    RROW
        lbsr    RNEXT
        lbne    g3_re2
        lbra    GDONE

; GARRAY: the number array named at CHARAD: its elements at R.SRC (or out
; in the far RAM: R.KIND 1, R.FAR), their bytes in G.TMP+8
GARRAY  lbsr    GETNAM
        tst     VALTYP
        lbne    TMERR
        lbsr    ARYFND
        lbcs    FCERR
        clr     R.KIND
        ldb     ,y                      ; the subscripts
        lbmi    g3_gar1
        aslb
        incb
        leau    b,y                     ; the elements
        stu     R.SRC
        ldd     2,x                     ; the bytes: the entry's end - them
        leax    d,x
        tfr     x,d
        subd    R.SRC
        std     G.TMP+8
        rts
g3_gar1 andb    #$7F                    ; out there: its address and length
        aslb
        incb
        leau    b,y
        ldd     ,u
        std     R.FAR
        lda     2,u
        sta     R.FAR+2
        ldd     3,u
        std     G.TMP+8
        clra
        clrb
        std     R.SRC
        inc     R.KIND
        rts

; --- HBUFF n,size: a buffer for HGET and HPUT --------------------------------------
; The buffers are kept in block $35, one after another: the number (1-255),
; the size (2), the bytes.  H.HBUFF is the first free byte.  HBUFF 0,0
; empties it; a number already given a buffer is ?DD.
HBUFBK  equ     $35
HBUFF   lbsr    GETBYT
        pshs    b
        lbsr    COMNUM
        lbsr    UINTA0                  ; the size
        tst     ,s
        lbne     g3_hb1
        leas    1,s
        clr     H.HBUFF                 ; HBUFF 0: every buffer gone
        clr     H.HBUFF+1
        rts
g3_hb1     pshs    d                       ; 0,s the size, 2,s the number
        lda     2,s
        lbsr     g3_hbfind
        lbcc    DDERR
        ldd     H.HBUFF                 ; room for it?
        addd    ,s
        lbcs    OMERR
        addd    #3
        cmpd    #$2000
        lbhi    OMERR
        lda     #HBUFBK
        lbsr    MAPWIN
        ldx     H.HBUFF
        leax    WINDOW,x
        lda     2,s
        sta     ,x+
        ldd     ,s
        std     ,x++
        leax    d,x
        tfr     x,d
        subd    #WINDOW
        std     H.HBUFF
        lbsr    UNMAP
        leas    3,s
        rts
; hbfind: buffer A: C clear and X its bytes' offset in the block, D its
; size, if there is one
g3_hbfind  pshs    a
        lda     #HBUFBK
        lbsr    MAPWIN
        ldx     #WINDOW
g3_hbf1    tfr     x,d
        subd    #WINDOW
        cmpd    H.HBUFF
        lbhs     g3_hbf8
        lda     ,x
        cmpa    ,s
        lbeq     g3_hbf2
        ldd     1,x
        leax    d,x
        leax    3,x
        lbra     g3_hbf1
g3_hbf2    ldd     1,x
        leax    3-WINDOW,x
        lbsr    UNMAP
        andcc   #$FE
        puls    a,pc
g3_hbf8    lbsr    UNMAP
        orcc    #1
        puls    a,pc

; HGET (x1,y1)-(x2,y2),n / HPUT (x1,y1)-(x2,y2),n[,action]: the rectangle
; of the HSCREEN to and from buffer n, as the bytes its dots fall in: HPUT
; puts them at the byte x1 is in, as the real machine does
HGET    clra
        lbra    g3_hg0
HPUT    lda     #1
g3_hg0  sta     R.ACT
        clr     R.G                     ; whole bytes, as Super Extended's
        lda     #$FF
        sta     R.BXM
        lbsr    HSURF
        lbsr    GRECT
        lbsr    COMBYT
        tfr     b,a
        lbsr    g3_hbfind
        lbcs    FCERR                   ; no such buffer
        std     G.TMP+8
        stx     R.SRC                   ; the offset in the block
        lda     #2
        sta     R.KIND
        tst     R.ACT
        lbeq    g3_hg1
        lbsr    GACTN
        sta     R.ACT
g3_hg1  lbsr    g3_rsiz                 ; too small?
        cmpd    G.TMP+8
        lbhi    FCERR
        lbra    RECT
