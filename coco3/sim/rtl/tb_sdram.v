// ---------------------------------------------------------------------------
// tb_sdram.v -- the REAL memory path: coco3_ram + sdram.v + a device model
// ---------------------------------------------------------------------------
// sim/ram_arbiter.py models the arbiter; sim/rtl/ram_model.v replaces the
// whole thing.  Neither runs nand2mario's controller, so its command sequence
// had never been executed here at all.  This does.
//
// The question it exists to answer: the CPU port reads one byte out of
// `dout`, which the controller BUFFERS; the video port reads four out of
// `dout32`, which is the raw DQ bus with no register behind it.  Those are not
// the same path, and only one of them is used by the thing that draws the
// screen.
//
// Prints, for a script to check:
//   INIT  <cycles>            how long the controller took to come ready
//   BYTE  <n> ok / <n> bad    CPU-port write then read back
//   WORD  <n> ok / <n> bad    video-port 32-bit fetches of the same bytes
//   STATS reads writes refreshes activates out-of-range no-open-row
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_sdram;
    reg clk = 0;                       // 54 MHz, as in the real design
    always #9.259 clk = ~clk;
    wire clk_ps = ~clk;                // the 180-degree copy
    reg rst_n = 0;

    reg  [18:0] cpu_addr = 0;
    reg  [7:0]  cpu_din  = 0;
    reg         cpu_we   = 0;
    reg         cpu_req  = 0;
    wire        cpu_ack;
    wire [7:0]  cpu_dout;

    reg  [18:0] vid_addr = 0;
    reg         vid_req  = 0;
    wire        vid_ack;
    wire [31:0] vid_dout;

    wire        sd_clk, sd_cke, sd_cs_n, sd_cas_n, sd_ras_n, sd_wen_n;
    wire [3:0]  sd_dqm;
    wire [10:0] sd_a;
    wire [1:0]  sd_ba;
    wire [31:0] sd_dq;

    coco3_ram #(.CLK_HZ(54_000_000)) dut (
        .clk(clk), .clk_sdram(clk_ps), .rst_n(rst_n),
        .cpu_addr(cpu_addr), .cpu_din(cpu_din), .cpu_we(cpu_we),
        .cpu_req_tgl(cpu_req), .cpu_ack_tgl(cpu_ack), .cpu_dout(cpu_dout),
        .vid_addr(vid_addr), .vid_req_tgl(vid_req),
        .vid_ack_tgl(vid_ack), .vid_dout(vid_dout),
        .O_sdram_clk(sd_clk), .O_sdram_cke(sd_cke), .O_sdram_cs_n(sd_cs_n),
        .O_sdram_cas_n(sd_cas_n), .O_sdram_ras_n(sd_ras_n),
        .O_sdram_wen_n(sd_wen_n), .O_sdram_dqm(sd_dqm),
        .O_sdram_addr(sd_a), .O_sdram_ba(sd_ba), .IO_sdram_dq(sd_dq)
    );

    sdram_device mem (
        .SDRAM_DQ(sd_dq), .SDRAM_A(sd_a), .SDRAM_BA(sd_ba),
        .SDRAM_nCS(sd_cs_n), .SDRAM_nWE(sd_wen_n),
        .SDRAM_nRAS(sd_ras_n), .SDRAM_nCAS(sd_cas_n),
        .SDRAM_CLK(sd_clk), .SDRAM_CKE(sd_cke), .SDRAM_DQM(sd_dqm)
    );

    integer timeout;

    task cpu_write(input [18:0] a, input [7:0] d);
        begin
            @(negedge clk);
            cpu_addr = a; cpu_din = d; cpu_we = 1'b1; cpu_req = ~cpu_req;
            timeout = 0;
            while (cpu_req != cpu_ack && timeout < 200) begin
                @(posedge clk); timeout = timeout + 1;
            end
            if (timeout >= 200) $display("TIMEOUT write %05X", a);
        end
    endtask

    task cpu_read(input [18:0] a);
        begin
            @(negedge clk);
            cpu_addr = a; cpu_we = 1'b0; cpu_req = ~cpu_req;
            timeout = 0;
            while (cpu_req != cpu_ack && timeout < 200) begin
                @(posedge clk); timeout = timeout + 1;
            end
            if (timeout >= 200) $display("TIMEOUT read %05X", a);
        end
    endtask

    task vid_read(input [18:0] a);
        begin
            @(negedge clk);
            vid_addr = a; vid_req = ~vid_req;
            timeout = 0;
            while (vid_req != vid_ack && timeout < 200) begin
                @(posedge clk); timeout = timeout + 1;
            end
            if (timeout >= 200) $display("TIMEOUT vid %05X", a);
        end
    endtask

    integer i, j, bad_b, bad_w, bad_r, bad_s, initc;
    reg [18:0] a;
    reg [7:0] expect_b;
    reg [7:0] b0, b1, b2, b3;
    reg [31:0] expect_w;

    initial begin
        #200 rst_n = 1;

        // The controller holds busy through its power-on and mode-register
        // sequence.  Wait it out rather than guessing the length.
        initc = 0;
        while (dut.ctl.busy && initc < 100000) begin
            @(posedge clk); initc = initc + 1;
        end
        $display("INIT  %0d cycles", initc);

        // --- CPU port: 256 bytes, written then read back -------------------
        for (i = 0; i < 256; i = i + 1)
            cpu_write(19'h70400 + i[18:0], i[7:0] ^ 8'h5A);

        // Did the writes land in the device at all?  This separates "the
        // write path is wrong" from "the read window is misaligned".
        $display("POKED %02X %02X %02X %02X (want 5A 5B 58 59)",
                 mem.peek(19'h70400), mem.peek(19'h70401),
                 mem.peek(19'h70402), mem.peek(19'h70403));

        bad_b = 0;
        for (i = 0; i < 256; i = i + 1) begin
            cpu_read(19'h70400 + i[18:0]);
            expect_b = i[7:0] ^ 8'h5A;
            if (cpu_dout !== expect_b) begin
                if (bad_b < 4)
                    $display("  byte %05X got %02X want %02X",
                             19'h70400 + i, cpu_dout, expect_b);
                bad_b = bad_b + 1;
            end
        end
        $display("BYTE  %0d ok  %0d bad", 256 - bad_b, bad_b);

        // --- video port: the SAME bytes, four at a time --------------------
        // This is the path the screen is drawn through, and the one that goes
        // to dout32 rather than the buffered dout.
        bad_w = 0;
        for (i = 0; i < 64; i = i + 1) begin
            vid_read(19'h70400 + (i[18:0] << 2));
            // Little endian: byte 0 of the word is bits 7:0.
            b0 = (i*4 + 0); b1 = (i*4 + 1); b2 = (i*4 + 2); b3 = (i*4 + 3);
            expect_w = {b3 ^ 8'h5A, b2 ^ 8'h5A, b1 ^ 8'h5A, b0 ^ 8'h5A};
            if (vid_dout !== expect_w) begin
                if (bad_w < 4)
                    $display("  word %05X got %08X want %08X",
                             19'h70400 + (i << 2), vid_dout, expect_w);
                bad_w = bad_w + 1;
            end
        end
        $display("WORD  %0d ok  %0d bad", 64 - bad_w, bad_w);

        // --- ROWX: every SDRAM row boundary across the whole 512K ----------
        // COL_WIDTH=8 means 256 words = 1024 BYTES per row, and the bank is
        // addr[22:21] -- so inside the CoCo 3's 512K the bank is always 0 and
        // a row boundary falls every 1024 bytes.
        //
        // Everything above this point lives in ONE row of ONE bank: the 256
        // bytes at $70400 are columns 0-63 and never leave it.  So the
        // controller's open-row tracking, its precharge and its re-activate
        // had never been executed here at all, while a CoCo 3 cold start
        // walks all 512K -- crossing a row boundary every 1024 bytes --
        // BEFORE it prints its banner. A fault there is invisible on screen
        // and fatal to the boot.
        bad_r = 0;
        for (i = 1; i < 512; i = i + 1) begin
            for (j = 0; j < 8; j = j + 1) begin
                a = (i[18:0] << 10) + j[18:0] - 19'd4;
                cpu_write(a, a[7:0] ^ a[15:8] ^ 8'hA5);
            end
        end
        for (i = 1; i < 512; i = i + 1) begin
            for (j = 0; j < 8; j = j + 1) begin
                a = (i[18:0] << 10) + j[18:0] - 19'd4;
                cpu_read(a);
                expect_b = a[7:0] ^ a[15:8] ^ 8'hA5;
                if (cpu_dout !== expect_b) begin
                    bad_r = bad_r + 1;
                    if (bad_r < 8)
                        $display("  ROWX BAD %05X got %02X want %02X (row %0d col %0d)",
                                 a, cpu_dout, expect_b, a[18:10], a[9:2]);
                end
            end
        end
        $display("ROWX  %0d ok  %0d bad  (row boundaries, 511 of them)",
                 511*8 - bad_r, bad_r);

        // --- SWEEP: one byte in every row of the whole 512K -----------------
        // The address decode itself: if two different addresses land in the
        // same place, this is where it shows.
        bad_s = 0;
        for (i = 0; i < 512; i = i + 1) begin
            a = (i[18:0] << 10) + 19'd273;
            cpu_write(a, a[7:0] ^ a[18:11] ^ 8'h3C);
        end
        for (i = 0; i < 512; i = i + 1) begin
            a = (i[18:0] << 10) + 19'd273;
            cpu_read(a);
            expect_b = a[7:0] ^ a[18:11] ^ 8'h3C;
            if (cpu_dout !== expect_b) begin
                bad_s = bad_s + 1;
                if (bad_s < 8)
                    $display("  SWEEP BAD %05X got %02X want %02X",
                             a, cpu_dout, expect_b);
            end
        end
        $display("SWEEP %0d ok  %0d bad  (one byte in each of 512 rows)",
                 512 - bad_s, bad_s);

        $display("STATS rd=%0d wr=%0d ref=%0d act=%0d oob=%0d norow=%0d",
                 mem.n_read, mem.n_write, mem.n_refresh, mem.n_act,
                 mem.n_oob, mem.n_norow);
        $finish;
    end
endmodule

`default_nettype wire
