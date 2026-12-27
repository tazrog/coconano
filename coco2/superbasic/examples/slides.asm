; slides.asm -- the slide show's machine code (SLIDES.BAS), at $7F00
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The port at $FF50-$FF52 has been pointed at the picture's place already.
        org     $7F00
SAVE    ldx     #$0E00                  ; $7F00: the PMODE 4 screen out
save1   lda     ,x+
        sta     $FF53
        cmpx    #$2600
        bne     save1
        rts
BACK    ldx     #$0E00                  ; $7F0E: and back in
back1   lda     $FF53
        sta     ,x+
        cmpx    #$2600
        bne     back1
        rts
