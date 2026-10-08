#!/usr/bin/env python3
"""build_book.py -- "Getting Started with COCO2 NANO BASIC", as a PDF and an
EPUB (for Kindle), from the chapter files in chapters/.

Every program in the book is RUN before it is printed: each <listing> and
<direct> is typed key by key into the real ROM (build/nanobasic.rom) on
tools/cocomini, and what the screen shows -- or, for longer output, what
BASIC printed -- goes into the book under it.  A listing that gives an
error it was not meant to stops the build.  Results are cached by content
in .cache/, so a rebuild only runs what changed.

The chapter source is HTML with a few elements of its own:

  <!-- part: Title -->              a new part starts before this file
  <chapter id="c-x" title="...">     a chapter (numbered here)
  <listing name="n" [keys="..."] [secs="20"] [out="text|screen|none"]
           [expect="?SN ERROR"]>     a program: typed in, RUN, output shown
  <direct name="n" ...>              lines typed at OK, each with ENTER
  <say who="nano-tip">...</say>      a helper's speech bubble
  <try>...</try> <note>...</note> <warn>...</warn>
  <ans>...</ans>                     an answer, gathered into the back

keys: what is typed after RUN (\\r ENTER, \\w a one-second wait, \\x BREAK).
"""
import hashlib, html, json, os, re, shutil, subprocess, sys, zipfile, datetime

HERE = os.path.dirname(os.path.abspath(__file__))
BASIC = os.path.abspath(os.path.join(HERE, '..', '..'))
ROM = os.path.join(BASIC, 'build', 'nanobasic.rom')
COCO = os.path.join(BASIC, 'tools', 'cocomini')
LST = os.path.join(BASIC, 'build', 'nanobasic.lst')
CACHE = os.path.join(HERE, '.cache')
OUTDIR = os.path.abspath(os.path.join(HERE, '..'))
TITLE = 'Getting Started with COCO2 NANO BASIC'
PDF = os.path.join(OUTDIR, 'COCO2_NANO_BASIC_Getting_Started.pdf')
EPUB = os.path.join(OUTDIR, 'COCO2_NANO_BASIC_Getting_Started.epub')

# --- running the programs ------------------------------------------------------------
def chrout_addr():
    for l in open(LST):
        m = re.match(r'^\[ G\] CHROUT\s+([0-9A-F]{4})', l)
        if m:
            return m[1]
    sys.exit('CHROUT not in ' + LST)

def unesc(k):
    return k.replace('\\n', '\\r')

NANODOS = os.path.join(BASIC, 'build', 'disknano.rom')

def run_basic(lines, keys, secs, direct, name, tapein=None, tapeout=None, disk=None):
    """Type it all in and run it.  Returns (screen lines, transcript).
    tapeout records the cassette as .cache/tape-NAME.cas; tapein plays one.
    disk: NANO DOS in the cartridge slot and .cache/disk-NAME.dsk in drive 0,
    which carries on from one listing to the next (and is cached with the
    result, so a cached run leaves the disk as the real one did)."""
    rom = open(ROM, 'rb').read()
    os.makedirs(CACHE, exist_ok=True)
    tin = os.path.join(CACHE, 'tape-%s.cas' % tapein) if tapein else None
    tout = os.path.join(CACHE, 'tape-%s.cas' % tapeout) if tapeout else None
    if tin and not os.path.exists(tin):
        sys.exit('%s: tape %s has not been recorded' % (name, tapein))
    tdata = open(tin, 'rb').read() if tin else b''
    dpath = os.path.join(CACHE, 'disk-%s.dsk' % disk) if disk else None
    if dpath:
        tdata += open(NANODOS, 'rb').read() + (open(dpath, 'rb').read() if os.path.exists(dpath) else b'none')
    typed = 'CLS\\r'
    if direct:
        # the keyboard is not read while the tape runs: wait for it
        # (and a big DIM clears its array in extended memory first)
        typed += ''.join(l + '\\r' + ('\\w' * 12 if re.match(r'(CLOAD|CSAVE|SKIPF)', l) else
                                       '\\w' * 3 if re.match(r'(DIM|DSKINI|SAVE|LOAD|RUN "|KILL|RENAME|DIR|MERGE)', l) else '')
                         for l in lines)
    else:
        typed += 'NEW\\r' + ''.join(l + '\\r' for l in lines) + 'CLS:PRINT "@@@"\\rRUN\\r'
    typed += keys
    h = hashlib.sha1(rom + tdata + repr((typed, secs, tapeout, 'X', 'slow')).encode()).hexdigest()
    cf = os.path.join(CACHE, h + '.json')
    if os.path.exists(cf) and (not tout or os.path.exists(tout)) and (not dpath or os.path.exists(cf + '.dsk')):
        if dpath:
            shutil.copy(cf + '.dsk', dpath)
        return json.load(open(cf))
    tr = os.path.join(CACHE, h + '.tr')
    # secs is the time it runs for once typed in; typing takes its own time.
    # Typed at the normal rate, not cocomini's -F: after ENTER on a long line
    # BASIC is still tokenising it when -F starts the next one, and the first
    # keys of that line are lost.  -X: the CoCo2 Nano's extended memory.
    total = (secs + 0.08 * len(typed) + 0.8 * typed.count('\\r')
             + 1.2 * typed.count('\\w') + 5)
    cmd = [COCO, '-X', '-t', '%.1f' % total, '-C', chrout_addr() + ':' + tr, '-k', typed]
    cmd += ['-T', tin] if tin else []
    cmd += ['-W', tout] if tout else []
    cmd += ['-c', NANODOS, '-D', dpath] if dpath else []
    cmd.append(ROM)
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    screen = [l[1:33].rstrip() for l in r.stdout.split('\n') if l.startswith('|')]
    trans = open(tr, 'rb').read().decode('latin-1')
    os.remove(tr)
    res = [screen, trans]
    json.dump(res, open(cf, 'w'))
    if dpath:
        shutil.copy(dpath, cf + '.dsk')
    return res

def answers(keys):
    """What is typed after RUN, as the replies to INPUT: one per ENTER."""
    k = keys.replace('\\w', '').replace('\\x', '')
    return [a for a in k.split('\\r')][:-1] if '\\r' in k else []

def program_output(screen, trans, keys, mode):
    if mode == 'screen':                                # what is on the screen
        out = screen[:]
        if 'RUN' in out:
            out = out[out.index('RUN') + 1:]
        while out and (out[-1] == '' or out[-1].startswith('#')):
            out.pop()
        if out and out[-1] == 'OK':
            out.pop()
        return [l.replace('#', ' ').rstrip() for l in out]
    i = trans.rfind('@@@\r')
    t = trans[i + 4:] if i >= 0 else trans
    if t.startswith('OK\r'):
        t = t[3:]
    t = t[:t.rfind('OK\r')] if t.rstrip('\r').endswith('OK') else t
    lines = t.split('\r')
    if lines and lines[-1] == '':
        lines.pop()
    # the replies typed to INPUT are not printed by BASIC: put them back
    rep = answers(keys)
    out = []
    for l in lines:
        if rep and (l.endswith('? ') or l.endswith('?? ') or l.endswith(': ')):
            l += rep.pop(0)
        out.append(l)
    # BASIC wraps at 32 columns on the screen; keep that look
    wrapped = []
    for l in out:
        while len(l) > 32:
            wrapped.append(l[:32]); l = l[32:]
        wrapped.append(l)
    return wrapped

def direct_output(screen):
    out = screen[:]
    if out and out[0] == 'OK':
        out = out[1:]
    while out and (out[-1] == '' or out[-1].startswith('#') or out[-1] == 'OK'):
        out.pop()
    return [l.replace('#', ' ').rstrip() for l in out]

# --- the source -----------------------------------------------------------------------
def load_chapters():
    files = sorted(f for f in os.listdir(os.path.join(HERE, 'chapters')) if f.endswith('.html'))
    book = []
    for f in files:
        src = open(os.path.join(HERE, 'chapters', f)).read()
        m = re.search(r'<!--\s*part:\s*(.*?)\s*-->', src)
        if m:
            book.append(('part', m[1], ''))
        for cm in re.finditer(r'<chapter id="([^"]+)" title="([^"]+)"([^>]*)>(.*?)</chapter>', src, re.S):
            book.append(('chapter', cm[2], cm[4], cm[1], cm[3]))
        for am in re.finditer(r'<appendix id="([^"]+)" title="([^"]+)">(.*?)</appendix>', src, re.S):
            book.append(('appendix', am[2], am[3], am[1]))
    return book

ATTR = re.compile(r'(\w+)="([^"]*)"')

def esc(t):
    return html.escape(t, quote=False)

def render_programs(body, stats):
    """<listing> and <direct>: run them, and replace them with the code and
    what it printed."""
    def listing(m, direct):
        a = dict(ATTR.findall(m[1]))
        code = html.unescape(m[2].strip('\n'))
        lines = [l.rstrip() for l in code.split('\n') if l.strip()]
        keys = html.unescape(a.get('keys', ''))
        secs = float(a.get('secs', 10 if not direct else 3))
        screen, trans = run_basic(lines, keys, secs, direct, a.get('name', '?'),
                                  a.get('tapein'), a.get('tapeout'), a.get('disk'))
        if direct:
            out = direct_output(screen)
            text = '\n'.join(out)
        else:
            mode = a.get('out', 'text')
            out = [] if mode == 'none' else program_output(screen, trans, keys, mode)
            text = '\n'.join(out)
        # an error nobody expected stops the book
        whole = trans + '\n'.join(screen)
        exp = a.get('expect')
        if direct and lines[-1].upper()[:24] not in ''.join(l.ljust(32) for l in screen):
            sys.exit('%s: never typed in full\n%s' % (a.get('name'), '\n'.join(screen)))
        if not direct and '@@@' not in trans:
            sys.exit('%s: never ran (typing did not finish)\n%s' % (a.get('name'), '\n'.join(screen)))
        errs = re.findall(r'\?[A-Z/][A-Z0-9] ERROR', whole)
        if exp:
            if exp not in whole:
                sys.exit('%s: expected %s, got:\n%s' % (a.get('name'), exp, '\n'.join(screen)))
        elif errs:
            sys.exit('%s: %s\n%s' % (a.get('name'), errs[0], '\n'.join(screen)))
        stats.append(a.get('name', '?'))
        cls = 'direct' if direct else 'listing'
        h = '<div class="prog %s">' % cls
        if not direct:
            h += '<div class="ptitle">%s</div>' % esc(a.get('title', 'Program'))
            h += '<pre class="code">%s</pre>' % esc('\n'.join(lines))
            if out:
                h += '<div class="runs">RUN it and the screen shows:</div><pre class="coco">%s</pre>' % esc(text)
        else:
            h += '<pre class="coco">%s</pre>' % esc(text)
        return h + '</div>'
    # in the order they come: a disk or tape carries on from one to the next
    def either(m):
        if m[1] is not None:
            return listing(re.match(r'(?s)<listing([^>]*)>(.*)</listing>', m[0]), False)
        return listing(re.match(r'(?s)<direct([^>]*)>(.*)</direct>', m[0]), True)
    return re.sub(r'<listing([^>]*)>.*?</listing>|<direct([^>]*)>.*?</direct>', either, body, flags=re.S)

def render_helpers(body, imgext):
    def say(m):
        who = m[1]
        side = 'right' if who.startswith('bug') else 'left'
        return ('<div class="say %s"><img class="who" src="img/%s.%s" alt=""/>'
                '<div class="bubble">%s</div></div>' % (side, who, imgext, m[2].strip()))
    body = re.sub(r'<say who="([^"]+)">(.*?)</say>', say, body, flags=re.S)
    body = re.sub(r'<try>(.*?)</try>', r'<div class="box try"><div class="boxt">TRY THIS</div>\1</div>', body, flags=re.S)
    body = re.sub(r'<note>(.*?)</note>', r'<div class="box note"><div class="boxt">NOTE</div>\1</div>', body, flags=re.S)
    body = re.sub(r'<warn>(.*?)</warn>', r'<div class="box warn"><div class="boxt">WATCH OUT</div>\1</div>', body, flags=re.S)
    return body

XGFX = os.path.join(BASIC, 'build', 'xgfx.bin')

def seed_disks():
    """disk="xgfx" starts with the XGFX library on it (build/xgfx.bin, from
    make), as the book's own disk has it, so its listings can LOADM it."""
    import make_disks
    os.makedirs(CACHE, exist_ok=True)
    d = make_disks.blank()
    make_disks.put_file(d, 'XGFX', 'BIN', open(XGFX, 'rb').read(), ftype=2, ascii_=False)
    open(os.path.join(CACHE, 'disk-xgfx.dsk'), 'wb').write(d)

def build(fmt):
    """The book's chapters as HTML pieces for fmt 'pdf' or 'epub'."""
    imgext = 'svg' if fmt == 'pdf' else 'png'
    # every build starts with blank disks: the listings that use one run in
    # book order and each finds what the last left
    if os.path.isdir(CACHE):
        for f in os.listdir(CACHE):
            if f.startswith('disk-') and f.endswith('.dsk'):
                os.remove(os.path.join(CACHE, f))
    seed_disks()
    book = load_chapters()
    stats = []
    pieces = []
    answers_html = []
    npart = nch = 0
    napp = 0
    toc = []
    for item in book:
        if item[0] == 'part':
            npart += 1
            pieces.append(('part', npart, item[1], ''))
            toc.append(('part', npart, item[1], 'p%d' % npart))
            continue
        kind, title, body = item[0], item[1], item[2]
        if kind == 'chapter':
            nch += 1
            label = str(nch)
        else:
            label = 'ABCDEFGHIJ'[napp]; napp += 1
        body = render_programs(body, stats)
        # answers move to the back
        def ans(m):
            answers_html.append((label, title, m[1].strip()))
            return ''
        body = re.sub(r'<ans>(.*?)</ans>', ans, body, flags=re.S)
        body = render_helpers(body, imgext)
        pieces.append((kind, label, title, body, item[3]))
        toc.append((kind, label, title, item[3]))
    # <a href="#c-x">...</a> to a chapter or appendix shows its number or letter
    labels = {t[3]: str(t[1]) for t in toc}
    def xref(m):
        if m[1] not in labels:
            print('WARNING: no chapter or appendix', m[1])
            return m[0]
        return '<a href="#%s">%s</a>' % (m[1], labels[m[1]])
    fix = lambda b: re.sub(r'<a href="#([\w-]+)">[^<]*</a>', xref, b)
    pieces = [p if p[0] == 'part' else p[:3] + (fix(p[3]),) + p[4:] for p in pieces]
    answers_html = [(l, t, fix(a)) for l, t, a in answers_html]
    return pieces, toc, answers_html, stats

# --- the PDF ----------------------------------------------------------------------------
CSS = open(os.path.join(HERE, 'book.css')).read() if os.path.exists(os.path.join(HERE, 'book.css')) else ''

def pdf_html(pieces, toc, answers_html):
    h = ['<!doctype html><html lang="en"><head><meta charset="utf-8"><title>%s</title><style>%s</style></head><body>' % (TITLE, CSS)]
    h.append(open(os.path.join(HERE, 'cover.html')).read())
    h.append(open(os.path.join(HERE, 'front.html')).read())
    # contents
    h.append('<section class="toc"><h2 class="plain">Contents</h2><ol class="toc">')
    for t in toc:
        if t[0] == 'part':
            h.append('<li class="tpart">Part %d &middot; %s</li>' % (t[1], esc(t[2])))
        else:
            h.append('<li class="tch"><a href="#%s"><span class="tno">%s</span>%s</a></li>' % (t[3], t[1], esc(t[2])))
    h.append('<li class="tch"><a href="#answers"><span class="tno">&#9733;</span>Answers to the TRY THIS boxes</a></li>')
    h.append('</ol></section>')
    for p in pieces:
        if p[0] == 'part':
            h.append('<section class="partpage" id="p%d"><div class="pno">PART %d</div><h2>%s</h2>'
                     '<div class="bars"><i></i><i></i><i></i></div></section>' % (p[1], p[1], esc(p[2])))
        else:
            kind, label, title, body, cid = p
            word = 'Chapter' if kind == 'chapter' else 'Appendix'
            h.append('<section class="chapter %s" id="%s"><h2 class="ch"><span class="no">%s</span>'
                     '<span class="word">%s</span>%s</h2>%s</section>' % (kind, cid, label, word, esc(title), body))
    h.append('<section class="chapter" id="answers"><h2 class="ch"><span class="no">&#9733;</span>'
             '<span class="word">At the back</span>Answers to the TRY THIS boxes</h2>')
    for label, title, a in answers_html:
        h.append('<div class="answer"><div class="aq">%s &middot; %s</div>%s</div>' % (label, esc(title), a))
    h.append('</section></body></html>')
    return '\n'.join(h)

def make_pdf(pieces, toc, answers_html):
    src = os.path.join(HERE, '.book_built.html')
    open(src, 'w').write(pdf_html(pieces, toc, answers_html))
    subprocess.run(['flatpak', 'run', '--filesystem=' + BASIC, 'com.google.Chrome', '--headless', '--no-sandbox',
                    '--disable-gpu', '--no-pdf-header-footer', '--print-to-pdf=' + PDF, 'file://' + src],
                   capture_output=True, timeout=600)
    os.remove(src)
    pages = subprocess.run(['pdfinfo', PDF], capture_output=True, text=True).stdout
    print('PDF:', PDF, re.search(r'Pages:\s+(\d+)', pages)[1], 'pages')

# --- the EPUB ---------------------------------------------------------------------------
def png_images():
    """The helpers as PNGs: Kindle's conversion is surer of them than SVG."""
    out = os.path.join(CACHE, 'png')
    os.makedirs(out, exist_ok=True)
    for f in sorted(os.listdir(os.path.join(HERE, 'img'))):
        if not f.endswith('.svg'):
            continue
        svgp = os.path.join(HERE, 'img', f)
        pngp = os.path.join(out, f[:-4] + '.png')
        if os.path.exists(pngp) and os.path.getmtime(pngp) > os.path.getmtime(svgp):
            continue
        m = re.search(r'width="(\d+)" height="(\d+)"', open(svgp).read())
        w, hgt = int(m[1]), int(m[2])
        page = os.path.join(CACHE, 'shot.html')
        open(page, 'w').write('<html><body style="margin:0;background:transparent">'
                              '<img src="%s" style="width:%dpx;height:%dpx;display:block"></body></html>' % (svgp, w * 2, hgt * 2))
        subprocess.run(['flatpak', 'run', '--filesystem=' + BASIC, 'com.google.Chrome', '--headless', '--no-sandbox',
                        '--disable-gpu', '--hide-scrollbars', '--default-background-color=00000000',
                        '--screenshot=' + pngp, '--window-size=%d,%d' % (w * 2, hgt * 2), 'file://' + page],
                       capture_output=True, timeout=120)
    return out

ECSS = open(os.path.join(HERE, 'epub.css')).read() if os.path.exists(os.path.join(HERE, 'epub.css')) else ''

def xhtml(title, body):
    return ('<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n'
            '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="en" xml:lang="en">'
            '<head><meta charset="utf-8"/><title>%s</title><link rel="stylesheet" type="text/css" href="book.css"/></head>'
            '<body>%s</body></html>' % (esc(title), body))

def to_xhtml(s):
    """The PDF's HTML is close to XHTML already: close the void tags."""
    s = re.sub(r'<(img|br|hr)([^>]*?)(?<!/)>', r'<\1\2/>', s)
    s = re.sub(r'&([A-Za-z][A-Za-z0-9]*);', lambda m: m[0] if m[1] in ('amp', 'lt', 'gt', 'quot', 'apos')
               else '&#%d;' % ord(html.unescape(m[0])) if len(html.unescape(m[0])) == 1 else m[0], s)
    s = s.replace('&nbsp;', '&#160;').replace('&middot;', '&#183;').replace('&mdash;', '&#8212;') \
         .replace('&ndash;', '&#8211;').replace('&rarr;', '&#8594;').replace('&times;', '&#215;') \
         .replace('&hellip;', '&#8230;').replace('&larr;', '&#8592;').replace('&uarr;', '&#8593;') \
         .replace('&darr;', '&#8595;').replace('&le;', '&#8804;').replace('&ge;', '&#8805;')
    return s

def cover_jpeg():
    """The PDF's front cover, title and all, as the EPUB's cover picture: a
    JPEG 1600 pixels wide, the size Kindle asks for.  Taken from the PDF so
    the two covers cannot differ -- build the PDF first."""
    if not os.path.exists(PDF) or os.path.getmtime(PDF) < os.path.getmtime(os.path.join(HERE, 'cover.html')):
        sys.exit('the EPUB\'s cover is the PDF\'s first page: build the PDF first (build_book.py pdf epub)')
    out = os.path.join(CACHE, 'cover')
    subprocess.run(['pdftoppm', '-f', '1', '-l', '1', '-singlefile', '-jpeg', '-jpegopt', 'quality=90',
                    '-scale-to-x', '1600', '-scale-to-y', '-1', PDF, out], check=True)
    return out + '.jpg'

def make_epub(pieces, toc, answers_html):
    pngdir = png_images()
    cover = cover_jpeg()
    files = []          # (id, href, title)
    files.append(('cover', 'cover.xhtml', 'Cover',
                  '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n'
                  '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="en" xml:lang="en">'
                  '<head><meta charset="utf-8"/><title>Cover</title><style>html, body { margin: 0; padding: 0; height: 100%%; } '
                  'section { height: 100%%; text-align: center; } img { height: 100%%; max-width: 100%%; object-fit: contain; }</style>'
                  '</head><body><section epub:type="cover"><img src="cover.jpg" alt="%s"/></section></body></html>' % esc(TITLE)))
    def add(fid, title, body):
        body = re.sub(r'href="#([\w-]+)"', r'href="\1.xhtml"', body)    # a chapter is a file
        body = re.sub(r'(img/[\w-]+)\.svg', r'\1.png', body)
        files.append((fid, fid + '.xhtml', title, to_xhtml(xhtml(title, body))))
    add('title', TITLE, '<div class="titlepage"><img src="img/nano-wave.png" alt="Nano waves hello"/>'
        '<h1>Getting Started with<br/>COCO2 NANO BASIC</h1><p class="sub">A beginner\'s book of programming the CoCo2 Nano, '
        'with Nano, Bug and Pixie</p></div>')
    add('front', 'Before you begin', open(os.path.join(HERE, 'front.html')).read())
    for p in pieces:
        if p[0] == 'part':
            add('p%d' % p[1], 'Part %d: %s' % (p[1], p[2]),
                '<div class="partpage"><p class="pno">PART %d</p><h1>%s</h1></div>' % (p[1], esc(p[2])))
        else:
            kind, label, title, body, cid = p
            word = 'Chapter' if kind == 'chapter' else 'Appendix'
            add(cid, '%s %s: %s' % (word, label, title),
                '<h1 class="ch"><span class="no">%s %s</span><br/>%s</h1>%s' % (word, label, esc(title), body))
    ab = ''.join('<div class="answer"><p class="aq">%s &#183; %s</p>%s</div>' % (l, esc(t), a) for l, t, a in answers_html)
    add('answers', 'Answers', '<h1 class="ch"><span class="no">At the back</span><br/>Answers to the TRY THIS boxes</h1>' + ab)
    uid = 'urn:uuid:coco2-nano-basic-getting-started'
    now = datetime.datetime.utcnow().strftime('%Y-%m-%dT%H:%M:%SZ')
    imgs = sorted(os.listdir(pngdir))
    imgs = [i for i in imgs if i.endswith('.png')]
    manifest = ''.join('<item id="%s" href="%s" media-type="application/xhtml+xml"/>' % (f[0], f[1]) for f in files)
    manifest += ''.join('<item id="img-%s" href="img/%s" media-type="image/png"%s/>'
                        % (i[:-4], i, '') for i in imgs)
    manifest += '<item id="cover-image" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>'
    manifest += '<item id="css" href="book.css" media-type="text/css"/>'
    manifest += '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
    fonts = epub_fonts()
    manifest += ''.join('<item id="font%d" href="fonts/%s" media-type="font/%s"/>' % (i, os.path.basename(f), f[-3:])
                        for i, f in enumerate(fonts))
    # each font file under its family, weight and style
    face = ''
    for f in fonts:
        n = os.path.basename(f)
        fam = 'Fira Mono' if 'Mono' in n else 'Fira Sans'
        wt = {'Regular': 400, 'Bold': 700, 'Black': 900}[re.search(r'-(\w+)\.', n)[1]]
        face += '@font-face { font-family: "%s"; font-weight: %d; src: url(fonts/%s); }\n' % (fam, wt, n)
    spine = ''.join('<itemref idref="%s"/>' % f[0] for f in files)
    opf = ('<?xml version="1.0" encoding="utf-8"?>\n<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">'
           '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">%s</dc:identifier>'
           '<dc:title>%s</dc:title><dc:creator>The CoCo2 Nano Project</dc:creator><dc:language>en</dc:language>'
           '<meta property="dcterms:modified">%s</meta><meta name="cover" content="cover-image"/></metadata>'
           '<manifest>%s</manifest><spine>%s</spine></package>' % (uid, TITLE, now, manifest, spine))
    nav = ('<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n<html xmlns="http://www.w3.org/1999/xhtml" '
           'xmlns:epub="http://www.idpf.org/2007/ops" lang="en"><head><meta charset="utf-8"/><title>Contents</title></head><body>'
           '<nav epub:type="toc" id="toc"><h1>Contents</h1><ol>%s</ol></nav></body></html>'
           % ''.join('<li><a href="%s">%s</a></li>' % (f[1], esc(f[2])) for f in files))
    with zipfile.ZipFile(EPUB, 'w') as z:
        z.writestr(zipfile.ZipInfo('mimetype'), 'application/epub+zip', compress_type=zipfile.ZIP_STORED)
        z.writestr('META-INF/container.xml', '<?xml version="1.0"?><container version="1.0" '
                   'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile '
                   'full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
                   compress_type=zipfile.ZIP_DEFLATED)
        z.writestr('OEBPS/content.opf', opf, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr('OEBPS/nav.xhtml', nav, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr('OEBPS/book.css', face + ECSS, compress_type=zipfile.ZIP_DEFLATED)
        for f in files:
            z.writestr('OEBPS/' + f[1], f[3], compress_type=zipfile.ZIP_DEFLATED)
        for i in imgs:
            z.write(os.path.join(pngdir, i), 'OEBPS/img/' + i, compress_type=zipfile.ZIP_DEFLATED)
        z.write(cover, 'OEBPS/cover.jpg', compress_type=zipfile.ZIP_STORED)
        for f in fonts:
            z.write(f, 'OEBPS/fonts/' + os.path.basename(f), compress_type=zipfile.ZIP_DEFLATED)
    print('EPUB:', EPUB, '%d files' % len(files))

def epub_fonts():
    want = ['FiraSans-Regular', 'FiraSans-Bold', 'FiraSans-Black', 'FiraMono-Regular', 'FiraMono-Bold']
    found = []
    r = subprocess.run(['fc-list', '--format=%{file}\n'], capture_output=True, text=True).stdout.split('\n')
    for w in want:
        for f in r:
            if os.path.basename(f).startswith(w + '.') and f.endswith(('.ttf', '.otf')):
                found.append(f); break
    return found

def main():
    what = sys.argv[1:] or ['pdf', 'epub']
    for fmt in what:
        pieces, toc, answers_html, stats = build(fmt)
        print('%d programs run and checked' % len(stats))
        if fmt == 'pdf':
            make_pdf(pieces, toc, answers_html)
        elif fmt == 'epub':
            make_epub(pieces, toc, answers_html)
        elif fmt == 'check':
            pass

if __name__ == '__main__':
    main()
