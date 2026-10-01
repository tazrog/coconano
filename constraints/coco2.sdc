// --- board clock ------------------------------------------------------------
create_clock -name clk27 -period 37.037 -waveform {0 18.518} [get_ports {clk27}]

// --- PLL / pixel clock ------------------------------------------------------
// fclk is the 135 MHz TMDS serial clock; pclk is CLKDIV /5 from it, and the
// whole CoCo runs on pclk.
create_clock -name fclk -period 7.407  -waveform {0 3.703}  [get_nets {fclk}]
create_clock -name pclk -period 37.037 -waveform {0 18.518} [get_nets {pclk}]

// --- 6809 E and Q -----------------------------------------------------------
// The mc6809i core is written against a real 6809E and uses E and Q as edge
// clocks, so the timer sees them as clock nets. Without these they default to
// 100 MHz and every path through the CPU reports a false violation. They are
// pclk / 30 = 0.900 MHz, with Q leading E by 90 degrees.
create_clock -name cpu_e -period 1111.1 -waveform {518.5 1055.5} [get_nets {cpu_e}]
create_clock -name cpu_q -period 1111.1 -waveform {222.2  759.2} [get_nets {cpu_q}]

// --- the core's NMI latch ---------------------------------------------------
// mc6809i catches NMI with
//     always @(negedge NMISample2 or posedge wNMIClear)
// so NMISample2 is a clock as far as the timer is concerned, and it defaulted
// to 100 MHz -- 'was determined to be a clock but was not created'. It never
// mattered before because nNMI was tied high and the whole latch optimised
// away; the disk controller is the first thing to use NMI at all.
//
// NMISample2 is registered off the falling edge of E, so it is an E-rate net,
// not a 100 MHz one.
create_clock -name nmi_latch -period 1111.1 [get_nets {cpu/NMISample2}]

// --- clock relationships ----------------------------------------------------
// pclk and fclk are phase-locked by construction (CLKDIV divides fclk to make
// pclk) and the only path between them is inside the OSER10 serialisers, which
// handle that crossing themselves.
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {fclk}]
