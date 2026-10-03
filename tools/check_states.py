#!/usr/bin/env python3
"""Fail the build if a state machine has two states with the same number.

Written after six tape states were given values the settings writer already
used.  Verilog does not complain about that: duplicate case labels just make
one branch unreachable, so the damage turns up somewhere unrelated.  In that
instance the floppy drive stopped working, because saving settings fell into
the tape branch and handed away the shared sector buffer.

Also checks that the state register is wide enough for every value actually
assigned to it, which is the other way to lose a state silently.
"""
import re
import sys
from pathlib import Path

# NAME = 12  |  NAME = 4'd12  |  NAME = 8'h0C
ASSIGN = re.compile(r"\b([A-Z][A-Z0-9_]*)\s*=\s*"
                    r"(?:\d*'([dhbo])([0-9a-fA-F_]+)|(\d+))")
BASE = {"d": 10, "h": 16, "b": 2, "o": 8}


def value(m):
    if m.group(4) is not None:
        return int(m.group(4))
    return int(m.group(3).replace("_", ""), BASE[m.group(2)])


def localparam_blocks(text):
    for m in re.finditer(r"\blocalparam\b", text):
        end = text.find(";", m.end())
        if end != -1:
            yield text[m.end():end]


CASE_LABEL = re.compile(r"^\s*(\d+'[dhb][0-9a-fA-F]+|\d+)\s*:", re.M)


def blank_nested(body):
    """A case statement's body with every case nested inside it blanked out,
    so the labels counted are its own: two inner cases may each have a 4'h4."""
    out, depth, i = [], 0, 0
    while i < len(body):
        if body.startswith("endcase", i) and depth:
            depth -= 1
            out.append(" " * 7)
            i += 7
            continue
        if body.startswith("case", i) and not body[i-1:i].isalnum() and \
                not body.startswith("endcase", i - 3):
            depth += 1
        out.append(" " if depth and body[i] != "\n" else body[i])
        i += 1
    return "".join(out)


def duplicate_case_labels(text):
    """Labels repeated inside one case statement.

    Verilog takes the first match and silently ignores the rest, so a repeated
    label just makes part of the design vanish -- which is how a whole
    diagnostic field stopped drawing, and, in a state machine, how the floppy
    drive stopped working.
    """
    out = []
    for m in re.finditer(r"\bcase\s*\(", text):
        depth, i = 0, m.end()
        while i < len(text):
            if text.startswith("case", i) and not text[i-1].isalnum():
                depth += 1
            elif text.startswith("endcase", i):
                if depth == 0:
                    break
                depth -= 1
            i += 1
        body = blank_nested(text[m.end():i])
        seen = {}
        for lm in CASE_LABEL.finditer(body):
            lit = lm.group(1)
            val = (int(lit.split("'")[1][1:], {"d": 10, "h": 16, "b": 2}[lit.split("'")[1][0]])
                   if "'" in lit else int(lit))
            seen.setdefault(val, 0)
            seen[val] += 1
        dupes = sorted(v for v, n in seen.items() if n > 1)
        if dupes and len(seen) > 4:
            out.append((text[:m.start()].count("\n") + 1, dupes))
    return out


def check_string_widths(paths):
    """A string literal wider than its reg silently loses its LEADING
    characters, which reads as a rendering glitch rather than a truncation.
    This has happened twice: 41-char msgline rows, and a 17-char menu value
    that no one could see because the menu row that selected it was dead."""
    import re as _re
    bad = []
    for path in paths:
        try:
            src = open(path, encoding='utf-8').read()
        except OSError:
            continue
        widths = {m.group(2): int(m.group(1))
                  for m in _re.finditer(r"reg\s*\[8\*(\d+)-1:0\]\s*(\w+)", src)}
        if not widths:
            continue
        code = _re.sub(r"//[^\n]*", "", src)          # ignore commented-out text
        for name, w in widths.items():
            for m in _re.finditer(r"\b%s\s*(?:<=|=)\s*(.*?);" % name, code, _re.S):
                rhs = m.group(1).strip()
                # A field can be built from a concatenation of narrower
                # choices -- two 2:1 muxes over disjoint halves cost half what
                # one 3:1 mux over the whole field does, which is worth doing
                # on a 128-bit string.  There each literal is a PART, so
                # requiring every one to be the full width is wrong: the parts
                # have to agree with each other and sum to the whole.
                if rhs.startswith("{") and rhs.endswith("}"):
                    total = 0
                    for field in _split_top(rhs[1:-1]):
                        lits = _re.findall(r'"([^"]*)"', field)
                        if not lits:
                            total = None
                            break
                        lens = {len(x) for x in lits}
                        if len(lens) != 1:
                            bad.append("%s: %s concatenated field mixes widths "
                                       "%s: %r" % (path, name, sorted(lens),
                                                   field.strip()))
                            total = None
                            break
                        total += lens.pop()
                    if total is not None and total != w:
                        bad.append("%s: %s wants %d chars, its parts sum to %d"
                                   % (path, name, w, total))
                    continue
                for lit in _re.findall(r'"([^"]*)"', rhs):
                    if len(lit) != w:
                        bad.append("%s: %s wants %d chars, got %d: %r"
                                   % (path, name, w, len(lit), lit))
    return bad


def _split_top(text):
    """Split on commas that are not inside braces, brackets or parentheses --
    a ternary's own commas do not exist, but an inner {a, b} concatenation's
    and a function call's do."""
    out, depth, start = [], 0, 0
    for i, c in enumerate(text):
        if c in "{[(":
            depth += 1
        elif c in "}])":
            depth -= 1
        elif c == "," and depth == 0:
            out.append(text[start:i])
            start = i + 1
    out.append(text[start:])
    return out


def main():
    problems = 0
    for path in sorted(Path("src").rglob("*.v")):
        if "superseded" in path.parts:
            continue
        text = path.read_text()
        consts = {}

        for block in localparam_blocks(text):
            found = [(m.group(1), value(m)) for m in ASSIGN.finditer(block)]
            consts.update(dict(found))
            if len(found) < 5:          # a real state list, not a pair of sizes
                continue
            seen = {}
            for name, val in found:
                seen.setdefault(val, []).append(name)
            dupes = {v: n for v, n in seen.items() if len(n) > 1}
            if dupes:
                problems += 1
                print(f"{path}: duplicate state numbers")
                for val, names in sorted(dupes.items()):
                    print(f"    {val}: {', '.join(names)}")

        # every symbol actually assigned to the state register must fit in it
        # A state jumped to but never handled falls through to `default`,
        # which in these machines means the error state.  That is how a HARD
        # RESET took the whole SD store down: the dispatch was written, the
        # case branch was not, and nothing complained.
        for m in re.finditer(r"\bst\s*<=\s*([A-Z][A-Z0-9_]*)\s*;", text):
            name = m.group(1)
            if name in consts and not re.search(rf"^\s*{name}\s*:", text, re.M):
                problems += 1
                print(f"{path}: state {name} is assigned to `st` "
                      f"but has no case branch")

        for line, dupes in duplicate_case_labels(text):
            problems += 1
            print(f"{path}:{line}: case statement repeats "
                  f"label(s) {', '.join(str(d) for d in dupes)}")

        for m in re.finditer(r"reg\s*\[\s*(\d+)\s*:\s*0\s*\]\s+"
                             r"([a-z_][a-z0-9_]*(?:\s*,\s*[a-z_][a-z0-9_]*)*)\s*;",
                             text):
            names = [n.strip() for n in m.group(2).split(",")]
            if "st" not in names and "state" not in names:
                continue
            width = int(m.group(1)) + 1
            reg = "st" if "st" in names else "state"
            used = [consts[t] for t in
                    re.findall(rf"\b{reg}\s*<=\s*([A-Z][A-Z0-9_]*)\s*;", text)
                    if t in consts]
            if used and max(used) >= (1 << width):
                problems += 1
                print(f"{path}: '{reg}' is {width} bits, but a state of "
                      f"{max(used)} is assigned to it")

    bad = check_string_widths(sorted(str(q) for q in Path("src").rglob("*.v")))
    for b in bad:
        problems += 1
        print(b)

    if problems:
        print(f"\n{problems} problem(s) found")
        return 1
    print("state numbering ok, string field widths ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())

