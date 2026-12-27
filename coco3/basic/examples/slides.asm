; slides.asm -- the HSCREEN to and from the Nano's extended memory
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
; Point the port ($FF50-$FF52) first.  EXEC SAVE copies the four blocks
; $30-$33 that hold the HSCREEN out through $FF53; EXEC LOAD brings them
; back.  Each block is put at $4000-$5FFF for a moment, by the MMU.
        org     $7F00
SAVE    pshs    cc
        orcc    #$50            ; no interrupts: $4000 is borrowed
        ldb     #$30            ; the HSCREEN's first block
s1      stb     $FFA2           ; ... at $4000
        ldx     #$4000
s2      lda     ,x+
        sta     $FF53           ; out; the port steps on by itself
        cmpx    #$6000
        bne     s2
        incb
        cmpb    #$34            ; four blocks, 32K
        bne     s1
        bra     done
LOAD    pshs    cc
        orcc    #$50
        ldb     #$30
l1      stb     $FFA2
        ldx     #$4000
l2      lda     $FF53
        sta     ,x+
        cmpx    #$6000
        bne     l2
        incb
        cmpb    #$34
        bne     l1
done    lda     #$3A            ; BASIC's own block back
        sta     $FFA2
        puls    cc,pc
        end
