; ---------------------------------------------------------------------------
; mscompat.asm -- the places in the ROM that programs call by address
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Cartridges and machine-code programs were written against Microsoft's
; ROMs, and many call them not only through the $A000 vectors but at the
; addresses of routines inside: JSR $A928 to clear the screen (EDTASM+,
; Shooting Gallery), $A30A to put a character on it, $A1C1 to read the
; keyboard, $A974/$A976 for the sound, $B99C to print a message, $B3ED and
; $B4F4 in every USR routine.  This BASIC has its own code at those
; addresses, so pins.asm puts a jump at each one (tools/relax.py places them
; when it lays the ROM out) to the routines here, which take and give the
; registers as the published entry points do.  They are in the first 16K,
; which a cartridge sees in ROM mode.

; $A171: a character from the console in A, bit 7 clear
MSA171  bsr     MSA176
        anda    #$7F
        rts
; $A176: a character from the console: the keyboard (waiting, the cursor
; blinking) on device 0, else the open input file
MSA176  tst     <DEVNUM
        lbeq    KEYIN
        lbra    CASIN

; $A30A: A on the text screen, whatever the device; every register kept
MSA30A  pshs    d,x
        lbsr    scrout
        puls    d,x,pc

; $A951: a tone: SNDTON ($8C) the pitch, B the length in fifteenths
MSA951  lda     #4
        mul
        std     SNDDUR
        lbra    SNDPLY

; $A974 / $A976 (pins.asm): the sound off (A=0) or on (A=8)
MSSNDS  pshs    a
        lda     PIA1BC
        anda    #$F7
        ora     ,s+
        sta     PIA1BC
        rts

; $A9A2: the sound source from B's low two bits (PIA0 CA2, CB2): 0 the DAC,
; 1 the cassette, 2 the cartridge
MSA9A2  lda     PIA0AC
        anda    #$F7
        lsrb
        bcc     ms9a
        ora     #8
ms9a    sta     PIA0AC
        lda     PIA0BC
        anda    #$F7
        lsrb
        bcc     ms9b
        ora     #8
ms9b    sta     PIA0BC
        rts

; $B3ED: FPA0 as a signed integer in D (USR's argument)
MSB3ED  lbsr    CHKNUM
        lbra    INTA0
; $B4F4: D into FPA0, a number (USR's result)
MSB4F4  clr     <VALTYP
        lbra    GIVABF

; $B70B: an expression 0-255 in B, then the character after it in A
MSB70B  lbsr    GETBYT
        jmp     GETCCH

; $B99C: print the message from X+1 up to a 0 or a quote
MSB99C  lda     1,x
        beq     msb9
        cmpa    #'"'
        beq     msb9
        jsr     CHROUT
        leax    1,x
        bra     MSB99C
msb9    rts

; $BDCC: D as an unsigned number
MSBDCC  lbra    PRTUNS
