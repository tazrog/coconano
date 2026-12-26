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
