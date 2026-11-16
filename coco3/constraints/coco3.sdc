// --- board clock ------------------------------------------------------------
create_clock -name clk27 -period 37.037 -waveform {0 18.518} [get_ports {clk27}]

// --- PLL / pixel clock ------------------------------------------------------
// fclk is the 135 MHz TMDS serial clock; pclk is CLKDIV /5 from it, and the
// whole CoCo runs on pclk.
create_clock -name fclk -period 7.407  -waveform {0 3.703}  [get_nets {fclk}]
create_clock -name pclk -period 37.037 -waveform {0 18.518} [get_nets {pclk}]

// --- the 6809 -----------------------------------------------------------------
// The CPU (cpu6809e.v) runs on pclk and acts on gime_sam's e_falling and q_falling
// strobes, so E and Q are not clocks and there is nothing to declare for it.

// --- the SDRAM clock --------------------------------------------------------
// 54 MHz from the part's SECOND rPLL, with a phase-shifted copy for the
// device.  Named here so the arbiter's own paths are analysed at 54 MHz.
create_clock -name sdclk -period 18.518 -waveform {0 9.259} [get_nets {sdram_clk_i}]

// --- clock relationships ----------------------------------------------------
// pclk and fclk are phase-locked by construction (CLKDIV divides fclk to make
// pclk) and the only path between them is inside the OSER10 serialisers, which
// handle that crossing themselves.
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {fclk}]

// pclk and sdclk are ASYNCHRONOUS, and that is the design's contract, not a
// convenience: both PLLs lock to the crystal, so the two are frequency-locked
// at 1:2, but nothing may depend on their phase.  Every signal that crosses
// lands in a plain flip-flop in the receiving domain before it is used, and
// is guarded by a toggle handshake:
//
//     cpu_req_tgl, vid_req_tgl   pclk  -> sdclk : two flops in coco3_ram
//     cpu_addr/din/we, vid_addr  pclk  -> sdclk : payload, sampled only once
//                                                 the toggle has crossed
//     cpu_ack_tgl                sdclk -> pclk  : two flops in coco3_top
//     cpu_dout                   sdclk -> pclk  : ram_q, a pclk flop, taken
//                                                 once the ack has crossed
//     vid_ack_tgl                sdclk -> pclk  : two flops in gime_video
//     vid_dout                   sdclk -> pclk  : lb_wdata_q, a pclk flop
//
// Declaring them asynchronous means the timer checks nothing between them,
// which is right only while that list holds.  NEVER let a crossing signal
// reach a block RAM's ports directly: see gime_video.v's staged write.
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {sdclk}]
