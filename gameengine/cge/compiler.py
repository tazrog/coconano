"""compiler.py -- CoCo Game Script to 6809 assembly.

The language is a small, BASIC-like one made for games: whole numbers
(16-bit, -32768 to 32767), no line numbers, block IF and loops, subroutines,
and statements for the screen, sprites, keys, joysticks, sound and the
CoCo2 Nano's extra memory.  See the README for the whole of it.

compile_source(text, sprites, options) gives the assembly, which build.py
assembles with lwasm into a LOADM file and puts on a disk.
"""
import os, re
from . import modes, sprites as spr, font

HERE = os.path.dirname(os.path.abspath(__file__))
RUNTIME = os.path.join(HERE, 'runtime.asm')


class CompileError(Exception):
    def __init__(self, line, msg):
        super().__init__('line %d: %s' % (line, msg))
        self.line, self.msg = line, msg


# --- tokens --------------------------------------------------------------------------
KEYWORDS = set('''MODE CLS PLOT COLOR LINE RECT BOX SPRITE TEXT TEXTCOLOR FLIP VSYNC WAIT SOUND
SAVESCREEN LOADSCREEN SLOTS VIEW POKE XPOKE RANDOMIZE ARTIFACT IN DIM AS BYTE WORD CONST TABLE IF THEN ELSE ELSEIF END
WHILE WEND DO LOOP UNTIL FOR TO STEP NEXT EXIT SUB CALL GOSUB RETURN GOTO ASM AND OR XOR NOT
MOD MEMORY'''.split())

TOKEN = re.compile(r'''
   (?P<ws>[ \t]+)
 | (?P<rem>(REM\b|').*)
 | (?P<num>&H[0-9A-F]+|\$[0-9A-F]+|%[01]+|\d+)
 | (?P<str>"[^"\n]*")
 | (?P<name>[A-Z_][A-Z0-9_]*)
 | (?P<op><>|<=|>=|[-+*/=<>(),:;])
''', re.X | re.I)


class Tok:
    def __init__(self, kind, val, line):
        self.kind, self.val, self.line = kind, val, line

    def __repr__(self):
        return '%s:%r' % (self.kind, self.val)


def lex(text):
    """Lines of tokens; a ':' splits a line into statements."""
    out = []
    asm_block = None
    for n, raw in enumerate(text.split('\n'), 1):
        if asm_block is not None:                       # ASM ... END ASM: verbatim
            if raw.strip().upper() == 'END ASM':
                out.append([Tok('asm', '\n'.join(asm_block), n)])
                asm_block = None
            else:
                asm_block.append(raw)
            continue
        if raw.strip().upper() == 'ASM':
            asm_block = []
            continue
        toks, pos = [], 0
        while pos < len(raw):
            m = TOKEN.match(raw, pos)
            if not m:
                raise CompileError(n, 'I do not understand %r' % raw[pos:pos + 10])
            pos = m.end()
            k = m.lastgroup
            if k in ('ws', 'rem'):
                continue
            v = m.group()
            if k == 'num':
                u = v.upper()
                if u.startswith('&H'):
                    v = int(u[2:], 16)
                elif u.startswith('$'):
                    v = int(u[1:], 16)
                elif u.startswith('%'):
                    v = int(u[1:], 2)
                else:
                    v = int(u)
                if v > 65535:
                    raise CompileError(n, 'the number %d is more than 16 bits' % v)
            elif k == 'str':
                v = v[1:-1]
            elif k == 'name':
                v = v.upper()
                if v in KEYWORDS:
                    k = 'kw'
            toks.append(Tok(k, v, n))
        # statements: split at ':' (a label is NAME ':' at the start)
        stmt = []
        for t in toks:
            # a one-line IF keeps the rest of its line, ':'s and all
            oneline_if = stmt and stmt[0].kind == 'kw' and stmt[0].val == 'IF' and \
                any(x.kind == 'kw' and x.val == 'THEN' for x in stmt) and \
                not (stmt[-1].kind == 'kw' and stmt[-1].val == 'THEN')
            if t.kind == 'op' and t.val == ':' and oneline_if:
                stmt.append(t)
                continue
            if t.kind == 'op' and t.val == ':':
                if len(stmt) == 1 and stmt[0].kind == 'name' and not out_has_label(stmt):
                    out.append([Tok('label', stmt[0].val, n)])
                    stmt = []
                    continue
                if stmt:
                    out.append(stmt)
                stmt = []
            else:
                stmt.append(t)
        if stmt:
            out.append(stmt)
    if asm_block is not None:
        raise CompileError(len(text.split('\n')), 'ASM without END ASM')
    return out


def out_has_label(stmt):
    return False


# --- expressions ---------------------------------------------------------------------
# An expression node: ('num', v) ('var', name) ('idx', name, expr) ('call', name, [args])
# ('str', s) ('neg', e) ('not', e) ('bin', op, a, b)
FUNCS = {'RND': 1, 'KEY': 1, 'ANYKEY': 0, 'JOY': 1, 'FIRE': 1, 'POINT': 2, 'ABS': 1, 'PEEK': 1,
         'XPEEK': 2, 'FRAMES': 0, 'MIN': 2, 'MAX': 2, 'WIDTH': 1, 'HEIGHT': 1, 'HIT': 8, 'SGN': 1}

KEYMAP = {}
for _r, _row in enumerate(['@ABCDEFG', 'HIJKLMNO', 'PQRSTUVW', 'XYZ', '01234567', '89:;,-./']):
    for _c, _ch in enumerate(_row):
        KEYMAP[_ch] = (_c, _r)
KEYMAP.update({'UP': (3, 3), 'DOWN': (4, 3), 'LEFT': (5, 3), 'RIGHT': (6, 3), 'SPACE': (7, 3),
               ' ': (7, 3), 'ENTER': (0, 6), 'CLEAR': (1, 6), 'BREAK': (2, 6), 'SHIFT': (7, 6)})


class Parser:
    def __init__(self, toks):
        self.t, self.i = toks, 0

    def peek(self, k=0):
        return self.t[self.i + k] if self.i + k < len(self.t) else None

    def at(self, kind, val=None):
        p = self.peek()
        return p is not None and p.kind == kind and (val is None or p.val == val)

    def take(self, kind=None, val=None, what=None):
        p = self.peek()
        if p is None or (kind and p.kind != kind) or (val is not None and p.val != val):
            raise CompileError(self.line(), 'expected %s' % (what or val or kind))
        self.i += 1
        return p

    def line(self):
        p = self.peek() or (self.t[-1] if self.t else None)
        return p.line if p else 0

    def done(self):
        return self.i >= len(self.t)

    def end(self):
        if not self.done():
            raise CompileError(self.line(), 'unexpected %r' % self.peek().val)

    def opt(self, kind, val=None):
        if self.at(kind, val):
            return self.take()
        return None

    # precedence: OR XOR < AND < NOT < comparison < + - < * / MOD < unary
    def expr(self):
        a = self.p_and()
        while self.at('kw', 'OR') or self.at('kw', 'XOR'):
            op = self.take().val
            a = ('bin', op, a, self.p_and())
        return a

    def p_and(self):
        a = self.p_not()
        while self.at('kw', 'AND'):
            self.take()
            a = ('bin', 'AND', a, self.p_not())
        return a

    def p_not(self):
        if self.opt('kw', 'NOT'):
            return ('not', self.p_not())
        return self.p_cmp()

    def p_cmp(self):
        a = self.p_add()
        if self.peek() and self.peek().kind == 'op' and self.peek().val in ('=', '<>', '<', '>', '<=', '>='):
            op = self.take().val
            a = ('bin', op, a, self.p_add())
        return a

    def p_add(self):
        a = self.p_mul()
        while self.at('op', '+') or self.at('op', '-'):
            op = self.take().val
            a = ('bin', op, a, self.p_mul())
        return a

    def p_mul(self):
        a = self.p_un()
        while self.at('op', '*') or self.at('op', '/') or self.at('kw', 'MOD'):
            op = self.take().val
            a = ('bin', op, a, self.p_un())
        return a

    def p_un(self):
        if self.opt('op', '-'):
            e = self.p_un()
            return ('num', (-e[1]) & 0xFFFF) if e[0] == 'num' else ('neg', e)
        if self.opt('op', '+'):
            return self.p_un()
        return self.p_prim()

    def p_prim(self):
        p = self.peek()
        if p is None:
            raise CompileError(self.line(), 'expected a value')
        if p.kind == 'num':
            self.take()
            return ('num', p.val & 0xFFFF)
        if p.kind == 'str':
            self.take()
            return ('str', p.val)
        if self.opt('op', '('):
            e = self.expr()
            self.take('op', ')')
            return e
        if p.kind == 'name':
            self.take()
            if p.val in FUNCS:
                args = []
                if self.opt('op', '('):
                    if not self.at('op', ')'):
                        args.append(self.arg_of(p.val))
                        while self.opt('op', ','):
                            args.append(self.expr())
                    self.take('op', ')')
                if len(args) != FUNCS[p.val]:
                    raise CompileError(p.line, '%s takes %d value%s' % (p.val, FUNCS[p.val], '' if FUNCS[p.val] == 1 else 's'))
                return ('call', p.val, args, p.line)
            if self.opt('op', '('):
                e = self.expr()
                self.take('op', ')')
                return ('idx', p.val, e, p.line)
            return ('var', p.val, p.line)
        raise CompileError(p.line, 'unexpected %r' % p.val)

    def arg_of(self, f):
        """KEY(UP), KEY("A"), WIDTH(SHIP): a name or string as it is."""
        if f in ('KEY', 'WIDTH', 'HEIGHT'):
            p = self.peek()
            if p.kind in ('name', 'str') and self.peek(1) and self.peek(1).val == ')':
                self.take()
                return ('str', p.val) if p.kind == 'str' else ('name', p.val)
            if p.kind == 'op' and p.val in ',:;-./' and f == 'KEY':
                self.take()
                return ('str', p.val)
        return self.expr()

    def args(self, n_min, n_max=None):
        n_max = n_max or n_min
        out = [self.expr()]
        while self.opt('op', ','):
            out.append(self.expr())
        if not n_min <= len(out) <= n_max:
            raise CompileError(self.line(), 'expected %d to %d values' % (n_min, n_max) if n_max != n_min
                               else 'expected %d values' % n_min)
        return out


# --- the generator ---------------------------------------------------------------------
BRANCH = {'=': 'lbeq', '<>': 'lbne', '<': 'lblt', '>': 'lbgt', '<=': 'lble', '>=': 'lbge'}
INVERSE = {'=': '<>', '<>': '=', '<': '>=', '>=': '<', '>': '<=', '<=': '>'}

VIDBASE = 0x0E00
TOP32 = 0x7C00          # BASIC keeps its strings and stack above here


class Gen:
    def __init__(self, sprites, options):
        self.sprites = {s['name'].upper(): s for s in sprites}
        self.opt = options
        self.memmodel = {'32K': 0, '64K': 1, 'NANO': 2}[options.get('memory', '32K').upper()]
        self.code, self.subs = [], []
        self.out = self.code
        self.nlabel = 0
        self.vars = {}            # name -> address expression
        self.ndp = 0
        self.bss = []             # (label, bytes)
        self.arrays = {}          # name -> ('word'|'byte', count)
        self.xarrays = {}         # the ones in the Nano's extra memory: name -> base
        self.xtop = 0
        self.tables = {}          # name -> ('word'|'byte', values)
        self.consts = {}
        self.strings = []
        self.modes_used = {}      # name -> pages
        self.cur_mode = None
        self.sprites_used = set()
        self.uses = set()
        self.loops = []           # (kind, continue label, exit label)
        self.labels_def, self.labels_ref = set(), {}
        self.subs_def, self.subs_ref = set(), {}
        self.slots = None
        self.max_slot = -1
        self.warnings = []

    # --- helpers
    def emit(self, *lines):
        self.out.extend(lines)

    def new(self, base='L'):
        self.nlabel += 1
        return '%s%d' % (base, self.nlabel)

    def var(self, name, line):
        if name == '@COL':
            return '<rt_col'
        if name in self.consts:
            raise CompileError(line, '%s is a constant' % name)
        if name in self.arrays or name in self.tables:
            raise CompileError(line, '%s is an array: %s(...)' % (name, name))
        if name not in self.vars:
            if self.ndp < 64:
                self.vars[name] = ('dp', 'DPAGE+$%02X' % (0x80 + 2 * self.ndp))
                self.ndp += 1
            else:
                self.vars[name] = ('ext', 'V_' + name)
                self.bss.append(('V_' + name, 2))
        kind, addr = self.vars[name]
        return ('<' if kind == 'dp' else '>') + 'V_' + name

    def simple(self, e):
        """An operand a 6809 instruction can take straight: '#n' or a variable."""
        if e[0] == 'num':
            return '#%d' % e[1]
        if e[0] == 'var':
            if e[1] in self.consts:
                return '#%d' % (self.consts[e[1]] & 0xFFFF)
            return self.var(e[1], e[2])
        if e[0] == 'call' and e[1] == 'FRAMES':
            return '<rt_frames'
        return None

    def const(self, e, line=0):
        """The value of a constant expression, or None."""
        if e[0] == 'num':
            v = e[1]
        elif e[0] == 'var' and e[1] in self.consts:
            v = self.consts[e[1]]
        elif e[0] == 'neg':
            c = self.const(e[1])
            return None if c is None else -c
        elif e[0] == 'bin' and e[1] in '+-*':
            a, b = self.const(e[2]), self.const(e[3])
            if a is None or b is None:
                return None
            v = {'+': a + b, '-': a - b, '*': a * b}[e[1]]
        elif e[0] == 'call' and e[1] in ('WIDTH', 'HEIGHT'):
            return self.sprite_dim(e)
        else:
            return None
        v &= 0xFFFF
        return v - 0x10000 if v >= 0x8000 else v

    def sprite_dim(self, e):
        a = e[2][0]
        name = a[1] if a[0] in ('name', 'var') else None
        sp = self.sprites.get(name)
        if sp is None:
            raise CompileError(e[3], 'no sprite called %s' % name)
        return sp['w'] if e[1] == 'WIDTH' else sp['h']

    # --- expressions: the value in D
    def ex(self, e):
        c = self.const(e)
        if c is not None:
            self.emit('         ldd    #%d' % c)
            return
        k = e[0]
        if k == 'var':
            self.emit('         ldd    %s' % self.var(e[1], e[2]))
        elif k == 'str':
            raise CompileError(0, 'a string can only be printed with TEXT')
        elif k == 'neg':
            self.ex(e[1])
            self.emit('         coma', '         comb', '         addd   #1')
        elif k == 'not':
            self.ex(e[1])
            self.emit('         coma', '         comb')
        elif k == 'idx':
            self.index(e)
        elif k == 'call':
            self.call(e)
        elif k == 'bin':
            self.binop(e)
        else:
            raise CompileError(0, 'cannot compute %r' % (e,))

    def index(self, e, store=False):
        """D the element's value (store: X its address)."""
        name = e[1]
        if name in self.tables:
            kind = self.tables[name][0]
            label = 'T_' + name
        elif name in self.arrays:
            kind = self.arrays[name][0]
            label = 'A_' + name
        else:
            raise CompileError(e[3], '%s is not an array: DIM %s(n) first' % (name, name))
        if store and name in self.tables:
            raise CompileError(e[3], '%s is a TABLE, which cannot be changed' % name)
        if name in self.xarrays and not store:
            self.ex(e[2])
            self.emit('         ldx    #XA_%s' % name, '         lbsr   %s' % ('rt_xget' if kind == 'word' else 'rt_xgetb'))
            return
        ci = self.const(e[2])
        if ci is not None:
            off = ci * (2 if kind == 'word' else 1)
            self.emit('         ldx    #%s+%d' % (label, off))
        else:
            self.ex(e[2])
            if kind == 'word':
                self.emit('         lslb', '         rola')
            self.emit('         addd   #%s' % label, '         tfr    d,x')
        if not store:
            if kind == 'word':
                self.emit('         ldd    ,x')
            else:
                self.emit('         ldb    ,x', '         clra')

    def binop(self, e):
        op, a, b = e[1], e[2], e[3]
        if op in BRANCH:
            t, f = self.new(), self.new()
            self.compare(e, t, True)
            self.emit('         ldd    #0', '         bra    %s' % f, '%s ldd #-1' % t, f)
            return
        sb = self.simple(b)
        if sb and op in ('+', '-', 'AND', 'OR', 'XOR'):
            self.ex(a)
            if op == '+':
                self.emit('         addd   %s' % sb)
            elif op == '-':
                self.emit('         subd   %s' % sb)
            else:
                ins = {'AND': 'and', 'OR': 'or', 'XOR': 'eor'}[op]
                if sb.startswith('#'):
                    v = int(sb[1:]) & 0xFFFF
                    self.emit('         %sa   #%d' % (ins, v >> 8), '         %sb   #%d' % (ins, v & 255))
                else:
                    self.emit('         %sa   %s' % (ins, sb), '         %sb   %s+1' % (ins, sb))
            return
        if op == '*':
            cb = self.const(b)
            if cb is not None and cb in (2, 4, 8, 16):          # shifts
                self.ex(a)
                for _ in range({2: 1, 4: 2, 8: 3, 16: 4}[cb]):
                    self.emit('         lslb', '         rola')
                return
        self.ex(a)
        self.emit('         pshs   d')
        self.ex(b)
        if op == '+':
            self.emit('         addd   ,s++')
        elif op == '-':
            self.emit('         std    <rt_t7', '         puls   d', '         subd   <rt_t7')
        elif op in ('AND', 'OR', 'XOR'):
            ins = {'AND': 'and', 'OR': 'or', 'XOR': 'eor'}[op]
            self.emit('         %sa   ,s+' % ins, '         %sb   ,s+' % ins)
        elif op in ('*', '/', 'MOD'):
            self.emit('         puls   x', '         stx    <rt_t0')
            self.emit('         lbsr   %s' % {'*': 'rt_mul', '/': 'rt_div', 'MOD': 'rt_mod'}[op])
        else:
            raise CompileError(0, 'unknown operator %s' % op)

    def compare(self, e, label, jump_if):
        """Branch to label if the comparison e is jump_if (true/false)."""
        op, a, b = e[1], e[2], e[3]
        if not jump_if:
            op = INVERSE[op]
        sb = self.simple(b)
        if sb:
            self.ex(a)
            self.emit('         cmpd   %s' % sb)
        else:
            self.ex(a)
            self.emit('         pshs   d')
            self.ex(b)
            self.emit('         std    <rt_t7', '         puls   d', '         cmpd   <rt_t7')
        self.emit('         %s   %s' % (BRANCH[op], label))

    def cond(self, e, label, jump_if):
        """Jump to label when condition e is jump_if."""
        if e[0] == 'bin' and e[1] in BRANCH:
            return self.compare(e, label, jump_if)
        if e[0] == 'not':
            return self.cond(e[1], label, not jump_if)
        if e[0] == 'bin' and e[1] in ('AND', 'OR') and self.is_bool(e[2]) and self.is_bool(e[3]):
            if (e[1] == 'AND') != jump_if:
                # AND jumping on false / OR jumping on true: either side does it
                self.cond(e[2], label, jump_if)
                self.cond(e[3], label, jump_if)
            else:
                skip = self.new()
                self.cond(e[2], skip, not jump_if)
                self.cond(e[3], label, jump_if)
                self.emit(skip)
            return
        self.ex(e)
        self.emit('         cmpd   #0', '         %s   %s' % ('lbne' if jump_if else 'lbeq', label))

    def is_bool(self, e):
        return (e[0] == 'bin' and e[1] in BRANCH) or e[0] == 'not' or \
               (e[0] == 'bin' and e[1] in ('AND', 'OR') and self.is_bool(e[2]) and self.is_bool(e[3])) or \
               (e[0] == 'call' and e[1] in ('KEY', 'ANYKEY', 'FIRE', 'HIT'))

    def call(self, e):
        f, args, line = e[1], e[2], e[3]
        if f == 'RND':
            self.ex(args[0])
            self.emit('         lbsr   rt_rnd')
        elif f == 'KEY':
            a = args[0]
            key = a[1] if a[0] in ('str', 'name') else None
            if key is None or key.upper() not in KEYMAP:
                raise CompileError(line, 'KEY takes a key: KEY(UP), KEY("A"), KEY(SPACE)...')
            col, row = KEYMAP[key.upper()]
            self.emit('         ldd    #$%02X%02X' % (~(1 << col) & 0xFF, 1 << row), '         lbsr   rt_key')
        elif f == 'ANYKEY':
            self.emit('         lbsr   rt_anyk')
        elif f in ('JOY', 'FIRE'):
            self.uses.add('JOY')
            self.ex(args[0])
            self.emit('         lbsr   %s' % ('rt_joy' if f == 'JOY' else 'rt_fire'))
        elif f == 'POINT':
            self.args_to(args, ['rt_x', 'rt_y'])
            self.emit('         lbsr   rt_point')
        elif f == 'ABS':
            self.ex(args[0])
            l = self.new()
            self.emit('         tsta', '         bpl    %s' % l, '         coma', '         comb', '         addd   #1', l)
        elif f == 'SGN':
            self.ex(args[0])
            l1, l2 = self.new(), self.new()
            self.emit('         cmpd   #0', '         beq    %s' % l2, '         bmi    %s' % l1,
                      '         ldd    #1', '         bra    %s' % l2, '%s ldd #-1' % l1, l2)
        elif f == 'PEEK':
            self.ex(args[0])
            self.emit('         tfr    d,x', '         ldb    ,x', '         clra')
        elif f == 'XPEEK':
            self.need_nano(line, 'XPEEK')
            self.uses.add('XMEM')
            self.args_to(args, ['rt_x', 'rt_y'])
            self.emit('         lbsr   rt_xpeek')
        elif f == 'FRAMES':
            self.emit('         ldd    <rt_frames')
        elif f in ('MIN', 'MAX'):
            self.ex(args[0])
            self.emit('         pshs   d')
            self.ex(args[1])
            l = self.new()
            self.emit('         cmpd   ,s', '         %s    %s' % ('ble' if f == 'MIN' else 'bge', l),
                      '         ldd    ,s', l, '         leas   2,s')
        elif f in ('WIDTH', 'HEIGHT'):
            self.emit('         ldd    #%d' % self.sprite_dim(e))
        elif f == 'HIT':
            # boxes (x1,y1,w1,h1) and (x2,y2,w2,h2) overlap
            for a in args:
                self.ex(a)
                self.emit('         pshs   d')
            # stack: h2 w2 y2 x2 h1 w1 y1 x1 (h2 at 0,s)
            no, done = self.new(), self.new()
            self.emit('         ldd    14,s', '         addd   10,s', '         cmpd   6,s', '         lble   %s' % no,
                      '         ldd    6,s', '         addd   2,s', '         cmpd   14,s', '         lble   %s' % no,
                      '         ldd    12,s', '         addd   8,s', '         cmpd   4,s', '         lble   %s' % no,
                      '         ldd    4,s', '         addd   ,s', '         cmpd   12,s', '         lble   %s' % no,
                      '         ldd    #-1', '         bra    %s' % done, '%s ldd #0' % no, '%s leas 16,s' % done)
        else:
            raise CompileError(line, 'unknown function %s' % f)

    def args_to(self, args, slots):
        """Values into runtime argument slots.  Plain ones straight there;
        otherwise all are worked out on the stack first, since working one
        out can call a routine that uses the slots."""
        if all(self.simple(a) or self.const(a) is not None for a in args):
            for a, s in zip(args, slots):
                self.ex(a)
                self.emit('         std    <%s' % s)
            return
        for a in args:
            self.ex(a)
            self.emit('         pshs   d')
        for s in reversed(slots[:len(args)]):
            self.emit('         puls   d', '         std    <%s' % s)

    def need_nano(self, line, what):
        if self.memmodel != 2:
            raise CompileError(line, '%s needs the CoCo2 Nano\'s extra memory: set the memory model to NANO' % what)

    # --- statements
    def block(self, stmts, i, stop):
        """Compile statements from i until one of stop; returns (index, the
        stopping statement's parser)."""
        while i < len(stmts):
            st = stmts[i]
            p = Parser(st)
            first = st[0]
            if first.kind == 'kw' and first.val in stop:
                return i, p
            if first.kind == 'kw' and first.val == 'END' and len(st) > 1 and ('END ' + st[1].val) in stop:
                return i, p
            i = self.statement(stmts, i)
        if stop:
            raise CompileError(stmts[-1][0].line if stmts else 0, 'missing %s' % ' or '.join(sorted(stop)))
        return i, None

    def statement(self, stmts, i):
        st = stmts[i]
        p = Parser(st)
        t = st[0]
        line = t.line
        if t.kind == 'asm':
            self.emit('* --- ASM (line %d)' % line, t.val, '* --- END ASM')
            return i + 1
        if t.kind == 'label':
            self.labels_def.add(t.val)
            self.emit('L_%s' % t.val)
            return i + 1
        if t.kind == 'name':
            # assignment
            name = p.take().val
            if p.opt('op', '('):
                ie = p.expr()
                p.take('op', ')')
                p.take('op', '=', 'an =')
                v = p.expr()
                p.end()
                kind = self.arrays.get(name, ('word',))[0] if name in self.arrays else None
                if name not in self.arrays:
                    raise CompileError(line, '%s is not an array: DIM %s(n) first' % (name, name))
                if name in self.xarrays:            # through the extra memory's port
                    self.ex(ie)
                    self.emit('         pshs   d')
                    self.ex(v)
                    self.emit('         std    <rt_xv', '         puls   d', '         ldx    #XA_%s' % name,
                              '         lbsr   %s' % ('rt_xput' if kind == 'word' else 'rt_xputb'))
                    return i + 1
                self.ex(v)
                self.emit('         pshs   d')
                self.index(('idx', name, ie, line), store=True)
                self.emit('         puls   d')
                self.emit('         std    ,x' if kind == 'word' else '         stb    ,x')
                return i + 1
            p.take('op', '=', 'an = (or this is not a statement I know)')
            v = p.expr()
            p.end()
            self.ex(v)
            self.emit('         std    %s' % self.var(name, line))
            return i + 1
        if t.kind != 'kw':
            raise CompileError(line, 'a statement cannot start with %r' % t.val)
        k = p.take().val
        h = getattr(self, 's_' + k, None)
        if h is None:
            raise CompileError(line, '%s cannot start a statement' % k)
        r = h(p, stmts, i, line)
        return i + 1 if r is None else r

    # the screen
    def s_MODE(self, p, stmts, i, line):
        tk = p.peek()
        if tk is None or tk.kind not in ('name', 'kw'):
            raise CompileError(line, 'MODE what? TEXT, SG4, SG6, SG8, SG12, SG24, CG1, RG1, CG2, RG2, CG3, RG3, CG6, RG6, RG6A')
        name = p.take().val
        try:
            m = modes.get(name)
        except KeyError:
            raise CompileError(line, 'no mode called %s' % name)
        # artifact colours need colour set 1
        css, pages = ('num', 1 if m.name == 'RG6A' else 0), 1
        if p.opt('op', ','):
            css = p.expr()
            if p.opt('op', ','):
                pg = p.expr()
                pages = self.const(pg)
                if pages not in (1, 2):
                    raise CompileError(line, 'pages is 1 or 2')
        p.end()
        if m.name == 'SG6':
            self.warnings.append('line %d: SG6 does not show on the CoCo2 Nano or a CoCo 2 with the MC6847T1 '
                                 '(it shows as SG4 there)' % line)
        self.modes_used[m.name] = max(self.modes_used.get(m.name, 1), pages)
        self.cur_mode = m
        self.ex(css)
        self.emit('         std    <rt_c', '         ldd    #%d' % pages, '         std    <rt_c2',
                  '         ldx    #MD_%s' % m.name, '         lbsr   rt_mode')

    def s_CLS(self, p, stmts, i, line):
        self.ex(p.expr() if not p.done() else ('num', 0))
        p.end()
        self.emit('         std    <rt_c', '         lbsr   rt_cls')

    def s_COLOR(self, p, stmts, i, line):
        self.ex(p.expr())
        p.end()
        self.emit('         std    <rt_col')

    def s_TEXTCOLOR(self, p, stmts, i, line):
        a = p.args(1, 2)
        self.ex(a[0])
        self.emit('         std    <rt_tcol')
        self.ex(a[1] if len(a) > 1 else ('num', 255))
        self.emit('         std    <rt_tbg')

    def colour_arg(self, a, n):
        """The optional last argument, a colour, else COLOR's."""
        if len(a) > n:
            return a[:n], a[n]
        return a, None

    def s_PLOT(self, p, stmts, i, line):
        a, c = self.colour_arg(p.args(2, 3), 2)
        self.args_to(a + [c or ('var', '@COL', line)], ['rt_x', 'rt_y', 'rt_c'])
        self.emit('         lbsr   rt_pset')

    def s_LINE(self, p, stmts, i, line):
        a, c = self.colour_arg(p.args(4, 5), 4)
        self.uses.add('LINE')
        self.args_to(a + [c or ('var', '@COL', line)], ['rt_x', 'rt_y', 'rt_x2', 'rt_y2', 'rt_c'])
        self.emit('         lbsr   rt_line')

    def s_RECT(self, p, stmts, i, line, routine='rt_rect'):
        a, c = self.colour_arg(p.args(4, 5), 4)
        self.uses.add('RECT')
        self.args_to(a + [c or ('var', '@COL', line)], ['rt_x', 'rt_y', 'rt_pw', 'rt_ph', 'rt_c'])
        self.emit('         lbsr   %s' % routine)

    def s_BOX(self, p, stmts, i, line):
        return self.s_RECT(p, stmts, i, line, 'rt_box')

    def s_SPRITE(self, p, stmts, i, line):
        name = p.take('name', what='a sprite\'s name').val
        sp = self.sprites.get(name)
        if sp is None:
            raise CompileError(line, 'no sprite called %s (draw it in the sprite editor)' % name)
        p.take('op', ',')
        a = p.args(2, 3)
        if len(a) == 3:
            fc = self.const(a[2])
            if fc is not None and not 0 <= fc < len(sp['frames']):
                raise CompileError(line, '%s has frames 0 to %d' % (name, len(sp['frames']) - 1))
        else:
            a.append(('num', 0))
        if self.cur_mode and spr.family(sp['mode']) != spr.family(self.cur_mode.name):
            raise CompileError(line, 'sprite %s is drawn for %s, and the screen is %s' % (name, sp['mode'], self.cur_mode.name))
        self.uses.add('SPRITE')
        self.sprites_used.add(name)
        self.args_to(a, ['rt_x', 'rt_y', 'rt_c'])
        self.emit('         ldx    #SP_%s' % name, '         lbsr   rt_sprite')

    def s_TEXT(self, p, stmts, i, line):
        a = [p.expr()]
        while p.opt('op', ',') or p.opt('op', ';'):
            a.append(p.expr())
        if len(a) < 3:
            raise CompileError(line, 'TEXT x, y, then what to print')
        p.end()
        if self.cur_mode is None or self.cur_mode.name not in ('TEXT', 'SG4'):
            self.uses.add('FONT')
            self.uses.add('RECT')
        self.args_to(a[:2], ['rt_x', 'rt_y'])
        for item in a[2:]:
            if item[0] == 'str':
                label = 'S%d' % len(self.strings)
                self.strings.append((label, item[1]))
                self.emit('         ldd    <rt_tcol', '         std    <rt_c', '         ldd    <rt_tbg',
                          '         std    <rt_c2', '         ldx    #%s' % label, '         lbsr   rt_text')
            else:
                self.emit('         ldd    <rt_x', '         pshs   d', '         ldd    <rt_y', '         pshs   d')
                self.ex(item)
                self.emit('         lbsr   rt_numtx', '         puls   d', '         std    <rt_y',
                          '         puls   d', '         std    <rt_x', '         ldd    <rt_tcol',
                          '         std    <rt_c', '         ldd    <rt_tbg', '         std    <rt_c2',
                          '         lbsr   rt_text')

    def s_FLIP(self, p, stmts, i, line):
        p.end()
        self.emit('         lbsr   rt_flip')

    def s_VSYNC(self, p, stmts, i, line):
        p.end()
        self.emit('         lbsr   rt_vsync')

    def s_WAIT(self, p, stmts, i, line):
        self.ex(p.expr())
        p.end()
        self.emit('         lbsr   rt_wait')

    def s_SOUND(self, p, stmts, i, line):
        self.uses.add('SOUND')
        self.args_to(p.args(2), ['rt_x', 'rt_y'])
        self.emit('         lbsr   rt_sound')

    def s_SLOTS(self, p, stmts, i, line):
        n = self.const(p.expr())
        p.end()
        if n is None or not 1 <= n <= 128:
            raise CompileError(line, 'SLOTS takes a number 1 to 128')
        self.slots = n

    def s_SAVESCREEN(self, p, stmts, i, line, routine='rt_ssave'):
        e = p.expr()
        p.end()
        c = self.const(e)
        if c is not None:
            self.max_slot = max(self.max_slot, c)
        else:
            self.max_slot = max(self.max_slot, 0)
        self.uses.add('SLOTS')
        self.ex(e)
        self.emit('         lbsr   %s' % routine)

    def s_LOADSCREEN(self, p, stmts, i, line):
        return self.s_SAVESCREEN(p, stmts, i, line, 'rt_sload')

    def s_VIEW(self, p, stmts, i, line):
        """VIEW x: the world of slots 0, 1, 2 ... side by side, from x pixels in."""
        self.uses.add('VIEW')
        self.uses.add('SLOTS')
        self.max_slot = max(self.max_slot, 1)
        self.ex(p.expr())
        p.end()
        self.emit('         lbsr   rt_view')

    def s_POKE(self, p, stmts, i, line):
        a = p.args(2)
        self.ex(a[0])
        self.emit('         pshs   d')
        self.ex(a[1])
        self.emit('         puls   x', '         stb    ,x')

    def s_XPOKE(self, p, stmts, i, line):
        self.need_nano(line, 'XPOKE')
        self.uses.add('XMEM')
        self.args_to(p.args(3), ['rt_x', 'rt_y', 'rt_c'])
        self.emit('         lbsr   rt_xpoke')

    def s_ARTIFACT(self, p, stmts, i, line):
        """ARTIFACT 1: RG6A's two hues swapped, for a machine of the other phase."""
        self.uses.add('ART')
        self.ex(p.expr())
        p.end()
        self.emit('         std    <rt_swap')

    def s_RANDOMIZE(self, p, stmts, i, line):
        p.end()
        self.emit('         ldd    <rt_frames', '         eora   #$5A', '         orb    #1', '         std    <rt_seed')

    def s_MEMORY(self, p, stmts, i, line):
        raise CompileError(line, 'the memory model is set in the project (or --memory), not in the script')

    # data
    def s_DIM(self, p, stmts, i, line):
        while True:
            name = p.take('name', what='an array name').val
            p.take('op', '(')
            n = self.const(p.expr())
            p.take('op', ')')
            if n is None or n < 0:
                raise CompileError(line, 'DIM needs a fixed size: DIM %s(100)' % name)
            kind = 'word'
            far = False
            for _ in range(2):
                if p.opt('kw', 'AS'):
                    kind = 'byte' if p.take('kw').val == 'BYTE' else 'word'
                if p.opt('kw', 'IN'):
                    tk = p.take(what='XMEM')
                    if tk.val != 'XMEM':
                        raise CompileError(line, 'IN XMEM: the only place an array can go')
                    self.need_nano(line, 'IN XMEM')
                    far = True
            if name in self.arrays or name in self.vars or name in self.tables:
                raise CompileError(line, '%s is already used' % name)
            self.arrays[name] = (kind, n + 1)
            size = (n + 1) * (2 if kind == 'word' else 1)
            if far or (self.memmodel == 2 and size >= 512):
                self.xarrays[name] = self.xtop
                self.xtop += (size + 1) & ~1
                self.uses.add('XARR')
            if not p.opt('op', ','):
                break
        p.end()

    def s_CONST(self, p, stmts, i, line):
        while True:
            name = p.take('name', what='a name').val
            p.take('op', '=')
            v = self.const(p.expr())
            if v is None:
                raise CompileError(line, 'a CONST must be a fixed number')
            if name in self.vars:
                raise CompileError(line, '%s is already a variable' % name)
            self.consts[name] = v
            if not p.opt('op', ','):
                break
        p.end()

    def s_TABLE(self, p, stmts, i, line):
        kind = 'word'
        if p.opt('kw', 'BYTE'):
            kind = 'byte'
        elif p.opt('kw', 'WORD'):
            pass
        name = p.take('name').val
        p.take('op', '=')
        vals = []
        while True:
            v = self.const(p.expr())
            if v is None:
                raise CompileError(line, 'a TABLE holds fixed numbers')
            vals.append(v)
            if not p.opt('op', ','):
                break
        p.end()
        if name in self.tables:
            self.tables[name][1].extend(vals)          # more of the same table
        else:
            self.tables[name] = (kind, vals)

    # control
    def s_IF(self, p, stmts, i, line):
        c = p.expr()
        p.take('kw', 'THEN')
        end = self.new()
        if not p.done():
            # one line: IF c THEN statement [ELSE statement]
            rest = p.t[p.i:]
            el = next((j for j, tk in enumerate(rest) if tk.kind == 'kw' and tk.val == 'ELSE'), None)
            thenpart = rest[:el] if el is not None else rest
            elsepart = rest[el + 1:] if el is not None else None
            nxt = self.new()
            self.cond(c, nxt, False)
            self.one(thenpart, line)
            if elsepart:
                self.emit('         lbra   %s' % end, nxt)
                self.one(elsepart, line)
                self.emit(end)
            else:
                self.emit(nxt)
            return i + 1
        nxt = self.new()
        self.cond(c, nxt, False)
        i += 1
        while True:
            i, q = self.block(stmts, i, {'ELSE', 'ELSEIF', 'END IF'})
            k = q.take().val
            if k == 'END':
                q.take('kw', 'IF')
                self.emit(nxt, end)
                return i + 1
            self.emit('         lbra   %s' % end, nxt)
            nxt = self.new()
            if k == 'ELSEIF':
                c = q.expr()
                q.take('kw', 'THEN')
                self.cond(c, nxt, False)
            i += 1

    def one(self, toks, line):
        """The statements in the rest of an IF line, split at its ':'s."""
        if not toks:
            raise CompileError(line, 'THEN what?')
        if len(toks) == 1 and toks[0].kind == 'num':
            raise CompileError(line, 'there are no line numbers: use a label and GOTO')
        part = []
        for tk in toks + [Tok('op', ':', line)]:
            if tk.kind == 'op' and tk.val == ':':
                if part:
                    if part[0].kind == 'kw' and part[0].val in ('IF', 'WHILE', 'DO', 'FOR', 'SUB'):
                        if part[0].val != 'IF':
                            raise CompileError(line, '%s cannot be on an IF line' % part[0].val)
                    self.statement([part], 0)
                part = []
            else:
                part.append(tk)

    def s_ELSE(self, p, stmts, i, line):
        raise CompileError(line, 'ELSE without IF')

    def s_WHILE(self, p, stmts, i, line):
        c = p.expr()
        p.end()
        top, out = self.new(), self.new()
        self.emit(top)
        self.cond(c, out, False)
        self.loops.append(('WHILE', top, out))
        i, q = self.block(stmts, i + 1, {'WEND', 'LOOP'})
        self.loops.pop()
        self.emit('         lbra   %s' % top, out)
        return i + 1

    def s_DO(self, p, stmts, i, line):
        top, out, test = self.new(), self.new(), self.new()
        self.emit(top)
        if p.opt('kw', 'WHILE'):
            self.cond(p.expr(), out, False)
        elif p.opt('kw', 'UNTIL'):
            self.cond(p.expr(), out, True)
        p.end()
        self.loops.append(('DO', test, out))
        i, q = self.block(stmts, i + 1, {'LOOP'})
        self.loops.pop()
        q.take()
        self.emit(test)
        if q.opt('kw', 'WHILE'):
            self.cond(q.expr(), top, True)
        elif q.opt('kw', 'UNTIL'):
            self.cond(q.expr(), top, False)
        else:
            self.emit('         lbra   %s' % top)
        q.end()
        self.emit(out)
        return i + 1

    def s_FOR(self, p, stmts, i, line):
        v = p.take('name', what='a variable').val
        p.take('op', '=')
        a = p.expr()
        p.take('kw', 'TO')
        b = p.expr()
        step = 1
        if p.opt('kw', 'STEP'):
            step = self.const(p.expr())
            if step is None or step == 0:
                raise CompileError(line, 'STEP must be a fixed number, not 0')
        p.end()
        addr = self.var(v, line)
        self.ex(a)
        self.emit('         std    %s' % addr)
        top, out, nxt = self.new(), self.new(), self.new()
        self.emit(top)
        self.cond(('bin', '>' if step > 0 else '<', ('var', v, line), b), out, True)
        self.loops.append(('FOR', nxt, out))
        i, q = self.block(stmts, i + 1, {'NEXT'})
        self.loops.pop()
        q.take()
        if not q.done():
            n = q.take('name').val
            if n != v:
                raise CompileError(q.line(), 'NEXT %s, but the loop is FOR %s' % (n, v))
        self.emit(nxt, '         ldd    %s' % addr, '         addd   #%d' % step,
                  '         std    %s' % addr, '         lbra   %s' % top, out)
        return i + 1

    def s_EXIT(self, p, stmts, i, line):
        want = p.take('kw').val if not p.done() else None
        for kind, cont, out in reversed(self.loops):
            if want is None or kind == want:
                self.emit('         lbra   %s' % out)
                return
        raise CompileError(line, 'EXIT outside a loop')

    def s_GOTO(self, p, stmts, i, line):
        n = p.take('name', what='a label').val
        p.end()
        self.labels_ref.setdefault(n, line)
        self.emit('         lbra   L_%s' % n)

    def s_SUB(self, p, stmts, i, line):
        n = p.take('name', what='the subroutine\'s name').val
        p.end()
        if self.out is self.subs:
            raise CompileError(line, 'a SUB cannot be inside another')
        if n in self.subs_def:
            raise CompileError(line, 'there are two SUBs called %s' % n)
        self.subs_def.add(n)
        saved = self.out
        self.out = self.subs
        self.emit('S_%s' % n)
        i, q = self.block(stmts, i + 1, {'END SUB'})
        self.emit('         rts')
        self.out = saved
        return i + 1

    def s_CALL(self, p, stmts, i, line):
        n = p.take('name', what='a SUB\'s name').val
        p.end()
        self.subs_ref.setdefault(n, line)
        self.emit('         lbsr   S_%s' % n)

    s_GOSUB = s_CALL

    def s_RETURN(self, p, stmts, i, line):
        p.end()
        self.emit('         rts')

    def s_END(self, p, stmts, i, line):
        if not p.done():
            raise CompileError(line, 'END %s without its start' % p.peek().val)
        self.emit('         lbra   rt_end')

    for _k in ('WEND', 'LOOP', 'NEXT', 'ELSEIF', 'THEN', 'TO', 'STEP', 'AS', 'UNTIL'):
        locals()['s_' + _k] = (lambda k: lambda self, p, s, i, line: (_ for _ in ()).throw(
            CompileError(line, '%s without its start' % k)))(_k)


def compile_source(text, sprites=(), options=None):
    """(assembly text, info dict).  options: memory '32K'|'64K'|'NANO', name."""
    options = dict(options or {})
    g = Gen(list(sprites), options)
    stmts = lex(text)
    g.block(stmts, 0, set())
    g.emit('         lbra   rt_end')
    for n, line in g.labels_ref.items():
        if n not in g.labels_def:
            raise CompileError(line, 'GOTO %s, but there is no %s: label' % (n, n))
    for n, line in g.subs_ref.items():
        if n not in g.subs_def:
            raise CompileError(line, 'CALL %s, but there is no SUB %s' % (n, n))
    if not g.modes_used:
        g.modes_used['TEXT'] = 1
        g.code.insert(0, '         ldd    #0\n         std    <rt_c\n         ldd    #1\n         std    <rt_c2\n'
                         '         ldx    #MD_TEXT\n         lbsr   rt_mode')
    return layout(g, options)


def layout(g, options):
    mm = g.memmodel
    # screen pages: every mode's page from VIDBASE, the second after the
    # largest page any two-page mode needs (pages on 512-byte boundaries)
    rnd = lambda n: (n + 511) & ~511
    one = max(rnd(modes.get(n).page_bytes) for n in g.modes_used)
    two = [rnd(modes.get(n).page_bytes) for n, pg in g.modes_used.items() if pg == 2]
    page1 = VIDBASE + (max(two) if two else one)
    vidend = page1 + (max(two) if two else 0)
    if not two:
        vidend = VIDBASE + one
    dpage = vidend
    org = dpage + 0x100
    pagebytes = max(modes.get(n).page_bytes for n in g.modes_used)
    # slots
    nslots = 0
    if 'SLOTS' in g.uses:
        nslots = g.slots or (g.max_slot + 1)
    use = lambda k: 1 if k in g.uses else 0
    out = []
    out.append('* made by the CoCo2 Game Engine from %s' % options.get('name', 'a game'))
    out.append('         pragma autobranchlength')
    out.append('DPAGE    equ    $%04X' % dpage)
    out.append('VIDBASE  equ    $%04X' % VIDBASE)
    out.append('PAGE1    equ    $%04X' % page1)
    out.append('MEMMODEL equ    %d' % mm)
    for k in ('LINE', 'RECT', 'SPRITE', 'FONT', 'SOUND', 'JOY', 'SLOTS', 'XMEM', 'ART', 'VIEW', 'XARR'):
        out.append('USE_%-5s equ    %d' % (k, use(k)))
    out.append('USE_DIV  equ    1')
    out.append('rt_col   equ    DPAGE+$70               ; COLOR')
    out.append('rt_tcol  equ    DPAGE+$72               ; TEXTCOLOR')
    out.append('rt_tbg   equ    DPAGE+$74')
    for name, (kind, addr) in g.vars.items():
        if kind == 'dp':
            out.append('V_%-6s equ    %s' % (name, addr))
    out.append('         setdp  $%02X' % (dpage >> 8))
    out.append('         org    $%04X' % org)
    out.append('start    pshs   cc,a,b,dp,x,y,u         ; EXEC calls here')
    out.append('         orcc   #$50')
    out.append('         tfr    s,x')
    out.append('         lda    #$%02X' % (dpage >> 8))
    out.append('         tfr    a,dp')
    out.append('         lds    #STACKTOP')
    out.append('         pshs   x')
    out.append('         lbsr   rt_init')
    out.append('         puls   x')
    out.append('         stx    <rt_bass')
    out.append('         ldd    #1')
    out.append('         std    <rt_col')
    out.append('         std    <rt_tcol')
    out.append('         ldd    #255')
    out.append('         std    <rt_tbg')
    out.append('         andcc  #$EF                    ; the 60 Hz interrupt on')
    if 'XARR' in g.uses:
        out.append('         lbsr   rt_xclr                 ; the arrays in extra memory start empty')
    out += g.code
    out.append('* --- subroutines')
    out += g.subs
    out.append('* --- the runtime')
    out.append(open(RUNTIME).read())
    out.append('* --- data')
    for n in sorted(g.modes_used):
        m = modes.get(n)
        kind = {'bitmap': 0, 'text': 4}.get(m.kind)
        if kind is None:
            kind = {'SG4': 1, 'SG6': 3}.get(m.name, 2)
        xsh = {4: 2, 8: 3}.get(m.ppb, 0) if m.kind == 'bitmap' else 0
        per = {'SG8': 4, 'SG12': 6, 'SG24': 12}.get(m.name, 0)
        w, h = (64, 32) if m.kind == 'text' else (m.w, m.h)
        out.append('MD_%-5s fcb    %d,%d,%d,$%02X,%d' % (m.name, kind, xsh, m.bpr, m.ff22(0) & 0xF0, m.sam_v))
        out.append('         fdb    %d,%d,%d' % (w, h, m.page_bytes))
        out.append('         fcb    %d,%d,%d,%d' % (per, m.bpp, (m.ppb - 1) if m.kind == 'bitmap' else 0, m.rows))
    for label, s in g.strings:
        safe = s.replace('"', '')
        out.append('%-8s fcc    "%s"' % (label, safe) if safe else label)
        out.append('         fcb    0')
    for name, (kind, vals) in g.tables.items():
        d = 'fcb' if kind == 'byte' else 'fdb'
        out.append('T_%s' % name)
        for k in range(0, len(vals), 12):
            out.append('         %s    %s' % (d, ','.join(str(v & (0xFF if kind == 'byte' else 0xFFFF)) for v in vals[k:k + 12])))
    sprite_bytes = 0
    for name in sorted(g.sprites_used):
        text, n = spr.asm(g.sprites[name], 'SP_' + name)
        out.append(text)
        sprite_bytes += n
    if 'FONT' in g.uses:
        out.append(font.asm_table())
    if 'ART' in g.uses:
        # each byte with its pairs of bits 01 and 10 swapped
        sw = lambda b: sum(({1: 2, 2: 1}.get((b >> k) & 3, (b >> k) & 3)) << k for k in (0, 2, 4, 6))
        out.append('rt_swtab')
        for k in range(0, 256, 16):
            out.append('         fcb    ' + ','.join('$%02X' % sw(b) for b in range(k, k + 16)))
    # the cleared RAM: variables past the direct page, arrays, slots
    for name, base in g.xarrays.items():       # (loaded data: before loadend)
        out.append('XA_%-6s fcb    $%02X,$%02X,$%02X' % (name, base >> 16, (base >> 8) & 255, base & 255))
    out.append('loadend  equ    *')
    out.append('bss      equ    *')
    off = 0
    for label, size in g.bss:
        out.append('%-8s equ    bss+%d' % (label, off))
        off += size
    hi_off = 0
    hi_arrays = []
    out.append('XSIZE    equ    %d' % g.xtop)
    for name, (kind, n) in g.arrays.items():
        size = n * (2 if kind == 'word' else 1)
        if name in g.xarrays:
            continue
        if mm == 1 and size >= 256:
            hi_arrays.append((name, size))
            continue
        out.append('A_%-6s equ    bss+%d' % (name, off))
        off += size
    if 'SLOTS' in g.uses and mm != 2:
        slotsize = (pagebytes + 255) & ~255
        if mm == 1:
            out.append('SLOTBASE equ    $8000+%d' % hi_off)
            hi_off += nslots * slotsize
        else:
            out.append('SLOTBASE equ    bss+%d' % off)
            off += nslots * slotsize
        out.append('SLOTSIZE equ    %d' % slotsize)
        out.append('NSLOTS   equ    %d' % nslots)
    for name, size in hi_arrays:
        out.append('A_%-6s equ    $8000+%d' % (name, hi_off))
        hi_off += size
    out.append('BSSEND   equ    bss+%d' % off)
    out.append('STACKTOP equ    BSSEND+256')
    out.append('HIEND    equ    $8000+%d' % hi_off)
    out.append('         end    start')
    asm = '\n'.join(out) + '\n'
    info = {'org': org, 'dpage': dpage, 'vidbase': VIDBASE, 'page1': page1, 'modes': dict(g.modes_used),
            'memmodel': mm, 'slots': nslots, 'bss_bytes': off, 'hi_bytes': hi_off,
            'sprite_bytes': sprite_bytes, 'warnings': g.warnings, 'uses': sorted(g.uses)}
    if mm == 2 and g.xtop + nslots * 0x2000 > 0x100000:
        raise CompileError(0, 'the extra memory is full: %d bytes of arrays and %d screen slots of 8K '
                              'are more than 1 MB' % (g.xtop, nslots))
    info['xmem_bytes'] = g.xtop
    info['xarrays'] = sorted(g.xarrays)
    if mm == 1 and hi_off > 0xFF00 - 0x8000:
        raise CompileError(0, 'the 64K memory above $8000 is full: %d bytes wanted, %d there' % (hi_off, 0x7F00))
    return asm, info
