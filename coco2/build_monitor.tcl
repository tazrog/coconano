# Headless build for the CoCo 2 core on a Tang Nano 20K -- MONITOR EDITION
# Generated from build.tcl's layout: the same machine, with the video out as
# 1280x720 DVI (src/video/dvi720.v) for computer monitors that will not take
# 480p/576p.  src/edition_monitor.v comes FIRST: it defines MONITOR720 for
# every file after it.  No HDMI audio: the sound is on the headphone jack.
# QN88, not QN88P: only on QN88 do the tools bind the in-package SDRAM to
# coco2_top's O_sdram_* ports (extended memory).  No signal pin differs.
set_device -name GW2AR-18C GW2AR-LV18QN88C8/I7

add_file -type verilog ./src/edition.v
add_file -type verilog ./src/edition_monitor.v
add_file -type verilog ./src/cpu/cpu6809e.v
add_file -type verilog ./src/mem/coco_memory.v
add_file -type verilog ./src/mem/sdram.v
add_file -type verilog ./src/mem/sdram_clk.v
add_file -type verilog ./src/mem/xmem.v
add_file -type verilog ./src/io/sam.v
add_file -type verilog ./src/io/pia6821.v
add_file -type verilog ./src/io/kbd_bridge.v
add_file -type verilog ./src/io/fdc1793.v
add_file -type verilog ./src/io/coco_joystick.v
add_file -type verilog ./src/io/joystick_adc.v
add_file -type verilog ./src/io/tape_record.v
add_file -type verilog ./src/io/tape_player.v
add_file -type verilog ./src/io/printer_rx.v
add_file -type verilog ./src/io/buttons.v
add_file -type verilog ./src/io/fuji_off.v
add_file -type verilog ./src/io/menu.v
add_file -type verilog ./src/sd/sd_spi.v
add_file -type verilog ./src/sd/sd_store.v
add_file -type verilog ./src/video/video_timing.v
add_file -type verilog ./src/video/mc6847.v
add_file -type verilog ./src/video/menu_overlay.v
add_file -type verilog ./src/video/vol_osd.v
add_file -type verilog ./src/video/hdmi_tx.v
add_file -type verilog ./src/video/dvi720.v
add_file -type verilog ./src/sound/coco_audio.v
add_file -type verilog ./src/coco2_top.v

add_file -type cst ./constraints/coco2.cst
add_file -type sdc ./constraints/coco2_monitor.sdc

set_option -top_module coco2_top
set_option -output_base_name coco2_monitor
set_option -use_mspi_as_gpio 1
set_option -use_sspi_as_gpio 1
set_option -use_ready_as_gpio 1
set_option -use_done_as_gpio 1
set_option -use_reconfign_as_gpio 1
set_option -verilog_std v2001
# menu_overlay.v includes version.vh, which tools/version.py writes
set_option -include_path {./src/video}

# The GW2AR-18 has no internal configuration flash, so at every power-up the
# part reads the whole bitstream -- 7.26 Mbit -- out of the board's SPI flash
# before any of this RTL exists.  At the default loading rate of 2.5 MHz that
# is about 2.9 seconds, which was nearly all of the boot.
#
# The rate IS settable.  An earlier probe tried `set_option -loading_rate 1`,
# was refused, and concluded the option did not exist; it was the VALUE that
# was wrong.  The valid ones are in the IDE's data/device/LoadingRate.csv --
# for GW2AR-18C, 250 MHz divided by 4 to 100: 62.500, 41.667, 31.250, 25.000
# ... 2.500.  25 MHz reads the stream in about 0.3 s.  It is chosen well
# inside what the part offers because it is the one clock on this board that
# nothing else checks: a flash that cannot keep up does not give a slow boot,
# it gives no boot at all.  (JTAG still works then -- `make flash` can always
# put a slower bitstream back.)  The header of impl/pnr/coco2.fs shows what
# went in: `//LoadingRate: 25.000MHz`.
set_option -loading_rate 25.000

# Compression is asked for and recorded, but the stream still comes out
# `Compress: OFF`: Gowin compression drops repeated frames, and at 98% of the
# CLS with all 46 BSRAM blocks full there are none.  Left in: it costs nothing
# and starts paying the day something comes out.
set_option -bit_compress 1


run all
