; data.asm -- made by build.py: do not edit

SP_HERO_STAND     equ $C0000
SP_HERO_WALK1     equ $C0180
SP_HERO_WALK2     equ $C0300
SP_HERO_WALK3     equ $C0480
SP_HERO_JUMP      equ $C0600
SP_HERO_SKID      equ $C0780
SP_HERO_STAND_L   equ $C0900
SP_HERO_WALK1_L   equ $C0A80
SP_HERO_WALK2_L   equ $C0C00
SP_HERO_WALK3_L   equ $C0D80
SP_HERO_JUMP_L    equ $C0F00
SP_HERO_SKID_L    equ $C1080
SP_HERO_DEAD      equ $C1200
SP_BIG_STAND      equ $C1380
SP_BIG_WALK1      equ $C1680
SP_BIG_WALK2      equ $C1980
SP_BIG_WALK3      equ $C1C80
SP_BIG_JUMP       equ $C1F80
SP_BIG_SKID       equ $C2280
SP_BIG_CROUCH     equ $C2580
SP_BIG_STAND_L    equ $C2880
SP_BIG_WALK1_L    equ $C2B80
SP_BIG_WALK2_L    equ $C2E80
SP_BIG_WALK3_L    equ $C3180
SP_BIG_JUMP_L     equ $C3480
SP_BIG_SKID_L     equ $C3780
SP_BIG_CROUCH_L   equ $C3A80
SP_GOOMBA1        equ $C3D80
SP_GOOMBA2        equ $C3F00
SP_GOOMBA_FLAT    equ $C4080
SP_KOOPA1         equ $C4200
SP_KOOPA2         equ $C4440
SP_KOOPA1_L       equ $C4680
SP_KOOPA2_L       equ $C48C0
SP_SHELL          equ $C4B00
SP_MUSHROOM       equ $C4C80
SP_COIN1          equ $C4E00
SP_COIN2          equ $C4F80
SP_COIN3          equ $C5100
SP_PIECE          equ $C5280
SP_FLAG           equ $C5400
SP_BUMP_BRICK     equ $C5580
SP_BUMP_QUESTION  equ $C5700
SP_LIFT           equ $C5880
SP_FIRE           equ $C5940
SP_FLAME          equ $C5A00
SP_KING1A         equ $C5AC0
SP_KING1B         equ $C5DC0
SP_KING2A         equ $C60C0
SP_KING2B         equ $C63C0

; each sprite: its rows, and the bytes of one of its four positions
H_HERO_STAND      equ 16
H_HERO_WALK1      equ 16
H_HERO_WALK2      equ 16
H_HERO_WALK3      equ 16
H_HERO_JUMP       equ 16
H_HERO_SKID       equ 16
H_HERO_STAND_L    equ 16
H_HERO_WALK1_L    equ 16
H_HERO_WALK2_L    equ 16
H_HERO_WALK3_L    equ 16
H_HERO_JUMP_L     equ 16
H_HERO_SKID_L     equ 16
H_HERO_DEAD       equ 16
H_BIG_STAND       equ 32
H_BIG_WALK1       equ 32
H_BIG_WALK2       equ 32
H_BIG_WALK3       equ 32
H_BIG_JUMP        equ 32
H_BIG_SKID        equ 32
H_BIG_CROUCH      equ 32
H_BIG_STAND_L     equ 32
H_BIG_WALK1_L     equ 32
H_BIG_WALK2_L     equ 32
H_BIG_WALK3_L     equ 32
H_BIG_JUMP_L      equ 32
H_BIG_SKID_L      equ 32
H_BIG_CROUCH_L    equ 32
H_GOOMBA1         equ 16
H_GOOMBA2         equ 16
H_GOOMBA_FLAT     equ 16
H_KOOPA1          equ 24
H_KOOPA2          equ 24
H_KOOPA1_L        equ 24
H_KOOPA2_L        equ 24
H_SHELL           equ 16
H_MUSHROOM        equ 16
H_COIN1           equ 16
H_COIN2           equ 16
H_COIN3           equ 16
H_PIECE           equ 16
H_FLAG            equ 16
H_BUMP_BRICK      equ 16
H_BUMP_QUESTION   equ 16
H_LIFT            equ 8
H_FIRE            equ 8
H_FLAME           equ 8
H_KING1A          equ 32
H_KING1B          equ 32
H_KING2A          equ 32
H_KING2B          equ 32

; each sprite's rows, in their order
SPROWS
        fcb     16,16,16,16,16,16,16,16,16,16,16,16,16,32,32,32
        fcb     32,32,32,32,32,32,32,32,32,32,32,16,16,16,24,24
        fcb     24,24,16,16,16,16,16,16,16,16,16,8,8,8,32,32
        fcb     32,32
NSPR    equ     50

; the sound effects, made by music.py: a step a frame -- how long the
; voice is on, then off, in pairs of samples (8.8), its height x4, its
; kind (0 square, 1 noise); a height of $FF ends it
FX_STOMP    equ     1
FX_KICK     equ     2
FX_BUMP     equ     3
FX_BREAK    equ     4
FX_COIN     equ     5
FX_1UP      equ     6
FX_GROW     equ     7
FX_SHRINK   equ     8
FX_SPROUT   equ     9
FX_TICK     equ     10
FX_JUMP     equ     11
FXTAB
        fdb     FXD_STOMP
        fdb     FXD_KICK
        fdb     FXD_BUMP
        fdb     FXD_BREAK
        fdb     FXD_COIN
        fdb     FXD_1UP
        fdb     FXD_GROW
        fdb     FXD_SHRINK
        fdb     FXD_SPROUT
        fdb     FXD_TICK
        fdb     FXD_JUMP
FXD_STOMP
        fdb     $059D,$059D
        fcb     $34,0
        fdb     $0736,$0736
        fcb     $2C,0
        fdb     $0944,$0944
        fcb     $24,0
        fdb     $0BE8,$0BE8
        fcb     $1C,0
        fdb     $0F4C,$0F4C
        fcb     $14,0
        fdb     $13A6,$13A6
        fcb     $0C,0
        fdb     0,0
        fcb     $FF,0
FXD_KICK
        fdb     $014F,$03EE
        fcb     $34,0
        fdb     $0212,$0637
        fcb     $28,0
        fdb     $0346,$09D3
        fcb     $1C,0
        fdb     0,0
        fcb     $FF,0
FXD_BUMP
        fdb     $11DD,$11DD
        fcb     $34,0
        fdb     $14C9,$14C9
        fcb     $2C,0
        fdb     $1830,$1830
        fcb     $24,0
        fdb     $1C25,$1C25
        fcb     $1C,0
        fdb     $20C0,$20C0
        fcb     $14,0
        fdb     0,0
        fcb     $FF,0
FXD_BREAK
        fdb     $0100,$0100
        fcb     $38,1
        fdb     $0100,$0100
        fcb     $34,1
        fdb     $0100,$0100
        fcb     $30,1
        fdb     $0100,$0100
        fcb     $2C,1
        fdb     $0100,$0100
        fcb     $28,1
        fdb     $0100,$0100
        fcb     $24,1
        fdb     $0100,$0100
        fcb     $20,1
        fdb     $0100,$0100
        fcb     $1C,1
        fdb     $0100,$0100
        fcb     $18,1
        fdb     $0100,$0100
        fcb     $14,1
        fdb     $0100,$0100
        fcb     $10,1
        fdb     $0100,$0100
        fcb     $0C,1
        fdb     0,0
        fcb     $FF,0
FXD_COIN
        fdb     $03FB,$03FB
        fcb     $30,0
        fdb     $03FB,$03FB
        fcb     $30,0
        fdb     $03FB,$03FB
        fcb     $30,0
        fdb     $03FB,$03FB
        fcb     $30,0
        fdb     $02FB,$02FB
        fcb     $30,0
        fdb     $02FB,$02FB
        fcb     $30,0
        fdb     $02FB,$02FB
        fcb     $2C,0
        fdb     $02FB,$02FB
        fcb     $28,0
        fdb     $02FB,$02FB
        fcb     $28,0
        fdb     $02FB,$02FB
        fcb     $28,0
        fdb     $02FB,$02FB
        fcb     $24,0
        fdb     $02FB,$02FB
        fcb     $20,0
        fdb     $02FB,$02FB
        fcb     $20,0
        fdb     $02FB,$02FB
        fcb     $20,0
        fdb     $02FB,$02FB
        fcb     $1C,0
        fdb     $02FB,$02FB
        fcb     $18,0
        fdb     $02FB,$02FB
        fcb     $18,0
        fdb     $02FB,$02FB
        fcb     $18,0
        fdb     $02FB,$02FB
        fcb     $14,0
        fdb     $02FB,$02FB
        fcb     $10,0
        fdb     $02FB,$02FB
        fcb     $10,0
        fdb     $02FB,$02FB
        fcb     $10,0
        fdb     $02FB,$02FB
        fcb     $0C,0
        fdb     $02FB,$02FB
        fcb     $08,0
        fdb     $02FB,$02FB
        fcb     $08,0
        fdb     $02FB,$02FB
        fcb     $08,0
        fdb     0,0
        fcb     $FF,0
FXD_1UP
        fdb     $02FB,$02FB
        fcb     $2C,0
        fdb     $02FB,$02FB
        fcb     $2C,0
        fdb     $02FB,$02FB
        fcb     $2C,0
        fdb     $02FB,$02FB
        fcb     $2C,0
        fdb     $02FB,$02FB
        fcb     $2C,0
        fdb     $0282,$0282
        fcb     $2C,0
        fdb     $0282,$0282
        fcb     $2C,0
        fdb     $0282,$0282
        fcb     $2C,0
        fdb     $0282,$0282
        fcb     $2C,0
        fdb     $0282,$0282
        fcb     $2C,0
        fdb     $017E,$017E
        fcb     $2C,0
        fdb     $017E,$017E
        fcb     $2C,0
        fdb     $017E,$017E
        fcb     $2C,0
        fdb     $017E,$017E
        fcb     $2C,0
        fdb     $017E,$017E
        fcb     $2C,0
        fdb     $01E1,$01E1
        fcb     $2C,0
        fdb     $01E1,$01E1
        fcb     $2C,0
        fdb     $01E1,$01E1
        fcb     $2C,0
        fdb     $01E1,$01E1
        fcb     $2C,0
        fdb     $01E1,$01E1
        fcb     $2C,0
        fdb     $01AC,$01AC
        fcb     $2C,0
        fdb     $01AC,$01AC
        fcb     $2C,0
        fdb     $01AC,$01AC
        fcb     $2C,0
        fdb     $01AC,$01AC
        fcb     $2C,0
        fdb     $01AC,$01AC
        fcb     $2C,0
        fdb     $0141,$0141
        fcb     $2C,0
        fdb     $0141,$0141
        fcb     $2C,0
        fdb     $0141,$0141
        fcb     $2C,0
        fdb     $0141,$0141
        fcb     $2C,0
        fdb     $0141,$0141
        fcb     $2C,0
        fdb     0,0
        fcb     $FF,0
FXD_GROW
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0A07,$0A07
        fcb     $30,0
        fdb     $0A07,$0A07
        fcb     $30,0
        fdb     $0A07,$0A07
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $05F6,$05F6
        fcb     $30,0
        fdb     $05F6,$05F6
        fcb     $30,0
        fdb     $05F6,$05F6
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     0,0
        fcb     $FF,0
FXD_SHRINK
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $03C1,$03C1
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $0503,$0503
        fcb     $30,0
        fdb     $05F6,$05F6
        fcb     $30,0
        fdb     $05F6,$05F6
        fcb     $30,0
        fdb     $05F6,$05F6
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0783,$0783
        fcb     $30,0
        fdb     $0A07,$0A07
        fcb     $30,0
        fdb     $0A07,$0A07
        fcb     $30,0
        fdb     $0A07,$0A07
        fcb     $30,0
        fdb     $0BEC,$0BEC
        fcb     $30,0
        fdb     $0BEC,$0BEC
        fcb     $30,0
        fdb     $0BEC,$0BEC
        fcb     $30,0
        fdb     $0F05,$0F05
        fcb     $30,0
        fdb     $0F05,$0F05
        fcb     $30,0
        fdb     $0F05,$0F05
        fcb     $30,0
        fdb     $140D,$140D
        fcb     $30,0
        fdb     $140D,$140D
        fcb     $30,0
        fdb     $140D,$140D
        fcb     $30,0
        fdb     0,0
        fcb     $FF,0
FXD_SPROUT
        fdb     $09D3,$1D7A
        fcb     $28,0
        fdb     $0914,$1B3B
        fcb     $28,0
        fdb     $0863,$1929
        fcb     $28,0
        fdb     $07C0,$173F
        fcb     $28,0
        fdb     $0729,$157A
        fcb     $28,0
        fdb     $069D,$13D7
        fcb     $28,0
        fdb     $061C,$1255
        fcb     $28,0
        fdb     $05A5,$10EF
        fcb     $28,0
        fdb     $0537,$0FA6
        fcb     $28,0
        fdb     $04D2,$0E75
        fcb     $28,0
        fdb     $0474,$0D5B
        fcb     $28,0
        fdb     $041D,$0C57
        fcb     $28,0
        fdb     $03CD,$0B66
        fcb     $28,0
        fdb     $0383,$0A88
        fcb     $28,0
        fdb     $033E,$09BB
        fcb     $28,0
        fdb     $02FF,$08FD
        fcb     $28,0
        fdb     $02C5,$084E
        fcb     $28,0
        fdb     $028F,$07AC
        fcb     $28,0
        fdb     $025D,$0717
        fcb     $28,0
        fdb     $022F,$068D
        fcb     $28,0
        fdb     0,0
        fcb     $FF,0
FXD_TICK
        fdb     $0100,$02D1
        fcb     $24,0
        fdb     $0100,$02D1
        fcb     $24,0
        fdb     0,0
        fcb     $FF,0
FXD_JUMP
        fdb     $0F1E,$0F1E
        fcb     $2C,0
        fdb     $0D8F,$0D8F
        fcb     $28,0
        fdb     $0C2A,$0C2A
        fcb     $24,0
        fdb     $0AE9,$0AE9
        fcb     $20,0
        fdb     $09CA,$09CA
        fcb     $1C,0
        fdb     $08C8,$08C8
        fcb     $18,0
        fdb     $07E0,$07E0
        fcb     $14,0
        fdb     $0711,$0711
        fcb     $10,0
        fdb     $0657,$0657
        fcb     $0C,0
        fdb     0,0
        fcb     $FF,0

; noise: a pseudo-random $00 or $FF a byte, 256 of them, then the first
; 128 again (a run of up to 128 pairs reads on without wrapping)
NOISE
        fcb     $00,$00,$00,$00,$FF,$FF,$FF,$00,$00,$FF,$00,$00,$00,$FF,$FF,$00,$FF,$00,$00,$00,$FF,$FF,$00,$FF,$FF,$00,$FF,$FF,$FF,$00,$00,$FF
        fcb     $00,$FF,$FF,$00,$00,$00,$00,$FF,$FF,$00,$FF,$FF,$FF,$00,$FF,$FF,$FF,$FF,$00,$FF,$FF,$FF,$00,$FF,$FF,$FF,$FF,$FF,$00,$00,$00,$FF
        fcb     $FF,$FF,$FF,$FF,$FF,$00,$FF,$FF,$FF,$00,$00,$00,$00,$FF,$FF,$00,$FF,$00,$FF,$FF,$FF,$00,$00,$FF,$00,$FF,$FF,$FF,$FF,$FF,$FF,$00
        fcb     $FF,$00,$FF,$FF,$FF,$00,$00,$00,$FF,$00,$FF,$00,$00,$FF,$FF,$00,$FF,$00,$00,$00,$FF,$00,$FF,$FF,$FF,$FF,$00,$FF,$FF,$00,$00,$FF
        fcb     $FF,$00,$00,$00,$00,$00,$00,$FF,$00,$FF,$00,$00,$00,$00,$FF,$FF,$FF,$00,$FF,$00,$00,$FF,$FF,$00,$00,$00,$FF,$00,$00,$FF,$00,$00
        fcb     $FF,$FF,$00,$00,$FF,$00,$FF,$FF,$00,$00,$00,$00,$FF,$00,$00,$00,$FF,$FF,$00,$FF,$FF,$FF,$FF,$00,$00,$FF,$FF,$FF,$00,$FF,$FF,$00
        fcb     $FF,$00,$00,$FF,$FF,$00,$FF,$00,$FF,$FF,$00,$00,$FF,$00,$FF,$FF,$00,$FF,$FF,$FF,$FF,$FF,$FF,$00,$FF,$FF,$00,$FF,$00,$00,$FF,$00
        fcb     $FF,$00,$FF,$00,$FF,$00,$00,$FF,$00,$FF,$00,$FF,$FF,$00,$00,$00,$00,$FF,$FF,$00,$FF,$FF,$00,$FF,$FF,$FF,$FF,$FF,$00,$FF,$FF,$FF
        fcb     $00,$00,$00,$00,$FF,$FF,$FF,$00,$00,$FF,$00,$00,$00,$FF,$FF,$00,$FF,$00,$00,$00,$FF,$FF,$00,$FF,$FF,$00,$FF,$FF,$FF,$00,$00,$FF
        fcb     $00,$FF,$FF,$00,$00,$00,$00,$FF,$FF,$00,$FF,$FF,$FF,$00,$FF,$FF,$FF,$FF,$00,$FF,$FF,$FF,$00,$FF,$FF,$FF,$FF,$FF,$00,$00,$00,$FF
        fcb     $FF,$FF,$FF,$FF,$FF,$00,$FF,$FF,$FF,$00,$00,$00,$00,$FF,$FF,$00,$FF,$00,$FF,$FF,$FF,$00,$00,$FF,$00,$FF,$FF,$FF,$FF,$FF,$FF,$00
        fcb     $FF,$00,$FF,$FF,$FF,$00,$00,$00,$FF,$00,$FF,$00,$00,$FF,$FF,$00,$FF,$00,$00,$00,$FF,$00,$FF,$FF,$FF,$FF,$00,$FF,$FF,$00,$00,$FF
; the font, glyphs in the order of FONTCH (7 bytes each), in each level's colours
FONTCH  fcc     " 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-x.!@"
NGLYPH  equ     42
; the renderer's: twice a byte's lowest set bit, and the byte with it
; cleared, each indexed by the byte as a signed offset from +128
LOW2
        fcb     14,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     10,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     12,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     10,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     0,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     10,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     12,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
        fcb     10,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0,8,0,2,0,4,0,2,0,6,0,2,0,4,0,2,0
CLRLOW
        fcb     $00,$80,$80,$82,$80,$84,$84,$86,$80,$88,$88,$8A,$88,$8C,$8C,$8E,$80,$90,$90,$92,$90,$94,$94,$96,$90,$98,$98,$9A,$98,$9C,$9C,$9E
        fcb     $80,$A0,$A0,$A2,$A0,$A4,$A4,$A6,$A0,$A8,$A8,$AA,$A8,$AC,$AC,$AE,$A0,$B0,$B0,$B2,$B0,$B4,$B4,$B6,$B0,$B8,$B8,$BA,$B8,$BC,$BC,$BE
        fcb     $80,$C0,$C0,$C2,$C0,$C4,$C4,$C6,$C0,$C8,$C8,$CA,$C8,$CC,$CC,$CE,$C0,$D0,$D0,$D2,$D0,$D4,$D4,$D6,$D0,$D8,$D8,$DA,$D8,$DC,$DC,$DE
        fcb     $C0,$E0,$E0,$E2,$E0,$E4,$E4,$E6,$E0,$E8,$E8,$EA,$E8,$EC,$EC,$EE,$E0,$F0,$F0,$F2,$F0,$F4,$F4,$F6,$F0,$F8,$F8,$FA,$F8,$FC,$FC,$FE
        fcb     $00,$00,$00,$02,$00,$04,$04,$06,$00,$08,$08,$0A,$08,$0C,$0C,$0E,$00,$10,$10,$12,$10,$14,$14,$16,$10,$18,$18,$1A,$18,$1C,$1C,$1E
        fcb     $00,$20,$20,$22,$20,$24,$24,$26,$20,$28,$28,$2A,$28,$2C,$2C,$2E,$20,$30,$30,$32,$30,$34,$34,$36,$30,$38,$38,$3A,$38,$3C,$3C,$3E
        fcb     $00,$40,$40,$42,$40,$44,$44,$46,$40,$48,$48,$4A,$48,$4C,$4C,$4E,$40,$50,$50,$52,$50,$54,$54,$56,$50,$58,$58,$5A,$58,$5C,$5C,$5E
        fcb     $40,$60,$60,$62,$60,$64,$64,$66,$60,$68,$68,$6A,$68,$6C,$6C,$6E,$60,$70,$70,$72,$70,$74,$74,$76,$70,$78,$78,$7A,$78,$7C,$7C,$7E
; the music's voices: for each, a rise then a fall, each its step, then
; what the sample before an edge gets (CT1) and what the one after gets with
; the step in it (the step less CT2), by the edge's place k (music.py's corr)
CTAB
        fcb     14
        fcb     0,0,0,0,0,1,1,1,2,2,3,3,4,5,5,6
        fcb     7,8,9,9,10,11,11,12,12,13,13,13,14,14,14,14
        fcb     -14
        fcb     0,0,0,0,0,-1,-1,-1,-2,-2,-3,-3,-4,-5,-5,-6
        fcb     -7,-8,-9,-9,-10,-11,-11,-12,-12,-13,-13,-13,-14,-14,-14,-14
        fcb     8
        fcb     0,0,0,0,0,0,1,1,1,1,2,2,2,3,3,4
        fcb     4,4,5,5,6,6,6,7,7,7,7,8,8,8,8,8
        fcb     -8
        fcb     0,0,0,0,0,0,-1,-1,-1,-1,-2,-2,-2,-3,-3,-4
        fcb     -4,-4,-5,-5,-6,-6,-6,-7,-7,-7,-7,-8,-8,-8,-8,-8
        fcb     12
        fcb     0,0,0,0,0,1,1,1,2,2,2,3,3,4,5,5
        fcb     6,7,7,8,9,9,10,10,10,11,11,11,12,12,12,12
        fcb     -12
        fcb     0,0,0,0,0,-1,-1,-1,-2,-2,-2,-3,-3,-4,-5,-5
        fcb     -6,-7,-7,-8,-9,-9,-10,-10,-10,-11,-11,-11,-12,-12,-12,-12
; an edge's place before the sample after it, 16ths, by its time's low
; byte, as a signed offset from KTAB+128
KTAB
        fcb     8,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6
        fcb     6,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
        fcb     4,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2
        fcb     2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
        fcb     0,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,14,14,14,14,14,14,14,14,14,14,14,14,14,14,14
        fcb     14,13,13,13,13,13,13,13,13,13,13,13,13,13,13,13,13,12,12,12,12,12,12,12,12,12,12,12,12,12,12,12
        fcb     12,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
        fcb     10,9,9,9,9,9,9,9,9,9,9,9,9,9,9,9,9,8,8,8,8,8,8,8,8,8,8,8,8,8,8,8
; the firebars' step out, 1/8 pixels (8 pixels between balls), by angle
COS8
        fcb     64,64,64,64,64,64,63,63,63,62,62,62,61,61,60,60,59,59,58,57,56,56,55,54,53,52,51,50,49,48,47,46
        fcb     45,44,43,42,41,39,38,37,36,34,33,32,30,29,27,26,24,23,22,20,19,17,16,14,12,11,9,8,6,5,3,2
        fcb     0,-2,-3,-5,-6,-8,-9,-11,-12,-14,-16,-17,-19,-20,-22,-23,-24,-26,-27,-29,-30,-32,-33,-34,-36,-37,-38,-39,-41,-42,-43,-44
        fcb     -45,-46,-47,-48,-49,-50,-51,-52,-53,-54,-55,-56,-56,-57,-58,-59,-59,-60,-60,-61,-61,-62,-62,-62,-63,-63,-63,-64,-64,-64,-64,-64
        fcb     -64,-64,-64,-64,-64,-64,-63,-63,-63,-62,-62,-62,-61,-61,-60,-60,-59,-59,-58,-57,-56,-56,-55,-54,-53,-52,-51,-50,-49,-48,-47,-46
        fcb     -45,-44,-43,-42,-41,-39,-38,-37,-36,-34,-33,-32,-30,-29,-27,-26,-24,-23,-22,-20,-19,-17,-16,-14,-12,-11,-9,-8,-6,-5,-3,-2
        fcb     0,2,3,5,6,8,9,11,12,14,16,17,19,20,22,23,24,26,27,29,30,32,33,34,36,37,38,39,41,42,43,44
        fcb     45,46,47,48,49,50,51,52,53,54,55,56,56,57,58,59,59,60,60,61,61,62,62,62,63,63,63,64,64,64,64,64
SIN8
        fcb     0,2,3,5,6,8,9,11,12,14,16,17,19,20,22,23,24,26,27,29,30,32,33,34,36,37,38,39,41,42,43,44
        fcb     45,46,47,48,49,50,51,52,53,54,55,56,56,57,58,59,59,60,60,61,61,62,62,62,63,63,63,64,64,64,64,64
        fcb     64,64,64,64,64,64,63,63,63,62,62,62,61,61,60,60,59,59,58,57,56,56,55,54,53,52,51,50,49,48,47,46
        fcb     45,44,43,42,41,39,38,37,36,34,33,32,30,29,27,26,24,23,22,20,19,17,16,14,12,11,9,8,6,5,3,2
        fcb     0,-2,-3,-5,-6,-8,-9,-11,-12,-14,-16,-17,-19,-20,-22,-23,-24,-26,-27,-29,-30,-32,-33,-34,-36,-37,-38,-39,-41,-42,-43,-44
        fcb     -45,-46,-47,-48,-49,-50,-51,-52,-53,-54,-55,-56,-56,-57,-58,-59,-59,-60,-60,-61,-61,-62,-62,-62,-63,-63,-63,-64,-64,-64,-64,-64
        fcb     -64,-64,-64,-64,-64,-64,-63,-63,-63,-62,-62,-62,-61,-61,-60,-60,-59,-59,-58,-57,-56,-56,-55,-54,-53,-52,-51,-50,-49,-48,-47,-46
        fcb     -45,-44,-43,-42,-41,-39,-38,-37,-36,-34,-33,-32,-30,-29,-27,-26,-24,-23,-22,-20,-19,-17,-16,-14,-12,-11,-9,-8,-6,-5,-3,-2
; a level (signed, -64..63, from CLAMP4+64) as a sample: 0..63, x 4
CLAMP4
        fcb     0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
        fcb     0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
        fcb     0,4,8,12,16,20,24,28,32,36,40,44,48,52,56,60,64,68,72,76,80,84,88,92,96,100,104,108,112,116,120,124
        fcb     128,132,136,140,144,148,152,156,160,164,168,172,176,180,184,188,192,196,200,204,208,212,216,220,224,228,232,236,240,244,248,252
; ASCII 32-127 -> its glyph (a space if there is none)
FONTIDX
        fcb     0,40,0,0,0,0,0,0,0,0,0,0,0,37,39,0
        fcb     1,2,3,4,5,6,7,8,9,10,0,0,0,0,0,0
        fcb     41,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25
        fcb     26,27,28,29,30,31,32,33,34,35,36,0,0,0,0,0
        fcb     0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
        fcb     0,0,0,0,0,0,0,0,38,0,0,0,0,0,0,0
FONT1
        fcb     $AA,$AA,$AA,$AA,$AA,$AA,$AA,$56,$66,$66,$66,$66,$66,$56
        fcb     $9A,$5A,$9A,$9A,$9A,$9A,$56,$56,$A6,$A6,$56,$6A,$6A,$56
        fcb     $56,$A6,$A6,$96,$A6,$A6,$56,$66,$66,$66,$56,$A6,$A6,$A6
        fcb     $56,$6A,$6A,$56,$A6,$A6,$56,$56,$6A,$6A,$56,$66,$66,$56
        fcb     $56,$A6,$A6,$9A,$9A,$9A,$9A,$56,$66,$66,$56,$66,$66,$56
        fcb     $56,$66,$66,$56,$A6,$A6,$56,$9A,$66,$66,$56,$66,$66,$66
        fcb     $5A,$66,$66,$5A,$66,$66,$5A,$96,$6A,$6A,$6A,$6A,$6A,$96
        fcb     $5A,$66,$66,$66,$66,$66,$5A,$56,$6A,$6A,$5A,$6A,$6A,$56
        fcb     $56,$6A,$6A,$5A,$6A,$6A,$6A,$96,$6A,$6A,$66,$66,$66,$96
        fcb     $66,$66,$66,$56,$66,$66,$66,$56,$9A,$9A,$9A,$9A,$9A,$56
        fcb     $A6,$A6,$A6,$A6,$66,$66,$9A,$66,$66,$5A,$6A,$5A,$66,$66
        fcb     $6A,$6A,$6A,$6A,$6A,$6A,$56,$66,$56,$56,$66,$66,$66,$66
        fcb     $5A,$66,$66,$66,$66,$66,$66,$9A,$66,$66,$66,$66,$66,$9A
        fcb     $5A,$66,$66,$5A,$6A,$6A,$6A,$9A,$66,$66,$66,$66,$5A,$96
        fcb     $5A,$66,$66,$5A,$66,$66,$66,$96,$6A,$6A,$9A,$A6,$A6,$5A
        fcb     $56,$9A,$9A,$9A,$9A,$9A,$9A,$66,$66,$66,$66,$66,$66,$56
        fcb     $66,$66,$66,$66,$66,$66,$9A,$66,$66,$66,$66,$56,$56,$66
        fcb     $66,$66,$66,$9A,$66,$66,$66,$66,$66,$66,$9A,$9A,$9A,$9A
        fcb     $56,$A6,$A6,$9A,$6A,$6A,$56,$AA,$AA,$AA,$56,$AA,$AA,$AA
        fcb     $AA,$AA,$66,$9A,$66,$AA,$AA,$AA,$AA,$AA,$AA,$AA,$AA,$9A
        fcb     $9A,$9A,$9A,$9A,$9A,$AA,$9A,$AA,$9A,$56,$56,$56,$9A,$AA
FONT2
        fcb     $00,$00,$00,$00,$00,$00,$00,$FC,$CC,$CC,$CC,$CC,$CC,$FC
        fcb     $30,$F0,$30,$30,$30,$30,$FC,$FC,$0C,$0C,$FC,$C0,$C0,$FC
        fcb     $FC,$0C,$0C,$3C,$0C,$0C,$FC,$CC,$CC,$CC,$FC,$0C,$0C,$0C
        fcb     $FC,$C0,$C0,$FC,$0C,$0C,$FC,$FC,$C0,$C0,$FC,$CC,$CC,$FC
        fcb     $FC,$0C,$0C,$30,$30,$30,$30,$FC,$CC,$CC,$FC,$CC,$CC,$FC
        fcb     $FC,$CC,$CC,$FC,$0C,$0C,$FC,$30,$CC,$CC,$FC,$CC,$CC,$CC
        fcb     $F0,$CC,$CC,$F0,$CC,$CC,$F0,$3C,$C0,$C0,$C0,$C0,$C0,$3C
        fcb     $F0,$CC,$CC,$CC,$CC,$CC,$F0,$FC,$C0,$C0,$F0,$C0,$C0,$FC
        fcb     $FC,$C0,$C0,$F0,$C0,$C0,$C0,$3C,$C0,$C0,$CC,$CC,$CC,$3C
        fcb     $CC,$CC,$CC,$FC,$CC,$CC,$CC,$FC,$30,$30,$30,$30,$30,$FC
        fcb     $0C,$0C,$0C,$0C,$CC,$CC,$30,$CC,$CC,$F0,$C0,$F0,$CC,$CC
        fcb     $C0,$C0,$C0,$C0,$C0,$C0,$FC,$CC,$FC,$FC,$CC,$CC,$CC,$CC
        fcb     $F0,$CC,$CC,$CC,$CC,$CC,$CC,$30,$CC,$CC,$CC,$CC,$CC,$30
        fcb     $F0,$CC,$CC,$F0,$C0,$C0,$C0,$30,$CC,$CC,$CC,$CC,$F0,$3C
        fcb     $F0,$CC,$CC,$F0,$CC,$CC,$CC,$3C,$C0,$C0,$30,$0C,$0C,$F0
        fcb     $FC,$30,$30,$30,$30,$30,$30,$CC,$CC,$CC,$CC,$CC,$CC,$FC
        fcb     $CC,$CC,$CC,$CC,$CC,$CC,$30,$CC,$CC,$CC,$CC,$FC,$FC,$CC
        fcb     $CC,$CC,$CC,$30,$CC,$CC,$CC,$CC,$CC,$CC,$30,$30,$30,$30
        fcb     $FC,$0C,$0C,$30,$C0,$C0,$FC,$00,$00,$00,$FC,$00,$00,$00
        fcb     $00,$00,$CC,$30,$CC,$00,$00,$00,$00,$00,$00,$00,$00,$30
        fcb     $30,$30,$30,$30,$30,$00,$30,$00,$30,$FC,$FC,$FC,$30,$00
FONT3
        fcb     $FF,$FF,$FF,$FF,$FF,$FF,$FF,$57,$77,$77,$77,$77,$77,$57
        fcb     $DF,$5F,$DF,$DF,$DF,$DF,$57,$57,$F7,$F7,$57,$7F,$7F,$57
        fcb     $57,$F7,$F7,$D7,$F7,$F7,$57,$77,$77,$77,$57,$F7,$F7,$F7
        fcb     $57,$7F,$7F,$57,$F7,$F7,$57,$57,$7F,$7F,$57,$77,$77,$57
        fcb     $57,$F7,$F7,$DF,$DF,$DF,$DF,$57,$77,$77,$57,$77,$77,$57
        fcb     $57,$77,$77,$57,$F7,$F7,$57,$DF,$77,$77,$57,$77,$77,$77
        fcb     $5F,$77,$77,$5F,$77,$77,$5F,$D7,$7F,$7F,$7F,$7F,$7F,$D7
        fcb     $5F,$77,$77,$77,$77,$77,$5F,$57,$7F,$7F,$5F,$7F,$7F,$57
        fcb     $57,$7F,$7F,$5F,$7F,$7F,$7F,$D7,$7F,$7F,$77,$77,$77,$D7
        fcb     $77,$77,$77,$57,$77,$77,$77,$57,$DF,$DF,$DF,$DF,$DF,$57
        fcb     $F7,$F7,$F7,$F7,$77,$77,$DF,$77,$77,$5F,$7F,$5F,$77,$77
        fcb     $7F,$7F,$7F,$7F,$7F,$7F,$57,$77,$57,$57,$77,$77,$77,$77
        fcb     $5F,$77,$77,$77,$77,$77,$77,$DF,$77,$77,$77,$77,$77,$DF
        fcb     $5F,$77,$77,$5F,$7F,$7F,$7F,$DF,$77,$77,$77,$77,$5F,$D7
        fcb     $5F,$77,$77,$5F,$77,$77,$77,$D7,$7F,$7F,$DF,$F7,$F7,$5F
        fcb     $57,$DF,$DF,$DF,$DF,$DF,$DF,$77,$77,$77,$77,$77,$77,$57
        fcb     $77,$77,$77,$77,$77,$77,$DF,$77,$77,$77,$77,$57,$57,$77
        fcb     $77,$77,$77,$DF,$77,$77,$77,$77,$77,$77,$DF,$DF,$DF,$DF
        fcb     $57,$F7,$F7,$DF,$7F,$7F,$57,$FF,$FF,$FF,$57,$FF,$FF,$FF
        fcb     $FF,$FF,$77,$DF,$77,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$DF
        fcb     $DF,$DF,$DF,$DF,$DF,$FF,$DF,$FF,$DF,$57,$57,$57,$DF,$FF
