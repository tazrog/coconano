; ---------------------------------------------------------------------------
; ram2.asm -- SUPER COCO2 NANO BASIC's own variables
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; On a CoCo 3 these are in the constant page at $FE00.  A CoCo 2 running
; from ROM has no RAM up there, so they are in what the disk system leaves
; free of Disk BASIC's RAM, $0600-$0DFF: programs still start at $0E01 plus
; the graphics pages.  A cold start clears them all (DOSINI, dos.asm), but
; for the three that must live through one, at the end of the page-3 text
; buffer that number formatting never fills.
H.FNDRV equ $03FC               ; "FN": drives 0-3 are the FujiNet's (dw.asm) (2)
H.FNML  equ $03FE               ; "F": the last LOADM was from the FujiNet

H.ONERR equ $0C84               ; ON ERR GOTO's line (0: none) (2)
H.ERNO  equ $0C86               ; ERNO: the last error's number
H.ERLIN equ $0C87               ; ERLIN: its line (2)
H.ONBRK equ $0C89               ; ON BRK GOTO's line (2)
H.XMEMK equ $0C8B               ; the extended memory, in K (2)
H.FARBL equ $0C8D               ; not 0: there is some
H.FARLM equ $0C8E               ; its size / 256 (2)

H.FARP  equ $0CB7               ; the extended memory's address worked at (3)
FARNO   equ $0CBA               ; its port: 0 if there
FARTOP  equ $0CBB               ; BASIC's arrays in it: the next free byte (3)
FARCEL  equ $0CBE               ; ... an element, copied out (5)
FARADR  equ $0CC3               ; ... where it came from (3)
BRKTIM  equ $0CC6               ; BRKCHK: the TIMER tick it last looked at
EDFLG   equ $0CC7               ; EDIT is putting the line in LINBUF
; the screen the drawing primitives work on (gfx.asm)
G.BPR   equ $0CC8               ; bytes a row
G.SHF   equ $0CC9               ; pixels a byte, as a shift: 3 or 2
G.MSK   equ $0CCA               ; a pixel's place in its byte: 7 or 3
G.MAXX  equ $0CCB               ; the last column (2)
G.MAXY  equ $0CCD               ; the last row (2)
G.SCL   equ $0CCF               ; 256 x 192 to the mode: 1 halve x, 2 y
G.CMSK  equ $0CD0               ; a pixel's colour bits: 1 or 3
G.ALL   equ $0CD1               ; a colour times this is a byte of it
G.MTAB  equ $0CD2               ; the pixel masks for this depth (2)
G.WCOL  equ $0CD4               ; the colour drawn with: a pixel's value
G.ACOL  equ $0CD5               ; ... and a whole byte of it
G.BORD  equ $0CD6               ; PAINT's border colour
G.SHOW  equ $0CD7               ; on view: 0 text, 1 PMODE
G.TMP   equ $0CD8               ; scratch (10)
; scratch that no two statements want at once
D.PTR   equ $0CE2               ; DRAW: the string being read (2)
D.LEN   equ $0CE4               ; ... what is left of it
D.FLG   equ $0CE5               ; ... 1 no move (N), 2 no drawing (B)
D.ANG   equ $0CE6               ; ... the angle and scale in use
D.SCL   equ $0CE7
D.X     equ $0CE8               ; ... the pen (2 + 2)
D.Y     equ $0CEA
D.TX    equ $0CEC               ; ... where a move goes (2 + 2)
D.TY    equ $0CEE
C.RX    equ $0CE2               ; CIRCLE: the radii across and down (2 + 2)
C.RY    equ $0CE4
C.K     equ $0CE6               ; ... the point it is at, and the last
C.END   equ $0CE7
R.X1    equ $0CE2               ; GET/PUT: the rectangle's left dot (2)
R.W     equ $0CE4               ; ... its width in dots (2)
R.H     equ $0CE6               ; ... its rows (2)
R.BOX   equ $0CE8               ; ... the bytes its dots cover a row (2)
R.STR   equ $0CEA               ; ... the bytes a row takes packed (2)
R.OFF   equ $0CEC               ; ... the offset of the row's first byte (2)
R.Y     equ $0CEE               ; ... the row (2)
R.ACT   equ $0CF0               ; ... 0 GET, else PUT's action 1-5
R.G     equ $0CF1               ; ... GET's G: packed from the left dot
R.SRC   equ $0CF2               ; ... where the kept bytes are (2)
R.KIND  equ $0CF4               ; ... 0 an array here, 1 in extended memory
R.IDX   equ $0CF5               ; ... the dot being done, from the first (2)
R.FAR   equ $0CF7               ; ... a far array's address (3)
R.KB    equ $0CFA               ; ... a far array's byte, copied out
R.BXM   equ $0CFB               ; ... (always 0 here)
H.FREE  equ $0CE2               ; the banner's sum (4)
H.CELL  equ $0CFC               ; LPEEK's and LPOKE's byte (ends below $0D00,
                                ; the random files' records, dos2.asm)

; the second ROM's header (superb2.asm), after Disk BASIC's
DOSSIG  equ $C008               ; "S2", then the build's stamp (2)
DOSSUM  equ $C00C               ; the sum of the bytes from $E000 up
