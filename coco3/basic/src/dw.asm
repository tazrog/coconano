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
; The port's send buffer holds 64 bytes and its receive buffer 256; the line
; takes 10 us a byte.  At 1.79 MHz DWWRIT's loop takes 10.6 us a byte, so the
; first never fills, and DWREAD's about 18, so 512 bytes in one go still fit.

BECKST  equ     $FF41
BECKDA  equ     $FF42
DWTSEC  equ     8                       ; a sector's wait: 8 x 0.66 s
DWTPRG  equ     48                      ; a program's: 48 x 0.66 s

; DWREAD and DWWRIT are also what FujiNet's programs call, through [$D93F]
; and [$D941], where HDB-DOS and FujiDOS keep theirs (pins.asm): CONFIG, the
; lobby, and anything built with FujiNet's library for the CoCo.

; DWREAD: Y bytes from the FujiNet to X.  Out: Z set if they all came, C
; clear, X as it was, Y their 16-bit sum.  U kept; A and B not.  A program's
; wait is a long one, half a minute for each byte: a byte that came after it
; gave up would be taken for the next answer.
DWREAD  lda     #DWTPRG
dw_rd   pshs    cc,a,x,u                ; A the wait
        leau    ,x
        ldx     #0
        lbsr    dw_port
        lbne    dw_r8
dw_r1   ldb     BECKST
        bitb    #2
        lbeq    dw_r5
dw_r2   orcc    #$50                    ; the rest come fast: no interrupts
        ldb     BECKDA
        stb     ,u+
        abx
        leay    -1,y
        lbne    dw_r1
        ldb     #4                      ; Z: they all came
        lbra    dw_r9
dw_r8   clrb
dw_r9   lda     ,s
        anda    #$FA
        pshs    b
        ora     ,s+
        sta     ,s
        leay    ,x
        puls    cc,a,x,u,pc
dw_r5   lda     1,s                     ; nothing yet: wait
        pshs    y
        ldy     #0
dw_r6   ldb     BECKST                  ; 18 cycles a pass, 65536 passes
        bitb    #2
        lbne    dw_r7
        leay    -1,y
        lbne    dw_r6
        deca
        lbne    dw_r6
        puls    y
        lbra    dw_r8
dw_r7   puls    y
        lbra    dw_r2

; DWWRIT: the Y bytes at X to the FujiNet.  Out: X past them, Y 0; the rest
; kept.
DWWRIT  pshs    cc,a
        lbsr    dw_port
        lbne    dw_w9
dw_w1   lda     ,x+
        sta     BECKDA
        leay    -1,y
        lbne    dw_w1
dw_w9   puls    cc,a,pc

; dw_port: Z set if there is a Becker port, which reads 0 or 2.  A is lost.
dw_port lda     BECKST
        anda    #$FD
        rts

; DWIO: DSKIO for drives 4-7.  DCOPC 2 read / 3 write, DCDRV, DCTRK, DSEC,
; DCBPT in; DCSTA out: 0 done, $40 write protected, $80 not ready, $10 the
; sector failed.  All registers kept.
DWIO    pshs    d,x,y,u
        lbsr    dw_port
        lbne    dw_nrdy
        lda     #4
        sta     DTRY
dw_try  clrb                            ; nothing stale in the way: whatever
dw_f1   lda     BECKST                  ; is waiting thrown away (256 at most)
        bita    #2
        lbeq    dw_f9
        lda     BECKDA
        decb
        lbne    dw_f1
dw_f9   lda     DCTRK                   ; the LSN: track * 18 + sector - 1
        ldb     #18
        mul
        addb    DSEC
        adca    #0
        subd    #1
        pshs    d
        ldb     DCDRV
        subb    #4
        clra
        exg     a,b                     ; the drive, and the LSN's high byte
        pshs    d
        lda     #$D2                    ; READEX
        ldb     DCOPC
        cmpb    #3
        lbne    dw_c1
        lda     #$57                    ; WRITE
dw_c1   pshs    a
        leax    ,s
        ldy     #5
        lbsr    DWWRIT
        leas    5,s
        ldx     DCBPT
        ldy     #256
        cmpb    #3
        lbeq    dw_wr
        lda     #DWTSEC
        lbsr    dw_rd                   ; Y the checksum
        lbne    dw_nrdy
        lbra    dw_ck
dw_wr   lbsr    DWWRIT
        ldu     DCBPT
        ldx     #0
        clra                            ; 256 bytes
dw_sum  ldb     ,u+
        abx
        deca
        lbne    dw_sum
        leay    ,x
dw_ck   pshs    y
        leax    ,s
        ldy     #2
        lbsr    DWWRIT
        leax    ,s                      ; the FujiNet's answer
        ldy     #1
        lda     #DWTSEC
        lbsr    dw_rd
        puls    d                       ; (the flags kept)
        lbne    dw_nrdy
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

; DWAUTO: DOS n on a disk with no boot track: on drives 4-7 its AUTOEXEC.BAS
; is run, if it has one, and its drive made DRIVE's.  (Part of DOS, dos2.asm,
; which has no room for it.)
DWAUTO  lda     DCDRV
        cmpa    #4
        lblo    dw_au9
        sta     DNAMDV
        ldx     #DNAMBF
        ldu     #dw_auto
        ldb     #11
dw_au1  lda     ,u+
        sta     ,x+
        decb
        lbne    dw_au1
        jsr     DFIND
        lbcs    dw_au9                  ; not there: nothing to start
        lda     DNAMDV
        sta     DEFDRV
        jsr     d_dload
        jmp     d_dorun
dw_au9  rts
dw_auto fcc     "AUTOEXECBAS"
