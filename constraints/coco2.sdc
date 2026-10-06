// --- board clock ------------------------------------------------------------
create_clock -name clk27 -period 37.037 -waveform {0 18.518} [get_ports {clk27}]

// --- PLL / pixel clock ------------------------------------------------------
// fclk is the 135 MHz TMDS serial clock; pclk is CLKDIV /5 from it, and the
// whole CoCo runs on pclk.
create_clock -name fclk -period 7.407  -waveform {0 3.703}  [get_nets {fclk}]
create_clock -name pclk -period 37.037 -waveform {0 18.518} [get_nets {pclk}]

// --- the 6809 -----------------------------------------------------------------
// The CPU (cpu6809e.v) runs on pclk and acts on sam's e_falling and q_falling
// strobes, so E and Q are not clocks and there is nothing to declare for it.

// --- clock relationships ----------------------------------------------------
// pclk and fclk are phase-locked by construction (CLKDIV divides fclk to make
// pclk) and the only path between them is inside the OSER10 serialisers, which
// handle that crossing themselves.
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {fclk}]

// --- the SDRAM clock (extended memory) -------------------------------------
// 54 MHz from the part's second rPLL, for mem/xmem.v's xmem_ram.
create_clock -name sdclk -period 18.518 -waveform {0 9.259} [get_nets {sdram_clk_i}]

// pclk and sdclk are ASYNCHRONOUS by design.  Every crossing lands in a plain
// flip-flop in the receiving domain and is guarded by the toggle handshake:
//     xmem_req (req_tgl)          pclk  -> sdclk : two flops in xmem_ram
//     xmem_addr/wdata/we          pclk  -> sdclk : held while it is outstanding
//     xmem_ack (ack_tgl)          sdclk -> pclk  : two flops in xmem_port
//     xmem_rdata                  sdclk -> pclk  : taken into xmem_port's data
//                                                  once the ack has crossed
// That list is why it is right for the timer to check nothing between them.
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {sdclk}]
