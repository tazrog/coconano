; ---------------------------------------------------------------------------
; COCO2 NANO BASIC -- a 16K ROM for $8000-$BFFF
; ---------------------------------------------------------------------------
; Written for the CoCo2 Nano project.  It keeps the interface every CoCo
; program relies on -- the entry vectors, the RAM map, the tokens and the
; file formats -- and nothing else of the original ROMs.

        include "defs.asm"

        org     $8000
        fcc     "EX"                    ; Extended BASIC is present

        include "init.asm"
        include "interp.asm"
        include "fp.asm"
        include "flow.asm"
        include "strings.asm"
        include "math.asm"
        include "vars.asm"
        include "print.asm"
        include "ctrl.asm"
        include "tables.asm"
        include "consts.asm"
LOWEND  equ     *
        ifndef  NOCHK                   ; (NOCHK: measuring, the halves apart)
        ifgt    LOWEND-$A000
        error   "the low half is past $A000"
        endc
        zmb     $A000-LOWEND
        else
        org     $C000
        endc

; --- $A000: the ROM's own vector table, called through by cartridges -------
        fdb     POLCAT                  ; $A000 read the keyboard
        fdb     CHROUT                  ; $A002 character out
        fdb     CSRDON                  ; $A004 cassette on, read leader
        fdb     BLKIN                   ; $A006 read a cassette block
        fdb     BLKOUT                  ; $A008 write a cassette block
        fdb     JOYIN                   ; $A00A read the joysticks
        fdb     WRTLDR                  ; $A00C cassette on, write leader
        ifndef  NOCHK
        zmb     $A027-*
        else
        org     $C027
        endc
        jmp     RESET                   ; $A027 the reset entry

        include "gfx.asm"
        include "cassette.asm"
        include "ecb.asm"
        include "using.asm"
        include "numio.asm"
        include "console.asm"
        include "expr.asm"
        include "devices.asm"
        include "play.asm"
        include "stubs.asm"
HIGH    equ     *
        ifndef  NOCHK
        ifgt    HIGH-$BFF0
        error   "the high half is past $BFF0"
        endc
        zmb     $BFF0-HIGH
        else
        org     $DFF0
        endc
; --- the 6809's vectors --------------------------------------------------------
        fdb     0
        fdb     SW3VEC
        fdb     SW2VEC
        fdb     FRQVEC
        fdb     IRQVEC
        fdb     SWIVEC
        fdb     NMIVEC
        fdb     $A027
