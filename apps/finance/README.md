# NANO LEDGER

Income and spending for the CoCo Nano: every transaction kept in the
board's extended memory (up to 65,535 of them), a 51-column screen drawn on the
256×192 graphics mode, charts of where the money goes and a forecast of
where it is going, and the ledger kept on disk one file a year.

```
RUN"LEDGER"
```

It needs a CoCo Nano (the extended memory at `$FF50`) with Disk Extended
Color BASIC or COCO NANO BASIC. The screen is PMODE 4 in two colours, green on
black (colour set 0), which no artifact colouring touches, whatever the
Nano's ARTIFACT COLOR setting.

![The summary](screens/summary.png)

The same disk holds a **CoCo 3 edition** in 16 colours, for a real CoCo 3
with 512K as well as the CoCo 3 Nano. `RUN"LEDGER"` starts whichever one
the machine is, and both keep the same ledger files, so one disk goes
between a CoCo 2 Nano and a CoCo 3 and the ledger on it is the same on
either (see [On a CoCo 3](#on-a-coco-3)).

![The summary on a CoCo 3](screens/summary3.png)

The full owner's manual, every screen and key with pictures from the program
itself on both machines, is [`NANO_LEDGER_Manual.pdf`](NANO_LEDGER_Manual.pdf). Its source is
`manual/ledger_manual.html`; `manual/make_manual.sh` takes the pictures afresh
(`manual/shots.py`, then `manual/shots.py --coco3` for the CoCo 3 edition's:
every screen in the manual is shown from both) and prints it with headless
Chromium.

## Day to day

The program asks for the date when it starts (the CoCo has no clock): ENTER
keeps the last one, **RIGHT** and **LEFT** move it a day on or back (across
month ends by each month's own length and February's in a leap year),
**UP** and **DOWN** a month on or back (the same day, or the month's last if it
is shorter: January 31st up is February 28th), or type `11/9`, `11/9/26` or just the day. Then the
**summary**: this month, the year so far and an average month; income and
spending for the last twelve months as bars; this month's biggest spending
against its budgets; and the recurring payments due by the work date and not entered yet.

| Key | |
|---|---|
| **A** | add transactions |
| **L** | the register: everything, newest first |
| **F** | find: a search, then the register of what it finds |
| **R** | reports and charts |
| **C** | categories and their monthly budgets |
| **P** | payees |
| **M** | enter the recurring payments due by the work date and not entered yet (from earlier months too), one at a time (**I**) or all at once (**Y**), as they were last time (or with an amount changed); **D** takes one off without entering it |
| **D** | change the work date, at any time (the summary's second line, `Today is Fri Nov 20, 2026.`, says so) |
| **S** | save (coming back to the summary saves any changes by itself, too) |
| **Q** | quit to BASIC (offers to save first) |

### Adding: as little typing as there can be

![Adding](screens/add.png)

The date stays from one entry to the next; **RIGHT**/**LEFT** (or **+** and
**-**) move it a day, **UP**/**DOWN** a month. **LEFT** is also the CoCo's rub-out key (a PC's Backspace and
Left arrive as the same key), so it steps the day only while the field holds
a whole date; once a date is being typed it rubs out.
Type the first letters of a payee: those that match come up underneath,
the most used first, with their usual category and last amount. **ENTER**
takes the top one (or **UP/DOWN** chooses another) and goes straight to
the amount, already filled in. So a regular bill is a few letters and
ENTER twice; typing a figure replaces the amount.

A new payee asks for its category once (**<** **>**, or the first letters
of its name: `gro` finds Groceries; one letter again and again steps through
those starting with it)
and remembers it. Names are kept as typed, as on a PC: a key alone gives a
small letter, **SHIFT** a capital, and **SHIFT-0** is a capitals lock (the
PC's Caps Lock never reaches the CoCo; `CAPS` shows in the title bar while it
is on). Nothing is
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
payee list. It asks how it repeats (**LEFT**/**RIGHT**, or **R** again:
monthly, weekly, every two weeks, yearly or not at all) and then the date the
next payment is due, offered as things stand and stepped with the arrows like
any date. Monthly ones are due on that day of the month in every month;
weekly and fortnightly ones on it and every 7 or 14 days after; yearly ones
on its month and day. A date counts as entered by an entry for the payee in
its month (monthly, yearly), within 3 days of it (weekly) or 7 before and 6
after (fortnightly); refunds do not count. A date not entered stays due --
into the next month, and the next session -- until it is entered or taken
off the list: each payee keeps `P_THRU` (bytes 30-31), the date every date
it was due on or before is settled, and in `P_FLAG` bits 7-3 (`RP_SKIP`)
the next five dates after it taken off without an entry. A ledger from
before has `P_THRU` set at the start (`thruinit`) to the last date before
the work month, so nothing older comes back. The payee list shows the day
each is next due, the earliest not settled (`Mon. 14`, `Wk. 21`, `2wk
10`). The summary reminds you of those due by the work date, and **M**
there lists them: **UP/DOWN** light one, **ENTER** (or **E**) changes its
amount for this time (a bill that came in different), **I** enters just the
lit one (it leaves the list; the rest stay), **D** takes the lit one off for
good without an entry (once asked), and **Y** enters them all at once, on
their days. An amount changed becomes the payee's usual one, as an entry
typed in does. Report 5 shows what is due in the next 30 days, and what is
overdue. One due later waits for its day; one the payee already has an
entry for on that day is never entered twice. `recur.asm` and `due.asm`
have the rules once, for the reminder, M, report 5 and the forecast.

### The register and finding

![The register](screens/register.png)

**UP/DOWN** move, **SHIFT-UP/DOWN** a page, **CLEAR** to the top.
**E** (or ENTER) changes the entry lit, **D** deletes it, **C** copies it
dated today (the quick way to repeat one), **A** adds, **P** prints
(see [Printing](#printing)). **S** sorts:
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

**B** on the summary copies the whole ledger to the disk in another drive
(put one in drive 1 from the Nano's menu: F2 (DISKS), DRIVE 1, then a disk
or NEW BLANK DISK), and **R** on the same screen brings a backup back into
memory, for **S** to save as the ledger (a restore is never saved
by itself on the way back to the summary, so leaving without saving undoes it). A backup disk carries
`FINBAK.DAT`, written before anything else, and the program never reads a
disk with that file as part of the ledger, so a backup can stay in drive 1
for good. The backup is made by `saveall` itself in a backup mode (every
file, to that drive only), and a restore by the loader pointed at the
backup's drive (`backup.asm`).

With the **FujiNet Fast** firmware the backup can also go to a FujiNet:
**UP** on the backup screen goes over to the FujiNet's drives **#0-#3**
(DriveWire's drives 0-3), and **DOWN** goes back to the machine's drives
0-3. LEFT and RIGHT go round the four, and a digit 0-3 picks one of the
kind shown. Choose the slot the backup disk is in, not the one the ledger
was loaded from: a disk with the ledger's own files on it is never
written over by a backup. They are reached
through the Becker port at `$FF41-$FF42` (`dwio.asm`). Mount a disk there with
write access in FujiNet's CONFIG or web page first. A backup there is the
same files as on a disk in drive 1, and restores the same way.

The ledger itself can live on a FujiNet disk too. With the Becker port,
the program looks through FujiNet's drives #0-#3 after drives 0-3 for its
files (`scanall`), reads them from wherever they are, and saves each back
to the drive it came from; new files go to the drive with FINCAT. So
`ledger.dsk` mounted with write access in a FujiNet slot, the program and
the ledger on one disk, works as it does in drive 0. A file on both is
taken from drives 0-3, which are looked at first. If FujiNet does not
answer at all, the rest of its drives are not asked, so a missing FujiNet
costs one wait of a few seconds.

### Printing

**P** prints. On a report it prints the report as the screen shows it, as
text (the title line, then every line but the key bar: the words and
figures, not a chart's bars). A list that pages with UP/DOWN (report 7's
payees, report 5's recurring payments, the forecast's upcoming page) prints
whole: every page, not only the one shown, with the totals at the end. In
the register **P** asks: **P** this page,
or **A** every entry in the list, in the order and through the search shown,
with the totals at the end. While it prints, BREAK stops it.

It goes out as Color BASIC's printer routine sends, so `print.asm` calls
nothing in the ROMs: a bit at a time on PIA1 PA1 (`$FF20` bit 1), waiting
while PIA1 PB0 (`$FF22` bit 0) says the printer is BUSY, at BASIC's own rate
(`LPTBTD`, `$95`: 88 for 600 baud, or what `POKE 150` made it; twice the
count on a CoCo 3, at 1.79 MHz). A real serial printer prints it, and the
CoCo Nano's `printer_rx` catches it into `/PRINTS` on the SD card (the
CoCo 3's `/PRINTS3`) like
anything BASIC prints. BREAK is looked for before each character, so a
printer that is not there (BUSY for ever) cannot hang the program. The tests
read it back through cocomini's `-l` serial printer.

## On a CoCo 3

`LEDGER.BAS` looks at the machine (a CoCo 3's reset vector is `$8C1B`) and
on a CoCo 3 runs `LEDGER3.BAS` instead, which loads the CoCo 3 edition.
It is the same program -- every screen, key, report and file -- assembled
for the CoCo 3's own hardware:

- **The screen** is the GIME's 256×192 in 16 colours, every character and
  dot where it is on the Nano's PMODE 4, so nothing moves. White text on
  black, the title and key bars blue, headings yellow; in the charts income
  green and spending orange, each category its own colour in the category
  report, and a budget bar green, yellow from 90% and orange past it. The
  colours are the RGB palette, as a CoCo 3 RGB monitor (CM-8) and the Nano
  show them; on a composite TV they come out differently.
- **The memory**: on a CoCo 3 Nano, the Nano's port (4 MB), the same as
  on the CoCo 2 Nano: up to **65,535 transactions**. On a real CoCo 3, its
  512K through the MMU: up to **17,408** (a 35-track disk holds about
  19,000). The same 2,048 payees and 64 categories either way. A 128K
  CoCo 3 without the port is told it needs 512K.
- **The disk drives** can be real ones: it waits for the motor to come up
  to speed, keeps track of each drive's head for itself (one controller,
  up to four drives), lets the head settle after it moves, precompensates
  writes past track 21 as Disk BASIC does, and answers the NMI a real
  controller gives at the end of each command. It runs with the CPU at
  1.79 MHz, which a real drive needs for the bytes polled one at a time.

A ledger made on either machine reads on the other, with one limit: one
of more than 17,408 transactions (all years together) is too big for a
real CoCo 3, which says a file could not be read in full. Quitting
puts the MMU back and starts BASIC afresh, as on the Nano.

![Spending by category on a CoCo 3](screens/categories_report3.png)
![The budgets on a CoCo 3](screens/budgets3.png)

## Putting a new version on your disk

```bash
python3 build.py
python3 update_disk.py --dry-run /run/media/$USER/COCO2   # what it would do
python3 update_disk.py /run/media/$USER/COCO2
```

Given a folder (the whole card, or one folder on it), it looks at every
`.DSK` under it and updates only the images that already hold the program
(`LEDGER.BIN`): their program files are replaced (and the CoCo 3
edition's added to a disk from before it) and every other file in them
(the ledger) is checked byte for byte before the image is written. A disk
too full for both editions (about 70K) is left as it is and said so: copy
its `FIN*.DAT` files to a fresh copy of `LEDGER.DSK`.
Backup disks (`FINBAK.DAT`), new blank disks and other programs' disks are
never written. Each updated image is first copied to a new
`NAME.DSK.<date-time>.bak`, never over an earlier one. Nothing is deleted,
and every file under the folder is fingerprinted before and after: if any
were gone or changed (other than the images updated), it says which and
fails. A single `.DSK` can be given instead of a folder.

## Reports

| | |
|---|---|
| **1** | Income and spending month by month through a year, as bars: the year's totals, a month on average, the best and worst months, and the change from the year before. **<** **>** change the year. |
| **2** | Spending (or, with **I**, income) by category for a month or (**Y**) a whole year: bars biggest first, each with its share; in a month's spending a mark shows each budget. |
| **3** | The forecast: the twelve months from the work month, from the recurring payments (the work month: what is entered plus what is still due), as bars with the year ahead's totals, the running total at the end and its lowest point. **T** a table with the running total month by month, **U** what is due from the 1st of the month to 30 days on, by date. |
| **4** | The budgets: each category's budget, this month, what is left, and the year so far. |
| **5** | Recurring payments: what is due from the work date to 30 days on and not entered yet, by date with the full date (`12/01/26`), payee, category and amount, and their totals; one due earlier (this month or before) and still not entered is marked `*`. **A** every recurring payee by when it is next due, with how it repeats; **D** back to what is due. **C** a month as a calendar: each day with how many are due on it and not entered, the work date in `[ ]`; **LEFT**/**RIGHT** a day, **UP**/**DOWN** a week, **<** **>** a month, and the lit day's payments listed under it. |
| **6** | Trends: a month (**<** **>** another) against last month and the usual month, the average of the twelve before it (or as many as the ledger has): income, spending, net and the share saved, with the change from the usual month; the year so far and where it is on pace to end; and the spending categories furthest from their usual month, either way, biggest first. The work month is marked as so far (`Nov 1-20`). |
| **7** | By payee: how much went to each payee in a month, (**Y**) a year or (**A**) all time, the biggest first, each with its usual category and its share, and the total; refunds come off. **I** income instead (who paid you), **UP/DOWN** a page of 18. |

![Spending by category](screens/categories_report.png)
![The forecast](screens/forecast.png)

## The data

Up to 65,535 transactions (17,408 on a real CoCo 3; 60,000 on Nano
firmware from before 13 December 2026, which had 1 MB of extended memory),
2,048 payees and 64 categories. Lists of any length are sorted: the sort's
two buffers, 512K each, sit above the first megabyte (with 1 MB they are
128K each, and a list of more than 26,000 is shown by date). The payees
stay at 2,048 because their file must fit on one disk with room to spare. A transaction
is 8 bytes (the date, the category with a bit for a refund, the amount in
cents up to 167,772.15, the payee). In the extended memory they are one array in date order, so a
month or a year is a binary search and one pass along it, and every figure
on the screen is summed from the transactions as it is drawn.

On disk the ledger is several files:

| | |
|---|---|
| `FINCAT.DAT` | the categories, their budgets and the date |
| `FINPAY.DAT` | the payees |
| `FIN2024.DAT`, `FIN2025.DAT` ... | one year's transactions each |

Each begins with a 16-byte header, and the year files carry a checksum,
checked as they are read. **S** writes only what has changed: adding to
this year rewrites `FIN2026.DAT` and nothing else. Files may be on any of
drives 0 to 3, and are found wherever they are. A new year goes on the
drive the categories are on, and a year that no longer fits its disk moves
to another drive with room (and leaves the first). A year is about 12 KB
for 1,500 transactions, so a disk holds about ten years, and four full
drives hold just about the 65,535 the program takes.

A file is written into granules that are free on the disk, then the FAT,
then the directory entry. If writing fails part way, the old copy is still
there as it was. The files are ordinary RS-DOS files (`DIR` lists them,
`COPY` and `BACKUP` copy them) and Disk BASIC and COCO NANO BASIC can both read
them.

## How it runs

The program takes the machine to itself: interrupts off, the SAM in all-RAM
mode, its own keyboard scan (with keys typed during a long job kept), its
own floppy driver (the WD1793 polled, as COCO NANO BASIC does it). It calls no
ROM, which is why it behaves the same under either DOS. `LEDGER.BAS` loads
`LEDGERH.BIN`, whose few bytes at `$7F00` move it to `$8000` under the
ROMs, then `LEDGER.BIN` at `$2A00`. (`LEDGERH.BIN` is everything from `$8000`: up to `$BFEF`, then `backup.asm` and `payrep.asm`
from `$C000` past the vectors' 16 bytes, with the variables straight after
it.) Quitting starts BASIC afresh: Disk
BASIC keeps its own copy of each FAT, and must not use one from before.
The variables run past `$E000`, where the board keeps the top half of a
16 KB cartridge such as FujiDOS in RAM, so at the start the ledger copies
`$E000-$FEFF` to its extended memory (`hisave`, bank `XB_SCR` from `$8000`)
and puts it back when you quit (`hirest`): the cartridge is whole again
when BASIC starts.

The CoCo 3 edition is the same source assembled with `COCO3` defined
(`build.py` does both). The port's reads and writes are macros (`XRDA`,
`XWRA`... in `defs.asm`) that are the port on the Nano and calls into
`xmem3.asm` on the CoCo 3: on a CoCo 3 Nano the port itself (`xmtest`
finds it by reading alone, and makes those routines jump to the port's
own), on a real CoCo 3 a copy of the port that keeps its 20-bit addresses and maps
each 8K block through a window at `$2000-$3FFF`; `video3.asm` is the
screen; the colours are set where something is coloured (`SETGC`, `SETTF`,
`SETCAT`, nothing on the Nano). The program runs from `$4000` to `$FDFF`:
`$4000-$7FFF` where BASIC loads it, and `$8000` up in physical blocks
`$30-$33` of its own, which `LEDGER3.BAS` fills a block at a time (`POKE
&HFFA2` and a `LOADM` of `LEDG3A`, `LEDG3B`...) without disturbing BASIC, in
`$3C-$3F`, until the program starts.

| | |
|---|---|
| `fin.asm` | start-up, the summary, the screen's frame, categories' order |
| `print.asm` | the printer: a screen, or the whole register, as text, sent as BASIC sends it |
| `prall.asm` | the printer's part below `$8000`: a report that pages printed whole |
| `recur.asm` | recurring payees: when each is due (monthly, weekly, every two weeks, yearly); M, entering those due |
| `due.asm` | a recurring payee's next date, whether it is entered, `P_THRU` moved on, one taken off M's list (below `$8000` for room) |
| `video.asm` | 51×24 text (5-dot cells, so a letter can straddle two bytes) on PMODE 4, labels placed by the dot, inverse bars, boxes, patterns, lines |
| `video3.asm` | the same on the CoCo 3's 256×192 in 16 colours |
| `keys.asm` | the keyboard, its type-ahead, the field editor |
| `num.asm` | 32-bit money, its formats (`1,234.56`, `4.5k`), dates |
| `xmem.asm` | transactions and payees in the extended memory; sums |
| `xmem3.asm` | the CoCo 3's 512K through the MMU, as the port |
| `disk.asm` | RS-DOS files read and written through the controller |
| `entry.asm` | adding and changing |
| `list.asm` | the register: the search, a radix sort in the extended memory |
| `cats.asm` | categories and payees |
| `report.asm` | the charts and tables |
| `payrep.asm` | report 7: each payee's total for a month, a year or all time, ranked by the register's sort |
| `backup.asm` | B: backing up to another drive, and restoring |
| `build.py` | the font, the build, the disks; `--demo` adds two years of a made-up household (`LEDGDEMO.DSK`) |
| `harness.py`, `test_ledger.py` | the program run in `cocomini` and checked |

```bash
python3 build.py --demo     # LEDGER.DSK, LEDGDEMO.DSK
python3 test_ledger.py      # everything (-q: not the ten-year test)
LEDGER_COCO3=1 python3 test_ledger.py      # the same on the CoCo 3 edition
```

With `LEDGER_COCO3=1` the same tests run the CoCo 3 edition, in cocomini's
`-3` mode (the GIME's 512K, MMU and 16-colour screen). It has also been run
in XRoar as a CoCo 3 (and a 6309 one) with Tandy's ROMs and Disk BASIC 2.1:
there the floppy controller has a real drive's timing and NMI.

The tests run it in `nanobasic/tools/cocomini` with the Nano's extended memory,
under Microsoft's Disk BASIC and under COCO NANO BASIC. They check what it shows
and what it writes against the same arithmetic done in Python: the
summary, the reports' totals, a search, each sort order (every entry
once, in order, stable), editing, saving and reading back byte for byte,
and ten years (16,774 transactions) on two drives with the first one full.
