// Renders one frame of the real menu overlay to menu_frame.txt, for
// tools/menu_render.py to turn into a PNG -- so the menu's colours can be
// looked at without a 15-minute build.  One screen per run, chosen with
// +scene=0 root, 1 DISKS, 2 SETTINGS, 3 TAPES, 4 CARTS two folders deep, 5-6 ROM SETS, 7 TAPES with the tape part played (<<<).  Names come from a stub: entry
// n is "FILE" + two hex digits.
`timescale 1ns/1ps
`default_nettype none
module tb_menu_colours;
    reg clk = 0;
    always #18.518 clk = ~clk;
    reg rst_n = 0;
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hs, vs, fs;
    video_timing vt (.clk(clk), .rst_n(rst_n), .pal(1'b0), .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_total(v_total), .v_active(v_active), .de(de),
        .hsync_n(hs), .vsync_n(vs), .frame_start(fs));

    integer scene;
    reg [2:0] level; reg [7:0] sel, fbase, ffiles, ffirst, rows;
    reg [127:0] dirs; reg [3:0] drv_have; reg [27:0] drv_idxs;
    reg tape_m, tape_h; reg [6:0] tape_ix; reg [1:0] fdepth;
    reg rs_seen, rs_std; reg [6:0] rs_ix;

    wire [10:0] name_addr, cg_addr;
    reg  [7:0]  name_char;
    reg  [7:0]  img [0:2047];
    initial $readmemh("src/sd/menu_text.hex", img);
    wire [7:0]  cg_data;
    // name RAM stub, one clock of latency like the real one
    function [7:0] hexc; input [3:0] n; hexc = (n < 10) ? 8'h30 + n : 8'h37 + n; endfunction
    always @(posedge clk) begin
        // above the catalogue: the labels and STANDARD, as the bitstream
        // starts the name RAM (tools/gen_menu_text.py)
        if (name_addr[10])
            name_char <= img[name_addr];
        else
        case (name_addr[2:0])
            3'd0: name_char <= "F"; 3'd1: name_char <= "I";
            3'd2: name_char <= "L"; 3'd3: name_char <= "E";
            3'd4: name_char <= hexc(name_addr[9:7] == 3'd0 ? name_addr[6:3] >> 4 : {1'b0, name_addr[9:7]});
            3'd5: name_char <= hexc(name_addr[6:3]);
            default: name_char <= " ";
        endcase
    end
    coco_charrom cr (.clk(clk), .a_addr(cg_addr), .a_dout(cg_data), .b_addr(11'd0), .b_dout());

    wire ovl_on; wire [23:0] ovl_rgb;
    menu_overlay ovl (
        .clk(clk), .rst_n(rst_n), .hcount(hcount), .vcount(vcount), .v_active(v_active),
        .active(1'b1), .level(level), .sel(sel),
        .folder_base(fbase), .folder_files(ffiles), .first_file(ffirst), .total_rows(rows), .settings(16'h0024),
        .dir_bits(dirs), .fold_cat(2'd0), .fold_depth(fdepth),
        .drv_listed(4'hF), .tape_listed(1'b1),
        .ren_edit(1'b0), .ren_pos(4'd0), .ren_keys(48'd0), .ren_idx(7'd0),
        .ren_fail(1'b0), .ren_why(1'b0), .drv_have(drv_have), .drv_idxs(drv_idxs),
        .act_drive(2'd0), .mk_stat(2'd0), .new_num(8'h03), .msg(3'd0), .no_basic(1'b0),
        .cfg_present(1'b1), .cfg_valid(1'b1),
        .view_on(1'b0), .view_ready(1'b0), .view_start(9'd0), .view_len(10'd0), .view_end(),
        .tape_mounted(tape_m), .tape_idx(tape_ix), .tape_home(tape_h),
        .rs_idx(rs_ix), .rs_seen(rs_seen), .rs_std(rs_std),
        .name_addr(name_addr), .name_char(name_char), .cg_addr(cg_addr), .cg_data(cg_data),
        .ovl_on(ovl_on), .ovl_rgb(ovl_rgb));

    integer f, started;
    initial begin
        if (!$value$plusargs("scene=%d", scene)) scene = 0;
        dirs = 0; drv_have = 0; drv_idxs = 0; tape_m = 0; tape_h = 1; tape_ix = 0; fdepth = 0;
        fbase = 8'd0; ffiles = 0; ffirst = 0; rs_seen = 0; rs_std = 0; rs_ix = 0;
        case (scene)
            0: begin level = 3'd0; sel = 8'd2; rows = 8'd9; end
            1: begin level = 3'd2; sel = 8'd6; fbase = 8'd8; ffiles = 8'd6; ffirst = 8'd4;
                     rows = 8'd10; dirs[8] = 1'b1;
                     drv_have = 4'b0011; drv_idxs = {7'd0, 7'd0, 7'd11, 7'd9}; end
            2: begin level = 3'd5; sel = 8'd3; rows = 8'd9; end    // menu.v SET_ROWS
            // ROM SETS: STANDARD, two set folders (the first in use), two loose ROMs
            5: begin level = 3'd4; sel = 8'd3; fbase = 8'd40; ffiles = 8'd4; ffirst = 8'd2;
                     rows = 8'd6; dirs[40] = 1'b1; dirs[41] = 1'b1; rs_seen = 1; rs_ix = 7'd40; end
            6: begin level = 3'd4; sel = 8'd1; fbase = 8'd40; ffiles = 8'd4; ffirst = 8'd2;
                     rows = 8'd6; dirs[40] = 1'b1; dirs[41] = 1'b1; rs_std = 1; end
            4: begin level = 3'd1; sel = 8'd2; fbase = 8'd0; ffiles = 8'd4; ffirst = 8'd1;
                     rows = 8'd5; fdepth = 2'd2; dirs[0] = 1'b1; end
            // 7: TAPES with the tape on the deck played part way: <<< not *
            7: begin level = 3'd3; sel = 8'd3; fbase = 8'd20; ffiles = 8'd5; ffirst = 8'd1;
                     rows = 8'd6; tape_m = 1'b1; tape_ix = 7'd22; tape_h = 1'b0; end
            default: begin level = 3'd3; sel = 8'd3; fbase = 8'd20; ffiles = 8'd5; ffirst = 8'd1;
                     rows = 8'd6; tape_m = 1'b1; tape_ix = 7'd22; end
        endcase
        #100 rst_n = 1;
        f = $fopen("menu_frame.txt", "w");
        started = 0;
        // one whole frame from the top
        wait (vcount == 10'd0 && hcount == 10'd0); @(posedge clk);
        wait (vcount == 10'd1 && hcount == 10'd0);
        started = 1;
        wait (vcount == 10'd0 && hcount == 10'd10);
        $fclose(f);
        $finish;
    end
    // ovl_rgb is three clocks behind the raster position
    reg [9:0] h1, h2, h3, v1, v2, v3;
    always @(posedge clk) begin
        h1 <= hcount; h2 <= h1; h3 <= h2; v1 <= vcount; v2 <= v1; v3 <= v2;
        if (started && h3 < 10'd720 && v3 < 10'd480)
            $fdisplay(f, "%0d %0d %06x", h3, v3, ovl_on ? ovl_rgb : 24'h000000);
    end
endmodule
