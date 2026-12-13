// The NanoLink edition: listed in build_nanolink.tcl after src/edition.v
// (build_nanolink.tcl is made from build.tcl by the Makefile: make
// nanolink), so every file after it is compiled with these defined.  The
// standard edition is unchanged.  See docs/nanolink.md at the top of the
// repository.
//   NANOLINK   a Becker port at $FF41-$FF42 on a 1,000,000-baud UART on two
//              header pins (FPGA 71 out, 72 in), for an ESP32-DevKitC
//              running the NanoLink bridge to a DriveWire server on a PC
//   FUJI_PINS  the two pins, as the FujiNet edition has them
// The virtual printer stays: the bit-banger is not on the pins here.
`define NANOLINK
`define FUJI_PINS
