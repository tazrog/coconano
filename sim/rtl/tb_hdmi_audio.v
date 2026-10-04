// tb_hdmi_audio.v -- what hdmi_tx actually puts on the wire for audio.
//
// Feeds the real hdmi_tx a known 48 kHz sample sequence, strobed exactly as
// coco_audio.v strobes it (27 MHz / 562.5), and writes every pixel's three
// 10-bit TMDS characters to hdmi_audio_tmds.txt and every sample it fed to
// hdmi_audio_in.txt.  tools/hdmi_audio_check.py then decodes that the way a
// sink does -- guard bands, TERC4, BCH, the HDMI audio-sample layout, IEC
// 60958 parity -- and compares the samples that come out with the ones that
// went in.  Written 2026-09-29 for "HDMI sound is poppy, headphones clean".
`timescale 1ns/1ps
`default_nettype none
module OSER10 (output wire Q, input wire PCLK, FCLK, RESET,
               input wire D0, D1, D2, D3, D4, D5, D6, D7, D8, D9);
    assign Q = 1'b0;
endmodule
module ELVDS_OBUF (input wire I, output wire O, OB);
    assign O = I; assign OB = ~I;
endmodule
module tb_hdmi_audio;
    reg clk = 0, rst_n = 0;
    always #18.5 clk = ~clk;
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hsync_n, vsync_n;
    video_timing vt (.clk(clk), .rst_n(rst_n), .pal(1'b0),
        .hcount(hcount), .vcount(vcount), .h_total(h_total),
        .v_total(v_total), .v_active(v_active), .de(de),
        .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start());

    // the sample strobe, as coco_audio.v makes it
    reg [25:0] acc = 0;
    reg sample_stb = 0;
    reg signed [15:0] sample = 0;
    integer n = 0;
    always @(posedge clk) begin
        if (!rst_n) begin acc <= 0; sample_stb <= 0; end
        else if (acc + 48000 >= 27000000) begin
            acc <= acc + 48000 - 27000000; sample_stb <= 1;
        end else begin acc <= acc + 48000; sample_stb <= 0; end
    end
    // a new, distinct value every sample: large and small, both signs
    integer fin, fout, i;
    always @(posedge clk) if (rst_n && sample_stb) begin
        $fdisplay(fin, "%0d", sample);
        n = n + 1;
        sample <= (n * 2731) ^ (n << 9);
    end

    wire tcp, tcn; wire [2:0] tdp, tdn;
    hdmi_tx hdmi (.pclk(clk), .fclk(clk), .rst_n(rst_n), .audio_en(1'b1),
        .h_total(h_total), .v_active(v_active), .v_total(v_total),
        .pal(1'b0), .aspect16(1'b0), .cx(hcount), .cy(vcount),
        .red(8'h40), .green(8'h80), .blue(8'hC0),
        .hsync_n(hsync_n), .vsync_n(vsync_n), .de(de),
        .sample_stb(sample_stb), .sample(sample),
        .tmds_clk_p(tcp), .tmds_clk_n(tcn), .tmds_d_p(tdp), .tmds_d_n(tdn));

    integer ms;
    initial begin
        if (!$value$plusargs("ms=%d", ms)) ms = 20;
        fin  = $fopen("hdmi_audio_in.txt", "w");
        fout = $fopen("hdmi_audio_tmds.txt", "w");
        // The sample buffer has no reset (it needs none: a slot that is not
        // sample_present is ignored by the sink), so in simulation its unused
        // words are X, and an X in subpacket 1-3 poisons the TERC4 nibble it
        // shares with subpacket 0.  Clear them here, in the bench only.
        for (i = 0; i < 8; i = i + 1) hdmi.sbuf[i] = 16'sd0;
        for (i = 0; i < 4; i = i + 1) hdmi.send_s[i] = 16'sd0;
        #200 rst_n = 1;
        for (i = 0; i < ms * 27000; i = i + 1) begin
            @(posedge clk); #1;
            $fdisplay(fout, "%h %h %h %0d %0d", hdmi.t0, hdmi.t1, hdmi.t2, hdmi.cx, hdmi.mode);
        end
        $fclose(fin); $fclose(fout);
        $finish;
    end
endmodule
`default_nettype wire
