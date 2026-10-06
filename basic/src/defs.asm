; ---------------------------------------------------------------------------
; defs.asm -- COCO2 NANO BASIC: the machine and the RAM map
; ---------------------------------------------------------------------------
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
FARNO   equ $CF                 ; extended memory: 0 if it is there
FARTOP  equ $D0                 ; ... the next free byte of it (3)
FARCEL  equ $D3                 ; ... an element, copied out (5)
FARADR  equ $D8                 ; ... where it came from (3)
FARFLG  equ $DB                 ; ... GET/BLIT's array is out there
BRKTIM  equ $DB                 ; BRKCHK: the TIMER tick it last looked at
                                ; (shared: FARFLG lives only inside one
                                ; GET or BLIT, BRKCHK only between statements)
FARLEN  equ $DC                 ; ... and its bytes (2)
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
PROGST  equ $0601               ; program start without Extended graphics pages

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
