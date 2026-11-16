# NANO LEDGER for the Tang09

Income and spending, kept on the Tang09: every transaction in a megabyte of
its SDRAM, the screen in 16 colours over a 256-colour bitmap, charts of where
the money goes and a forecast of where it is going, and the ledger kept on
the SD card, one file a year.

```
/> LEDGER                  the ledger in /LEDGER
/> LEDGER /HOME/MONEY      or in a folder of your own (made when it first saves)
```

It is the CoCo Nano's NANO LEDGER (the original is in [`coco/`](coco/)),
moved to the Tang09 and made to use it:

* **Colour charts.** The charts are drawn by the blitter on a 640 x 360
  bitmap behind the text: income green, spending red, budgets amber.
  Spending by category gives each category its own colour, with a bar
  across the top that splits the whole month (or year) between them.
  The budget bars on the summary turn amber near the budget and red past it.
* **The whole screen.** The 51-column page fills the 1280 x 720 screen:
  big, clear 16 x 16 letters, the title and key bars right across it.
* **Colour in the figures.** Every signed amount (the register, net,
  budget left) is green when it is up and red when it is down.
* **Saving to the SD card**, safely: each file is written whole under a new
  name, then put in place of the old one (`OS_RENAME`), so a save that is
  cut short leaves the old copy, or the new one, never half of either. A
  new ledger makes its folder (and any above it) the first time it saves.
* **A pie chart** (report 6) of where the money goes.
* **Export (X):** every transaction to `LEDGER.CSV` for a spreadsheet.
* **Backup (B)** to a folder on the card, and restore from it.
* **Your CoCo ledger comes with you**: the files are the same, byte for
  byte. `import_dsk.py` copies them out of the CoCo disk images.
* **8 MHz.** It runs the 6809 at 8.1 MHz (and puts the speed back on Q).

![The summary](screens/summary.png)

## Getting it onto the card

```bash
make ledger                 # build/LEDGER.BIN (make card puts it in build/card/BIN)
```

Copy `LEDGER.BIN` to `/BIN` on the card, and type `LEDGER` anywhere. To bring
a ledger over from the CoCo Nano:

```bash
python3 apps/finance/import_dsk.py LEDGER.DSK /run/media/$USER/CARD/LEDGER
```

(more than one disk image if the ledger was spread over drives). To try it
first with two years of a made-up household, in the emulator:

```bash
python3 apps/finance/build.py --demo      # build/card: /BIN/LEDGER.BIN and /LEDGER
emu/build/tang09emu-sdl --window --card apps/finance/build/card
```

## Day to day

The program asks for the date when it starts (the Tang09 has no clock): Enter
keeps the last one, the arrows move it a day at a time (Up or Right on, Down or Left back, into the next or last month as they come), or type `11/9`, `11/9/26` or just the day. Then the
**summary**: this month, the year so far and an average month; income and
spending for the last twelve months as bars; this month's biggest spending
against its budgets; and the recurring payments due by the work date and not
entered yet.

| Key | |
|---|---|
| **A** | add transactions |
| **L** | the register: everything, newest first |
| **F** | find: a search, then the register of what it finds |
| **R** | reports and charts |
| **C** | categories and their monthly budgets |
| **P** | payees |
| **M** | enter this month's recurring payments due by the work date and not entered yet |
| **D** | the date |
| **S** | save (coming back to the summary saves any changes by itself, too: the summary comes up at once and is saved underneath it, with no key to press) |
| **B** | backup and restore |
| **X** | export everything to `LEDGER.CSV` |
| **Q** | quit to TangOS (offers to save first) |

Everywhere: **Esc** goes back (or cancels), **Enter** takes what is shown,
the arrows move, **Backspace** rubs out, **Home** (or **Delete**) clears a
field, **Page Up / Page Down** turn a page.

### Adding: as little typing as there can be

![Adding](screens/add.png)

The date stays from one entry to the next; the arrows move it a day (**Up** or **Right** on, **Down** or **Left** back, across the ends of months and years; **+** and **-** too).
Type the first letters of a payee: those that match come up underneath,
the most used first, with their usual category and last amount. **ENTER**
takes the top one (or **UP/DOWN** chooses another) and goes straight to
the amount, already filled in. So a regular bill is a few letters and
ENTER twice; typing a figure replaces the amount.

A new payee asks for its category once (**<** **>**, or the first letters
of its name: `gro` finds Groceries; one letter again and again steps through
those starting with it)
and remembers it. Names are kept as typed. Nothing is
stored without a date, a payee, a category and an amount, and an entry
that matches one already there (the same day, payee and amount) is asked
about.

A **-** in front of an amount turns it round: on a spending category it is a
refund, money back that comes off the category's spending (and shows as **+**
in the register); on an income category it is income given back. It is kept
as a flag in the top bit of the entry's category byte (`R_NEG`), so the
amount is still up to 167,772.15 either way, and every sum, the search's
totals and the reports take it off rather than adding it. A refund leaves the
payee's last amount and day as they were.

Mark payees that come again (rent, salary, subscriptions) with **R** in the
payee list: monthly, weekly, every two weeks or yearly. Monthly ones are due
on their usual day in each month without an entry for them; weekly and
fortnightly ones 7 or 14 days after their last entry; yearly ones on their
last entry's month and day. The payee list shows when each comes: `Mon. 1`
for a monthly one on the 1st, and for a weekly or fortnightly one the day of
the month it is next due -- `Wk. 13`, `2wk 21` -- counted on from its last
entry across the ends of months (and February's 28 or 29 days). It moves on
to the next one only once that payment is entered, so one that is late
keeps showing its day, and the summary keeps reminding you of it. The last
entry is found from the transactions themselves whenever they change, so
changing an entry's date or deleting one moves it back as well as on. The summary reminds
you of those due in the work month up to the work date, and **M** there enters
them all at once, on their days. One due later in the month waits for its day;
one the payee already has an entry for on that day (or that month, for a
monthly one; refunds do not count) is never entered twice. `recur.asm` has the rules once, for the reminder, M and the
forecast.

### The register and finding

![The register](screens/register.png)

**UP/DOWN** move, **Page Up/Page Down** a page, **Home** to the top.
**E** (or ENTER) changes the entry lit, **D** deletes it, **C** copies it
dated today (the quick way to repeat one), **A** adds. **S** sorts:
newest first, oldest first, biggest first, smallest first, by payee, by
category. Each order is stable, so entries with the same amount, payee or
category stay in date order. The bottom line totals what is listed: its
income, spending and net.

![Find](screens/find.png)

**F** searches by any of: text anywhere in the payee's name, a category,
spending or income only, a range of dates and a range of amounts. In the
date fields **T** fills in this month, **L** last month, **Y** this year,
**P** last year and **A** any date.

### Backup and restore

![Backup](screens/backup.png)

**B** on the summary copies the whole ledger into the folder `BACKUP` in
the ledger's own (`/LEDGER/BACKUP`), and **R** on the same screen brings it
back into memory, for **S** to save as the ledger (a restore is never saved
by itself on the way back to the summary, so leaving without saving undoes
it). The backup's `FINBAK.DAT` says when it was made and how much it holds;
it is deleted before a backup starts and written after everything else, so
a backup that stopped part way is never taken for one.

### Export

**X** writes `LEDGER.CSV` in the ledger's folder, every transaction, oldest
first, for a spreadsheet:

```
Date,Payee,Category,Amount
2026-11-09,"Luigi Pizza","Dining Out",-68.49
```

Income is positive and spending negative; a refund the other way round.

## Reports

| | |
|---|---|
| **1** | Income and spending month by month through a year, as bars: the year's totals, a month on average, the best and worst months, and the change from the year before. **<** **>** change the year. |
| **2** | Spending (or, with **I**, income) by category for a month or (**Y**) a whole year: bars biggest first, each with its share; in a month's spending a mark shows each budget. |
| **3** | The forecast: the twelve months from the work month, from the recurring payments (the work month: what is entered plus what is still due), as bars with the year ahead's totals, the running total at the end and its lowest point. **T** a table with the running total month by month, **U** what is due from the 1st of the month to 30 days on, by date. |
| **4** | Year by year: bars, then each year's income, spending, net, the share saved, and the change in spending from the year before. |
| **5** | The budgets: each category's budget, this month, what is left, and the year so far. |
| **6** | Where the money goes: a month's (or, with **Y**, a year's) spending as a pie chart, the nine biggest categories each a slice in its colour and the rest as Other, with a key of their amounts and shares. **<** **>** another month or year. |


![Where the money goes](screens/pie.png)
![Spending by category](screens/categories_report.png)
![The forecast](screens/forecast.png)

## The data

Up to 60,000 transactions, 2,048 payees and 64 categories. A transaction
is 8 bytes (the date, the category with a bit for a refund, the amount in
cents up to 167,772.15, the payee). In the extended memory (here 1 MB of the Tang09's SDRAM) they are one array in date order, so a
month or a year is a binary search and one pass along it, and every figure
on the screen is summed from the transactions as it is drawn.

The ledger is several files in its folder:

| | |
|---|---|
| `FINCAT.DAT` | the categories, their budgets and the date |
| `FINPAY.DAT` | the payees |
| `FIN2024.DAT`, `FIN2025.DAT` ... | one year's transactions each |
| `BACKUP/` | the backup (B) |
| `LEDGER.CSV` | the export (X) |

Each begins with a 16-byte header, and the year files carry a checksum,
checked as they are read. **S** writes only what has changed: adding to
this year rewrites `FIN2026.DAT` and nothing else.

## How it runs

The program is the CoCo Nano's, with the parts that were the CoCo's put
back on the Tang09:

| | |
|---|---|
| `video.asm` | **new.** The 51 x 24 page on TangOS's 80-column text (each row of it on every other row of the screen's 45, so it fills the screen) in colour, and the charts as rectangles the blitter fills in a 640 x 360 bitmap behind the text (whose background is see-through). A dot of the old 256 x 192 grid is 1.6 bitmap dots across and 2 down, so the charts line up with the text as before; the labels under them are drawn into the bitmap, in the program's own 4 x 7 letters, so they can sit between the text's columns. |
| `keys.asm` | TangOS's key queue (it repeats keys itself), turned into the program's codes; the field editor as it was. |
| `xmem.asm` | The CoCo Nano's byte port into its extended memory, kept as the program used it (an address, then bytes stepping on), now 1 MB of SDRAM seen through MMU slot 5. |
| `disk.asm` | **new.** The files through TangOS (`OS_FOPEN`, `OS_FCREATE`, `OS_FWRITE`, `OS_FDELETE`, `OS_RENAME`, `OS_MKDIR`). |
| `backup.asm` | B: the backup folder. |
| `export.asm` | **new.** X: the CSV file. |
| `pie.asm` | **new.** Report 6: the pie, drawn a bitmap line at a time; where each slice's edge crosses a line is its height times the tangent of the edge's angle (a table build.py makes), so the blitter fills a few runs a line. |
| `fin.asm`, `entry.asm`, `list.asm`, `cats.asm`, `report.asm`, `recur.asm`, `num.asm` | the ledger itself, as on the CoCo (with the colours added to the charts and figures). |
| `build.py` | the build (`tools/as09.py --case`: it takes the lwasm sources as they are), the 4 x 7 font, `--demo` |
| `test_ledger.py` | the program run in the emulator and checked |
| `import_dsk.py` | a ledger from CoCo disk images |

Memory: the program and its variables are `$0700-$91xx`, its stack
`$0100-$04FF`, and `$A000-$BFFF` is the window onto the SDRAM. The
transactions, payees and sort buffers are at `$400000` (pages 512-639), the
bitmap is frame buffer 0 (`$100000`).

```bash
python3 apps/finance/test_ledger.py     # or: make ledger-test
```

The tests run it in `emu/build/tang09emu` on a copy of the demo card and
check the summary's figures against the same sums done in Python, adding
and deleting (the year file's header, order and checksum, the other years
untouched, nothing left half-written), reading it back, backup and restore,
the export's rows and total, a new ledger in a folder of its own, and
`fsck.fat` on the card after every run.
