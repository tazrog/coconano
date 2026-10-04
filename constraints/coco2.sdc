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
