; gen.asm -- made by build.py

S_SPY0       equ     0
S_SPY1       equ     1
S_SPY2       equ     2
S_SPY3       equ     3
S_SPY4       equ     4
S_SPY5       equ     5
S_SPY6       equ     6
S_SPY7       equ     7
S_SPY8       equ     8
S_AGENT0     equ     9
S_AGENT1     equ     10
S_AGENT2     equ     11
S_AGENT3     equ     12
S_AGENT4     equ     13
S_AGENT5     equ     14
S_AGENT6     equ     15
S_AGENT7     equ     16
S_AGENT8     equ     17
S_BULLET     equ     18
S_LAMP       equ     19
I_DOOR_B     equ     $4000
BI_DOOR_B    equ     $24
I_SLABS      equ     $40B2
BI_SLABS     equ     $24
I_DOOR_R     equ     $46B2
BI_DOOR_R    equ     $24
I_DOOR_O     equ     $4764
BI_DOOR_O    equ     $24
I_LAMP       equ     $4816
BI_LAMP      equ     $24
I_CAR        equ     $483C
BI_CAR       equ     $24
I_GETAWAY    equ     $49BE
BI_GETAWAY   equ     $24
I_SHAFT      equ     $4B9C
BI_SHAFT     equ     $24
I_PLATES     equ     $4BA8
BI_PLATES    equ     $24
IMG          equ     $0000
BIMG         equ     $24
K_SKY        equ     $4000
BK_SKY       equ     $25
K_ROOF       equ     $5000
BK_ROOF      equ     $25
K_OFFICE     equ     $4000
BK_OFFICE    equ     $26
K_GARAGE     equ     $5000
BK_GARAGE    equ     $26
K_GROUND     equ     $4000
BK_GROUND    equ     $27
NBANKS       equ     8

; the sprites: bank, code, x offset, y offset, save width, lines, -, -
sprtab
        fcb     $20
        fdb     $4000
        fcb     2,0,4,24,0
        fcb     $20
        fdb     $41D8
        fcb     2,0,6,24,0
        fcb     $20
        fdb     $43F3
        fcb     2,0,4,24,0
        fcb     $20
        fdb     $45D1
        fcb     2,0,6,24,0
        fcb     $20
        fdb     $47EE
        fcb     0,1,8,23,0
        fcb     $20
        fdb     $49BC
        fcb     1,1,8,23,0
        fcb     $20
        fdb     $4BCF
        fcb     0,1,8,23,0
        fcb     $20
        fdb     $4DA3
        fcb     1,1,8,23,0
        fcb     $20
        fdb     $4FB8
        fcb     2,0,4,24,0
        fcb     $20
        fdb     $5158
        fcb     2,0,6,24,0
        fcb     $20
        fdb     $536A
        fcb     2,0,4,24,0
        fcb     $20
        fdb     $5510
        fcb     2,0,6,24,0
        fcb     $20
        fdb     $5721
        fcb     0,9,8,15,0
        fcb     $20
        fdb     $587E
        fcb     1,9,8,15,0
        fcb     $20
        fdb     $59A2
        fcb     0,9,8,15,0
        fcb     $20
        fdb     $5B05
        fcb     0,9,8,15,0
        fcb     $20
        fdb     $5C30
        fcb     1,0,8,18,0
        fcb     $20
        fdb     $5D74
        fcb     2,0,8,18,0
        fcb     $20
        fdb     $5EB8
        fcb     0,0,8,18,0
        fcb     $21
        fdb     $4000
        fcb     0,0,8,18,0
        fcb     $21
        fdb     $4149
        fcb     2,0,6,24,0
        fcb     $21
        fdb     $4325
        fcb     2,0,8,24,0
        fcb     $21
        fdb     $44FD
        fcb     0,0,6,24,0
        fcb     $21
        fdb     $46D9
        fcb     0,0,8,24,0
        fcb     $21
        fdb     $48B7
        fcb     0,20,8,4,0
        fcb     $21
        fdb     $4916
        fcb     1,20,8,4,0
        fcb     $21
        fdb     $4981
        fcb     0,20,8,4,0
        fcb     $21
        fdb     $49E0
        fcb     0,20,8,4,0
        fcb     $21
        fdb     $4A4B
        fcb     0,0,8,24,0
        fcb     $21
        fdb     $4C2E
        fcb     1,0,6,24,0
        fcb     $21
        fdb     $4E26
        fcb     1,0,8,24,0
        fcb     $21
        fdb     $500F
        fcb     2,0,6,24,0
        fcb     $21
        fdb     $5204
        fcb     1,0,6,24,0
        fcb     $21
        fdb     $53DD
        fcb     1,0,6,24,0
        fcb     $21
        fdb     $55CC
        fcb     1,0,6,24,0
        fcb     $21
        fdb     $57AB
        fcb     2,0,6,24,0
        fcb     $21
        fdb     $5999
        fcb     2,0,4,24,0
        fcb     $21
        fdb     $5B60
        fcb     2,0,6,24,0
        fcb     $21
        fdb     $5D88
        fcb     2,0,4,24,0
        fcb     $22
        fdb     $4000
        fcb     2,0,6,24,0
        fcb     $22
        fdb     $422D
        fcb     0,1,8,23,0
        fcb     $22
        fdb     $43EA
        fcb     1,1,8,23,0
        fcb     $22
        fdb     $460A
        fcb     0,1,8,23,0
        fcb     $22
        fdb     $47CD
        fcb     1,1,8,23,0
        fcb     $22
        fdb     $49F2
        fcb     2,0,4,24,0
        fcb     $22
        fdb     $4B81
        fcb     2,0,6,24,0
        fcb     $22
        fdb     $4DA0
        fcb     2,0,4,24,0
        fcb     $22
        fdb     $4F35
        fcb     2,0,6,24,0
        fcb     $22
        fdb     $5156
        fcb     0,9,8,15,0
        fcb     $22
        fdb     $52A2
        fcb     1,9,8,15,0
        fcb     $22
        fdb     $53D3
        fcb     0,9,8,15,0
        fcb     $22
        fdb     $5525
        fcb     0,9,8,15,0
        fcb     $22
        fdb     $5660
        fcb     1,0,8,18,0
        fcb     $22
        fdb     $5793
        fcb     2,0,8,18,0
        fcb     $22
        fdb     $58E4
        fcb     0,0,8,18,0
        fcb     $22
        fdb     $5A19
        fcb     0,0,8,18,0
        fcb     $22
        fdb     $5B72
        fcb     2,0,6,24,0
        fcb     $22
        fdb     $5D3D
        fcb     2,0,8,24,0
        fcb     $23
        fdb     $4000
        fcb     0,0,6,24,0
        fcb     $23
        fdb     $41CB
        fcb     0,0,8,24,0
        fcb     $23
        fdb     $43B9
        fcb     0,20,8,4,0
        fcb     $23
        fdb     $440C
        fcb     0,20,10,4,0
        fcb     $23
        fdb     $4479
        fcb     0,20,8,4,0
        fcb     $23
        fdb     $44CC
        fcb     0,20,10,4,0
        fcb     $23
        fdb     $453C
        fcb     0,0,8,24,0
        fcb     $23
        fdb     $470E
        fcb     1,0,6,24,0
        fcb     $23
        fdb     $4913
        fcb     1,0,8,24,0
        fcb     $23
        fdb     $4AEB
        fcb     2,0,6,24,0
        fcb     $23
        fdb     $4CF0
        fcb     1,0,6,24,0
        fcb     $23
        fdb     $4EB8
        fcb     1,0,6,24,0
        fcb     $23
        fdb     $50B4
        fcb     1,0,6,24,0
        fcb     $23
        fdb     $5282
        fcb     2,0,6,24,0
        fcb     $23
        fdb     $5480
        fcb     0,0,2,2,0
        fcb     $23
        fdb     $5489
        fcb     0,0,4,2,0
        fcb     $23
        fdb     $54B7
        fcb     0,0,2,2,0
        fcb     $23
        fdb     $54C0
        fcb     0,0,4,2,0
        fcb     $23
        fdb     $54EE
        fcb     0,0,6,6,0
        fcb     $23
        fdb     $5571
        fcb     1,0,6,6,0
        fcb     $23
        fdb     $55C5
        fcb     0,0,6,6,0
        fcb     $23
        fdb     $5648
        fcb     1,0,6,6,0

; palettes: RGB at full, fading, black, the lights out; then composite
pals
        fcb     $00,$31,$06,$07,$38,$01,$24,$0B,$35,$10,$28,$3F,$36,$0E,$22,$00
        fcb     $00,$06,$00,$00,$07,$00,$20,$08,$22,$02,$05,$38,$30,$01,$04,$00
        fcb     $00,$00,$00,$00,$00,$00,$04,$01,$04,$00,$00,$07,$06,$00,$00,$00
        fcb     $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        fcb     $00,$00,$00,$00,$00,$00,$04,$01,$35,$10,$28,$3F,$36,$00,$00,$00
        fcb     $00,$25,$15,$10,$20,$0C,$07,$0B,$36,$12,$19,$30,$24,$1B,$16,$00
        fcb     $00,$15,$05,$00,$10,$00,$00,$00,$26,$02,$09,$20,$14,$0B,$06,$00
        fcb     $00,$05,$05,$00,$00,$00,$00,$00,$16,$02,$09,$10,$04,$0B,$06,$00
        fcb     $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        fcb     $00,$00,$00,$00,$00,$00,$00,$00,$36,$12,$19,$30,$24,$00,$00,$00
