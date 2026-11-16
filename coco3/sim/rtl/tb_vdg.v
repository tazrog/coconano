// tb_vdg.v -- the real video_timing + mc6847 drawing one line, for
// tools/vdg_narrow_sim.py.  Dumps rgb_raw and rgb for every pixel of HDMI line
// +line= so the normal 2:1 layout and the monitor pillarbox (+narrow=1) can be
// compared VDG pixel by VDG pixel.
//
//   +mode=0  text: a screen of mixed characters and semigraphics at $0400
//   +mode=1  RG6 with artifact colour, pseudo-random bytes at $0E00 -- the
//            mode that uses the lookahead byte, the one path most likely to
//            break when a VDG pixel stops being two clocks wide
`timescale 1ns/1ps
`default_nettype none
module tb_vdg;
    reg clk = 0, rst_n = 0;
    always #18.5 clk = ~clk;

    integer mode, narrow, line, i, f;
    reg [7:0] vram [0:65535];
    wire [15:0] vram_addr;
    reg  [7:0]  vram_data;
    always @(posedge clk) vram_data <= vram[vram_addr];

    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hsync_n, vsync_n;
    video_timing vt (.clk(clk), .rst_n(rst_n), .pal(1'b0),
        .hcount(hcount), .vcount(vcount), .h_total(h_total),
        .v_total(v_total), .v_active(v_active), .de(de),
        .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start());

    wire [10:0] cg_addr; wire [7:0] cg_data;
    coco_charrom cr (.clk(clk), .a_addr(cg_addr), .a_dout(cg_data),
                     .b_addr(11'd0), .b_dout());

    reg ag; reg [2:0] gm; reg css; reg [1:0] art; reg nar;
    reg [15:0] base; reg [2:0] samv;
    wire [23:0] rgb;
    mc6847 vdg (.clk(clk), .rst_n(rst_n), .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_active(v_active), .de(de),
        .ag(ag), .gm(gm), .css(css), .artifact(art), .t1(1'b0),
        .narrow(nar), .vdg_base(base), .sam_v(samv),
        .vram_addr(vram_addr), .vram_data(vram_data),
        .cg_addr(cg_addr), .cg_data(cg_data), .rgb(rgb),
        .e_falling(1'b0), .line_cyc(6'd0), .line_start(), .hs_n(), .fs_n());

    reg [31:0] lfsr;
    initial begin
        if (!$value$plusargs("mode=%d", mode)) mode = 0;
        if (!$value$plusargs("narrow=%d", narrow)) narrow = 0;
        if (!$value$plusargs("line=%d", line)) line = 200;
        lfsr = 32'hACE1_2345;
        for (i = 0; i < 65536; i = i + 1) begin
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            vram[i] = lfsr[7:0];
        end
        if (mode == 0) begin
            ag = 0; gm = 0; css = 0; art = 0; base = 16'h0400; samv = 0;
            for (i = 0; i < 512; i = i + 1)
                vram[16'h0400 + i] = (i % 5 == 4) ? (8'h80 | lfsr[7:0] ^ i[7:0])
                                                  : (8'h41 + (i % 26)) ^ (i[3] ? 8'h40 : 8'h00);
        end else begin
            ag = 1; gm = 3'b111; css = 1; art = 2'd1; base = 16'h0E00; samv = 6;
        end
        nar = narrow;
        #200 rst_n = 1;
        // one frame to settle, then the chosen line
        wait (vcount == 10'd1);
        wait (vcount == 10'd0);
        wait (vcount == line[9:0]);
        f = $fopen("vdg_line.txt", "w");
        for (i = 0; i < 858; i = i + 1) begin
            @(posedge clk); #1;
            $fdisplay(f, "%0d %06x %06x", hcount, vdg.rgb_raw, rgb);
        end
        $fclose(f);
        $finish;
    end
endmodule
`default_nettype wire
