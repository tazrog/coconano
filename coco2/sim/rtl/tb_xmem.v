// ---------------------------------------------------------------------------
// tb_xmem.v -- the extended-memory port, end to end: xmem_port on pclk,
// xmem_ram and nand2mario's controller on 54 MHz, a behavioural SDRAM.
// ---------------------------------------------------------------------------
// The CPU side is driven as the 6809 drives it: the access's address and data
// held, and the access completing on an e_falling pulse.  Accesses come 15
// pclk apart -- one CPU cycle at the double-speed rate -- which is closer than
// any two $FF53 accesses in the ROM (13 cycles at least), so the byte a read
// returns is the byte the port had fetched in the time a real loop allows.
// Measured margin: it still passes at 15 pclk and first fails at 10, when a
// refresh lands in front of an access; the ROM's tightest loop is 195.
//
//   iverilog -o /tmp/tb_xmem tb_xmem.v sdram_device.v ../../src/mem/xmem.v \
//            ../../src/mem/sdram.v && timeout 120 vvp /tmp/tb_xmem
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_xmem;
    reg pclk = 0, sdclk = 0;
    always #18.518 pclk = ~pclk;              // 27 MHz
    initial begin #3.1; forever #9.259 sdclk = ~sdclk; end   // 54 MHz, own phase
    wire sdclk_ps = ~sdclk;                   // the 180-degree copy

    reg rst_n = 0;
    reg sel = 0, rnw = 1, e_falling = 0;
    reg [1:0] a = 0;
    reg [7:0] din = 0;
    wire [7:0] dout;

    wire [19:0] r_addr; wire [7:0] r_din, r_dout; wire r_we, r_req, r_ack;

    xmem_port port (
        .clk(pclk), .rst_n(rst_n), .sel(sel), .a(a), .rnw(rnw), .din(din),
        .e_falling(e_falling), .dout(dout),
        .ram_addr(r_addr), .ram_din(r_din), .ram_we(r_we),
        .req_tgl(r_req), .ack_tgl(r_ack), .ram_dout(r_dout)
    );

    wire        sd_clk, sd_cke, sd_cs_n, sd_cas_n, sd_ras_n, sd_wen_n;
    wire [3:0]  sd_dqm;
    wire [10:0] sd_a;
    wire [1:0]  sd_ba;
    wire [31:0] sd_dq;

    xmem_ram ram (
        .clk(sdclk), .clk_sdram(sdclk_ps), .rst_n(rst_n),
        .addr(r_addr), .din(r_din), .we(r_we),
        .req_tgl(r_req), .ack_tgl(r_ack), .dout(r_dout),
        .O_sdram_clk(sd_clk), .O_sdram_cke(sd_cke), .O_sdram_cs_n(sd_cs_n),
        .O_sdram_cas_n(sd_cas_n), .O_sdram_ras_n(sd_ras_n),
        .O_sdram_wen_n(sd_wen_n), .O_sdram_dqm(sd_dqm),
        .O_sdram_addr(sd_a), .O_sdram_ba(sd_ba), .IO_sdram_dq(sd_dq)
    );

    sdram_device #(.WORDS(262144)) mem (
        .SDRAM_DQ(sd_dq), .SDRAM_A(sd_a), .SDRAM_BA(sd_ba),
        .SDRAM_nCS(sd_cs_n), .SDRAM_nWE(sd_wen_n),
        .SDRAM_nRAS(sd_ras_n), .SDRAM_nCAS(sd_cas_n),
        .SDRAM_CLK(sd_clk), .SDRAM_CKE(sd_cke), .SDRAM_DQM(sd_dqm)
    );

    integer errors = 0, gap = 15;

    // one CPU access to $FF50+r: a write of d, or a read whose byte is returned
    task cpu(input [1:0] r, input w, input [7:0] d, output [7:0] q);
        begin
            @(negedge pclk);
            sel = 1; a = r; rnw = !w; din = d;
            @(negedge pclk);
            q = dout;                          // what the CPU latches
            e_falling = 1;
            @(negedge pclk);
            e_falling = 0; sel = 0; rnw = 1;
            repeat (gap - 2) @(negedge pclk);
        end
    endtask

    reg [7:0] q;
    task setaddr(input [19:0] v);
        begin
            cpu(0, 1, {4'd0, v[19:16]}, q);
            cpu(1, 1, v[15:8], q);
            cpu(2, 1, v[7:0], q);
        end
    endtask
    task wr(input [7:0] d); cpu(3, 1, d, q); endtask
    task expect_rd(input [7:0] d, input [255:0] what);
        begin
            cpu(3, 0, 8'h00, q);
            if (q !== d) begin
                errors = errors + 1;
                $display("FAIL %0s: read %02x, expected %02x", what, q, d);
            end
        end
    endtask
    task expect_reg(input [1:0] r, input [7:0] d, input [255:0] what);
        begin
            cpu(r, 0, 8'h00, q);
            if (q !== d) begin
                errors = errors + 1;
                $display("FAIL %0s: register %0d is %02x, expected %02x", what, r, q, d);
            end
        end
    endtask

    integer i, k;
    reg [19:0] ad [0:15];
    initial begin
        repeat (20) @(negedge pclk);
        rst_n = 1;
        repeat (8100) @(negedge pclk);         // the controller's 200 us power-up

        // the address registers, and the ROM's detection test
        setaddr(20'h0_12A5);
        expect_reg(2, 8'hA5, "address low");
        expect_reg(1, 8'h12, "address middle");
        expect_reg(0, 8'h00, "address high");

        // a run of bytes written, then read back
        setaddr(20'h0_0100);
        for (i = 0; i < 32; i = i + 1) wr(8'h40 + i);
        expect_reg(2, 8'h20, "address after 32 writes");
        expect_reg(1, 8'h01, "address after 32 writes");
        setaddr(20'h0_0100);
        for (i = 0; i < 32; i = i + 1) expect_rd(8'h40 + i, "a run read back");

        // write, then straight back to it
        setaddr(20'h5_5555); wr(8'h3C); setaddr(20'h5_5555);
        expect_rd(8'h3C, "read straight after setting the address");

        // the top of the megabyte, and the wrap to 0
        setaddr(20'hF_FFFF); wr(8'hE7); wr(8'h18);
        expect_reg(0, 8'h00, "wrapped");
        setaddr(20'hF_FFFF); expect_rd(8'hE7, "the last byte");
        expect_rd(8'h18, "byte 0, after the wrap");

        // across every bank and many rows: each address its own byte
        for (k = 0; k < 16; k = k + 1) ad[k] = (k * 20'h1_1111) ^ (k << 12);
        for (k = 0; k < 16; k = k + 1) begin setaddr(ad[k]); wr(8'h80 + k); end
        for (k = 15; k >= 0; k = k - 1) begin setaddr(ad[k]); expect_rd(8'h80 + k, "scattered"); end

        // held across refreshes: 2 ms of nothing, then read again
        repeat (54000) @(negedge pclk);
        setaddr(20'h0_0100);
        for (i = 0; i < 32; i = i + 1) expect_rd(8'h40 + i, "after 2 ms of refresh");

        $display("refreshes %0d, reads %0d, writes %0d, outside the model %0d",
                 mem.n_refresh, mem.n_read, mem.n_write, mem.n_oob);
        if (mem.n_refresh < 200) begin errors = errors + 1; $display("FAIL too few refreshes"); end
        if (errors == 0) $display("PASS tb_xmem");
        else $display("FAIL tb_xmem: %0d errors", errors);
        $finish;
    end

    initial begin #20_000_000; $display("FAIL tb_xmem: timeout"); $finish; end
endmodule
