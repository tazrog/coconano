; gvars.asm -- the variables up in RAM (only while the ROM is out), cleared
; at start-up
        org     $E800
VARLO
FSLOT   rmb     NSLOT           ; the convoy: 0 empty, 1 in place, 2 out of it
DIVS    rmb     NDIV*DV_SIZE    ; the aliens out of the convoy
BULS    rmb     NBUL*BU_SIZE    ; their shots
EXPS    rmb     NEXP*EX_SIZE    ; explosions
PSTATE  rmb     3*PS_SIZE       ; each page: what it holds
TBUF    rmb     40              ; a line of text being made
SLIST   rmb     3*SL_MAX*4      ; each page: its sprites, to rub out
RLIST   rmb     3*RL_MAX*4      ;   its boxes (address, width, lines)
VARHI
BLIST   equ     $F200           ; each page: its bytes, to rub out
