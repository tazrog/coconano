#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""merge.py SHARED_DIR OWN_DIR OUT_DIR -- the sources of SUPER COCO2 NANO
BASIC: the CoCo 3 BASIC's (SHARED_DIR) without the GIME's part, and this
folder's own (OWN_DIR), which take the place of any of the same name.  Each
change below must find what it changes, once: if the CoCo 3's source has
moved on, this stops and says where, rather than building something else."""
import os, re, shutil, sys

shared, own, out = sys.argv[1:4]
shutil.rmtree(out, ignore_errors=True)
os.makedirs(out)
src = {f: open(os.path.join(shared, f)).read()
       for f in sorted(os.listdir(shared)) if f.endswith('.asm') and f != 'scnbasic.asm'}
mine = {f: open(os.path.join(own, f)).read()
        for f in sorted(os.listdir(own)) if f.endswith('.asm')}

def die(f, what, n):
    sys.exit('merge.py: %s: %r is there %d times, not once -- the CoCo 3 '
             'source has changed' % (f, what, n))
def sub(f, old, new='', times=1):
    """old (its spaces as they come) becomes new"""
    pat = r'\s+'.join(re.escape(w) for w in old.split())
    # a match starts at a line's label or its indent
    rx = re.compile(r'(?m)^([ \t]*)' + pat + r'(?=\s|$)[^\n]*\n')
    n = len(rx.findall(src[f]))
    if n != times:
        die(f, old, n)
    src[f] = rx.sub(lambda m: new, src[f])
def cut(f, first, before):
    """everything from the line starting with first up to the one starting
    with before goes"""
    s = src[f]
    for w in (first, before):
        n = len(re.findall('(?m)^' + re.escape(w), s))
        if n != 1:
            die(f, w, n)
    a = re.search('(?m)^' + re.escape(first), s).start()
    b = re.search('(?m)^' + re.escape(before), s).start()
    if b <= a:
        die(f, first + ' .. ' + before, 0)
    src[f] = s[:a] + s[b:]

# (GDONE puts the CoCo 3's MMU window back at the end of a statement)
GDONE = re.compile(r'(?m)^(\w*)[ \t]+lbra[ \t]+GDONE[^\n]*\n')

# --- defs.asm: the GIME, and the variables in the constant page
cut('defs.asm', '; --- the GIME (TCC1014)', '; --- direct page')
cut('defs.asm', '; --- the constant page', '; --- characters on the text screen')

# --- init.asm: the 6809's vectors come straight from the first ROM
sub('init.asm', 'ldx #FEVECS')
cut('init.asm', '        ldy     #fevimg', "        ; the cassette's and printer's settings")
cut('init.asm', "; where the constant page's vector JMPs go", '; the page 1 image')
sub('init.asm', 'lda #$FF ; no error yet: ERNO -1')     # (MEMSIZ3 does these)
sub('init.asm', 'sta H.ERNO')
sub('init.asm', 'lda #1 ; HCOLOR 1,0')
sub('init.asm', 'sta H.HFG')
cut('init.asm', "        lda     #$A5                    ; the Nano's", '        lbsr    DKCHK')
sub('init.asm', 'sta H.WIDTH')
sub('init.asm', 'sta H.HMODE')

# --- console.asm: one text screen, 32 x 16
src['console.asm'], n = re.subn(
    r'(?m)^(\w+)?[ \t]+tst[ \t]+H\.WIDTH[^\n]*\n[ \t]+lbne[ \t]+(sco2|H\w+)[^\n]*\n',
    lambda m: (m[1] + '\n') if m[1] else '', src['console.asm'])
if n != 8:
    die('console.asm', 'tst H.WIDTH / lbne', n)
sub('console.asm', 'SCOLS ldb H.WIDTH', 'SCOLS\n')
sub('console.asm', 'lbne sco1')
sub('console.asm', 'sco1 rts', '        rts\n')
sub('console.asm', 'sco2 ldb H.CURX rts')

# --- gfx.asm: the PMODE screens alone
sub('gfx.asm', 'PMSURF clr G.KIND', 'PMSURF\n')
sub('gfx.asm', 'g1_mask4 fcb $F0,$0F')
cut('gfx.asm', 'HSURF ', '; --- colours ')
sub('gfx.asm', 'tst G.KIND')
sub('gfx.asm', 'lbne g1_ga0')
sub('gfx.asm', 'lbra g1_ga6')
cut('gfx.asm', 'g1_ga0', 'g1_ga6 ')
sub('gfx.asm', 'lbsr VIDCC', times=2)
sub('gfx.asm', 'tst H.WIDTH')
sub('gfx.asm', 'lbne HTXMOD')

# --- gfx2.asm: LINE, CIRCLE, PAINT
cut('gfx2.asm', 'UCOLOR ', 'FGCOL ')
sub('gfx2.asm', 'lbsr UCOLOR', '        lbsr    ECOLOR\n', times=2)
cut('gfx2.asm', '        tst     G.KIND\n        lbeq     g2_fg9\n        ldb     H.HFG', 'g2_fg9 ')
cut('gfx2.asm', '        tst     G.KIND\n        lbeq     g2_fg9\n        ldb     H.HBG', '; OPTCOL')
src['gfx2.asm'] = src['gfx2.asm'].replace('; OPTCOL', '        rts\n; OPTCOL', 1)
sub('gfx2.asm', 'GLAST tst G.KIND lbne g2_lp1', 'GLAST\n')
cut('gfx2.asm', 'g2_lp1 ', 'SETLST ')
sub('gfx2.asm', 'SETLST tst G.KIND lbne g2_sl1', 'SETLST\n')
cut('gfx2.asm', 'g2_sl1 ', '; SURF: ')
for lab, h, l in (('g2_ln0', 'HLINE', 'LINE'), ('g2_ci0', 'HCIRC', 'CIRCLE'), ('g2_pa0', 'HPAINT', 'PAINT')):
    sub('gfx2.asm', 'lbra ' + lab)
    sub('gfx2.asm', h + ' lbsr HSURF')
src['gfx2.asm'] = GDONE.sub(r'\1        rts\n', src['gfx2.asm'])

# --- gfx3.asm: GET and PUT
cut('gfx3.asm', '; HSCREEN n:', '; --- rectangles')
sub('gfx3.asm', 'SBSET tst G.KIND lbne g3_sb1', 'SBSET\n')
cut('gfx3.asm', 'g3_sb1 ', 'SBNEXT ')
cut('gfx3.asm', '        tst     G.KIND\n        lbeq    g3_sn9', 'g3_sn9 ')
sub('gfx3.asm', 'g3_kp1 lda R.KIND', 'g3_kp1\n')
sub('gfx3.asm', 'cmpa #2')
sub('gfx3.asm', 'lbeq g3_kp2')
cut('gfx3.asm', 'g3_kp2 ', '; RROW:')
cut('gfx3.asm', '; --- HBUFF n,size', '; HGET (x1,y1)')
src['gfx3.asm'] = src['gfx3.asm'][:src['gfx3.asm'].index('; HGET (x1,y1)')]
src['gfx3.asm'] = GDONE.sub(r'\1        rts\n', src['gfx3.asm'])

# --- gfx4.asm: DRAW
sub('gfx4.asm', 'lbsr UCOLOR', '        lbsr    ECOLOR\n')
sub('gfx4.asm', 'lbra g4_dr0')
sub('gfx4.asm', 'HDRAW lbsr HSURF')
sub('gfx4.asm', "ldd G.ANG ; the HSCREEN's own")
sub('gfx4.asm', 'tst G.KIND')
sub('gfx4.asm', 'lbne g4_dr1')
cut('gfx4.asm', 'g4_dr1 ', '; drstr:')
src['gfx4.asm'] = src['gfx4.asm'][:src['gfx4.asm'].index('; --- HPRINT')]
src['gfx4.asm'] = GDONE.sub(r'\1        rts\n', src['gfx4.asm'])

# --- misc3.asm: LPOKE and LPEEK reach the extended memory (misc3b.asm)
cut('misc3.asm', '; LPOKE address,byte', '; BUTTON(n)')
src['misc3.asm'] = src['misc3.asm'].replace('; BUTTON(n)', mine.pop('misc3b.asm') + '; BUTTON(n)', 1)

# --- keys3.asm: the CoCo 3's keywords keep their numbers, so that a program
# saved on either lists right on the other; the GIME's are ?SN here
a = src['keys3.asm'].index('SSDISP '); b = src['keys3.asm'].index('; SUPDSP:')
tab = src['keys3.asm'][a:b]
for w in 'PALETT HSCREEN HCLS HCOLOR HPAINT HCIRC HLINE HGET HPUT HBUFF HPRINT ' \
         'LOCATE HSTAT HSET HRESET HDRAW CMP RGB ATTR HPOINT'.split():
    tab, n = re.subn(r'\b%s\b' % w, 'SNERR', tab)
    if n != 1:
        die('keys3.asm', w, n)
src['keys3.asm'] = src['keys3.asm'][:a] + tab + src['keys3.asm'][b:]

# --- pins.asm: without the CoCo 3 ROM's own addresses
parts = re.split(r'(?m)^(?=;@PIN )', src['pins.asm'])
gone = [p for p in parts if re.match(r';@PIN \$(8C1B|F[0-9A-F]{3})', p)]
if len(gone) != 6:
    die('pins.asm', '$8C1B, $Fxxx', len(gone))
src['pins.asm'] = ''.join(p for p in parts if p not in gone)

src.pop('font8.asm', None)
src.update(mine)
for f, s in src.items():
    # nothing of the GIME's may be left
    for i, l in enumerate(s.split('\n'), 1):
        m = re.search(r'\b(G\.KIND|G\.HX|G\.HY|G\.ANG|G\.SCAL|H\.WIDTH|H\.HMODE|H\.HFG|H\.HBG|H\.WINB|H\.WMAP|'
                      r'H\.INIT0|MAPWIN|UNMAP|HSURF|GDONE|INIT0|VIDCC|FEVECS|HFONT|WINDOW)\b', l.split(';')[0])
        if m:
            sys.exit('merge.py: %s:%d still uses %s' % (f, i, m[1]))
    open(os.path.join(out, f), 'w').write(s)
