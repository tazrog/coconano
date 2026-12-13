// ---------------------------------------------------------------------------
// tb_becker.v -- the FujiNet Fast edition's Becker port, becker_uart.v
// ---------------------------------------------------------------------------
// The CPU side is driven as the 6809 drives it (address and data held, the
// access completing on an e_falling pulse); the line side by a model UART
// in this file, at 1,000,000 baud, 8N1, with the pins inverted as the board
// has them (low is mark).  It checks:
//
//   1. the sender's frames: the bytes, one bit every 27 pclk (1 us), and
//      back-to-back bytes 10 bits apart;
//   2. a loopback (pin 71 into pin 72): 64 bytes out and back in, read
//      through $FF41/$FF42 as HDB-DOS reads them;
//   3. the send FIFO full: 80 bytes written at once, 64 held plus the one
//      already going out, the rest dropped;
//   4. the receive FIFO full: 300 bytes in with nothing read, the first 256
//      kept and the rest dropped (an overrun loses the newest bytes; there
//      is no flag), and the port working again once read;
//   5. a line 3% fast and 3% slow still read right;
//   6. a short low glitch on an idle line not taken for a byte;
//   7. $FF41 reading only bit 1, and a CoCo reset emptying both FIFOs.
//
//   iverilog -g2012 -o /tmp/tb_becker sim/rtl/tb_becker.v src/io/becker_uart.v
//   vvp -n /tmp/tb_becker            (from coco2/; prints PASS or the FAILs)
//
// The same file is coco3/src/io/becker_uart.v, so this covers both machines.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_becker;
    reg pclk = 0;
    always #18.5185 pclk = ~pclk;             // 27 MHz: 27 clocks = 1000 ns

    reg rst_n = 0;
    reg sel = 0, a1 = 0, rnw = 1, e_falling = 0;
    reg [7:0] din = 0;
    wire [7:0] dout;
    wire tx_pin;
    reg  loop = 0;
    reg  drv = 1;                             // the model's line, 1 = mark
    wire rx_pin = loop ? tx_pin : ~drv;       // the pins are inverted

    becker_uart dut (
        .clk(pclk), .rst_n(rst_n), .sel(sel), .a1(a1), .rnw(rnw), .din(din),
        .e_falling(e_falling), .dout(dout), .rx_pin(rx_pin), .tx_pin(tx_pin)
    );

    integer fails = 0;
    task check(input ok, input [8*80-1:0] what);
        begin
            if (ok) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask

    // ---- the CPU's accesses ---------------------------------------------------
    task cpu_write(input [7:0] v);
        begin
            @(negedge pclk); sel = 1; a1 = 1; rnw = 0; din = v; e_falling = 1;
            @(negedge pclk); sel = 0; rnw = 1; e_falling = 0;
        end
    endtask
    task cpu_read(input addr_a1, output [7:0] v);
        begin
            @(negedge pclk); sel = 1; a1 = addr_a1; rnw = 1; e_falling = 1;
            #1 v = dout;
            @(negedge pclk); sel = 0; e_falling = 0;
        end
    endtask
    // HDB-DOS's way: wait for bit 1 of $FF41, then read $FF42 (up to a limit)
    task becker_get(output [7:0] v, output ok);
        reg [7:0] st; integer n;
        begin
            ok = 0; n = 0;
            cpu_read(0, st);
            while (!st[1] && n < 4000) begin cpu_read(0, st); n = n + 1; end
            if (st[1]) begin cpu_read(1, v); ok = 1; end
        end
    endtask

    // ---- the line's other end: a model UART ---------------------------------
    task line_send(input [7:0] b, input real bit_ns);
        integer i;
        begin
            drv = 0; #(bit_ns);
            for (i = 0; i < 8; i = i + 1) begin drv = b[i]; #(bit_ns); end
            drv = 1; #(bit_ns);
        end
    endtask

    // the receiver on pin 71: each byte and the time its start bit began
    reg [7:0] got [0:255];
    real      got_at [0:255];
    integer   ngot = 0;
    reg       bit_bad = 0;
    wire      txl = ~tx_pin;                  // 1 = mark
    always @(negedge txl) begin : rxm
        integer i; reg [7:0] b; real t0;
        t0 = $realtime;
        #500;                                 // the start bit's middle
        if (txl) bit_bad = 1;
        for (i = 0; i < 8; i = i + 1) begin #1000; b[i] = txl; end
        #1000;
        if (!txl) bit_bad = 1;                // the stop bit
        if (ngot < 256) begin got[ngot] = b; got_at[ngot] = t0; end
        ngot = ngot + 1;
        #400;                                 // into the stop bit's second half
    end

    // ---- the tests -----------------------------------------------------------
    integer i, n, bad;
    reg [7:0] v, st;
    reg ok;
    real gap, gmin, gmax;

    initial begin
        repeat (5) @(negedge pclk);
        rst_n = 1;
        repeat (5) @(negedge pclk);

        // 1. frames
        $display("1. the sender's frames");
        ngot = 0; bit_bad = 0;
        cpu_write(8'hA5); cpu_write(8'h3C); cpu_write(8'h00); cpu_write(8'hFF);
        #45000;
        check(ngot == 4 && got[0] == 8'hA5 && got[1] == 8'h3C && got[2] == 8'h00 && got[3] == 8'hFF,
              "four bytes written, the same four on the line");
        check(!bit_bad, "each start bit low and stop bit high at their middles");
        gmin = 1e9; gmax = 0;
        for (i = 1; i < 4; i = i + 1) begin
            gap = got_at[i] - got_at[i-1];
            if (gap < gmin) gmin = gap;
            if (gap > gmax) gmax = gap;
        end
        $display("       back-to-back bytes start %0.0f to %0.0f ns apart", gmin, gmax);
        check(gmin >= 9990 && gmax <= 10100, "back-to-back bytes 10 bits apart: 1,000,000 baud, 8N1");

        // 2. loopback
        $display("2. loopback, pin 71 to pin 72");
        loop = 1; bad = 0;
        for (i = 0; i < 64; i = i + 1) cpu_write(i * 37 + 5);
        for (i = 0; i < 64; i = i + 1) begin
            becker_get(v, ok);
            if (!ok || v != ((i * 37 + 5) & 8'hFF)) bad = bad + 1;
        end
        cpu_read(0, st);
        check(bad == 0, "64 bytes out and back in through $FF41/$FF42, in order");
        check(st == 8'h00, "$FF41 reads 0 when they have all been read");
        loop = 0;

        // 3. send FIFO full
        $display("3. the send FIFO full");
        #2000; ngot = 0;
        for (i = 0; i < 80; i = i + 1) cpu_write(i);
        #700000;
        bad = 0;
        for (i = 0; i < 65 && i < ngot; i = i + 1) if (got[i] != i) bad = bad + 1;
        $display("       80 written at once: %0d reached the line", ngot);
        check(ngot == 65 && bad == 0, "64 held and 1 already sending; the rest dropped, the first 65 in order");

        // 4. receive FIFO full: 300 bytes, none read
        $display("4. the receive FIFO full");
        for (i = 0; i < 300; i = i + 1) line_send(i * 7 + 1, 1000.0);
        #2000;
        n = 0; bad = 0;
        cpu_read(0, st);
        while (st[1] && n < 400) begin
            cpu_read(1, v);
            if (v != ((n * 7 + 1) & 8'hFF)) bad = bad + 1;
            n = n + 1;
            cpu_read(0, st);
        end
        $display("       300 sent with nothing read: %0d read back", n);
        check(n == 256 && bad == 0, "the first 256 kept in order; the 44 after them dropped");
        line_send(8'h42, 1000.0); #2000;
        becker_get(v, ok);
        check(ok && v == 8'h42, "and the port takes bytes again once read");

        // 5. a line off speed
        $display("5. a line 3%% fast and 3%% slow");
        bad = 0;
        for (i = 0; i < 20; i = i + 1) line_send(8'h55 ^ i, 970.0);
        for (i = 0; i < 20; i = i + 1) begin becker_get(v, ok); if (!ok || v != (8'h55 ^ i)) bad = bad + 1; end
        check(bad == 0, "20 bytes at 1,030,000 baud");
        bad = 0;
        for (i = 0; i < 20; i = i + 1) line_send(8'hC3 ^ i, 1030.0);
        for (i = 0; i < 20; i = i + 1) begin becker_get(v, ok); if (!ok || v != (8'hC3 ^ i)) bad = bad + 1; end
        check(bad == 0, "20 bytes at 970,000 baud");

        // 6. a glitch
        $display("6. a glitch on an idle line");
        drv = 0; #150; drv = 1; #20000;
        cpu_read(0, st);
        check(st == 8'h00, "a 150 ns low pulse is not a byte");

        // 7. status bits and reset
        $display("7. $FF41, and a reset");
        line_send(8'h99, 1000.0); line_send(8'h66, 1000.0); #2000;
        cpu_read(0, st);
        check(st == 8'h02, "$FF41 reads $02 with a byte waiting: only bit 1");
        rst_n = 0; repeat (3) @(negedge pclk); rst_n = 1; repeat (3) @(negedge pclk);
        cpu_read(0, st);
        check(st == 8'h00, "a CoCo reset empties the receive FIFO");
        ngot = 0;
        for (i = 0; i < 30; i = i + 1) cpu_write(i);
        rst_n = 0; repeat (3) @(negedge pclk); rst_n = 1;
        #400000;
        $display("       30 written, then a reset: %0d reached the line", ngot);
        check(ngot <= 1, "and the send FIFO: at most the byte already going out");

        $display("%0s", fails ? "FAIL" : "PASS");
        $finish;
    end

    initial begin #20_000_000; $display("TIMEOUT"); $finish; end
endmodule
