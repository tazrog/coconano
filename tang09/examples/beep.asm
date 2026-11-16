* beep.asm -- the sound chip: a C major scale on voice 0, then a chord
*
* FREQ = Hz * 65536 / 48000  (about Hz * 1.365)

                INCLUDE "../include/tang09.inc"

                ORG     $1000
start           LDX     #scale
                LDA     #WAVE_TRI
                STA     SND_V0+3
                LDA     #200
                STA     SND_V0+2
@n              LDD     ,X++
                BEQ     @chord
                STD     SND_V0          ; FREQH, FREQL
                LDD     #250
                JSR     OS_DELAY
                BRA     @n
@chord          LDD     #357            ; C4 E4 G4 on three voices, squares
                STD     SND_V0
                LDD     #450
                STD     SND_V1
                LDD     #535
                STD     SND_V2
                LDA     #WAVE_SQUARE
                STA     SND_V0+3
                STA     SND_V1+3
                STA     SND_V2+3
                LDA     #90
                STA     SND_V0+2
                STA     SND_V1+2
                STA     SND_V2+2
                LDD     #1000
                JSR     OS_DELAY
                CLR     SND_V0+2        ; volumes to 0
                CLR     SND_V1+2
                CLR     SND_V2+2
                RTS
* C4 D4 E4 F4 G4 A4 B4 C5
scale           FDB     357,401,450,477,535,601,675,714,0
                END     start
