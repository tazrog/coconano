; xmem_first.asm -- a first program for the extended memory: one byte out
; and back, the assembly-language twin of the manual's first BASIC lesson.
; tools/xmem_examples_check.py assembles it and runs it.
;
;   lwasm --format=decb -o FIRST.BIN xmem_first.asm
;   LOADM "FIRST" : EXEC : PRINT PEEK(&H7100)

;; LISTING first
ANSWER  equ     $7100           ; where BASIC can PEEK the result

        org     $7000
START   clra                    ; A = 0
        sta     $FF50           ; address bits 19-16
        sta     $FF51           ; address bits 15-8
        sta     $FF52           ; address bits 7-0: the address is $00000
        lda     #42             ; the number to keep
        sta     $FF53           ; store it at $00000
        clra                    ; point at $00000 again
        sta     $FF50
        sta     $FF51
        sta     $FF52
        lda     $FF53           ; read the byte back
        sta     ANSWER          ; leave it for BASIC
        rts                     ; and go back to BASIC
        end     START
;; END
