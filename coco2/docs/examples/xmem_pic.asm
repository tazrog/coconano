; xmem_pic.asm -- the picture helper the Operator's Manual's BASIC lesson
; POKEs into memory from DATA lines: two routines that copy COUNT bytes from
; main memory at FROM to the extended memory, or back, wherever the port is
; pointing.  tools/xmem_basic_check.py assembles this and checks that the
; lesson's DATA lines are these bytes.
;
;   lwasm --format=raw -l -o PIC.RAW xmem_pic.asm

;; LISTING pic
        org     $7F00
FROM    fdb     $0E00           ; $7F00: where in main memory
COUNT   fdb     $1800           ; $7F02: how many bytes (6144)

SAVE    ldx     FROM            ; $7F04: main memory -> extended
        ldy     COUNT
sv1     lda     ,x+             ; a byte from main memory
        sta     $FF53           ; out to the extended memory
        leay    -1,y            ; one fewer to go
        bne     sv1
        rts                     ; back to BASIC

LOAD    ldx     FROM            ; $7F15: extended memory -> main
        ldy     COUNT
ld1     lda     $FF53           ; a byte from the extended memory
        sta     ,x+             ; into main memory
        leay    -1,y
        bne     ld1
        rts
;; END
