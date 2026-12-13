// The FujiNet Fast edition: listed in build_fujifast.tcl after src/edition.v
// (build_fujifast.tcl is made from build.tcl by the Makefile: make fujifast),
// so every file after it is compiled with these defined.  The standard
// edition is unchanged.  See docs/fujinet.md at the top of the repository
// ("FujiNet Fast").
//   BECKER      a Becker port at $FF41-$FF42 on a 1,000,000-baud UART
//               (src/io/becker_uart.v), for an ESP32-DevKitC running FujiNet
//               built for it (esp32/fujinet-fast)
//   FUJI_PINS   the UART on the FujiNet edition's two header pins: FPGA pin
//               71 (pad 38) out, pin 72 (pad 37) in, inverted as there
// The bit-banger and the virtual printer are as on the standard edition.
`define BECKER
`define FUJI_PINS
