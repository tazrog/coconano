// Monitor edition (build_monitor.tcl): 720p DVI, see src/video/dvi720.v.

// --- board clock -------------------------------------------------------------
create_clock -name clk27 -period 37.037 -waveform {0 18.518} [get_ports {clk27}]

// --- pclk: the whole CoCo; in this edition the SDRAM PLL's CLKOUTD (54 / 2) --
create_clock -name pclk -period 37.037 -waveform {0 18.518} [get_nets {pclk}]

// --- 720p: 371.25 MHz TMDS serial clock and vclk = /5 = 74.25 MHz ----------
create_clock -name fclk -period 2.694  -waveform {0 1.347} [get_nets {fclk}]
create_clock -name vclk -period 13.468 -waveform {0 6.734} [get_nets {vclk}]

// --- the SDRAM clock (extended memory), as in coco2.sdc ---------------------
create_clock -name sdclk -period 18.518 -waveform {0 9.259} [get_nets {sdram_clk_i}]

// pclk -> vclk crossings are all in dvi720.v: the line buffer is a dual-clock
// block RAM, the slot bit and the frame toggle go through two flops, pal and
// aspect are settings, and the border colours are only read while they are
// held still (see its header).  vclk -> fclk is inside the OSER10s.  pclk
// and sdclk now share a PLL, but the crossing is still the toggle handshake
// coco2.sdc describes, which needs no phase relationship.
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {vclk}] -group [get_clocks {fclk}] -group [get_clocks {sdclk}]
