; gvars.asm -- the variables up in RAM (only while the ROM is out), cleared
; at start-up
        org     $FB00
VARLO
PSTATE  rmb     3*PS_SIZE       ; each page: what it holds
CARS    rmb     NCAR*CR_SIZE    ; the other cars
OBJL    rmb     NOBJ*OB_SIZE    ; this picture's things, the farthest first
HUDTXT  rmb     32              ; the score lines, as they should be
MSG1    rmb     17              ; the message: its two lines
MSG2    rmb     17
MIMG    rmb     19*32           ; the message, drawn
CTAB    rmb     16              ; the text's colours: a nibble's byte
TBUF    rmb     16+3              ; digits being made
VARHI
