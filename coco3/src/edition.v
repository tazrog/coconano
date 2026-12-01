// Both editions: listed first in build.tcl (and so in build_6309.tcl, which
// the Makefile makes from it), so every file after it is compiled with these
// defined.  The 6309 edition's own are in src/edition_6309.v.
//   (NO_RSETS, ROM sets, is gone: on 2026-11-30 the menu's whole ROM SETS /
//   CUSTOM ROMS page went from both editions, and /CUSTOM is not read.)
//   NO_RENAME     renaming files from the menu (R in DISKS, TAPES ...).
//                 Taken out of the standard edition too (2026-11-27), for
//                 the room keeping the disks across HARD RESET and a power
//                 cycle needed; a file can still be renamed on a PC, or on a
//                 disk with BASIC's RENAME.
`define NO_RENAME
