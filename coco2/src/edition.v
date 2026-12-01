// Every edition: listed first in build.tcl and build_monitor.tcl, so every
// file after it is compiled with these defined.
//   NO_RENAME     renaming files from the menu (R in DISKS, TAPES ...).
//                 Taken out (2026-11-27) for the room keeping the disks and
//                 the tape across a power cycle needed, as on the CoCo 3; a
//                 file can still be renamed on a PC, or on a disk with
//                 BASIC's RENAME.  (A used BLANKn tape still becomes TAPEnn:
//                 that is not the menu's rename.)
`define NO_RENAME
