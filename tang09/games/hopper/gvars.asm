; gvars.asm -- the variables up in RAM (only while the ROM is out), cleared
; at start-up
        org     $C200
VARLO
LANES   rmb     NLANE*LN_SIZE   ; the lanes
PSTATE  rmb     3*PS_SIZE       ; each page: what it holds
TRACKS  rmb     8*16            ; the music's tracks
PATT    rmb     5*32            ; its patterns: where, how long
TBUF    rmb     40              ; a line of text being made
MSGBUF  rmb     20              ; a message being made
LPOSP   rmb     3*NLANE         ; each page, each lane: where it was drawn
LSLOTS  rmb     NLANE*(2*SL_SIZE+2) ; each lane: its pictures' kinds, and set up
MBUF2   rmb     320             ; the colours' swap: a picture's bytes
; the snake, the otter, the lady frog (critters.asm); swing takes each
; 8.8 place with its way (1 right) after it
snx     rmb     2               ; the middle's snake: x
snd     rmb     1
lso     rmb     2               ; the log's snake: how far along its log
lsd     rmb     1
lsx     rmb     1               ;   its x ($FF: not on the screen)
sna     rmb     1               ; the snakes' wriggle, the otter's paddling
oton    rmb     1               ; the otter: across the river now,
ott     rmb     2               ;   fields to its next time,
otr     rmb     1               ;   its row,
otx     rmb     2               ;   its x
lado    rmb     2               ; the lady frog: how far along her log
ladw    rmb     1
ladon   rmb     1               ;   0 not here, 1 on her log, 2 on the frog
ladt    rmb     2               ;   fields to her next visit
ladk    rmb     1               ;   her log (its thing in the lane)
ladx    rmb     1               ;   her x
VARHI
