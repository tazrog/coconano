// The FujiNet edition: listed in build_fujinet.tcl after src/edition.v
// (build_fujinet.tcl is made from build.tcl by the Makefile: make fujinet),
// so every file after it is compiled with these defined.  The standard
// edition is unchanged.  See docs/fujinet.md at the top of the repository.
//   FUJINET     the CoCo's bit-banger serial port on two header pins, for an
//               ESP32-DevKitC running FujiNet: PIA1 PA1 out on FPGA pin 71
//               (header pad 38), FPGA pin 72 (pad 37) into PIA1 PB0
//   NO_PRINTER  the virtual printer (/PRINTS): PA1 carries DriveWire here,
//               which it would file on the card as print jobs
//   FUJI_PINS   the two header pins to the DevKitC (also the FujiNet Fast edition's)
`define FUJINET
`define FUJI_PINS
`define NO_PRINTER
