; ---------------------------------------------------------------------------
; xgfx.asm -- XGFX, screens kept in the CoCo2 Nano's extra memory
; ---------------------------------------------------------------------------
; Copyright (C) 2026 the CoCo2 Nano project.  MIT licence (see ../../LICENSE).
;
; A small machine-code library for COCO2 NANO BASIC games, at $7E00 (so
; CLEAR 200,&H7DFF first).  It keeps whole graphics screens in the Nano's
; 1 MB of extra memory and copies them back, so a game can put back a
; detailed background each frame instead of clearing the screen and
; drawing it all again -- or scroll across a world many screens wide.
;
;   DEF USR0=&H7E00 : X=USR0(s)   the screen being drawn on -> slot s
;   DEF USR1=&H7E03 : X=USR1(s)   slot s -> the screen being drawn on
;   DEF USR2=&H7E06 : X=USR2(x)   a window on the world of slots 0, 1,
;                                 2 ... side by side, x bytes from its left
;
; "The screen being drawn on" is BASIC's own (BEGGRP, PGSIZ), so with two
; buffers these work on the hidden one and FLIP shows it.  Each slot is 8 KB,
; enough for any SCREEN; slot s is at $0FE000 - s x $2000, from the top of
; the megabyte down, away from BASIC's arrays, which fill it from the
; bottom up.  s is 0-127.  Each call gives back its argument.
;
; It calls nothing in the BASIC ROM, so it does not depend on a build: the
; argument is read from FPA0 directly, and the screen from the direct-page
; locations the memory map gives.  The extra memory is reached through its
; port, $FF50-$FF53 (see the book's Appendix G); the copies read and write
; it two bytes at a time, which is as fast as a copy within the 64K.
; ---------------------------------------------------------------------------

XHI     equ     $FF50                   ; address bits 19-16
XMID    equ     $FF51                   ; ... 15-8 (and $FF52, 7-0: last)
XDATA   equ     $FF53                   ; the byte; each access steps on

FP0EXP  equ     $4F                     ; BASIC's FPA0: exponent
FPA0    equ     $50                     ; ... mantissa
HORBYT  equ     $B9                     ; the screen's bytes a row
BEGGRP  equ     $BA                     ; the screen being drawn on
PGSIZ   equ     $CD                     ; ... its bytes

        org     $7E00
        jmp     XSAVE                   ; USR0
        jmp     XREST                   ; USR1
        jmp     XVIEW                   ; USR2
        fcc     "XGFX"
        fcb     1                       ; the version
XNOP    rts                             ; EXEC after LOADM: nothing

XOFF    fdb     0                       ; the offset in a slot
XROW    fdb     0                       ; XVIEW: the row's offset
XEND    fdb     0                       ; XVIEW: the screen's end
XHB     fdb     0                       ; XVIEW: bytes a row, as 16 bits
XU      fcb     0                       ; XVIEW: the first slot's unit
XC      fcb     0                       ; XVIEW: the column in it
XSH     fcb     0

; GETN: FPA0 as a whole number 0-65535 in D (a fraction or a negative: 0)
GETN    lda     FP0EXP
        suba    #$80
        bls     gn0                     ; below 1
        cmpa    #16
        bhi     gn0                     ; past 65535
        nega
        adda    #16
        sta     XSH                     ; the right shifts
        ldd     FPA0
gn1     tst     XSH
        beq     gn9
        lsra
        rorb
        dec     XSH
        bra     gn1
gn0     clra
        clrb
gn9     rts

; UNIT: slot B (0-127) to its unit in A: the address is unit x $2000
UNIT    andb    #$7F
        lda     #$7F
        pshs    b
        suba    ,s+
        rts

; SETAD: the port to unit A's slot, plus XOFF (below $2000); writing
; $FF52 last fetches the first byte
SETAD   pshs    a
        lsra
        lsra
        lsra
        sta     XHI
        puls    a
        anda    #7
        lsla
        lsla
        lsla
        lsla
        lsla
        ora     XOFF
        ldb     XOFF+1
        std     XMID                    ; $FF51, then $FF52
        rts

; XSAVE: the screen being drawn on to slot s
XSAVE   pshs    x,y,u
        bsr     GETN
        bsr     UNIT
        clr     XOFF
        clr     XOFF+1
        bsr     SETAD
        ldx     <BEGGRP
        ldy     <PGSIZ                  ; a multiple of 16
        beq     xs9                     ; no graphics screen
        ldu     #XDATA
xs1     ldd     ,x++                    ; 8 bytes a time round
        sta     ,u
        stb     ,u
        ldd     ,x++
        sta     ,u
        stb     ,u
        ldd     ,x++
        sta     ,u
        stb     ,u
        ldd     ,x++
        sta     ,u
        stb     ,u
        leay    -8,y
        bne     xs1
xs9     puls    x,y,u,pc

; XREST: slot s to the screen being drawn on
XREST   pshs    x,y,u
        bsr     GETN
        bsr     UNIT
        clr     XOFF
        clr     XOFF+1
        bsr     SETAD
        ldx     <BEGGRP
        ldy     <PGSIZ
        beq     xr9
        ldu     #XDATA
xr1     lda     ,u                      ; 8 bytes a time round
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        leay    -8,y
        bne     xr1
xr9     puls    x,y,u,pc

; XVIEW: the world -- slot 0, then 1, 2 ... to its right, each one screen
; -- seen from x bytes in.  Each row is the end of a row of one slot and the
; start of the same row of the next.
XVIEW   pshs    x,y,u
        lbsr    GETN
        tst     <PGSIZ
        bne     xv0
        tst     <PGSIZ+1
        beq     xv9                     ; no graphics screen
xv0     pshs    d
        clra
        ldb     <HORBYT
        std     XHB
        puls    d
        clr     XC                      ; slot = x / bytes a row,
        clr     XU                      ; column = what is left
xv1     subd    XHB
        bcs     xv2
        inc     XU
        bra     xv1
xv2     addd    XHB
        stb     XC
        ldb     XU
        lbsr    UNIT
        sta     XU
        ldd     <BEGGRP
        addd    <PGSIZ
        std     XEND
        clr     XROW
        clr     XROW+1
        ldx     <BEGGRP
        ldu     #XDATA
xv3     clra                            ; the row's end, from the first slot
        ldb     XC
        addd    XROW
        std     XOFF
        lda     XU
        lbsr    SETAD
        ldb     <HORBYT
        subb    XC                      ; (not 0: the column is less)
        bsr     xcopy
        ldb     XC                      ; the rest, from the next slot
        beq     xv4
        ldd     XROW
        std     XOFF
        lda     XU
        deca
        lbsr    SETAD
        ldb     XC
        bsr     xcopy
xv4     ldd     XROW
        addd    XHB
        std     XROW
        cmpx    XEND
        blo     xv3
xv9     puls    x,y,u,pc
; xcopy: B bytes (1-32) from the port to X: an odd one, then a jump into
; a run of 16 two-byte copies at the pair that leaves B/2 of them to go
xcopy   lsrb
        bcc     xc1
        lda     ,u                      ; the odd one
        sta     ,x+
xc1     lda     #16
        pshs    b
        suba    ,s+                     ; the pairs to skip
        ldb     #6                      ; (each pair is 6 bytes of code)
        mul
        ldy     #xrun
        jmp     d,y
xrun
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        lda     ,u
        ldb     ,u
        std     ,x++
        rts

        end     XNOP
