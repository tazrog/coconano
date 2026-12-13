// The FujiNet Fast edition: listed in build_fujifast.tcl after src/edition.v
// (build_fujifast.tcl is made from build.tcl by the Makefile: make
// fujifast), so every file after it is compiled with these defined.  The
// standard edition is unchanged.  See docs/fujinet.md at the top of the
// repository ("FujiNet Fast").
//   BECKER     a Becker port at $FF41-$FF42 on a 1,000,000-baud UART on two
//              header pins (FPGA 71 out, 72 in), for an ESP32-DevKitC
//              running FujiNet built for it (esp32/fujinet-fast)
//   FUJI_PINS  the two pins, as the FujiNet edition has them
// The virtual printer stays: the bit-banger is not on the pins here.
`define BECKER
`define FUJI_PINS
