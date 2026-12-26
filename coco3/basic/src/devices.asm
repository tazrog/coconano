; ---------------------------------------------------------------------------
; devices.asm -- sound, the joysticks, and the text screen's block graphics
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;

; --- the sound path ---------------------------------------------------------
; PIA0's CA2 and CB2 choose what the sound and the joystick comparator see:
; 00 the DAC (and the right stick across), 01 the cassette (right stick up
; and down), 10 the cartridge (left across), 11 (left up and down).  PIA1's
; CB2 turns the sound on.
SNDON   lda     PIA0AC                  ; the DAC
        anda    #$F7
        sta     PIA0AC
        lda     PIA0BC
        anda    #$F7
        sta     PIA0BC
SNDEN   lda     PIA1BC
        ora     #8
        lbra    sndcb
SNDOFF  lda     PIA1BC
        anda    #$F7
sndcb   sta     PIA1BC
        rts

; SOUND tone, duration: tone 1-255, duration 1-255 in fifteenths of a
; second.  Each half cycle is 5 x (256 - tone) cycles and a little.
SOUND   lbsr    GETBYT
        tstb
        lbeq    FCERR
        stb     SNDTON
        lbsr    COMBYT
        tstb
        lbeq    FCERR
        lda     #4                      ; four fields a fifteenth
        mul
        std     SNDDUR                  ; counted down by the IRQ
SNDPLY  lbsr    SNDON                   ; (and $A951's tone: mscompat.asm)
snd1    lda     #$FE
        lbsr    sndh
        lda     #$02
        lbsr    sndh
        ldx     SNDDUR
        bne     snd1
        lda     #$7E                    ; rest in the middle
        sta     PIA1A
        lbra    SNDOFF
sndh    sta     PIA1A
        ldb     SNDTON
        negb
sndh1   decb
        bne     sndh1
        rts

; AUDIO ON|OFF: the cassette to the speaker
AUDIO   cmpa    #TOKOFF
        bne     aud1
        jsr     GETNCH
        lbra    SNDOFF
aud1    lda     #TOKON
        lbsr    SYNCHR
        lda     PIA0AC                  ; select the cassette
        ora     #8
        sta     PIA0AC
        lda     PIA0BC
        anda    #$F7
        sta     PIA0BC
        lbra    SNDEN

; --- joysticks -----------------------------------------------------------------
; JOYIN: all four axes into POTVAL (right across, right up-down, left
; across, left up-down), 0-63, each found by six steps of successive
; approximation: a trial value to the DAC, kept if the comparator (PIA0
; PA7) says the stick is above it.
JOYIN   pshs    b,x
        ldx     #POTVAL
        ldb     #3
jy1     lda     PIA0AC                  ; the axis: SEL1 = bit 0, SEL2 = bit 1
        anda    #$F7
        bitb    #1
        beq     jy2
        ora     #8
jy2     sta     PIA0AC
        lda     PIA0BC
        anda    #$F7
        bitb    #2
        beq     jy3
        ora     #8
jy3     sta     PIA0BC
        clra
        pshs    a                       ; the value, as DAC bits 7-2
        lda     #$80                    ; the trial bit
        pshs    a
jy4     ora     1,s
        ora     #2
        sta     PIA1A
        tst     PIA0A
        bpl     jy5
        anda    #$FC
        sta     1,s                     ; above it: keep the bit
jy5     lsr     ,s
        lda     ,s
        cmpa    #2
        bhi     jy4
        leas    1,s
        puls    a
        lsra
        lsra
        sta     b,x
        decb
        bpl     jy1
        puls    b,x,pc

; JOYSTK(n): axis n; JOYSTK(0) reads all four again
JOYSTK  lbsr    FNARG
        lbsr    BYTA0
        cmpb    #5
        lbhi    FCERR
        subb    #4                      ; 4, 5: the right and left buttons
        bcs     joy0
        lbsr    KBOFF
        lda     PIA0A
        incb
joy0b   lsra
        decb
        bne     joy0b
        ldd     #0
        bcs     joy0c
        decb                            ; held: -1
        deca
joy0c   lbra    GIVABF
joy0    addb    #4
        tstb
        bne     joy1
        lbsr    JOYIN
joy1    ldx     #POTVAL
        ldb     b,x
        lbra    GIVBYT

; --- SET(x,y,c)  RESET(x,y)  POINT(x,y) --------------------------------------
; The 64 x 32 grid of the text screen's block characters: each character
; cell holds four blocks (8 top left, 4 top right, 2 bottom left, 1 bottom
; right) and one colour for them, in bits 6-4, with bit 7 set.
; SETXY: "(x,y" to X the cell and A its block's bit
SETXY   lbsr    CKLPAR
        lbsr    GETBYT
        cmpb    #63
        lbhi    FCERR
        pshs    b
        lbsr    COMBYT
        cmpb    #31
        lbhi    FCERR
        lda     #8                      ; top left
        lsrb                            ; the row, and which half
        bcc     sxy1
        lda     #2                      ; bottom left
sxy1    pshs    a
        lda     #32
        mul
        addd    #VIDRAM
        tfr     d,x
        ldb     1,s                     ; x
        lsrb
        abx
        puls    a
        bcc     sxy2
        lsra                            ; the right hand one
sxy2    leas    1,s
        rts
; the cell at X as block graphics: text counts as all off, colour 0
SETCEL  ldb     ,x
        bmi     scl9
        ldb     #$80
scl9    rts

SET     lbsr    SETXY
        pshs    a,x
        lbsr    COMBYT
        cmpb    #8
        lbhi    FCERR
        pshs    b
        lbsr    CKRPAR
        puls    a,b,x                   ; A colour, B the bit
        pshs    b
        lbsr    SETCEL
        tsta
        beq     set1                    ; colour 0: the cell keeps its own
        andb    #$8F
        deca
        lsla
        lsla
        lsla
        lsla
        pshs    a
        orb     ,s+
set1    orb     ,s+
        stb     ,x
        rts

RESETS  lbsr    SETXY
        pshs    a
        lbsr    CKRPAR
        lbsr    SETCEL
        puls    a
        coma
        pshs    a
        andb    ,s+
        stb     ,x
        rts

; POINT(x,y): -1 on text, 0 if off, else the colour 1-8
POINT   lbsr    SETXY
        pshs    a
        lbsr    CKRPAR
        puls    a
        ldb     ,x
        bmi     pnt1
        ldd     #-1
        bra     pnt3
pnt1    pshs    b
        anda    ,s+
        beq     pnt2
        lsrb
        lsrb
        lsrb
        lsrb
        andb    #7
        incb
        lbra    GIVBYT
pnt2    clrb
        lbra    GIVBYT
pnt3    clr     VALTYP
        lbra    GIVABF

; --- the printer -----------------------------------------------------------------
; lptout: A to the serial printer on PIA1 PA1, bit by bit: mark, a start
; bit, eight data bits least significant first, a stop bit, each held for
; LPTBTD x 16 cycles (88: 600 baud), waiting first and after while the
; printer says BUSY on PIA1 PB0.  LPTPOS follows the column.
lptout  ldb     PIA1B
        lsrb
        bcs     lptout
        pshs    a
        ldb     #2
        bsr     lpbit                   ; mark
        clrb
        bsr     lpbit                   ; start
        lda     #8
        pshs    a
lpb1    clrb
        lsr     1,s
        bcc     lpb2
        ldb     #2
lpb2    bsr     lpbit
        dec     ,s
        bne     lpb1
        ldb     #2
        bsr     lpbit                   ; stop
        leas    1,s
        puls    a
lpw2    ldb     PIA1B
        lsrb
        bcs     lpw2
        inc     LPTPOS
        cmpa    #13
        bne     lpt9
        clr     LPTPOS
lpt9    rts
lpbit   stb     PIA1A
        ldx     LPTBTD
lpd     exg     a,a                     ; 16 cycles a count
        leax    -1,x
        bne     lpd
        rts
