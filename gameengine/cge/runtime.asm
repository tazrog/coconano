; ---------------------------------------------------------------------------
; runtime.asm -- the CoCo2 Game Engine's 6809 runtime
; ---------------------------------------------------------------------------
; Copyright (C) 2026 the CoCo2 Nano project.  GPL v3.
;
; Every game the compiler makes is its own code followed by this.  It needs
; nothing from the BASIC ROM, so a game runs the same under Extended Color
; BASIC, Disk Extended Color BASIC or COCO2 NANO BASIC, and gives the machine
; back to BASIC when it ends.
;
; The compiler defines, before including this:
;   DPAGE     the game's direct page (runtime state at +$00, variables +$80)
;   VIDBASE   the first screen page (a multiple of 512); PAGE1 the second
;   STACKTOP  the game's own stack;  BSSEND  where the cleared RAM ends
;   MEMMODEL  0 32K, 1 64K (the SAM's all-RAM map), 2 the CoCo2 Nano's
;             1 MB of extra memory
;   NSLOTS, SLOTBASE, SLOTSIZE   screen slots in RAM (models 0 and 1)
;   USE_LINE, USE_RECT, USE_SPRITE, USE_FONT, USE_SOUND, USE_JOY,
;   USE_SLOTS, USE_XMEM, USE_DIV   1 for each part the game uses
;
; Calls take their arguments in the direct page (rt_x, rt_y, rt_x2, rt_y2,
; rt_pw, rt_ph, rt_c) and give results in D.  All of them keep U and Y.
; ---------------------------------------------------------------------------

; --- the direct page ---------------------------------------------------------------
rt_x     equ    DPAGE+$00               ; arguments
rt_y     equ    DPAGE+$02
rt_x2    equ    DPAGE+$04
rt_y2    equ    DPAGE+$06
rt_pw    equ    DPAGE+$08
rt_ph    equ    DPAGE+$0A
rt_c     equ    DPAGE+$0C               ; a colour (low byte), or a frame
rt_c2    equ    DPAGE+$0E               ; a second colour: text's background
rt_t0    equ    DPAGE+$10               ; scratch, 16 bytes
rt_t1    equ    DPAGE+$12
rt_t2    equ    DPAGE+$14
rt_t3    equ    DPAGE+$16
rt_t4    equ    DPAGE+$18
rt_t5    equ    DPAGE+$1A
rt_t6    equ    DPAGE+$1C
rt_t7    equ    DPAGE+$1E
rt_draw  equ    DPAGE+$20               ; the page drawn on
rt_show  equ    DPAGE+$22               ; ... and the page shown
rt_frames equ   DPAGE+$24               ; counted by the 60 Hz interrupt
rt_seed  equ    DPAGE+$26
rt_bass  equ    DPAGE+$28               ; BASIC's stack
rt_oirq  equ    DPAGE+$2A               ; BASIC's IRQ jump (3)
rt_off22 equ    DPAGE+$2D               ; BASIC's $FF22
rt_npg   equ    DPAGE+$2E               ; pages: 1 or 2
rt_css   equ    DPAGE+$2F
; the mode, copied from its descriptor
rt_kind  equ    DPAGE+$30               ; 0 bitmap 1 SG4 2 SG8/12/24 3 SG6 4 text
rt_xsh   equ    DPAGE+$31               ; bitmap: log2 of pixels a byte
rt_bpr   equ    DPAGE+$32               ; bytes a row
rt_m22   equ    DPAGE+$33               ; $FF22 bits 7-4
rt_samv  equ    DPAGE+$34
rt_mw    equ    DPAGE+$35               ; width and height, in pixels or blocks (2+2)
rt_mh    equ    DPAGE+$37
rt_psz   equ    DPAGE+$39               ; bytes a page (2)
rt_per   equ    DPAGE+$3B               ; SG8/12/24: byte rows a character cell
rt_bpp   equ    DPAGE+$3C
rt_pmask equ    DPAGE+$3D               ; bitmap: pixels a byte, less one
rt_rows  equ    DPAGE+$3E               ; byte rows a page
rt_tw    equ    DPAGE+$3F               ; a font character's width: 4
rt_num   equ    DPAGE+$40               ; a number as text (8)
rt_s0    equ    DPAGE+$48               ; sprites' scratch, 16 bytes
rt_s1    equ    DPAGE+$4A
rt_s2    equ    DPAGE+$4C
rt_s3    equ    DPAGE+$4E
rt_s4    equ    DPAGE+$50
rt_s5    equ    DPAGE+$52
rt_s6    equ    DPAGE+$54
rt_s7    equ    DPAGE+$56
rt_r0    equ    DPAGE+$60               ; rt_rect's own (it calls rt_pset)
rt_r1    equ    DPAGE+$62
rt_r2    equ    DPAGE+$64
rt_r3    equ    DPAGE+$66
rt_r4    equ    DPAGE+$68
rt_r5    equ    DPAGE+$6A               ; rt_rect's byte count and shift count
rt_r6    equ    DPAGE+$6C
; DPAGE+$70-$75: COLOR and TEXTCOLOR (the compiler's); variables from $80
rt_swap  equ    DPAGE+$76               ; ARTIFACT 1: blue and orange swapped
rt_art   equ    DPAGE+$78               ; the mode is RG6A (PMODE 4, artifacts)
rt_xv    equ    DPAGE+$7A               ; a value going into extra memory
rt_vc    equ    DPAGE+$7C               ; VIEW: the column in its slot
rt_vs    equ    DPAGE+$7D               ; VIEW: the first slot
rt_vr    equ    DPAGE+$7E               ; VIEW: the row's offset (2) -- at $7E-$7F

; --- the hardware ------------------------------------------------------------------
PIA0A    equ    $FF00                   ; keyboard rows, joystick comparator
PIA0AC   equ    $FF01
PIA0B    equ    $FF02                   ; keyboard columns
PIA0BC   equ    $FF03
PIA1A    equ    $FF20                   ; the DAC, bits 7-2
PIA1B    equ    $FF22                   ; the VDG's mode
PIA1BC   equ    $FF23
SAMV0    equ    $FFC0
SAMF0    equ    $FFC6
SAMTY0   equ    $FFDE
XHI      equ    $FF50                   ; the CoCo2 Nano's extra memory port
XMID     equ    $FF51
XLO      equ    $FF52
XDATA    equ    $FF53
IRQVEC   equ    $010C                   ; the IRQ's jump, in page 1

; --- start-up and the end -------------------------------------------------------------
; rt_init: called once, with the game's stack and direct page set
rt_init  ldx    #DPAGE                  ; the direct page 0 ...
rti1     clr    ,x+
         cmpx   #DPAGE+256
         blo    rti1
         ldx    #bss                    ; ... and the variables past the code
rti1b    cmpx   #BSSEND
         bhs    rti1c
         clr    ,x+
         bra    rti1b
rti1c
         lda    PIA1B
         sta    <rt_off22
         ldx    #IRQVEC                 ; BASIC's IRQ jump kept, ours in
         ldd    ,x
         std    <rt_oirq
         lda    2,x
         sta    <rt_oirq+2
         lda    #$7E
         sta    ,x
         ldd    #rt_irq
         std    1,x
         ldd    #$ACE1
         std    <rt_seed
         lda    #1
         sta    <rt_npg
         lda    #4
         sta    <rt_tw
         lda    #$FF                    ; no keyboard column driven
         sta    PIA0B
         ifeq   MEMMODEL-1
         sta    SAMTY0+1                ; 64K: the ROMs out, all RAM, and
         ldx    #$8000                  ; what the game keeps up there 0
rti2     cmpx   #HIEND
         bhs    rti3
         clr    ,x+
         bra    rti2
rti3
         endc
         rts

; rt_end: back to BASIC, as the game found it
rt_end   orcc   #$50
         ifeq   MEMMODEL-1
         sta    SAMTY0                  ; the ROMs back first
         endc
         ldx    #IRQVEC
         ldd    <rt_oirq
         std    ,x
         lda    <rt_oirq+2
         sta    2,x
         lda    PIA1BC                  ; sound off
         anda   #$F7
         sta    PIA1BC
         lda    #$FF
         sta    PIA0B
         clra                           ; the text screen at $0400
         lbsr   rt_setv
         lda    #$0400/512
         lbsr   rt_setf
         lda    <rt_off22
         anda   #$07                    ; (text: A/G, GM and CSS 0)
         sta    PIA1B
         lds    <rt_bass
         puls   cc,a,b,dp,x,y,u,pc      ; (what EXEC's caller had)

; the 60 Hz field interrupt: count it
rt_irq   lda    PIA0B                   ; (reading the port clears it)
         inc    <rt_frames+1
         bne    rti9
         inc    <rt_frames
rti9     rti

; rt_setv: the SAM's V bits from A.  rt_setf: its F bits (the screen's
; address / 512) from A.
rt_setv  ldx    #SAMV0
         ldb    #3
         bra    rsb1
rt_setf  ldx    #SAMF0
         ldb    #7
rsb1     lsra
         bcc    rsb2
         sta    1,x                     ; (the value written does not matter)
         bra    rsb3
rsb2     sta    ,x
rsb3     leax   2,x
         decb
         bne    rsb1
         rts

; --- modes --------------------------------------------------------------------------
; rt_mode: X the mode's descriptor (14 bytes, laid out as rt_kind on), rt_c
; the colour set, rt_c2 the pages (1 or 2).  The first page is shown; with
; two, the second is drawn on, and FLIP swaps them.
rt_mode  pshs   u
         bsr    rtm0
         puls   u,pc
rtm0     ldu    #rt_kind
         ldb    #15
rtm1     lda    ,x+
         sta    ,u+
         decb
         bne    rtm1
         clr    <rt_art                 ; RG6A: RG6 ($F0) at 2 bits a pixel
         lda    <rt_m22
         cmpa   #$F0
         bne    rtm1b
         lda    <rt_bpp
         cmpa   #2
         bne    rtm1b
         inc    <rt_art
rtm1b
         ldb    <rt_c+1
         andb   #1
         stb    <rt_css
         lda    <rt_c2+1
         sta    <rt_npg
         lda    PIA1B                   ; the VDG: A/G, GM, CSS
         anda   #$07
         ora    <rt_m22
         tst    <rt_css
         beq    rtm2
         ora    #$08
rtm2     sta    PIA1B
         lda    <rt_samv
         lbsr   rt_setv
         ldd    #VIDBASE
         std    <rt_show
         std    <rt_draw
         lda    <rt_npg
         cmpa   #2
         bne    rtm3
         ldd    #PAGE1
         std    <rt_draw
rtm3     lda    <rt_show
         lsra
         lbra   rt_setf

; rt_flip: show the page just drawn, at the start of the next frame, and draw
; on the other.  With one page it only waits for the frame.
rt_flip  bsr    rt_vsync
         lda    <rt_npg
         cmpa   #2
         bne    rfl9
         ldd    <rt_draw
         ldx    <rt_show
         std    <rt_show
         stx    <rt_draw
         lsra
         lbra   rt_setf
rfl9     rts

; rt_vsync: until the next frame starts.  rt_wait: D frames.
rt_vsync ldd    <rt_frames
rvs1     cmpd   <rt_frames
         beq    rvs1
         rts
rt_wait  addd   <rt_frames
         std    <rt_t0
rwt1     ldd    <rt_frames
         subd   <rt_t0
         bmi    rwt1
         rts

; rt_fill: the colour rt_c as a whole byte of the mode, in B (X kept)
rt_fill  pshs   x
         bsr    rfi0
         puls   x,pc
rfi0     ldb    <rt_c+1
         bsr    rt_hue
         lda    <rt_kind
         bne    rfi2
         lda    <rt_bpp                 ; bitmap
         cmpa   #2
         bne    rfi1
         andb   #3
         ldx    #rt_fill2
         ldb    b,x
         rts
rfi1     andb   #1
         negb                           ; 0 or $FF
         rts
rfi2     cmpa   #3
         bne    rfi4
         tstb                           ; SG6: 0 off, 1 bit 6 clear, 2 set
         beq    rfi3
         decb
         lslb
         lslb
         lslb
         lslb
         lslb
         lslb
         orb    #$BF
         rts
rfi3     ldb    #$80
         rts
rfi4     tstb                           ; SG4, SG8-24, text
         bne    rfi5
         ldb    #$80
         cmpa   #4
         bne    rfi6
         ldb    #$60                    ; text: a space
rfi6     rts
rfi5     decb
         andb   #7
         lslb
         lslb
         lslb
         lslb
         orb    #$8F
         rts
rt_fill2 fcb    $00,$55,$AA,$FF

; rt_hue: colour B as the screen shows it: in RG6A with ARTIFACT 1, colours 1
; and 2 change places (and back again: POINT uses it too)
rt_hue   tst    <rt_art
         beq    rhu9
         tst    <rt_swap+1
         beq    rhu9
         cmpb   #1
         bne    rhu1
         ldb    #2
         rts
rhu1     cmpb   #2
         bne    rhu9
         ldb    #1
rhu9     rts

; rt_cls: the page drawn on, all colour rt_c
rt_cls   bsr    rt_fill
         tfr    b,a
         ldx    <rt_draw
         ldy    <rt_psz
rcl1     std    ,x++
         std    ,x++
         std    ,x++
         std    ,x++
         leay   -8,y
         bne    rcl1
         rts

; --- pixels -----------------------------------------------------------------------
; rt_clip: C set if (rt_x, rt_y) is off the screen
rt_clip  ldd    <rt_x
         bmi    rcp9
         cmpd   <rt_mw
         bge    rcp9
         ldd    <rt_y
         bmi    rcp9
         cmpd   <rt_mh
         bge    rcp9
         andcc  #$FE
         rts
rcp9     orcc   #1
         rts

; rt_where: (rt_x, rt_y) to X the byte and A its mask (bitmap and
; semigraphics alike); B the semigraphics byte row's half (0 top).
rt_where lda    <rt_kind
         bne    rwh2
         lda    <rt_y+1                 ; bitmap: y x bytes a row + x / pixels
         ldb    <rt_bpr
         mul
         addd   <rt_draw
         tfr    d,x
         ldb    <rt_x+1
         lda    <rt_xsh
rwh1     lsrb
         deca
         bne    rwh1
         abx
         ldb    <rt_x+1                 ; the mask, by the pixel in the byte
         andb   <rt_pmask
         pshs   x
         ldx    #rt_m2
         lda    <rt_bpp
         cmpa   #2
         beq    rwh1b
         ldx    #rt_m1
rwh1b    lda    b,x
         puls   x,pc
rwh2     cmpa   #3
         beq    rwh6
         ldb    <rt_y+1                 ; semigraphics 4 / text: 2 rows a byte
         cmpa   #2
         beq    rwh3
         lsrb                           ; B the byte row, A the half
         lda    <rt_y+1
         anda   #1
         bra    rwh5
rwh3     lda    <rt_y+1                 ; SG8-24: a row a byte row; the half
rwh4     cmpa   <rt_per                 ; is where it falls in its cell
         blo    rwh4b
         suba   <rt_per
         bra    rwh4
rwh4b    pshs   b
         ldb    <rt_per
         lsrb
         pshs   b
         cmpa   ,s+
         puls   b
         lda    #0
         blo    rwh5
         lda    #1
rwh5     pshs   a
         lda    #32
         mul
         addd   <rt_draw
         tfr    d,x
         ldb    <rt_x+1
         lsrb
         abx
         puls   a                       ; half x 2 + left/right
         lsla
         ldb    <rt_x+1
         andb   #1
         pshs   b
         adda   ,s+
         ldb    #8                      ; mask $08 >> that
rwh5b    tsta
         beq    rwh5c
         lsrb
         deca
         bra    rwh5b
rwh5c    tfr    b,a
         rts
rwh6     lda    <rt_y+1                 ; SG6: 3 rows a byte
         clrb
rwh7     cmpa   #3
         blo    rwh8
         suba   #3
         incb
         bra    rwh7
rwh8     pshs   a                       ; the row in the byte
         lda    #32
         mul
         addd   <rt_draw
         tfr    d,x
         ldb    <rt_x+1
         lsrb
         abx
         puls   a
         lsla
         ldb    <rt_x+1
         andb   #1
         pshs   b
         adda   ,s+
         ldb    #$20
         bra    rwh5b
rt_m2    fcb    $C0,$30,$0C,$03
rt_m1    fcb    $80,$40,$20,$10,$08,$04,$02,$01

; rt_pset: pixel (rt_x, rt_y) in colour rt_c, on the page drawn on
rt_pset  bsr    rt_clip
         bcs    rps9
         lbsr   rt_where
         sta    <rt_t0                  ; the mask
         ldb    <rt_kind
         bne    rps2
         lbsr   rt_fill                 ; bitmap: (screen & ~mask) | (fill & mask)
         andb   <rt_t0
         stb    <rt_t1
         lda    <rt_t0
         coma
         anda   ,x
         ora    <rt_t1
         sta    ,x
rps9     rts
rps2     lda    ,x                      ; semigraphics: the byte, or an empty one
         bmi    rps3
         lda    #$80
rps3     ldb    <rt_c+1
         bne    rps4
         ldb    <rt_t0                  ; colour 0: the block off
         comb
         pshs   b
         anda   ,s+
         sta    ,x
         rts
rps4     ldb    <rt_kind
         cmpb   #3
         beq    rps6
         anda   #$0F                    ; SG4 / SG8-24: the colour, then the block
         ora    <rt_t0
         ldb    <rt_c+1
         decb
         andb   #7
         lslb
         lslb
         lslb
         lslb
         pshs   b
         ora    ,s+
         ora    #$80
         sta    ,x
         rts
rps6     anda   #$3F                    ; SG6: bit 6 the colour, bit 7 always
         ora    <rt_t0
         ora    #$80
         ldb    <rt_c+1
         cmpb   #2
         bne    rps7
         ora    #$40
rps7     sta    ,x
         rts

; rt_point: the colour of pixel (rt_x, rt_y) in D (0 off the screen)
rt_point lbsr   rt_clip
         bcs    rpo8
         lbsr   rt_where
         ldb    <rt_kind
         bne    rpo4
         ldb    ,x                      ; bitmap: the byte, the pixel moved down
         pshs   b
         lda    <rt_x+1
         anda   <rt_pmask
         pshs   a
         lda    <rt_pmask
         suba   ,s+                     ; pixels to the right of it
         ldb    <rt_bpp
         cmpb   #2
         bne    rpo1
         lsla
rpo1     puls   b
rpo2     tsta
         beq    rpo3
         lsrb
         deca
         bra    rpo2
rpo3     lda    <rt_bpp
         cmpa   #2
         bne    rpo3b
         andb   #3
         bra    rpo3c
rpo3b    andb   #1
rpo3c    lbsr   rt_hue
         clra
         rts
rpo4     pshs   a                       ; semigraphics: off, or its colour
         lda    ,x
         bpl    rpo7
         anda   ,s+
         beq    rpo8
         lda    ,x
         ldb    <rt_kind
         cmpb   #3
         beq    rpo5
         lsra
         lsra
         lsra
         lsra
         anda   #7
         inca
         bra    rpo6
rpo5     anda   #$40                    ; SG6: bit 6
         beq    rpo5b
         lda    #2
         bra    rpo6
rpo5b    lda    #1
rpo6     tfr    a,b
         clra
         rts
rpo7     leas   1,s
rpo8     clra
         clrb
         rts

; --- lines and boxes ---------------------------------------------------------------
         ifne   USE_LINE
; rt_line: (rt_x, rt_y) to (rt_x2, rt_y2), Bresenham; rt_x and rt_y end at
; the far end
rt_line  ldd    <rt_x2                  ; dx = |x2 - x|, sx its sign
         subd   <rt_x
         ldx    #1
         tsta                           ; (LDX set the flags)
         bpl    rln1
         ldx    #-1
         coma
         comb
         addd   #1
rln1     std    <rt_t2                  ; dx
         stx    <rt_t4                  ; sx
         ldd    <rt_y2                  ; dy = -|y2 - y|, sy
         subd   <rt_y
         ldx    #1
         tsta
         bpl    rln2
         ldx    #-1
         bra    rln3
rln2     coma
         comb
         addd   #1
rln3     std    <rt_t3                  ; dy (negative)
         stx    <rt_t5                  ; sy
         addd   <rt_t2
         std    <rt_t6                  ; err = dx + dy
rln4     lbsr   rt_pset
         ldd    <rt_x
         cmpd   <rt_x2
         bne    rln5
         ldd    <rt_y
         cmpd   <rt_y2
         beq    rln9
rln5     ldd    <rt_t6                  ; e2 = 2 err
         lslb
         rola
         std    <rt_t7
         cmpd   <rt_t3                  ; e2 >= dy: x along
         blt    rln6
         ldd    <rt_t6
         addd   <rt_t3
         std    <rt_t6
         ldd    <rt_x
         addd   <rt_t4
         std    <rt_x
rln6     ldd    <rt_t7                  ; e2 <= dx: y along
         cmpd   <rt_t2
         bgt    rln4
         ldd    <rt_t6
         addd   <rt_t2
         std    <rt_t6
         ldd    <rt_y
         addd   <rt_t5
         std    <rt_y
         bra    rln4
rln9     rts
         endc

         ifne   USE_RECT
; rt_rect: the box rt_x, rt_y, rt_pw x rt_ph, filled with colour rt_c,
; clipped to the screen.  Bitmap modes fill whole bytes at a time.
rt_rect  ldd    <rt_x                   ; t0 = left, t1 = right + 1, clipped
         bpl    rre1
         clra
         clrb
rre1     std    <rt_r0
         ldd    <rt_x
         addd   <rt_pw
         cmpd   <rt_mw
         ble    rre2
         ldd    <rt_mw
rre2     std    <rt_r1
         ldd    <rt_y                   ; t2 = top, t3 = bottom + 1
         bpl    rre3
         clra
         clrb
rre3     std    <rt_r2
         ldd    <rt_y
         addd   <rt_ph
         cmpd   <rt_mh
         ble    rre4
         ldd    <rt_mh
rre4     std    <rt_r3
         ldd    <rt_r0
         cmpd   <rt_r1
         bge    rre9
         ldd    <rt_r2
         cmpd   <rt_r3
         bge    rre9
         lbsr   rt_fill
         stb    <rt_r4                  ; the whole-byte colour
         ldd    <rt_r2
         std    <rt_y
rre5     ldd    <rt_r0                  ; a row: from the left edge
         std    <rt_x
rre6     ldd    <rt_x                   ; pixels up to a byte boundary
         cmpd   <rt_r1
         bge    rre8
         lda    <rt_kind
         bne    rre7                    ; (semigraphics: a block at a time)
         ldb    <rt_x+1
         andb   <rt_pmask
         beq    rre6b
rre7     lbsr   rt_pset
         ldd    <rt_x
         addd   #1
         std    <rt_x
         bra    rre6
rre6b    ldd    <rt_r1                  ; whole bytes: (right - x) >> xsh of them
         subd   <rt_x
         lda    <rt_xsh
         sta    <rt_r6+1
         tfr    b,a                     ; (at most 256 pixels: B is enough)
rre6c    lsra
         dec    <rt_r6+1
         bne    rre6c
         sta    <rt_r5+1                ; the count
         beq    rre7                    ; none: the last few pixels
         lbsr   rt_where                ; the first byte
         lda    <rt_r5+1
         ldb    <rt_r4                  ; the colour as a byte
rre6d    stb    ,x+
         deca
         bne    rre6d
         lda    <rt_r5+1                ; x on past them
         ldb    <rt_xsh
rre6e    lsla
         decb
         bne    rre6e
         tfr    a,b
         clra
         addd   <rt_x
         std    <rt_x
         bra    rre6
rre8     ldd    <rt_y
         addd   #1
         std    <rt_y
         cmpd   <rt_r3
         blt    rre5
rre9     rts

; rt_box: the outline of the same box
rt_box   ldd    <rt_x
         std    <rt_s0
         ldd    <rt_y
         std    <rt_s1
         ldd    <rt_pw
         std    <rt_s2
         ldd    <rt_ph
         std    <rt_s3
         ldd    #1                      ; the top
         std    <rt_ph
         lbsr   rt_rect
         ldd    <rt_s0                  ; the bottom
         std    <rt_x
         ldd    <rt_s1
         addd   <rt_s3
         subd   #1
         std    <rt_y
         ldd    #1
         std    <rt_ph
         lbsr   rt_rect
         ldd    <rt_s0                  ; the left
         std    <rt_x
         ldd    <rt_s1
         std    <rt_y
         ldd    #1
         std    <rt_pw
         ldd    <rt_s3
         std    <rt_ph
         lbsr   rt_rect
         ldd    <rt_s0                  ; the right
         addd   <rt_s2
         subd   #1
         std    <rt_x
         ldd    <rt_s1
         std    <rt_y
         ldd    #1
         std    <rt_pw
         ldd    <rt_s3
         std    <rt_ph
         lbra   rt_rect
         endc

; --- sprites ------------------------------------------------------------------------
         ifne   USE_SPRITE
; rt_sprite: X the sprite, at (rt_x, rt_y), frame rt_c.  A sprite is
;   +0 kind  0 masked (each byte a mask then the bits), 1 plain bytes
;   +1 shifts: copies of each frame, one for each pixel offset in a byte
;      (1: it sits on whole bytes)
;   +2 bytes a row of one copy   +3 rows   +4 frames
;   +5 x units: 0 pixels; else whole bytes (semigraphics: character cells)
;   +6 screen byte rows a y unit
;   +7 a table of frames x shifts addresses
; and is drawn clipped to the screen.
rt_sprite pshs  u,y
         bsr    rsp0
         puls   u,y,pc
rsp0     stx    <rt_s0
         ldd    <rt_y                   ; y must be within -255 to 255
         cmpd   #-255
         lblt   rsp99
         cmpd   #255
         lbgt   rsp99
         ldd    <rt_x                   ; the byte column, and the shift
         tst    5,x
         bne    rsp2
         lda    <rt_xsh
         ldx    <rt_x
         stx    <rt_s1
         ldb    <rt_x+1
         andb   <rt_pmask
         stb    <rt_s2+1                ; shift
rsp1     asr    <rt_s1                  ; column = x >> pixels-a-byte bits
         ror    <rt_s1+1
         deca
         bne    rsp1
         ldx    <rt_s0
         bra    rsp3
rsp2     std    <rt_s1                  ; whole bytes: x is the column
         clr    <rt_s2+1
rsp3     lda    1,x                     ; which copy: frame x shifts + shift
         cmpa   #1
         bne    rsp4
         clr    <rt_s2+1
rsp4     ldb    <rt_c+1
         mul
         addb   <rt_s2+1
         adca   #0
         lslb
         rola
         leax   7,x
         ldx    d,x                     ; s3: the copy's bytes
         stx    <rt_s3
         ldx    <rt_s0
         ldb    2,x                     ; s4: bytes a row of it, in the data
         clra
         tst    ,x
         bne    rsp5
         lslb                           ; masked: two a byte
rsp5     std    <rt_s4
         lda    <rt_y+1                 ; the first screen row = y x rows a unit
         ldb    6,x
         mul
         tst    <rt_y                   ; (a negative y: rows from the top)
         bpl    rsp6
         ldb    6,x
         lda    <rt_y+1
         nega
         mul
         coma
         comb
         addd   #1
rsp6     std    <rt_s5                  ; s5 the first row
         ldb    3,x
         clra
         std    <rt_s6                  ; s6 rows
         ldd    <rt_s5                  ; above the top: skip those rows
         bpl    rsp8
rsp7     ldd    <rt_s3
         addd   <rt_s4
         std    <rt_s3
         ldd    <rt_s6
         subd   #1
         lble   rsp99
         std    <rt_s6
         ldd    <rt_s5
         addd   #1
         std    <rt_s5
         bmi    rsp7
rsp8     ldd    <rt_s5                  ; below the bottom: fewer rows
         cmpd   #0
         lblt   rsp99
         addd   <rt_s6
         pshs   d
         ldb    <rt_rows
         clra
         cmpd   ,s
         puls   d
         bge    rsp9
         ldb    <rt_rows
         clra
         subd   <rt_s5
         lble   rsp99
         std    <rt_s6
rsp9     ldd    <rt_s1                  ; columns: s7 the first, t6 how many
         bpl    rsp10
         coma                           ; left of the screen: start inside
         comb
         addd   #1
         bra    rsp11
rsp10    clra
         clrb
rsp11    std    <rt_s7                  ; the first column of the sprite drawn
         ldb    2,x                     ; the last + 1: min(width, bpr - column)
         clra
         std    <rt_t6
         ldb    <rt_bpr
         clra
         subd   <rt_s1
         cmpd   <rt_t6
         bge    rsp12
         std    <rt_t6
rsp12    ldd    <rt_t6
         subd   <rt_s7
         lble   rsp99
         stb    <rt_t7                  ; t7 bytes a row to draw
         ldd    <rt_s7                  ; the source: + first column (x2 masked)
         tst    ,x
         bne    rsp13
         lslb
         rola
rsp13    addd   <rt_s3
         tfr    d,u
         lda    <rt_s5+1                ; the screen: draw + row x bpr + column
         ldb    <rt_bpr
         mul
         addd   <rt_draw
         addd   <rt_s1
         addd   <rt_s7
         tfr    d,x
         ldy    <rt_s0
         lda    ,y                      ; masked or plain
         sta    <rt_t5
         clr    <rt_t4                  ; RG6A with ARTIFACT 1: every pair of
         ifne   USE_ART                 ; bits 01 <-> 10 on the way
         tst    <rt_art
         beq    rsp13b
         tst    <rt_swap+1
         beq    rsp13b
         inc    <rt_t4
         ldy    #rt_swtab+128
rsp13b
         endc
rsp14    pshs   x,u                     ; a row
         ldb    <rt_t7
         ifne   USE_ART
         tst    <rt_t4
         bne    rsp18
         endc
         tst    <rt_t5
         bne    rsp16
rsp15    lda    ,x                      ; masked: (screen & mask) | bits
         anda   ,u+
         ora    ,u+
         sta    ,x+
         decb
         bne    rsp15
         bra    rsp17
rsp16    lda    ,u+                     ; plain: copied
         sta    ,x+
         decb
         bne    rsp16
         ifne   USE_ART
         bra    rsp17
rsp18    stb    <rt_t3                  ; swapped: the count in t3
         tst    <rt_t5
         bne    rsp20
rsp19    lda    ,u+                     ; masked: (screen & mask) | swap(bits)
         anda   ,x
         sta    <rt_t1
         ldb    ,u+
         eorb   #$80                    ; (B,Y is a signed offset: Y is the
         ldb    b,y                     ; table's middle)
         orb    <rt_t1
         stb    ,x+
         dec    <rt_t3
         bne    rsp19
         bra    rsp17
rsp20    ldb    ,u+                     ; plain: swap(bits)
         eorb   #$80
         ldb    b,y
         stb    ,x+
         dec    <rt_t3
         bne    rsp20
         endc
rsp17    puls   x,u
         ldb    <rt_bpr
         abx
         ldd    <rt_s4
         leau   d,u
         ldd    <rt_s6
         subd   #1
         std    <rt_s6
         bne    rsp14
rsp99    rts
         endc

; --- text ---------------------------------------------------------------------------
; rt_text: the string at X (ending 0) at (rt_x, rt_y): in the text modes a
; character cell (32 x 16), elsewhere in pixels with the 3 x 5 font in colour
; rt_c (and its background colour rt_c2 if that is not 255).  rt_x steps on
; past it.
rt_text  lda    <rt_kind
         cmpa   #4
         beq    rtx0
         cmpa   #1
         bne    rtx5
rtx0     lda    <rt_y+1                 ; the text screen's own characters
         ldb    #32
         mul
         addd   <rt_draw
         addd   <rt_x
         tfr    d,u
rtx1     lda    ,x+
         beq    rtx9
         ldb    <rt_x+1
         cmpb   #32
         bhs    rtx3
         cmpa   #$60                    ; lower case as upper
         blo    rtx2
         anda   #$DF
rtx2     cmpa   #$40                    ; ASCII to the VDG's: $20-$3F go
         bhs    rtx2b                   ; to $60-$7F, $40-$5F stay
         ora    #$40
         bra    rtx2c
rtx2b    anda   #$7F
rtx2c    sta    ,u
rtx3     leau   1,u
         inc    <rt_x+1
         bra    rtx1
rtx9     rts
rtx5
         ifne   USE_FONT
rtx6     lda    ,x+                     ; the font, a pixel at a time
         beq    rtx9
         pshs   x
         lbsr   rt_glyph
         puls   x
         ldd    <rt_x
         addb   <rt_tw
         adca   #0
         std    <rt_x
         bra    rtx6
         else
         rts
         endc

         ifne   USE_FONT
; rt_glyph: character A at (rt_x, rt_y), 3 x 5 in a 4 x 6 cell.  Its state
; is in the sprite scratch (s0-s3), which rt_pset and rt_rect leave alone.
rt_glyph cmpa   #$60
         blo    rgl1
         anda   #$DF
rgl1     suba   #32
         cmpa   #64
         blo    rgl2
         lda    #31                     ; past the font: ?
rgl2     lsla
         ldx    #rt_font
         ldd    a,x                     ; 15 bits, the top row first
         std    <rt_s2
         ldd    <rt_x
         std    <rt_s0
         ldd    <rt_y
         std    <rt_s1
         lda    <rt_c2+1                ; a background?
         cmpa   #255
         beq    rgl3
         ldd    <rt_c
         pshs   d
         ldd    <rt_c2
         std    <rt_c
         ldd    #4
         std    <rt_pw
         ldd    #6
         std    <rt_ph
         lbsr   rt_rect
         puls   d
         std    <rt_c
         ldd    <rt_s0
         std    <rt_x
         ldd    <rt_s1
         std    <rt_y
rgl3     lda    #5                      ; rows
         sta    <rt_s3
rgl4     ldd    <rt_s0
         std    <rt_x
         lda    #3
         sta    <rt_s3+1
rgl5     lsl    <rt_s2+1                ; the next bit, from the top
         rol    <rt_s2
         bcc    rgl6
         lbsr   rt_pset
rgl6     ldd    <rt_x
         addd   #1
         std    <rt_x
         dec    <rt_s3+1
         bne    rgl5
         ldd    <rt_y
         addd   #1
         std    <rt_y
         dec    <rt_s3
         bne    rgl4
         ldd    <rt_s0
         std    <rt_x
         ldd    <rt_s1
         std    <rt_y
         rts
         endc

; rt_numtx: D as a signed number in rt_num (ending 0); X at it
rt_numtx clr    <rt_t3                  ; negative?
         std    <rt_t0
         bpl    rnt0
         coma
         comb
         addd   #1
         std    <rt_t0
         inc    <rt_t3
rnt0     ldx    #rt_num+7
         clr    ,x
rnt1     clra                           ; t0 / 10: the remainder in A
         ldb    #16
         stb    <rt_t1
rnt2     lsl    <rt_t0+1
         rol    <rt_t0
         rola
         cmpa   #10
         blo    rnt3
         suba   #10
         inc    <rt_t0+1
rnt3     dec    <rt_t1
         bne    rnt2
         adda   #'0'
         sta    ,-x
         ldd    <rt_t0
         bne    rnt1
         tst    <rt_t3
         beq    rnt4
         lda    #'-'
         sta    ,-x
rnt4     rts

; --- input --------------------------------------------------------------------------
; rt_key: A the column to drive low ($FF02), B its row bit ($FF00); D -1 if
; that key is down, else 0
rt_key   sta    PIA0B
         andb   PIA0A
         lda    #$FF
         sta    PIA0B
         tstb
         bne    rky1
         ldd    #-1
         rts
rky1     clra
         clrb
         rts
; rt_anyk: -1 if any key is down
rt_anyk  clr    PIA0B
         lda    PIA0A
         ldb    #$FF
         stb    PIA0B
         ora    #$80
         inca
         beq    rky1
         ldd    #-1
         rts

         ifne   USE_JOY
; rt_joy: B the axis (0 right across, 1 right up/down, 2 left across, 3 left
; up/down) to D 0-63, by halving the DAC against the stick
rt_joy   lda    PIA0AC                  ; the analogue switch: SEL1, SEL2
         anda   #$F7
         bitb   #1
         beq    rjy1
         ora    #$08
rjy1     sta    PIA0AC
         lda    PIA0BC
         anda   #$F7
         bitb   #2
         beq    rjy2
         ora    #$08
rjy2     sta    PIA0BC
         clr    <rt_t0                  ; the answer, in bits 7-2
         lda    #$80
         sta    <rt_t0+1                ; the bit being tried
rjy3     lda    <rt_t0
         ora    <rt_t0+1
         pshs   a
         ora    #$02                    ; (RS-232 out idle)
         sta    PIA1A
         nop                            ; the comparator settles
         nop
         lda    PIA0A
         puls   a
         bpl    rjy4                    ; the stick is lower: not this bit
         sta    <rt_t0
rjy4     lsr    <rt_t0+1
         lda    <rt_t0+1
         cmpa   #$02
         bhi    rjy3
         ldb    <rt_t0
         lsrb
         lsrb
         clra
         rts
; rt_fire: B 0 the right button, 1 the left: D -1 while it is pressed
rt_fire  lda    #$FF
         sta    PIA0B
         lda    PIA0A
         tstb
         beq    rfr1
         lsra
rfr1     lsra
         lbcs   rky1
         ldd    #-1
         rts
         endc

; --- sound ----------------------------------------------------------------------------
         ifne   USE_SOUND
; rt_sound: a tone of pitch rt_x (1 low - 255 high) for rt_y frames
rt_sound lda    PIA0AC                  ; the DAC to the speaker
         anda   #$F7
         sta    PIA0AC
         lda    PIA0BC
         anda   #$F7
         sta    PIA0BC
         lda    PIA1BC
         ora    #$08
         sta    PIA1BC
         ldd    <rt_frames
         addd   <rt_y
         std    <rt_t0
         ldb    <rt_x+1
         negb                           ; the half-period: 256 - pitch
         stb    <rt_t1
rsn1     lda    #$FE                    ; high
         sta    PIA1A
         ldb    <rt_t1
rsn2     decb
         bne    rsn2
         lda    #$02                    ; low
         sta    PIA1A
         ldb    <rt_t1
rsn3     decb
         bne    rsn3
         ldd    <rt_frames
         subd   <rt_t0
         bmi    rsn1
         lda    PIA1BC
         anda   #$F7
         sta    PIA1BC
         rts
         endc

; --- numbers -----------------------------------------------------------------------
; rt_mul: D = rt_t0 x D (16 bits)
rt_mul   std    <rt_t1
         lda    <rt_t0+1                ; aL x bL
         ldb    <rt_t1+1
         mul
         std    <rt_t2
         lda    <rt_t0                  ; + (aH x bL + aL x bH) << 8
         ldb    <rt_t1+1
         mul
         addb   <rt_t2
         stb    <rt_t2
         lda    <rt_t0+1
         ldb    <rt_t1
         mul
         addb   <rt_t2
         stb    <rt_t2
         ldd    <rt_t2
         rts

         ifne   USE_DIV
; rt_div: D = rt_t0 / D, rt_mod: the remainder (signed: the remainder has the
; sign of rt_t0).  Dividing by 0 gives 0.
rt_div   bsr    rt_dvm
         ldd    <rt_t0
         rts
rt_mod   bsr    rt_dvm
         ldd    <rt_t2
         rts
rt_dvm   std    <rt_t1                  ; divisor
         clr    <rt_t3                  ; signs: bit 0 the quotient's, bit 1
         tst    <rt_t0                  ; the remainder's
         bpl    rdv1
         ldd    <rt_t0
         coma
         comb
         addd   #1
         std    <rt_t0
         lda    #3
         sta    <rt_t3
rdv1     ldd    <rt_t1
         bne    rdv1b
         std    <rt_t0                  ; / 0: 0, remainder 0
         std    <rt_t2
         rts
rdv1b    bpl    rdv2
         coma
         comb
         addd   #1
         std    <rt_t1
         lda    <rt_t3
         eora   #1
         sta    <rt_t3
rdv2     clra                           ; t2 the remainder, t0 the quotient
         clrb
         std    <rt_t2
         lda    #16
         sta    <rt_t3+1
rdv3     lsl    <rt_t0+1
         rol    <rt_t0
         rol    <rt_t2+1
         rol    <rt_t2
         ldd    <rt_t2
         subd   <rt_t1
         blo    rdv4
         std    <rt_t2
         inc    <rt_t0+1
rdv4     dec    <rt_t3+1
         bne    rdv3
         lda    <rt_t3
         bita   #1
         beq    rdv5
         ldd    <rt_t0
         coma
         comb
         addd   #1
         std    <rt_t0
rdv5     lda    <rt_t3
         bita   #2
         beq    rdv6
         ldd    <rt_t2
         coma
         comb
         addd   #1
         std    <rt_t2
rdv6     rts
         endc

; rt_rnd: D = a random number 0 to D-1 (D 0: any 16 bits): xorshift 7,9,8
rt_rnd   pshs   d
         ldd    <rt_seed                ; x ^= x << 7
         lslb
         rola
         lslb
         rola
         lslb
         rola
         lslb
         rola
         lslb
         rola
         lslb
         rola
         lslb
         rola
         eora   <rt_seed
         eorb   <rt_seed+1
         std    <rt_seed
         lsra                           ; x ^= x >> 9
         tfr    a,b
         clra
         eora   <rt_seed
         eorb   <rt_seed+1
         std    <rt_seed
         tfr    b,a                     ; x ^= x << 8
         clrb
         eora   <rt_seed
         eorb   <rt_seed+1
         std    <rt_seed
         puls   d
         cmpd   #0
         beq    rrn9
         pshs   d
         ldd    <rt_seed
         anda   #$7F                    ; (positive: so is the remainder)
         std    <rt_t0
         puls   d
         lbra   rt_mod
rrn9     ldd    <rt_seed
         rts

; --- screen slots ----------------------------------------------------------------
         ifne   USE_SLOTS
; rt_ssave: the page drawn on to slot D.  rt_sload: slot D back onto it.
         ifeq   MEMMODEL-2
; ... in the CoCo2 Nano's extra memory: slot n at $0FE000 - n x $2000
rt_sadr  andb   #$7F                    ; the port's address for slot B
         lda    #$7F
         pshs   b
         suba   ,s+
         pshs   a
         lsra
         lsra
         lsra
         sta    XHI
         puls   a
         anda   #7
         lsla
         lsla
         lsla
         lsla
         lsla
         clrb
         std    XMID                    ; $FF52 last: the first byte comes
         rts
rt_ssave pshs   u,y
         bsr    rt_sadr
         ldx    <rt_draw
         ldy    <rt_psz
         ldu    #XDATA
rss1     ldd    ,x++
         sta    ,u
         stb    ,u
         ldd    ,x++
         sta    ,u
         stb    ,u
         leay   -4,y
         bne    rss1
         puls   u,y,pc
rt_sload pshs   u,y
         bsr    rt_sadr
         ldx    <rt_draw
         ldy    <rt_psz
         ldu    #XDATA
rsl1     lda    ,u
         ldb    ,u
         std    ,x++
         lda    ,u
         ldb    ,u
         std    ,x++
         leay   -4,y
         bne    rsl1
         puls   u,y,pc
         else
; ... in RAM: slot n at SLOTBASE + n x SLOTSIZE (n past NSLOTS: nothing)
rt_sadr  cmpd   #NSLOTS
         bhs    rsa9
         pshs   d
         ldd    #SLOTSIZE
         std    <rt_t0
         puls   d
         lbsr   rt_mul
         addd   #SLOTBASE
         tfr    d,x
         andcc  #$FE
         rts
rsa9     orcc   #1
         rts
rt_ssave pshs   u,y
         bsr    rt_sadr
         bcs    rss9
         ldu    <rt_draw
         ldy    <rt_psz
rss1     ldd    ,u++
         std    ,x++
         ldd    ,u++
         std    ,x++
         leay   -4,y
         bne    rss1
rss9     puls   u,y,pc
rt_sload pshs   u,y
         bsr    rt_sadr
         bcs    rsl9
         ldu    <rt_draw
         ldy    <rt_psz
rsl1     ldd    ,x++
         std    ,u++
         ldd    ,x++
         std    ,u++
         leay   -4,y
         bne    rsl1
rsl9     puls   u,y,pc
         endc
         endc

         ifne   USE_XMEM
; rt_xpoke: byte rt_c into extra memory bank rt_x (0-15), address rt_y.
; rt_xpeek: the byte there, in D.
rt_xadr  lda    <rt_x+1
         anda   #$0F
         sta    XHI
         ldd    <rt_y
         std    XMID
         rts
rt_xpoke bsr    rt_xadr
         lda    <rt_c+1
         sta    XDATA
         rts
rt_xpeek bsr    rt_xadr
         nop                            ; (the byte is fetched meanwhile)
         ldb    XDATA
         clra
         rts
         endc

; --- worlds wider than the screen ------------------------------------------------
         ifne   USE_VIEW
; rt_view: slots 0, 1, 2 ... side by side are one wide world; the page drawn on
; gets the screen's width of it starting D pixels in (to the byte).  Each row
; is the end of a row of one slot and the start of the next's.
rt_view  pshs   u,y
         std    <rt_t1                  ; x, in pixels (no negatives)
         bpl    rvw0
         clr    <rt_t1
         clr    <rt_t1+1
rvw0     lda    #1                      ; pixels to bytes: semigraphics 2 blocks
         ldb    <rt_kind                ; a byte, bitmaps 2^xsh pixels
         bne    rvw1
         lda    <rt_xsh
rvw1     sta    <rt_t0
         ldd    <rt_t1
rvw2     lsra
         rorb
         dec    <rt_t0
         bne    rvw2
         std    <rt_t1                  ; the byte column
         clr    <rt_vs                  ; slot = column / bpr, the rest the column
         ldb    <rt_bpr
         clra
         std    <rt_t0
         ldd    <rt_t1
rvw3     cmpd   <rt_t0
         blo    rvw4
         subd   <rt_t0
         inc    <rt_vs
         bra    rvw3
rvw4     stb    <rt_vc
         clr    <rt_vr
         clr    <rt_vr+1
         ldx    <rt_draw
         lda    <rt_rows
         sta    <rt_s0                  ; rows left
rvw5     ldb    <rt_bpr                 ; this row: bpr - c bytes from slot s at r + c
         subb   <rt_vc
         stb    <rt_s1
         lda    <rt_vs
         ldb    <rt_vc
         lbsr   rvcopy
         ldb    <rt_vc                  ; then c bytes from slot s + 1 at r
         beq    rvw6
         stb    <rt_s1
         lda    <rt_vs
         inca
         clrb
         lbsr   rvcopy
rvw6     ldb    <rt_bpr
         clra
         addd   <rt_vr
         std    <rt_vr
         dec    <rt_s0
         bne    rvw5
         puls   u,y,pc

; rvcopy: rt_s1 bytes from slot A at offset rt_vr + B to X (X steps on)
         ifeq   MEMMODEL-2
rvcopy   pshs   b                       ; the extra memory: unit $7F - slot
         anda   #$7F
         pshs   a
         lda    #$7F
         suba   ,s+
         pshs   a
         lsra
         lsra
         lsra
         sta    XHI
         puls   a
         anda   #7
         lsla
         lsla
         lsla
         lsla
         lsla
         sta    <rt_t4                  ; bits 15-13 of the address
         puls   b
         clra
         addd   <rt_vr                  ; + the offset (below $2000)
         ora    <rt_t4
         std    XMID
         ldu    #XDATA
         ldb    <rt_s1
rvc1     lda    ,u
         sta    ,x+
         decb
         bne    rvc1
         rts
         else
rvcopy   pshs   b                       ; RAM: SLOTBASE + slot x SLOTSIZE
         cmpa   #NSLOTS                 ; (a slot that is not there: skipped)
         blo    rvc0
         puls   b
         ldb    <rt_s1
         abx
         rts
rvc0     tfr    a,b
         clra
         pshs   x
         pshs   d
         ldd    #SLOTSIZE
         std    <rt_t0
         puls   d
         lbsr   rt_mul
         addd   #SLOTBASE
         addd   <rt_vr
         puls   x
         tfr    d,u
         puls   b
         leau   b,u                     ; (B below 32)
         ldb    <rt_s1
rvc2     lda    ,u+
         sta    ,x+
         decb
         bne    rvc2
         rts
         endc
         endc

; --- arrays kept in the CoCo2 Nano's extra memory ---------------------------------
         ifne   USE_XARR
; X the array's 3-byte base, D the element.  rt_xget / rt_xput: words;
; rt_xgetb / rt_xputb: bytes.  rt_xv the value to put.
rt_xget  lslb
         rola
         bsr    rxa
         lda    XDATA
         ldb    XDATA
         rts
rt_xgetb bsr    rxa
         ldb    XDATA
         clra
         rts
rt_xput  lslb
         rola
         bsr    rxa
         lda    <rt_xv
         sta    XDATA
         lda    <rt_xv+1
         sta    XDATA
         rts
rt_xputb bsr    rxa
         lda    <rt_xv+1
         sta    XDATA
         rts
rxa      addd   1,x                     ; the address: base + D (24 bits)
         pshs   d
         lda    ,x
         adca   #0
         sta    XHI
         puls   d
         std    XMID                    ; $FF52 last: the byte there comes
         rts
; rt_xclr: XSIZE bytes from address 0, all 0 (the arrays start empty)
rt_xclr  clr    XHI
         clr    XMID
         clr    XLO
         ldd    #XSIZE&$FFFF
         std    <rt_t0
         lda    #XSIZE>>16
         sta    <rt_t1
         ldu    #XDATA
rxc1     ldd    <rt_t0
         bne    rxc2
         tst    <rt_t1
         beq    rxc9
         dec    <rt_t1
rxc2     subd   #1
         std    <rt_t0
         clra                           ; (not CLR: that reads the port first,
         sta    ,u                      ; and a read steps the address)
         bra    rxc1
rxc9     rts
         endc
