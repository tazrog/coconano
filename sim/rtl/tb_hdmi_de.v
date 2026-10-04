// tb_hdmi_de.v -- what the real hdmi_tx puts on the wire per line, for the
// PC MONITOR mode.  +mon=1 is settings[13]: DVI, and the active line cut to
// the middle 640 (the same expression as coco3_top's de_tx).  Prints, for one
// active line and one blank one, every run of non-control TMDS characters on
// channel 0 as "start length" in raster pixels.  A DVI sink sees exactly those
// runs as its pixels.
`timescale 1ns/1ps
`default_nettype none
module OSER10 (output wire Q, input wire PCLK, FCLK, RESET,
               input wire D0, D1, D2, D3, D4, D5, D6, D7, D8, D9);
    assign Q = 1'b0;
endmodule
module ELVDS_OBUF (input wire I, output wire O, OB);
    assign O = I; assign OB = ~I;
endmodule
module tb_hdmi_de;
    reg clk = 0, rst_n = 0;
    always #18.5 clk = ~clk;
    integer mon, i, run_start, cnt, pass;
    reg mon_r;
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hsync_n, vsync_n;
    video_timing vt (.clk(clk), .rst_n(rst_n), .pal(1'b0),
        .hcount(hcount), .vcount(vcount), .h_total(h_total),
        .v_total(v_total), .v_active(v_active), .de(de),
        .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start());
    wire de_tx = de && !(mon_r && (hcount < 10'd40 || hcount >= 10'd680));
    wire tcp, tcn; wire [2:0] tdp, tdn;
    hdmi_tx hdmi (.pclk(clk), .fclk(clk), .rst_n(rst_n), .audio_en(!mon_r),
        .h_total(h_total), .v_active(v_active), .v_total(v_total),
        .pal(1'b0), .aspect16(1'b0), .cx(hcount), .cy(vcount),
        .red(8'h40), .green(8'h80), .blue(8'hC0),
        .hsync_n(hsync_n), .vsync_n(vsync_n), .de(de_tx),
        .sample_stb(1'b0), .sample(16'sd0),
        .tmds_clk_p(tcp), .tmds_clk_n(tcn), .tmds_d_p(tdp), .tmds_d_n(tdn));
    // the four control tokens
    function is_ctl(input [9:0] t);
        is_ctl = (t == 10'b1101010100) || (t == 10'b0010101011) ||
                 (t == 10'b0101010100) || (t == 10'b1010101011);
    endfunction
    initial begin
        if (!$value$plusargs("mon=%d", mon)) mon = 0;
        mon_r = mon;
        #200 rst_n = 1;
        wait (vcount == 10'd1); wait (vcount == 10'd0);
        for (pass = 0; pass < 2; pass = pass + 1) begin
            // line 100 (active) then line 500 (vertical blank); the channel
            // word lags hcount by one clock, so read hcount-1
            wait (vcount == (pass ? 10'd500 : 10'd99) && hcount == 10'd690);
            run_start = -1;
            for (i = 0; i < 858; i = i + 1) begin
                @(posedge clk); #1;
                if (!is_ctl(hdmi.t0)) begin
                    if (run_start < 0) begin run_start = i; cnt = 0; end
                    cnt = cnt + 1;
                end else if (run_start >= 0) begin
                    $display("%s %0d %0d", pass ? "blank" : "active",
                             (run_start + 691 - 1) % 858, cnt);
                    run_start = -1;
                end
            end
        end
        $finish;
    end
endmodule
`default_nettype wire
