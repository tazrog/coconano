#!/usr/bin/env python3
"""test_ledger.py -- NANO LEDGER driven in cocomini (Disk Extended Color
BASIC, the Nano's extended memory, real .DSK images), and what it shows and
writes checked against the same arithmetic done here in Python.

    python3 build.py --demo && python3 test_ledger.py [-k name]

Prints what it checks; exits 1 on a failure.  The big-ledger test (ten
years, two drives) takes a few minutes; -q leaves it out.
"""
import calendar
import datetime
import os
import random
import re
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'coco2', 'tools'))
import build as B
import dsk
import harness as H
from harness import BREAK, CAPS, CLEAR, DOWN, ENTER, LEFT, RIGHT, UP

FAILS = []
TMP = tempfile.mkdtemp(prefix='ledger')
S = H.syms()


def check(ok, what):
    print(('  ok   ' if ok else '  FAIL ') + what)
    if not ok:
        FAILS.append(what)


def disk_copy(src, name):
    p = os.path.join(TMP, name)
    shutil.copy(src, p)
    return p


def word(h, sym):
    return int.from_bytes(h.mem(S[sym], 2), 'big')


def start(h, date=None):
    assert h.wait_for('DATE', 20000, step=30), h.text()
    h.type((CLEAR + date if date else '') + ENTER, 30)
    assert h.wait_for('Quit', 3000, step=10), h.text()


def quiet(h, frames=3000):
    """until the key bar is back (whatever was being drawn is done)"""
    for _ in range(frames // 5):
        h.step(5)
        if h.row(23) and 'Sorting' not in h.row(22):
            return


def save(h, frames=3000):
    """S: saved now, or already saved on the way back to the summary"""
    h.type('S', 30)
    for _ in range(frames // 20):
        t = h.text()
        if 'Saved.' in t or 'Nothing has changed' in t:
            return h.mem(S['dirty'], 1) == b'\0'
        h.step(20)
    return False


def unpack(d):
    return datetime.date(2000 + (d >> 9), (d >> 5) & 15, d & 31)


def packd(t):
    return B.pack_date(t.year, t.month, t.day)


def due(pays, raw, frm, to):
    """the recurring entries due from date frm to date to and not entered:
    [(date, payee)] by date -- the rules of recur.asm, done here again"""
    out = []
    for p, pay in enumerate(pays):
        rp, day, last = pay[3], pay[4], pay[6] if len(pay) > 6 else 0
        rp = int(rp)
        if rp == B.RP_MON:
            y, m = frm.year, frm.month
            while datetime.date(y, m, 1) <= to:
                dim = calendar.monthrange(y, m)[1]
                t = datetime.date(y, m, min(day or 1, dim))
                paid = any(r[3] == p and unpack(r[0]).year == y and unpack(r[0]).month == m for r in raw)
                if frm <= t <= to and not paid:
                    out.append((t, p))
                y, m = (y, m + 1) if m < 12 else (y + 1, 1)
        elif rp in (B.RP_WK, B.RP_2WK) and last:
            t = unpack(last)
            step = datetime.timedelta(days=7 if rp == B.RP_WK else 14)
            while True:
                t += step
                if t > to:
                    break
                if t >= frm:
                    out.append((t, p))
        elif rp == B.RP_YR and last:
            l = unpack(last)
            for y in range(frm.year, to.year + 1):
                t = datetime.date(y, l.month, min(l.day, calendar.monthrange(y, l.month)[1]))
                if frm <= t <= to and t > l:
                    out.append((t, p))
    return sorted(out, key=lambda x: x[0])


def records(xm, n):
    return [(int.from_bytes(xm[i * 8:i * 8 + 2], 'big'), xm[i * 8 + 2],
             int.from_bytes(xm[i * 8 + 3:i * 8 + 6], 'big'), int.from_bytes(xm[i * 8 + 6:i * 8 + 8], 'big'))
            for i in range(n)]


def signed(recs):
    """records as (date, category, cents, payee) with R_NEG ($80 in the
    category byte) made a minus on the amount: what each adds to its
    category's total"""
    return [(d, c & 63, -a if c & 0x80 else a, p) for d, c, a, p in recs]


def money(c, plus=False):
    s = '{:,}.{:02d}'.format(abs(c) // 100, abs(c) % 100)
    return ('-' if c < 0 else '+' if plus and c > 0 else '') + s


# ---------------------------------------------------------------------------
def t_new_ledger():
    """a disk with only the program: a new ledger, two entries, saved, read
    again -- under Microsoft's Disk BASIC and under COCO NANO BASIC"""
    for nanodos in (False, True):
        tag = 'COCO NANO BASIC' if nanodos else 'Disk BASIC'
        d = disk_copy(os.path.join(HERE, 'build', 'ledger.dsk'), 'new.dsk')
        h = H.Ledger(d, nanodos=nanodos)
        start(h, '3/14/26')
        check('Mar 2026' in h.row(2), tag + ': the date typed is the work date')
        h.type('A', 60)
        h.type('Corner store' + ENTER, 60)
        check('Corner store' in h.row(4), tag + ': a name is kept as typed: SHIFT a capital, a key alone small')
        h.type(ENTER, 30)
        h.type('23.45' + ENTER, 200)
        h.type('paycheck' + ENTER, 60)
        for _ in range(3):
            if 'Salary' in h.row(12):
                break
            h.type('S', 30)
        check('Salary' in h.row(12), tag + ': a letter finds the category')
        h.type(ENTER + '1500' + ENTER, 200)
        h.type(BREAK, 100)
        quiet(h)
        check('1,500.00' in h.row(3) and '23.45' in h.row(4), tag + ': the summary has them')
        check(save(h, 2000), tag + ': saved')
        h.close()
        names = {(a, b): s for a, b, c, s in dsk.files(open(d, 'rb').read())}
        check(names.get(('FIN2026', 'DAT')) == 16 + 16 and ('FINCAT', 'DAT') in names and
              names.get(('FINPAY', 'DAT')) == 16 + 64, tag + ': FINCAT, FINPAY and FIN2026 written')
        h = H.Ledger(d, nanodos=nanodos)
        start(h)
        check(word(h, 'nrec') == 2 and word(h, 'npay') == 2 and h.mem(S['loaderr'], 1) == b'\0',
              tag + ': read back: 2 entries, 2 payees, no errors')
        check('03/14/2026' in h.row(0), tag + ': the work date was kept')
        h.close()


def t_demo_edit_roundtrip():
    """the demo ledger: monthly payments posted, one added, one changed, one
    deleted, saved; read again it is exactly what was in memory"""
    cats, pays, years, wd = B.demo_ledger()
    raw = [r for y in sorted(years) for r in years[y]]
    exp = signed(raw)
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'demo.dsk')
    xa = os.path.join(TMP, 'xa.bin')
    h = H.Ledger(d, extra=['-Y', xa])
    start(h)
    check(word(h, 'nrec') == len(exp), 'the demo ledger loads: %d entries' % len(exp))
    # the summary against the arithmetic here
    nov = [r for r in exp if r[0] >> 5 == B.pack_date(2026, 11, 1) >> 5]
    inc = {i for i, c in enumerate(cats) if c[1] == 1}
    nin = sum(r[2] for r in nov if r[1] in inc)
    nout = sum(r[2] for r in nov if r[1] not in inc)
    check(money(nin) in h.row(3) and money(nout) in h.row(4),
          'this month: income %s, spending %s' % (money(nin), money(nout)))
    check(unpack(wd) == datetime.date(2026, 11, 9) and h.row(22).strip() == '' and
          due(pays, raw, datetime.date(2026, 11, 1), unpack(wd)) == [],
          'on 11/9 nothing is due yet: no reminder')
    h.type('M', 200)
    check('Every recurring payment due by today is in' in h.row(22), 'and M enters nothing early')
    h.type(' ', 200)
    quiet(h)
    check(word(h, 'nrec') == len(exp), 'still %d entries' % len(exp))
    h.type('D', 200)
    h.type(CLEAR + '11/20/26' + ENTER, 300)
    quiet(h)
    today = datetime.date(2026, 11, 20)
    dues = due(pays, raw, datetime.date(2026, 11, 1), today)
    later = [x for x in due(pays, raw, datetime.date(2026, 11, 1), datetime.date(2026, 11, 30)) if x[0] > today]
    check(len(dues) and '%d recurring payment(s) due by Nov 20' % len(dues) in h.row(22),
          'moved on to 11/20: %d recurring payments due by then and not entered yet' % len(dues))
    h.type('M', 200)
    t = h.text()
    check(all(pays[p][0][:18] in t and t.find(d.strftime('%m/%d/%y')) >= 0 for d, p in dues),
          'M lists them, with their dates: ' + ', '.join('%s %s' % (pays[p][0], d.strftime('%m/%d')) for d, p in dues))
    check([l[1:9] for l in t.split('\n')[3:3 + len(dues)]] == [d.strftime('%m/%d/%y') for d, p in dues],
          'in date order')
    h.type('Y', 300)
    h.type(' ', 200)
    quiet(h)
    check(h.row(22).strip() == '', 'and after entering them there is no reminder')
    n = word(h, 'nrec')
    h.type('M', 200)
    check('Every recurring payment due by today is in' in h.row(22), 'M again: nothing to enter')
    h.type(' ', 200)
    quiet(h)
    check(word(h, 'nrec') == n, 'and nothing entered twice')
    t = h.text()
    check(len(later) > 0 and not any(d.strftime('%m/%d/%y') in t for d, p in later),
          'those due after today are not entered: ' + ', '.join('%s %s' % (pays[p][0], d.strftime('%m/%d')) for d, p in later))
    # add
    h.type('A', 60)
    h.type('fr', 60)
    check('Fresh Market' in h.row(5), 'two letters bring up the payee')
    h.type(ENTER, 60)
    check('75.03' in h.row(14), 'ENTER takes it with its last amount')
    h.type('12.34' + ENTER, 200)
    check('Fresh Market' in h.text() and '-12.34' in h.text(), 'and the amount typed is entered')
    h.type('fr' + ENTER, 60)
    h.type('12.34' + ENTER, 100)
    check('Again? (Y/N)' in h.row(22), 'the same again on the same day is asked about')
    h.type('N', 60)
    h.type(BREAK, 100)
    quiet(h)
    # change and delete, from a search
    h.type('F', 100)
    h.type('pizza' + ENTER + ENTER + ENTER, 60)
    h.type('Y', 60)
    h.type(ENTER * 5, 200)
    quiet(h)
    pizza = [r for r in exp if pays[r[3]][0] == 'Luigi Pizza' and r[0] >> 9 == 26]
    check('%d listed' % len(pizza) in h.row(21), 'a search: "pizza" this year: %d' % len(pizza))
    check(money(-sum(r[2] for r in pizza)) in h.row(21), 'its total')
    h.type(DOWN, 30)
    h.type('E', 100)
    check('47.38' in h.row(14) and 'Luigi Pizza' in h.row(4), 'E opens the lit entry')
    h.type('99.99' + ENTER, 200)
    quiet(h)
    check('-99.99' in h.row(3), 'and the change is in the list')
    h.type(DOWN, 30)
    h.type('D', 60)
    h.type('Y', 200)
    quiet(h)
    check('%d listed' % len(pizza) in h.row(21) or '%d listed' % (len(pizza) - 1) in h.row(21), 'D deletes it')
    h.type(BREAK, 100)
    quiet(h)
    check(save(h, 3000), 'saved')
    n1, p1 = word(h, 'nrec'), word(h, 'npay')
    h.close()
    xb = os.path.join(TMP, 'xb.bin')
    h = H.Ledger(d, extra=['-Y', xb])
    start(h)
    n2, p2 = word(h, 'nrec'), word(h, 'npay')
    h.close()
    a, b = open(xa, 'rb').read(), open(xb, 'rb').read()
    check(n1 == n2 == len(exp) + len(dues) + 1 - 1, 'entries: %d before, %d read back' % (n1, n2))
    check(a[:n1 * 8] == b[:n2 * 8], 'the transactions read back are exactly those saved')
    check(p1 == p2 and a[0xA0000:0xA0000 + 32 * p1] == b[0xA0000:0xA0000 + 32 * p2], 'and the payees')
    recs = records(b, n2)
    check(all(x[0] <= y[0] for x, y in zip(recs, recs[1:])), 'still in date order')


def t_reports():
    """the reports' figures against the arithmetic here"""
    cats, pays, years, wd = B.demo_ledger()
    raw = [r for y in sorted(years) for r in years[y]]
    exp = signed(raw)
    inc = {i for i, c in enumerate(cats) if c[1] == 1}
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'rep.dsk')
    h = H.Ledger(d)
    start(h)
    h.type('R', 60)
    h.type('1', 400)
    y26 = [r for r in exp if r[0] >> 9 == 26]
    yin = sum(r[2] for r in y26 if r[1] in inc)
    yout = sum(r[2] for r in y26 if r[1] not in inc)
    t = h.text()
    check('{:,}'.format((yin + 50) // 100) in t and '{:,}'.format((yout + 50) // 100) in t,
          'income and spending: the year\'s totals')
    h.type(BREAK, 100)
    h.type('2', 400)
    nov = [r for r in exp if r[0] >> 5 == B.pack_date(2026, 11, 1) >> 5 and r[1] not in inc]
    by = {}
    for r in nov:
        by[r[1]] = by.get(r[1], 0) + r[2]
    top = max(by, key=by.get)
    check(cats[top][0] in h.row(3) and money(by[top]) in h.row(3), 'by category: the biggest first (%s)' % cats[top][0])
    check(money(sum(by.values())) in h.row(21), 'and the total')
    h.type('Y', 400)
    yr = {}
    for r in y26:
        if r[1] not in inc:
            yr[r[1]] = yr.get(r[1], 0) + r[2]
    top = max(yr, key=yr.get)
    check(cats[top][0] in h.row(3) and money(yr[top]) in h.row(3), 'Y: the whole year')
    h.type(BREAK, 100)
    h.type('3', 1500)
    # the forecast: November as entered plus what is still due, then the
    # recurring entries over the eleven months after it
    fdue = due(pays, raw, datetime.date(2026, 11, 1), datetime.date(2027, 10, 31))
    fin = nin = sum(r[2] for r in exp if r[0] >> 5 == B.pack_date(2026, 11, 1) >> 5 and r[1] in inc)
    fout = sum(r[2] for r in exp if r[0] >> 5 == B.pack_date(2026, 11, 1) >> 5 and r[1] not in inc)
    for t, p in fdue:
        if pays[p][1] in inc:
            fin += pays[p][2]
        else:
            fout += pays[p][2]
    check('FORECAST FROM Nov 2026' in h.row(1), 'the forecast: from the work month')
    check('{:,}'.format((fin + 50) // 100) in h.row(18) and '{:,}'.format((fout + 50) // 100) in h.row(18),
          'twelve months: income %s, spending %s' % (money(fin), money(fout)))
    h.type('T', 300)
    check('Nov 2026' in h.row(3) and 'Oct 2027' in h.row(14), 'T: the table, a month a row')
    check('{:,}'.format((fin - fout + 50) // 100) in h.row(14), 'its running total ends at the net')
    h.type('U', 600)
    soon = due(pays, raw, datetime.date(2026, 11, 1), datetime.date(2026, 12, 9))
    rows = [h.row(3 + i) for i in range(min(len(soon), 17))]
    check(all(r[1:9] == d.strftime('%m/%d/%y') and pays[p][0][:18] in r for r, (d, p) in zip(rows, soon)),
          'U: the %d due by 12/09, by date' % len(soon))
    h.type(BREAK, 100)
    check('Year by year' not in h.text() and '6  Trends' in h.text() and '7  By payee' in h.text(), 'the menu: seven reports, by payee the last')
    h.type('4', 500)
    check('BUDGETS, Nov 2026' in h.row(1) and 'Housing' in h.text(), 'the budget table')
    h.type(BREAK, 100)
    h.type('6', 1500)
    # trends: November against October and the usual month, the twelve
    # before it (November 2025 to October 2026) added up and divided by 12
    def mk(y, m):
        return B.pack_date(y, m, 1) >> 5
    nov26, oct26 = mk(2026, 11), mk(2026, 10)
    before = {mk(2025 + (m > 0), m or 11) for m in range(0, 11)} | {mk(2025, 12)}
    def tot(keys, income):
        return sum(r[2] for r in exp if r[0] >> 5 in keys and (r[1] in inc) == income)
    def whole(c):
        return '{:,}'.format((c + 50) // 100 if c >= 0 else -((-c + 50) // 100))
    check(len(before) == 12 and 'TRENDS, Nov 1-' in h.row(1) and '12 months before' in h.row(1),
          'trends: November to the work date, against the 12 months before')
    ok = True
    for row, income in ((3, True), (4, False)):
        want = [whole(tot({nov26}, income)), whole(tot({oct26}, income)), whole(tot(before, income) // 12)]
        ok = ok and all(w in h.row(row) for w in want)
    check(ok, 'income and spending: this month, last month, the usual month')
    yi, yo = tot({mk(2026, m) for m in range(1, 12)}, True), tot({mk(2026, m) for m in range(1, 12)}, False)
    check(whole(yi) in h.row(9) and whole(yo) in h.row(9), 'the year so far')
    check(whole(yi * 12 // 11) in h.row(10) and whole(yo * 12 // 11) in h.row(10), 'and on pace: eleven months of it')
    moved = {}
    for c in range(len(cats)):
        if c in inc:
            continue
        m = sum(r[2] for r in exp if r[0] >> 5 == nov26 and r[1] == c)
        u = sum(r[2] for r in exp if r[0] >> 5 in before and r[1] == c) // 12
        if m != u:
            moved[c] = m - u
    order = sorted(moved, key=lambda c: -abs(moved[c]))
    rows = [h.row(13 + i) for i in range(min(9, len(order)))]
    check(all(r.split()[0] == cats[c][0].split()[0] for r, c in zip(rows[:3], order[:3])),
          'the categories furthest from their usual month first: %s' % ', '.join(cats[c][0] for c in order[:3]))
    check(whole(moved[order[0]]).lstrip('-') in rows[0], 'and how far')
    h.close()


def t_payees():
    """report 7: each payee's spending (or income) for a month, a year and
    all time, the biggest first, against the arithmetic here"""
    cats, pays, years, wd = B.demo_ledger()
    raw = [r for y in sorted(years) for r in years[y]]
    exp = signed(raw)
    inc = {i for i, c in enumerate(cats) if c[1] == 1}
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'pay.dsk')
    h = H.Ledger(d)
    start(h)
    h.type('R', 60)
    check('7  By payee' in h.text(), 'the menu: report 7, by payee')

    def want(keep, income):
        by = {}
        for r in exp:
            if keep(r[0]) and (r[1] in inc) == income:
                by[r[3]] = by.get(r[3], 0) + r[2]
        return {p: c for p, c in by.items() if c}

    def shown(by, what, page=0):
        """the rows on the screen are the payees, biggest first, each with
        its total, and row 21 the total of them all"""
        order = sorted(by.values(), reverse=True)[page * 18:page * 18 + 18]
        rows = [h.row(3 + i) for i in range(len(order))]
        ok = all(pays[p][0][:18] in r and r[32:44].strip() == money(c)
                 for r in rows for p, c in by.items() if pays[p][0][:18] in r)
        ok = ok and [money(c) for c in order] == [r[32:44].strip() for r in rows]
        ok = ok and money(sum(by.values())) in h.row(21) and '(%d payee' % len(by) in h.row(21)
        check(ok, '%s: %d payees, the biggest first, total %s' % (what, len(by), money(sum(by.values()))))

    nov = B.pack_date(2026, 11, 1) >> 5
    h.type('7', 30)
    quiet(h, 6000)
    check('SPENDING BY PAYEE, Nov 2026' in h.row(1), 'by payee: the work month')
    shown(want(lambda t: t >> 5 == nov, False), 'November\'s spending')
    h.type(LEFT, 30)
    quiet(h, 6000)
    shown(want(lambda t: t >> 5 == nov - 1, False), '< October\'s')
    h.type('Y', 30)
    quiet(h, 6000)
    y26 = want(lambda t: t >> 9 == 26, False)
    check('SPENDING BY PAYEE, 2026' in h.row(1), 'Y: the year')
    shown(y26, '2026')
    if len(y26) > 18:
        h.type(DOWN, 30)
        quiet(h, 3000)
        shown(y26, 'DOWN: the next page', 1)
        h.type(UP, 30)
        quiet(h, 3000)
    h.type(LEFT, 30)
    quiet(h, 6000)
    shown(want(lambda t: t >> 9 == 25, False), '< 2025')
    h.type('A', 30)
    quiet(h, 8000)
    check('SPENDING BY PAYEE, ALL TIME' in h.row(1), 'A: all time')
    shown(want(lambda t: True, False), 'all time')
    h.type('I', 30)
    quiet(h, 8000)
    check('INCOME BY PAYEE, ALL TIME' in h.row(1), 'I: income')
    shown(want(lambda t: True, True), 'all income')
    h.close()


def t_negative():
    """amounts typed with a - go the other way: a refund to a spending
    category takes spending off, a - on an income takes income off; both
    are kept, shown the right way round, and read back"""
    cats, pays, years, wd = B.demo_ledger()
    exp = signed([r for y in sorted(years) for r in years[y]])
    inc = {i for i, c in enumerate(cats) if c[1] == 1}
    nov = [r for r in exp if r[0] >> 5 == B.pack_date(2026, 11, 1) >> 5]
    nin = sum(r[2] for r in nov if r[1] in inc)
    nout = sum(r[2] for r in nov if r[1] not in inc)
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'neg.dsk')
    xm = os.path.join(TMP, 'xn.bin')
    h = H.Ledger(d, extra=['-Y', xm])
    start(h)
    check(money(nout) in h.row(4), 'the demo\'s own refund is taken off this month\'s spending')
    bulk = [p for p in pays if p[0] == 'Bulk Barn'][0]
    h.type('A', 60)
    h.type('bulk' + ENTER, 100)
    check('(-12.34 for a refund)' in h.row(14), 'a spending category says what a - does')
    h.type('-10' + ENTER, 300)
    check('+10.00' in h.text(), 'a refund shows as money in')
    h.type('weekend' + ENTER, 100)
    check('takes income back' in h.row(14), 'and an income category')
    h.type('-25.50' + ENTER, 300)
    check('-25.50' in h.text(), 'income given back shows as money out')
    h.type(BREAK, 100)
    quiet(h)
    check(money(nout - 1000) in h.row(4) and money(nin - 2550) in h.row(3),
          'the summary: spending %s, income %s' % (money(nout - 1000), money(nin - 2550)))
    h.type('P', 300)
    check(money(bulk[2]) in [l for l in h.text().split('\n') if 'Bulk Barn' in l][0],
          'a refund leaves the payee\'s last amount alone')
    h.type(BREAK, 100)
    quiet(h)
    h.type('L', 300)
    quiet(h)
    rows = [h.row(r) for r in range(2, 6)]
    i = [k for k, r in enumerate(rows) if 'Bulk Barn' in r][0]
    h.type(DOWN * i, 30)
    h.type('E', 200)
    check('-10.00' in h.row(14), 'changing it shows the - in front')
    h.type(CLEAR + '11' + ENTER, 300)
    quiet(h)
    check(any('Bulk Barn' in h.row(r) and '-11.00' in h.row(r) for r in range(2, 20)),
          'and without it, it is spending again')
    h.type(BREAK, 100)
    quiet(h)
    check(save(h, 3000), 'saved')
    h.close()
    h = H.Ledger(d, extra=['-Y', xm])
    start(h)
    n = word(h, 'nrec')
    h.close()
    recs = records(open(xm, 'rb').read(), n)
    neg = [r for r in recs if r[1] & 0x80]
    check(len(neg) == 3 and sum(r[2] for r in neg) == 2041 + 15000 + 2550,
          'read back: the two demo refunds and the income given back, flagged')


def t_backup():
    """B: the ledger backed up to the disk in drive 1, the same as drive 0's
    files; never taken for the ledger at start-up; a restore brings it back
    in place of later changes, and S then makes drive 0 the backup again --
    a year added since is gone from it"""
    d0 = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'bk0.dsk')
    d1 = os.path.join(TMP, 'bk1.dsk')
    open(d1, 'wb').write(dsk.blank())
    n0 = sum(len(v) for v in B.demo_ledger()[2].values())
    h = H.Ledger(d0, drives=(d1,))
    start(h)
    h.type('B', 300)
    check('No backup on this disk yet.' in h.row(7) and '<1>' in h.row(5), 'B: drive 1 offered, empty')
    h.type('0', 200)
    check('ledger\'s own files' in h.row(7), 'drive 0 is the ledger\'s own disk')
    h.type('B', 100)
    check('Not onto the ledger\'s own disk.' in h.row(22), 'and no backup is made onto it')
    h.type(' ', 100)
    h.type('1', 200)
    h.type('B', 100)
    h.type('Y', 30)
    check(h.wait_for('Backed up.', 6000, step=20), 'backed up to drive 1')
    h.type(' ', 200)
    check('A backup made 11/09/2026:' in h.row(7) and '%d entries, 2024 to 2026' % n0 in h.row(8),
          'drive 1 now says what its backup is')
    h.close()
    a, b = open(d0, 'rb').read(), open(d1, 'rb').read()
    names = {(n, e) for n, e, t, sz in dsk.files(b)}
    check(('FINBAK', 'DAT') in names and all(dsk.read(a, n, 'DAT') == dsk.read(b, n, 'DAT')
                                             for n in ('FINPAY', 'FIN2024', 'FIN2025', 'FIN2026')),
          'drive 1: FINBAK, and the payees and every year byte for byte as drive 0\'s')
    # a change, saved: a new year on drive 0
    h = H.Ledger(d0, drives=(d1,))
    start(h)
    check(word(h, 'nrec') == n0 and h.mem(S['loaderr'], 1) == b'\0',
          'start-up with the backup in drive 1: the ledger from drive 0 alone')
    h.type('A', 60)
    h.type(UP, 30)
    h.type(CLEAR + '1/5/27' + ENTER, 60)
    h.type('bulk' + ENTER, 100)
    h.type('9.99' + ENTER, 300)
    h.type(BREAK, 100)
    quiet(h)
    check(save(h, 3000), 'an entry in 2027 saved')
    h.type(' ', 100)
    quiet(h)
    h.close()
    check(('FIN2027', 'DAT') in {(n, e) for n, e, t, sz in dsk.files(open(d0, 'rb').read())}, 'FIN2027.DAT on drive 0')
    h = H.Ledger(d0, drives=(d1,))
    start(h)
    # restored
    h.type('B', 300)
    check('<1>' in h.row(5) and 'A backup made' in h.row(7), 'B offers the drive with the backup')
    h.type('R', 100)
    h.type('Y', 30)
    check(h.wait_for('Restored.', 6000, step=20), 'restored')
    check(word(h, 'nrec') == n0, 'the ledger in memory is the backup: %d entries' % n0)
    h.type(' ', 100)
    h.type(BREAK, 100)
    quiet(h)
    check(h.mem(S['dirty'], 1) == b'\1', 'a restore is not saved on the way back: S does it')
    h.type('S', 30)
    check(h.wait_for('Saved.', 6000, step=20), 'and saved')
    h.close()
    a = open(d0, 'rb').read()
    names = {(n, e) for n, e, t, sz in dsk.files(a)}
    check(('FIN2027', 'DAT') not in names and all(dsk.read(a, n, 'DAT') == dsk.read(b, n, 'DAT')
                                                for n in ('FINPAY', 'FIN2024', 'FIN2025', 'FIN2026')),
          'drive 0 is the backup again, and FIN2027.DAT is gone')
    h = H.Ledger(d0)
    start(h)
    check(word(h, 'nrec') == n0 and h.mem(S['loaderr'], 1) == b'\0', 'and reads back')
    h.close()


def t_sorts():
    """the register sorted five ways: each order checked in the list itself"""
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'sort.dsk')
    cats, pays, years, wd = B.demo_ledger()
    xm = os.path.join(TMP, 'xs.bin')
    rank = {}
    order = sorted([i for i, c in enumerate(cats) if c[1] == 0], key=lambda i: cats[i][0].upper()) + \
        sorted([i for i, c in enumerate(cats) if c[1] == 1], key=lambda i: cats[i][0].upper())
    for k, i in enumerate(order):
        rank[i] = k
    keys = {2: lambda r: r[2], 3: lambda r: r[2], 4: lambda r: pays[r[3]][0][:6].upper(), 5: lambda r: rank[r[1] & 63]}
    for mode in (2, 4, 5):
        h = H.Ledger(d, extra=['-Y', xm])
        start(h)
        h.type('L', 100)
        quiet(h)
        for _ in range(mode):
            h.type('S', 30)
            quiet(h)
        n = word(h, 'nres')
        h.close()
        x = open(xm, 'rb').read()
        recs = records(x, n)
        lst = [int.from_bytes(x[0x80000 + 2 * i:0x80002 + 2 * i], 'big') for i in range(n)]
        k = keys[mode]
        ordered = all(k(recs[a]) <= k(recs[b]) for a, b in zip(lst, lst[1:]))
        stable = all(a < b for a, b in zip(lst, lst[1:]) if k(recs[a]) == k(recs[b]))
        check(sorted(lst) == list(range(n)) and ordered and stable,
              'sort %d: every entry once, in order, the same keys in date order' % mode)


def t_big():
    """ten years, 16,774 entries, on two drives with drive 0 full: all read;
    a year that grows past its disk moves to the other drive"""
    rnd = random.Random(3)
    names = ['%s %03d' % (rnd.choice(['Store', 'Cafe', 'Shop', 'Market']), i) for i in range(300)]
    pays = [(n, rnd.randint(3, 21), 1000, False, 1, 1) for n in names]
    years = {}
    for y in range(2017, 2027):
        n = 574 if y == 2019 else 1800            # (2019 fills two granules exactly)
        recs = sorted(((B.pack_date(y, rnd.randint(1, 12), rnd.randint(1, 28)), 0, 0, 0)) for _ in range(n))
        years[y] = [(d, pays[p][1], rnd.randint(100, 50000), p)
                    for (d, _, _, _), p in zip(recs, [rnd.randrange(300) for _ in recs])]
    d0 = bytearray(open(os.path.join(HERE, 'build', 'ledger.dsk'), 'rb').read())
    d1 = dsk.blank()
    dsk.put(d0, 'FINCAT', 'DAT', B.cat_file(B.DEFCATS, B.pack_date(2026, 11, 9)), 1, False)
    dsk.put(d0, 'FINPAY', 'DAT', B.pay_file(pays), 1, False)
    for y in sorted(years):
        dsk.put(d0 if y <= 2019 else d1, 'FIN%d' % y, 'DAT', B.year_file(y, years[y]), 1, False)
    free = sum(1 for g in d0[dsk._off(17, 2):dsk._off(17, 2) + 68] if g == 0xFF)
    if free:                                    # (drive 0 filled, if the rest has not)
        dsk.put(d0, 'JUNK', 'DAT', bytes(free * 2304 - 10), 1, False)
    p0, p1 = os.path.join(TMP, 'big0.dsk'), os.path.join(TMP, 'big1.dsk')
    open(p0, 'wb').write(d0)
    open(p1, 'wb').write(d1)
    total = sum(len(v) for v in years.values())
    h = H.Ledger(p0, drives=(p1,))
    n0 = h.n
    start(h)
    check(word(h, 'nrec') == total and h.mem(S['loaderr'], 1) == b'\0',
          'ten years from two drives: %d entries in %.0f seconds' % (total, (h.n - n0) / 60))
    h.type('R', 60)
    h.type('7', 30)
    quiet(h, 6000)
    n0 = h.n
    h.type('A', 30)
    quiet(h, 60000)
    inc = {i for i, c in enumerate(B.DEFCATS) if c[1] == 1}
    by = {}
    for y in years.values():
        for d, c, a, p in y:
            if c not in inc:
                by[p] = by.get(p, 0) + a
    top = max(by, key=by.get)
    check('ALL TIME' in h.row(1) and names[top] in h.row(3) and money(by[top]) in h.row(3)
          and money(sum(by.values())) in h.row(21) and '(%d payees)' % len(by) in h.row(21),
          'report 7, all time: %d payees ranked in %.0f seconds' % (len(by), (h.n - n0) / 60))
    h.type(BREAK, 60)
    h.type(BREAK, 60)
    quiet(h)
    h.type('A', 60)
    h.type(UP, 30)
    h.type(CLEAR + '6/1/19' + ENTER, 60)
    h.type(names[1].lower() + ENTER, 100)
    h.type('7.77' + ENTER, 200)
    h.type(BREAK, 100)
    quiet(h)
    check(save(h, 8000), 'saved with drive 0 full')
    h.close()
    f0 = {a for a, b, c, s in dsk.files(open(p0, 'rb').read())}
    f1 = {a: s for a, b, c, s in dsk.files(open(p1, 'rb').read())}
    check('FIN2019' not in f0 and f1.get('FIN2019') == 16 + 8 * 575, 'FIN2019 moved to drive 1, one entry longer')
    h = H.Ledger(p0, drives=(p1,))
    start(h)
    check(word(h, 'nrec') == total + 1 and h.mem(S['loaderr'], 1) == b'\0', 'and all of it reads back')
    h.close()


def t_huge():
    """65,535 entries, all four drives full: read, the whole register
    sorted, and one more refused; with only 1 MB or a real CoCo 3's 512K,
    too many to read"""
    rnd = random.Random(5)
    names = ['%s %02d' % (rnd.choice(['Store', 'Cafe', 'Shop', 'Market']), i) for i in range(50)]
    pays = [(n, rnd.randint(3, 21), 1000, False, 1, 1) for n in names]
    sizes = {2023: 19582, 2024: 19582, 2025: 19582, 2026: 6789}     # (four full disks)
    years = {}
    for y, n in sizes.items():
        ds = sorted(B.pack_date(y, rnd.randint(1, 12), rnd.randint(1, 28)) for _ in range(n))
        years[y] = [(d, pays[p][1], rnd.randint(100, 99999), p) for d, p in zip(ds, (rnd.randrange(50) for _ in ds))]
    total = sum(sizes.values())
    disks = [bytearray(open(os.path.join(HERE, 'build', 'ledger.dsk'), 'rb').read())] + [dsk.blank() for _ in range(3)]
    dsk.put(disks[0], 'FINCAT', 'DAT', B.cat_file(B.DEFCATS, B.pack_date(2026, 11, 9)), 1, False)
    dsk.put(disks[0], 'FINPAY', 'DAT', B.pay_file(pays), 1, False)
    for i, y in enumerate((2026, 2023, 2024, 2025)):
        dsk.put(disks[i], 'FIN%d' % y, 'DAT', B.year_file(y, years[y]), 1, False)
    paths = []
    for i, d in enumerate(disks):
        paths.append(os.path.join(TMP, 'huge%d.dsk' % i))
        open(paths[-1], 'wb').write(d)
    xm = os.path.join(TMP, 'xh.bin')
    h = H.Ledger(paths[0], drives=tuple(paths[1:]), extra=['-Y', xm])
    n0 = h.n
    for _ in range(1000):
        if 'DATE' in h.text() or 'could not be read' in h.text():
            break
        h.step(200)
    if h.mem(S['maxrec'], 2) != b'\xff\xff':
        check('could not be read in full' in h.text() and word(h, 'nrec') < total,
              'too many for this memory (%d): a file not read, said so' % word(h, 'maxrec'))
        h.close()
        return
    h.type(ENTER, 30)
    assert h.wait_for('Quit', 3000, step=10), h.text()
    check(word(h, 'nrec') == total and h.mem(S['loaderr'], 1) == b'\0',
          '%d entries from four drives in %.0f seconds' % (total, (h.n - n0) / 60))
    def settled():
        for _ in range(400):
            h.step(100)
            if 'Sorting' not in h.row(22) and 'listed' in h.text() and word(h, 'nres') == total:
                return
    h.type('L', 100)
    settled()
    n0 = h.n
    h.type('S', 30)
    settled()
    h.type('S', 30)
    settled()
    n = word(h, 'nres')
    secs = (h.n - n0) / 60
    check('Too many' not in h.text() and 'biggest first' in h.row(0), 'no "too many to sort": biggest first')
    h.close()
    x = open(xm, 'rb').read()
    recs = records(x, total)
    lst = [int.from_bytes(x[0x80000 + 2 * i:0x80002 + 2 * i], 'big') for i in range(n)]
    ordered = all(recs[a][2] <= recs[b][2] for a, b in zip(lst, lst[1:]))   # (kept smallest first; the screen shows it backwards)
    check(n == total and sorted(lst) == list(range(n)) and ordered,
          'all %d sorted by amount in %.0f seconds, every entry once, in order' % (n, secs))
    h = H.Ledger(paths[0], drives=tuple(paths[1:]))
    assert h.wait_for('DATE', 200000, step=200), h.text()
    h.type(ENTER, 30)
    assert h.wait_for('Quit', 3000, step=10), h.text()
    h.type(BREAK, 60)
    quiet(h)
    h.type('A', 60)
    h.type(UP, 30)
    h.type(CLEAR + '11/9/26' + ENTER, 60)
    h.type(names[1].lower() + ENTER, 100)
    h.type('7.77' + ENTER, 200)
    check(h.wait_for('The ledger is full', 1200, 10), 'one more: the ledger is full')
    h.type(BREAK, 60)
    h.close()


def t_dwbackup():
    """B with the FujiNet Fast edition's Becker port: UP goes over to the
    FujiNet's drives #0-#3 (DriveWire's 0-3), 1 picks #1, a backup is made
    there and brought back; DOWN goes back; without the port, UP does
    nothing"""
    d0 = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'dw0.dsk')
    w0, w1 = os.path.join(TMP, 'dww0.dsk'), os.path.join(TMP, 'dww1.dsk')
    open(w0, 'wb').write(dsk.blank())
    open(w1, 'wb').write(dsk.blank())
    n0 = sum(len(v) for v in B.demo_ledger()[2].values())
    h = H.Ledger(d0)
    start(h)
    h.type('B', 300)
    h.type(UP, 200)
    check('<#' not in h.row(5) and 'FujiNet' not in h.text(), 'no Becker port: UP does nothing')
    h.close()
    h = H.Ledger(d0, dw=(w0, w1))
    start(h)
    check(word(h, 'nrec') == n0, 'with the port: the ledger from drive 0 as ever')
    h.type('B', 300)
    check("UP: the FujiNet's drives #0-#3" in h.row(11), 'the screen says how to choose a FujiNet drive')
    h.type(UP, 300)
    check('<#1>' in h.row(5), 'UP from drive 1: the FujiNet\'s #1')
    h.type(DOWN, 300)
    check('<1>' in h.row(5), 'DOWN: back to drive 1')
    h.type(UP, 300)
    h.type('0', 300)
    check('<#0>' in h.row(5) and 'No backup on this disk yet.' in h.row(7), '0 among the FujiNet\'s: #0, empty')
    h.type('1', 300)
    check('<#1>' in h.row(5) and 'No backup on this disk yet.' in h.row(7), '1: #1 (DriveWire drive 1), empty')
    h.type('B', 100)
    h.type('Y', 30)
    check(h.wait_for('Backed up.', 6000, step=20), 'backed up to #1')
    h.type(' ', 200)
    check('A backup made 11/09/2026:' in h.row(7) and '%d entries' % n0 in h.row(8), '#1 now says what its backup is')
    h.type('3', 200)                        # the arrows: round #0-#3
    h.type(RIGHT, 300)
    check('<#0>' in h.row(5) and 'No backup on this disk yet.' in h.row(7), 'RIGHT from #3: round to #0')
    h.type(LEFT, 300)
    check('<#3>' in h.row(5), 'LEFT from #0: round to #3')
    h.close()
    a, b = open(d0, 'rb').read(), open(w1, 'rb').read()
    names = {(n, e) for n, e, t, sz in dsk.files(b)}
    check(('FINBAK', 'DAT') in names and all(dsk.read(a, n, 'DAT') == dsk.read(b, n, 'DAT')
                                             for n in ('FINPAY', 'FIN2024', 'FIN2025', 'FIN2026')),
          '#1: FINBAK, and the payees and every year byte for byte as drive 0\'s')
    h = H.Ledger(d0, dw=(w0, w1))
    start(h)
    h.type('A', 60)                         # one entry more, then the backup back
    h.type(UP, 30)
    h.type(CLEAR + '1/5/26' + ENTER, 60)
    h.type('bulk' + ENTER, 100)
    h.type('9.99' + ENTER, 300)
    h.type(BREAK, 100)
    quiet(h)
    check(word(h, 'nrec') == n0 + 1, 'an entry added')
    h.type('B', 300)
    h.type(UP, 300)
    h.type('1', 300)
    h.type('R', 100)
    h.type('Y', 30)
    check(h.wait_for('Restored.', 6000, step=20) and word(h, 'nrec') == n0,
          'restored from #1: %d entries' % n0)
    h.close()


def t_dwledger():
    """a ledger kept on a FujiNet disk (DriveWire #0) and none in drives
    0-3: found, loaded, and saved back there"""
    d0 = disk_copy(os.path.join(HERE, 'build', 'ledger.dsk'), 'dwl0.dsk')   # the program only
    w0 = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'dwlw0.dsk')    # the ledger, on FujiNet
    n0 = sum(len(v) for v in B.demo_ledger()[2].values())
    n26 = len(B.demo_ledger()[2][2026])
    h = H.Ledger(d0, dw=(w0,))
    start(h)
    check(word(h, 'nrec') == n0 and h.mem(S['loaderr'], 1) == b'\0', 'the ledger loaded from FujiNet #0: %d entries' % n0)
    h.type('A', 60)
    h.type(UP, 30)
    h.type(CLEAR + '1/5/26' + ENTER, 60)
    h.type('bulk' + ENTER, 100)
    h.type('9.99' + ENTER, 300)
    h.type(BREAK, 100)
    quiet(h)
    check(word(h, 'nrec') == n0 + 1, 'an entry added')
    check(save(h, 6000), 'saved')
    h.close()
    b = open(w0, 'rb').read()
    hdr = dsk.read(b, 'FIN2026', 'DAT')[:16]
    check(int.from_bytes(hdr[4:6], 'big') == n26 + 1, 'FIN2026 on FujiNet #0 now has %d entries' % (n26 + 1))
    names = {n for n, e, t, sz in dsk.files(open(d0, 'rb').read())}
    check(not any(n.startswith('FIN') for n in names), 'nothing of the ledger written to drive 0')
    h = H.Ledger(d0, dw=(w0,))
    start(h)
    check(word(h, 'nrec') == n0 + 1, 'opened again: %d entries, from FujiNet' % (n0 + 1))
    h.close()
    h = H.Ledger(d0)                        # no Becker port: drives 0-3 only, as ever
    start(h)
    check(word(h, 'nrec') == 0, 'without the port: FujiNet\'s disks not looked at')
    h.close()


def t_quit():
    """Q: back to BASIC.  On the CoCo 2, the RAM at $E000-$FEFF -- where the
    board keeps the top half of a 16 KB cartridge such as FujiDOS, and
    under the ledger's variables -- is as it was"""
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'quit.dsk')
    h = H.Ledger(d)
    pat = bytes((i * 7 + (i >> 8)) & 0xFF for i in range(0x1F00))
    if not H.COCO3:
        for a in range(0, 0x1F00, 64):
            h.send('w %x ' % (0xE000 + a) + ' '.join('%x' % v for v in pat[a:a + 64]))
            h.step(1)                           # (a frame reads at most 16K of commands)
    start(h)
    h.type('Q', 200)
    if 'Save the changes first?' in h.row(22):     # (the date asked for at the start)
        h.type('N', 200)
    check('Leave' in h.row(22), 'Q asks first')
    h.type('Y', 50)
    check(h.wait_for('OK', 3000, step=20), 'back at BASIC\'s OK')
    if not H.COCO3:
        got = b''.join(h.mem(0xE000 + a, 0x400) for a in range(0, 0x1F00, 0x400))[:0x1F00]
        check(got == pat, 'the RAM at $E000-$FEFF as it was (a 16 KB cartridge\'s top half)')
    h.close()


def t_typeahead_autosave():
    """the category found by its first letters; the summary saves what changed"""
    d = disk_copy(os.path.join(HERE, 'build', 'ledger.dsk'), 'ta.dsk')
    h = H.Ledger(d)
    start(h, '3/14/26')
    h.type('A', 60)
    h.type('bus ', 30)
    h.type(CAPS, 30)
    check('CAPS' in h.row(0), 'SHIFT-0: CAPS in the title bar')
    h.type('pass', 30)
    h.type(CAPS, 30)
    check('CAPS' not in h.row(0), 'and again: gone')
    h.type(' x' + ENTER, 60)
    check('bus PASS x' in h.row(4), 'the capitals lock: capitals while it is on, small after')
    h.type('g', 30)
    first = h.row(12)
    h.type('g', 30)
    check(h.row(12) != first and 'G' in h.row(12), 'the same letter again: the next one with it')
    h.type(RIGHT, 30)
    h.type('gro', 30)
    check('Groceries' in h.row(12), 'g r o: Groceries')
    h.type(RIGHT, 30)
    h.type('fu', 30)
    check('Fuel' in h.row(12), 'f u: Fuel')
    h.type('n', 30)
    check('Fun' in h.row(12) and 'Fuel' not in h.row(12), 'f u n: Fun')
    h.type(RIGHT, 30)
    h.type('gro', 30)
    h.type(ENTER + '23.45' + ENTER, 200)
    h.type(BREAK, 100)
    check(h.wait_for('Quit', 3000), 'back on the summary')
    quiet(h)
    check(h.mem(S['dirty'], 1) == b'\0', 'and the entry is saved without S')
    h.type('S', 30)
    check(h.wait_for('Nothing has changed', 1000), 'S: nothing left to save')
    h.type(' ', 60)
    # R in the payee list: monthly, then weekly, counted from its entry
    h.type('P', 300)
    h.type('R', 200)
    check('Not at all' in h.row(21), 'R: asks how it repeats')
    h.type(RIGHT, 100)
    check('Monthly' in h.row(21), 'RIGHT: monthly')
    h.type(ENTER, 200)
    check('Next payment due' in h.row(21) and '03/14/2026' in h.row(21),
          'and when: its day this month offered')
    h.type(ENTER, 300)
    check('Mon. 14' in h.row(2), 'monthly, on the day of its entry')
    h.type('R', 200)
    h.type('R', 100)
    check('Weekly' in h.row(21), 'R again in the prompt: weekly')
    h.type(ENTER, 200)
    check('03/21/2026' in h.row(21), 'offered: a week after its entry')
    h.type(ENTER, 300)
    check('Wk. 21' in h.row(2), 'weekly, next due the 21st')
    h.type(BREAK, 300)
    quiet(h)
    check(h.row(22).strip() == '', 'weekly from 3/14: nothing due on 3/14 itself')
    h.type('M', 300)
    check('Every recurring payment due by today is in' in h.row(22), 'M: 3/21 and 3/28 not entered before their day')
    h.type(' ', 200)
    quiet(h)
    check(word(h, 'nrec') == 1, 'nothing entered early')
    h.type('D', 200)
    h.type(CLEAR + '3/28/26' + ENTER, 300)
    quiet(h)
    check('2 recurring payment(s) due by Mar 28' in h.row(22), 'on 3/28: 3/21 and 3/28 due')
    h.type('M', 300)
    check('03/21/26' in h.row(3) and '03/28/26' in h.row(4), 'M: on those days')
    h.type('Y', 300)
    h.type(' ', 300)
    quiet(h)
    check(word(h, 'nrec') == 3 and h.row(22).strip() == '', 'entered: the reminder gone')
    h.type('M', 200)
    h.type(' ', 200)
    quiet(h)
    check(word(h, 'nrec') == 3, 'M again: nothing entered twice')
    h.close()
    names = {(a, b) for a, b, c, s in dsk.files(open(d, 'rb').read())}
    check(('FIN2026', 'DAT') in names, 'FIN2026.DAT on the disk')


def t_dates_recur():
    """LEFT/RIGHT step a date a day, by each month's own length, UP/DOWN a
    month (to its last day if it is shorter); a payee made
    to repeat every two weeks is given its next date, and is due on it"""
    d = disk_copy(os.path.join(HERE, 'build', 'ledger.dsk'), 'dr.dsk')
    h = H.Ledger(d)
    assert h.wait_for('DATE', 20000, step=30), h.text()
    steps = [('2/28/28', RIGHT, '02/29/2028', 'leap year: 2/28 RIGHT is 2/29'),
             (None, RIGHT, '03/01/2028', 'RIGHT: 3/1, past February\'s last'),
             (None, LEFT, '02/29/2028', 'LEFT on a whole date: a day back'),
             (None, LEFT, '02/28/2028', 'LEFT again: 2/28'),
             ('2/28/27', RIGHT, '03/01/2027', 'not a leap year: 2/28 RIGHT is 3/1'),
             ('3/31/26', RIGHT, '04/01/2026', '31 in March'),
             ('4/30/26', RIGHT, '05/01/2026', '30 days in April'),
             (None, LEFT, '04/30/2026', 'and back into April: its 30th'),
             ('12/31/26', RIGHT, '01/01/2027', 'the year turns over'),
             (None, LEFT, '12/31/2026', 'and back'),
             ('11/9/26', UP, '12/09/2026', 'UP: a month on, the same day'),
             (None, UP, '01/09/2027', 'UP: into the next year'),
             (None, DOWN, '12/09/2026', 'DOWN: a month back'),
             ('1/31/27', UP, '02/28/2027', 'UP from 1/31: February\'s last, the 28th'),
             ('1/31/28', UP, '02/29/2028', 'and in a leap year the 29th'),
             ('3/31/26', DOWN, '02/28/2026', 'DOWN from 3/31: February\'s last'),
             ('1/15/27', DOWN, '12/15/2026', 'DOWN from January: December the year before')]
    for typed, key, want, what in steps:
        if typed:
            h.type(CLEAR + typed, 30)
        h.type(key, 60)
        check(want in h.row(3), what + ' (%s)' % h.row(3).strip())
    h.type(CLEAR + '3/1', 30)
    h.type(LEFT, 30)
    check('3/ ' in h.row(3) + ' ' and '02/' not in h.row(3), 'LEFT while typing: rubs out')
    h.type(CLEAR + '3/14/26' + ENTER, 30)
    assert h.wait_for('Quit', 3000, step=10), h.text()
    check(unpack(word(h, 'workdate')) == datetime.date(2026, 3, 14), 'the work date: 3/14/26')
    h.type('A', 60)
    h.type(UP, 60)
    check('ARROWS' in h.row(23) and 'a day or a month' in h.row(2), 'adding: UP to the date, the arrows said')
    h.type(LEFT, 60)
    check('03/13/2026' in h.row(2), 'adding: LEFT, the day before')
    h.type(RIGHT + RIGHT, 60)
    check('03/15/2026' in h.row(2), 'RIGHT twice: the day after')
    h.type(UP, 60)
    check('04/15/2026' in h.row(2), 'adding: UP, a month on')
    h.type(DOWN, 60)
    check('03/15/2026' in h.row(2), 'DOWN, a month back')
    h.type(LEFT + ENTER, 60)
    check('03/14/2026' in h.row(2), 'LEFT, ENTER: 3/14 and on to the payee')
    h.type('Paycheck' + ENTER, 60)
    h.type('sal', 30)
    h.type(ENTER + '1200' + ENTER, 200)
    h.type(BREAK, 100)
    check(h.wait_for('Quit', 3000), 'one entry, 3/14')
    quiet(h)
    h.type('P', 300)
    h.type('R', 200)
    h.type(RIGHT * 3, 100)
    check('Every 2 wks' in h.row(21), 'R: every two weeks')
    h.type(ENTER, 200)
    check('03/28/2026' in h.row(21), 'offered: two weeks after its entry')
    h.type(UP, 100)
    check('04/28/2026' in h.row(21), 'its next date: UP, a month on')
    h.type(DOWN, 100)
    check('03/28/2026' in h.row(21), 'DOWN, back')
    h.type(CLEAR + '3/10', 30)
    h.type(ENTER, 300)
    check('2wk 10' in h.row(2), 'next due the 10th, as typed')
    h.type(BREAK, 300)
    quiet(h)
    check('1 recurring payment(s) due by Mar 14' in h.row(22), 'the summary: 3/10 due')
    h.type('M', 300)
    check('03/10/26' in h.row(3), 'M offers it on 3/10')
    h.type('Y', 300)
    h.type(' ', 300)
    quiet(h)
    check(word(h, 'nrec') == 2 and h.row(22).strip() == '', 'entered: the reminder gone')
    h.type('D', 200)
    h.type(CLEAR + '3/24/26' + ENTER, 300)
    quiet(h)
    check('1 recurring payment(s) due by Mar 24' in h.row(22), 'two weeks on, 3/24: due again')
    h.close()


def t_recurring():
    """report 5: what is due in the 30 days from the work date, with full
    dates, and every recurring payee; M with one amount changed"""
    cats, pays, years, wd = B.demo_ledger()
    raw = [r for y in sorted(years) for r in years[y]]
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'rc.dsk')
    xa = os.path.join(TMP, 'xr.bin')
    h = H.Ledger(d, extra=['-Y', xa])
    start(h, '11/20/26')
    quiet(h)
    today = datetime.date(2026, 11, 20)
    dues = due(pays, raw, datetime.date(2026, 11, 1), today + datetime.timedelta(days=30))
    h.type('R', 100)
    h.type('5', 300)
    check('DUE 11/20/26 TO 12/20/26' in h.row(1), 'report 5: due from the work date to 30 days on')
    rows = h.text().split('\n')[3:20]
    want = [(t.strftime('%m/%d/%y'), '*' if t < today else ' ', pays[p][0][:18]) for t, p in dues][:17]
    got = [(l[1:9], l[9:10], l[10:28].rstrip()) for l in rows[:len(want)]]
    check(len(dues) > 0 and got == want,
          '%d due, by date, those before today marked *: %s' % (len(dues), got[:3]))
    check('* due earlier' in h.row(22), 'and the * explained')
    nin = sum(pays[p][2] for t, p in dues if cats[pays[p][1]][1] == 1)
    nout = sum(pays[p][2] for t, p in dues if cats[pays[p][1]][1] != 1)
    check('In %s' % '{:,}'.format((nin + 50) // 100) in h.row(21) and
          'Out %s' % '{:,}'.format((nout + 50) // 100) in h.row(21), 'their totals: ' + h.row(21).strip())
    h.type('A', 300)
    nrp = sum(1 for p in pays if int(p[3]))
    check('%d recurring payee(s)' % nrp in h.row(21), 'A: all %d recurring payees' % nrp)
    check('Weekly' in h.text() and 'Monthly' in h.text() and 'Yearly' in h.text(), 'with how each repeats')
    h.type(BREAK, 100)
    h.type(BREAK, 300)
    quiet(h)
    # M: the second one's amount changed
    now = due(pays, raw, datetime.date(2026, 11, 1), today)
    h.type('M', 300)
    h.type(DOWN, 60)
    h.type(ENTER, 60)
    check('amount this time' in h.row(22), 'M: ENTER on the lit one asks its amount')
    h.type('99.99' + ENTER, 200)
    check('-99.99' in h.row(4) and pays[now[1][1]][0][:18] in h.row(4), 'the amount shown changed: ' + h.row(4).strip())
    h.type('Y', 300)
    h.type(' ', 300)
    quiet(h)
    n = word(h, 'nrec')
    h.close()
    xm = open(xa, 'rb').read()
    recs = records(xm, n)
    t, p = now[1]
    got = [r for r in recs if r[0] == packd(t) and r[3] == p]
    check(len(recs) == len(raw) + len(now) and len(got) == 1 and got[0][2] == 9999,
          'entered: %s on %s for 99.99, the others as they were' % (pays[p][0], t.strftime('%m/%d/%y')))
    pay = xm[0xA0000 + 32 * p:0xA0000 + 32 * p + 32]
    check(int.from_bytes(pay[21:24], 'big') == 9999, 'and 99.99 is its usual amount now')
    others = [(t2, p2) for t2, p2 in now if (t2, p2) != (t, p)]
    check(all(any(r[0] == packd(t2) and r[3] == p2 and r[2] == pays[p2][2] for r in recs) for t2, p2 in others),
          'the others with their usual amounts')


def t_recur_one():
    """M, I and D: one recurring payment entered or taken off at a time; the
    rest stay due, into the next month and after a restart"""
    cats, pays, years, wd = B.demo_ledger()
    raw = [r for y in sorted(years) for r in years[y]]
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'ro.dsk')
    xa = os.path.join(TMP, 'xo.bin')
    h = H.Ledger(d, extra=['-Y', xa])
    start(h, '11/20/26')
    quiet(h)
    now = due(pays, raw, datetime.date(2026, 11, 1), datetime.date(2026, 11, 20))
    check(len(now) >= 4, '%d due by 11/20 (four or more to try I and D on)' % len(now))
    name = lambda i: now[i][0].strftime('%m/%d/%y ') + pays[now[i][1]][0][:18]

    def listed():
        rows = [h.row(3 + i)[1:28].rstrip() for i in range(18)]
        return rows[:rows.index('')] if '' in rows else rows
    h.type('M', 300)
    check('I enter' in h.row(23) and 'Delete' in h.row(23), 'M: I and D in the key bar: ' + h.row(23).strip())
    h.type(DOWN, 60)
    h.type('I', 300)
    check('Entered.' in h.row(22), 'I: the lit one entered: ' + h.row(22).strip())
    check(name(0) in h.row(3) and name(2) in h.row(4) and name(1) not in h.text(),
          'and off the list, the rest left: ' + h.row(4).strip())
    h.type('I', 300)                    # the light on the one after it
    check(name(2) not in h.text() and name(0) in h.row(3), 'I again: the next one in too')
    h.type(BREAK, 300)
    quiet(h)
    h.type('M', 300)
    want = [name(0)] + [name(i) for i in range(3, len(now))]
    check(listed() == [w.rstrip() for w in want],
          'M again: those not entered, %s (due before a later one entered) too: %s' % (name(0), listed()))
    h.type('D', 100)
    check('Take it off the list' in h.row(22), 'D: asks first')
    h.type('N', 200)
    check(name(0) in h.row(3), 'N: still there')
    h.type('D', 100)
    h.type('Y', 300)
    check(name(0) not in h.text() and 'Taken off' in h.row(22), 'D, Y: taken off, not entered')
    h.type(BREAK, 300)
    quiet(h)
    left = [w.rstrip() for w in want[1:]]
    check(save(h), 'saved')
    n = word(h, 'nrec')
    h.close()
    recs = records(open(xa, 'rb').read(), n)
    got = [(t, p) for t, p in now if any(r[0] == packd(t) and r[3] == p for r in recs)]
    check(len(recs) == len(raw) + 2 and got == [now[1], now[2]],
          'two entered: %s and %s; %s taken off' % (name(1), name(2), name(0)))
    # a month on, the program started again: what was left is still due
    h = H.Ledger(d)
    start(h, '12/02/26')
    quiet(h)
    h.type('M', 300)
    shown = listed()
    check(all(l in shown for l in left) and name(0).rstrip() not in shown,
          'December: November\'s left ones still due, the one taken off not: %s' % shown)
    check(shown == sorted(shown, key=lambda l: (l[6:8], l[:5])), 'by date')
    h.type(BREAK, 300)
    quiet(h)
    h.type('R', 100)
    h.type('5', 300)
    check(all(any(l[:8] in r and l[9:].strip()[:10] in r and '*' in r for r in h.text().split('\n'))
              for l in left), 'report 5: and listed there, marked *')
    h.close()

def t_calendar():
    """report 5, C: the month as a calendar, each day with how many are due
    on it; the arrows move the lit day, < > the month"""
    cats, pays, years, wd = B.demo_ledger()
    raw = [r for y in sorted(years) for r in years[y]]
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'cal.dsk')
    h = H.Ledger(d)
    start(h, '11/20/26')
    quiet(h)

    def counts(month, year):
        first = datetime.date(year, month, 1)
        last = datetime.date(year, month, calendar.monthrange(year, month)[1])
        dues = due(pays, raw, first, last)
        want = {}
        for t, p in dues:
            want[t.day] = want.get(t.day, 0) + 1
        got = {}
        lead = (first.weekday() + 1) % 7         # (Sunday first)
        for day in range(1, last.day + 1):
            i = lead + day - 1
            cell = h.row(3 + 2 * (i // 7)).ljust(51)[(i % 7) * 7:(i % 7) * 7 + 6]
            if day in (1, last.day):
                check(cell[1:3].strip() == str(day), 'day %d in its place: %r' % (day, cell))
            if cell[5].strip():
                got[day] = int(cell[5])
        return dues, want, got
    check('Today is Fri Nov 20, 2026.' in h.row(1) and 'D changes the date' in h.row(1),
          'the summary: the date with its day, and D: ' + h.row(1).strip())
    h.type('D', 200)
    h.type(CLEAR + '12/25/26' + ENTER, 300)
    quiet(h)
    check('Today is Fri Dec 25, 2026.' in h.row(1) and '12/25/2026' in h.row(0) and 'Dec 2026' in h.row(2),
          'D: the date changed in the program, the summary with it')
    h.type('D', 200)
    h.type(CLEAR + '11/20/26' + ENTER, 300)
    quiet(h)
    h.type('R', 100)
    h.type('5', 300)
    check('Calendar' in h.row(23), 'report 5: C in the key bar')
    h.type('C', 600)
    check('DUE IN Nov 2026' in h.row(1) and 'Sun' in h.row(2), 'C: November, Sunday first')
    check('[20]' in h.text(), 'the work date marked')
    dues, want, got = counts(11, 2026)
    check(got == want, 'each day with how many are due: %s' % got)
    today = [pays[p][0][:18] for t, p in dues if t.day == 20]
    check(all(any(n in h.row(r) for r in range(15, 22)) for n in today) and len(today) > 0,
          'the work date lit, its %d listed under it' % len(today))
    h.type(LEFT + LEFT, 200)
    on18 = [pays[p][0][:18] for t, p in dues if t.day == 18]
    check(all(any(n in h.row(r) and '11/18/26' in h.row(r) for r in range(15, 22)) for n in on18),
          'LEFT twice: 11/18 and its %d' % len(on18))
    h.type(UP, 200)
    check('Nothing due' in h.row(15) or '11/11/26' in h.row(15), 'UP: a week back, 11/11')
    h.type('>', 600)
    check('DUE IN Dec 2026' in h.row(1), '>: December')
    dues, want, got = counts(12, 2026)
    check(got == want, 'and its days: %s' % got)
    h.type(BREAK, 300)
    check('Calendar' in h.row(23), 'BREAK: back to report 5')
    h.close()


def t_print():
    """P: a report and the register's page as the screen shows them, every
    entry listed, every page of a report that pages, and BREAK stopping a printout; what the printer gets read
    back from the emulator's serial printer"""
    cats, pays, years, wd = B.demo_ledger()
    n = sum(len(v) for v in years.values())
    d = disk_copy(os.path.join(HERE, 'build', 'demo.dsk'), 'pr.dsk')
    lp = os.path.join(TMP, 'lp.txt')
    h = H.Ledger(d, extra=['-l', lp])
    start(h, '11/20/26')
    quiet(h)

    mark = [0]

    def printed():
        return open(lp, 'rb').read()[mark[0]:].decode('latin-1').split('\r')

    def fresh():                        # (the emulator keeps writing on)
        mark[0] = os.path.getsize(lp)
    h.type('R', 60)
    h.type('6', 1500)
    screen = [h.row(r) for r in range(23)]
    h.type('P', 30)
    check(h.wait_for('Printed.', 30000, 50), 'report 6, P: printed')
    out = printed()
    want = [screen[0][1:].rstrip(), ''] + [r[1:].rstrip() for r in screen[1:22]]
    while want[-1] == '':
        want.pop()
    check(out[:len(want)] == want, 'the title, a blank line, then the report as on the screen')
    check(out[len(want)] == '' and 'another month' not in '\n'.join(out), 'a blank line after; no key bar')
    h.type(BREAK, 100)
    fresh()
    h.type('7', 3000)                   # by payee, all time: more than a page
    h.type('A', 6000)
    quiet(h)
    m = re.search(r'\((\d+) payees?\)', h.row(21))
    npy = int(m.group(1)) if m else 0
    h.type(DOWN, 1500)
    shown = [h.row(r) for r in range(24)]
    h.type('P', 30)
    check(h.wait_for('Printed.', 200000, 200), 'report 7, P: printed')
    out = printed()
    i = out.index(shown[2][1:].rstrip()) if shown[2][1:].rstrip() in out else -1
    j = next((k for k, l in enumerate(out) if l.startswith('Total')), -1)
    check(npy > 18 and 0 < i < j and j - i - 1 == npy,
          'every payee (%d, %d printed), not just the page shown' % (npy, j - i - 1))
    check([h.row(r) for r in range(22)] == shown[:22], 'and the page shown before, shown again')
    h.type(BREAK, 100)
    fresh()
    h.type('5', 3000)                   # the recurring payees, every one
    h.type('A', 3000)
    quiet(h)
    m = re.search(r'(\d+) recurring payee', h.row(21))
    nrc = int(m.group(1)) if m else 0
    h.type('P', 30)
    check(h.wait_for('Printed.', 200000, 200), 'report 5, P: printed')
    out = printed()
    got = [l for l in out[4:] if l and 'recurring payee' not in l and not l.startswith('*')]
    check(nrc > 0 and len(got) == nrc, 'every recurring payee (%d, %d printed)' % (nrc, len(got)))
    h.type(BREAK, 100)
    h.type(BREAK, 100)
    quiet(h)
    fresh()
    h.type('L', 300)
    quiet(h)
    page = [h.row(r) for r in range(22)]
    h.type('P', 60)
    check('P this page, A all' in h.row(22), 'the register, P: this page or all of them')
    h.type('P', 30)
    check(h.wait_for('Printed.', 30000, 50), 'P: this page printed')
    out = printed()
    check(out[0] == page[0][1:].rstrip() and out[2] == page[1][1:].rstrip() and out[3] == page[2][1:].rstrip(),
          'the title, the heading, the first entry')
    check(any('{} listed'.format(n) in l for l in out), 'and the totals')
    fresh()
    h.type('P', 60)
    h.type('A', 30)
    check(h.wait_for('Printed.', 400000, 400), 'A: every entry printed')
    out = printed()
    entries = [l for l in out if len(l) > 8 and l[2] == '/' and l[5] == '/']
    check(len(entries) == n, 'all %d of them, one a line' % n)
    check(entries[0] == page[2][1:].rstrip() and entries[1] == page[3][1:].rstrip(),
          'in the order shown, as the register shows them')
    check(any('{} listed'.format(n) in l for l in out[-6:]), 'the totals at the end')
    check('Edit' not in '\n'.join(out) and 'Print P' not in '\n'.join(out), 'no key bar, no question')
    fresh()
    h.type('P', 60)
    h.type('A', 30)
    for _ in range(200):                # (some of it out first)
        h.step(10)
        if len([l for l in printed() if len(l) > 8 and l[2] == '/']) >= 2:
            break
    h.type(BREAK, 30)
    check(h.wait_for('Printing stopped.', 3000, 20), 'BREAK: stopped')
    k = len([l for l in printed() if len(l) > 8 and l[2] == '/'])
    check(0 < k < n, 'part way (%d entries)' % k)
    check('Edit' in h.row(23), 'and the register as it was')
    h.close()


TESTS = [t_new_ledger, t_typeahead_autosave, t_dates_recur, t_recurring, t_recur_one, t_calendar, t_demo_edit_roundtrip, t_reports, t_payees, t_negative, t_backup, t_dwbackup, t_dwledger, t_quit, t_sorts, t_big, t_huge, t_print]

if __name__ == '__main__':
    only = sys.argv[sys.argv.index('-k') + 1] if '-k' in sys.argv else None
    for t in TESTS:
        if only and only not in t.__name__:
            continue
        if t in (t_big, t_huge) and '-q' in sys.argv:
            continue
        print(t.__name__ + ': ' + t.__doc__.split('\n')[0])
        try:
            t()
        except Exception as e:          # a crash is a failure, not the end
            check(False, '%s raised %r' % (t.__name__, e))
    shutil.rmtree(TMP, ignore_errors=True)
    print('%d failed' % len(FAILS) if FAILS else 'all passed')
    sys.exit(1 if FAILS else 0)
