; ---------------------------------------------------------------------------
; tables.asm -- keywords and token numbers
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The token numbers are the language's: a program saved on tape or disk is
; stored tokenized, so they have to be the same as every other CoCo's.
; Keywords are spelled with the last letter's bit 7 set (lwasm's FCS).

TOKFOR  equ $80
TOKGO   equ $81
TOKREM  equ $82
TOKTCK  equ $83                 ; '
TOKELS  equ $84
TOKIF   equ $85
TOKDAT  equ $86
TOKPRT  equ $87
TOKON   equ $88
TOKINP  equ $89
TOKEND  equ $8A
TOKNXT  equ $8B
TOKDIM  equ $8C
TOKRD   equ $8D
TOKRUN  equ $8E
TOKRES  equ $8F
TOKRET  equ $90
TOKSTP  equ $91
TOKPOK  equ $92
TOKCNT  equ $93
TOKLST  equ $94
TOKCLR  equ $95
TOKNEW  equ $96
TOKCLD  equ $97
TOKCSV  equ $98
TOKOPN  equ $99
TOKCLS  equ $9A
TOKLLS  equ $9B
TOKSET  equ $9C
TOKRST  equ $9D
TOKCLS2 equ $9E
TOKMOT  equ $9F
TOKSND  equ $A0
TOKAUD  equ $A1
TOKEXE  equ $A2
TOKSKP  equ $A3
TOKTAB  equ $A4                 ; TAB(
TOKTO   equ $A5
TOKSUB  equ $A6
TOKTHN  equ $A7
TOKNOT  equ $A8
TOKSTE  equ $A9
TOKOFF  equ $AA
TOKPLS  equ $AB                 ; +
TOKMIN  equ $AC                 ; -
TOKMUL  equ $AD
TOKDIV  equ $AE
TOKPOW  equ $AF
TOKAND  equ $B0
TOKOR   equ $B1
TOKGT   equ $B2
TOKEQ   equ $B3
TOKLT   equ $B4
NSTMTS  equ $35                 ; $80-$B4

; functions, after $FF
FNSGN   equ $80
FNINT   equ $81
FNABS   equ $82
FNUSR   equ $83
FNRND   equ $84
FNSIN   equ $85
FNPEEK  equ $86
FNLEN   equ $87
FNSTR   equ $88
FNVAL   equ $89
FNASC   equ $8A
FNCHR   equ $8B
FNEOF   equ $8C
FNJOY   equ $8D
FNLFT   equ $8E
FNRGT   equ $8F
FNMID   equ $90
FNPNT   equ $91
FNINK   equ $92
FNMEM   equ $93
NFUNCS  equ $14

STMTAB  fcs     "FOR"
        fcs     "GO"
        fcs     "REM"
        fcs     "'"
        fcs     "ELSE"
        fcs     "IF"
        fcs     "DATA"
        fcs     "PRINT"
        fcs     "ON"
        fcs     "INPUT"
        fcs     "END"
        fcs     "NEXT"
        fcs     "DIM"
        fcs     "READ"
        fcs     "RUN"
        fcs     "RESTORE"
        fcs     "RETURN"
        fcs     "STOP"
        fcs     "POKE"
        fcs     "CONT"
        fcs     "LIST"
        fcs     "CLEAR"
        fcs     "NEW"
        fcs     "CLOAD"
        fcs     "CSAVE"
        fcs     "OPEN"
        fcs     "CLOSE"
        fcs     "LLIST"
        fcs     "SET"
        fcs     "RESET"
        fcs     "CLS"
        fcs     "MOTOR"
        fcs     "SOUND"
        fcs     "AUDIO"
        fcs     "EXEC"
        fcs     "SKIPF"
        fcs     "TAB("
        fcs     "TO"
        fcs     "SUB"
        fcs     "THEN"
        fcs     "NOT"
        fcs     "STEP"
        fcs     "OFF"
        fcs     "+"
        fcs     "-"
        fcs     "*"
        fcs     "/"
        fcs     "^"
        fcs     "AND"
        fcs     "OR"
        fcs     ">"
        fcs     "="
        fcs     "<"

FUNTAB  fcs     "SGN"
        fcs     "INT"
        fcs     "ABS"
        fcs     "USR"
        fcs     "RND"
        fcs     "SIN"
        fcs     "PEEK"
        fcs     "LEN"
        fcs     "STR$"
        fcs     "VAL"
        fcs     "ASC"
        fcs     "CHR$"
        fcs     "EOF"
        fcs     "JOYSTK"
        fcs     "LEFT$"
        fcs     "RIGHT$"
        fcs     "MID$"
        fcs     "POINT"
        fcs     "INKEY$"
        fcs     "MEM"

; statement dispatch, $80 on.  Tokens that are not statements (TO, THEN,
; the operators) go to ?SN.
STMDSP  fdb     FOR,GO,REM,REM,ELSE,IF,DATA,PRINT
        fdb     ON,INPUT,END,NEXT,DIM,READ,RUN,RESTOR
        fdb     RETURN,STOP,POKE,CONT,LIST,CLEAR,NEW,CLOAD
        fdb     CSAVE,OPEN,CLOSE,LLIST,SET,RESETS,CLS,MOTOR
        fdb     SOUND,AUDIO,EXEC,SKIPF
        fdb     SNERR,SNERR,SNERR,SNERR,SNERR,SNERR,SNERR
        fdb     SNERR,SNERR,SNERR,SNERR,SNERR,SNERR,SNERR
        fdb     SNERR,SNERR,SNERR,SNERR,SNERR

; function dispatch, $FF80 on
FUNDSP  fdb     SGN,INT,ABS,USR,RND,SIN,PEEK,LEN
        fdb     STRS,VAL,ASC,CHRS,EOF,JOYSTK,LEFTS,RIGHTS
        fdb     MIDS,POINT,INKEYS,MEM
