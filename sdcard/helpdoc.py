"""helpdoc.py -- the Help tab's pages, read from HTML: this program's own
help (help.html, beside it) and the Operator's Manual
(docs/operator_manual.html), cut into sections at their headings.

    load(path, group) -> [Section]

A section's `runs` are what the window draws, in order:

    ("text", "words", {"b", "code", ...})   styled text
    ("image", "/abs/path.png", set())        a picture on a line of its own
    ("xref", "s-id", set())                   a link to another section

Styles: b i code pre h4 caption lede box warn tip th link.  No HTML engine is
needed: the manuals use a small, fixed set of elements.
"""

import dataclasses
import os
import re
from html.parser import HTMLParser

HERE = os.path.dirname(os.path.abspath(__file__))
PROGRAM_HELP = os.path.join(HERE, "help.html")
MANUAL = os.path.normpath(os.path.join(HERE, "..", "docs", "operator_manual.html"))
MANUAL_PDF = os.path.normpath(os.path.join(HERE, "..", "docs", "CoCo_Nano_Operators_Manual.pdf"))
BUILD_MANUAL = os.path.normpath(os.path.join(HERE, "..", "docs", "build_manual.html"))
BUILD_PDF = os.path.normpath(os.path.join(HERE, "..", "docs", "CoCo_Nano_Build_Manual.pdf"))

VOID = {"img", "br", "meta", "link", "hr", "input", "source", "wbr", "col"}
SKIP_TAGS = {"head", "style", "script", "title"}
SKIP_CLASSES = {"cover", "toc"}
SKIP_SECTIONS = {"s-contents"}


@dataclasses.dataclass
class Section:
    id: str
    title: str
    level: int                  # 2 a part, 3 a section in it
    part: str                   # the part it is in (its heading's data-part)
    group: str                  # which document
    runs: list = dataclasses.field(default_factory=list)

    def text(self):
        return "".join(r[1] for r in self.runs if r[0] == "text")


class _Parser(HTMLParser):
    def __init__(self, base, group):
        super().__init__(convert_charrefs=True)
        self.base, self.group = base, group
        self.sections = []
        self.cur = None
        self.skip = 0                   # >0: inside something not shown
        self.styles = []                # (tag, styles it added)
        self.pre = 0
        self.head = None                # [level, id, part, text] while in a heading
        self.part = ""
        self.lists = []                 # counters of the open <ol>s (None for <ul>)
        self.cell = 0
        self.link = None                # [id, wrote anything]

    # --- output -----------------------------------------------------------
    def style(self):
        s = set()
        for _, add in self.styles:
            s |= add
        return s

    def _tail(self):
        for r in reversed(self.cur.runs if self.cur else []):
            if r[0] == "text" and r[1]:
                return r[1]
            if r[0] != "text":
                return "x"
        return "\n\n"

    def put(self, text, extra=()):
        if self.cur is None or not text:
            return
        self.cur.runs.append(("text", text, frozenset(self.style() | set(extra))))

    def para(self):
        """Start a new paragraph: a blank line, unless there is one already."""
        if self.cur is None or not self.cur.runs:
            return
        t = self._tail()
        if t.endswith("\n\n"):
            return
        self.put("\n" if t.endswith("\n") else "\n\n")

    def line(self):
        if self.cur is not None and self.cur.runs and not self._tail().endswith("\n"):
            self.put("\n")

    # --- the parser's callbacks -------------------------------------------
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        cls = set((a.get("class") or "").split())
        if self.skip:
            if tag not in VOID:
                self.skip += 1
            return
        if tag in SKIP_TAGS or (cls & SKIP_CLASSES):
            if tag not in VOID:
                self.skip = 1
            return
        if tag in ("h2", "h3") and (tag == "h3" or "part" in cls or self.group != "manual"):
            level = int(tag[1])
            if level == 2:
                self.part = a.get("data-part") or ""
            self.head = [level, a.get("id") or f"x{len(self.sections)}",
                         self.part, ""]
            return
        if self.head is not None:
            if tag == "span" and "eyebrow" in cls:
                self.skip = 1
            return
        add = set()
        if tag in ("b", "strong"):
            add.add("b")
        elif tag in ("i", "em"):
            add.add("i")
        elif tag in ("code", "kbd"):
            add.add("code")
        elif tag == "pre":
            self.para()
            self.pre += 1
            add.add("pre")
        elif tag == "h4":
            self.para()
            add.add("h4")
        elif tag == "p":
            self.para()
            if "lede" in cls:
                add.add("lede")
        elif tag == "br":
            self.put("\n")
        elif tag in ("ul", "ol"):
            self.para()
            self.lists.append(0 if tag == "ol" else None)
        elif tag == "li":
            self.line()
            if self.lists and self.lists[-1] is not None:
                self.lists[-1] += 1
                self.put(f"  {self.lists[-1]}. ")
            else:
                self.put("  •  ")
        elif tag == "table":
            self.para()
        elif tag == "caption":
            self.line()
            add.add("caption")
        elif tag == "tr":
            self.line()
            self.cell = 0
        elif tag in ("td", "th"):
            if self.cell:
                self.put("   —   ")
            if tag == "th" or not self.cell:
                add.add("b")             # a heading, or the first cell of a row
            self.cell += 1
        elif tag == "figure":
            self.para()
        elif tag == "figcaption":
            self.line()
            add.add("caption")
        elif tag == "div" and "box" in cls:
            self.para()
            add |= {"box"} | (cls & {"warn", "tip"})
        elif tag == "img":
            src = a.get("src") or ""
            path = os.path.normpath(os.path.join(self.base, src))
            if self.cur is not None and os.path.isfile(path):
                self.line()
                self.cur.runs.append(("image", path, frozenset()))
                self.put("\n")
            return
        elif tag == "a":
            href = a.get("href") or ""
            if href.startswith("#"):
                self.link = [href[1:], False]
                add.add("link")
        if tag not in VOID:
            self.styles.append((tag, add))

    def handle_endtag(self, tag):
        if self.skip:
            self.skip -= 1
            return
        if self.head is not None:
            if tag in ("h2", "h3"):
                level, id_, part, text = self.head
                self.head = None
                title = re.sub(r"\s+", " ", text).strip()
                self.cur = Section(id_, title, level, part, self.group)
                if id_ not in SKIP_SECTIONS:
                    self.sections.append(self.cur)
            return
        # close the innermost open element of this tag (forgiving bad nesting)
        for i in range(len(self.styles) - 1, -1, -1):
            if self.styles[i][0] == tag:
                del self.styles[i:]
                break
        if tag == "pre":
            self.pre = max(0, self.pre - 1)
            self.para()
        elif tag in ("p", "h4", "table", "figure", "div", "ul", "ol"):
            if tag in ("ul", "ol") and self.lists:
                self.lists.pop()
            self.para()
        elif tag == "a" and self.link is not None:
            target, wrote = self.link
            self.link = None
            if not wrote and self.cur is not None:
                self.cur.runs.append(("xref", target, frozenset(self.style() | {"link"})))

    def handle_data(self, data):
        if self.skip:
            return
        if self.head is not None:
            self.head[3] += data
            return
        if self.cur is None:
            return
        if not self.pre:
            data = re.sub(r"\s+", " ", data)
            if self._tail().endswith(("\n", " ")) or self._tail() == "x":
                data = data.lstrip()
            if not data:
                return
        if self.link is not None:
            self.link[1] = True
        self.put(data)


def load(path, group):
    """The sections of one HTML document, or [] if it is not there."""
    try:
        with open(path, encoding="utf-8") as f:
            html = f.read()
    except OSError:
        return []
    p = _Parser(os.path.dirname(path), group)
    p.feed(html)
    p.close()
    for s in p.sections:
        # no blank lines at the end of a page
        while s.runs and s.runs[-1][0] == "text" and not s.runs[-1][1].strip():
            s.runs.pop()
    return p.sections


def load_all():
    """This program's help, then the Operator's Manual."""
    return load(PROGRAM_HELP, "program") + load(MANUAL, "manual")


def search(sections, query):
    """The sections whose title or text holds every word of query."""
    words = [w.lower() for w in query.split() if w]
    if not words:
        return list(sections)
    out = []
    for s in sections:
        hay = (s.title + " " + s.text()).lower()
        if all(w in hay for w in words):
            out.append(s)
    return out


def build_titles():
    """{id: title} of the Build Manual's sections, which the Operator's
    Manual refers to (shown as links that open its PDF)."""
    return {s.id: s.title for s in load(BUILD_MANUAL, "build")}
