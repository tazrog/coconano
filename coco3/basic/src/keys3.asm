; ---------------------------------------------------------------------------
; keys3.asm -- the CoCo 3's keywords: Super Extended BASIC's, at its numbers
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; A fourth command table after the three in page 1, kept here in the ROM
; (page 1 has room for three).  Its numbers are fixed, as on every CoCo 3:
; statements from $E2 and functions from $FFA9, whatever the disk stub holds.
SUPSTB  fcb     SNSTMT
        fdb     SSTAB,SUPDSP
        fcb     SNFUNC
        fdb     SFTAB,SUPFDS

SSTAB   fcs     "WIDTH"
        fcs     "PALETTE"
        fcs     "HSCREEN"
        fcs     "LPOKE"
        fcs     "HCLS"
        fcs     "HCOLOR"
        fcs     "HPAINT"
        fcs     "HCIRCLE"
        fcs     "HLINE"
        fcs     "HGET"
        fcs     "HPUT"
        fcs     "HBUFF"
        fcs     "HPRINT"
        fcs     "ERR"
        fcs     "BRK"
        fcs     "LOCATE"
        fcs     "HSTAT"
        fcs     "HSET"
        fcs     "HRESET"
        fcs     "HDRAW"
        fcs     "CMP"
        fcs     "RGB"
        fcs     "ATTR"
SFTAB   fcs     "LPEEK"
        fcs     "BUTTON"
        fcs     "HPOINT"
        fcs     "ERNO"
        fcs     "ERLIN"
SNSTMT  equ     23
SNFUNC  equ     5
TOKSUP  equ     $E2                     ; the first statement
FNSUP   equ     $A9                     ; the first function (as Tandy's: $A8 is
                                        ; none)
TOKERR  equ     $EF
TOKBRK  equ     $F0
TOKCMP  equ     $F6
TOKRGB  equ     $F7

SSDISP  fdb     WIDTH,PALETT,HSCREEN,LPOKE,HCLS,HCOLOR,HPAINT,HCIRC
        fdb     HLINE,HGET,HPUT,HBUFF,HPRINT,SNERR,SNERR,LOCATE
        fdb     HSTAT,HSET,HRESET,HDRAW,CMP,RGB,ATTR
SFDISP  fdb     LPEEK,BUTTON,HPOINT,ERNO,ERLIN

; SUPDSP: statement A ($E2 up), CHARAD on its token; SUPFDS: function, B =
; (token - $80) x 2
SUPDSP  suba    #TOKSUP
        cmpa    #SNSTMT
        lbhs    SNERR
        lsla
        ldx     #SSDISP
        ldx     a,x
        pshs    x
        jmp     GETNCH
SUPFDS  subb    #2*(FNSUP-$80)
        cmpb    #2*SNFUNC
        lbhs    SNERR
        ldx     #SFDISP
        jmp     [b,x]
