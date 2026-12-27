; ---------------------------------------------------------------------------
; defs.asm -- SUPER COCO NANO BASIC: the machine and the RAM map
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The RAM map is the one every CoCo memory map publishes for Color BASIC,
; because cartridges, tapes and Disk BASIC read and write these locations
; directly.  The names are this project's own.

; --- hardware -------------------------------------------------------------
PIA0A   equ $FF00               ; keyboard rows in, joystick comparator bit 7
PIA0AC  equ $FF01
PIA0B   equ $FF02               ; keyboard columns out
PIA0BC  equ $FF03
PIA1A   equ $FF20               ; DAC 7:2, printer 1, cassette in 0
PIA1AC  equ $FF21               ; CA2: cassette motor
PIA1B   equ $FF22               ; VDG mode 7:3, RAM size 2, sound 1, printer busy 0
PIA1BC  equ $FF23               ; CB2: sound enable
XMEM    equ $FF50                 ; the Nano's extended memory: address (3)
XMEMD   equ $FF53                 ; ... and the byte there, stepping on
SAMV0   equ $FFC0               ; SAM control: even address clears, odd sets
SAMF0   equ $FFC6               ; display offset F0..F6
SAMR1   equ $FFD8
SAMTY   equ $FFDE

; --- the GIME (TCC1014) ---------------------------------------------------------
INIT0   equ $FF90               ; 7 COCO, 6 MMU on, 5/4 GIME IRQ/FIRQ, 3 MC3
                                ; ($FE00 page fixed), 2 MC2, 1-0 the ROM map
INIT1   equ $FF91               ; 5 timer rate, 0 the MMU task
IRQENR  equ $FF92
FIRQENR equ $FF93
TIMERH  equ $FF94
VMODE   equ $FF98               ; 7 graphics, 2-0 lines a character row
VRES    equ $FF99               ; 6-5 lines, 4-2 width, 1-0 colours / attributes
VBORD   equ $FF9A
VSCRL   equ $FF9C
VOFFS   equ $FF9D               ; where the picture is, physical / 8 (2)
HOFFS   equ $FF9F
MMUTSK  equ $FFA0               ; the MMU: task 0's eight blocks, then task 1's
PALREG  equ $FFB0               ; the palette, 16
G0ROM32 equ $CE                 ; INIT0: COCO, MMU, MC3, MC2, 32K internal ROM
G0ROM16 equ $CC                 ; ... the 16K internal + 16K external map
G0GIME  equ $4E                 ; ... and the GIME's own video modes
WINMMU  equ MMUTSK+6            ; the window: task 0's $C000-$DFFF
WINDOW  equ $C000
WINBLK  equ $3E                 ; what it holds normally (this BASIC)
SIGADR  equ $8002               ; "SC": this BASIC is in the RAM

; --- direct page ------------------------------------------------------------
CHARAC  equ $01                 ; string scan: the delimiter
ENDCHR  equ $02                 ; ... and the second one
TMPLOC  equ $03
IFCTR   equ $04                 ; nesting of IF while skipping to an ELSE
DIMFLG  equ $05                 ; DIM is running
VALTYP  equ $06                 ; type of the last expression: 0 number, $FF string
GARBFL  equ $07                 ; garbage collection has run
ARYDIS  equ $08                 ; no array references (FN, FOR)
INPFLG  equ $09                 ; READ ($FF) or INPUT (0)
RELFLG  equ $0A                 ; relational operator bits
TEMPPT  equ $0B                 ; next free string temporary descriptor
LASTPT  equ $0D                 ; the last one used
TEMPTR  equ $0F
TMPTR1  equ $11
FPA2    equ $13                 ; 4 bytes, multiply/divide work
BOTSTK  equ $17                 ; the top of the FOR / GOSUB frames, as a statement starts
TXTTAB  equ $19                 ; start of the program
VARTAB  equ $1B                 ; start of simple variables
ARYTAB  equ $1D                 ; start of arrays
ARYEND  equ $1F                 ; end of arrays, start of free space
FRETOP  equ $21                 ; bottom of string space
STRTAB  equ $23                 ; next string goes below here
FRESPC  equ $25
MEMSIZ  equ $27                 ; top of BASIC's memory
OLDTXT  equ $29                 ; line number where STOP/END happened
BINVAL  equ $2B                 ; a binary value, line numbers above all
OLDPTR  equ $2D                 ; text pointer at STOP/END, for CONT
TINPTR  equ $2F
DATTXT  equ $31                 ; line of the current DATA
DATPTR  equ $33                 ; where the next READ comes from
DATTMP  equ $35
VARNAM  equ $37                 ; name of the variable being looked up
VARPTR  equ $39                 ; address of its value
VARDES  equ $3B
RELPTR  equ $3D
TRELFL  equ $3F
V40     equ $40                 ; scratch, through $4E: the multiply's sum
V41     equ $41                 ; and the divide's remainder use V40-V49
V42     equ $42
V43     equ $43
V44     equ $44
V45     equ $45
V46     equ $46
V47     equ $47
V48     equ $48
V49     equ $49
V4A     equ $4A
V4B     equ $4B
V4C     equ $4C
V4D     equ $4D
V4E     equ $4E
FP0EXP  equ $4F                 ; floating point accumulator 0: exponent
FPA0    equ $50                 ; ... 4 mantissa bytes
FP0SGN  equ $54                 ; ... sign, bit 7
COEFCT  equ $55
STRDES  equ $56                 ; 5-byte string descriptor scratch
FPCARY  equ $5B
FP1EXP  equ $5C                 ; accumulator 1
FPA1    equ $5D
FP1SGN  equ $61
RESSGN  equ $62                 ; sign of a result
FPSBYT  equ $63                 ; extra precision byte
COEFPT  equ $64
LSTTXT  equ $66
CURLIN  equ $68                 ; current line number, $FFFF in direct mode
DEVCFW  equ $6A                 ; console: tab field width
DEVLCF  equ $6B                 ; ... last tab field
DEVPOS  equ $6C                 ; ... print position
DEVWID  equ $6D                 ; ... line width
PRTDEV  equ $6E                 ; 0 screen-like, $FF cassette
DEVNUM  equ $6F                 ; 0 screen, $FE printer, $FF cassette, 1-15 disk
CINBFL  equ $70                 ; console input buffer flag (EOF)
RSTFLG  equ $71                 ; $55: a warm start is allowed
RSTVEC  equ $72                 ; ... and goes here (starts with NOP)
TOPRAM  equ $74                 ; top of physical RAM
FILSTA  equ $78                 ; cassette file status
CINCTR  equ $79                 ; characters in the cassette buffer
CINPTR  equ $7A
BLKTYP  equ $7C                 ; cassette block: type
BLKLEN  equ $7D                 ; ... length
CBUFAD  equ $7E                 ; ... buffer address
CCKSUM  equ $80                 ; ... checksum
CSRERR  equ $81                 ; ... error code
CPULWD  equ $83                 ; cassette pulse width
CPERTM  equ $84
CBTPHA  equ $85
CLSTSN  equ $86
GRBLOK  equ $86                 ; SET/RESET graphic block
IKEYIM  equ $87                 ; a key the BREAK check read, for INKEY$
CURPOS  equ $88                 ; cursor address on the text screen
SNDTON  equ $8C                 ; SOUND pitch
SNDDUR  equ $8D                 ; ... and duration
CMPMID  equ $8F                 ; cassette 1200/2400 Hz threshold
CMP0    equ $90
CMP1    equ $91
SYNCLN  equ $92                 ; leader length
BLKCNT  equ $94
LPTBTD  equ $95                 ; printer baud delay
LPTLND  equ $97                 ; printer line delay
LPTCFW  equ $99
LPTLCF  equ $9A
LPTWID  equ $9B
LPTPOS  equ $9C
EXECJP  equ $9D                 ; EXEC address
GETNCH  equ $9F                 ; CHRGET: next character  (code in RAM)
GETCCH  equ $A5                 ; ... current character
CHARAD  equ $A6                 ; ... the text pointer, inside the code
VAB     equ $AB                 ; scratch $AB-$AE
TRCFLG  equ $AF                 ; TRON
USRADR  equ $B0                 ; USR address (Color BASIC)
FORCOL  equ $B2                 ; graphics foreground colour (Extended)
BAKCOL  equ $B3

; --- page 1 -----------------------------------------------------------------
SW3VEC  equ $0100               ; JMP xxxx each, the hardware vectors' targets
SW2VEC  equ $0103
SWIVEC  equ $0106
NMIVEC  equ $0109
IRQVEC  equ $010C
FRQVEC  equ $010F
TIMVAL  equ $0112               ; TIMER, counted by the 60 Hz interrupt
USRJMP  equ $0114
RVSEED  equ $0115               ; RND's seed, 5 bytes
CASFLG  equ $011A               ; upper/lower case: $FF upper
DEBVAL  equ $011B               ; keyboard debounce delay
EXPJMP  equ $011D               ; exponentiation's vector
COMVEC  equ $0120               ; command tables: Color BASIC's stub ...
COMVE2  equ $012A               ; ... Extended BASIC's ...
COMVE3  equ $0134               ; ... and a disk BASIC's, 10 bytes each
USRTAB  equ $013E               ; USR0-USR9 (Extended)
DWUNIT  equ $0151               ; HDB-DOS's DriveWire unit (DRIVE #n): a slot
KEYBUF  equ $0152               ; keyboard roll-over table, 8 bytes
POTVAL  equ $015A               ; joystick values, 4 bytes
RVEC0   equ $015E               ; RAM hooks: 25 x 3 bytes, RTS until patched
RVECS   equ 25
STRSTK  equ $01A9               ; string temporary descriptors, 8 x 5 bytes
CFNBUF  equ $01D1               ; cassette file name block, 9 bytes
CASBUF  equ $01DA               ; cassette buffer, 256 bytes
LINHDR  equ $02DA
LINBUF  equ $02DC               ; line input buffer
LBUFMX  equ 250                 ; its size
STRBUF  equ $03D7
VIDRAM  equ $0400               ; text screen, 32 x 16
PROGST  equ $0E01               ; program start without graphics pages (after the DOS's RAM)

; --- the constant page, $FE00-$FEED: the CoCo 3's own state -------------------
; (always RAM, in every map: block $3F's top page with MC3 set)
H.INIT0 equ $FE00               ; what INIT0 holds ($FF90 cannot be read)
HFONT   equ $F09D               ; HPRINT's font, 8 bytes a character from $20,
                                ; where Tandy's is: programs read it (pins.asm)
H.MONTY equ $FE01               ; the palette's monitor: 0 RGB, 1 composite
H.WIDTH equ $FE02               ; the text screen: 0 32 columns, else 40 or 80
H.CURX  equ $FE03               ; 40/80: the cursor's column ...
H.CURY  equ $FE04               ; ... and row
H.ATTR  equ $FE05               ; ... the attribute characters are written with
H.ROWS  equ $FE06               ; ... 24 rows
H.UNDER equ $FE07               ; ... what the cursor covers (2)
H.HMODE equ $FE10               ; HSCREEN 0-4
H.HFG   equ $FE0A               ; HCOLOR foreground, background (where
H.HBG   equ $FE0B               ; Super Extended BASIC keeps them)
H.ONERR equ $FE20               ; ON ERR GOTO's line (0: none) (2)
H.ERNO  equ $FE22               ; ERNO: the last error's number
H.ERLIN equ $FE23               ; ERLIN: its line (2)
H.ONBRK equ $FE25               ; ON BRK GOTO's line (2)
H.ERSTK equ $FE27               ; the stack as the statement started (2)
H.ERTXT equ $FE29               ; ... and its text pointer (2)
H.RAMKB equ $FE30               ; the RAM, in K (2)
H.XMEMK equ $FE32               ; the Nano's extended memory, in K (2)
H.FARBL equ $FE34               ; blocks of the RAM BASIC's arrays may use
H.WINB  equ $FE35               ; the block in the window now
H.HBUFF equ $FE36               ; HBUFF: the buffer block's next free byte (2)
H.FARLM equ $FE38               ; the far RAM's size / 256 (2)
H.FARP  equ $FE3A               ; the far RAM's address being worked at (3)
H.WMAP  equ $FE3D               ; the window is moved
H.WCC   equ $FE3E               ; ... and the CC from before
FARNO   equ $FE3F               ; the Nano's extended memory port: 0 if there
H.FNDRV equ $FEE0               ; "FN": drives 0-3 are the FujiNet's (dw.asm).
                                ; It outlives a cold start (boot3.asm) (2)
FARTOP  equ $FE41               ; the far RAM: the next free byte of it (3)
FARCEL  equ $FE44               ; ... an element, copied out (5)
FARADR  equ $FE49               ; ... where it came from (3)
FARFLG  equ $FE4C               ; ... GET's array is out there
FARLEN  equ $FE4D               ; ... and its bytes (2)
BRKTIM  equ $FE4F               ; BRKCHK: the TIMER tick it last looked at
; the surface the drawing primitives work on (gfx.asm)
G.KIND  equ $FE50               ; 0 the PMODE screen, $FF the HSCREEN
G.BPR   equ $FE51               ; bytes a row
G.SHF   equ $FE52               ; pixels a byte, as a shift: 3, 2 or 1
G.MSK   equ $FE53               ; a pixel's place in its byte: 7, 3 or 1
G.MAXX  equ $FE54               ; the last column (2)
G.MAXY  equ $FE56               ; the last row (2)
G.SCL   equ $FE58               ; ECB's 256 x 192 to the mode: 1 halve x, 2 y
G.CMSK  equ $FE59               ; a pixel's colour bits: 1, 3 or 15
G.ALL   equ $FE5A               ; a colour times this is a byte of it
G.MTAB  equ $FE5B               ; the pixel masks for this depth (2)
G.WCOL  equ $FE5D               ; the colour drawn with: a pixel's value
G.ACOL  equ $FE5E               ; ... and a whole byte of it
G.BORD  equ $FE5F               ; PAINT's border colour
G.HX    equ $FE60               ; HSCREEN: the last point (2)
G.HY    equ $FE62
G.ANG   equ $FE64               ; HDRAW's angle and scale
G.SCAL  equ $FE65
G.TMP   equ $FE66               ; scratch (10)
G.SHOW  equ $FE70               ; on view: 0 text, 1 PMODE, 2 HSCREEN
EDFLG   equ $FE71               ; EDIT is putting the line in LINBUF
D.PTR   equ $FE72               ; DRAW: the string being read (2)
D.LEN   equ $FE74               ; ... what is left of it
D.FLG   equ $FE75               ; ... 1 no move (N), 2 no drawing (B)
D.ANG   equ $FE76               ; ... the angle and scale in use
D.SCL   equ $FE77
D.X     equ $FE78               ; ... the pen (2 + 2)
D.Y     equ $FE7A
D.TX    equ $FE7C               ; ... where a move goes (2 + 2)
D.TY    equ $FE7E
C.RX    equ $FE80               ; CIRCLE: the radii across and down (2 + 2)
C.RY    equ $FE82
C.K     equ $FE84               ; ... the point it is at, and the last
C.END   equ $FE85
R.X1    equ $FE86               ; GET/PUT: the rectangle's left dot (2)
R.W     equ $FE88               ; ... its width in dots (2)
R.H     equ $FE8A               ; ... its rows (2)
R.BOX   equ $FE8C               ; ... the bytes its dots cover a row (2)
R.STR   equ $FE8E               ; ... the bytes a row takes packed (2)
R.OFF   equ $FE90               ; ... the offset of the row's first byte (2)
R.Y     equ $FE92               ; ... the row (2)
R.ACT   equ $FE94               ; ... 0 GET, else PUT's action 1-5
R.G     equ $FE95               ; ... GET's G: packed from the left dot
R.SRC   equ $FE96               ; ... where the kept bytes are (2)
R.KIND  equ $FE98               ; ... 0 an array here, 1 out in the far RAM,
                                ; 2 an HBUFF buffer
R.IDX   equ $FE99               ; ... the dot being done, from the first (2)
R.FAR   equ $FE9B               ; ... a far array's address (3)
R.KB    equ $FE9E               ; ... a far array's byte, copied out
R.BXM   equ $FE9F               ; ... PUT whole bytes, as HPUT does
H.FNML  equ $FEE6               ; "F": the last LOADM was from the FujiNet
H.FREE  equ $FEE2               ; the banner's sum (4)
FEVECS  equ $FEEE               ; the 6809's vectors land here: SWI3 SWI2
                                ; FIRQ IRQ SWI NMI, a JMP each

; --- characters on the text screen ----------------------------------------
SPACE   equ $60                 ; a space, as the VDG shows it (green)
CURSCH  equ $AF                 ; the cursor block

; --- the RAM hooks ------------------------------------------------------------

RVEC1    equ RVEC0+3
RVEC2    equ RVEC0+6
RVEC3    equ RVEC0+9
RVEC4    equ RVEC0+12
RVEC5    equ RVEC0+15
RVEC6    equ RVEC0+18
RVEC7    equ RVEC0+21
RVEC8    equ RVEC0+24
RVEC9    equ RVEC0+27
RVEC10   equ RVEC0+30
RVEC11   equ RVEC0+33
RVEC12   equ RVEC0+36
RVEC13   equ RVEC0+39
RVEC14   equ RVEC0+42
RVEC15   equ RVEC0+45
RVEC16   equ RVEC0+48
RVEC17   equ RVEC0+51
RVEC18   equ RVEC0+54
RVEC19   equ RVEC0+57
RVEC20   equ RVEC0+60
RVEC21   equ RVEC0+63
RVEC22   equ RVEC0+66
RVEC23   equ RVEC0+69
RVEC24   equ RVEC0+72
