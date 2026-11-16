// pillarbox.v against a known line: source pixel x carries the value x, in
// pairs as a CoCo's doubled pixels come, and every output pixel of the next
// line is checked against P0, (P1+P2)/2, P3.
`timescale 1ns/1ps
`default_nettype none
module tb_pillarbox;
    reg clk = 0;
    always #18.518 clk = ~clk;
    reg rst_n = 0;
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hs, vs;
    video_timing vt (.clk(clk), .rst_n(rst_n), .pal(1'b0),
        .hcount(hcount), .vcount(vcount), .h_total(h_total), .v_total(v_total),
        .v_active(v_active), .de(de), .hsync_n(hs), .vsync_n(vs), .frame_start());

    // the picture, three clocks behind the raster as gime_video's is
    reg [9:0] x1, x2, x3, y1, y2, y3;
    reg [23:0] pic;
    always @(posedge clk) begin
        x1 <= hcount; x2 <= x1; x3 <= x2;
        y1 <= vcount; y2 <= y1; y3 <= y2;
        pic <= {vcount[7:0], 6'd0, x2[9:1], 1'b0};   // pixel x2, doubled
    end
    // pic is one register behind x2, so it belongs to x3

    wire [23:0] out;
    pillarbox dut (.clk(clk), .hcount(hcount), .vcount(vcount),
        .wx(x3), .wy(y3), .rgb_in(pic), .rgb_out(out));

    function [23:0] src(input integer x, input integer y);
        src = {y[7:0], 6'd0, x[9:1], 1'b0};
    endfunction

    function [23:0] avg(input [23:0] a, input [23:0] b);
        reg [8:0] r, g, bl;
        begin
            r  = {1'b0, a[23:16]} + b[23:16];
            g  = {1'b0, a[15:8]}  + b[15:8];
            bl = {1'b0, a[7:0]}   + b[7:0];
            avg = {r[8:1], g[8:1], bl[8:1]};
        end
    endfunction

    integer fails = 0, n = 0, k, q, r, h;
    reg [23:0] want, a, b;
    initial begin
        #1000 rst_n = 1;
        wait (vcount == 10'd101 && hcount == 10'd0);
        // out is three clocks behind hcount: sample pixel h at hcount h+3
        for (h = 0; h < 720; h = h + 1) begin
            @(posedge clk); #1;
            if (hcount >= 3) begin
                k = hcount - 3;
                if (k < 120 || k >= 600) want = 24'd0;
                else begin
                    q = (k - 120) / 3; r = (k - 120) % 3;
                    a = src(40 + 4*q + (r == 0 ? 0 : r == 1 ? 1 : 3), 100);
                    b = src(40 + 4*q + 2, 100);
                    want = (r == 1) ? avg(a, b) : a;
                end
                if (out !== want) begin
                    if (fails < 8) $display("pixel %0d: %06X, want %06X", k, out, want);
                    fails = fails + 1;
                end
                n = n + 1;
            end
        end
        $display("%0d pixels checked, %0d wrong", n, fails);
        if (fails) $display("FAIL"); else $display("PASS");
        $finish;
    end
endmodule
`default_nettype wire
