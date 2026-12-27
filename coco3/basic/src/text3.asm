; ---------------------------------------------------------------------------
; text3.asm -- the CoCo 3's 40- and 80-column screens, and the statements
; for its text and palette: WIDTH LOCATE ATTR HSTAT PALETTE RGB CMP, CLS
; ---------------------------------------------------------------------------
; Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
;
; The screen is 24 rows of a character and its attribute, at physical
; $6C000 (block $36), where every CoCo 3 BASIC keeps it.  An attribute is
; blink (7), underline (6), the foreground's palette slot 8-15 (5-3) and the
; background's 0-7 (2-0).  The cursor is H.CURX, H.CURY.
HTXBLK  equ     $36

; HCELLS: D the cells: 960 or 1920
HCELLS  lda     H.WIDTH
        ldb     #24
        mul
        rts
; HCURID: D the cursor's cell
HCURID  lda     H.CURY
        ldb     H.WIDTH
        mul
        addb    H.CURX
        adca    #0
        rts
; HSETID: the cursor to cell D (kept)
HSETID  pshs    d
        clr     H.CURY
t3_hsi1    subb    H.WIDTH                 ; rows off the top of it
        sbca    #0
        lbcs     t3_hsi2
        inc     H.CURY
        lbra     t3_hsi1
t3_hsi2    addb    H.WIDTH
        stb     H.CURX
        puls    d,pc
; HSPUT: character A into cell X, in the attribute H.ATTR
HSPUT   pshs    d,x
        tfr     x,d
        aslb
        rola
        addd    #WINDOW
        tfr     d,x
        lda     #HTXBLK
        lbsr    MAPWIN
        lda     ,s
        ldb     H.ATTR
        std     ,x
        lbsr    UNMAP
        puls    d,x,pc
; HSCRL: the screen up a row, the bottom row blank
HSCRL   pshs    d,x,y,u
        lda     #HTXBLK
        lbsr    MAPWIN
        ldb     H.WIDTH                 ; a row's bytes: 80 or 160
        clra
        aslb
        rola
        pshs    d
        ldx     #WINDOW
        leau    d,x                     ; from the second row
        lbsr    HCELLS
        aslb
        rola
        subd    ,s                      ; all but a row's bytes move
        tfr     d,y
t3_hsc1    ldd     ,u++
        std     ,x++
        leay    -2,y
        lbne     t3_hsc1
        puls    y                       ; the bottom row, blank
        lda     #' '
        ldb     H.ATTR
t3_hsc2    std     ,x++
        leay    -2,y
        lbne     t3_hsc2
        lbsr    UNMAP
        puls    d,x,y,u,pc
; HCLRS: the whole screen blank in H.ATTR, the cursor home
HCLRS   pshs    d,x
        lda     #HTXBLK
        lbsr    MAPWIN
        ldx     #WINDOW
        lda     #' '
        ldb     H.ATTR
t3_hcl1    std     ,x++
        cmpx    #WINDOW+3840            ; (both sizes: 80 x 24 x 2)
        lblo     t3_hcl1
        lbsr    UNMAP
        clr     H.CURX
        clr     H.CURY
        puls    d,x,pc
; HKEYIN: KEYIN's wait for a key on this screen: the cursor an underline
; that blinks
HKEYIN  lbsr    HCURID
        aslb
        rola
        addd    #WINDOW+1
        tfr     d,x                     ; the cursor's attribute
        lda     #HTXBLK
        lbsr    MAPWIN
        ldb     ,x
        lbsr    UNMAP
        pshs    b
t3_hk1     orb     #$40
        lbsr     t3_hkatt
        lbsr    kwait
        lbne     t3_hk9
        ldb     ,s
        lbsr     t3_hkatt
        lbsr    kwait
        lbne     t3_hk9
        ldb     ,s
        lbra     t3_hk1
t3_hk9     ldb     ,s+
        lbsr     t3_hkatt
        puls    b,x,y,pc                ; (KEYIN's)
t3_hkatt   pshs    a
        lda     #HTXBLK
        lbsr    MAPWIN
        stb     ,x
        lbsr    UNMAP
        puls    a,pc

; HTXMOD: the GIME's text screen on view
HTXMOD  lda     #G0GIME
        sta     INIT0
        sta     H.INIT0
        ldb     #$05                    ; 40 columns, with attributes
        lda     H.WIDTH
        cmpa    #80
        lbne     t3_htm1
        ldb     #$15                    ; 80
t3_htm1    lda     #$03                    ; text, rows of 8 lines
        std     VMODE
        ldd     #$D800                  ; $6C000 / 8
        std     VOFFS
        clr     VSCRL
        clr     HOFFS
        clr     VBORD
        rts

; --- WIDTH 32 | 40 | 80 ----------------------------------------------------------
WIDTH   lbsr    GETBYT
WIDTHB  cmpb    #32                     ; ($F643: B the width)
        lbeq     t3_wd1
        cmpb    #40
        lbeq     t3_wd2
        cmpb    #80
        lbne    FCERR
t3_wd2     stb     H.WIDTH
        lbsr    HCLRS
        lbra    TXTMOD
t3_wd1     clr     H.WIDTH                 ; the 32-column screen
        lbsr    CLRSCN
        lbra    TXTMOD

; LOCATE x,y: the cursor (40 and 80 columns only: ?HP on the 32)
LOCATE  tst     H.WIDTH
        lbeq    HPERR
        lbsr    GETBYT
        cmpb    H.WIDTH
        lbhs    FCERR
        pshs    b
        lbsr    COMBYT
        cmpb    #24
        lbhs    FCERR
        stb     H.CURY
        puls    b
        stb     H.CURX
        rts
; $F8F7 (and $F8E7): the cursor to column A, row B
LOCAB   std     H.CURX                  ; (H.CURY after it)
        rts
HPERR   ldb     #78                     ; ?HP: a 40/80-column statement
        lbra    ERROR

; ATTR fore,back[,B][,U]: the attribute characters are written in
ATTR    lbsr    GETBYT
        cmpb    #7
        lbhi    FCERR
        lda     #8
        mul
        pshs    b
        lbsr    COMBYT
        cmpb    #7
        lbhi    FCERR
        orb     ,s
        stb     ,s
t3_at1     lbsr    CCHCOM                  ; ,B blink  ,U underline
        lbne     t3_at9
        jsr     GETNCH
        ldb     #$80
        cmpa    #'B'
        lbeq     t3_at2
        ldb     #$40
        cmpa    #'U'
        lbne    SNERR
t3_at2     orb     ,s
        stb     ,s
        jsr     GETNCH
        lbra     t3_at1
t3_at9     puls    b
        stb     H.ATTR
        rts

; HSTAT a$,attr,x,y: the character at the cursor, its attribute, where it is
HSTAT   tst     H.WIDTH
        lbeq    HPERR
        lbsr    HCURID
        aslb
        rola
        addd    #WINDOW
        tfr     d,x
        lda     #HTXBLK
        lbsr    MAPWIN
        ldd     ,x
        lbsr    UNMAP
        std     G.TMP
        lbsr    PTRGET                  ; the character, as a string
        lbsr    CHKSTR
        pshs    x
        ldb     G.TMP
        lbsr    ONECHR
        puls    x
        lbsr    LETSTR
        ldb     G.TMP+1                 ; the attribute
        lbsr     t3_hsnum
        ldb     H.CURX
        lbsr     t3_hsnum
        ldb     H.CURY
t3_hsnum   pshs    b                       ; ,variable = B
        lbsr    CKCOMA
        lbsr    PTRGET
        lbsr    CHKNUM
        puls    b
        pshs    x
        clra
        lbsr    GIVUBF
        puls    x
        lbra    STFPA0

; PALETTE slot,colour | PALETTE RGB | PALETTE CMP;  RGB;  CMP
PALETT  cmpa    #TOKRGB
        lbeq     PRGB
        cmpa    #TOKCMP
        lbeq     PCMP
        lbsr    GETBYT
        cmpb    #15
        lbhi    FCERR
        pshs    b
        lbsr    COMBYT
        cmpb    #63
        lbhi    FCERR
        puls    a
        ldx     #PALREG
        stb     a,x
        rts
PRGB    jsr     GETNCH
RGB     lda     #1
        lbra     t3_pl1
PCMP    jsr     GETNCH
CMP     clra
t3_pl1     sta     H.MONTY
        lbra    PALSET

; --- CLS [colour] --------------------------------------------------------------------
; On the 32 columns, with a colour, the screen in that colour's block (0
; black, 1-8); on the 40 or 80, the colour (1-8) the background.
CLS     jsr     RVEC22                  ; hook
        jsr     GETCCH
        lbeq    CLRSCN
        lbsr    GETBYT
CLSB    cmpb    #8                      ; ($A91C, $F6B8: B the colour)
        lbhi    FCERR
        tst     H.WIDTH
        lbeq     t3_cls5
        decb                            ; the background: colour - 1
        andb    #7
        lda     H.ATTR
        anda    #$F8
        pshs    b
        ora     ,s+
        sta     H.ATTR
        lbra    CLRSCN
t3_cls5    lda     #$80                    ; black, or the colour's full block
        decb
        lbmi     t3_cls6
        lda     #16
        mul
        tfr     b,a
        ora     #$8F
t3_cls6    ldx     #VIDRAM
        stx     CURPOS
t3_cls7    sta     ,x+
        cmpx    #VIDRAM+512
        lblo     t3_cls7
        rts
