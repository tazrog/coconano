; ---------------------------------------------------------------------------
; pins.asm -- code that must be at one address: not included by scnbasic.asm
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; tools/relax.py reads this once the ROM is laid out and puts each block at
; its address, between two routines (after an RTS or a jump), with the gap
; before it filled.  Each block starts with a ";@PIN $addr" line.  These are
; the addresses that cartridges and programs call in Microsoft's ROMs; the
; routines behind them are in mscompat.asm.

;@PIN $8C1B
        jmp     RESET                   ; the reset vector, as a CoCo 3's
                                        ; (programs look for $8C at $FFFE)
;@PIN $A171
        jmp     MSA171                  ; a key, bit 7 clear
;@PIN $A176
        jmp     MSA176                  ; a character from the console
;@PIN $A1B1
        jmp     KEYIN                   ; a key, the cursor blinking
;@PIN $A1C1
        jmp     POLCAT                  ; the keyboard ($A000's)
;@PIN $A282
        jmp     CHROUT                  ; a character out ($A002's)
;@PIN $A30A
        jmp     MSA30A                  ; a character on the screen
;@PIN $A390
        jmp     LINEIN                  ; a line from the keyboard
;@PIN $A70B
        jmp     BLKIN                   ; a cassette block ($A006's)
;@PIN $A77C
        jmp     CSRDON                  ; cassette on, the leader ($A004's)
;@PIN $A7D8
        jmp     WRTLDR                  ; cassette on, write the leader
;@PIN $A7F4
        jmp     BLKOUT                  ; write a block ($A008's)
;@PIN $A91C
        jmp     CLSB                    ; CLS in colour B
;@PIN $A928
        jmp     CLRSCN                  ; clear the screen
;@PIN $A951
        jmp     MSA951                  ; a tone
;@PIN $A974
        clra                            ; $A974: the sound off
        fcb     $8C                     ; (CMPX #: skips the LDA)
        lda     #8                      ; $A976: the sound on
        jmp     MSSNDS
;@PIN $A9A2
        jmp     MSA9A2                  ; the sound's source
;@PIN $A9DE
        jmp     JOYIN                   ; the joysticks ($A00A's)
;@PIN $AE75
        jmp     RUN                     ; RUN, what follows it at CHARAD
;@PIN $B26D
        jmp     CKCOMA                  ; a comma, or ?SN
;@PIN $B3ED
        jmp     MSB3ED                  ; FPA0 to D
;@PIN $B4F4
        jmp     MSB4F4                  ; D to FPA0
;@PIN $B70B
        jmp     MSB70B                  ; an expression to B
;@PIN $B958
        lda     #13                     ; a new line
        jmp     CHROUT
;@PIN $B99C
        jmp     MSB99C                  ; a message
;@PIN $BDCC
        jmp     MSBDCC                  ; D as a number
;@PIN $D66C
        jmp     XDSKCN                  ; DSKCON, where Disk BASIC 1.0 has it
;@PIN $D75F
        jmp     XDSKCN                  ; ... and 1.1
;@PIN $D93F
        fdb     $D943                   ; HDB-DOS's DriveWire vectors, for
        fdb     $D946                   ; FujiNet's programs (dw.asm).  They
        jmp     DWREAD                  ; point at these two jumps, not past
        jmp     DWWRIT                  ; $E000: some programs take only
                                        ; $D800-$DFFF, where HDB-DOS's are,
                                        ; for a disk ROM with DriveWire
;@PIN $F09D
        include "font8.asm"             ; HFONT: FujiNet's CONFIG draws with it
;@PIN $F643
        jmp     WIDTHB                  ; WIDTH B (32, 40 or 80)
;@PIN $F6B8
        jmp     CLSB                    ; CLS in colour B, 40 and 80 columns
;@PIN $F8E7
        jmp     LOCAB                   ; the cursor to column A, row B, 40
;@PIN $F8F7
        jmp     LOCAB                   ; and 80 columns
