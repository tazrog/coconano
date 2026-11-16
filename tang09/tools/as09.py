#!/usr/bin/env python3
"""as09.py -- a 6809 cross-assembler for the Tang09 computer.

Syntax follows the common Motorola / lwasm conventions, so sources written for
lwasm generally assemble unchanged:

    label   OPCODE  operand     ; comment
    * a whole-line comment (also ';' or '#' in column 0)

  * Labels start in column 0 (a trailing ':' is allowed).  A label that starts
    with '@' or '.' is LOCAL: it belongs to the most recent ordinary label.
  * Numbers: 123  $7F  0x7F  %1010  0b1010  'A'   and  *  is the current PC.
  * Operators: + - * / % & | ^ ~ << >> and unary - < >, parentheses.
    In an operand, a leading '<' forces direct (8-bit) and '>' extended.
  * Directives: ORG EQU = SET FCB FDB FQB FCC FCN FCS RMB ZMB FILL ALIGN SETDP
                INCLUDE INCLUDEBIN END  (and .byte .word .dw .db .ds aliases)
                IF/IFDEF/IFNDEF/ELSE/ENDIF for simple conditionals.

Output formats (-f):
    decb   Disk Extended Color BASIC binary: the Tang09 OS loads this (default)
    raw    a flat image from the lowest to the highest address written
    hex    one byte per line in hex, for Verilog $readmemh (ROM images)

    -o FILE   output          -l FILE   listing        -s FILE  symbol table
    --case    symbols are case-sensitive, as lwasm's are (for lwasm sources)

  PRAGMA autobranchlength (as in lwasm): a short branch whose target is out
  of reach becomes the long form by itself.
    --base ADDR --size N      for raw/hex: fix the image window (ROMs)
"""
import sys, os, re, argparse

# ---------------------------------------------------------------------------
# opcode tables
# ---------------------------------------------------------------------------
INH = {
    'ABX': 0x3A, 'ASLA': 0x48, 'ASLB': 0x58, 'ASRA': 0x47, 'ASRB': 0x57,
    'CLRA': 0x4F, 'CLRB': 0x5F, 'COMA': 0x43, 'COMB': 0x53, 'DAA': 0x19,
    'DECA': 0x4A, 'DECB': 0x5A, 'INCA': 0x4C, 'INCB': 0x5C, 'LSLA': 0x48,
    'LSLB': 0x58, 'LSRA': 0x44, 'LSRB': 0x54, 'MUL': 0x3D, 'NEGA': 0x40,
    'NEGB': 0x50, 'NOP': 0x12, 'ROLA': 0x49, 'ROLB': 0x59, 'RORA': 0x46,
    'RORB': 0x56, 'RTI': 0x3B, 'RTS': 0x39, 'SEX': 0x1D, 'SWI': 0x3F,
    'SWI2': 0x103F, 'SWI3': 0x113F, 'SYNC': 0x13, 'TSTA': 0x4D, 'TSTB': 0x5D,
}
IMM8ONLY = {'ANDCC': 0x1C, 'ORCC': 0x1A, 'CWAI': 0x3C}
# read-modify-write group: direct base, indexed +$60, extended +$70
RMW = {'NEG': 0x00, 'COM': 0x03, 'LSR': 0x04, 'ROR': 0x06, 'ASR': 0x07,
       'ASL': 0x08, 'LSL': 0x08, 'ROL': 0x09, 'DEC': 0x0A, 'INC': 0x0C,
       'TST': 0x0D, 'JMP': 0x0E, 'CLR': 0x0F}
# (opcode for immediate form, 8/16-bit, immediate allowed)
ALU = {}
for i, n in enumerate(['SUB', 'CMP', 'SBC', None, 'AND', 'BIT', 'LD', 'ST',
                       'EOR', 'ADC', 'OR', 'ADD']):
    if n is None:
        continue
    ALU[n + 'A'] = (0x80 + i, 8, n != 'ST')
    ALU[n + 'B'] = (0xC0 + i, 8, n != 'ST')
ALU.update({
    'SUBD': (0x83, 16, True), 'ADDD': (0xC3, 16, True), 'LDD': (0xCC, 16, True),
    'STD': (0xCD, 16, False), 'CMPX': (0x8C, 16, True), 'LDX': (0x8E, 16, True),
    'STX': (0x8F, 16, False), 'LDU': (0xCE, 16, True), 'STU': (0xCF, 16, False),
    'CMPD': (0x1083, 16, True), 'CMPY': (0x108C, 16, True), 'LDY': (0x108E, 16, True),
    'STY': (0x108F, 16, False), 'LDS': (0x10CE, 16, True), 'STS': (0x10CF, 16, False),
    'CMPU': (0x1183, 16, True), 'CMPS': (0x118C, 16, True),
    'JSR': (0x8D, 16, False),
})
LEA = {'LEAX': 0x30, 'LEAY': 0x31, 'LEAS': 0x32, 'LEAU': 0x33}
STACK = {'PSHS': 0x34, 'PULS': 0x35, 'PSHU': 0x36, 'PULU': 0x37}
XFER = {'TFR': 0x1F, 'EXG': 0x1E}
BR8 = {'BRA': 0x20, 'BRN': 0x21, 'BHI': 0x22, 'BLS': 0x23, 'BHS': 0x24, 'BCC': 0x24,
       'BLO': 0x25, 'BCS': 0x25, 'BNE': 0x26, 'BEQ': 0x27, 'BVC': 0x28, 'BVS': 0x29,
       'BPL': 0x2A, 'BMI': 0x2B, 'BGE': 0x2C, 'BLT': 0x2D, 'BGT': 0x2E, 'BLE': 0x2F,
       'BSR': 0x8D}
BR16 = {'LBRA': 0x16, 'LBSR': 0x17}
for k, v in BR8.items():
    if k not in ('BRA', 'BSR'):
        BR16['L' + k] = 0x1000 | v

TFR_REGS = {'D': 0, 'X': 1, 'Y': 2, 'U': 3, 'S': 4, 'PC': 5, 'A': 8, 'B': 9,
            'CC': 10, 'CCR': 10, 'DP': 11, 'DPR': 11}
PSH_BITS = {'CC': 0x01, 'CCR': 0x01, 'A': 0x02, 'B': 0x04, 'D': 0x06, 'DP': 0x08,
            'DPR': 0x08, 'X': 0x10, 'Y': 0x20, 'PC': 0x80, 'PCR': 0x80}
IDX_REGS = {'X': 0x00, 'Y': 0x20, 'U': 0x40, 'S': 0x60}


class AsmError(Exception):
    pass


# ---------------------------------------------------------------------------
# expressions
# ---------------------------------------------------------------------------
TOKEN_RE = re.compile(r"""\s*(?:
    (?P<num>\$[0-9A-Fa-f]+|0[xX][0-9A-Fa-f]+|%[01]+|0[bB][01]+|[0-9][0-9A-Fa-f]*[hH]|\d+)
   |(?P<chr>'(?:\\.|[^'])'?)
   |(?P<sym>[A-Za-z_.@][A-Za-z0-9_.@$?]*)
   |(?P<op><<|>>|<=|>=|==|!=|<>|[-+*/%&|^~()<>!=])
)""", re.X)


class Undefined(Exception):
    pass


class Expr:
    """A tiny recursive-descent evaluator.  Unknown symbols raise Undefined."""

    def __init__(self, asm, text):
        self.asm = asm
        self.toks = []
        pos = 0
        text = text.strip()
        while pos < len(text):
            m = TOKEN_RE.match(text, pos)
            if not m or m.end() == pos:
                raise AsmError('bad expression: %r' % text)
            pos = m.end()
            for kind in ('num', 'chr', 'sym', 'op'):
                if m.group(kind) is not None:
                    self.toks.append((kind, m.group(kind)))
                    break
            if pos < len(text) and text[pos:].strip() == '':
                break
        self.i = 0

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else (None, None)

    def take(self):
        t = self.peek()
        self.i += 1
        return t

    def value(self):
        v = self.p_cmp()
        if self.i != len(self.toks):
            raise AsmError('junk in expression near %r' % (self.toks[self.i][1],))
        return v

    def p_cmp(self):
        v = self.p_or()
        ops = {'<': lambda a, b: a < b, '>': lambda a, b: a > b,
               '<=': lambda a, b: a <= b, '>=': lambda a, b: a >= b,
               '=': lambda a, b: a == b, '==': lambda a, b: a == b,
               '!=': lambda a, b: a != b, '<>': lambda a, b: a != b}
        while self.peek()[0] == 'op' and self.peek()[1] in ops:
            op = self.take()[1]
            r = self.p_or()
            v = 1 if ops[op](v, r) else 0
        return v

    def p_or(self):
        v = self.p_xor()
        while self.peek() == ('op', '|'):
            self.take(); v |= self.p_xor()
        return v

    def p_xor(self):
        v = self.p_and()
        while self.peek() == ('op', '^'):
            self.take(); v ^= self.p_and()
        return v

    def p_and(self):
        v = self.p_shift()
        while self.peek() == ('op', '&'):
            self.take(); v &= self.p_shift()
        return v

    def p_shift(self):
        v = self.p_add()
        while self.peek() in (('op', '<<'), ('op', '>>')):
            op = self.take()[1]
            r = self.p_add()
            v = v << r if op == '<<' else v >> r
        return v

    def p_add(self):
        v = self.p_mul()
        while self.peek() in (('op', '+'), ('op', '-')):
            op = self.take()[1]
            r = self.p_mul()
            v = v + r if op == '+' else v - r
        return v

    def p_mul(self):
        v = self.p_unary()
        while self.peek() in (('op', '*'), ('op', '/'), ('op', '%')):
            op = self.take()[1]
            r = self.p_unary()
            if op == '*':
                v *= r
            elif r == 0:
                raise AsmError('division by zero')
            elif op == '/':
                v = int(v / r)
            else:
                v %= r
        return v

    def p_unary(self):
        t = self.peek()
        if t == ('op', '-'):
            self.take(); return -self.p_unary()
        if t == ('op', '+'):
            self.take(); return self.p_unary()
        if t in (('op', '~'), ('op', '!')):
            self.take(); return ~self.p_unary()
        if t == ('op', '<'):            # low byte
            self.take(); return self.p_unary() & 0xFF
        if t == ('op', '>'):            # high byte
            self.take(); return (self.p_unary() >> 8) & 0xFF
        return self.p_atom()

    def p_atom(self):
        kind, s = self.take()
        if kind == 'num':
            if s[0] == '$':
                return int(s[1:], 16)
            if s[:2] in ('0x', '0X'):
                return int(s[2:], 16)
            if s[0] == '%':
                return int(s[1:], 2)
            if s[:2] in ('0b', '0B'):
                return int(s[2:], 2)
            if s[-1] in 'hH':
                return int(s[:-1], 16)
            return int(s, 10)
        if kind == 'chr':
            body = s[1:-1] if s.endswith("'") and len(s) > 2 else s[1:]
            return ord(unescape(body)[0])
        if kind == 'sym':
            return self.asm.lookup(s)
        if (kind, s) == ('op', '*'):
            return self.asm.pc
        if (kind, s) == ('op', '('):
            v = self.p_cmp()
            if self.take() != ('op', ')'):
                raise AsmError('missing )')
            return v
        raise AsmError('unexpected %r in expression' % (s,))


def unescape(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            n = s[i + 1]
            out.append({'n': '\n', 'r': '\r', 't': '\t', '0': '\0', 'e': '\x1b',
                        '\\': '\\', '"': '"', "'": "'"}.get(n, n))
            i += 2
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def split_operands(s):
    """Split on commas that are not inside quotes, brackets or parentheses."""
    out, cur, depth, q, esc = [], '', 0, None, False
    for c in s:
        if q:
            cur += c
            if esc:
                esc = False
            elif c == '\\':
                esc = True
            elif c == q:
                q = None
        elif c in '"\'':
            # a quote after an expression character is a char constant start
            q = c
            cur += c
        elif c in '([':
            depth += 1; cur += c
        elif c in ')]':
            depth -= 1; cur += c
        elif c == ',' and depth == 0:
            out.append(cur); cur = ''
        else:
            cur += c
    out.append(cur)
    return [x.strip() for x in out]


def strip_comment(line):
    """Remove a ';' comment that is not inside a string or char constant."""
    i, n = 0, len(line)
    while i < n:
        c = line[i]
        if c == '"':
            j = i + 1
            while j < n and line[j] != '"':
                j += 2 if line[j] == '\\' else 1
            i = j + 1
            continue
        if c == "'":
            # 'x' char constant (closing quote optional): skip the character
            i += 2
            if i < n and line[i] == "'":
                i += 1
            continue
        if c == ';':
            return line[:i]
        i += 1
    return line


# ---------------------------------------------------------------------------
# the assembler
# ---------------------------------------------------------------------------
class Assembler:
    def __init__(self, include_dirs=(), case=False):
        self.include_dirs = list(include_dirs)
        self.case = case
        self.longbr = set()     # (file:line) of branches made long
        self.symbols = {}
        self.prev_symbols = {}
        self.listing = []

    # --- symbols -----------------------------------------------------------
    def full_name(self, name):
        if name[0] in '@.':
            return self.scope + name
        return name

    def key(self, name):
        n = self.full_name(name)
        return n if self.case else n.upper()

    def lookup(self, name):
        key = self.key(name)
        if key in self.symbols:
            return self.symbols[key]
        if key in self.prev_symbols:
            self.used_prev = True
            return self.prev_symbols[key]
        self.unresolved = True
        raise Undefined(name)

    def define(self, name, value, redefine=False):
        key = self.key(name)
        if key in self.symbols and not redefine and self.symbols[key] != value:
            raise AsmError('symbol %s defined twice' % name)
        self.symbols[key] = value

    def eval(self, text, need=False):
        """Value of an expression, or None if it uses an undefined symbol."""
        try:
            return Expr(self, text).value()
        except Undefined as e:
            if need or self.final:
                raise AsmError('undefined symbol: %s' % e)
            return None

    # --- output ------------------------------------------------------------
    def emit(self, *bs):
        for b in bs:
            if self.final:
                if self.pc in self.mem and self.mem[self.pc] != (b & 0xFF):
                    raise AsmError('address $%04X written twice' % self.pc)
                self.mem[self.pc] = b & 0xFF
                self.order.append(self.pc)
            self.line_bytes.append(b & 0xFF)
            self.pc = (self.pc + 1) & 0xFFFF

    def emit_op(self, op):
        if op > 0xFF:
            self.emit(op >> 8, op & 0xFF)
        else:
            self.emit(op)

    def emit16(self, v):
        self.emit((v >> 8) & 0xFF, v & 0xFF)

    # --- driver ------------------------------------------------------------
    def assemble(self, path):
        self.path = path
        for passno in range(1, 12):
            self.final = False
            self.run_pass()
            changed = self.symbols != self.prev_symbols
            self.prev_symbols = dict(self.symbols)
            if not changed and passno >= 2:
                break
        else:
            raise AsmError('symbol values did not settle (oscillating sizes?)')
        self.final = True
        self.run_pass()
        if self.symbols != self.prev_symbols:
            raise AsmError('internal: final pass changed symbol values')

    def run_pass(self):
        self.symbols = {}
        self.pc = 0
        self.dp = 0
        self.scope = ''
        self.mem = {}
        self.order = []
        self.segments = []      # list of [start, bytes] in emission order
        self.exec_addr = None
        self.listing = []
        self.cond = []
        self.ended = False
        self.autobr = False
        self.process_file(self.path)

    def find_file(self, name, rel):
        cands = [os.path.join(os.path.dirname(rel), name)] + \
                [os.path.join(d, name) for d in self.include_dirs] + [name]
        for c in cands:
            if os.path.exists(c):
                return c
        raise AsmError('cannot find %s' % name)

    def process_file(self, path):
        with open(path, encoding='latin-1') as f:
            lines = f.read().split('\n')
        for n, line in enumerate(lines, 1):
            if self.ended:
                return
            self.where = '%s:%d' % (path, n)
            try:
                self.line(line, path)
            except AsmError as e:
                raise AsmError('%s: %s\n    %s' % (self.where, e, line.strip()))

    def line(self, raw, path):
        line = raw.rstrip('\r\n').expandtabs(8)
        if not line.strip() or line[0] in '*;#':
            if self.final:
                self.listing.append((None, b'', raw))
            return
        line = strip_comment(line).rstrip()
        label = None
        m = re.match(r'^([A-Za-z_.@][A-Za-z0-9_.@$?]*):?', line)
        if line and not line[0].isspace() and m:
            label = m.group(1)
            rest = line[m.end():]
        else:
            m2 = re.match(r'^\s+([A-Za-z_.@][A-Za-z0-9_.@$?]*):(\s|$)', line)
            if m2:
                label = m2.group(1)
                rest = line[m2.end():]
            else:
                rest = line
        rest = rest.strip()
        parts = rest.split(None, 1)
        op = parts[0].upper() if parts else ''
        operand = parts[1].strip() if len(parts) > 1 else ''

        # conditionals are processed even while skipping
        if op in ('IF', 'IFDEF', 'IFNDEF', 'ELSE', 'ENDIF', 'ENDC'):
            self.conditional(op, operand)
            return
        if self.cond and not all(self.cond):
            return

        self.line_bytes = []
        start_pc = self.pc
        if label and op not in ('EQU', '=', 'SET'):
            if label[0] not in '@.':
                self.scope = label
            self.define(label, self.pc)
        if op:
            self.statement(label, op, operand, path)
        if self.final:
            self.listing.append((start_pc, bytes(self.line_bytes), raw))
        if self.line_bytes:
            if self.segments and self.segments[-1][0] + len(self.segments[-1][1]) == start_pc:
                self.segments[-1][1].extend(self.line_bytes)
            else:
                self.segments.append([start_pc, bytearray(self.line_bytes)])

    def conditional(self, op, operand):
        if op == 'IF':
            v = self.eval(operand, need=True) if all(self.cond) else 0
            self.cond.append(bool(v))
        elif op in ('IFDEF', 'IFNDEF'):
            key = self.key(operand)
            d = key in self.symbols or key in self.prev_symbols
            self.cond.append(d if op == 'IFDEF' else not d)
        elif op == 'ELSE':
            if not self.cond:
                raise AsmError('ELSE without IF')
            self.cond[-1] = not self.cond[-1]
        else:
            if not self.cond:
                raise AsmError('ENDIF without IF')
            self.cond.pop()

    # --- directives and instructions --------------------------------------
    def statement(self, label, op, operand, path):
        if op in ('EQU', '=', 'SET'):
            if not label:
                raise AsmError('%s needs a label' % op)
            v = self.eval(operand)
            if v is None:
                v = 0
            if label[0] not in '@.':
                pass
            self.define(label, v & 0xFFFFFFFF if v >= 0 else v, redefine=(op == 'SET'))
            return
        if op == 'ORG':
            self.pc = self.eval(operand, need=True) & 0xFFFF
            return
        if op == 'SETDP':
            v = self.eval(operand, need=True)
            self.dp = (v >> 8) & 0xFF if v > 0xFF else v & 0xFF
            return
        if op in ('FCB', '.BYTE', '.DB', 'DB', 'FCC', 'FCN', 'FCS', '.ASCII', '.ASCIZ'):
            items = split_operands(operand)
            out = []
            for it in items:
                if len(it) >= 2 and it[0] == it[-1] and it[0] in '"/' and \
                        (op in ('FCC', 'FCN', 'FCS', '.ASCII', '.ASCIZ') or it[0] == '"'):
                    out.extend(ord(c) for c in unescape(it[1:-1]))
                else:
                    v = self.eval(it)
                    out.append(0 if v is None else v)
            if op == 'FCS' and out:
                out[-1] |= 0x80
            if op in ('FCN', '.ASCIZ'):
                out.append(0)
            for b in out:
                if self.final and not -128 <= b <= 255:
                    raise AsmError('byte value out of range: %d' % b)
                self.emit(b)
            return
        if op in ('FDB', '.WORD', '.DW', 'DW'):
            for it in split_operands(operand):
                v = self.eval(it)
                self.emit16(0 if v is None else v)
            return
        if op in ('FQB', '.LONG', 'DD'):
            for it in split_operands(operand):
                v = self.eval(it) or 0
                self.emit((v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)
            return
        if op in ('RMB', '.DS', 'DS', '.BLKB'):
            self.pc = (self.pc + self.eval(operand, need=True)) & 0xFFFF
            return
        if op in ('ZMB', 'FILL', 'BSZ'):
            ops = split_operands(operand)
            if op == 'FILL' and len(ops) == 2:
                val, cnt = self.eval(ops[0], need=True), self.eval(ops[1], need=True)
            else:
                val, cnt = 0, self.eval(ops[0], need=True)
            for _ in range(cnt):
                self.emit(val)
            return
        if op == 'ALIGN':
            n = self.eval(operand, need=True)
            while self.pc % n:
                self.emit(0)
            return
        if op in ('INCLUDE', 'USE'):
            name = operand.strip().strip('"\'')
            saved = self.where
            self.process_file(self.find_file(name, path))
            self.where = saved
            self.line_bytes = []    # (the included lines' bytes are theirs)
            return
        if op == 'INCLUDEBIN':
            name = operand.strip().strip('"\'')
            with open(self.find_file(name, path), 'rb') as f:
                for b in f.read():
                    self.emit(b)
            return
        if op == 'END':
            if operand:
                self.exec_addr = self.eval(operand)
            self.ended = True
            return
        if op == 'ERROR':
            if self.final:
                raise AsmError('ERROR: %s' % operand.strip('"'))
            return
        if op == 'PRAGMA':
            for p in operand.lower().replace(',', ' ').split():
                if p == 'autobranchlength':
                    self.autobr = True
                elif p == 'noautobranchlength':
                    self.autobr = False
            return
        if op in ('NAM', 'TTL', 'PAGE', 'OPT', 'SPC'):
            return
        self.instruction(op, operand)

    # --- instruction encoding ---------------------------------------------
    def instruction(self, op, operand):
        if op in INH:
            if operand and not operand.startswith(';'):
                pass  # tolerate trailing text
            self.emit_op(INH[op])
            return
        if op in IMM8ONLY:
            if not operand.startswith('#'):
                raise AsmError('%s needs #immediate' % op)
            v = self.eval(operand[1:])
            self.emit(IMM8ONLY[op], 0 if v is None else v)
            return
        if op in BR8 and self.autobr:
            # once long, long in every later pass, so the sizes settle
            v = self.eval(operand)
            off = 0 if v is None else v - (self.pc + 2)
            if self.where in self.longbr or (v is not None and not -128 <= off <= 127):
                self.longbr.add(self.where)
                op = {'BRA': 'LBRA', 'BSR': 'LBSR'}.get(op, 'L' + op)
        if op in BR8:
            v = self.eval(operand)
            off = 0 if v is None else v - (self.pc + 2)
            if self.final and not -128 <= off <= 127:
                raise AsmError('branch out of range (%d); use L%s' % (off, op))
            self.emit(BR8[op], off & 0xFF)
            return
        if op in BR16:
            code = BR16[op]
            size = 4 if code > 0xFF else 3
            v = self.eval(operand)
            off = 0 if v is None else v - (self.pc + size)
            self.emit_op(code)
            self.emit16(off & 0xFFFF)
            return
        if op in STACK:
            bits = 0
            for r in split_operands(operand):
                r = r.upper()
                if r in ('S', 'U'):
                    if (op[-1] == 'S') == (r == 'S'):
                        raise AsmError('cannot push/pull %s on its own stack' % r)
                    bits |= 0x40
                elif r in PSH_BITS:
                    bits |= PSH_BITS[r]
                elif r:
                    raise AsmError('bad register %s' % r)
            self.emit(STACK[op], bits)
            return
        if op in XFER:
            regs = split_operands(operand)
            if len(regs) != 2:
                raise AsmError('%s needs two registers' % op)
            try:
                a, b = TFR_REGS[regs[0].upper()], TFR_REGS[regs[1].upper()]
            except KeyError:
                raise AsmError('bad register in %s' % operand)
            self.emit(XFER[op], (a << 4) | b)
            return
        if op in LEA:
            self.emit(LEA[op])
            self.indexed(operand)
            return
        if op in RMW:
            base = RMW[op]
            self.general(operand, dir_op=base, idx_op=base + 0x60, ext_op=base + 0x70,
                         imm_op=None, width=8)
            return
        if op in ALU:
            code, width, imm_ok = ALU[op]
            pre = code & 0xFF00
            c = code & 0xFF
            self.general(operand, dir_op=pre | (c + 0x10), idx_op=pre | (c + 0x20),
                         ext_op=pre | (c + 0x30), imm_op=(code if imm_ok else None),
                         width=width)
            return
        raise AsmError('unknown instruction %s' % op)

    def general(self, operand, dir_op, idx_op, ext_op, imm_op, width):
        s = operand.strip()
        if not s:
            raise AsmError('missing operand')
        if s[0] == '#':
            if imm_op is None:
                raise AsmError('immediate mode not allowed')
            v = self.eval(s[1:])
            v = 0 if v is None else v
            self.emit_op(imm_op)
            if width == 8:
                if self.final and not -128 <= v <= 255:
                    raise AsmError('immediate value out of range: %d' % v)
                self.emit(v)
            else:
                self.emit16(v)
            return
        if s[0] == '[' or ',' in s:
            self.emit_op(idx_op)
            self.indexed(s)
            return
        force = None
        if s[0] == '<':
            force, s = 'dir', s[1:]
        elif s[0] == '>':
            force, s = 'ext', s[1:]
        v = self.eval(s)
        if force == 'dir' or (force is None and v is not None and
                              ((v >> 8) & 0xFF) == self.dp and 0 <= v <= 0xFFFF
                              and not self.used_prev_only(s)):
            self.emit_op(dir_op)
            self.emit(0 if v is None else v & 0xFF)
        else:
            self.emit_op(ext_op)
            self.emit16(0 if v is None else v)

    def used_prev_only(self, s):
        """True if the expression depends on a symbol not yet defined in this
        pass (forward reference).  Those stay extended so sizes cannot
        oscillate between passes."""
        self.unresolved = False
        saved_prev = self.prev_symbols
        self.prev_symbols = {}
        try:
            Expr(self, s).value()
            return False
        except Undefined:
            return True
        finally:
            self.prev_symbols = saved_prev

    def indexed(self, operand):
        s = operand.strip()
        indirect = False
        if s.startswith('['):
            if not s.endswith(']'):
                raise AsmError('missing ]')
            indirect = True
            s = s[1:-1].strip()
        ind = 0x10 if indirect else 0x00
        if ',' not in s:
            # extended indirect [addr]
            if not indirect:
                raise AsmError('bad indexed operand')
            v = self.eval(s)
            self.emit(0x9F)
            self.emit16(0 if v is None else v)
            return
        off, reg = s.rsplit(',', 1)
        off, reg = off.strip(), reg.strip().upper()
        # auto increment / decrement
        m = re.match(r'^(-{0,2})([XYUS])(\+{0,2})$', reg)
        if m and (m.group(1) or m.group(3)):
            if off:
                raise AsmError('offset not allowed with auto inc/dec')
            r = IDX_REGS[m.group(2)]
            pre, post = m.group(1), m.group(3)
            if pre and post:
                raise AsmError('bad auto inc/dec')
            code = {'+': 0x80, '++': 0x81, '-': 0x82, '--': 0x83}[pre or post]
            if indirect and code in (0x80, 0x82):
                raise AsmError('single inc/dec not allowed indirect')
            self.emit(code | r | ind)
            return
        if reg in ('PC', 'PCR'):
            force = None
            if off.startswith('<'):
                force, off = 8, off[1:]
            elif off.startswith('>'):
                force, off = 16, off[1:]
            v = self.eval(off) if off else 0
            # offset relative to the end of the instruction
            if reg == 'PCR':
                base8 = self.pc + 2
                rel8 = None if v is None else v - base8
            else:
                rel8 = v
            fits8 = rel8 is not None and -128 <= rel8 <= 127 and \
                not (reg == 'PCR' and self.used_prev_only(off))
            if force == 8 or (force is None and fits8):
                self.emit(0x8C | ind)
                self.emit(0 if rel8 is None else rel8 & 0xFF)
            else:
                rel16 = 0 if v is None else (v - (self.pc + 3) if reg == 'PCR' else v)
                self.emit(0x8D | ind)
                self.emit16(rel16 & 0xFFFF)
            return
        if reg not in IDX_REGS:
            raise AsmError('bad index register %s' % reg)
        r = IDX_REGS[reg]
        if off.upper() == 'A':
            self.emit(0x86 | r | ind); return
        if off.upper() == 'B':
            self.emit(0x85 | r | ind); return
        if off.upper() == 'D':
            self.emit(0x8B | r | ind); return
        if off == '':
            self.emit(0x84 | r | ind); return
        force = None
        if off.startswith('<<'):
            force, off = 5, off[2:]
        elif off.startswith('<'):
            force, off = 8, off[1:]
        elif off.startswith('>'):
            force, off = 16, off[1:]
        v = self.eval(off)
        fwd = self.used_prev_only(off)
        if v is not None and not fwd and force is None:
            if v == 0:
                self.emit(0x84 | r | ind); return
            if -16 <= v <= 15 and not indirect:
                self.emit(r | (v & 0x1F)); return
            if -128 <= v <= 127:
                force = 8
        if force == 5:
            self.emit(r | ((v or 0) & 0x1F)); return
        if force == 8:
            self.emit(0x88 | r | ind); self.emit((v or 0) & 0xFF); return
        self.emit(0x89 | r | ind); self.emit16((v or 0) & 0xFFFF)


# ---------------------------------------------------------------------------
# output
# ---------------------------------------------------------------------------
def write_decb(asm, f):
    out = bytearray()
    for start, data in asm.segments:
        pos = 0
        while pos < len(data):
            chunk = data[pos:pos + 0xFF00]
            a = start + pos
            out += bytes([0, len(chunk) >> 8, len(chunk) & 0xFF, a >> 8, a & 0xFF]) + chunk
            pos += len(chunk)
    ex = asm.exec_addr
    if ex is None:
        ex = asm.segments[0][0] if asm.segments else 0
    out += bytes([0xFF, 0, 0, (ex >> 8) & 0xFF, ex & 0xFF])
    f.write(out)


def image(asm, base, size):
    if base is None:
        base = min(asm.mem) if asm.mem else 0
    if size is None:
        size = (max(asm.mem) + 1 - base) if asm.mem else 0
    img = bytearray(size)
    for a, b in asm.mem.items():
        if base <= a < base + size:
            img[a - base] = b
        else:
            raise AsmError('address $%04X outside the image window' % a)
    return img


def main():
    ap = argparse.ArgumentParser(description='6809 cross-assembler for Tang09')
    ap.add_argument('source')
    ap.add_argument('-o', '--output')
    ap.add_argument('-f', '--format', choices=['decb', 'raw', 'hex'], default='decb')
    ap.add_argument('-l', '--listing')
    ap.add_argument('-s', '--symbols')
    ap.add_argument('-I', '--include', action='append', default=[])
    ap.add_argument('--base', type=lambda x: int(x, 0))
    ap.add_argument('--size', type=lambda x: int(x, 0))
    ap.add_argument('--case', action='store_true', help='case-sensitive symbols (lwasm)')
    a = ap.parse_args()
    asm = Assembler(a.include, a.case)
    asm.used_prev = False
    asm.unresolved = False
    try:
        asm.assemble(a.source)
        out = a.output or os.path.splitext(a.source)[0] + \
            {'decb': '.bin', 'raw': '.raw', 'hex': '.hex'}[a.format]
        if a.format == 'decb':
            with open(out, 'wb') as f:
                write_decb(asm, f)
        else:
            img = image(asm, a.base, a.size)
            if a.format == 'raw':
                with open(out, 'wb') as f:
                    f.write(img)
            else:
                with open(out, 'w') as f:
                    f.write(''.join('%02X\n' % b for b in img))
    except AsmError as e:
        print('as09: error: %s' % e, file=sys.stderr)
        sys.exit(1)
    if a.listing:
        with open(a.listing, 'w') as f:
            for pc, bs, src in asm.listing:
                if pc is None:
                    f.write('%-26s%s\n' % ('', src))
                    continue
                hexs = ''.join('%02X' % b for b in bs[:8])
                f.write('%04X  %-20s%s\n' % (pc, hexs, src))
                for i in range(8, len(bs), 8):
                    f.write('      %-20s\n' % ''.join('%02X' % b for b in bs[i:i + 8]))
    if a.symbols:
        with open(a.symbols, 'w') as f:
            for k in sorted(asm.symbols):
                f.write('%-24s $%04X\n' % (k, asm.symbols[k] & 0xFFFF))
    used = len(asm.mem)
    print('as09: %s -> %s, %d bytes' % (a.source, out, used))


if __name__ == '__main__':
    main()
