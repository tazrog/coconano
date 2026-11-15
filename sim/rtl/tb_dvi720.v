// tb_dvi720.v -- the Monitor edition's 720p output against a coded picture.
//
// video_timing drives dvi720 exactly as coco2_top does, but the "picture" is
// a code: every source pixel carries its own line number and picture column
// in its RGB666 bits.  Reading the 720p output back then says, for every
// output pixel, which source pixel it came from, so the run checks:
//   - the lock: every line 1651/1652 clocks (NTSC) or 1980 (PAL) once locked,
//     750 lines a frame, and the lock jump never more than 2 clocks;
//   - every output line is ONE whole source line (no line torn by the writer
//     overtaking the reader), source lines in order, none skipped, all
//     0..v_active-1 shown;
//   - the columns: floor(2k/3) (4:3) or floor(k/2) (16:9), all 512 shown;
//   - the borders and black pillars where they belong.
//
//   iverilog -g2012 -o /tmp/d.vvp -s tb_dvi720 sim/rtl/tb_dvi720.v \
//       src/video/dvi720.v src/video/hdmi_tx.v src/video/video_timing.v
//   vvp /tmp/d.vvp +pal=0 +wide=0      (and the other three)
`timescale 1ns/1ps
`default_nettype none
module OSER10 (output wire Q, input wire PCLK, FCLK, RESET,
               input wire D0, D1, D2, D3, D4, D5, D6, D7, D8, D9);
    assign Q = 1'b0;
endmodule
module ELVDS_OBUF (input wire I, output wire O, OB);
    assign O = I; assign OB = ~I;
endmodule

module tb_dvi720;
    // 27 : 74.25 is exactly 4 : 11 -- the ratio is what the lock rests on,
    // so the testbench keeps it exact (the absolute times are scaled).
    reg pclk = 0, vclk = 0, rst_n = 0;
    always #22 pclk = ~pclk;
    always #8  vclk = ~vclk;

    reg pal = 0, wide = 0;
    integer ipal, iwide;

    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hsync_n, vsync_n;
    video_timing vt (.clk(pclk), .rst_n(rst_n), .pal(pal),
        .hcount(hcount), .vcount(vcount), .h_total(h_total),
        .v_total(v_total), .v_active(v_active), .de(de),
        .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start());

    // the VDG's 3-clock pipeline, as coco2_top
    reg [9:0] cxp [0:2];
    reg [9:0] cyp [0:2];
    always @(posedge pclk) begin
        cxp[0] <= hcount; cyp[0] <= vcount;
        cxp[1] <= cxp[0]; cyp[1] <= cyp[0];
        cxp[2] <= cxp[1]; cyp[2] <= cyp[1];
    end
    wire [9:0] cx = cxp[2], cy = cyp[2];
    wire [9:0] sx = cx - 10'd104;                 // picture column (mod 512)
    wire [17:0] code = {cy[8:0], sx[8:0]};
    wire [23:0] rgb = {code[17:12], 2'b00, code[11:6], 2'b00, code[5:0], 2'b00};

    wire tcp, tcn; wire [2:0] tdp, tdn;
    dvi720 dut (.pclk(pclk), .prst_n(rst_n), .pal(pal), .aspect16(wide),
        .cx(cx), .cy(cy), .v_active(v_active), .rgb(rgb),
        .vclk(vclk), .fclk(1'b0), .vrst_n(rst_n),
        .tmds_clk_p(tcp), .tmds_clk_n(tcn), .tmds_d_p(tdp), .tmds_d_n(tdn));

    // --- watch the output at the pixel stage (s2_*, pix) --------------------
    integer errors = 0, frames = 0, ln_len = 0, lines = 0, x = 0;
    integer orow = 0, last_src = -1, first_src = -1, row_src, shown;
    integer lock_seen = 0, max_jump = 0, natural;
    integer seen_col [0:511];
    integer k, want_col, p0, p1, c0, c1, pic_rows;
    reg     hs_r = 0, vs_r = 0, measuring = 0;
    reg [8:0] py, pxc;

    always @(posedge vclk) begin
        // lock jumps, once settled
        if (dut.lock && frames >= 2) begin
            natural = dut.hc + 1;
            if (natural > dut.h_last) natural = natural - (dut.h_last + 1);
            k = dut.h_lock - natural; if (k < 0) k = -k;
            if (k > max_jump) max_jump = k;
        end
    end

    always @(posedge vclk) if (rst_n) begin
        ln_len = ln_len + 1;
        // a line starts on the rising edge of hsync
        if (dut.s2_hs && !hs_r) begin
            if (measuring && frames >= 2) begin
                if (pal ? (ln_len != 1980) : (ln_len != 1651 && ln_len != 1652)) begin
                    if (errors < 10) $display("line length %0d at frame %0d line %0d", ln_len, frames, lines);
                    errors = errors + 1;
                end
            end
            ln_len = 0; measuring = 1;
            lines = lines + 1;
        end
        if (dut.s2_vs && !vs_r) begin
            if (frames >= 2 && lines != 750) begin
                $display("frame %0d: %0d lines", frames, lines); errors = errors + 1;
            end
            if (frames >= 2 && pic_rows != (pal ? 691 : 686)) begin
                $display("frame %0d: %0d picture rows", frames, pic_rows); errors = errors + 1;
            end
            if (frames >= 2 && (first_src != 0 || last_src != v_active - 1)) begin
                $display("frame %0d: source lines %0d..%0d shown", frames, first_src, last_src);
                errors = errors + 1;
            end
            lines = 0; frames = frames + 1; last_src = -1; first_src = -1; pic_rows = 0;
        end
        hs_r = dut.s2_hs; vs_r = dut.s2_vs;

        // pixels
        if (dut.s2_de) begin
            if (x == 0) begin row_src = -1; shown = 0; for (k = 0; k < 512; k = k + 1) seen_col[k] = 0; end
            py  = {dut.pix[17:12], dut.pix[11:9]};
            pxc = dut.pix[8:0];
            if (x >= p0 && x < p1) begin
                if (row_src == -1) row_src = py;
                else if (py != row_src) begin
                    if (errors < 10) $display("torn line: out row %0d x %0d src %0d vs %0d", orow, x, py, row_src);
                    errors = errors + 1;
                end
                want_col = wide ? (x - p0) / 2 : ((x - p0) * 2) / 3;
                if (pxc != want_col) begin
                    if (errors < 10) $display("column: out row %0d x %0d got %0d want %0d", orow, x, pxc, want_col);
                    errors = errors + 1;
                end
                seen_col[pxc] = 1; shown = 1;
            end else if (x >= c0 && x < c1) begin
                // border: the colour sampled at source hcount 60 / 660
                if (dut.row_on && pxc != (x < p0 ? 9'd468 : 9'd44)) begin
                    if (errors < 10) $display("border: row %0d x %0d col %0d", orow, x, pxc);
                    errors = errors + 1;
                end
            end else if (dut.pix != 18'd0) begin
                if (errors < 10) $display("pillar not black: row %0d x %0d", orow, x);
                errors = errors + 1;
            end
            x = x + 1;
            if (x == 1280) begin
                if (shown && frames >= 2) begin
                    pic_rows = pic_rows + 1;
                    for (k = 0; k < 512; k = k + 1)
                        if (!seen_col[k]) begin
                            if (errors < 10) $display("column %0d missing in row %0d", k, orow);
                            errors = errors + 1;
                        end
                    if (first_src == -1) first_src = row_src;
                    else if (row_src != last_src && row_src != last_src + 1) begin
                        if (errors < 10) $display("row %0d: source %0d after %0d", orow, row_src, last_src);
                        errors = errors + 1;
                    end
                    last_src = row_src;
                end
                x = 0; orow = orow + 1;
            end
        end else begin
            x = 0;
            if (dut.s2_vs) orow = 0;
        end
    end

    initial begin
        if (!$value$plusargs("pal=%d", ipal)) ipal = 0;
        if (!$value$plusargs("wide=%d", iwide)) iwide = 0;
        pal = ipal; wide = iwide;
        p0 = wide ? 128 : 256;  p1 = wide ? 1152 : 1024;
        c0 = wide ? 0 : 160;    c1 = wide ? 1280 : 1120;
        pic_rows = 0;
        #1000 rst_n = 1;
        wait (frames == 6);
        $display("%s %s: %0d frames checked, max lock jump %0d clocks, %0d errors",
                 pal ? "PAL " : "NTSC", wide ? "16:9" : "4:3 ", frames - 2, max_jump, errors);
        if (max_jump > 2) $display("FAIL: lock moved the raster");
        $display(errors == 0 && max_jump <= 2 ? "PASS" : "FAIL");
        $finish;
    end
endmodule
`default_nettype wire
