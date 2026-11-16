#!/usr/bin/env python3
"""fit_keys.py -- re-fit the keys of the two games that seed RND from TIMER.

"Higher or lower" (chapter on random numbers) and "Hangman" pick their
secret from RND(-TIMER), and TIMER at RUN depends on how long the ROM takes
to read the program in -- so any change to the ROM's speed can change the
secret, and the keys printed in the book then play a different game.  This
plays each game against the ROM as build_book.py would and writes keys that
win it: a binary search for the number, and letters in frequency order up to
the move that ends Hangman (a key typed after the end would land on OK).
Run it, then build_book.py, after changing the ROM."""
import re, build_book as b

def listing(path, name):
    src = open(path).read()
    m = re.search(r'<listing name="%s"([^>]*)>(.*?)</listing>' % name, src, re.S)
    return src, m

# --- Higher or lower ------------------------------------------------------------
p = 'chapters/03_data.html'
src, m = listing(p, 'guess')
lines = m[2].strip('\n').split('\n')
lo, hi, keys, guesses = 1, 100, '', []
while True:
    g = (lo + hi) // 2
    guesses.append(g)
    keys += '\\w%d\\r' % g
    scr, tr = b.run_basic(lines, keys, 30, False, 'guess')
    said = [l for l in tr.split('\r') if l in ('LOWER!', 'HIGHER!') or l.startswith('GOT IT')]
    if said and said[-1].startswith('GOT IT'):
        break
    if said and said[-1] == 'HIGHER!':
        lo = g + 1
    else:
        hi = g - 1
src = re.sub(r'(<listing name="guess"[^>]*keys=")[^"]*"', lambda x: x[1] + keys + '"', src)
src = re.sub(r'Halving the gap each time &mdash; [0-9, then]+ &mdash;',
             'Halving the gap each time &mdash; %d, then %d, then %d &mdash;' % tuple(guesses[:3]), src)
open(p, 'w').write(src)
print('guess:', guesses)

# --- Hangman ------------------------------------------------------------------------
p = 'chapters/07_bigger.html'
src, m = listing(p, 'hangman')
lines = m[2].strip('\n').split('\n')
letters = 'EAROTISNPCMULDGHKBYJVWFXZQ'
scr, tr = b.run_basic(lines, ''.join('\\w\\w%s\\r' % c for c in letters), 20, False, 'hangman')
used, end = 0, None
for l in tr.split('\r'):
    if l.startswith('A LETTER? '):
        used += 1
    if l.startswith(('YOU GOT IT', 'HANGED')):
        end = l
        break
keys = ''.join('\\w\\w%s\\r' % c for c in letters[:used])
src = re.sub(r'(<listing name="hangman"[^>]*keys=")[^"]*"', lambda x: x[1] + keys + '"', src)
open(p, 'w').write(src)
print('hangman:', used, 'letters,', end)
