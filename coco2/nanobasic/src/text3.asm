; ---------------------------------------------------------------------------
; text3.asm -- CLS, and WIDTH for the one text screen a CoCo 2 has
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; WIDTH 32 is allowed, so that a program for either machine may start with
; it; 40 and 80 are ?FC.
WIDTH   lbsr    GETBYT
        cmpb    #32
        lbne    FCERR
        lbra    CLRSCN

; CLS [colour]: with one, the screen in that colour's block (0 black, 1-8)
CLS     jsr     RVEC22                  ; hook
        jsr     GETCCH
        lbeq    CLRSCN
        lbsr    GETBYT
CLSB    cmpb    #8                      ; ($A91C: B the colour)
        lbhi    FCERR
        lda     #$80                    ; black, or the colour's full block
        decb
        lbmi    t3_cls6
        lda     #16
        mul
        tfr     b,a
        ora     #$8F
t3_cls6 ldx     #VIDRAM
        stx     CURPOS
t3_cls7 sta     ,x+
        cmpx    #VIDRAM+512
        lblo    t3_cls7
        rts
