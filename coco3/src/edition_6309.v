// The 6309 edition: listed first in build_6309.tcl, so every file after it
// is compiled with these defined.  CPU6309 puts the HD6309 (src/cpu/
// cpu6309e.v) in place of the 6809.  The rest make room for it, and leave
// these out of this edition only:
//   NO_TAPE       the cassette: player, recorder, sd_store's tape handling
//   NO_XMEM       the CoCo 2 Nano's extended memory port at $FF50
//   NO_RENAME     renaming files from the menu
//   NO_RSETS      ROM sets (the card's /ROMS is always the machine)
`define CPU6309
`define NO_TAPE
`define NO_XMEM
`define NO_RENAME
`define NO_RSETS
