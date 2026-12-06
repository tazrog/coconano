#!/usr/bin/env python3
"""shots.py -- the pictures in the NANO LEDGER manual, taken from the program
itself running the demo ledger in cocomini.

    python3 build.py --demo && python3 manual/shots.py [--coco3]

With --coco3 the same pictures come from the CoCo 3 edition, as
manual/img/coco3_*.png; the manual shows each screen from both.

Writes manual/img/*.png: the emulator's own frame (the real colours, a thin
border kept), each dot 2 x 2.  Each picture is the screen exactly as the
program draws it at that step, so the manual cannot show a screen the
program does not.
"""
import os
import shutil
import struct
import sys
import tempfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
COCO3 = '--coco3' in sys.argv[1:]
if COCO3:
    os.environ['LEDGER_COCO3'] = '1'        # (harness reads it as it loads)
APP = os.path.join(HERE, '..')
sys.path.insert(0, APP)
sys.path.insert(0, os.path.join(APP, '..', '..', 'coco2', 'tools'))
import harness as H
import dsk as H_dsk
from harness import BREAK, CLEAR, DOWN, ENTER, LEFT, RIGHT, UP

IMG = os.path.join(HERE, 'img')
BORDER = 8                      # dots of the green border kept round the screen
SCALE = 2


def png(h, name):
    """the frame, the picture area and BORDER dots round it, as img/name.png"""
    px = h.last
    x0, y0 = 32 - BORDER, 24 - BORDER
    w, ht = 256 + 2 * BORDER, 192 + 2 * BORDER
    rows = []
    for y in range(y0, y0 + ht):
        r = px[(y * H.FW + x0) * 3:(y * H.FW + x0 + w) * 3]
        r = b''.join(r[x * 3:x * 3 + 3] * SCALE for x in range(w))
        rows += [r] * SCALE
    raw = b''.join(b'\0' + r for r in rows)

    def ch(t, x):
        return struct.pack('>I', len(x)) + t + x + struct.pack('>I', zlib.crc32(t + x) & 0xffffffff)
    name = ('coco3_' if COCO3 else '') + name
    with open(os.path.join(IMG, name + '.png'), 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w * SCALE, ht * SCALE, 8, 2, 0, 0, 0))
                + ch(b'IDAT', zlib.compress(raw, 9)) + ch(b'IEND', b''))
    print('  ' + name)


def main():
    os.makedirs(IMG, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix='ledgershots')
    d = os.path.join(tmp, 'demo.dsk')
    shutil.copy(os.path.join(APP, 'build', 'demo.dsk'), d)
    d1 = os.path.join(tmp, 'backup.dsk')          # an empty disk in drive 1
    open(d1, 'wb').write(H_dsk.blank())
    h = H.Ledger(d, drives=(d1,))

    def settle(n=150):
        h.step(n)

    def home():
        for _ in range(4):
            if 'Quit' in h.row(23):
                break
            h.type(BREAK, 100)
            settle(100)
        assert 'Quit' in h.row(23), h.text()
        settle(200)

    def shot(name, n=150):
        settle(n)
        png(h, name)

    assert h.wait_for('DATE', 20000, step=30), h.text()
    shot('date', 60)
    h.type(CLEAR + '11/20', 30)   # (a date with recurring payments due by it)
    shot('date_typed', 30)
    h.type(ENTER, 30)
    h.wait_for('Quit', 3000, 10)
    shot('summary', 300)

    # recurring payments due: the list, then no
    h.type('M', 200)
    shot('monthly')
    h.type(DOWN, 30)                # the second one's amount, typed over
    h.type(ENTER, 60)
    h.type('118.40', 60)
    shot('monthly_amount', 60)
    h.type(BREAK, 200)
    h.type('N', 100)
    home()

    # the reports
    h.type('R', 100)
    shot('reports')
    for k in '1234567':
        h.type(k, 200)
        shot('report' + k, 400)
        if k == '2':
            h.type('Y', 200)
            shot('report2_year', 400)
            h.type('I', 200)
            shot('report2_income', 400)
        if k == '3':
            h.type('T', 200)
            shot('report3_table', 400)
            h.type('U', 200)
            shot('report3_soon', 600)
        if k == '5':
            h.type('A', 300)
            shot('report5_all', 600)
            h.type('C', 300)            # the calendar, on 11/18
            h.type(LEFT + LEFT, 100)
            shot('report5_cal', 600)
            h.type(BREAK, 300)
        if k == '7':
            h.type('A', 300)
            shot('report7_all', 600)
        h.type(BREAK, 100)
        settle(100)
    home()

    # categories: the list, a change (left with BREAK), a delete (left too)
    h.type('C', 200)
    shot('categories')
    h.type(DOWN * 5, 20)           # Groceries
    h.type('E', 100)
    shot('cat_name', 60)
    h.type(ENTER, 60)
    shot('cat_kind', 60)
    h.type(ENTER, 60)
    shot('cat_budget', 60)
    h.type(BREAK, 100)
    settle(200)
    h.type(UP * 3, 20)              # Fuel
    h.type('D', 300)
    shot('cat_delete')
    h.type(BREAK, 100)
    home()

    # payees
    h.type('P', 300)
    shot('payees')
    h.type(DOWN * 13, 20)          # Fresh Market: R, every two weeks, its
    h.type('R', 200)               #   next date -- then BREAK, as it was
    h.type(RIGHT * 3, 100)
    h.type(ENTER, 200)
    shot('payee_repeat', 60)
    h.type(BREAK, 300)
    h.type(UP * 13, 20)
    h.type('E', 100)
    h.type(ENTER, 60)
    shot('payee_edit', 60)
    h.type(BREAK, 100)
    home()

    # the register
    h.type('L', 300)
    shot('register', 300)
    h.type(DOWN * 3, 20)
    shot('register_lit', 60)
    h.type('P', 60)                 # P: the question, then neither
    shot('register_print', 60)
    h.type(BREAK, 100)
    settle(100)
    for _ in range(2):
        h.type('S', 100)
        settle(300)
    shot('register_biggest', 300)
    h.type('S', 100)
    settle(300)
    h.type('S', 100)
    settle(300)
    shot('register_payee', 300)
    h.type('S', 100)
    settle(300)
    h.type('S', 100)
    settle(300)                     # newest first again
    h.type(DOWN, 20)
    h.type('E', 200)
    shot('change')
    h.type(BREAK, 100)
    settle(300)
    h.type('D', 100)
    shot('delete_q', 60)
    h.type('N', 100)
    home()

    # find
    h.type('F', 200)
    shot('find_empty')
    h.type('pizza' + ENTER, 60)
    h.type(ENTER + ENTER, 60)
    h.type('Y', 100)
    shot('find_form', 100)
    h.type(ENTER * 5, 300)
    shot('find_results', 400)
    home()

    # adding
    h.type('A', 200)
    shot('add_empty')
    h.type(UP, 60)
    shot('add_date', 60)
    h.type(ENTER, 60)
    h.type('b', 100)
    shot('add_match')
    h.type(DOWN, 60)
    shot('add_pick')
    h.type(ENTER, 100)
    shot('add_amount')
    h.type('42.10' + ENTER, 300)
    shot('add_added')
    h.type('Sunny Side Bakery' + ENTER, 100)
    shot('add_newpayee')
    h.type('D', 60)
    shot('add_newcat', 60)
    h.type(ENTER + '8.75' + ENTER, 300)
    h.type('blue' + ENTER, 100)
    h.type(CLEAR + '42.10' + ENTER, 200)
    shot('add_dup', 60)
    h.type('N', 100)
    h.type(BREAK, 100)
    home()
    h.type('A', 200)
    h.type('Bookworm' + ENTER, 100)
    h.type('-15.99', 60)
    shot('add_refund', 60)
    h.type(ENTER, 300)
    shot('add_refund_done', 60)
    h.type(BREAK, 100)
    home()

    # backing up to drive 1, and restoring from it
    h.type('B', 300)
    shot('backup_empty')
    h.type('B', 100)
    shot('backup_q', 30)
    h.type('Y', 30)
    h.wait_for('(a key)', 6000)
    shot('backup_done', 30)
    h.type(' ', 100)
    shot('backup_drive')
    h.type('0', 200)
    shot('backup_own')
    h.type('1', 200)
    h.type('R', 100)
    shot('restore_q', 30)
    h.type('Y', 30)
    h.wait_for('(a key)', 6000)
    shot('restore_done', 30)
    h.type(' ', 100)
    home()

    # saving and leaving
    h.type('S', 30)
    h.wait_for('Saved.', 3000)
    shot('saved', 30)
    h.type(' ', 60)
    home()
    h.type('Q', 100)
    shot('quit', 60)
    h.close()
    shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    main()
