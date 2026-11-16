; gvars.asm -- the variables up in RAM (only while the ROM is out), cleared
; at start-up
        org     $D000
VARLO
ACTS    rmb     NACT*AC_SIZE    ; the actors: foes, shots, things, people
PSTATE  rmb     2*PS_SIZE       ; each page: what it holds
RLIST   rmb     2*RL_MAX*2      ; each page: the sprites drawn on it (their first byte)
MUSTAB  rmb     144             ; the music's patterns and tracks
TBUF    rmb     40              ; a line of text being made
TXT1    rmb     32              ; a cave's two lines of words
TXT2    rmb     32
GOODS   rmb     3*4             ; a cave's things: (sprite, item, price, actor)
ROOMI   rmb     16              ; this dungeon room's facts (world.py)
LANDI   rmb     8               ; this land screen's
; --- what is kept: saved to the disk (SAVELEN bytes from SAVE)
SAVE
s_magic rmb     2               ; "SC"
hpmax   rmb     1               ; hearts x 2
hp      rmb     1               ; half hearts left
rupees  rmb     1
keys    rmb     1
bombs   rmb     1
items   rmb     1               ; IB_ bits
bsel    rmb     1               ; the item on B (IB_ bit number + 1, 0 none)
shards  rmb     1               ; bits 0-2
lscrn   rmb     1               ; where to start again: the land screen
lentx   rmb     1               ;   (the hero's place there)
lenty   rmb     1
LFLAGS  rmb     48              ; each land screen: bit 0 its secret opened
DFLAGS  rmb     64              ; each dungeon room: doors opened N E S W (0-3),
                                ;   its thing taken (4), visited (5), cleared (6)
CFLAGS  rmb     8               ; each cave: its gift taken
SAVEEND
SAVELEN equ     SAVEEND-SAVE
VARHI
