; ===========================================================================
; TOWER SPY -- an elevator-spy arcade game for the CoCo 3 (512K) and the
; CoCo 3 Nano.  Built by build.py: python3 build.py
;
; Copyright (C) 2026 the CoCo Nano project.  GPL v3 (see ../../LICENSE).
; ===========================================================================

        pragma  autobranchlength
        include "defs.asm"
        setdp   DPAGE

; ---------------------------------------------------------------------------
; $6000-$7FFF: the start and the data (TOWERSPY.BIN, LOADMed as it is)
        org     $6000
start   orcc    #$50
        clr     $FF40           ; the drive's motor off (BASIC's IRQ would have)
        lds     #STACK
        lda     #DPAGE
        tfr     a,dp
        lda     #$30            ; the code, loaded into blocks $30 and $31
        sta     MMU6
        lda     #$31
        sta     MMU7
        jmp     main

        include "gen.asm"
        include "levels.asm"
        include "music.asm"
        include "font.asm"

s_title fcc     "TOWER SPY"
        fcb     0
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
dataend equ     *

; ---------------------------------------------------------------------------
; $C000-$FDFF: the code (TSPYC1, TSPYC2)
        org     $C000
        include "snd.asm"
        include "gfx.asm"
        include "bg.asm"
        include "game.asm"
        include "draw3.asm"
        include "main.asm"
codeend equ     *
VAREND  equ     dpend

        end     start
