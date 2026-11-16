// tang09.sdc -- timing constraints

create_clock -name clk27 -period 37.037 -waveform {0 18.518} [get_ports {clk27}]

// 371.25 MHz TMDS serial clock; pclk = /5 = 74.25 MHz (1280x720p60)
create_clock -name fclk   -period 2.694  -waveform {0 1.347}  [get_nets {fclk}]
create_clock -name pclk   -period 13.468 -waveform {0 6.734}  [get_nets {pclk}]

// 64.8 MHz system clock (CPU, SDRAM, I/O) and its phase-shifted copy
create_clock -name sysclk -period 15.432 -waveform {0 7.716}  [get_nets {sysclk}]

// pclk and fclk meet only inside the OSER10s.  pclk and sysclk come from
// different PLLs and cross only through dual-clock RAMs, toggle handshakes and
// registers that are quasi-static (written by the CPU, read by video/sound).
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {fclk}]
set_clock_groups -asynchronous -group [get_clocks {pclk}] -group [get_clocks {sysclk}]

// The 6809 core works in one clock per bus cycle, on e_fall, and a bus cycle
// is never shorter than eight clocks; the bus logic in tang09_top holds read
// data on D for three clocks before e_fall.  So the core's own register-to-
// register paths have three clocks.
set_multicycle_path -from [get_regs {cpu/*}] -to [get_regs {cpu/*}] -setup -end 3
set_multicycle_path -from [get_regs {cpu/*}] -to [get_regs {cpu/*}] -hold -end 2
// Everything else the core drives (ADDR, DOut, RnW, and its own multiplier,
// a DSP block) has two: the bus logic waits a clock (P_SETTLE) after e_fall
// before it looks at the new address.
set_multicycle_path -from [get_regs {cpu/*}] -setup -end 2
set_multicycle_path -from [get_regs {cpu/*}] -hold -end 1

// The resets change only at power-up, a button or Ctrl+Alt+Del, and are held
// for hundreds of clocks either side; their fan-out is not a one-clock path.
set_false_path -from [get_regs {prst_n*}]
set_false_path -from [get_regs {srst_n*}]
set_false_path -from [get_regs {crst_n*}]
set_false_path -from [get_regs {cpu_rst_n*}]
