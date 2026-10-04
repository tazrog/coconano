// ---------------------------------------------------------------------------
// tb_coco3.v -- the whole CoCo 3, from power-up, as the board runs it
// ---------------------------------------------------------------------------
// coco3_top with the real memory path -- coco3_ram, nand2mario's controller
// and sim/rtl/sdram_device.v -- and the real card path: sd_store talking SPI
// to sim/rtl/sd_card_model.v over a FAT32 image that tools/coco3_sim.py
// builds, with the CoCo 3 ROM in /ROMS.  Nothing is preloaded: the ROM gets
// into the SDRAM the way it does on the board, or the machine never starts.
//
// Every +step=<ms> (default 100) it prints one status line, and the text
// screen when the machine is in COCO mode:
//
//   T <ms> ok=<bas_ok> run=<coco_rst_n> INIT0=<$FF90> instr=<n> pc=<lo>..<hi>
//          wait=<cycles stretched> turbo=<boot turbo>
//   | <32 characters> |      sixteen rows, from the screen the GIME is showing
//
// +ms=<n> is how long to run (default 1500).
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_coco3;
    reg clk = 0;
    always #18.518 clk = ~clk;              // 27 MHz

    wire tmds_ckp, tmds_ckn;
    wire [2:0] tmds_dp, tmds_dn;
    wire sd_clk, sd_mosi, sd_miso, sd_cs, audio_pwm;
    wire [5:0] led;
    wire adc_cs_n, adc_sclk, adc_mosi;

    wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n;
    wire O_sdram_ras_n, O_sdram_wen_n;
    wire [3:0]  O_sdram_dqm;
    wire [10:0] O_sdram_addr;
    wire [1:0]  O_sdram_ba;
    wire [31:0] IO_sdram_dq;

    // 1 MB backed: the 512K, the ROM at $80000 and the cartridge at $88000.
    sdram_device #(.WORDS(262144)) sdmem (
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
        .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n),
        .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n),
        .SDRAM_CLK(O_sdram_clk), .SDRAM_CKE(O_sdram_cke),
        .SDRAM_DQM(O_sdram_dqm)
    );

    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    coco3_top dut (
        .clk27(clk),
        .btn_s1_n(1'b1), .btn_s2_n(1'b1), .btn_reset_n(1'b1),
        .tmds_clk_p(tmds_ckp), .tmds_clk_n(tmds_ckn),
        .tmds_d_p(tmds_dp), .tmds_d_n(tmds_dn),
        .kbd_serial(1'b1),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .adc_cs_n(adc_cs_n), .adc_sclk(adc_sclk), .adc_mosi(adc_mosi),
        .adc_miso(1'b1),
        .joy_btn_right_n(1'b1), .joy_btn_left_n(1'b1),
        .audio_pwm(audio_pwm), .led(led),
        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke),
        .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n),
        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm), .O_sdram_addr(O_sdram_addr),
        .O_sdram_ba(O_sdram_ba), .IO_sdram_dq(IO_sdram_dq)
    );

    // --- what the CPU is doing ---------------------------------------------
    reg [15:0] pc_lo = 16'hFFFF, pc_hi = 16'h0000;
    integer    fetches = 0, waits = 0;
    reg        lic_d = 1'b0;
    always @(posedge dut.pclk) begin
        if (dut.e_falling) begin
            lic_d <= dut.cpu_lic;
            if (lic_d && dut.coco_rst_n) begin
                fetches = fetches + 1;
                if (dut.cpu_addr < pc_lo) pc_lo <= dut.cpu_addr;
                if (dut.cpu_addr > pc_hi) pc_hi <= dut.cpu_addr;
            end
        end
        if (dut.samc.hold) waits = waits + 1;
        if (dut.e_falling && lic_d) last_pc <= dut.cpu_addr;
        if (dut.e_falling && dut.sel_pia0 && dut.cpu_rnw && dut.cpu_addr[1:0] == 2'b00
            && dut.coco_rst_n && kbreads < 12) begin
            kbreads = kbreads + 1;
            $display("KB read $%04X at %0t ms, instruction at $%04X", dut.cpu_addr,
                     $time / 1_000_000_000, last_pc);
        end
    end
    integer kbreads = 0;
    reg [15:0] last_pc = 0;

    // A VDG alphanumeric code back to ASCII, so the screen dump is readable.
    function [7:0] vdg2asc;
        input [7:0] c;
        begin
            if (c[7])                vdg2asc = "#";          // semigraphic
            else if (c[5:0] < 6'h20) vdg2asc = {2'b01, c[5:0]};
            else                     vdg2asc = {2'b00, c[5:0]};
        end
    endfunction

    integer ms, step, run_ms, r, k;
    reg [18:0] scr;
    reg [8*32-1:0] line;
    initial begin
        if (!$value$plusargs("ms=%d", run_ms))   run_ms = 1500;
        if (!$value$plusargs("step=%d", step))   step = 100;
        for (ms = step; ms <= run_ms; ms = ms + step) begin
            #(step * 1_000_000);
            $display("T %0d ok=%0d run=%0d INIT0=%02X instr=%0d pc=%04X..%04X wait=%0d turbo=%0d sd=%0d",
                     ms, dut.bas_ok, dut.coco_rst_n, dut.regs.ctrl[0],
                     fetches, pc_lo, pc_hi, waits, dut.bt_on, dut.sd_status);
            pc_lo = 16'hFFFF; pc_hi = 16'h0000;
            if (dut.coco_mode) begin
                scr = {3'b111, dut.vdg_base};
                for (r = 0; r < 16; r = r + 1) begin
                    for (k = 0; k < 32; k = k + 1)
                        line[8*(31-k) +: 8] = vdg2asc(sdmem.peek(scr + r*32 + k));
                    $display("| %s |", line);
                end
            end
            $fflush;
        end
        $finish;
    end
endmodule

`default_nettype wire
