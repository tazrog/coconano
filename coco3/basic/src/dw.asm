; dw.asm -- drives 4-7: a FujiNet's four slots, over DriveWire
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The FujiNet Fast edition of the CoCo 3 Nano has a Becker port, $FF41 and
; $FF42, on a 1,000,000-baud line to a FujiNet (an ESP32) that speaks
; DriveWire.  DSKIO sends drives 4-7 here, as DriveWire drives 0-3: the
; FujiNet's four slots, so its disks and the SD card's drives 0-3 are there
; at once and COPY and BACKUP go between them.
;
;   $FF41  read: bit 1 set while a byte is waiting; every other bit 0
;   $FF42  read: the next byte; write: a byte for the FujiNet
;
; Only the FujiNet Fast edition has the port.  On the others $FF41 is the
; disk controller's, which reads $FF there, and a write to $FF42 would
; switch a 32K cartridge's bank: so nothing is sent unless $FF41 reads as a
; Becker port does.
;
; A sector is DriveWire's READEX ($D2) or WRITE ($57): the opcode, the
; drive, the sector's number (LSN, 3 bytes: track * 18 + sector - 1), and
; for a write the 256 bytes; then a checksum, the 16-bit sum of the 256
; bytes, both ways; then the FujiNet's answer, 0 for done.  A bad checksum
; or an error is tried again, four times in all.  No answer at all within
; about five seconds (at 1.79 MHz; ten at 0.89) is a drive not ready, not
; tried again: no FujiNet plugged in, and nobody waits twenty seconds to
; learn it.
;
; The port's send buffer holds 64 bytes and the line takes 10 us a byte.
; The sending loop takes about 37 us a byte at 1.79 MHz, so it never fills.

BECKST  equ     $FF41
BECKDA  equ     $FF42

; DWIO: DSKIO for drives 4-7.  DCOPC 2 read / 3 write, DCDRV, DCTRK, DSEC,
; DCBPT in; DCSTA out: 0 done, $40 write protected, $80 not ready, $10 the
; sector failed.  All registers kept.
DWIO    pshs    d,x,y,u
        lda     BECKST                  ; a Becker port reads 0 or 2
        anda    #$FD
        lbne    dw_nrdy
        lda     #4
        sta     DTRY
dw_try  lbsr    dw_flush                ; nothing stale in the way
        lda     #$D2                    ; READEX
        ldb     DCOPC
        cmpb    #3
        lbne    dw_c1
        lda     #$57                    ; WRITE
dw_c1   lbsr    dw_put
        lda     DCDRV
        suba    #4
        lbsr    dw_put
        clra
        lbsr    dw_put
        lda     DCTRK                   ; the LSN: track * 18 + sector - 1
        ldb     #18
        mul
        addb    DSEC
        adca    #0
        subd    #1
        lbsr    dw_put
        tfr     b,a
        lbsr    dw_put
        ldx     DCBPT
        ldy     #0                      ; the checksum
        clrb                            ; 256 bytes
        lda     DCOPC
        cmpa    #3
        lbeq    dw_wr
dw_rd   lbsr    dw_get
        lbcs    dw_nrdy
        sta     ,x+
        lbsr    dw_sum
        decb
        lbne    dw_rd
        lbra    dw_ck
dw_wr   lda     ,x+
        lbsr    dw_put
        lbsr    dw_sum
        decb
        lbne    dw_wr
dw_ck   tfr     y,d
        lbsr    dw_put
        tfr     b,a
        lbsr    dw_put
        lbsr    dw_get                  ; the FujiNet's answer
        lbcs    dw_nrdy
        tsta
        lbeq    dw_end
        cmpa    #$F2                    ; E_WP
        lbeq    dw_wp
        cmpa    #$F6                    ; E_NOTRDY: an empty slot
        lbeq    dw_nrdy
        lda     #$10                    ; the rest: try again
        dec     DTRY
        lbne    dw_try
        lbra    dw_end
dw_wp   lda     #$40
        lbra    dw_end
dw_nrdy lda     #$80
dw_end  sta     DCSTA
        puls    d,x,y,u,pc

dw_put  sta     BECKDA
        rts

; dw_sum: Y += A.  All else kept.
dw_sum  pshs    d
        tfr     a,b
        clra
        leay    d,y
        puls    d,pc

; dw_get: the next byte in A, carry clear; carry set if none came in time.
dw_get  pshs    b,y
        ldb     #8
dw_g1   ldy     #0
dw_g2   lda     BECKST                  ; 18 cycles a pass, 65536 passes
        bita    #2
        lbne    dw_g3
        leay    -1,y
        lbne    dw_g2
        decb
        lbne    dw_g1
        coma
        puls    b,y,pc
dw_g3   lda     BECKDA
        andcc   #$FE
        puls    b,y,pc

; dw_flush: whatever is waiting, thrown away (256 bytes at most)
dw_flush pshs   d
        clrb
dw_f1   lda     BECKST
        bita    #2
        lbeq    dw_f9
        lda     BECKDA
        decb
        lbne    dw_f1
dw_f9   puls    d,pc
