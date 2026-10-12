; xmem_demo.asm -- save the text screen in the extended memory, cover it
; with green blocks for about a second, and bring it back.
;
;   lwasm --format=decb -o XMDEMO.BIN xmem_demo.asm
;   CLEAR 200,&H6FFF : LOADM "XMDEMO" : EXEC

;; LISTING demo
        org     $7000
START   jsr     XMTEST          ; is it there?
        bcs     NOXM
        lda     #$0F            ; the text screen to $F0000
        ldx     #$0000
        jsr     XMSET
        ldx     #$0400
        ldy     #512
        jsr     XMPUTF
        ldx     #$0400          ; cover the screen
        lda     #$8F            ; a green block
dm1     sta     ,x+
        cmpx    #$0600
        bne     dm1
        ldb     #2              ; about a second
dm2     ldx     #0
dm3     leax    -1,x
        bne     dm3
        decb
        bne     dm2
        lda     #$0F            ; and back
        ldx     #$0000
        jsr     XMSET
        ldx     #$0400
        ldy     #512
        jsr     XMGET
        rts

NOXM    ldx     #NOMSG          ; a real CoCo: say so
nx1     lda     ,x+
        beq     nx2
        jsr     [$A002]         ; CHROUT: print the character in A
        bra     nx1
nx2     rts
NOMSG   fcc     "NO EXTENDED MEMORY"
        fcb     13,0
;; END

        include "xmem_lib.asm"
        end     START
