; diagml.asm -- the machine code the Nano diagnostics disk's BASIC programs
; call: the extended memory test and a tone generator.  LOADM"DIAGML" puts it
; at $7000 (the programs CLEAR 200,&H6FFF first); its results and settings
; are in the block at $7F00, which BASIC PEEKs and POKEs.
;
;   EXEC &H7000     the extended memory test (XMEM.BAS)
;   EXEC &H7003     a tone, as the block says (SOUND.BAS)
;
; Both run with interrupts off and the direct page on $7F, and put both back.

XMHI    equ     $FF50           ; extended memory: address bits 19-16
XMMID   equ     $FF51           ;                  15-8
XMLO    equ     $FF52           ;                  7-0 (writing it fetches)
XMDATA  equ     $FF53           ; the byte there; reading or writing steps on

RES     equ     $7F00
; the results and settings, as BASIC sees them (all at RES+n)
st      equ     RES+$00         ;  result: 0 passed, 1 no extended memory, 2 errors
nerr    equ     RES+$01         ;  how many bytes were wrong (2, stops at 65535)
ebank   equ     RES+$03         ;  the first wrong one's address: bits 19-16,
ehi     equ     RES+$04         ;    15-8,
elo     equ     RES+$05         ;    7-0,
eexp    equ     RES+$06         ;    the byte it should have held,
egot    equ     RES+$07         ;    the byte it held,
epass   equ     RES+$08         ;    and in which pass (1, 2 or 3)
fault   equ     RES+$09         ;  set: put a wrong byte in on purpose (self-check)
; the tone
tmode   equ     RES+$10         ;  0 the 6-bit DAC, 1 the single-bit sound
tamp    equ     RES+$11         ;  DAC: the swing either side of the middle, 1-31
tdelay  equ     RES+$12         ;  the half-period's delay loop count (2)
tcount  equ     RES+$14         ;  how many half-periods (2)
; working space
bank    equ     RES+$20
key     equ     RES+$21         ;  bank, flipped for pass 2
pg      equ     RES+$22         ;  address bits 15-8 as a pass goes
pat     equ     RES+$23         ;  the pattern's page part: pg ^ key
inv     equ     RES+$24         ;  $00 pass 1, $FF pass 2
pass    equ     RES+$25
lfsr    equ     RES+$26         ;  (2)
cnt     equ     RES+$28         ;  (2)
row     equ     RES+$2A         ;  (2) where this pass's progress row is
s01     equ     RES+$2C         ;  PIA states to put back
s03     equ     RES+$2D
s22d    equ     RES+$2E
s23     equ     RES+$2F

BLUE    equ     $AF             ; progress: a bank written
GREEN   equ     $8F             ;   read back right
RED     equ     $BF             ;   read back with a wrong byte in it

        setdp   RES/256         ; both routines run with DP on the block
        org     $7000
        jmp     xmtest
        jmp     tone

; ---------------------------------------------------------------------------
; xmtest: the whole megabyte, twice -- each byte its address's three bytes
; XORed together, then the same flipped, so every data bit is tried both
; ways and an address line stuck or shorted shows -- then 4096 addresses
; picked at random, each set afresh, so the address registers are tried too.
xmtest  pshs    cc,dp,a,b,x,y,u
        orcc    #$50
        lda     #RES/256
        tfr     a,dp
        clr     $FF40           ; the disk motor off
        clr     <st
        clr     <nerr
        clr     <nerr+1
        clr     <epass
        bsr     detect
        bcc     xm1
        lda     #1
        sta     <st
        bra     xm9
xm1     sta     $FFD9           ; the 6809 at double speed for it
        lda     #1
        sta     <pass
        clr     <inv
        ldx     #$0400+6*32+8
        stx     <row
        bsr     fill
        tst     <fault          ; the self-check: one byte wrong on purpose
        beq     xm2
        lda     #$05            ; at $5A5A5, which should hold 5 ^ $A5 ^ $A5
        sta     XMHI
        ldd     #$A5A5
        sta     XMMID
        stb     XMLO
        lda     #$FA            ; 5, flipped
        sta     XMDATA
xm2     lbsr    verify
        lda     #2
        sta     <pass
        lda     #$FF
        sta     <inv
        ldx     #$0400+7*32+8
        stx     <row
        bsr     fill
        lbsr    verify
        lda     #3
        sta     <pass
        ldx     #$0400+8*32+8
        stx     <row
        lbsr    spot
        sta     $FFD8           ; normal speed again
        ldd     <nerr
        beq     xm9
        lda     #2
        sta     <st
xm9     puls    cc,dp,a,b,x,y,u,pc

; detect: carry clear if the port is there.  Only the Nano's steps its
; address on when $FF53 is read, so read it and look for $FF52 to move.
detect  lda     #$20
        sta     XMMID
        sta     XMLO
        lda     XMDATA
        lda     XMLO
        cmpa    #$21
        bne     dt9
        lda     XMDATA
        lda     XMLO
        cmpa    #$22
        bne     dt9
        andcc   #$FE
        rts
dt9     orcc    #1
        rts

; start: the port at the start of bank <bank; key and the page counter set
start   lda     <bank
        sta     XMHI
        clr     XMMID
        clr     XMLO
        eora    <inv
        sta     <key
        clr     <pg
        rts

; fill: every bank, every byte: lo ^ pg ^ key
fill    clr     <bank
fl1     bsr     start
        ldu     #XMDATA
fl2     lda     <pg
        eora    <key
        sta     <pat
        clrb
fl3     tfr     b,a             ; 19 cycles a byte
        eora    <pat
        sta     ,u
        incb
        bne     fl3
        inc     <pg
        bne     fl2
        ldx     <row            ; this bank written
        ldb     <bank
        lda     #BLUE
        sta     b,x
        inc     <bank
        lda     <bank
        cmpa    #16
        bne     fl1
        rts

; verify: read it all back the same way
verify  clr     <bank
vf1     bsr     start
        ldu     #XMDATA
        ldy     <nerr           ; (errors so far, to colour this bank)
vf2     lda     <pg
        eora    <key
        sta     <pat
        clrb
vf3     tfr     b,a
        eora    <pat
        cmpa    ,u
        beq     vf4
        lbsr    bad             ; (A: what it should have been, B: where)
vf4     incb
        bne     vf3
        inc     <pg
        bne     vf2
        ldx     <row
        ldb     <bank
        lda     #GREEN
        cmpy    <nerr
        beq     vf5
        lda     #RED
vf5     sta     b,x
        inc     <bank
        lda     <bank
        cmpa    #16
        bne     vf1
        rts
; bad: a wrong byte at <bank:<pg:B, which should have been A.  Counted, and
; the first one noted: the byte it held is read again at its own address,
; which leaves the port on the next one, where the pass goes on.
bad     pshs    a,b,x
        ldx     <nerr
        bne     bd1
        sta     <eexp           ; the first: where, what
        lda     <bank
        sta     <ebank
        lda     <pg
        sta     <ehi
        stb     <elo
        lda     <pass
        sta     <epass
        lda     <bank           ; read it again
        sta     XMHI
        lda     <pg
        sta     XMMID
        stb     XMLO
        lda     XMDATA
        sta     <egot
bd1     cmpx    #$FFFF
        beq     bd2
        leax    1,x
        stx     <nerr
bd2     puls    a,b,x,pc

; spot: 4096 addresses from a 16-bit shift register, the bank from a counter,
; each set in all three registers and read: pass 2's flipped pattern
spot    ldd     #$ACE1
        std     <lfsr
        ldd     #4096
        std     <cnt
        ldy     <nerr
sp1     ldd     <lfsr           ; the next address: a Galois shift register
        lsra
        rorb
        bcc     sp2
        eora    #$B4
sp2     std     <lfsr
        lda     <cnt+1
        anda    #15
        sta     <bank
        sta     XMHI
        lda     <lfsr
        sta     <pg
        sta     XMMID
        ldb     <lfsr+1
        stb     XMLO            ; (fetches)
        lda     <bank           ; what it should hold: lo ^ hi ^ bank, flipped
        eora    #$FF
        eora    <pg
        stb     <pat
        eora    <pat
        cmpa    XMDATA
        beq     sp3
        lbsr    bad
sp3     ldd     <cnt
        subd    #1
        std     <cnt
        tstb                    ; every 256: a block of progress
        bne     sp1
        ldx     <row
        ldb     <cnt
        lda     #GREEN
        cmpy    <nerr
        beq     sp4
        lda     #RED
sp4     negb
        andb    #15
        sta     b,x
        ldd     <cnt
        bne     sp1
        rts

; ---------------------------------------------------------------------------
; tone: a square wave, <tcount half-periods of <tdelay loops each, on the
; 6-bit DAC (32 plus and minus <tamp) or on the single-bit sound.  The
; analogue switch is set to the DAC and the sound turned on, and all of it
; put back after.  Normal speed: a half-period is 8 x <tdelay + 26 cycles of
; the 894,886 Hz clock on the DAC, + 25 on the single-bit sound.
tone    pshs    cc,dp,a,b,x,y,u
        orcc    #$50
        lda     #RES/256
        tfr     a,dp
        lda     $FF01           ; keep what the PIAs had
        sta     <s01
        lda     $FF03
        sta     <s03
        lda     $FF23
        sta     <s23
        anda    #$FB            ; PIA1 port B's direction register, for PB1
        sta     $FF23
        lda     $FF22
        sta     <s22d
        ora     #$02            ; PB1 an output: the single-bit sound
        sta     $FF22
        lda     <s23
        ora     #$04
        sta     $FF23
        lda     <s01            ; the analogue switch on the DAC (SEL A, B low)
        anda    #$F7
        sta     $FF01
        lda     <s03
        anda    #$F7
        sta     $FF03
        lda     $FF23           ; and the sound on (CB2 high)
        ora     #$38
        sta     $FF23
        ldy     <tcount
        tst     <tmode
        bne     tb1
        lda     #32             ; the DAC: high and low levels
        adda    <tamp
        cmpa    #63
        bls     td0
        lda     #63
td0     lsla
        lsla
        ora     #2
        tfr     a,b
        lda     #32
        suba    <tamp
        bcc     td1
        clra
td1     lsla
        lsla
        ora     #2
        exg     a,b             ; A high, B low
td2     sta     $FF20           ; half up
        ldx     <tdelay
td3     leax    -1,x
        bne     td3
        exg     a,b
        leay    -1,y
        bne     td2
        lda     #32*4+2         ; the middle again
        sta     $FF20
        bra     t9
tb1     lda     $FF22           ; the single-bit sound: PB1 up and down
        eora    #$02
        sta     $FF22
        ldx     <tdelay
tb2     leax    -1,x
        bne     tb2
        leay    -1,y
        bne     tb1
        anda    #$FD
        sta     $FF22
t9      lda     <s23            ; put the PIAs back
        anda    #$FB
        sta     $FF23
        lda     <s22d
        sta     $FF22
        lda     <s23
        sta     $FF23
        lda     <s01
        sta     $FF01
        lda     <s03
        sta     $FF03
        puls    cc,dp,a,b,x,y,u,pc
        end
