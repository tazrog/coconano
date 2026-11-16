; gvars.asm -- the variables up in RAM (only while the ROM is out), cleared
; at start-up
        org     $BC00
VARLO
OBJS    rmb     NOBJ*OB_SIZE    ; the enemies
HUMS    rmb     NHUM*HU_SIZE    ; the humanoids
BULS    rmb     NBUL*BU_SIZE    ; the enemies' shots and mines
PARTS   rmb     NPART*PA_SIZE   ; the pieces flying
LASERS  rmb     NLAS*LA_SIZE    ; the ship's beams
PSTATE  rmb     3*PS_SIZE       ; each page: what it holds
TBUF    rmb     40              ; a line of text being made
VISL    rmb     2*NOBJ+2        ; the enemies on the screen this step, 0 after
SLIST   rmb     3*SL_MAX*4      ; each page: its sprites, to rub out
RLIST   rmb     3*RL_MAX*3      ;   its lasers' runs
VARHI
BLIST   equ     $F200           ; each page: its bytes, to rub out (after HIGHT)
