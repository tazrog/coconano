; ---------------------------------------------------------------------------
; SUPER COCO NANO BASIC -- one 32K ROM for the CoCo 3: BASIC, disks and the
; CoCo 3's own screens and graphics
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; Written for the CoCo 3 Nano in place of Tandy's Super Extended Color BASIC
; and Disk Extended Color BASIC.  None of their code is in it.  It keeps the
; interface programs rely on -- the entry vectors, the RAM map, the tokens,
; the file and disk formats, the GIME's use -- and nothing else of them.
;
; The ROM is copied into the RAM at reset and runs from there.  Its parts:
;   $8000-$BFFF  BASIC itself, with the $A000 vectors: what a cartridge
;                calls in ROM mode with this half under it
;   $C000-$DFFF  the disk system and the less hurried statements
;   $E000-$FDFF  the CoCo 3's screens and graphics, and the code that maps
;                other memory into the window at $C000-$DFFF: none of it
;                may live in the window itself
; With NOCHK (tools/relax.py shortening branches) the parts follow one
; another with no gaps, so that one that only fits once its branches are
; short does not stop the assembly.

        include "defs.asm"

        org     $8000
        fcc     "EX"                    ; Extended BASIC is present
        fcc     "SC"                    ; SIGADR: this BASIC (in RAM: copied)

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
        include "expr.asm"
        include "devices.asm"
        include "stubs.asm"
        include "mscompat.asm"
HIGH    equ     *
        ifndef  NOCHK
        ifgt    HIGH-$C000
        error   "the BASIC part is past $C000"
        endc
        zmb     $C000-HIGH
        endc

; --- $C000: the disk system, and statements that need not be in the first 16K
; It starts as Disk BASIC's ROM does, for the programs that work the drives
; themselves: "DK", then at $C004 where DSKCON is and at $C006 where its
; parameters are.  ($C002, Disk BASIC's start, is a cold start here.)
DOSHDR  fcc     "DK"
        bra     dskcld
        fdb     XDSKCN                  ; $C004 [DSKCON]
        fdb     DCOPC                   ; $C006 its parameters ($00EA)
dskcld  clr     RSTFLG
        jmp     RESET
        include "dos.asm"
        include "dos2.asm"
        include "renum.asm"
        include "using.asm"
        include "play.asm"
        include "keys3.asm"             ; (tables: last, so that $D93F, pins.asm,
                                        ; is between two routines)
DOSEND  equ     *
        ifndef  NOCHK
        ifgt    DOSEND-$E000
        error   "the disk part is past $E000"
        endc
        zmb     $E000-DOSEND
        endc

; --- $E000: the CoCo 3's screens and graphics ---------------------------------
        include "mem3.asm"
        include "text3.asm"
        include "gfx.asm"
        include "gfx2.asm"
        include "gfx3.asm"
        include "gfx4.asm"
        include "misc3.asm"
        include "dw.asm"
SUPEND  equ     *
        ifndef  NOCHK
        ifgt    SUPEND-$FE00
        error   "the CoCo 3 part is past $FE00"
        endc
        zmb     $FFF0-SUPEND
        else
        org     $FFF0
        endc

; --- the 6809's vectors: through the constant page, as on every CoCo 3 -------
        fdb     0
        fdb     FEVECS                  ; SWI3
        fdb     FEVECS+3                ; SWI2
        fdb     FEVECS+6                ; FIRQ
        fdb     FEVECS+9                ; IRQ
        fdb     FEVECS+12               ; SWI
        fdb     FEVECS+15               ; NMI
        fdb     $8C1B                   ; RESET: a JMP there (pins.asm), where
                                        ; a CoCo 3's is: programs look at $FFFE
