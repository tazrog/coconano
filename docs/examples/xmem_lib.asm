; xmem_lib.asm -- the CoCo2 Nano's extended memory from 6809 assembly language
;
; 8 MB of the Tang Nano 20K's SDRAM (4 MB on the CoCo 3), outside the 6809's 64K, reached through
; four registers.  The routines below are the ones printed in the manual
; ("Extended memory"); tools/xmem_examples_check.py assembles and runs them.
; Each ";; LISTING name" ... ";; END" block is what the manual prints.

;; LISTING regs
XMHI    equ     $FF50           ; address bits 22-16 (21-16 on the CoCo 3)
XMMID   equ     $FF51           ; address bits 15-8
XMLO    equ     $FF52           ; address bits 7-0: writing it fetches the byte
XMDATA  equ     $FF53           ; the byte at the address; reading or writing
                                ; it steps the address on by one
;; END

;; LISTING detect
; XMTEST: carry clear if the extended memory is there, set if not.
; Only the Nano's port steps its address on when $FF53 is read, so this
; reads $FF53 and looks for the address to have moved.  It writes only
; $FF51 and $FF52, never $FF50.
XMTEST  lda     #$20
        sta     XMMID
        sta     XMLO            ; the address is now xx2020
        lda     XMDATA          ; read a byte: the address steps on
        lda     XMLO
        cmpa    #$21
        bne     xmt9
        lda     XMDATA          ; and again
        lda     XMLO
        cmpa    #$22
        bne     xmt9
        andcc   #$FE            ; carry clear: there
        rts
xmt9    orcc    #1              ; carry set: not there
        rts
;; END

;; LISTING set
; XMSET: point the port at A (address bits 19-16) and X (bits 15-0).
; STX stores its high byte first, so $FF52 is written last, and that
; fetches the byte there, ready to be read.
XMSET   sta     XMHI
        stx     XMMID           ; $FF51, then $FF52
        rts
;; END

;; LISTING copy
; XMPUT: Y bytes from main memory at X to the extended memory, from where
; the port is pointing.  XMGET: Y bytes from there back to X.
; Both leave X past the bytes copied and the port past them too.
XMPUT   lda     ,x+
        sta     XMDATA
        leay    -1,y
        bne     XMPUT
        rts

XMGET   lda     XMDATA
        sta     ,x+
        leay    -1,y
        bne     XMGET
        rts
;; END

;; LISTING fast
; XMPUTF, XMGETF: the same for an even Y, in 12 cycles a byte instead of
; 19.  U holds the data register's address, so each access to it is a
; 4-cycle STA ,U or LDA ,U, and one 16-bit access to main memory moves two
; bytes.  U is saved and put back.
XMPUTF  pshs    u
        ldu     #XMDATA
xpf1    ldd     ,x++
        sta     ,u
        stb     ,u
        leay    -2,y
        bne     xpf1
        puls    u,pc

XMGETF  pshs    u
        ldu     #XMDATA
xgf1    lda     ,u
        ldb     ,u
        std     ,x++
        leay    -2,y
        bne     xgf1
        puls    u,pc
;; END
