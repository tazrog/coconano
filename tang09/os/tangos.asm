* ===========================================================================
* TangOS -- the Tang09's operating system, in its 12 KB on-chip ROM
*
* A terminal.  It boots straight to a prompt (no menu), finds the SD card,
* and lets you move around its folders and run programs:
*
*     /GAMES> DIR                list the current folder
*     /GAMES> CD ARCADE          into a folder ( CD .. , CD / , CD A/B )
*     /GAMES/ARCADE> PONG        load PONG.BIN from here (or /BIN) and run it
*
* Programs are 6809 machine code in .BIN files: the CoCo's DECB format
* (lwasm --format=decb, or tools/as09.py) or a raw image, which loads at
* $1000.  A program runs with X pointing at its command line arguments and
* gets back to the prompt with RTS.  TangOS routines are called through the
* jump table at $C000 (include/tang09.inc).
*
* Memory: TangOS uses none of the user's 48 KB.  Its RAM is on chip, at
* $F000-$FDFF and the direct page $FF00-$FFEF.
* ===========================================================================

                INCLUDE "../include/tang09.inc"

* ---------------------------------------------------------------------------
* OS RAM
* ---------------------------------------------------------------------------
SECBUF          EQU     $F000           ; 512  sector buffer (directories, files)
FATBUF          EQU     $F200           ; 512  FAT sector buffer
LINEBUF         EQU     $F400           ; 128  command line
CWDPATH         EQU     $F480           ; 128  current folder, as text
TMPPATH         EQU     $F500           ; 128  path being built
IOBUF           EQU     $F580           ; 128  TYPE's buffer
HIST            EQU     $F600           ; 4 x 128 command history
WBUF            EQU     $F800           ; 512  the file being written
RAMVEC          EQU     $FA00           ; interrupt vectors, 2 bytes each
VSWI3           EQU     RAMVEC+0
VSWI2           EQU     RAMVEC+2
VFIRQ           EQU     RAMVEC+4
VIRQ            EQU     RAMVEC+6
VSWI            EQU     RAMVEC+8
VNMI            EQU     RAMVEC+10
STACKTOP        EQU     $FE00           ; $FB00-$FDFF

LINEMAX         EQU     126
HISTN           EQU     4

* file-writing state, after the vectors ($FA10-$FAFF)
                ORG     $FA10
fatsz           RMB     4               ; sectors per FAT
nfats           RMB     1
maxclus         RMB     4               ; first cluster number past the volume
fhint           RMB     4               ; where to look for a free cluster
fatdirty        RMB     1               ; FATBUF changed, not yet written
fsinfo          RMB     2               ; FSInfo sector (in the volume)
fsidone         RMB     1               ; FSInfo's free count made "unknown"
pclus           RMB     4               ; the folder findent looked in
entlba          RMB     4               ; where the entry being made/changed is
entoff          RMB     2
acl             RMB     4
wtmp            RMB     4
wopen           RMB     1               ; a file is open for writing
wname           RMB     11
wattr           RMB     1
wclus0          RMB     4               ; its first cluster (0 = none yet)
wclus           RMB     4               ; the cluster being written
wsize           RMB     4
wsecin          RMB     1               ; sectors of wclus used
wfill           RMB     2               ; bytes in WBUF
                IF      *>$FB00
                ERROR   "write state overflow"
                ENDIF

* direct page variables ($FF00-$FFEF)
                ORG     $FF00
crow            RMB     1               ; cursor row
ccol            RMB     1               ; cursor column
cattr           RMB     1               ; text attribute
cols            RMB     1               ; 80 or 160
scroll          RMB     1               ; hardware scroll row
caps            RMB     1               ; caps lock
kidx            RMB     1
kshift          RMB     1
tmp             RMB     4
tmp2            RMB     4
lba             RMB     4
clus            RMB     4
* SD
sdtype          RMB     1               ; 0 none 1 SDSC 2 SDHC
sdslot          RMB     1               ; SD_CTRL slot bit: 0 or 8
sdc             RMB     1               ; SD_CTRL base value (slot, fast)
sdarg           RMB     4
* FAT
fsok            RMB     1
spc             RMB     1               ; sectors per cluster
spcsh           RMB     1               ; log2(spc)
partlba         RMB     4
fatlba          RMB     4
datalba         RMB     4
rootclus        RMB     4               ; the root TangOS shows: /TANG09 if the card has one
volroot         RMB     4               ; the volume's own root (FAT32's)
cwdclus         RMB     4
seclba          RMB     4
secok           RMB     1
fatsec          RMB     4
fatok           RMB     1
* directory iterator
dclus           RMB     4
dsec            RMB     1
didx            RMB     1
* resolve
rclus           RMB     4
rattr           RMB     1
rsize           RMB     4
name83          RMB     11
nbuf            RMB     13              ; "NAME.EXT",0
* open file
fopen_ok        RMB     1
fclus0          RMB     4
fclus           RMB     4
fsize           RMB     4
fpos            RMB     4
fsecin          RMB     1
fdest           RMB     2
fcount          RMB     2
fdone           RMB     2
frun            RMB     2
* loader
lexec           RMB     2
llo             RMB     2
lhi             RMB     2
lseg            RMB     5
* line editor
lbp             RMB     2
llen            RMB     1
lpos            RMB     1
lmax            RMB     1
lrow            RMB     1
lcol            RMB     1
lhist           RMB     1
hcount          RMB     1
hhead           RMB     1
hsel            RMB     1
* shell
argp            RMB     2
cmdw            RMB     16
nlines          RMB     1
savesp          RMB     2
lastexec        RMB     2
cnt             RMB     2
cnt2            RMB     2
dnum            RMB     2
num32           RMB     4
digits          RMB     12
ndirs           RMB     2
nfiles          RMB     2
wcol            RMB     1
                IF      *>$FFF0
                ERROR   "direct page overflow"
                ENDIF

                SETDP   $FF

* ===========================================================================
* ROM: jump table
* ===========================================================================
                ORG     $C000
                JMP     cold            ; $C000
                JMP     warm            ; $C003
                JMP     a_putc          ; $C006
                JMP     a_puts          ; $C009
                JMP     a_getc          ; $C00C
                JMP     a_chkkey        ; $C00F
                JMP     a_prhex2        ; $C012
                JMP     a_prhex4        ; $C015
                JMP     a_prdec         ; $C018
                JMP     a_crlf          ; $C01B
                JMP     a_cls           ; $C01E
                JMP     a_setcur        ; $C021
                JMP     a_getcur        ; $C024
                JMP     a_setattr       ; $C027
                JMP     a_readline      ; $C02A
                JMP     a_fopen         ; $C02D
                JMP     a_fread         ; $C030
                JMP     a_fclose        ; $C033
                JMP     a_loadbin       ; $C036
                JMP     a_sdread        ; $C039
                JMP     a_sdwrite       ; $C03C
                JMP     a_delay         ; $C03F
                JMP     a_fsize         ; $C042
                JMP     a_resetvid      ; $C045
                JMP     a_fcreate       ; $C048
                JMP     a_fwrite        ; $C04B
                JMP     a_fdelete       ; $C04E
                JMP     a_mkdir         ; $C051
                JMP     a_rename        ; $C054

* Every call from a program comes in through one of these: it sets the OS
* direct page, and puts the caller's back on the way out.  A is passed
* through; the flags of the routine's result are kept (PULS DP leaves CC).
a_putc          PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     putc
                PULS    DP,PC
a_puts          PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     puts
                PULS    DP,PC
a_getc          PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     getc
                PULS    DP,PC
a_chkkey        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     chkkey
                PULS    DP,PC
a_prhex2        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     prhex2
                PULS    DP,PC
a_prhex4        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     prhex4
                PULS    DP,PC
a_prdec         PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     prdec
                PULS    DP,PC
a_crlf          PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     crlf
                PULS    DP,PC
a_cls           PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     cls
                PULS    DP,PC
a_setcur        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     setcurab
                PULS    DP,PC
a_getcur        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                LDA     <crow
                LDB     <ccol
                PULS    DP,PC
a_setattr       PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     setattr
                PULS    DP,PC
a_readline      PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                CLR     <lhist
                JSR     readline
                PULS    DP,PC
a_fopen         PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     fopen
                PULS    DP,PC
a_fread         PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     fread
                PULS    DP,PC
a_fclose        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                CLR     <fopen_ok
                JSR     fclosew
                PULS    DP,PC
a_fcreate       PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     fcreate
                PULS    DP,PC
a_fwrite        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     fwrite
                PULS    DP,PC
a_fdelete       PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     delete
                PULS    DP,PC
a_mkdir         PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     mkdir
                PULS    DP,PC
a_rename        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     rename
                PULS    DP,PC
a_loadbin       PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     loadbin
                PULS    DP,PC
a_sdread        PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     sdread
                PULS    DP,PC
a_sdwrite       PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     fatflush
                CLR     <secok          ; the cached sector may be stale now
                CLR     <fatok
                JSR     sdwrite
                PULS    DP,PC
a_delay         PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     delay
                PULS    DP,PC
a_fsize         LDX     #fsize
                RTS
a_resetvid      PSHS    A,DP
                LDA     #$FF
                TFR     A,DP
                PULS    A
                JSR     resetvid
                PULS    DP,PC

* ===========================================================================
* start
* ===========================================================================
cold            ORCC    #$50
                LDS     #STACKTOP
                LDA     #$FF
                TFR     A,DP
                CLR     SYS_IRQEN
                CLR     SYS_FIRQEN
                LDA     #$FF
                STA     SYS_IRQSTAT
                LDA     #160
                STA     <cols
                CLR     <caps
                CLR     <hcount
                CLR     <hhead
                CLR     <fsok
                CLR     <fopen_ok
                LDD     #LOADADDR
                STD     <lastexec
                LDD     #$FFFF          ; nothing loaded yet (for SAVE)
                STD     <llo
                CLR     <lhi
                CLR     <lhi+1
                CLR     wopen
                CLR     fatdirty
                JSR     setvecs
                JSR     resetvid
                JSR     cls
                LDX     #banner
                JSR     puts
                JSR     sysline
                JSR     mount
                JMP     shell

warm            ORCC    #$50
                LDA     #$FF
                TFR     A,DP
                LDS     #STACKTOP
                JSR     progclean
                JMP     shell

banner          FCB     $0E
                FCC     "Tang09"
                FCB     $0F
                FCN     "  6809 Computer   TangOS 1.0\r"

* the hardware line: speed, memory, display
sysline         LDX     #s_cpu
                JSR     puts
                JSR     prspeed
                LDX     #s_ram
                JSR     puts
                LDB     SYS_RAMMB
                CLRA
                JSR     prdec
                LDX     #s_ram2
                JMP     puts
s_cpu           FCN     "MC6809 at "
s_ram           FCN     " MHz    RAM "
s_ram2          FCN     " MB    Display 1280x720\r"

prspeed         LDA     SYS_CTRL
                LSRA
                ANDA    #3
                LDX     #s_speeds
                LDB     #4
                MUL
                LEAX    B,X
                JMP     puts
s_speeds        FCN     "1.8"
                FCN     "4.0"
                FCN     "5.4"
                FCN     "8.1"

* interrupt vectors in RAM, pointing at the defaults
setvecs         LDX     #rti_only
                STX     VSWI3
                STX     VSWI2
                STX     VFIRQ
                LDX     #irq_default
                STX     VIRQ
                LDX     #swi_debug
                STX     VSWI
                LDX     #nmi_break
                STX     VNMI
                RTS

i_swi3          JMP     [VSWI3]
i_swi2          JMP     [VSWI2]
i_firq          JMP     [VFIRQ]
i_irq           JMP     [VIRQ]
i_swi           JMP     [VSWI]
i_nmi           JMP     [VNMI]

rti_only        RTI

* An interrupt nobody asked for: turn them all off rather than loop forever.
irq_default     CLR     SYS_IRQEN
                LDA     #$FF
                STA     SYS_IRQSTAT
                RTI

* The panel's break button (S2): back to the prompt, whatever was running.
nmi_break       LDA     #$FF
                TFR     A,DP
                LDS     #STACKTOP
                JSR     resetvid
                JSR     setvecs
                LDX     #s_break
                JSR     puts
                JMP     shell
s_break         FCN     "\r*** BREAK ***\r"

* SWI: a breakpoint.  Shows the registers; any key continues, Esc stops.
swi_debug       LDA     #$FF
                TFR     A,DP
                TFR     S,U
                LDX     #s_swi
                JSR     puts
                LDD     10,U
                SUBD    #1
                JSR     prhex4
                LDX     #s_rcc
                JSR     puts
                LDA     ,U
                JSR     prhex2
                LDX     #s_ra
                JSR     puts
                LDA     1,U
                JSR     prhex2
                LDX     #s_rb
                JSR     puts
                LDA     2,U
                JSR     prhex2
                LDX     #s_rdp
                JSR     puts
                LDA     3,U
                JSR     prhex2
                LDX     #s_rx
                JSR     puts
                LDD     4,U
                JSR     prhex4
                LDX     #s_ry
                JSR     puts
                LDD     6,U
                JSR     prhex4
                LDX     #s_ru
                JSR     puts
                LDD     8,U
                JSR     prhex4
                LDX     #s_rs
                JSR     puts
                TFR     U,D
                ADDD    #12
                JSR     prhex4
                JSR     crlf
                JSR     getc
                CMPA    #K_ESC
                BNE     @go
                JMP     nmi_break
@go             RTI
s_swi           FCN     "\rSWI at "
s_rcc           FCN     "  CC="
s_ra            FCN     " A="
s_rb            FCN     " B="
s_rdp           FCN     " DP="
s_rx            FCN     " X="
s_ry            FCN     " Y="
s_ru            FCN     " U="
s_rs            FCN     " S="

* ===========================================================================
* console
* ===========================================================================
* text mode, default colours and font palette, cursor on
resetvid        LDA     #VM_TEXT
                STA     VID_MODE
                LDA     <cols
                CMPA    #80
                BNE     @w
                LDA     #VC_AUTOATTR+VC_WIDE
                BRA     @c
@w              LDA     #VC_AUTOATTR
@c              STA     VID_CTRL
                CLR     VID_TXTPAL
                CLR     VID_BACKDROP
                LDA     #$03
                STA     VID_CURCTL
                LDA     #$07
                JSR     setattr
                LDA     <scroll
                STA     VID_SCROLL
                JSR     setcur
* palette entries 0-15: the standard text colours
                LDD     #VR_PALETTE
                STD     VID_ADDR
                LDX     #pal16
                LDB     #16
@p              LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                LDA     ,X+
                STA     VID_DATA
                STA     VID_DATA        ; the fourth byte of the entry
                DECB
                BNE     @p
                RTS
pal16           FCB     $00,$00,$00, $00,$00,$AA, $00,$AA,$00, $00,$AA,$AA
                FCB     $AA,$00,$00, $AA,$00,$AA, $AA,$55,$00, $AA,$AA,$AA
                FCB     $55,$55,$55, $55,$55,$FF, $55,$FF,$55, $55,$FF,$FF
                FCB     $FF,$55,$55, $FF,$55,$FF, $FF,$FF,$55, $FF,$FF,$FF

setattr         STA     <cattr
                STA     VID_ATTR
                RTS

* A = screen row -> D = VRAM address of its first cell
rowaddr         ADDA    <scroll
                CMPA    #45
                BLO     @a
                SUBA    #45
@a              LSLA
                LDX     #rowtab
                LDD     A,X
                RTS
rowtab          FDB     0,160,320,480,640,800,960,1120,1280,1440
                FDB     1600,1760,1920,2080,2240,2400,2560,2720,2880,3040
                FDB     3200,3360,3520,3680,3840,4000,4160,4320,4480,4640
                FDB     4800,4960,5120,5280,5440,5600,5760,5920,6080,6240
                FDB     6400,6560,6720,6880,7040

* VID_ADDR = the cell under the cursor
curaddr         PSHS    X
                LDA     <crow
                BSR     rowaddr
                ADDB    <ccol
                ADCA    #0
                STD     VID_ADDR
                PULS    X,PC

setcurab        STA     <crow
                STB     <ccol
setcur          LDA     <crow
                STA     VID_CURROW
                LDA     <ccol
                STA     VID_CURCOL
                RTS

* write A at the cursor and step right, no wrapping (the line editor's)
vput            PSHS    D
                BSR     curaddr
                LDA     ,S
                STA     VID_DATA
                INC     <ccol
                PULS    D,PC

* putc: A = character.  Keeps every register.
*   $0D/$0A new line   $08 back   $09 tab   $0C clear screen
*   $0E/$0F bright/normal colour   everything from $20 up: a character
putc            PSHS    D,X,Y
                CMPA    #$20
                BHS     @pr
                CMPA    #$0D
                BEQ     @nl
                CMPA    #$0A
                BEQ     @nl
                CMPA    #$08
                BEQ     @bs
                CMPA    #$09
                BEQ     @tab
                CMPA    #$0C
                BEQ     @ff
                CMPA    #$0E
                BEQ     @hi
                CMPA    #$0F
                BEQ     @lo
                BRA     @x
@pr             BSR     vput
                LDA     <ccol
                CMPA    <cols
                BLO     @sc
@nl             JSR     newline
                BRA     @x
@sc             JSR     setcur
                BRA     @x
@bs             LDA     <ccol
                BEQ     @x
                DEC     <ccol
                JSR     setcur
                BRA     @x
@tab            LDA     #' '
                BSR     vput
                LDA     <ccol
                CMPA    <cols
                BHS     @nl
                BITA    #7
                BNE     @tab
                JSR     setcur
                BRA     @x
@ff             JSR     cls
                BRA     @x
@hi             LDA     <cattr
                ORA     #$08
                JSR     setattr
                BRA     @x
@lo             LDA     <cattr
                ANDA    #$F7
                JSR     setattr
@x              PULS    D,X,Y,PC

crlf            PSHS    A
                LDA     #13
                BSR     putc
                PULS    A,PC

newline         CLR     <ccol
                LDA     <crow
                CMPA    #44
                BHS     @up
                INC     <crow
                JMP     setcur
@up             LDA     <scroll         ; scroll the whole screen: one register
                INCA
                CMPA    #45
                BLO     @s
                CLRA
@s              STA     <scroll
                STA     VID_SCROLL
                LDA     #44
                BSR     clrrow
                JMP     setcur

* clear screen row A
clrrow          JSR     rowaddr
                STD     VID_ADDR
                LDA     #' '
                LDB     #160
@c              STA     VID_DATA
                DECB
                BNE     @c
                RTS

* clear from the cursor to the end of the line, cursor stays
clreol          PSHS    D
                LDB     <ccol
                PSHS    B
                JSR     curaddr
                LDB     <ccol
                LDA     #' '
@c              CMPB    <cols
                BHS     @d
                STA     VID_DATA
                INCB
                BRA     @c
@d              PULS    B
                STB     <ccol
                PULS    D,PC

cls             PSHS    D,X
                CLR     <scroll
                CLR     VID_SCROLL
                LDD     #0
                STD     VID_ADDR
                LDX     #45*160
                LDA     #' '
@c              STA     VID_DATA
                LEAX    -1,X
                BNE     @c
                CLR     <crow
                CLR     <ccol
                JSR     setcur
                PULS    D,X,PC

puts            PSHS    A,X
@n              LDA     ,X+
                BEQ     @d
                JSR     putc
                BRA     @n
@d              PULS    A,X,PC

putsp           PSHS    A
                LDA     #' '
                JSR     putc
                PULS    A,PC

prhex4          PSHS    D
                BSR     prhex2
                TFR     B,A
                BSR     prhex2
                PULS    D,PC
prhex2          PSHS    A
                LSRA
                LSRA
                LSRA
                LSRA
                BSR     @nib
                LDA     ,S
                BSR     @nib
                PULS    A,PC
@nib            ANDA    #$0F
                ADDA    #'0'
                CMPA    #'9'
                BLS     @o
                ADDA    #7
@o              JMP     putc

* D as unsigned decimal
prdec           PSHS    D,X
                STD     <num32+2
                CLR     <num32
                CLR     <num32+1
                BSR     prdec32
                PULS    D,X,PC

* the 32-bit number at num32 as decimal (num32 is consumed)
prdec32         PSHS    D,X
                LDX     #digits
@l              JSR     div10           ; num32 /= 10, B = remainder
                ADDB    #'0'
                STB     ,X+
                LDD     <num32
                BNE     @l
                LDD     <num32+2
                BNE     @l
@p              LDA     ,-X
                JSR     putc
                CMPX    #digits
                BHI     @p
                PULS    D,X,PC

* num32 = num32 / 10, B = remainder
div10           PSHS    A
                CLRB                    ; remainder
                LDA     #32
                STA     <tmp2
@b              LSL     <num32+3
                ROL     <num32+2
                ROL     <num32+1
                ROL     <num32
                ROLB
                CMPB    #10
                BLO     @n
                SUBB    #10
                INC     <num32+3
@n              DEC     <tmp2
                BNE     @b
                PULS    A,PC

* how many digits num32 would print as (for right alignment) -> A
* (prints nothing; uses tmp)
numwidth        LDD     <num32
                STD     <tmp
                LDD     <num32+2
                STD     <tmp+2
                CLRA
                PSHS    A
@l              INC     ,S
                JSR     div10
                LDD     <num32
                BNE     @l
                LDD     <num32+2
                BNE     @l
                LDD     <tmp
                STD     <num32
                LDD     <tmp+2
                STD     <num32+2
                PULS    A,PC

* ===========================================================================
* keyboard
* ===========================================================================
* chkkey: A = next key, or A = 0 with Z set if there is none
chkkey          PSHS    B,X
@n              LDA     KBD_STAT
                BITA    #1
                BEQ     @none
                LDB     KBD_MOD
                LDA     KBD_KEY         ; reading it takes it off the queue
                BSR     xlate
                TSTA
                BEQ     @n
                PULS    B,X,PC
@none           CLRA
                PULS    B,X,PC

getc            BSR     chkkey
                BEQ     getc
                RTS

* USB usage A with modifiers B -> character A (0 for nothing)
xlate           CMPA    #$39            ; Caps Lock
                BNE     @a
                COM     <caps
                CLRA
                RTS
@a              SUBA    #4
                BLO     @z
                CMPA    #96
                BHS     @z
                STA     <kidx
                BITB    #$11            ; Ctrl: letters become $01-$1A
                BEQ     @b
                CMPA    #26
                BHS     @b
                INCA
                RTS
@b              CLR     <kshift
                BITB    #$22            ; Shift
                BEQ     @c
                COM     <kshift
@c              LDA     <kidx
                CMPA    #26
                BHS     @d
                TST     <caps
                BEQ     @d
                COM     <kshift
@d              LDX     #keyn
                TST     <kshift
                BEQ     @e
                LDX     #keys
@e              LDA     <kidx
                LDA     A,X
                RTS
@z              CLRA
                RTS

* usage $04-$63, unshifted and shifted
keyn            FCC     "abcdefghijklmnopqrstuvwxyz"
                FCC     "1234567890"
                FCB     $0D,$1B,$08,$09,$20
                FCC     "-=[]\\#;'`,./"
                FCB     0                                   ; Caps Lock
                FCB     $91,$92,$93,$94,$95,$96,$97,$98,$99,$9A,$9B,$9C
                FCB     0,0,0                               ; PrtSc ScrLk Pause
                FCB     K_INS,K_HOME,K_PGUP,K_DEL,K_END,K_PGDN
                FCB     K_RIGHT,K_LEFT,K_DOWN,K_UP
                FCB     0                                   ; Num Lock
                FCC     "/*-+"
                FCB     $0D
                FCC     "1234567890."
keys            FCC     "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                FCC     "!@#$%^&*()"
                FCB     $0D,$1B,$08,$09,$20
                FCC     "_+{}|~:\"~<>?"
                FCB     0
                FCB     $91,$92,$93,$94,$95,$96,$97,$98,$99,$9A,$9B,$9C
                FCB     0,0,0
                FCB     K_INS,K_HOME,K_PGUP,K_DEL,K_END,K_PGDN
                FCB     K_RIGHT,K_LEFT,K_DOWN,K_UP
                FCB     0
                FCC     "/*-+"
                FCB     $0D
                FCC     "1234567890."

* Esc or Ctrl-C waiting?  C=1 if so (anything else is thrown away)
chkbrk          JSR     chkkey
                BEQ     @no
                CMPA    #K_ESC
                BEQ     @y
                CMPA    #3
                BEQ     @y
@no             ANDCC   #$FE
                RTS
@y              ORCC    #1
                RTS

* D = milliseconds to wait
delay           PSHS    D,X
                LDA     SYS_MS          ; latches the rest
                LDX     SYS_MS+2
                STX     <tmp2
@w              LDA     SYS_MS
                LDD     SYS_MS+2
                SUBD    <tmp2
                CMPD    ,S
                BLO     @w
                PULS    D,X,PC

* ===========================================================================
* SD card (SPI)
* ===========================================================================
spix            STA     SD_DATA
@w              LDA     SD_CTRL
                BMI     @w
                LDA     SD_DATA
                RTS

sdsel           LDA     <sdc
                ORA     #1
                STA     SD_CTRL
                RTS
sddes           LDA     <sdc
                STA     SD_CTRL
                LDA     #$FF
                BRA     spix

* send command A (arg in sdarg, CRC B) -> A = R1
sdcmd           PSHS    D
                BSR     sdsel
                LDA     #$FF
                BSR     spix
                LDA     ,S
                ORA     #$40
                BSR     spix
                LDA     <sdarg
                BSR     spix
                LDA     <sdarg+1
                BSR     spix
                LDA     <sdarg+2
                BSR     spix
                LDA     <sdarg+3
                BSR     spix
                LDA     1,S
                BSR     spix
                LDB     #10
@r              LDA     #$FF
                BSR     spix
                TSTA
                BPL     @d
                DECB
                BNE     @r
@d              LEAS    2,S
                RTS

clrarg          CLR     <sdarg
                CLR     <sdarg+1
                CLR     <sdarg+2
                CLR     <sdarg+3
                RTS

* bring up the card in slot <sdslot.  C=1 if there is none.
sdinit          CLR     <sdtype
                LDA     <sdslot
                STA     <sdc
                STA     SD_CTRL
                LDB     #10
@clk            LDA     #$FF
                BSR     spix
                DECB
                BNE     @clk
                LDB     #8              ; CMD0 until idle
                STB     <kidx
@c0             BSR     clrarg
                CLRA
                LDB     #$95
                BSR     sdcmd
                PSHS    A
                BSR     sddes
                PULS    A
                CMPA    #$01
                BEQ     @c8
                DEC     <kidx
                BNE     @c0
                LBRA    @fail
@c8             LDD     #$0000
                STD     <sdarg
                LDD     #$01AA
                STD     <sdarg+2
                LDA     #8
                LDB     #$87
                BSR     sdcmd
                STA     <tmp            ; R1
                BITA    #$04            ; illegal command: a version 1 card
                BNE     @v1
                JSR     spix4           ; R7: voltage and check pattern
                JSR     sddes
                LDD     #$4000          ; HCS
                STD     <sdarg
                CLR     <sdarg+2
                CLR     <sdarg+3
                BRA     @a41
@v1             JSR     sddes
                JSR     clrarg
@a41            LDX     #2000           ; about two seconds
@al             LDD     <sdarg
                PSHS    D
                JSR     clrarg
                LDA     #55
                LDB     #$65
                JSR     sdcmd
                JSR     sddes
                PULS    D
                STD     <sdarg
                LDA     #41
                LDB     #$77
                JSR     sdcmd
                PSHS    A
                JSR     sddes
                PULS    A
                TSTA
                BEQ     @rdy
                LDD     #1
                JSR     delay
                LEAX    -1,X
                BNE     @al
                BRA     @fail
@rdy            LDA     #1
                STA     <sdtype         ; SDSC until CMD58 says otherwise
                LDA     <tmp
                BITA    #$04
                BNE     @blk
                JSR     clrarg
                LDA     #58
                LDB     #$FD
                JSR     sdcmd
                JSR     spix4
                JSR     sddes
                LDA     <tmp2           ; OCR byte 0: bit 6 is CCS
                BITA    #$40
                BEQ     @blk
                LDA     #2
                STA     <sdtype
                BRA     @fast
@blk            JSR     clrarg          ; byte-addressed card: 512-byte blocks
                LDA     #$02
                STA     <sdarg+2
                LDA     #16
                LDB     #$15
                JSR     sdcmd
                JSR     sddes
@fast           LDA     <sdc
                ORA     #$02
                STA     <sdc
                STA     SD_CTRL
                ANDCC   #$FE
                RTS
@fail           CLR     <sdtype
                ORCC    #1
                RTS

* four response bytes into tmp2
spix4           LDX     #tmp2
                LDB     #4
@r              LDA     #$FF
                JSR     spix
                STA     ,X+
                DECB
                BNE     @r
                RTS

* sdarg = the block address for LBA [X]
sdaddr          LDD     ,X
                STD     <sdarg
                LDD     2,X
                STD     <sdarg+2
                LDA     <sdtype
                CMPA    #2
                BEQ     @d
                LDA     <sdarg+1        ; byte address: LBA * 512
                STA     <sdarg
                LDA     <sdarg+2
                STA     <sdarg+1
                LDA     <sdarg+3
                STA     <sdarg+2
                CLR     <sdarg+3
                LSL     <sdarg+2
                ROL     <sdarg+1
                ROL     <sdarg
@d              RTS

* read the sector at LBA [X] into [Y].  C=1 on error.
sdread          PSHS    D,X,Y
                LDA     <sdtype
                BEQ     @err
                BSR     sdaddr
                LDA     #17
                LDB     #$FF
                JSR     sdcmd
                TSTA
                BNE     @err
                LDX     #0
@t              LDA     #$FF
                JSR     spix
                CMPA    #$FE
                BEQ     @dat
                LEAX    -1,X
                BNE     @t
                BRA     @err
@dat            LDY     4,S
                LDX     #512
                LDA     <sdc
                ORA     #$05            ; CS and AUTO: each read starts the next byte
                STA     SD_CTRL
                LDA     #$FF
                STA     SD_DATA
@w              LDA     SD_CTRL
                BMI     @w
@b              LDA     SD_DATA
                STA     ,Y+
                LEAX    -1,X
                BNE     @b
                LDA     <sdc            ; AUTO off (one CRC byte is in flight)
                ORA     #$01
                STA     SD_CTRL
@w2             LDA     SD_CTRL
                BMI     @w2
                LDA     #$FF            ; the second CRC byte
                JSR     spix
                JSR     sddes
                ANDCC   #$FE
                PULS    D,X,Y,PC
@err            JSR     sddes
                ORCC    #1
                PULS    D,X,Y,PC

* write [Y] to the sector at LBA [X].  C=1 on error.
sdwrite         PSHS    D,X,Y
                LDA     <sdtype
                BEQ     @err
                JSR     sdaddr
                LDA     #24
                LDB     #$FF
                JSR     sdcmd
                TSTA
                BNE     @err
                LDA     #$FF
                JSR     spix
                LDA     #$FE
                JSR     spix
                LDY     4,S
                LDX     #512
@b              LDA     ,Y+
                JSR     spix
                LEAX    -1,X
                BNE     @b
                LDA     #$FF
                JSR     spix
                LDA     #$FF
                JSR     spix
                LDA     #$FF
                JSR     spix
                ANDA    #$1F
                CMPA    #$05
                BNE     @err
                LDX     #0
@busy           LDA     #$FF
                JSR     spix
                TSTA
                BNE     @ok
                LEAX    -1,X
                BNE     @busy
                BRA     @err
@ok             JSR     sddes
                ANDCC   #$FE
                PULS    D,X,Y,PC
@err            JSR     sddes
                ORCC    #1
                PULS    D,X,Y,PC

* ===========================================================================
* 32-bit helpers (big-endian, through pointers)
* ===========================================================================
add32           LDD     2,U             ; [U] += [X]
                ADDD    2,X
                STD     2,U
                LDD     ,U
                ADCB    1,X
                ADCA    ,X
                STD     ,U
                RTS
mov32           LDD     ,X              ; [U] = [X]
                STD     ,U
                LDD     2,X
                STD     2,U
                RTS
cmp32           LDD     ,U              ; flags of [U] - [X], unsigned
                CMPD    ,X
                BNE     @d
                LDD     2,U
                CMPD    2,X
@d              RTS
le32            LDA     ,X              ; [U] = the little-endian number at [X]
                STA     3,U
                LDA     1,X
                STA     2,U
                LDA     2,X
                STA     1,U
                LDA     3,X
                STA     ,U
                RTS

* ===========================================================================
* FAT32 (read-only)
* ===========================================================================
* the sector at lba into SECBUF (kept if it is already there)
readsec         PSHS    D,X,Y,U
                TST     <secok
                BEQ     @rd
                LDU     #lba
                LDX     #seclba
                BSR     cmp32
                BEQ     @ok
@rd             CLR     <secok
                LDX     #lba
                LDY     #SECBUF
                JSR     sdread
                BCS     @err
                LDU     #seclba
                LDX     #lba
                BSR     mov32
                LDA     #1
                STA     <secok
@ok             ANDCC   #$FE
                PULS    D,X,Y,U,PC
@err            ORCC    #1
                PULS    D,X,Y,U,PC

* the FAT sector at tmp into FATBUF (writing back a changed one first)
readfat         PSHS    D,X,Y,U
                TST     <fatok
                BEQ     @rd
                LDU     #tmp
                LDX     #fatsec
                JSR     cmp32
                BEQ     @ok
@rd             JSR     fatflush
                CLR     <fatok
                LDX     #tmp
                LDY     #FATBUF
                JSR     sdread
                BCS     @err
                LDU     #fatsec
                LDX     #tmp
                JSR     mov32
                LDA     #1
                STA     <fatok
@ok             ANDCC   #$FE
                PULS    D,X,Y,U,PC
@err            ORCC    #1
                PULS    D,X,Y,U,PC

* write FATBUF back, to every FAT, if it was changed.  C=1 on error.
fatflush        PSHS    D,X,Y,U
                TST     fatdirty
                BEQ     @ok
                CLR     fatdirty
                LDU     #wtmp
                LDX     #fatsec
                JSR     mov32
                LDB     nfats
@l              LDX     #wtmp
                LDY     #FATBUF
                JSR     sdwrite
                BCS     @x
                PSHS    B
                LDU     #wtmp
                LDX     #fatsz
                JSR     add32
                PULS    B
                DECB
                BNE     @l
@ok             ANDCC   #$FE
@x              PULS    D,X,Y,U,PC

* lba = first sector of cluster clus
c2lba           PSHS    D,X,U
                LDD     <clus+2
                SUBD    #2
                STD     <lba+2
                LDD     <clus
                SBCB    #0
                SBCA    #0
                STD     <lba
                LDB     <spcsh
                BEQ     @a
@s              LSL     <lba+3
                ROL     <lba+2
                ROL     <lba+1
                ROL     <lba
                DECB
                BNE     @s
@a              LDU     #lba
                LDX     #datalba
                JSR     add32
                PULS    D,X,U,PC

* X = the entry, in FATBUF, of the cluster at [X].  C=1 on error.
fatptr          PSHS    D,U
                LDD     2,X             ; tmp = cluster << 1 ...
                LSLB
                ROLA
                STD     <tmp+2
                LDD     ,X
                ROLB
                ROLA
                STD     <tmp
                LDB     3,X
                PSHS    B
                LDA     <tmp+2          ; ... >> 8 = cluster >> 7, the FAT sector
                STA     <tmp+3
                LDA     <tmp+1
                STA     <tmp+2
                LDA     <tmp
                STA     <tmp+1
                CLR     <tmp
                LDU     #tmp
                LDX     #fatlba
                JSR     add32
                JSR     readfat
                PULS    B
                BCS     @x
                ANDB    #$7F
                CLRA
                LSLB
                ROLA
                LSLB
                ROLA
                LDX     #FATBUF
                LEAX    D,X
                ANDCC   #$FE
@x              PULS    D,U,PC

* clus = the next cluster of the chain.  C=1 at the end of it (or on error).
nextc           PSHS    D,X,U
                LDX     #clus
                BSR     fatptr
                BCS     @end
                LDU     #clus
                JSR     le32
                LDA     <clus
                ANDA    #$0F
                STA     <clus
                LDD     <clus
                CMPD    #$0FFF
                BNE     @lo
                LDD     <clus+2
                CMPD    #$FFF8
                BHS     @end
@lo             LDD     <clus
                BNE     @ok
                LDD     <clus+2
                CMPD    #2
                BLO     @end
@ok             ANDCC   #$FE
                PULS    D,X,U,PC
@end            ORCC    #1
                PULS    D,X,U,PC

* the FAT entry of the cluster at [X] = the value at [U]
setfat          PSHS    D,X
                BSR     fatptr
                BCS     @x
                LDA     3,U             ; little-endian, keeping the top 4 bits
                STA     ,X
                LDA     2,U
                STA     1,X
                LDA     1,U
                STA     2,X
                LDA     3,X
                ANDA    #$F0
                ORA     ,U
                STA     3,X
                LDA     #1
                STA     fatdirty
@x              PULS    D,X,PC

* [X] += 1, 32 bits
inc32           INC     3,X
                BNE     @d
                INC     2,X
                BNE     @d
                INC     1,X
                BNE     @d
                INC     ,X
@d              RTS

* is clus a data cluster (2 up to maxclus)?  C=1 if not
okclus          PSHS    D,X,U
                LDD     <clus
                BNE     @h
                LDD     <clus+2
                CMPD    #2
                BLO     @no
@h              LDU     #clus
                LDX     #maxclus
                JSR     cmp32
                BHS     @no
                ANDCC   #$FE
                PULS    D,X,U,PC
@no             ORCC    #1
                PULS    D,X,U,PC

* find a free cluster and mark it the end of a chain: -> clus.  C=1 if full
allocc          PSHS    D,X,U
                CLR     ,-S             ; looked from the start yet?
                LDU     #clus
                LDX     #fhint
                JSR     mov32
@l              BSR     okclus
                BCC     @t
                TST     ,S
                BNE     @full
                INC     ,S
                LDU     #clus
                LDX     #c_two
                JSR     mov32
@t              LDX     #clus
                JSR     fatptr
                BCS     @full
                LDD     ,X
                BNE     @n
                LDA     2,X
                BNE     @n
                LDB     3,X
                ANDB    #$0F
                BEQ     @got
@n              LDX     #clus
                BSR     inc32
                BRA     @l
@got            LDX     #clus
                LDU     #c_eoc
                JSR     setfat
                LDU     #fhint
                LDX     #clus
                JSR     mov32
                LEAS    1,S
                ANDCC   #$FE
                PULS    D,X,U,PC
@full           LEAS    1,S
                ORCC    #1
                PULS    D,X,U,PC
c_eoc           FQB     $0FFFFFFF
c_two           FQB     2
c_zero          FQB     0

* free the chain that starts at clus
freech          JSR     okclus
                BCS     @d
                LDU     #acl
                LDX     #clus
                JSR     mov32
                JSR     nextc
                PSHS    CC
                LDX     #acl
                LDU     #c_zero
                JSR     setfat
                PULS    CC
                BCC     freech
@d              RTS

* lba += B
lbaaddb         CLRA
                ADDD    <lba+2
                STD     <lba+2
                LDD     <lba
                ADCB    #0
                ADCA    #0
                STD     <lba
                RTS

* mount the card: find it, its FAT32 volume, and the root.  Prints a line.
mount           CLR     <fsok
                CLR     <secok
                CLR     <fatok
                CLR     <fopen_ok
* One try per socket is not enough for J5 on the CoCo Nano REV 6 board: that
* card sits powered, its lines floating, all the while the FPGA configures,
* and can miss the first reset.  So the sockets alternate, 1 2 1 2, each
* attempt from the top (80 clocks, then CMD0 up to eight times), as the
* CoCo 2 and CoCo 3 Nanos' sd_store does.
                CLR     <sdslot
                LDB     #4              ; attempts in all
@try            PSHS    B
                JSR     sdinit
                PULS    B               ; (leaves C alone)
                BCC     @card
                LDA     <sdslot
                EORA    #8              ; the other socket
                STA     <sdslot
                PSHS    B
                LDD     #10             ; let the bus settle
                JSR     delay
                PULS    B
                DECB
                BNE     @try
                LDX     #s_nocard
                JMP     puts
@card           LDX     #lba
                CLR     ,X
                CLR     1,X
                CLR     2,X
                CLR     3,X
                JSR     readsec
                LBCS    @bad
                LDD     SECBUF+$1FE
                CMPD    #$55AA
                LBNE    @bad
                LDD     #0
                STD     <partlba
                STD     <partlba+2
                LDA     SECBUF
                CMPA    #$EB
                BEQ     @vbr0
                CMPA    #$E9
                BNE     @mbr
@vbr0           LDD     SECBUF+11       ; a bare volume (no partition table)?
                CMPD    #$0002          ; 512 bytes/sector, little-endian
                BEQ     @vbr
@mbr            LDX     #SECBUF+$1BE    ; the first FAT32 partition
                LDB     #4
@pe             LDA     4,X
                CMPA    #$0B
                BEQ     @pf
                CMPA    #$0C
                BEQ     @pf
                LEAX    16,X
                DECB
                BNE     @pe
                LBRA    @nofat
@pf             LEAX    8,X
                LDU     #partlba
                JSR     le32
@vbr            LDU     #lba
                LDX     #partlba
                JSR     mov32
                JSR     readsec
                LBCS    @bad
                LDD     SECBUF+11
                CMPD    #$0002
                LBNE    @nofat
                LDD     SECBUF+22       ; FAT16's FAT size: zero on FAT32
                LBNE    @nofat
                LDA     SECBUF+13
                LBEQ    @nofat
                STA     <spc
                CLRB                    ; spcsh = log2(spc)
@sh             LSRA
                BCS     @shd
                INCB
                BRA     @sh
@shd            STB     <spcsh
                LDX     #SECBUF+44
                LDU     #rootclus
                JSR     le32
                CLR     <fatlba         ; fatlba = partlba + reserved
                CLR     <fatlba+1
                LDA     SECBUF+15
                STA     <fatlba+2
                LDA     SECBUF+14
                STA     <fatlba+3
                LDU     #fatlba
                LDX     #partlba
                JSR     add32
                LDX     #SECBUF+36      ; datalba = fatlba + nfats * fatsize
                LDU     #tmp
                JSR     le32
                LDU     #datalba
                LDX     #fatlba
                JSR     mov32
                LDB     SECBUF+16
                LBEQ    @nofat
                STB     <kidx
@nf             LDU     #datalba
                LDX     #tmp
                JSR     add32
                DEC     <kidx
                BNE     @nf
* for writing: the FAT size and count, the number of clusters, FSInfo
                LDU     #fatsz
                LDX     #tmp
                JSR     mov32
                LDA     SECBUF+16
                STA     nfats
                LDD     SECBUF+48
                EXG     A,B
                STD     fsinfo
                CLR     fsidone
                CLR     fatdirty
                CLR     wopen
                LDU     #fhint
                LDX     #c_two
                JSR     mov32
                LDX     #SECBUF+32      ; sectors in the volume
                LDU     #wtmp
                JSR     le32
                LDX     #partlba        ; - (datalba - partlba)
                JSR     add32
                LDD     wtmp+2
                SUBD    <datalba+2
                STD     wtmp+2
                LDD     wtmp
                SBCB    <datalba+1
                SBCA    <datalba
                STD     wtmp
                LDB     <spcsh          ; / sectors per cluster
                BEQ     @mc
@ms             LSR     wtmp
                ROR     wtmp+1
                ROR     wtmp+2
                ROR     wtmp+3
                DECB
                BNE     @ms
@mc             LDD     wtmp+2          ; + 2
                ADDD    #2
                STD     maxclus+2
                LDD     wtmp
                ADCB    #0
                ADCA    #0
                STD     maxclus
* A card shared with the CoCo 2 and CoCo 3 keeps the Tang09's files in a
* folder /TANG09: if there is one, it is the root -- "/" is TANG09, and ".."
* stops there -- and the CoCos' folders beside it are never seen.
                LDU     #volroot
                LDX     #rootclus
                JSR     mov32
                CLR     <kidx           ; 0: the card's root
                LDX     #rootclus
                JSR     diropen
@tg             JSR     dirnext
                BCS     @tgd
                LDY     #s_tang09
                LDB     #11
@tc             LDA     ,X+
                CMPA    ,Y+
                BNE     @tg
                DECB
                BNE     @tc
                LEAX    -11,X
                JSR     entinfo
                LDA     <rattr          ; a folder, not a file of that name
                BITA    #$10
                BEQ     @tg
                LDU     #rootclus
                LDX     #rclus
                JSR     mov32
                INC     <kidx
@tgd            LDU     #cwdclus
                LDX     #rootclus
                JSR     mov32
                LDD     #$2F00          ; "/"
                STD     CWDPATH
                LDA     #1
                STA     <fsok
                LDX     #s_card
                JSR     puts
                LDA     <sdslot
                BEQ     @s1
                LDA     #'2'
                BRA     @s2
@s1             LDA     #'1'
@s2             JSR     putc
                LDX     #s_sdhc
                LDA     <sdtype
                CMPA    #2
                BEQ     @t
                LDX     #s_sdsc
@t              JSR     puts
                LDB     <spc
                CLRA
                JSR     prdec
                LDX     #s_clus
                JSR     puts
                TST     <kidx
                BEQ     @tr
                LDX     #s_tgroot
                JMP     puts
@tr             RTS
@nofat          LDX     #s_nofat
                JMP     puts
@bad            LDX     #s_cardbad
                JMP     puts

s_nocard        FCN     "No SD card -- put one in and type MOUNT\r"
s_card          FCN     "SD card in slot "
s_sdhc          FCN     ": SDHC, FAT32, clusters of "
s_sdsc          FCN     ": SD, FAT32, clusters of "
s_clus          FCN     " sectors\r"
s_tgroot        FCN     "Root is the card's /TANG09\r"
s_tang09        FCC     "TANG09     "
s_nofat         FCN     "SD card: no FAT32 volume on it\r"
s_cardbad       FCN     "SD card: cannot read it\r"

* --- directories -------------------------------------------------------------
* start reading the folder whose first cluster is in X (4 bytes)
diropen         LDU     #dclus
                JSR     mov32
                CLR     <dsec
                CLR     <didx
                RTS

* X = the next slot of the folder (in SECBUF), C=0; C=1 past its last cluster
dirraw          PSHS    D,U
                LDA     <didx
                CMPA    #16
                BLO     @rd
                CLR     <didx
                INC     <dsec
                LDA     <dsec
                CMPA    <spc
                BLO     @rd
                CLR     <dsec
                LDU     #clus
                LDX     #dclus
                JSR     mov32
                JSR     nextc
                BCS     @end
                LDU     #dclus
                LDX     #clus
                JSR     mov32
@rd             LDU     #clus
                LDX     #dclus
                JSR     mov32
                JSR     c2lba
                LDB     <dsec
                JSR     lbaaddb
                JSR     readsec
                BCS     @end
                LDB     <didx
                INC     <didx
                LDA     #32
                MUL
                LDX     #SECBUF
                LEAX    D,X
                ANDCC   #$FE
                PULS    D,U,PC
@end            ORCC    #1
                PULS    D,U,PC

* X = the next entry (in SECBUF), C=0; C=1 at the end of the folder.
* Skips deleted entries, long-name pieces and the volume label.
dirnext         BSR     dirraw
                BCS     @x
                LDA     ,X
                BEQ     @end
                CMPA    #$E5
                BEQ     dirnext
                LDA     11,X
                CMPA    #$0F
                BEQ     dirnext
                BITA    #$08
                BNE     dirnext
                ANDCC   #$FE
@x              RTS
@end            ORCC    #1
                RTS

* the entry at X -> nbuf as "NAME.EXT"
fmtname         PSHS    D,X,Y
                LDY     #nbuf
                LDB     #8
@n              LDA     ,X+
                CMPA    #' '
                BEQ     @ns
                STA     ,Y+
@ns             DECB
                BNE     @n
                LDX     2,S
                LDA     8,X
                CMPA    #' '
                BEQ     @d
                LDA     #'.'
                STA     ,Y+
                LEAX    8,X
                LDB     #3
@e              LDA     ,X+
                CMPA    #' '
                BEQ     @es
                STA     ,Y+
@es             DECB
                BNE     @e
@d              CLR     ,Y
                PULS    D,X,Y,PC

* the entry at X: rclus, rattr, rsize
entinfo         PSHS    D,X,U
                LDA     11,X
                STA     <rattr
                LDD     20,X            ; cluster high word, little-endian
                STB     <rclus
                STA     <rclus+1
                LDD     26,X
                STB     <rclus+2
                STA     <rclus+3
                LEAX    28,X
                LDU     #rsize
                JSR     le32
                LDA     <rattr          ; a folder's cluster 0 is the root (in "..")
                BITA    #$10
                BEQ     @d
                LDD     <rclus
                BNE     @d
                LDD     <rclus+2
                BNE     @d
                LDU     #rclus
                LDX     #rootclus
                JSR     mov32
@d              PULS    D,X,U,PC

* is A a path separator or the end of a word?
isend           CMPA    #0
                BEQ     @y
                CMPA    #' '
                BEQ     @y
                CMPA    #'/'
@y              RTS

toupper         CMPA    #'a'
                BLO     @d
                CMPA    #'z'
                BHI     @d
                SUBA    #$20
@d              RTS

* one path component at X -> name83 (X moves past it)
comp83          PSHS    D,Y
                LDY     #name83
                LDB     #11
                LDA     #' '
@f              STA     ,Y+
                DECB
                BNE     @f
                LDY     #name83
                LDA     ,X              ; "." and ".."
                CMPA    #'.'
                BNE     @n
                STA     ,Y
                LDA     1,X
                CMPA    #'.'
                BNE     @one
                STA     1,Y
                LEAX    2,X
                BRA     @skip
@one            LEAX    1,X
                BRA     @skip
@n              LDB     #8
@b              LDA     ,X
                JSR     isend
                BEQ     @dn
                CMPA    #'.'
                BEQ     @ext
                LEAX    1,X
                TSTB
                BEQ     @b
                JSR     toupper
                STA     ,Y+
                DECB
                BRA     @b
@ext            LEAX    1,X
                LDY     #name83+8
                LDB     #3
@e              LDA     ,X
                JSR     isend
                BEQ     @dn
                LEAX    1,X
                TSTB
                BEQ     @e
                JSR     toupper
                STA     ,Y+
                DECB
                BRA     @e
@skip           LDA     ,X              ; anything else up to the separator
                JSR     isend
                BEQ     @dn
                LEAX    1,X
                BRA     @skip
@dn             PULS    D,Y,PC

* find a path: X = path (ends at 0 or a space).
* -> rclus/rattr/rsize of what it names; C=1 if not found.  X moves past it.
resolve         PSHS    D,Y,U
                TST     <fsok
                LBEQ    @nf
                LDA     #$10
                STA     <rattr
                CLR     <rsize
                CLR     <rsize+1
                CLR     <rsize+2
                CLR     <rsize+3
                LDA     ,X
                CMPA    #'/'
                BNE     @rel
                PSHS    X
                LDU     #rclus
                LDX     #rootclus
                JSR     mov32
                PULS    X
                BRA     @comp
@rel            PSHS    X
                LDU     #rclus
                LDX     #cwdclus
                JSR     mov32
                PULS    X
@comp           LDA     ,X              ; skip separators
                CMPA    #'/'
                BNE     @c2
                LEAX    1,X
                BRA     @comp
@c2             TSTA
                LBEQ    @found
                CMPA    #' '
                LBEQ    @found
                LDA     <rattr          ; only a folder can be looked into
                BITA    #$10
                LBEQ    @nf
                JSR     comp83
                STX     <frun           ; (frun is free here) where we are
                LDD     name83          ; "." : stay
                CMPD    #$2E20
                BEQ     @dot
                LDX     #rclus
                JSR     diropen
@srch           JSR     dirnext
                BCS     @notin
                LDY     #name83
                LDB     #11
@cmp            LDA     ,X+
                CMPA    ,Y+
                BNE     @next
                DECB
                BNE     @cmp
                LEAX    -11,X
                JSR     entinfo
                LDX     <frun
                BRA     @comp
@next           BRA     @srch
@notin          LDD     name83          ; ".." in the root is the root
                CMPD    #$2E2E
                BNE     @nf
                LDU     #rclus
                LDX     #rootclus
                JSR     cmp32
                BNE     @nf
@dot            LDX     <frun
                BRA     @comp
@found          ANDCC   #$FE
                PULS    D,Y,U,PC
@nf             ORCC    #1
                PULS    D,Y,U,PC

* --- files -------------------------------------------------------------------
* open the file named at X.  C=1 if there is no such file.  D = size (low 16)
fopen           CLR     <fopen_ok
                JSR     resolve
                BCS     @no
                LDA     <rattr
                BITA    #$10
                BNE     @no
                LDU     #fclus0
                LDX     #rclus
                JSR     mov32
                LDU     #fsize
                LDX     #rsize
                JSR     mov32
                BSR     frewind
                LDA     #1
                STA     <fopen_ok
                LDD     <fsize+2
                ANDCC   #$FE
                RTS
@no             ORCC    #1
                RTS

frewind         LDU     #fclus
                LDX     #fclus0
                JSR     mov32
                CLR     <fpos
                CLR     <fpos+1
                CLR     <fpos+2
                CLR     <fpos+3
                CLR     <fsecin
                RTS

* read up to Y bytes of the open file to X.  -> Y = bytes read, C=1 on error
fread           PSHS    D,X,U
                CLR     <fdone
                CLR     <fdone+1
                STX     <fdest
                STY     <fcount
                TST     <fopen_ok
                LBEQ    @err
@loop           LDD     <fcount
                LBEQ    @ok
                LDU     #fpos           ; at the end?
                LDX     #fsize
                JSR     cmp32
                LBHS    @ok
                LDD     <fpos+2         ; starting a new sector?
                ANDA    #$01
                BNE     @in
                TSTB
                BNE     @in
                LDD     <fpos           ; (not the first one)
                BNE     @adv
                LDD     <fpos+2
                BEQ     @in
@adv            INC     <fsecin
                LDA     <fsecin
                CMPA    <spc
                BLO     @in
                CLR     <fsecin
                LDU     #clus
                LDX     #fclus
                JSR     mov32
                JSR     nextc
                LBCS    @err
                LDU     #fclus
                LDX     #clus
                JSR     mov32
@in             LDU     #clus           ; this sector into SECBUF
                LDX     #fclus
                JSR     mov32
                JSR     c2lba
                LDB     <fsecin
                JSR     lbaaddb
                JSR     readsec
                LBCS    @err
* run = min(512 - fpos%512, fsize - fpos, count)
                LDD     <fpos+2
                ANDA    #$01
                STD     <tmp            ; offset in the sector
                LDD     #512
                SUBD    <tmp
                STD     <frun
                LDD     <fsize+2        ; tmp2 = fsize - fpos
                SUBD    <fpos+2
                STD     <tmp2+2
                LDD     <fsize
                SBCB    <fpos+1
                SBCA    <fpos
                STD     <tmp2
                BNE     @r1             ; 64K or more left: no limit from it
                LDD     <tmp2+2
                CMPD    <frun
                BHS     @r1
                STD     <frun
@r1             LDD     <fcount
                CMPD    <frun
                BHS     @r2
                STD     <frun
@r2             LDX     #SECBUF
                LDD     <tmp
                LEAX    D,X
                LDU     <fdest
                LDY     <frun
@cp             LDA     ,X+
                STA     ,U+
                LEAY    -1,Y
                BNE     @cp
                STU     <fdest
                LDD     <fcount
                SUBD    <frun
                STD     <fcount
                LDD     <fdone
                ADDD    <frun
                STD     <fdone
                LDD     <fpos+2
                ADDD    <frun
                STD     <fpos+2
                LDD     <fpos
                ADCB    #0
                ADCA    #0
                STD     <fpos
                LBRA    @loop
@ok             LDY     <fdone
                ANDCC   #$FE
                PULS    D,X,U,PC
@err            LDY     <fdone
                ORCC    #1
                PULS    D,X,U,PC

* --- programs ----------------------------------------------------------------
* load the .BIN named at X.  -> X = exec address, C=1 on error (message shown)
*   DECB: blocks of  $00 len.hi len.lo addr.hi addr.lo data...
*         ending     $FF $00 $00 exec.hi exec.lo
*   anything else: a raw image, loaded at LOADADDR and run from there
loadbin         JSR     fopen
                BCC     @op
                LDX     #s_nofile
                JSR     puts
                ORCC    #1
                RTS
@op             LDD     #$FFFF
                STD     <llo
                CLR     <lhi
                CLR     <lhi+1
                LDX     #lseg
                LDY     #1
                JSR     fread
                CMPY    #1
                LBNE    @rderr
                LDA     <lseg
                LBNE    @raw
                JSR     frewind
@seg            LDX     #lseg
                LDY     #5
                JSR     fread
                CMPY    #5
                LBNE    @fmt
                LDA     <lseg
                CMPA    #$FF
                BEQ     @end
                TSTA
                LBNE    @fmt
                LDD     <lseg+3         ; the block must fit in user RAM
                ADDD    <lseg+1
                LBCS    @big
                CMPD    #RAMTOP
                LBHI    @big
                SUBD    #1
                CMPD    <lhi
                BLS     @h
                STD     <lhi
@h              LDD     <lseg+3
                CMPD    <llo
                BHS     @l
                STD     <llo
@l              LDX     <lseg+3
                LDY     <lseg+1
                BEQ     @seg
                PSHS    Y
                JSR     fread
                CMPY    ,S++
                LBNE    @fmt
                BRA     @seg
@end            LDX     <lseg+3
                STX     <lexec
                CLR     <fopen_ok
                ANDCC   #$FE
                RTS
@raw            LDD     <fsize
                LBNE    @big
                LDD     <fsize+2
                CMPD    #RAMTOP-LOADADDR
                LBHI    @big
                JSR     frewind
                LDX     #LOADADDR
                STX     <llo
                LDY     <fsize+2
                JSR     fread
                LBCS    @rderr
                TFR     Y,D
                ADDD    #LOADADDR-1
                STD     <lhi
                LDX     #LOADADDR
                STX     <lexec
                CLR     <fopen_ok
                ANDCC   #$FE
                RTS
@big            LDX     #s_big
                BRA     @e
@fmt            LDX     #s_fmt
                BRA     @e
@rderr          LDX     #s_rderr
@e              JSR     puts
                CLR     <fopen_ok
                ORCC    #1
                RTS
s_nofile        FCN     "File not found\r"
s_big           FCN     "Too big: programs load into $0000-$BFFF\r"
s_fmt           FCN     "Not a program (bad .BIN format)\r"
s_rderr         FCN     "Read error\r"

* ===========================================================================
* FAT32 writing: making, writing and deleting files and folders
* ===========================================================================
* Errors come back as C=1 with X = a message.

* Before the first change after MOUNT: FSInfo's free-cluster count becomes
* "unknown" (so nothing trusts a stale one), and its next-free hint is read.
fsinval         TST     fsidone
                BNE     @r
                INC     fsidone
                PSHS    D,X,Y,U
                LDD     fsinfo
                BEQ     @d
                CLR     <lba
                CLR     <lba+1
                STD     <lba+2
                LDU     #lba
                LDX     #partlba
                JSR     add32
                JSR     readsec
                BCS     @d
                LDD     SECBUF
                CMPD    #$5252          ; "RRaA"
                BNE     @d
                LDX     #SECBUF+492
                LDU     #fhint
                JSR     le32
                LDD     #$FFFF
                STD     SECBUF+488
                STD     SECBUF+490
                LDX     #seclba
                LDY     #SECBUF
                JSR     sdwrite
@d              PULS    D,X,Y,U
@r              RTS

* find what a path names, for changing it.  X = the path.
*   -> pclus = the folder it is (or would be) in, name83 = its name
*   C=0: found.  entlba/entoff = its entry; rclus/rattr/rsize
*   C=1: X = s_nofile if it is simply not there, or another message
findent         JSR     fsinval
                PSHS    X
                LDY     #0              ; Y = the last '/'
@s              LDA     ,X
                BEQ     @e
                CMPA    #' '
                BEQ     @e
                CMPA    #'/'
                BNE     @n
                TFR     X,Y
@n              LEAX    1,X
                BRA     @s
@e              CMPY    #0
                BNE     @sl
                LDU     #pclus          ; no folder given: the current one
                LDX     #cwdclus
                JSR     mov32
                PULS    X
                BRA     @nm
@sl             LDA     1,Y             ; resolve the part up to the '/'
                PSHS    A
                CLR     1,Y
                LDX     1,S
                JSR     resolve
                PULS    A
                STA     1,Y
                LEAS    2,S
                BCS     @nod
                LDA     <rattr
                BITA    #$10
                BEQ     @nod
                LDU     #pclus
                LDX     #rclus
                JSR     mov32
                LEAX    1,Y
@nm             JSR     comp83
                LDA     name83
                CMPA    #' '
                BEQ     @bad
                CMPA    #'.'
                BEQ     @bad
                LDX     #pclus
                JSR     diropen
@f              JSR     dirnext
                BCS     @nf
                LDY     #name83
                LDB     #10
@c              LDA     B,X
                CMPA    B,Y
                BNE     @f
                DECB
                BPL     @c
                JSR     entinfo
                BSR     entmark
                ANDCC   #$FE
                RTS
@nf             LDX     #s_nofile
                BRA     @er
@nod            LDX     #s_nodir
                BRA     @er
@bad            LDX     #s_badname
@er             ORCC    #1
                RTS

* entlba/entoff = the slot at X in SECBUF
entmark         PSHS    D,X,U
                LDU     #entlba
                LDX     #seclba
                JSR     mov32
                LDD     2,S
                SUBD    #SECBUF
                STD     entoff
                PULS    D,X,U,PC

* a free slot in folder pclus (adding a cluster to it if it is full)
*   -> entlba/entoff.  C=1, X = message if the card is full
newslot         LDX     #pclus
                JSR     diropen
@l              JSR     dirraw
                BCS     @grow
                LDA     ,X
                BEQ     @got
                CMPA    #$E5
                BNE     @l
@got            BSR     entmark
                ANDCC   #$FE
                RTS
@grow           JSR     allocc
                BCS     @full
                LDX     #dclus          ; link it on after the last one
                LDU     #clus
                JSR     setfat
                BSR     zclus
                BCS     @full
                LDU     #entlba
                LDX     #lba
                JSR     mov32
                CLR     entoff
                CLR     entoff+1
                RTS
@full           LDX     #s_full
                ORCC    #1
                RTS

* fill cluster clus with zeros.  -> lba = its first sector, SECBUF all 0
zclus           CLR     <secok
                LDX     #SECBUF
                LDD     #0
@z              STD     ,X++
                CMPX    #SECBUF+512
                BLO     @z
                JSR     c2lba
                LDU     #wtmp
                LDX     #lba
                JSR     mov32
                LDB     <spc
@w              LDX     #wtmp
                LDY     #SECBUF
                JSR     sdwrite
                BCS     @x
                JSR     inc32
                DECB
                BNE     @w
@x              RTS

* a directory entry at X: name [U], attribute A, cluster [Y], size wsize
fillent         PSHS    D,X,Y
                LDB     #11
@n              LDA     ,U+
                STA     ,X+
                DECB
                BNE     @n
                LDA     ,S
                STA     ,X+
                LDB     #20
@z              CLR     ,X+
                DECB
                BNE     @z
                LDX     2,S
                LDD     #$215C          ; 2026-01-01
                STD     16,X
                STD     18,X
                STD     24,X
                LDD     ,Y
                STB     20,X
                STA     21,X
                LDD     2,Y
                STB     26,X
                STA     27,X
                LDD     wsize+2
                STB     28,X
                STA     29,X
                LDD     wsize
                STB     30,X
                STA     31,X
                PULS    D,X,Y,PC

* write the entry at entlba/entoff: wname, wattr, wclus0, wsize
putent          LDU     #lba
                LDX     #entlba
                JSR     mov32
                JSR     readsec
                BCS     @x
                LDX     #SECBUF
                LDD     entoff
                LEAX    D,X
                LDU     #wname
                LDY     #wclus0
                LDA     wattr
                BSR     fillent
                LDX     #seclba
                LDY     #SECBUF
                JSR     sdwrite
@x              RTS

* name83 -> wname
setwname        LDX     #name83
                LDU     #wname
                LDB     #11
@c              LDA     ,X+
                STA     ,U+
                DECB
                BNE     @c
                RTS

* make (or empty) the file at X and open it for writing.  C=1, X = message
fcreate         JSR     fclosew
                JSR     findent
                BCC     @old
                CMPX    #s_nofile
                BNE     @err
                JSR     newslot
                BCS     @err
                BRA     @new
@old            LDX     #s_isdir
                LDA     <rattr
                BITA    #$10
                BNE     @err
                LDU     #clus           ; it was there: its old clusters go
                LDX     #rclus
                JSR     mov32
                JSR     freech
@new            BSR     setwname
                LDA     #$20
                STA     wattr
                LDX     #c_zero
                LDU     #wclus0
                JSR     mov32
                LDU     #wclus
                JSR     mov32
                LDU     #wsize
                JSR     mov32
                CLR     wsecin
                CLR     wfill
                CLR     wfill+1
                JSR     putent
                BCS     @wr
                JSR     fatflush
                BCS     @wr
                LDA     #1
                STA     wopen
                ANDCC   #$FE
                RTS
@wr             LDX     #s_wrerr
@err            ORCC    #1
                RTS

* write Y bytes from X to the file open for writing.  C=1 on error
fwrite          PSHS    D,X,Y,U
                TST     wopen
                BEQ     @err
@l              CMPY    #0
                BEQ     @ok
                LDD     wfill
                CMPD    #512
                BLO     @p
                BSR     wflush
                BCS     @err
                LDD     #0
@p              LDU     #WBUF
                LEAU    D,U
                ADDD    #1
                STD     wfill
                LDA     ,X+
                STA     ,U
                PSHS    X
                LDX     #wsize
                JSR     inc32
                PULS    X
                LEAY    -1,Y
                BRA     @l
@ok             ANDCC   #$FE
                PULS    D,X,Y,U,PC
@err            ORCC    #1
                PULS    D,X,Y,U,PC

* WBUF to the file's next sector (a new cluster when it needs one)
wflush          PSHS    X,Y,U
                LDD     wclus
                BNE     @c
                LDD     wclus+2
                BEQ     @new
@c              LDA     wsecin
                CMPA    <spc
                BLO     @have
@new            JSR     allocc
                BCS     @x
                LDD     wclus
                BNE     @lk
                LDD     wclus+2
                BNE     @lk
                LDU     #wclus0         ; the first one
                LDX     #clus
                JSR     mov32
                BRA     @st
@lk             LDX     #wclus          ; chained on from the last
                LDU     #clus
                JSR     setfat
@st             LDU     #wclus
                LDX     #clus
                JSR     mov32
                CLR     wsecin
@have           LDU     #clus
                LDX     #wclus
                JSR     mov32
                JSR     c2lba
                LDB     wsecin
                JSR     lbaaddb
                LDX     #lba
                LDY     #WBUF
                LDU     #seclba         ; the cached sector, if it is this one,
                JSR     cmp32           ; is stale now
                BNE     @w
                CLR     <secok
@w              JSR     sdwrite
                BCS     @x
                INC     wsecin
                CLR     wfill
                CLR     wfill+1
@x              PULS    X,Y,U,PC

* finish the file open for writing (if there is one).  C=1 on error
fclosew         TST     wopen
                BEQ     @ok
                CLR     wopen
                LDD     wfill
                BEQ     @e
                LDX     #WBUF           ; the last sector, padded with zeros
                LEAX    D,X
@z              CMPX    #WBUF+512
                BHS     @f
                CLR     ,X+
                BRA     @z
@f              JSR     wflush
                BCS     @err
@e              JSR     putent
                BCS     @err
                JMP     fatflush
@ok             ANDCC   #$FE
                RTS
@err            JSR     fatflush
                ORCC    #1
                RTS

* make the folder named at X.  C=1, X = message
mkdir           BSR     fclosew
                JSR     findent
                BCS     @nf
                LDX     #s_exists
                BRA     @err
@nf             CMPX    #s_nofile
                BNE     @err
                JSR     newslot
                BCS     @err
                JSR     allocc
                BCS     @full
                LDU     #wclus0
                LDX     #clus
                JSR     mov32
                LDU     #wsize
                LDX     #c_zero
                JSR     mov32
                JSR     zclus           ; SECBUF = 0s, lba = its first sector
                BCS     @wr
                LDX     #SECBUF         ; "." and ".."
                LDU     #s_dot
                LDY     #wclus0
                LDA     #$10
                JSR     fillent
                LEAX    32,X
                LDU     #s_dot2
                LDY     #pclus
                PSHS    X,U
                LDU     #pclus          ; ".." of a folder in the volume's root is 0
                LDX     #volroot
                JSR     cmp32
                PULS    X,U
                BNE     @p
                LDY     #c_zero
@p              LDA     #$10
                JSR     fillent
                LDX     #lba
                LDY     #SECBUF
                JSR     sdwrite
                BCS     @wr
                JSR     setwname
                LDA     #$10
                STA     wattr
                JSR     putent
                BCS     @wr
                JMP     fatflush
@full           LDX     #s_full
                BRA     @err
@wr             JSR     fatflush
                LDX     #s_wrerr
@err            ORCC    #1
                RTS
s_dot           FCC     ".          "
s_dot2          FCC     "..         "

* delete the file, or the empty folder, named at X.  C=1, X = message
delete          JSR     fclosew
                JSR     findent
                BCS     @err
                LDA     <rattr
                BITA    #$10
                BEQ     @f
                LDX     #s_inuse        ; not the current folder
                LDU     #rclus
                PSHS    X
                LDX     #cwdclus
                JSR     cmp32
                PULS    X
                BEQ     @err
                LDX     #rclus          ; and only an empty one
                JSR     diropen
@e              JSR     dirnext
                BCS     @f
                LDA     ,X
                CMPA    #'.'
                BEQ     @e
                LDX     #s_notempty
                BRA     @err
@f              LDU     #clus
                LDX     #rclus
                JSR     mov32
                JSR     freech
                LDU     #lba            ; the entry, and its long-name pieces
                LDX     #entlba
                JSR     mov32
                JSR     readsec
                BCS     @wr
                LDX     #SECBUF
                LDD     entoff
                LEAX    D,X
                LDA     #$E5
                STA     ,X
                BSR     killlfn
                LDX     #seclba
                LDY     #SECBUF
                JSR     sdwrite
                BCS     @wr
                JMP     fatflush
@wr             JSR     fatflush
                LDX     #s_wrerr
@err            ORCC    #1
                RTS

* the long-name pieces just before the entry at X (in SECBUF) are deleted
killlfn         CMPX    #SECBUF
                BLS     @d
                LEAX    -32,X
                LDA     11,X
                CMPA    #$0F
                BNE     @d
                LDA     #$E5
                STA     ,X
                BRA     killlfn
@d              RTS

s_badname       FCN     "Bad name\r"
s_full          FCN     "Card full\r"
s_wrerr         FCN     "Write error\r"
s_isdir         FCN     "That is a folder\r"
s_exists        FCN     "Already exists\r"
s_inuse         FCN     "That is the current folder\r"
s_notempty      FCN     "Folder not empty\r"

* run the program loaded at lexec, with X = its arguments
runprog         LDX     <lexec
                STX     <lastexec
                STS     <savesp
                LDX     <argp
                LDY     <lexec
                CLRA                    ; programs start with DP = 0
                TFR     A,DP
                ANDCC   #$AF            ; and interrupts unmasked (none enabled)
                JSR     ,Y
* back from the program
progret         ORCC    #$50
                LDA     #$FF
                TFR     A,DP
                LDS     <savesp
* put the machine back the way the shell wants it
progclean       JSR     fclosew         ; a file the program left open
                CLR     SYS_IRQEN
                CLR     SYS_FIRQEN
                LDA     #$FF
                STA     SYS_IRQSTAT
                LDA     SYS_CTRL        ; the OS ROM stays mapped
                ORA     #SYS_ROMEN
                ANDA    #$F7
                STA     SYS_CTRL
                JSR     setvecs
                JSR     resetvid
                LDA     <ccol
                BEQ     @d
                JSR     crlf
@d              RTS

* ===========================================================================
* the line editor
* ===========================================================================
* X = buffer, B = its size.  -> B = length (text is 0-terminated)
* With lhist set (the shell): Up/Down history and Tab completion.
readline        PSHS    A,X,Y,U
                STX     <lbp
                DECB
                STB     <lmax
                LDA     <cols           ; it must fit on the line
                SUBA    <ccol
                DECA
                CMPA    <lmax
                BHS     @m
                STA     <lmax
@m              CLR     <llen
                CLR     <lpos
                CLR     <hsel
                CLR     [lbp]
                LDA     <crow
                STA     <lrow
                LDA     <ccol
                STA     <lcol
                JSR     setcur
@key            JSR     getc
                CMPA    #$0D
                LBEQ    @enter
                CMPA    #K_BS
                LBEQ    @bs
                CMPA    #K_DEL
                LBEQ    @del
                CMPA    #K_LEFT
                LBEQ    @left
                CMPA    #K_RIGHT
                LBEQ    @right
                CMPA    #K_HOME
                LBEQ    @home
                CMPA    #K_END
                LBEQ    @end
                CMPA    #K_ESC
                LBEQ    @esc
                CMPA    #3              ; Ctrl-C
                LBEQ    @esc
                TST     <lhist
                BEQ     @ch
                CMPA    #K_UP
                LBEQ    @up
                CMPA    #K_DOWN
                LBEQ    @down
                CMPA    #K_TAB
                LBEQ    @tab
@ch             CMPA    #$20
                BLO     @key
                CMPA    #$7E
                BHI     @key
                BSR     @ins
                BRA     @key

* insert A at lpos (if there is room)
@ins            LDB     <llen
                CMPB    <lmax
                BHS     @insd
                LDX     <lbp
                LDB     <llen           ; move the tail right
@mv             CMPB    <lpos
                BLS     @put
                PSHS    A
                LDA     B,X
                DECB
                LDA     B,X
                INCB
                STA     B,X
                PULS    A
                DECB
                BRA     @mv
@put            LDB     <lpos
                STA     B,X
                INC     <llen
                INC     <lpos
                LDB     <llen
                CLR     B,X
                JSR     @draw
@insd           RTS

@bs             LDA     <lpos
                LBEQ    @key
                DEC     <lpos
                BSR     @rm
                LBRA    @key
@del            LDA     <lpos
                CMPA    <llen
                LBHS    @key
                BSR     @rm
                LBRA    @key
* remove the character at lpos
@rm             LDX     <lbp
                LDB     <lpos
@r1             INCB
                LDA     B,X
                DECB
                STA     B,X
                INCB
                CMPB    <llen
                BLO     @r1
                DEC     <llen
                LBRA    @draw

@left           LDA     <lpos
                LBEQ    @key
                DEC     <lpos
                JSR     @cur
                LBRA    @key
@right          LDA     <lpos
                CMPA    <llen
                LBHS    @key
                INC     <lpos
                JSR     @cur
                LBRA    @key
@home           CLR     <lpos
                JSR     @cur
                LBRA    @key
@end            LDA     <llen
                STA     <lpos
                JSR     @cur
                LBRA    @key
@esc            CLR     <llen
                CLR     <lpos
                CLR     [lbp]
                JSR     @draw
                LBRA    @key

@up             LDA     <hsel
                CMPA    <hcount
                LBHS    @key
                INC     <hsel
                JSR     @hload
                LBRA    @key
@down           LDA     <hsel
                LBEQ    @key
                DEC     <hsel
                LBEQ    @esc
                JSR     @hload
                LBRA    @key
* history entry hsel back (1 = the last one) into the buffer
@hload          LDA     <hhead
                SUBA    <hsel
                ANDA    #HISTN-1
                LDB     #128
                MUL
                ADDD    #HIST
                TFR     D,X
                LDY     <lbp
                CLRB
@hl             LDA     ,X+
                STA     ,Y+
                BEQ     @hd
                INCB
                CMPB    <lmax
                BLO     @hl
                CLR     ,Y
@hd             STB     <llen
                STB     <lpos
                LBRA    @draw

@tab            JSR     complete
                LBRA    @key

@enter          LDA     <llen
                STA     <lpos
                JSR     @cur
                JSR     crlf
                TST     <lhist          ; keep it in the history
                BEQ     @ret
                LDA     <llen
                BEQ     @ret
                LDA     <hhead
                LDB     #128
                MUL
                ADDD    #HIST
                TFR     D,Y
                LDX     <lbp
@hs             LDA     ,X+
                STA     ,Y+
                BNE     @hs
                LDA     <hhead
                INCA
                ANDA    #HISTN-1
                STA     <hhead
                LDA     <hcount
                CMPA    #HISTN
                BHS     @ret
                INC     <hcount
@ret            LDB     <llen
                PULS    A,X,Y,U,PC

* redraw the whole line, then put the cursor at lpos
@draw           LDA     <lrow
                STA     <crow
                LDA     <lcol
                STA     <ccol
                LDX     <lbp
@dl             LDA     ,X+
                BEQ     @de
                JSR     vput
                BRA     @dl
@de             JSR     clreol
@cur            LDA     <lrow
                STA     <crow
                LDA     <lcol
                ADDA    <lpos
                STA     <ccol
                JMP     setcur

* Tab: finish the file name being typed, from the current folder
complete        LDX     <lbp            ; the word ends at the cursor
                LDB     <lpos
                BEQ     @no
                CMPB    <llen           ; (which must be the end of the line)
                BNE     @no
                STB     <kidx
@ws             DECB
                LDA     B,X
                CMPA    #' '
                BEQ     @w1
                CMPA    #'/'
                BEQ     @no             ; only within this folder
                TSTB
                BNE     @ws
                DECB
@w1             INCB                    ; B = word start
                STB     <wcol
                LDA     <kidx
                SUBA    <wcol
                STA     <nlines         ; prefix length
                BEQ     @no
                LDX     #cwdclus
                JSR     diropen
@nx             JSR     dirnext
                BCS     @no
                JSR     fmtname
                PSHS    X
                LDX     <lbp
                LDB     <wcol
                ABX
                LDU     #nbuf
                LDB     <nlines
@pc             LDA     ,X+
                JSR     toupper
                CMPA    ,U+
                BNE     @nm
                DECB
                BNE     @pc
                PULS    X               ; a match: type the rest
                LDA     11,X
                STA     <rattr
                LDU     #nbuf
                LDB     <nlines
                LEAU    B,U
@ty             LDA     ,U+
                BEQ     @tyd
                PSHS    U
                JSR     readline_ins
                PULS    U
                BRA     @ty
@tyd            LDA     <rattr
                BITA    #$10
                BEQ     @no
                LDA     #'/'
                JSR     readline_ins
                BRA     @no
@nm             PULS    X
                BRA     @nx
@no             RTS

* the line editor's insert, for complete
readline_ins    PSHS    D,X,Y,U
                JSR     @insr
                PULS    D,X,Y,U,PC
@insr           LDB     <llen
                CMPB    <lmax
                BHS     @d
                LDX     <lbp
                LDB     <lpos
                STA     B,X             ; completion only happens at the end
                INC     <llen
                INC     <lpos
                LDB     <llen
                CLR     B,X
                LDB     <lpos           ; draw the character
                DECB
                LDA     <lrow
                STA     <crow
                LDA     <lcol
                PSHS    B
                ADDA    ,S+
                STA     <ccol
                LDX     <lbp
                LDA     B,X
                JSR     vput
                JMP     setcur
@d              RTS

* ===========================================================================
* the shell
* ===========================================================================
shell           LDS     #STACKTOP
                LDA     #$FF
                TFR     A,DP
@prompt         LDA     <ccol
                BEQ     @p
                JSR     crlf
@p              LDA     #$0B            ; prompt in cyan
                JSR     setattr
                LDX     #CWDPATH
                TST     <fsok
                BNE     @pp
                LDX     #s_nofs
@pp             JSR     puts
                LDA     #'>'
                JSR     putc
                LDA     #$07
                JSR     setattr
                JSR     putsp
                LDA     #1
                STA     <lhist
                LDX     #LINEBUF
                LDB     #LINEMAX+1
                JSR     readline
                CLR     <lhist
                JSR     docmd
                BRA     @prompt
s_nofs          FCN     "?:"

* parse and do the command in LINEBUF
docmd           LDX     #LINEBUF
                JSR     skipsp
                LDA     ,X
                BEQ     @d
                LDY     #cmdw           ; the first word, upper case
                LDB     #15
@w              LDA     ,X
                BEQ     @we
                CMPA    #' '
                BEQ     @we
                JSR     toupper
                STA     ,Y+
                LEAX    1,X
                DECB
                BNE     @w
@we             CLR     ,Y
                JSR     skipsp
                STX     <argp
                LDU     #cmdtab
@c              LDA     ,U
                BEQ     @prog
                LDY     #cmdw
@cc             LDA     ,U+
                BEQ     @end
                CMPA    ,Y+
                BEQ     @cc
@sk             LDA     ,U+             ; skip to the next entry
                BNE     @sk
                LEAU    2,U
                BRA     @c
@end            TST     ,Y
                BNE     @sk2
                LDX     <argp
                JMP     [,U]
@sk2            LEAU    2,U
                BRA     @c
@prog           JMP     c_prog
@d              RTS

skipsp          LDA     ,X
                CMPA    #' '
                BNE     @d
                LEAX    1,X
                BRA     skipsp
@d              RTS

cmdtab          FCN     "HELP"
                FDB     c_help
                FCN     "?"
                FDB     c_help
                FCN     "DIR"
                FDB     c_dir
                FCN     "LS"
                FDB     c_ls
                FCN     "CD"
                FDB     c_cd
                FCN     "PWD"
                FDB     c_pwd
                FCN     "TYPE"
                FDB     c_type
                FCN     "SAVE"
                FDB     c_save
                FCN     "COPY"
                FDB     c_copy
                FCN     "CP"
                FDB     c_copy
                FCN     "DEL"
                FDB     c_del
                FCN     "RM"
                FDB     c_del
                FCN     "MKDIR"
                FDB     c_mkdir
                FCN     "MD"
                FDB     c_mkdir
                FCN     "REN"
                FDB     c_ren
                FCN     "CAT"
                FDB     c_type
                FCN     "RUN"
                FDB     c_run
                FCN     "LOAD"
                FDB     c_load
                FCN     "GO"
                FDB     c_go
                FCN     "MEM"
                FDB     c_mem
                FCN     "POKE"
                FDB     c_poke
                FCN     "CLS"
                FDB     c_cls
                FCN     "MODE"
                FDB     c_mode
                FCN     "COLOR"
                FDB     c_color
                FCN     "SPEED"
                FDB     c_speed
                FCN     "INFO"
                FDB     c_info
                FCN     "MOUNT"
                FDB     c_mount
                FCN     "TIME"
                FDB     c_time
                FCN     "ECHO"
                FDB     c_echo
                FCN     "REBOOT"
                FDB     c_reboot
                FCN     "VER"
                FDB     c_ver
                FCB     0

c_help          LDX     #s_help
                JMP     pager_puts
s_help          FCC     "TangOS commands\r"
                FCC     "  DIR [path]        list a folder         LS [path]   names only, across\r"
                FCC     "  CD [path]         change folder: CD GAMES, CD .., CD /, CD A/B\r"
                FCC     "  PWD               show the current folder\r"
                FCC     "  name [args]       run name.BIN from here or /BIN (RUN file [args] too)\r"
                FCC     "  LOAD file         load a .BIN without running it    GO [addr]  run it\r"
                FCC     "  TYPE file         show a text file (CAT)     EDIT file   edit one\r"
                FCC     "  SAVE file [start end [exec]]   memory to a file (.BIN: a program)\r"
                FCC     "  COPY from to      copy a file (to a folder)  REN old new  rename\r"
                FCC     "  DEL file          delete a file or an empty folder (RM)\r"
                FCC     "  MKDIR name        make a folder (MD)\r"
                FCC     "  MEM addr [len]    memory in hex         POKE addr byte [byte...]\r"
                FCC     "  CLS   MODE 80|160   COLOR fg [bg]   SPEED 0-3   INFO   TIME   MOUNT\r"
                FCC     "  ECHO text   VER   REBOOT\r"
                FCC     "Keys: arrows, Home/End, Bsp/Del edit the line; Up/Down recall it;\r"
                FCC     "Tab finishes a file name; Esc clears.  Esc or Ctrl-C stops a listing.\r"
                FCN     "Numbers are hex ($ optional) except for MODE, SPEED and COLOR.\r"

* print X with paging; C=1 if stopped
pager_puts      CLR     <nlines
@n              LDA     ,X+
                BEQ     @d
                JSR     putc
                CMPA    #13
                BNE     @n
                JSR     pageck
                BCC     @n
@d              RTS

* after each listed line: Esc/Ctrl-C stop (C=1); a full screen waits
pageck          JSR     chkbrk
                BCS     @x
                INC     <nlines
                LDA     <nlines
                CMPA    #43
                BLO     @ok
                CLR     <nlines
                PSHS    X
                LDX     #s_more
                JSR     puts
                JSR     getc
                PSHS    A
                CLR     <ccol           ; wipe the "more" line
                JSR     clreol
                JSR     setcur
                PULS    A
                PULS    X
                CMPA    #K_ESC
                BEQ     @x
                CMPA    #3
                BEQ     @x
                CMPA    #'q'
                BEQ     @x
@ok             ANDCC   #$FE
                RTS
@x              ORCC    #1
                RTS
s_more          FCN     "-- more -- (Esc stops)"

needfs          TST     <fsok
                BNE     @ok
                LDX     #s_nofsm
                JSR     puts
                ORCC    #1
                RTS
@ok             ANDCC   #$FE
                RTS
s_nofsm         FCN     "No card mounted (MOUNT)\r"

* folder named at X (or the current one) into dclus.  C=1 if it is not one.
argdir          LDA     ,X
                BEQ     @cwd
                JSR     resolve
                BCS     @bad
                LDA     <rattr
                BITA    #$10
                BEQ     @bad
                LDX     #rclus
                JSR     diropen
                ANDCC   #$FE
                RTS
@cwd            LDX     #cwdclus
                JSR     diropen
                ANDCC   #$FE
                RTS
@bad            LDX     #s_nodir
                JSR     puts
                ORCC    #1
                RTS
s_nodir         FCN     "No such folder\r"

c_dir           JSR     needfs
                LBCS     @d
                JSR     argdir
                LBCS     @d
                CLR     <nlines
                CLR     <ndirs
                CLR     <ndirs+1
                CLR     <nfiles
                CLR     <nfiles+1
@n              JSR     dirnext
                BCS     @sum
                LDA     ,X              ; leave out "." and ".."
                CMPA    #'.'
                BEQ     @n
                JSR     fmtname
                JSR     entinfo
                PSHS    X
                LDX     #nbuf
                LDA     <rattr
                BITA    #$10
                BEQ     @f
                LDA     #$09            ; folders in bright blue
                JSR     setattr
@f              JSR     puts
                LDA     #$07
                JSR     setattr
@pad            LDA     <ccol
                CMPA    #14
                BHS     @sz
                JSR     putsp
                BRA     @pad
@sz             LDA     <rattr
                BITA    #$10
                BEQ     @fsz
                LDX     #s_dirt
                JSR     puts
                LDD     <ndirs
                ADDD    #1
                STD     <ndirs
                BRA     @nl
@fsz            LDD     <nfiles
                ADDD    #1
                STD     <nfiles
                LDD     <rsize
                STD     <num32
                LDD     <rsize+2
                STD     <num32+2
                JSR     numwidth
                NEGA
                ADDA    #10
                BLE     @num
@sp             JSR     putsp
                DECA
                BNE     @sp
@num            JSR     prdec32
@nl             JSR     crlf
                PULS    X
                JSR     pageck
                BCC     @n
                RTS
@sum            LDD     <nfiles
                JSR     prdec
                LDX     #s_files
                JSR     puts
                LDD     <ndirs
                JSR     prdec
                LDX     #s_dirs
                JSR     puts
@d              RTS
s_dirt          FCN     "     <DIR>"
s_files         FCN     " files, "
s_dirs          FCN     " folders\r"

c_ls            JSR     needfs
                BCS     @d
                JSR     argdir
                BCS     @d
                CLR     <nlines
@n              JSR     dirnext
                BCS     @e
                LDA     ,X
                CMPA    #'.'
                BEQ     @n
                JSR     fmtname
                LDA     <ccol           ; room for one more name on this line?
                BEQ     @pr
                ADDA    #13
                CMPA    <cols
                BLO     @pr
                JSR     crlf
                JSR     pageck
                BCS     @d
@pr             LDA     11,X
                BITA    #$10
                BEQ     @f
                LDA     #$09
                JSR     setattr
@f              PSHS    X
                LDX     #nbuf
                JSR     puts
                PULS    X
                LDA     #$07
                JSR     setattr
@pad            LDA     <ccol           ; to the next 16-column field
                BITA    #15
                BEQ     @n
                INCA
                CMPA    <cols
                BHS     @n
                JSR     putsp
                BRA     @pad
@e              LDA     <ccol
                BEQ     @d
                JSR     crlf
@d              RTS

c_cd            JSR     needfs
                BCS     @d
                LDA     ,X
                LBEQ     c_pwd
                PSHS    X
                JSR     resolve
                PULS    X
                BCS     @bad
                LDA     <rattr
                BITA    #$10
                BEQ     @bad
                PSHS    X               ; the new path, as text
                LDU     #cwdclus
                LDX     #rclus
                JSR     mov32
                PULS    X
                JMP     cdtext
@bad            LDX     #s_nodir
                JMP     puts
@d              RTS

* update CWDPATH for the path at X (which resolved to a folder)
cdtext          LDA     ,X
                CMPA    #'/'
                BNE     @rel
                LDD     #$2F00
                STD     CWDPATH
@rel            LDY     #CWDPATH        ; Y = end of the path
@e              LDA     ,Y+
                BNE     @e
                LEAY    -1,Y
@comp           LDA     ,X
                CMPA    #'/'
                BNE     @c1
                LEAX    1,X
                BRA     @comp
@c1             JSR     isend
                BEQ     @done
                CMPA    #'.'
                BNE     @name
                LDA     1,X
                JSR     isend
                BEQ     @skip           ; "."
                CMPA    #'.'
                BNE     @name
                LDA     2,X
                JSR     isend
                BNE     @name
@up             CMPY    #CWDPATH+1      ; "..": drop the last folder
                BLS     @skip
@u1             LDA     ,-Y
                CMPA    #'/'
                BNE     @u1
                CMPY    #CWDPATH
                BNE     @u2
                LEAY    1,Y
@u2             CLR     ,Y
                BRA     @skip
@name           CMPY    #CWDPATH+1
                BLS     @n1
                LDA     #'/'
                STA     ,Y+
@n1             LDA     ,X
                JSR     isend
                BEQ     @n2
                JSR     toupper
                CMPY    #CWDPATH+100
                BHS     @n3
                STA     ,Y+
@n3             LEAX    1,X
                BRA     @n1
@n2             CLR     ,Y
                BRA     @comp
@skip           LDA     ,X              ; past this component
                JSR     isend
                BEQ     @comp
                LEAX    1,X
                BRA     @skip
@done           CLR     ,Y
                RTS

c_pwd           LDX     #CWDPATH
                JSR     puts
                JMP     crlf

c_type          JSR     needfs
                BCS     @d
                JSR     fopen
                BCC     @ok
                LDX     #s_nofile
                JMP     puts
@ok             CLR     <nlines
@rd             LDX     #IOBUF
                LDY     #128
                JSR     fread
                BCS     @e
                CMPY    #0
                BEQ     @e
                LDX     #IOBUF
@c              LDA     ,X+
                CMPA    #$0A            ; LF is the new line; CR is dropped
                BEQ     @lf
                CMPA    #$0D
                BEQ     @nx
                CMPA    #$09
                BEQ     @pr
                CMPA    #$20
                BLO     @nx
@pr             JSR     putc
                BRA     @nx
@lf             JSR     crlf
                JSR     pageck
                BCS     @e
@nx             LEAY    -1,Y
                BNE     @c
                BRA     @rd
@e              CLR     <fopen_ok
                LDA     <ccol
                BEQ     @d
                JSR     crlf
@d              RTS

* SAVE file [start end [exec]]: memory to a file.  Without addresses, what
* LOAD last loaded.  A .BIN gets the DECB program format; anything else is
* the bytes as they are.
c_save          JSR     needfs
                LBCS    @d
                LDA     ,X
                LBEQ    @use
                JSR     binname         ; TMPPATH = the name (.BIN if none)
                LEAX    -1,X
                JSR     parsehex
                BCS     @last
                STD     <llo
                JSR     parsehex
                LBCS    @use
                STD     <lhi
                JSR     parsehex
                BCC     @ex
                LDD     <llo
@ex             STD     <lexec
@last           LDD     <lhi
                SUBD    <llo
                BLO     @use
                ADDD    #1
                STD     <cnt
                LDX     #TMPPATH
                JSR     fcreate
                BCS     @err
                JSR     isbin
                BNE     @raw
                CLR     <lseg           ; $00 length address
                LDD     <cnt
                STD     <lseg+1
                LDD     <llo
                STD     <lseg+3
                BSR     @seg
@raw            LDX     <llo
                LDY     <cnt
                JSR     fwrite
                BCS     @werr
                JSR     isbin
                BNE     @cl
                LDD     #$FF00          ; $FF $0000 exec
                STD     <lseg
                CLR     <lseg+2
                LDD     <lexec
                STD     <lseg+3
                BSR     @seg
@cl             JSR     fclosew
                BCS     @werr
                LDX     #s_saved
                JSR     puts
                LDD     <llo
                JSR     prhex4
                LDA     #'-'
                JSR     putc
                LDD     <lhi
                JSR     prhex4
                JMP     crlf
@seg            LDX     #lseg
                LDY     #5
                JSR     fwrite
                BCS     @werr2
                RTS
@werr2          LEAS    2,S
@werr           JSR     fclosew
                LDX     #s_wrerr
@err            JMP     puts
@use            LDX     #s_saveuse
                JMP     puts
@d              RTS
s_saved         FCN     "Saved $"
s_saveuse       FCN     "SAVE file [start end [exec]]  (hex; no addresses: what LOAD loaded)\r"

* does TMPPATH end in .BIN?  Z=1 if so
isbin           LDX     #TMPPATH
@e              LDA     ,X+
                BNE     @e
                LEAX    -5,X
                CMPX    #TMPPATH
                BLO     @no
                LDA     ,X+
                CMPA    #'.'
                BNE     @no
                LDU     #s_bin
                LDB     #3
@c              LDA     ,X+
                JSR     toupper
                CMPA    ,U+
                BNE     @no
                DECB
                BNE     @c
@no             RTS
s_bin           FCC     "BIN"

* X past this word and the spaces after it
nextword        LDA     ,X
                BEQ     @d
                CMPA    #' '
                BEQ     @s
                LEAX    1,X
                BRA     nextword
@s              JMP     skipsp
@d              RTS

* COPY from to: "to" may be a folder
c_copy          JSR     needfs
                LBCS    @d
                STX     <cnt            ; from
                BSR     nextword
                LDA     ,X
                LBEQ    @use
                STX     <cnt2           ; to
                LDX     <cnt
                JSR     fopen
                BCC     @op
                LDX     #s_nofile
                JMP     puts
@op             LDX     <cnt2
                JSR     resolve
                BCS     @to
                LDA     <rattr
                BITA    #$10
                BEQ     @to
                LDX     <cnt2           ; a folder: to/name of from
                LDY     #TMPPATH
@c1             LDA     ,X+
                BEQ     @c1e
                CMPA    #' '
                BEQ     @c1e
                STA     ,Y+
                BRA     @c1
@c1e            LDA     #'/'
                STA     ,Y+
                LDX     <cnt
                TFR     X,U
@c2             LDA     ,X+
                BEQ     @c3
                CMPA    #' '
                BEQ     @c3
                CMPA    #'/'
                BNE     @c2
                TFR     X,U
                BRA     @c2
@c3             LDA     ,U+
                BEQ     @c3e
                CMPA    #' '
                BEQ     @c3e
                STA     ,Y+
                CMPY    #TMPPATH+120
                BLO     @c3
@c3e            CLR     ,Y
                LDX     #TMPPATH
                STX     <cnt2
@to             LDX     <cnt2           ; not onto itself
                JSR     resolve
                BCS     @new
                LDU     #rclus
                LDX     #fclus0
                JSR     cmp32
                BNE     @new
                LDX     #s_same
                BRA     @err
@new            LDX     <cnt2
                JSR     fcreate
                BCS     @err
@lp             LDX     #IOBUF
                LDY     #128
                JSR     fread
                BCS     @rerr
                CMPY    #0
                BEQ     @done
                JSR     fwrite
                BCC     @lp
                JSR     fclosew
                LDX     #s_wrerr
                BRA     @err
@done           CLR     <fopen_ok
                JSR     fclosew
                BCS     @wr
                RTS
@rerr           JSR     fclosew
                LDX     #s_rderr
                BRA     @err
@wr             LDX     #s_wrerr
@err            CLR     <fopen_ok
                JMP     puts
@use            LDX     #s_copyuse
                JMP     puts
@d              RTS
s_same          FCN     "Same file\r"
s_copyuse       FCN     "COPY from to\r"

c_del           JSR     needfs
                BCS     @d
                LDA     ,X
                BEQ     @use
                JSR     delete
                BCC     @d
                JMP     puts
@use            LDX     #s_deluse
                JMP     puts
@d              RTS
s_deluse        FCN     "DEL file\r"

c_mkdir         JSR     needfs
                BCS     @d
                LDA     ,X
                BEQ     @use
                JSR     mkdir
                BCC     @d
                JMP     puts
@use            LDX     #s_mkdiruse
                JMP     puts
@d              RTS
s_mkdiruse      FCN     "MKDIR name\r"

* REN old new: a new name, in the same folder
c_ren           JSR     needfs
                BCS     @d
                STX     <cnt
                JSR     nextword
                LDA     ,X
                BEQ     @use
                TFR     X,Y
                LDX     <cnt
                JSR     rename
                BCC     @d
                JMP     puts
@use            LDX     #s_renuse
                JMP     puts
@d              RTS
s_renuse        FCN     "REN old new  (a new name in the same folder)\r"

* rename what the path at X names to the name at Y (no folder: it stays in
* its own).  C=1, X = message
rename          PSHS    Y
                JSR     fclosew
                JSR     findent
                LBCS    @err
                LDU     #wtmp           ; its folder and entry, kept
                LDX     #pclus
                JSR     mov32
                LDU     #acl
                LDX     #entlba
                JSR     mov32
                LDD     entoff
                STD     <cnt2
                LDX     ,S              ; the new name: just a name
                JSR     hasslash
                BCS     @bad
                LDX     ,S
                JSR     comp83
                LDA     name83
                CMPA    #' '
                BEQ     @bad
                CMPA    #'.'
                BEQ     @bad
                LDX     #wtmp           ; already there?
                JSR     diropen
@f              JSR     dirnext
                BCS     @ok
                LDY     #name83
                LDB     #10
@c              LDA     B,X
                CMPA    B,Y
                BNE     @f
                DECB
                BPL     @c
                LDX     #s_exists
                BRA     @err
@ok             LDU     #lba
                LDX     #acl
                JSR     mov32
                JSR     readsec
                BCS     @wr
                LDX     #SECBUF
                LDD     <cnt2
                LEAX    D,X
                LDU     #name83
                LDB     #11
@n              LDA     ,U+
                STA     ,X+
                DECB
                BNE     @n
                LEAX    -11,X           ; a PC's long name for it no longer fits
                JSR     killlfn
                LDX     #seclba
                LDY     #SECBUF
                JSR     sdwrite
                BCS     @wr
                PULS    Y
                ANDCC   #$FE
                RTS
@bad            LDX     #s_badname
                BRA     @err
@wr             LDX     #s_wrerr
@err            PULS    Y
                ORCC    #1
                RTS

* a command that is not built in: a program, name.BIN, here or in /BIN
c_prog          JSR     needfs
                BCS     @d
                LDX     #LINEBUF        ; the word as typed (with any path)
                JSR     skipsp
                JSR     binname
                LDX     #TMPPATH
                JSR     fopen
                BCC     @run
                LDA     LINEBUF         ; not here: /BIN, if it had no path
                LDX     #LINEBUF
                JSR     skipsp
                JSR     hasslash
                BCS     @unk
                LDX     #LINEBUF
                JSR     skipsp
                LDY     #TMPPATH
                LDD     #$2F42          ; "/B"
                STD     ,Y++
                LDD     #$494E          ; "IN"
                STD     ,Y++
                LDA     #'/'
                STA     ,Y+
                JSR     binname2
                LDX     #TMPPATH
                JSR     fopen
                BCS     @unk
@run            LDX     #TMPPATH
                JSR     loadbin
                BCS     @d
                JMP     runprog
@unk            LDX     #s_unk
                JSR     puts
                LDX     #cmdw
                JSR     puts
                LDX     #s_unk2
                JMP     puts
@d              RTS
s_unk           FCN     "Unknown command or program: "
s_unk2          FCN     "  (HELP lists the commands)\r"

* is there a '/' in the word at X?  C=1 if so
hasslash        LDA     ,X+
                BEQ     @n
                CMPA    #' '
                BEQ     @n
                CMPA    #'/'
                BNE     hasslash
                ORCC    #1
                RTS
@n              ANDCC   #$FE
                RTS

* copy the word at X to TMPPATH, adding .BIN if its last part has no '.'
binname         LDY     #TMPPATH
binname2        CLRB                    ; B = saw a dot in this part
@c              LDA     ,X+
                BEQ     @e
                CMPA    #' '
                BEQ     @e
                CMPA    #'/'
                BNE     @d
                CLRB
@d              CMPA    #'.'
                BNE     @s
                INCB
@s              STA     ,Y+
                CMPY    #TMPPATH+120
                BLO     @c
@e              TSTB
                BNE     @z
                LDD     #$2E42          ; ".B"
                STD     ,Y++
                LDD     #$494E          ; "IN"
                STD     ,Y++
@z              CLR     ,Y
                RTS

c_run           JSR     needfs
                BCS     @d
                LDA     ,X
                BEQ     @use
                JSR     binname         ; the file, then the rest is its arguments
                LDX     <argp
@sk             LDA     ,X
                BEQ     @a
                CMPA    #' '
                BEQ     @a
                LEAX    1,X
                BRA     @sk
@a              JSR     skipsp
                STX     <argp
                LDX     #TMPPATH
                JSR     loadbin
                BCS     @d
                JMP     runprog
@use            LDX     #s_runuse
                JMP     puts
@d              RTS
s_runuse        FCN     "RUN file [arguments]\r"

c_load          JSR     needfs
                BCS     @d
                LDA     ,X
                BEQ     @d
                JSR     binname
                LDX     #TMPPATH
                JSR     loadbin
                BCS     @d
                LDX     <lexec
                STX     <lastexec
                LDX     #s_loaded
                JSR     puts
                LDD     <llo
                JSR     prhex4
                LDA     #'-'
                JSR     putc
                LDD     <lhi
                JSR     prhex4
                LDX     #s_exec
                JSR     puts
                LDD     <lexec
                JSR     prhex4
                JMP     crlf
@d              RTS
s_loaded        FCN     "Loaded $"
s_exec          FCN     ", start $"

c_go            LDA     ,X
                BEQ     @last
                JSR     parsehex
                BCS     @last
                STD     <lexec
                BRA     @run
@last           LDD     <lastexec
                STD     <lexec
@run            JSR     skipsp
                STX     <argp
                JMP     runprog

* hex number at X -> D (X moves past it); C=1 if there is none
parsehex        PSHS    Y
                JSR     skipsp
                LDA     ,X
                CMPA    #'$'
                BNE     @s
                LEAX    1,X
@s              LDY     #0
                CLR     <kidx
@n              LDA     ,X
                JSR     toupper
                SUBA    #'0'
                BLO     @e
                CMPA    #9
                BLS     @v
                SUBA    #7
                CMPA    #10
                BLO     @e
                CMPA    #15
                BHI     @e
@v              PSHS    A
                TFR     Y,D
                LSLB
                ROLA
                LSLB
                ROLA
                LSLB
                ROLA
                LSLB
                ROLA
                ORB     ,S+
                TFR     D,Y
                INC     <kidx
                LEAX    1,X
                BRA     @n
@e              TFR     Y,D
                TST     <kidx
                BEQ     @no
                ANDCC   #$FE
                PULS    Y,PC
@no             ORCC    #1
                PULS    Y,PC

* decimal number at X -> D; C=1 if there is none
parsedec        PSHS    Y
                JSR     skipsp
                LDY     #0
                CLR     <kidx
@n              LDA     ,X
                SUBA    #'0'
                BLO     @e
                CMPA    #9
                BHI     @e
                PSHS    A
                TFR     Y,D             ; Y = Y*10 + digit
                LSLB
                ROLA
                PSHS    D
                LSLB
                ROLA
                LSLB
                ROLA
                ADDD    ,S++
                ADDB    ,S+
                ADCA    #0
                TFR     D,Y
                INC     <kidx
                LEAX    1,X
                BRA     @n
@e              TFR     Y,D
                TST     <kidx
                BEQ     @no
                ANDCC   #$FE
                PULS    Y,PC
@no             ORCC    #1
                PULS    Y,PC

c_mem           JSR     parsehex
                BCS     @use
                STD     <cnt            ; address
                JSR     parsehex
                BCC     @l
                LDD     #$80
@l              STD     <cnt2           ; length
                CLR     <nlines
@line           LDD     <cnt
                JSR     prhex4
                LDA     #':'
                JSR     putc
                LDX     <cnt
                LDB     #16
@h              JSR     putsp
                LDA     ,X+
                JSR     prhex2
                DECB
                BNE     @h
                LDX     #s_bar
                JSR     puts
                LDX     <cnt
                LDB     #16
@a              LDA     ,X+
                CMPA    #$20
                BLO     @dot
                CMPA    #$7F
                BLO     @p
@dot            LDA     #'.'
@p              JSR     putc
                DECB
                BNE     @a
                LDA     #'|'
                JSR     putc
                JSR     crlf
                STX     <cnt
                JSR     pageck
                BCS     @d
                LDD     <cnt2
                SUBD    #16
                STD     <cnt2
                BHI     @line
@d              RTS
@use            LDX     #s_memuse
                JMP     puts
s_bar           FCN     "  |"
s_memuse        FCN     "MEM address [length]\r"

c_poke          JSR     parsehex
                BCS     @use
                TFR     D,Y
                CLRB
                PSHS    B
@n              JSR     parsehex
                BCS     @e
                STB     ,Y+
                INC     ,S
                BRA     @n
@e              PULS    B
                TSTB
                BEQ     @use
                RTS
@use            LDX     #s_pokeuse
                JMP     puts
s_pokeuse       FCN     "POKE address byte [byte ...]\r"

c_cls           JMP     cls

c_mode          JSR     parsedec
                BCS     @use
                CMPD    #80
                BEQ     @m80
                CMPD    #160
                BNE     @use
                LDA     #160
                BRA     @set
@m80            LDA     #80
@set            STA     <cols
                JSR     resetvid
                JMP     cls
@use            LDX     #s_modeuse
                JMP     puts
s_modeuse       FCN     "MODE 80 or MODE 160 (text columns)\r"

c_color         JSR     parsedec
                BCS     @use
                CMPB    #15
                BHI     @use
                STB     <tmp
                LDA     <cattr
                ANDA    #$F0
                ORA     <tmp
                STA     <tmp
                JSR     parsedec
                BCS     @set
                CMPB    #15
                BHI     @use
                LDA     #16
                MUL
                LDA     <tmp
                ANDA    #$0F
                PSHS    B
                ORA     ,S+
                STA     <tmp
@set            LDA     <tmp
                JSR     setattr
                RTS
@use            LDX     #s_coluse
                JMP     puts
s_coluse        FCN     "COLOR fg [bg], 0-15 each\r"

c_speed         JSR     parsedec
                BCS     @show
                CMPB    #3
                BHI     @use
                LSLB
                PSHS    B
                LDA     SYS_CTRL
                ANDA    #$F9
                ORA     ,S+
                STA     SYS_CTRL
@show           JSR     prspeed
                LDX     #s_mhz
                JMP     puts
@use            LDX     #s_spduse
                JMP     puts
s_mhz           FCN     " MHz\r"
s_spduse        FCN     "SPEED 0-3: 1.8, 4.0, 5.4, 8.1 MHz\r"

c_info          JSR     sysline
                LDX     #s_info1
                JSR     puts
                TST     <fsok
                BEQ     @nocard
                LDX     #s_info2
                JSR     puts
                LDA     <sdslot
                BEQ     @s1
                LDA     #'2'
                BRA     @s2
@s1             LDA     #'1'
@s2             JSR     putc
                LDX     #s_info3
                JSR     puts
                LDD     <partlba
                JSR     prhex4
                LDD     <partlba+2
                JSR     prhex4
                JSR     crlf
@nocard         LDX     #s_info4
                JSR     puts
                LDA     JOY_STAT
                BITA    #1
                BEQ     @j1
                LDX     #s_joyadc
                JSR     puts
@j1             LDA     JOY_STAT
                BITA    #2
                BEQ     @j2
                LDX     #s_joypad
                JSR     puts
@j2             LDA     KBD_STAT
                BPL     @k
                LDX     #s_kbd
                JSR     puts
@k              JMP     crlf
s_info1         FCN     "User RAM $0000-$BFFF, 8 KB pages through the MMU at $FE10\r"
s_info2         FCN     "SD slot "
s_info3         FCN     ", FAT32 volume at sector $"
s_info4         FCN     "Input:"
s_joyadc        FCN     " joysticks"
s_joypad        FCN     " gamepad"
s_kbd           FCN     " keyboard"

c_mount         JMP     mount

c_time          LDA     SYS_MS
                STA     <num32
                LDD     SYS_MS+1
                STD     <num32+1
                LDA     SYS_MS+3
                STA     <num32+3
                LDX     #s_up
                JSR     puts
                LDA     #3              ; drop the milliseconds: / 1000
                STA     <kidx
@k              JSR     div10
                DEC     <kidx
                BNE     @k
                JSR     prdec32
                LDX     #s_secs
                JMP     puts
s_up            FCN     "Up "
s_secs          FCN     " seconds\r"

c_echo          JSR     puts
                JMP     crlf

c_reboot        LDA     #$80
                STA     SYS_CTRL
@w              BRA     @w

c_ver           LDX     #banner
                JSR     puts
                LDX     #s_hwv
                JSR     puts
                LDA     SYS_VER         ; BCD: $10 is 1.0
                LSRA
                LSRA
                LSRA
                LSRA
                ADDA    #'0'
                JSR     putc
                LDA     #'.'
                JSR     putc
                LDA     SYS_VER
                ANDA    #$0F
                ADDA    #'0'
                JSR     putc
                JMP     crlf
s_hwv           FCN     "Hardware version "

* ===========================================================================
* vectors
* ===========================================================================
                IF      *>$EFF0
                ERROR   "ROM overflow"
                ENDIF
                ORG     $EFF0
                FDB     cold            ; reserved
                FDB     i_swi3
                FDB     i_swi2
                FDB     i_firq
                FDB     i_irq
                FDB     i_swi
                FDB     i_nmi
                FDB     cold            ; reset
