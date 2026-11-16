# Headless Gowin build for Tang09 on a Tang Nano 20K (run from the project root)
set_device -name GW2AR-18C GW2AR-LV18QN88C8/I7

add_file -type verilog ./rtl/cpu6809e.v
add_file -type verilog ./rtl/sdram_ctrl.v
add_file -type verilog ./rtl/video.v
add_file -type verilog ./rtl/hdmi_tx.v
add_file -type verilog ./rtl/kbd_hid.v
add_file -type verilog ./rtl/joystick_adc.v
add_file -type verilog ./rtl/sd_spi.v
add_file -type verilog ./rtl/sound.v
add_file -type verilog ./rtl/blitter.v
add_file -type verilog ./rtl/tang09_top.v

add_file -type cst ./constraints/tang09.cst
add_file -type sdc ./constraints/tang09.sdc

set_option -top_module tang09_top
set_option -output_base_name tang09
set_option -use_mspi_as_gpio 1
set_option -use_sspi_as_gpio 1
set_option -use_ready_as_gpio 1
set_option -use_done_as_gpio 1
set_option -use_reconfign_as_gpio 1
set_option -verilog_std v2001
set_option -loading_rate 25.000
set_option -bit_compress 1

run all
