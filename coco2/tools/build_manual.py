#!/usr/bin/env python3
"""Assemble the four manuals into the pages Chrome prints.

    docs/build_manual.html     -> docs/.build_built.html     (the Build Manual)
    docs/operator_manual.html  -> docs/.operator_built.html  (the Operator's Manual)
    docs/scnbasic_manual.html  -> docs/.scnbasic_built.html  (the SUPER COCO NANO BASIC Manual)
    docs/superb2_manual.html   -> docs/.superb2_built.html   (the SUPER COCO2 NANO BASIC Manual)

The source is written with IDs rather than numbers, and this fills the numbers
in.  That is the whole reason it exists: the manual has thirty sections and
dozens of "see section N" references, and inserting one new part used to mean
renumbering every one of them by hand.

  * every <h2 class="part"> and <h3 class="sec"> is a numbered section, in
    document order, and gets its number put in front of its title
  * <a class="xref" href="#s-id"></a> becomes "section N", linked;
    add data-cap for "Section N", data-bare for just "N".  A section in the
    OTHER manual becomes "the Build Manual, section N" (or the Operator's),
    unlinked -- the two are numbered together, so these never go stale either
  * <figcaption> gets "Figure N.k" -- N its section, k its place in it
  * <!--TOC--> becomes the contents, grouped by part
  * <!--BB:STEPS:n--> becomes breadboard stage n's step list, and
    <!--BB:COUNT:n:fm|mm|lead--> a jumper count, both straight out of
    tools/gen_breadboard.py -- the same table that draws the pictures

It also regenerates every picture first (breadboard, assembly), so a build of
the manual can never pick up a stale drawing.

    python3 tools/build_manual.py      # writes every .*_built.html
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
DOCS = os.path.join(HERE, "..", "..", "docs")
# name: (source, built page, how the other book refers to this one)
BOOKS = {
    "build":    ("build_manual.html",    ".build_built.html",    "the Build Manual"),
    "operator": ("operator_manual.html", ".operator_built.html", "the Operator&#8217;s Manual"),
    "scnbasic": ("scnbasic_manual.html", ".scnbasic_built.html", "the SUPER COCO NANO BASIC Manual"),
    "superb2":  ("superb2_manual.html",  ".superb2_built.html",  "the SUPER COCO2 NANO BASIC Manual"),
}
HEAD_RE = (r'<(h2) class="(part(?! plain)[^"]*)"([^>]*)id="(s-[\w-]+)"([^>]*)>(.*?)</h2>'
           r'|<(h3) class="(sec[^"]*)"([^>]*)id="(s-[\w-]+)"([^>]*)>(.*?)</h3>')

import gen_assembly
import gen_breadboard


def numbers(src):
    """Section numbers, in document order."""
    return {(m.group(4) or m.group(10)): k
            for k, m in enumerate(re.finditer(HEAD_RE, src, re.S), 1)}


def main():
    gen_breadboard.main()
    gen_assembly.main()
    srcs = {b: open(os.path.join(DOCS, BOOKS[b][0]), encoding="utf-8").read() for b in BOOKS}
    allnum = {b: numbers(srcs[b]) for b in BOOKS}
    for book in BOOKS:
        build_one(book, srcs[book], allnum)


def build_one(book, src, allnum):
    OUT = os.path.join(DOCS, BOOKS[book][1])

    # --- number the sections ------------------------------------------------
    # class="part ..." or class="sec ..." -- extra classes allowed; a part
    # marked "plain" (the contents page) is neither numbered nor listed.
    heads = list(re.finditer(HEAD_RE, src, re.S))
    num, parts, toc = {}, [], []
    out, last = [], 0
    for k, m in enumerate(heads, 1):
        if m.group(1):
            cls, pre, sid, post, title = m.group(2), m.group(3), m.group(4), m.group(5), m.group(6)
            pm = re.search(r'data-part="([^"]+)"', pre + post)
            parts.append(pm.group(1) if pm else "")
            eyebrow = '<span class="eyebrow">%s</span>' % (pm.group(1) if pm else "")
            new = ('<h2 class="%s"%sid="%s"%s>%s<span class="no">%d</span>'
                   '<span class="t">%s</span></h2>' % (cls, pre, sid, post, eyebrow, k, title))
            toc.append((parts[-1], k, sid, re.sub("<[^>]+>", "", title)))
        else:
            cls, pre, sid, post, title = m.group(8), m.group(9), m.group(10), m.group(11), m.group(12)
            new = ('<h3 class="%s"%sid="%s"%s><span class="no">%d</span>'
                   '<span class="t">%s</span></h3>' % (cls, pre, sid, post, k, title))
            toc.append((parts[-1] if parts else "", k, sid, re.sub("<[^>]+>", "", title)))
        num[sid] = k
        out.append(src[last:m.start()])
        out.append(new)
        last = m.end()
    out.append(src[last:])
    src = "".join(out)

    # --- cross-references ---------------------------------------------------
    def xref(m):
        attrs, sid = m.group(1) + m.group(3), m.group(2)
        word = "Section" if "data-cap" in attrs else "section"
        if sid in num:
            n = num[sid]
            text = str(n) if "data-bare" in attrs else "%s %d" % (word, n)
            return '<a class="xref" href="#%s">%s</a>' % (sid, text)
        for other in BOOKS:
            if other != book and sid in allnum[other]:
                name = BOOKS[other][2]
                if "data-cap" in attrs:
                    name = name[0].upper() + name[1:]
                return '<span class="xref ext">%s, section %d</span>' % (name, allnum[other][sid])
        raise SystemExit("%s: broken cross-reference to #%s" % (book, sid))
    src = re.sub(r'<a class="xref"([^>]*)href="#(s-[\w-]+)"([^>]*)></a>', xref, src)

    # --- figure numbers: section.k ------------------------------------------
    pieces = re.split(r'(<h[23] class="(?:part(?! plain)|sec)[^"]*"[^>]*id="s-[\w-]+")', src)
    cur, figk, out = 0, 0, []
    for p in pieces:
        m = re.search(r'id="(s-[\w-]+)"', p) if p.startswith("<h") else None
        if m:
            cur, figk = num[m.group(1)], 0
            out.append(p)
            continue
        def cap(m):
            nonlocal figk
            figk += 1
            return '<figcaption><span class="fn">Figure %d.%d</span> ' % (cur, figk)
        if cur:
            p = re.sub(r"<figcaption>", cap, p)
        out.append(p)
    src = "".join(out)

    # --- contents -----------------------------------------------------------
    rows, seen = [], None
    for part, n, sid, title in toc:
        if part != seen:
            if seen is not None:
                rows.append("</ol></div>")
            rows.append('<div class="tocpart"><div class="tp">%s</div><ol>' % part)
            seen = part
        rows.append('<li><a href="#%s"><span class="tn">%d</span>%s</a></li>' % (sid, n, title))
    rows.append("</ol></div>")
    src = src.replace("<!--TOC-->", "\n".join(rows))

    # --- the breadboard's generated pieces ----------------------------------
    counts = gen_breadboard.counts()
    src = re.sub(r"<!--BB:STEPS:(\d)-->", lambda m: gen_breadboard.wire_list_html(int(m.group(1))), src)
    src = re.sub(r"<!--BB:COUNT:(\d):(\w+)-->",
                 lambda m: str(counts[int(m.group(1))][m.group(2)]), src)
    src = src.replace("<!--BB:TOTAL:fm-->", str(sum(c["fm"] for c in counts.values())))
    src = src.replace("<!--BB:TOTAL:mm-->", str(sum(c["mm"] for c in counts.values())))
    src = src.replace("<!--BB:NSTEPS-->", str(len(gen_breadboard.STEPS)))
    src = src.replace("<!--BB:MCPTABLE-->", gen_breadboard.mcp_table_html())
    src = src.replace("<!--BB:DINTABLE-->", gen_breadboard.din_table_html())
    src = src.replace("<!--ASM:HOLETABLE-->", gen_assembly.hole_table_html())

    # BASIC listings, straight out of the table the ROM test runs
    import html as _html
    import basic_listings_check as blc
    src = re.sub(r"<!--BASIC:(\w+)-->",
                 lambda m: '<pre class="coco">%s</pre>' % _html.escape("\n".join(blc.LISTINGS[m.group(1)][0])),
                 src)

    # the extended memory's 6809 listings, out of the files that
    # tools/xmem_examples_check.py assembles and runs: each ";; LISTING name"
    # ... ";; END" block
    xasm = {}
    for f in ("xmem_first.asm", "xmem_lib.asm", "xmem_demo.asm", "xmem_pic.asm"):
        name = None
        for line in open(os.path.join(DOCS, "examples", f), encoding="utf-8"):
            line = line.rstrip("\n")
            if line.startswith(";; LISTING "):
                name = line.split()[2]
                xasm[name] = []
            elif line.startswith(";; END"):
                name = None
            elif name:
                xasm[name].append(line)
    src = re.sub(r"<!--XASM:(\w+)-->",
                 lambda m: '<pre class="m6809">%s</pre>' % _html.escape("\n".join(xasm[m.group(1)])),
                 src)

    # the extended memory's BASIC lessons, out of the table
    # tools/xmem_basic_check.py runs
    import xmem_basic_check as xbc
    src = re.sub(r"<!--XBAS:(\w+)-->",
                 lambda m: '<pre class="coco">%s</pre>' % _html.escape("\n".join(xbc.LISTINGS[m.group(1)][0])),
                 src)

    # a BASIC manual's programs, what each showed, and its error list: from
    # that BASIC's own tools/manual_examples.py
    if "<!--SCN" in src:
        import importlib.util
        import json
        basic = os.path.join(DOCS, "..", *{"scnbasic": ("coco3", "basic"), "superb2": ("coco2", "superbasic")}[book])
        spec = importlib.util.spec_from_file_location(
            book + "_examples", os.path.join(basic, "tools", "manual_examples.py"))
        mex = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mex)
        shown = json.load(open(os.path.join(basic, "examples", "screens.json"), encoding="utf-8"))
        src = re.sub(r"<!--SCN:(\w+)-->",
                     lambda m: '<pre class="coco">%s</pre>' % _html.escape("\n".join(mex.LISTINGS[m.group(1)]["text"])),
                     src)
        src = re.sub(r"<!--SCNOUT:(\w+)-->",
                     lambda m: '<pre class="out">%s</pre>' % _html.escape(shown[m.group(1)].rstrip("#\n ")),
                     src)
        src = src.replace("<!--SCN-NAMES-->", " ".join("<code>%s</code>" % n.upper() for n in mex.LISTINGS))
        half = (len(mex.ERRORS) + 1) // 2
        cell = lambda e: "<td>%d</td><td><code>?%s</code></td><td>%s</td>" % e if e else "<td></td>" * 3
        errs = [(n,) + e for n, e in enumerate(mex.ERRORS)]
        src = src.replace("<!--SCN-ERRORS-->", "\n".join(
            "  <tr>%s%s</tr>" % (cell(errs[i]), cell(errs[i + half] if i + half < len(errs) else None))
            for i in range(half)))

    left = re.findall(r"<!--(TOC|SCN[^>]*|BB:[^>]*|ASM:[^>]*|BASIC:[^>]*|XASM:[^>]*|XBAS:[^>]*)-->", src)
    if left:
        raise SystemExit("unfilled placeholders: %s" % left)
    open(OUT, "w", encoding="utf-8").write(src)
    print("built %s -- %d sections, %d parts" % (os.path.relpath(OUT), len(num), len(set(parts))))


if __name__ == "__main__":
    main()
