// tb_cartstore.v -- the cartridge store in coco_ram64k's ninth bits, through
// the real coco2_top.
//
// tools/cartstore_sim.py writes the two images this reads and runs it:
//   build/simcart/rom.hex    16 KB for the BASIC window: the reference copy of
//                            the cartridge at $8000, the test program at $A000
//   build/simcart/cart.hex   the cartridge, 8 KB (or 16 KB with +big=1)
//
// The testbench stands in for sd_store the way it drives the loader port:
// wr_en and a new wr_addr together, one byte every few clocks, then the
// $0071 write that ends a load in the same clock sequence as H_COLD/H_COLD2
// (busy drops on the clock after the write is asked for).  Then the 6809 runs
// the program, which checks the cartridge, fills $0400-$FEFF in map type 1,
// checks the cartridge again and then the fill, and leaves a verdict at $0080:
//   $55 pass   $E2 the top half wrong   $E3 cartridge wrong after the fill
// and reads the block RAM directly for the rest: the cartridge bits after the
// load and at the end, and every byte of the fill.
`timescale 1ns/1ps
`default_nettype none

module rPLL #(parameter FCLKIN="27", IDIV_SEL=0, FBDIV_SEL=0, ODIV_SEL=8,
              DYN_IDIV_SEL="false", DYN_FBDIV_SEL="false", DYN_ODIV_SEL="false",
              DYN_SDIV_SEL=2, PSDA_SEL="0000", DUTYDA_SEL="1000", DYN_DA_EN="false",
              CLKOUT_BYPASS="false", CLKOUTP_BYPASS="false", CLKOUTD_BYPASS="false",
              CLKOUTD_SRC="CLKOUT", CLKOUTD3_SRC="CLKOUT", CLKFB_SEL="internal",
              DEVICE="GW2AR-18C")
    (output wire CLKOUT, LOCK, CLKOUTP, CLKOUTD, CLKOUTD3,
     input wire CLKIN, CLKFB, RESET, RESET_P,
     input wire [5:0] FBDSEL, IDSEL, ODSEL, input wire [3:0] PSDA, DUTYDA, FDLY);
    assign CLKOUT = CLKIN; assign LOCK = 1'b1;
    assign CLKOUTP = CLKIN; assign CLKOUTD = CLKIN; assign CLKOUTD3 = CLKIN;
endmodule
module CLKDIV #(parameter DIV_MODE="5", GSREN="false")
    (output wire CLKOUT, input wire HCLKIN, RESETN, CALIB);
    assign CLKOUT = HCLKIN;
endmodule
module OSER10 (output wire Q, input wire PCLK, FCLK, RESET,
               input wire D0, D1, D2, D3, D4, D5, D6, D7, D8, D9);
    assign Q = 1'b0;
endmodule
module ELVDS_OBUF (input wire I, output wire O, OB);
    assign O = I; assign OB = ~I;
endmodule

module tb_cartstore;
    reg clk27 = 0;
    always #18.5 clk27 = ~clk27;          // 27 MHz; the stub PLL passes it through

    wire [5:0] led;
    wire tmds_clk_p, tmds_clk_n;
    wire [2:0] tmds_d_p, tmds_d_n;
    wire sd_clk, sd_mosi, sd_cs, adc_cs_n, adc_sclk, adc_mosi, audio_pwm;

    coco2_top top (
        .clk27(clk27), .btn_s1_n(1'b1), .btn_s2_n(1'b1), .btn_reset_n(1'b1),
        .btn2_s1_n(1'b1), .btn2_s2_n(1'b1), .btn_vid_n(1'b1),
        .joy_btn2_right_n(1'b1), .joy_btn2_left_n(1'b1),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
        .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n),
        .kbd_serial(1'b1),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(1'b1), .sd_cs(sd_cs),
        .sd2_miso(1'b1),
        .adc_cs_n(adc_cs_n), .adc_sclk(adc_sclk), .adc_mosi(adc_mosi), .adc_miso(1'b1),
        .joy_btn_right_n(1'b1), .joy_btn_left_n(1'b1),
        .audio_pwm(audio_pwm), .led(led)
    );

    reg [7:0] rom  [0:16383];
    reg [7:0] cart [0:16383];
    integer big, n, len, t0;

    // the loader port, as sd_store drives it
    reg        f_busy = 0, f_we = 0;
    reg [15:0] f_addr = 0;
    reg [7:0]  f_data = 0;

    // iverilog cannot index a generate scope with a variable.  Gowin's own
    // DPX9B model (+define+GOWIN_MODEL, see cartstore_sim.py) keeps the block
    // as one flat bit vector, nine bits a word.
`ifdef GOWIN_MODEL
 `define M9(i) top.ram.g_blk[i].blk.ram_MEM[a[10:0]*9 +: 9]
`else
 `define M9(i) top.ram.g_blk[i].blk.mem[a[10:0]]
`endif
    function [8:0] m9(input [15:0] a);
        reg [8:0] m;
        begin
            case (a[15:11])
            5'd0: m = `M9(0);
            5'd1: m = `M9(1);
            5'd2: m = `M9(2);
            5'd3: m = `M9(3);
            5'd4: m = `M9(4);
            5'd5: m = `M9(5);
            5'd6: m = `M9(6);
            5'd7: m = `M9(7);
            5'd8: m = `M9(8);
            5'd9: m = `M9(9);
            5'd10: m = `M9(10);
            5'd11: m = `M9(11);
            5'd12: m = `M9(12);
            5'd13: m = `M9(13);
            5'd14: m = `M9(14);
            5'd15: m = `M9(15);
            5'd16: m = `M9(16);
            5'd17: m = `M9(17);
            5'd18: m = `M9(18);
            5'd19: m = `M9(19);
            5'd20: m = `M9(20);
            5'd21: m = `M9(21);
            5'd22: m = `M9(22);
            5'd23: m = `M9(23);
            5'd24: m = `M9(24);
            5'd25: m = `M9(25);
            5'd26: m = `M9(26);
            5'd27: m = `M9(27);
            5'd28: m = `M9(28);
            5'd29: m = `M9(29);
            5'd30: m = `M9(30);
            5'd31: m = `M9(31);
            endcase
            m9 = m;
        end
    endfunction
    function [7:0] peek(input [15:0] a); peek = m9(a); endfunction
    // cartridge byte c, out of the ninth bits
    function [7:0] cbyte(input [12:0] c);
        integer k;
        reg [8:0] w;
        begin
            for (k = 0; k < 8; k = k + 1) begin
                w = m9({c[12:11], k[2:0], c[10:0]});
                cbyte[k] = w[8];
            end
        end
    endfunction
    integer bad, errors;
    task check_cart(input [8*8-1:0] when);
        begin
            bad = 0;
            for (n = 0; n < 8192; n = n + 1)
                if (cbyte(n) !== cart[n]) begin
                    if (bad < 4) $display("  cart %04h: %02h want %02h (%0s)",
                                          n, cbyte(n), cart[n], when);
                    bad = bad + 1;
                end
            $display("cartridge store %0s: %0d of 8192 wrong", when, bad); $fflush;
            if (bad) errors = errors + 1;
        end
    endtask

    initial begin
        errors = 0;
        if (!$value$plusargs("big=%d", big)) big = 0;
        len = big ? 16384 : 8192;
        $readmemh("build/simcart/rom.hex", rom);
        for (n = 0; n < 16384; n = n + 1) cart[n] = 8'h00;
        $readmemh("build/simcart/cart.hex", cart, 0, len - 1);
        // the BASIC window is loaded as sd_store would have left it
        #1;
        for (n = 0; n < 16384; n = n + 1) top.rom.mem[n] = rom[n];
        force top.bas_ok           = 1'b1;
        force top.rom_nocart       = 1'b0;
        force top.cart_busy        = f_busy;
        force top.cart_busy_wronly = 1'b0;
        force top.ldr_we           = f_we;
        force top.ldr_addr         = f_addr;
        force top.ldr_data         = f_data;

        // system reset is 64K clocks
        repeat (70000) @(posedge top.pclk);
        @(posedge top.pclk) f_busy <= 1;
        repeat (4) @(posedge top.pclk);
        for (n = 0; n < len; n = n + 1) begin
            @(posedge top.pclk); f_we <= 1; f_addr <= 16'hC000 + n; f_data <= cart[n];
            @(posedge top.pclk); f_we <= 0;
            repeat (6) @(posedge top.pclk);
        end
        // A cartridge write leaves the RAM bytes at its word holding the
        // cartridge byte, so the verdict bytes are cleared the way sd_store
        // writes $0982 -- through the loader's RAM path, whose ninth bit must
        // survive too.
        for (n = 0; n < 2; n = n + 1) begin
            @(posedge top.pclk); f_we <= 1; f_addr <= 16'h0080 + n; f_data <= 8'h00;
            @(posedge top.pclk); f_we <= 0;
            repeat (6) @(posedge top.pclk);
        end
        // H_COLD / H_COLD2: the $0071 write, busy gone on the next clock
        @(posedge top.pclk); f_we <= 1; f_addr <= 16'h0071; f_data <= 8'h00;
        @(posedge top.pclk); f_we <= 0; f_busy <= 0;
        $display("loaded %0d bytes at %0t", len, $time); $fflush;
        check_cart("loaded");
        for (n = 0; n < 2; n = n + 1)
            if (peek(16'h0080 + n) !== 8'h00) begin
                $display("loader RAM write to %04h did not land", 16'h0080 + n);
                errors = errors + 1;
            end
        if (big) begin
            bad = 0;
            for (n = 8192; n < 16128; n = n + 1)
                if (peek(16'hC000 + n) !== cart[n]) bad = bad + 1;
            $display("top half in RAM: %0d of 7936 wrong", bad);
            if (bad) errors = errors + 1;
        end

        t0 = $time;
        // up to 400 ms of CoCo time
        while (peek(16'h0080) == 8'h00 && ($time - t0) < 64'd400_000_000) begin
            repeat (27000) @(posedge top.pclk);
            if ((($time - t0) / 1000000) % 50 == 0)
                begin $display("  %0d ms  pc=%h  step=%h", ($time - t0) / 1000000,
                               top.cpu.pc, peek(16'h0081)); $fflush; end
        end
        $display("CPU verdict %h after %0d ms (step %h)", peek(16'h0080),
                 ($time - t0) / 1000000, peek(16'h0081)); $fflush;
        check_cart("at end");
        bad = 0;
        for (n = 16'h0400; n < 16'hFF00; n = n + 4)
            if ({peek(n), peek(n + 1), peek(n + 2), peek(n + 3)} !== 32'hA55A3CC3) bad = bad + 1;
        $display("fill $0400-$FEFF: %0d of 16064 words wrong", bad);
        if (bad) errors = errors + 1;
        if (peek(16'h0080) !== 8'h55) errors = errors + 1;
        $display("VERDICT %0s", errors ? "FAIL" : "PASS");
        $fflush;
        $finish;
    end
endmodule
