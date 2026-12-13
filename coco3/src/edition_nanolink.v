// The NanoLink edition: listed in build_nanolink.tcl after src/edition.v
// (build_nanolink.tcl is made from build.tcl by the Makefile: make nanolink),
// so every file after it is compiled with these defined.  The standard
// edition is unchanged.  See docs/nanolink.md at the top of the repository.
//   NANOLINK    a Becker port at $FF41-$FF42 on a 1,000,000-baud UART
//               (src/io/becker_uart.v), for an ESP32-DevKitC running the
//               NanoLink bridge (esp32/nanolink), which carries DriveWire
//               over WiFi to a DriveWire server on a PC
//   FUJI_PINS   the UART on the FujiNet edition's two header pins: FPGA pin
//               71 (pad 38) out, pin 72 (pad 37) in, inverted as there
// The bit-banger and the virtual printer are as on the standard edition.
`define NANOLINK
`define FUJI_PINS
