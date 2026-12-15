; ===========================================================================
; dwio.asm -- drives 4-7: a FujiNet's DriveWire drives #0-#3, for a backup and a restore (backup.asm),
; through the FujiNet Fast edition's Becker port.
;
;   $FF41  read: bit 1 set while a byte is waiting; every other bit 0
;   $FF42  read: the next byte; write: a byte for the FujiNet
;
; Only the FujiNet Fast edition of the CoCo Nano has the port.  Elsewhere
; $FF41 is the disk controller's (it reads $FF on a Nano), so nothing is
; sent unless $FF41 reads as a Becker port does (dwhere).
;
; A sector is DriveWire's READEX ($D2) or WRITE ($57): the opcode, the
; drive, the sector's number (LSN, 3 bytes: track * 18 + sector - 1), and
; for a write the 256 bytes; then the 16-bit sum of the 256 bytes, both
; ways; then the FujiNet's answer, 0 for done.  A bad sum or an error is
; tried again, four times in all; an empty slot (E_NOTRDY) or no answer
; within a few seconds is a drive not ready.
; ===========================================================================

BECKST  equ     $FF41
BECKDA  equ     $FF42

; dwhere: Z set if the Becker port is there.  A changed.
dwhere  lda     BECKST                  ; a Becker port reads 0 or 2
        anda    #$FD
        rts

; dwsec: secio for drives 4-7 (secio has pushed D, X, Y and set dk_op):
; sector dk_sec of track dk_trk, to or from the buffer at 2,s.  Carry set
; on a failure, dk_st then $80 not ready, $40 write protected, $10 failed.
dwsec   jsr     dwhere
        bne     dws_nr
        tst     dwdead          ; no FujiNet answered this look: none now
        bne     dws_nr
        lda     #4
        sta     dk_try
dws0    jsr     dwflush                 ; nothing stale in the way
        lda     #$D2                    ; READEX
        ldb     dk_op
        cmpb    #3
        bne     dws1
        lda     #$57                    ; WRITE
dws1    sta     BECKDA
        lda     dk_drv
        suba    #4
        sta     BECKDA
        clra                            ; (never CLR $FF42: it reads first)
        sta     BECKDA
        lda     dk_trk                  ; the LSN: track * 18 + sector - 1
        ldb     #18
        mul
        addb    dk_sec
        adca    #0
        subd    #1
        sta     BECKDA
        stb     BECKDA
        ldx     2,s                     ; the buffer
        ldy     #0                      ; the sum
        clrb                            ; 256 bytes
        lda     dk_op
        cmpa    #3
        beq     dwsw
dwsr    jsr     dwget
        bcs     dws_nr
        sta     ,x+
        jsr     dwsum
        decb
        bne     dwsr
        bra     dwsck
dwsw    lda     ,x+
        sta     BECKDA
        jsr     dwsum
        decb
        bne     dwsw
dwsck   tfr     y,d
        sta     BECKDA
        stb     BECKDA
        jsr     dwget                   ; the FujiNet's answer
        bcs     dws_nr
        tsta
        beq     dws_ok
        cmpa    #$F2                    ; E_WP
        beq     dws_wp
        cmpa    #$F6                    ; E_NOTRDY: an empty slot
        beq     dws_nr
        dec     dk_try                  ; the rest: again
        bne     dws0
        lda     #$10
        bra     dws_bad
dws_wp  lda     #$40
        bra     dws_bad
dws_nr  lda     #$80
dws_bad sta     dk_st
        orcc    #1
        puls    d,x,y,pc
dws_ok  clr     dk_st
        andcc   #$FE
        puls    d,x,y,pc

; dwsum: Y += A.  All else kept.
dwsum   pshs    d
        tfr     a,b
        clra
        leay    d,y
        puls    d,pc

; dwget: the next byte in A, carry clear; carry set if none came within
; about four seconds (at 1.79 MHz).
dwget   pshs    b,y
        ldb     #6
dwg1    ldy     #0
dwg2    lda     BECKST
        bita    #2
        bne     dwg3
        leay    -1,y
        bne     dwg2
        decb
        bne     dwg1
        lda     #1              ; nothing: FujiNet is not there
        sta     dwdead
        orcc    #1
        puls    b,y,pc
dwg3    lda     BECKDA
        andcc   #$FE
        puls    b,y,pc

; dwflush: whatever is waiting, thrown away (256 bytes at most)
dwflush pshs    d
        clrb
dwf1    lda     BECKST
        bita    #2
        beq     dwf9
        lda     BECKDA
        decb
        bne     dwf1
dwf9    puls    d,pc
