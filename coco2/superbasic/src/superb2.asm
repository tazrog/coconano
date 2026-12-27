; ---------------------------------------------------------------------------
; SUPER COCO2 NANO BASIC -- SUPER COCO NANO BASIC for the CoCo 2, in two
; 16K ROMs
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Most of it is ../../coco3/basic/src, the CoCo 3's: tools/merge.py takes
; those files, leaves the GIME's part out, and adds the ones here, for what
; the CoCo 2 does its own way.  Its parts:
;   $8000-$BFFF  BASIC itself, with the $A000 vectors: what a cartridge
;                calls (the first ROM)
;   $C000-$DFFF  the disk system and the less hurried statements
;   $E000-$FEFF  the graphics and the extended memory (with the part before
;                it, the second ROM: 32256 bytes less a page, $C000-$FEFF)
; The Nano keeps $C000-$DFFF where no program can write.  $E000-$FEFF is in
; the RAM, copied from the card: a program that uses all 64K may write over
; it, so a reset sums it (boot3.asm) before BASIC trusts it.
        include "defs.asm"
        include "ram2.asm"

        org     $8000
        fcc     "EX"                    ; Extended BASIC is present
BLDID   fdb     0                       ; the build's stamp (tools/split.py)

        include "boot3.asm"
        include "init.asm"
        include "interp.asm"
        include "fp.asm"
        include "flow.asm"
        include "strings.asm"
        include "math.asm"
        include "vars.asm"
        include "print.asm"
        include "tables.asm"
        include "consts.asm"
LOWEND  equ     *
        ifndef  NOCHK
        ifgt    LOWEND-$A000
        error   "the low part is past $A000"
        endc
        zmb     $A000-LOWEND
        endc

; --- $A000: the ROM's own vector table, called through by cartridges -------
VECTAB  fdb     POLCAT                  ; $A000 read the keyboard
        fdb     CHROUT                  ; $A002 character out
        fdb     CSRDON                  ; $A004 cassette on, read leader
        fdb     BLKIN                   ; $A006 read a cassette block
        fdb     BLKOUT                  ; $A008 write a cassette block
        fdb     JOYIN                   ; $A00A read the joysticks
        fdb     WRTLDR                  ; $A00C cassette on, write leader
        ifndef  NOCHK
        zmb     $A027-*
        else
        zmb     VECTAB+$27-*
        endc
        jmp     RESET                   ; $A027 the reset entry

        include "cassette.asm"
        include "ctrl.asm"
        include "ecb.asm"
        include "numio.asm"
        include "console.asm"
        include "text3.asm"             ; (here: cartridges call its $A91C)
        include "expr.asm"
        include "devices.asm"
        include "stubs.asm"
        include "mscompat.asm"
HIGH    equ     *
        ifndef  NOCHK
        ifgt    HIGH-$BFF0
        error   "the BASIC part is past $BFF0"
        endc
        zmb     $BFF0-HIGH
        endc
        fdb     0                       ; the 6809's vectors, which the SAM
        fdb     SW3VEC,SW2VEC,FRQVEC    ; reads here: through page 1
        fdb     IRQVEC,SWIVEC,NMIVEC
        fdb     $A027

; --- $C000: the disk system, and statements that need not be in the first 16K
; It starts as Disk BASIC's ROM does, for the programs that work the drives
; themselves: "DK", then at $C004 where DSKCON is and at $C006 where its
; parameters are.  ($C002, Disk BASIC's start, is a cold start here.)
DOSHDR  fcc     "DK"
        bra     dskcld
        fdb     XDSKCN                  ; $C004 [DSKCON]
        fdb     DCOPC                   ; $C006 its parameters ($00EA)
        fcc     "S2"                    ; $C008 DOSSIG
        fdb     0                       ; ... the build's stamp, and DOSSUM
        fdb     0
        fcc     "DISK EXTENDED"         ; (what the Nano's firmware looks for
                                        ; in a ROM that drives disks)
dskcld  clr     RSTFLG
        jmp     [$BFFE]
        include "dos.asm"
        include "dos2.asm"
        include "using.asm"
        include "play.asm"
        include "dw.asm"
        include "keys3.asm"             ; (tables: last, so that $D93F, pins.asm,
                                        ; is between two routines)
DOSEND  equ     *
        ifndef  NOCHK
        ifgt    DOSEND-$E000
        error   "the disk part is past $E000"
        endc
        zmb     $E000-DOSEND
        endc

; --- $E000: extended memory, graphics -------------------------------------------
        include "mem3.asm"
        include "gfx.asm"
        include "gfx2.asm"
        include "gfx3.asm"
        include "gfx4.asm"
        include "misc3.asm"
        include "renum.asm"
SUPEND  equ     *
        ifndef  NOCHK
        ifgt    SUPEND-$FEFE
        error   "the graphics part is past $FEFE"
        endc
        zmb     $FF00-SUPEND
        endc
