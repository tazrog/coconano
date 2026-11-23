; ===========================================================================
; TOWER SPY -- the CoCo 2 edition: an elevator-spy arcade game for a 64K
; CoCo 2 (or the CoCo 2 Nano).  Built by build.py: python3 build.py
;
; Copyright (C) 2026 the CoCo Nano project.  GPL v3 (see ../../LICENSE).
; ===========================================================================

        pragma  autobranchlength
        include "defs2.asm"
        setdp   DPAGE

; ---------------------------------------------------------------------------
; $8400: the start (boot2 jumps here, in all-RAM mode), the data, the code
        org     $8400
start   orcc    #$50
        sta     SAMTY0+1        ; all RAM (boot2 has, but to be sure)
        clr     $FF40           ; the drive's motor off
        lds     #STACK
        lda     #DPAGE
        tfr     a,dp
        lbra    main

        include "gen2.asm"
        include "levels.asm"
        include "music2.asm"
        include "font.asm"

s_level fcc     "LEVEL nn  GET READY!"
        fcb     0
s_allfiles
        fcc     "ALL FILES! TO THE CAR"
        fcb     0
s_over  fcc     "GAME OVER"
        fcb     0
s_clear fcc     "WELL DONE! BONUS 2000"
        fcb     0
s_more  fcc     "FIND nn MORE FILES"
        fcb     0
s_files fcc     "FILES nn"
        fcb     0

        include "snd2.asm"
        include "gfx2.asm"
        include "bg2.asm"
        include "game.asm"
        include "draw2.asm"
        include "main2.asm"
codeend equ     *
VAREND  equ     dpend

        end     start
