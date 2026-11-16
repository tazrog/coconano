; data.asm -- made by build.py: do not edit

FR_K00      equ     0
FR_K01      equ     1
FR_K02      equ     2
FR_K10      equ     3
FR_K11      equ     4
FR_K12      equ     5
FR_K20      equ     6
FR_K21      equ     7
FR_K22      equ     8
FR_K30      equ     9
FR_K31      equ     10
FR_K32      equ     11
FR_SHIP     equ     12
FR_LIFE     equ     13
FR_FLAG     equ     14
SPR_PL   equ     $BE41
SPR_D0   equ     $99E0
SPR_D1   equ     $9E33
SPR_PN  equ     791
SPRLEN  equ     11375
XF_TURN equ     0
XF_ABOOM equ    64
XF_PBOOM equ    68
XFT
        fdb     $0000
        fcb     $02,$08,$FC,$FC
        fdb     $0010
        fcb     $02,$08,$FC,$FC
        fdb     $0020
        fcb     $03,$08,$FC,$FC
        fdb     $0038
        fcb     $03,$08,$FC,$FC
        fdb     $0050
        fcb     $02,$0B,$FC,$FA
        fdb     $0066
        fcb     $02,$0B,$FC,$FA
        fdb     $007C
        fcb     $03,$0B,$FC,$FA
        fdb     $009D
        fcb     $03,$0B,$FC,$FA
        fdb     $00BE
        fcb     $02,$0C,$FC,$F9
        fdb     $00D6
        fcb     $02,$0C,$FC,$F9
        fdb     $00EE
        fcb     $03,$0C,$FC,$F9
        fdb     $0112
        fcb     $03,$0C,$FC,$F9
        fdb     $0136
        fcb     $02,$0E,$FD,$F8
        fdb     $0152
        fcb     $02,$0E,$FD,$F8
        fdb     $016E
        fcb     $02,$0E,$FD,$F8
        fdb     $018A
        fcb     $02,$0E,$FD,$F8
        fdb     $01A6
        fcb     $01,$0E,$FE,$F9
        fdb     $01B4
        fcb     $02,$0E,$FE,$F9
        fdb     $01D0
        fcb     $02,$0E,$FE,$F9
        fdb     $01EC
        fcb     $02,$0E,$FE,$F9
        fdb     $0208
        fcb     $02,$0E,$FD,$FA
        fdb     $0224
        fcb     $02,$0E,$FD,$FA
        fdb     $0240
        fcb     $02,$0E,$FD,$FA
        fdb     $025C
        fcb     $02,$0E,$FD,$FA
        fdb     $0278
        fcb     $02,$0C,$FC,$FB
        fdb     $0290
        fcb     $02,$0C,$FC,$FB
        fdb     $02A8
        fcb     $03,$0C,$FC,$FB
        fdb     $02CC
        fcb     $03,$0C,$FC,$FB
        fdb     $02F0
        fcb     $02,$0B,$FC,$FB
        fdb     $0306
        fcb     $02,$0B,$FC,$FB
        fdb     $031C
        fcb     $03,$0B,$FC,$FB
        fdb     $033D
        fcb     $03,$0B,$FC,$FB
        fdb     $035E
        fcb     $02,$08,$FD,$FC
        fdb     $036E
        fcb     $02,$08,$FD,$FC
        fdb     $037E
        fcb     $03,$08,$FD,$FC
        fdb     $0396
        fcb     $03,$08,$FD,$FC
        fdb     $03AE
        fcb     $02,$0B,$FD,$FB
        fdb     $03C4
        fcb     $02,$0B,$FD,$FB
        fdb     $03DA
        fcb     $03,$0B,$FD,$FB
        fdb     $03FB
        fcb     $03,$0B,$FD,$FB
        fdb     $041C
        fcb     $02,$0C,$FD,$FB
        fdb     $0434
        fcb     $02,$0C,$FD,$FB
        fdb     $044C
        fcb     $03,$0C,$FD,$FB
        fdb     $0470
        fcb     $03,$0C,$FD,$FB
        fdb     $0494
        fcb     $02,$0E,$FE,$FA
        fdb     $04B0
        fcb     $02,$0E,$FE,$FA
        fdb     $04CC
        fcb     $02,$0E,$FE,$FA
        fdb     $04E8
        fcb     $02,$0E,$FE,$FA
        fdb     $0504
        fcb     $01,$0E,$FE,$F9
        fdb     $0512
        fcb     $02,$0E,$FE,$F9
        fdb     $052E
        fcb     $02,$0E,$FE,$F9
        fdb     $054A
        fcb     $02,$0E,$FE,$F9
        fdb     $0566
        fcb     $02,$0E,$FE,$F8
        fdb     $0582
        fcb     $02,$0E,$FE,$F8
        fdb     $059E
        fcb     $02,$0E,$FE,$F8
        fdb     $05BA
        fcb     $02,$0E,$FE,$F8
        fdb     $05D6
        fcb     $02,$0C,$FD,$F9
        fdb     $05EE
        fcb     $02,$0C,$FD,$F9
        fdb     $0606
        fcb     $03,$0C,$FD,$F9
        fdb     $062A
        fcb     $03,$0C,$FD,$F9
        fdb     $064E
        fcb     $02,$0B,$FD,$FA
        fdb     $0664
        fcb     $02,$0B,$FD,$FA
        fdb     $067A
        fcb     $03,$0B,$FD,$FA
        fdb     $069B
        fcb     $03,$0B,$FD,$FA
        fdb     $06BC
        fcb     $02,$07,$FC,$FD
        fdb     $06CA
        fcb     $02,$07,$FC,$FD
        fdb     $06D8
        fcb     $03,$07,$FC,$FD
        fdb     $06ED
        fcb     $03,$07,$FC,$FD
        fdb     $0702
        fcb     $02,$09,$FD,$FC
        fdb     $0714
        fcb     $02,$09,$FD,$FC
        fdb     $0726
        fcb     $02,$09,$FD,$FC
        fdb     $0738
        fcb     $03,$09,$FD,$FC
        fdb     $0753
        fcb     $02,$0B,$FD,$FA
        fdb     $0769
        fcb     $02,$0B,$FD,$FA
        fdb     $077F
        fcb     $02,$0B,$FD,$FA
        fdb     $0795
        fcb     $02,$0B,$FD,$FA
        fdb     $07AB
        fcb     $01,$0D,$FE,$F9
        fdb     $07B8
        fcb     $02,$0D,$FE,$F9
        fdb     $07D2
        fcb     $02,$0D,$FE,$F9
        fdb     $07EC
        fcb     $02,$0D,$FE,$F9
        fdb     $0806
        fcb     $01,$0E,$FE,$F9
        fdb     $0814
        fcb     $02,$0E,$FE,$F9
        fdb     $0830
        fcb     $02,$0E,$FE,$F9
        fdb     $084C
        fcb     $02,$0E,$FE,$F9
        fdb     $0868
        fcb     $01,$0D,$FE,$FA
        fdb     $0875
        fcb     $02,$0D,$FE,$FA
        fdb     $088F
        fcb     $02,$0D,$FE,$FA
        fdb     $08A9
        fcb     $02,$0D,$FE,$FA
        fdb     $08C3
        fcb     $02,$0B,$FD,$FB
        fdb     $08D9
        fcb     $02,$0B,$FD,$FB
        fdb     $08EF
        fcb     $02,$0B,$FD,$FB
        fdb     $0905
        fcb     $02,$0B,$FD,$FB
        fdb     $091B
        fcb     $02,$09,$FD,$FB
        fdb     $092D
        fcb     $02,$09,$FD,$FB
        fdb     $093F
        fcb     $02,$09,$FD,$FB
        fdb     $0951
        fcb     $03,$09,$FD,$FB
        fdb     $096C
        fcb     $02,$07,$FD,$FC
        fdb     $097A
        fcb     $02,$07,$FD,$FC
        fdb     $0988
        fcb     $03,$07,$FD,$FC
        fdb     $099D
        fcb     $03,$07,$FD,$FC
        fdb     $09B2
        fcb     $02,$09,$FD,$FB
        fdb     $09C4
        fcb     $02,$09,$FD,$FB
        fdb     $09D6
        fcb     $02,$09,$FD,$FB
        fdb     $09E8
        fcb     $03,$09,$FD,$FB
        fdb     $0A03
        fcb     $02,$0B,$FE,$FB
        fdb     $0A19
        fcb     $02,$0B,$FE,$FB
        fdb     $0A2F
        fcb     $02,$0B,$FE,$FB
        fdb     $0A45
        fcb     $02,$0B,$FE,$FB
        fdb     $0A5B
        fcb     $01,$0D,$FE,$FA
        fdb     $0A68
        fcb     $02,$0D,$FE,$FA
        fdb     $0A82
        fcb     $02,$0D,$FE,$FA
        fdb     $0A9C
        fcb     $02,$0D,$FE,$FA
        fdb     $0AB6
        fcb     $01,$0E,$FE,$F9
        fdb     $0AC4
        fcb     $02,$0E,$FE,$F9
        fdb     $0AE0
        fcb     $02,$0E,$FE,$F9
        fdb     $0AFC
        fcb     $02,$0E,$FE,$F9
        fdb     $0B18
        fcb     $01,$0D,$FE,$F9
        fdb     $0B25
        fcb     $02,$0D,$FE,$F9
        fdb     $0B3F
        fcb     $02,$0D,$FE,$F9
        fdb     $0B59
        fcb     $02,$0D,$FE,$F9
        fdb     $0B73
        fcb     $02,$0B,$FE,$FA
        fdb     $0B89
        fcb     $02,$0B,$FE,$FA
        fdb     $0B9F
        fcb     $02,$0B,$FE,$FA
        fdb     $0BB5
        fcb     $02,$0B,$FE,$FA
        fdb     $0BCB
        fcb     $02,$09,$FD,$FC
        fdb     $0BDD
        fcb     $02,$09,$FD,$FC
        fdb     $0BEF
        fcb     $02,$09,$FD,$FC
        fdb     $0C01
        fcb     $03,$09,$FD,$FC
        fdb     $0C1C
        fcb     $02,$07,$FC,$FD
        fdb     $0C2A
        fcb     $02,$07,$FC,$FD
        fdb     $0C38
        fcb     $03,$07,$FC,$FD
        fdb     $0C4D
        fcb     $03,$07,$FC,$FD
        fdb     $0C62
        fcb     $02,$09,$FD,$FC
        fdb     $0C74
        fcb     $02,$09,$FD,$FC
        fdb     $0C86
        fcb     $02,$09,$FD,$FC
        fdb     $0C98
        fcb     $03,$09,$FD,$FC
        fdb     $0CB3
        fcb     $02,$0B,$FD,$FA
        fdb     $0CC9
        fcb     $02,$0B,$FD,$FA
        fdb     $0CDF
        fcb     $02,$0B,$FD,$FA
        fdb     $0CF5
        fcb     $02,$0B,$FD,$FA
        fdb     $0D0B
        fcb     $01,$0D,$FE,$F9
        fdb     $0D18
        fcb     $02,$0D,$FE,$F9
        fdb     $0D32
        fcb     $02,$0D,$FE,$F9
        fdb     $0D4C
        fcb     $02,$0D,$FE,$F9
        fdb     $0D66
        fcb     $01,$0E,$FE,$F9
        fdb     $0D74
        fcb     $02,$0E,$FE,$F9
        fdb     $0D90
        fcb     $02,$0E,$FE,$F9
        fdb     $0DAC
        fcb     $02,$0E,$FE,$F9
        fdb     $0DC8
        fcb     $01,$0D,$FE,$FA
        fdb     $0DD5
        fcb     $02,$0D,$FE,$FA
        fdb     $0DEF
        fcb     $02,$0D,$FE,$FA
        fdb     $0E09
        fcb     $02,$0D,$FE,$FA
        fdb     $0E23
        fcb     $02,$0B,$FD,$FB
        fdb     $0E39
        fcb     $02,$0B,$FD,$FB
        fdb     $0E4F
        fcb     $02,$0B,$FD,$FB
        fdb     $0E65
        fcb     $02,$0B,$FD,$FB
        fdb     $0E7B
        fcb     $02,$09,$FD,$FB
        fdb     $0E8D
        fcb     $02,$09,$FD,$FB
        fdb     $0E9F
        fcb     $02,$09,$FD,$FB
        fdb     $0EB1
        fcb     $03,$09,$FD,$FB
        fdb     $0ECC
        fcb     $02,$07,$FD,$FC
        fdb     $0EDA
        fcb     $02,$07,$FD,$FC
        fdb     $0EE8
        fcb     $03,$07,$FD,$FC
        fdb     $0EFD
        fcb     $03,$07,$FD,$FC
        fdb     $0F12
        fcb     $02,$09,$FD,$FB
        fdb     $0F24
        fcb     $02,$09,$FD,$FB
        fdb     $0F36
        fcb     $02,$09,$FD,$FB
        fdb     $0F48
        fcb     $03,$09,$FD,$FB
        fdb     $0F63
        fcb     $02,$0B,$FE,$FB
        fdb     $0F79
        fcb     $02,$0B,$FE,$FB
        fdb     $0F8F
        fcb     $02,$0B,$FE,$FB
        fdb     $0FA5
        fcb     $02,$0B,$FE,$FB
        fdb     $0FBB
        fcb     $01,$0D,$FE,$FA
        fdb     $0FC8
        fcb     $02,$0D,$FE,$FA
        fdb     $0FE2
        fcb     $02,$0D,$FE,$FA
        fdb     $0FFC
        fcb     $02,$0D,$FE,$FA
        fdb     $1016
        fcb     $01,$0E,$FE,$F9
        fdb     $1024
        fcb     $02,$0E,$FE,$F9
        fdb     $1040
        fcb     $02,$0E,$FE,$F9
        fdb     $105C
        fcb     $02,$0E,$FE,$F9
        fdb     $1078
        fcb     $01,$0D,$FE,$F9
        fdb     $1085
        fcb     $02,$0D,$FE,$F9
        fdb     $109F
        fcb     $02,$0D,$FE,$F9
        fdb     $10B9
        fcb     $02,$0D,$FE,$F9
        fdb     $10D3
        fcb     $02,$0B,$FE,$FA
        fdb     $10E9
        fcb     $02,$0B,$FE,$FA
        fdb     $10FF
        fcb     $02,$0B,$FE,$FA
        fdb     $1115
        fcb     $02,$0B,$FE,$FA
        fdb     $112B
        fcb     $02,$09,$FD,$FC
        fdb     $113D
        fcb     $02,$09,$FD,$FC
        fdb     $114F
        fcb     $02,$09,$FD,$FC
        fdb     $1161
        fcb     $03,$09,$FD,$FC
        fdb     $117C
        fcb     $02,$07,$FC,$FD
        fdb     $118A
        fcb     $02,$07,$FC,$FD
        fdb     $1198
        fcb     $03,$07,$FC,$FD
        fdb     $11AD
        fcb     $03,$07,$FC,$FD
        fdb     $11C2
        fcb     $02,$09,$FD,$FC
        fdb     $11D4
        fcb     $02,$09,$FD,$FC
        fdb     $11E6
        fcb     $02,$09,$FD,$FC
        fdb     $11F8
        fcb     $03,$09,$FD,$FC
        fdb     $1213
        fcb     $02,$0B,$FD,$FA
        fdb     $1229
        fcb     $02,$0B,$FD,$FA
        fdb     $123F
        fcb     $02,$0B,$FD,$FA
        fdb     $1255
        fcb     $02,$0B,$FD,$FA
        fdb     $126B
        fcb     $01,$0D,$FE,$F9
        fdb     $1278
        fcb     $02,$0D,$FE,$F9
        fdb     $1292
        fcb     $02,$0D,$FE,$F9
        fdb     $12AC
        fcb     $02,$0D,$FE,$F9
        fdb     $12C6
        fcb     $01,$0E,$FE,$F9
        fdb     $12D4
        fcb     $02,$0E,$FE,$F9
        fdb     $12F0
        fcb     $02,$0E,$FE,$F9
        fdb     $130C
        fcb     $02,$0E,$FE,$F9
        fdb     $1328
        fcb     $01,$0D,$FE,$FA
        fdb     $1335
        fcb     $02,$0D,$FE,$FA
        fdb     $134F
        fcb     $02,$0D,$FE,$FA
        fdb     $1369
        fcb     $02,$0D,$FE,$FA
        fdb     $1383
        fcb     $02,$0B,$FD,$FB
        fdb     $1399
        fcb     $02,$0B,$FD,$FB
        fdb     $13AF
        fcb     $02,$0B,$FD,$FB
        fdb     $13C5
        fcb     $02,$0B,$FD,$FB
        fdb     $13DB
        fcb     $02,$09,$FD,$FB
        fdb     $13ED
        fcb     $02,$09,$FD,$FB
        fdb     $13FF
        fcb     $02,$09,$FD,$FB
        fdb     $1411
        fcb     $03,$09,$FD,$FB
        fdb     $142C
        fcb     $02,$07,$FD,$FC
        fdb     $143A
        fcb     $02,$07,$FD,$FC
        fdb     $1448
        fcb     $03,$07,$FD,$FC
        fdb     $145D
        fcb     $03,$07,$FD,$FC
        fdb     $1472
        fcb     $02,$09,$FD,$FB
        fdb     $1484
        fcb     $02,$09,$FD,$FB
        fdb     $1496
        fcb     $02,$09,$FD,$FB
        fdb     $14A8
        fcb     $03,$09,$FD,$FB
        fdb     $14C3
        fcb     $02,$0B,$FE,$FB
        fdb     $14D9
        fcb     $02,$0B,$FE,$FB
        fdb     $14EF
        fcb     $02,$0B,$FE,$FB
        fdb     $1505
        fcb     $02,$0B,$FE,$FB
        fdb     $151B
        fcb     $01,$0D,$FE,$FA
        fdb     $1528
        fcb     $02,$0D,$FE,$FA
        fdb     $1542
        fcb     $02,$0D,$FE,$FA
        fdb     $155C
        fcb     $02,$0D,$FE,$FA
        fdb     $1576
        fcb     $01,$0E,$FE,$F9
        fdb     $1584
        fcb     $02,$0E,$FE,$F9
        fdb     $15A0
        fcb     $02,$0E,$FE,$F9
        fdb     $15BC
        fcb     $02,$0E,$FE,$F9
        fdb     $15D8
        fcb     $01,$0D,$FE,$F9
        fdb     $15E5
        fcb     $02,$0D,$FE,$F9
        fdb     $15FF
        fcb     $02,$0D,$FE,$F9
        fdb     $1619
        fcb     $02,$0D,$FE,$F9
        fdb     $1633
        fcb     $02,$0B,$FE,$FA
        fdb     $1649
        fcb     $02,$0B,$FE,$FA
        fdb     $165F
        fcb     $02,$0B,$FE,$FA
        fdb     $1675
        fcb     $02,$0B,$FE,$FA
        fdb     $168B
        fcb     $02,$09,$FD,$FC
        fdb     $169D
        fcb     $02,$09,$FD,$FC
        fdb     $16AF
        fcb     $02,$09,$FD,$FC
        fdb     $16C1
        fcb     $03,$09,$FD,$FC
        fdb     $16DC
        fcb     $03,$08,$FC,$FC
        fdb     $16F4
        fcb     $03,$08,$FC,$FC
        fdb     $170C
        fcb     $03,$08,$FC,$FC
        fdb     $1724
        fcb     $03,$08,$FC,$FC
        fdb     $173C
        fcb     $03,$08,$FC,$FC
        fdb     $1754
        fcb     $03,$08,$FC,$FC
        fdb     $176C
        fcb     $03,$08,$FC,$FC
        fdb     $1784
        fcb     $03,$08,$FC,$FC
        fdb     $179C
        fcb     $03,$08,$FC,$FC
        fdb     $17B4
        fcb     $03,$08,$FC,$FC
        fdb     $17CC
        fcb     $03,$08,$FC,$FC
        fdb     $17E4
        fcb     $03,$08,$FC,$FC
        fdb     $17FC
        fcb     $03,$08,$FC,$FC
        fdb     $1814
        fcb     $03,$08,$FC,$FC
        fdb     $182C
        fcb     $03,$08,$FC,$FC
        fdb     $1844
        fcb     $03,$08,$FC,$FC
        fdb     $185C
        fcb     $03,$08,$FB,$FC
        fdb     $1874
        fcb     $03,$08,$FB,$FC
        fdb     $188C
        fcb     $04,$08,$FB,$FC
        fdb     $18AC
        fcb     $04,$08,$FB,$FC
        fdb     $18CC
        fcb     $03,$08,$FB,$FC
        fdb     $18E4
        fcb     $03,$08,$FB,$FC
        fdb     $18FC
        fcb     $04,$08,$FB,$FC
        fdb     $191C
        fcb     $04,$08,$FB,$FC
        fdb     $193C
        fcb     $03,$08,$FB,$FC
        fdb     $1954
        fcb     $03,$08,$FB,$FC
        fdb     $196C
        fcb     $04,$08,$FB,$FC
        fdb     $198C
        fcb     $04,$08,$FB,$FC
        fdb     $19AC
        fcb     $03,$08,$FB,$FC
        fdb     $19C4
        fcb     $03,$08,$FB,$FC
        fdb     $19DC
        fcb     $04,$08,$FB,$FC
        fdb     $19FC
        fcb     $04,$08,$FB,$FC
FLAYOUT
        fcb     $00,$00,$00,$01,$00,$00,$01,$00,$00,$00,$00,$00,$02,$02,$02,$02
        fcb     $02,$02,$00,$00,$00,$03,$03,$03,$03,$03,$03,$03,$03,$00,$04,$04
        fcb     $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
        fcb     $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
SCCON
        fcb     $00,$00,$60
        fcb     $00,$00,$50
        fcb     $00,$00,$40
        fcb     $00,$00,$30
SCDIV
        fcb     $00,$01,$50
        fcb     $00,$01,$00
        fcb     $00,$00,$80
        fcb     $00,$00,$60
FLAGPT
        fcb     $00,$01,$50
        fcb     $00,$02,$00
        fcb     $00,$03,$00
        fcb     $00,$08,$00
ROSTER
        fcb     FR_K01
        fdb     r_a0,r_b0
        fcb     FR_K11
        fdb     r_a1,r_b1
        fcb     FR_K21
        fdb     r_a2,r_b2
        fcb     FR_K31
        fdb     r_a3,r_b3
        fcb     $FF
r_a0
        fcb     $21,$1B,$FF
r_b0
        fcb     $1C,$20,$1B,$FF
r_a1
        fcb     $20,$1B,$FF
r_b1
        fcb     $1C,$1B,$1B,$FF
r_a2
        fcb     $1F,$1B,$FF
r_b2
        fcb     $23,$1B,$FF
r_a3
        fcb     $1E,$1B,$FF
r_b3
        fcb     $21,$1B,$FF
p_0
        fcb     $1C,$20,$1B,$FF
p_1
        fcb     $1D,$1B,$1B,$FF
p_2
        fcb     $1E,$1B,$1B,$FF
p_3
        fcb     $23,$1B,$1B,$FF
PTSTR   fdb     p_0,p_1,p_2,p_3
s_title
        fcb     $13,$17,$01,$12,$0D,$FF
s_sub
        fcb     $0D,$09,$13,$13,$09,$0F,$0E,$28,$00,$04,$05,$13,$14,$12,$0F,$19
        fcb     $00,$14,$08,$05,$00,$13,$17,$01,$12,$0D,$FF
s_table
        fcb     $27,$00,$13,$03,$0F,$12,$05,$00,$01,$04,$16,$01,$0E,$03,$05,$00
        fcb     $14,$01,$02,$0C,$05,$00,$27,$FF
s_convoy
        fcb     $03,$0F,$0E,$16,$0F,$19,$00,$00,$03,$08,$01,$12,$07,$05,$12,$FF
s_press
        fcb     $06,$09,$12,$05,$00,$0F,$12,$00,$13,$10,$01,$03,$05,$00,$14,$0F
        fcb     $00,$13,$14,$01,$12,$14,$FF
s_keys1
        fcb     $01,$12,$12,$0F,$17,$13,$2B,$13,$14,$09,$03,$0B,$00,$0D,$0F,$16
        fcb     $05,$25,$00,$13,$10,$01,$03,$05,$00,$06,$09,$12,$05,$13,$FF
s_swap
        fcb     $03,$28,$00,$13,$17,$01,$10,$00,$02,$0C,$15,$05,$00,$01,$0E,$04
        fcb     $00,$0F,$12,$01,$0E,$07,$05,$FF
s_copy
        fcb     $01,$00,$03,$0F,$03,$0F,$1D,$00,$0E,$01,$0E,$0F,$00,$07,$01,$0D
        fcb     $05,$25,$00,$00,$16,$05,$12,$13,$09,$0F,$0E,$00,$1C,$FF
s_bonus
        fcb     $02,$0F,$0E,$15,$13,$00,$13,$08,$09,$10,$00,$06,$0F,$12,$00,$22
        fcb     $1B,$1B,$1B,$00,$10,$14,$13,$FF
s_hof
        fcb     $08,$01,$0C,$0C,$00,$0F,$06,$00,$06,$01,$0D,$05,$FF
s_p1
        fcb     $10,$0C,$01,$19,$05,$12,$00,$0F,$0E,$05,$FF
s_ready
        fcb     $12,$05,$01,$04,$19,$FF
s_over
        fcb     $07,$01,$0D,$05,$00,$0F,$16,$05,$12,$FF
s_1up
        fcb     $1C,$15,$10,$FF
s_high
        fcb     $08,$09,$07,$08,$00,$13,$03,$0F,$12,$05,$FF
s_qual
        fcb     $19,$0F,$15,$12,$00,$13,$03,$0F,$12,$05,$00,$08,$01,$13,$00,$05
        fcb     $01,$12,$0E,$05,$04,$00,$01,$00,$10,$0C,$01,$03,$05,$FF
s_hofl
        fcb     $09,$0E,$00,$14,$08,$05,$00,$08,$01,$0C,$0C,$00,$0F,$06,$00,$06
        fcb     $01,$0D,$05,$FF
s_enter
        fcb     $05,$0E,$14,$05,$12,$00,$19,$0F,$15,$12,$00,$09,$0E,$09,$14,$09
        fcb     $01,$0C,$13,$FF
s_ihelp1
        fcb     $15,$10,$00,$01,$0E,$04,$00,$04,$0F,$17,$0E,$00,$03,$08,$01,$0E
        fcb     $07,$05,$00,$14,$08,$05,$00,$0C,$05,$14,$14,$05,$12,$FF
s_ihelp2
        fcb     $06,$09,$12,$05,$00,$0F,$12,$00,$13,$10,$01,$03,$05,$00,$14,$01
        fcb     $0B,$05,$13,$00,$09,$14,$FF
SMALLC
        fcb     $00,$00,$00,$00,$00,$30,$CC,$FC,$CC,$CC,$F0,$CC,$F0,$CC,$F0,$3C
        fcb     $C0,$C0,$C0,$3C,$F0,$CC,$CC,$CC,$F0,$FC,$C0,$F0,$C0,$FC,$FC,$C0
        fcb     $F0,$C0,$C0,$3C,$C0,$CC,$CC,$3C,$CC,$CC,$FC,$CC,$CC,$FC,$30,$30
        fcb     $30,$FC,$0C,$0C,$0C,$CC,$30,$CC,$CC,$F0,$CC,$CC,$C0,$C0,$C0,$C0
        fcb     $FC,$CC,$FC,$FC,$CC,$CC,$F0,$CC,$CC,$CC,$CC,$30,$CC,$CC,$CC,$30
        fcb     $F0,$CC,$F0,$C0,$C0,$30,$CC,$CC,$F0,$3C,$F0,$CC,$F0,$CC,$CC,$3C
        fcb     $C0,$30,$0C,$F0,$FC,$30,$30,$30,$30,$CC,$CC,$CC,$CC,$FC,$CC,$CC
        fcb     $CC,$CC,$30,$CC,$CC,$FC,$FC,$CC,$CC,$CC,$30,$CC,$CC,$CC,$CC,$30
        fcb     $30,$30,$FC,$0C,$30,$C0,$FC,$FC,$CC,$CC,$CC,$FC,$30,$F0,$30,$30
        fcb     $FC,$F0,$0C,$30,$C0,$FC,$F0,$0C,$30,$0C,$F0,$CC,$CC,$FC,$0C,$0C
        fcb     $FC,$C0,$F0,$0C,$F0,$3C,$C0,$FC,$CC,$FC,$FC,$0C,$30,$30,$30,$FC
        fcb     $CC,$FC,$CC,$FC,$FC,$CC,$FC,$0C,$F0,$00,$00,$00,$00,$30,$00,$00
        fcb     $00,$30,$C0,$00,$00,$FC,$00,$00,$00,$30,$00,$30,$00,$30,$C0,$C0
        fcb     $C0,$30,$30,$0C,$0C,$0C,$30,$0C,$0C,$30,$C0,$C0,$30,$30,$30,$00
        fcb     $30
BIGC
        fcb     $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$3F,$00
        fcb     $C0,$C0,$C0,$C0,$FF,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$FF,$00,$C0,$C0
        fcb     $C0,$C0,$FF,$00,$C0,$C0,$C0,$C0,$FF,$00,$3F,$00,$C0,$C0,$C0,$00
        fcb     $C0,$00,$C0,$00,$C0,$C0,$3F,$00,$FF,$00,$C0,$C0,$C0,$C0,$C0,$C0
        fcb     $C0,$C0,$C0,$C0,$FF,$00,$FF,$C0,$C0,$00,$C0,$00,$FF,$00,$C0,$00
        fcb     $C0,$00,$FF,$C0,$FF,$C0,$C0,$00,$C0,$00,$FF,$00,$C0,$00,$C0,$00
        fcb     $C0,$00,$3F,$00,$C0,$C0,$C0,$00,$CF,$C0,$C0,$C0,$C0,$C0,$3F,$C0
        fcb     $C0,$C0,$C0,$C0,$C0,$C0,$FF,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$3F,$00
        fcb     $0C,$00,$0C,$00,$0C,$00,$0C,$00,$0C,$00,$3F,$00,$0F,$C0,$03,$00
        fcb     $03,$00,$03,$00,$03,$00,$C3,$00,$3C,$00,$C0,$C0,$C3,$00,$CC,$00
        fcb     $F0,$00,$CC,$00,$C3,$00,$C0,$C0,$C0,$00,$C0,$00,$C0,$00,$C0,$00
        fcb     $C0,$00,$C0,$00,$FF,$C0,$C0,$C0,$F3,$C0,$CC,$C0,$CC,$C0,$C0,$C0
        fcb     $C0,$C0,$C0,$C0,$C0,$C0,$F0,$C0,$CC,$C0,$C3,$C0,$C0,$C0,$C0,$C0
        fcb     $C0,$C0,$3F,$00,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$3F,$00
        fcb     $FF,$00,$C0,$C0,$C0,$C0,$FF,$00,$C0,$00,$C0,$00,$C0,$00,$3F,$00
        fcb     $C0,$C0,$C0,$C0,$C0,$C0,$CC,$C0,$C3,$00,$3C,$C0,$FF,$00,$C0,$C0
        fcb     $C0,$C0,$FF,$00,$CC,$00,$C3,$00,$C0,$C0,$3F,$C0,$C0,$00,$C0,$00
        fcb     $3F,$00,$00,$C0,$00,$C0,$FF,$00,$FF,$C0,$0C,$00,$0C,$00,$0C,$00
        fcb     $0C,$00,$0C,$00,$0C,$00,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0
        fcb     $C0,$C0,$3F,$00,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$33,$00
        fcb     $0C,$00,$C0,$C0,$C0,$C0,$C0,$C0,$CC,$C0,$CC,$C0,$CC,$C0,$33,$00
        fcb     $C0,$C0,$C0,$C0,$33,$00,$0C,$00,$33,$00,$C0,$C0,$C0,$C0,$C0,$C0
        fcb     $C0,$C0,$33,$00,$0C,$00,$0C,$00,$0C,$00,$0C,$00,$FF,$C0,$00,$C0
        fcb     $03,$00,$0C,$00,$30,$00,$C0,$00,$FF,$C0,$3F,$00,$C0,$C0,$C3,$C0
        fcb     $CC,$C0,$F0,$C0,$C0,$C0,$3F,$00,$0C,$00,$3C,$00,$0C,$00,$0C,$00
        fcb     $0C,$00,$0C,$00,$3F,$00,$3F,$00,$C0,$C0,$00,$C0,$03,$00,$0C,$00
        fcb     $30,$00,$FF,$C0,$FF,$00,$00,$C0,$00,$C0,$3F,$00,$00,$C0,$00,$C0
        fcb     $FF,$00,$03,$00,$0F,$00,$33,$00,$C3,$00,$FF,$C0,$03,$00,$03,$00
        fcb     $FF,$C0,$C0,$00,$FF,$00,$00,$C0,$00,$C0,$C0,$C0,$3F,$00,$3F,$00
        fcb     $C0,$00,$C0,$00,$FF,$00,$C0,$C0,$C0,$C0,$3F,$00,$FF,$C0,$00,$C0
        fcb     $03,$00,$0C,$00,$30,$00,$30,$00,$30,$00,$3F,$00,$C0,$C0,$C0,$C0
        fcb     $3F,$00,$C0,$C0,$C0,$C0,$3F,$00,$3F,$00,$C0,$C0,$C0,$C0,$3F,$C0
        fcb     $00,$C0,$00,$C0,$3F,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        fcb     $00,$00,$0C,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$0C,$00
        fcb     $30,$00,$00,$00,$00,$00,$00,$00,$3F,$00,$00,$00,$00,$00,$00,$00
        fcb     $00,$00,$0C,$00,$00,$00,$00,$00,$00,$00,$0C,$00,$00,$00,$03,$00
        fcb     $0C,$00,$30,$00,$30,$00,$30,$00,$0C,$00,$03,$00,$30,$00,$0C,$00
        fcb     $03,$00,$03,$00,$03,$00,$0C,$00,$30,$00,$00,$C0,$03,$00,$03,$00
        fcb     $0C,$00,$30,$00,$30,$00,$C0,$00,$0C,$00,$0C,$00,$0C,$00,$0C,$00
        fcb     $0C,$00,$00,$00,$0C,$00
C_0     equ     27
PIXM    fcb     $C0,$30,$0C,$03
ROW32
        fdb     $0000,$0020,$0040,$0060,$0080,$00A0,$00C0,$00E0
        fdb     $0100,$0120,$0140,$0160,$0180,$01A0,$01C0,$01E0
        fdb     $0200,$0220,$0240,$0260,$0280,$02A0,$02C0,$02E0
        fdb     $0300,$0320,$0340,$0360,$0380,$03A0,$03C0,$03E0
        fdb     $0400,$0420,$0440,$0460,$0480,$04A0,$04C0,$04E0
        fdb     $0500,$0520,$0540,$0560,$0580,$05A0,$05C0,$05E0
        fdb     $0600,$0620,$0640,$0660,$0680,$06A0,$06C0,$06E0
        fdb     $0700,$0720,$0740,$0760,$0780,$07A0,$07C0,$07E0
        fdb     $0800,$0820,$0840,$0860,$0880,$08A0,$08C0,$08E0
        fdb     $0900,$0920,$0940,$0960,$0980,$09A0,$09C0,$09E0
        fdb     $0A00,$0A20,$0A40,$0A60,$0A80,$0AA0,$0AC0,$0AE0
        fdb     $0B00,$0B20,$0B40,$0B60,$0B80,$0BA0,$0BC0,$0BE0
        fdb     $0C00,$0C20,$0C40,$0C60,$0C80,$0CA0,$0CC0,$0CE0
        fdb     $0D00,$0D20,$0D40,$0D60,$0D80,$0DA0,$0DC0,$0DE0
        fdb     $0E00,$0E20,$0E40,$0E60,$0E80,$0EA0,$0EC0,$0EE0
        fdb     $0F00,$0F20,$0F40,$0F60,$0F80,$0FA0,$0FC0,$0FE0
        fdb     $1000,$1020,$1040,$1060,$1080,$10A0,$10C0,$10E0
        fdb     $1100,$1120,$1140,$1160,$1180,$11A0,$11C0,$11E0
        fdb     $1200,$1220,$1240,$1260,$1280,$12A0,$12C0,$12E0
        fdb     $1300,$1320,$1340,$1360,$1380,$13A0,$13C0,$13E0
        fdb     $1400,$1420,$1440,$1460,$1480,$14A0,$14C0,$14E0
        fdb     $1500,$1520,$1540,$1560,$1580,$15A0,$15C0,$15E0
        fdb     $1600,$1620,$1640,$1660,$1680,$16A0,$16C0,$16E0
        fdb     $1700,$1720,$1740,$1760,$1780,$17A0,$17C0,$17E0
        fdb     $1800,$1820,$1840,$1860,$1880,$18A0,$18C0,$18E0
        fdb     $1900,$1920,$1940,$1960,$1980,$19A0,$19C0,$19E0
        fdb     $1A00,$1A20,$1A40,$1A60,$1A80,$1AA0,$1AC0,$1AE0
        fdb     $1B00,$1B20,$1B40,$1B60,$1B80,$1BA0,$1BC0,$1BE0
        fdb     $1C00,$1C20,$1C40,$1C60,$1C80,$1CA0,$1CC0,$1CE0
        fdb     $1D00,$1D20,$1D40,$1D60,$1D80,$1DA0,$1DC0,$1DE0
        fdb     $1E00,$1E20,$1E40,$1E60,$1E80,$1EA0,$1EC0,$1EE0
        fdb     $1F00,$1F20,$1F40,$1F60,$1F80,$1FA0,$1FC0,$1FE0
SIN8
        fcb     $00,$03,$06,$09,$0C,$10,$13,$16,$19,$1C,$1F,$22,$25,$28,$2B,$2E
        fcb     $31,$33,$36,$39,$3C,$3F,$41,$44,$47,$49,$4C,$4E,$51,$53,$55,$58
        fcb     $5A,$5C,$5E,$60,$62,$64,$66,$68,$6A,$6B,$6D,$6F,$70,$71,$73,$74
        fcb     $75,$76,$78,$79,$7A,$7A,$7B,$7C,$7D,$7D,$7E,$7E,$7E,$7F,$7F,$7F
        fcb     $7F,$7F,$7F,$7F,$7E,$7E,$7E,$7D,$7D,$7C,$7B,$7A,$7A,$79,$78,$76
        fcb     $75,$74,$73,$71,$70,$6F,$6D,$6B,$6A,$68,$66,$64,$62,$60,$5E,$5C
        fcb     $5A,$58,$55,$53,$51,$4E,$4C,$49,$47,$44,$41,$3F,$3C,$39,$36,$33
        fcb     $31,$2E,$2B,$28,$25,$22,$1F,$1C,$19,$16,$13,$10,$0C,$09,$06,$03
        fcb     $00,$FD,$FA,$F7,$F4,$F0,$ED,$EA,$E7,$E4,$E1,$DE,$DB,$D8,$D5,$D2
        fcb     $CF,$CD,$CA,$C7,$C4,$C1,$BF,$BC,$B9,$B7,$B4,$B2,$AF,$AD,$AB,$A8
        fcb     $A6,$A4,$A2,$A0,$9E,$9C,$9A,$98,$96,$95,$93,$91,$90,$8F,$8D,$8C
        fcb     $8B,$8A,$88,$87,$86,$86,$85,$84,$83,$83,$82,$82,$82,$81,$81,$81
        fcb     $81,$81,$81,$81,$82,$82,$82,$83,$83,$84,$85,$86,$86,$87,$88,$8A
        fcb     $8B,$8C,$8D,$8F,$90,$91,$93,$95,$96,$98,$9A,$9C,$9E,$A0,$A2,$A4
        fcb     $A6,$A8,$AB,$AD,$AF,$B2,$B4,$B7,$B9,$BC,$BF,$C1,$C4,$C7,$CA,$CD
        fcb     $CF,$D2,$D5,$D8,$DB,$DE,$E1,$E4,$E7,$EA,$ED,$F0,$F4,$F7,$FA,$FD
STARS
        fcb     $16,$87,$01,$00,$00,$00,$17,$5E,$00,$00,$00,$00,$46,$38,$02,$02
        fcb     $00,$00,$32,$8E,$02,$02,$00,$00,$44,$90,$02,$01,$00,$00,$0D,$42
        fcb     $02,$01,$00,$00,$0C,$27,$02,$02,$00,$00,$42,$62,$02,$01,$00,$00
        fcb     $74,$82,$01,$00,$00,$00,$3A,$21,$01,$01,$00,$00,$46,$22,$01,$03
        fcb     $00,$00,$02,$7C,$02,$00,$00,$00,$7D,$97,$02,$02,$00,$00,$1D,$03
        fcb     $01,$00,$00,$00,$01,$A0,$01,$03,$00,$00,$10,$9B,$00,$01,$00,$00
        fcb     $5A,$67,$01,$03,$00,$00,$13,$40,$02,$01,$00,$00,$06,$6C,$02,$01
        fcb     $00,$00,$06,$22,$02,$02,$00,$00,$1F,$4D,$00,$03,$00,$00,$27,$09
        fcb     $02,$03,$00,$00,$1B,$0C,$02,$03,$00,$00,$2B,$A2,$02,$01,$00,$00
        fcb     $4B,$5A,$01,$00,$00,$00,$4F,$03,$01,$00,$00,$00,$50,$0A,$02,$01
        fcb     $00,$00,$10,$51,$01,$02,$00,$00,$3A,$1F,$01,$01,$00,$00,$7B,$9B
        fcb     $00,$00,$00,$00,$26,$46,$02,$01,$00,$00,$27,$1A,$01,$00,$00,$00
        fcb     $43,$A6,$02,$00,$00,$00,$21,$6C,$00,$03,$00,$00,$2D,$55,$00,$03
        fcb     $00,$00,$3E,$2C,$00,$01,$00,$00,$22,$71,$00,$00,$00,$00,$02,$2A
        fcb     $02,$01,$00,$00,$0C,$5B,$02,$02,$00,$00,$22,$59,$02,$01,$00,$00
NSTAR   equ     40
SWAPTAB
        fcb     $00,$02,$01,$03,$08,$0A,$09,$0B,$04,$06,$05,$07,$0C,$0E,$0D,$0F
        fcb     $20,$22,$21,$23,$28,$2A,$29,$2B,$24,$26,$25,$27,$2C,$2E,$2D,$2F
        fcb     $10,$12,$11,$13,$18,$1A,$19,$1B,$14,$16,$15,$17,$1C,$1E,$1D,$1F
        fcb     $30,$32,$31,$33,$38,$3A,$39,$3B,$34,$36,$35,$37,$3C,$3E,$3D,$3F
        fcb     $80,$82,$81,$83,$88,$8A,$89,$8B,$84,$86,$85,$87,$8C,$8E,$8D,$8F
        fcb     $A0,$A2,$A1,$A3,$A8,$AA,$A9,$AB,$A4,$A6,$A5,$A7,$AC,$AE,$AD,$AF
        fcb     $90,$92,$91,$93,$98,$9A,$99,$9B,$94,$96,$95,$97,$9C,$9E,$9D,$9F
        fcb     $B0,$B2,$B1,$B3,$B8,$BA,$B9,$BB,$B4,$B6,$B5,$B7,$BC,$BE,$BD,$BF
        fcb     $40,$42,$41,$43,$48,$4A,$49,$4B,$44,$46,$45,$47,$4C,$4E,$4D,$4F
        fcb     $60,$62,$61,$63,$68,$6A,$69,$6B,$64,$66,$65,$67,$6C,$6E,$6D,$6F
        fcb     $50,$52,$51,$53,$58,$5A,$59,$5B,$54,$56,$55,$57,$5C,$5E,$5D,$5F
        fcb     $70,$72,$71,$73,$78,$7A,$79,$7B,$74,$76,$75,$77,$7C,$7E,$7D,$7F
        fcb     $C0,$C2,$C1,$C3,$C8,$CA,$C9,$CB,$C4,$C6,$C5,$C7,$CC,$CE,$CD,$CF
        fcb     $E0,$E2,$E1,$E3,$E8,$EA,$E9,$EB,$E4,$E6,$E5,$E7,$EC,$EE,$ED,$EF
        fcb     $D0,$D2,$D1,$D3,$D8,$DA,$D9,$DB,$D4,$D6,$D5,$D7,$DC,$DE,$DD,$DF
        fcb     $F0,$F2,$F1,$F3,$F8,$FA,$F9,$FB,$F4,$F6,$F5,$F7,$FC,$FE,$FD,$FF
DHIB
        fcb     $FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC
        fcb     $F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8
        fcb     $F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0
        fcb     $E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4,$E4
        fcb     $D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4,$D4
        fcb     $C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0,$C0
        fcb     $A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0,$A0
        fcb     $80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80
        fcb     $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        fcb     $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
        fcb     $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
        fcb     $10,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10,$10
        fcb     $1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C,$1C
        fcb     $2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C,$2C
        fcb     $40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40,$40
        fcb     $60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60,$60
DHI     equ     DHIB+128
DLOB
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
        fcb     $00,$04,$08,$10,$1C,$2C,$40,$60,$FC,$F8,$F0,$E4,$D4,$C0,$A0,$80
DLO     equ     DLOB+128
HSTAB
        fcb     $01,$00,$00,$13,$17,$0D
        fcb     $00,$86,$50,$0E,$01,$0E
        fcb     $00,$73,$00,$03,$0F,$03
        fcb     $00,$61,$20,$04,$12,$16
        fcb     $00,$50,$40,$06,$0C,$07
        fcb     $00,$41,$80,$05,$13,$03
        fcb     $00,$32,$60,$08,$12,$0E
        fcb     $00,$24,$10,$05,$0D,$13
        fcb     $00,$15,$80,$04,$12,$0E
        fcb     $00,$09,$00,$03,$16,$19
hs_trk  fcb     0               ; the hall of fame on the disk: where
hs_sec  fcb     0
hs_drv  fcb     0
hs_err  fcb     0
HUMP    equ     $C600
HUMLEN  equ     2048
THROB1
        fcb     $C6,$C7,$C8,$C9,$C9,$C8,$C7,$C6,$C6,$C6
THROB1L equ     10
THROB2
        fcb     $CA,$CC,$CD,$CD,$CB,$CA,$CA,$CA
THROB2L equ     8
SNDTAB
SN_SHOT   equ     1
        fcb     $00,$00,$00
        fdb     $089B
        fcb     5,0,0
SN_DIVE   equ     2
        fcb     $00,$11,$36
        fdb     $2669
        fcb     3,0,0
SN_HIT    equ     3
        fcb     $00,$5E,$08
        fdb     $0A73
        fcb     6,0,0
SN_FLAG   equ     4
        fcb     $00,$72,$EE
        fdb     $170D
        fcb     7,0,0
SN_DIE    equ     5
        fcb     $00,$A1,$08
        fdb     $3A63
        fcb     10,0,0
SN_EXTRA  equ     6
        fcb     $01,$15,$CE
        fdb     $1BA9
        fcb     9,0,0
SN_START  equ     7
        fcb     $01,$4D,$20
        fdb     $51DD
        fcb     9,0,0
SN_CLEAR  equ     8
        fcb     $01,$F0,$DA
        fdb     $1183
        fcb     9,0,0
