// One frame of the real menu overlay, for the Operator's Manual's pictures
// (tools/manual_screens.py turns menu_frame.txt into a PNG).
//
// Like tb_menu_colours.v, but every input the overlay has is set from the
// command line, so any screen the machine can show can be drawn -- messages,
// the rename editor, a tape at its end, the no-BASIC screen -- and the names
// come from names.hex (2048 bytes, the name RAM as sd_store fills it:
// entry n at n*8, the title bar's folder names and the drive names in the
// slots from 1024), so the pictures show real-looking files.
`timescale 1ns/1ps
`default_nettype none
module tb_manual_screens;
    reg clk = 0;
    always #18.518 clk = ~clk;
    reg rst_n = 0;
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hs, vs, fs;
    video_timing vt (.clk(clk), .rst_n(rst_n), .pal(1'b0), .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_total(v_total), .v_active(v_active), .de(de),
        .hsync_n(hs), .vsync_n(vs), .frame_start(fs));

    reg [7:0] names [0:2047];
    wire [10:0] name_addr, cg_addr;
    reg  [7:0]  name_char;
    wire [7:0]  cg_data;
    always @(posedge clk) name_char <= names[name_addr];
    coco_charrom cr (.clk(clk), .a_addr(cg_addr), .a_dout(cg_data), .b_addr(11'd0), .b_dout());

    integer level, sel, fbase, ffiles, ffirst, rows, settings, foldcat, fdepth,
            drv_have, act_drive, mk_stat, newnum, msg, no_basic,
            tape_m, tape_ix, tape_h, tape_end, rs_seen, rs_std, rs_ix,
            ren_edit, ren_pos, ren_idx, ren_fail, ren_why, cfg_present, cfg_valid,
            view_on, view_start, view_len;
    wire [9:0] view_end;
    reg [127:0] dirs;
    reg [27:0]  drv_idxs;
    reg [47:0]  ren_keys;

    wire ovl_on; wire [23:0] ovl_rgb;
    menu_overlay ovl (
        .clk(clk), .rst_n(rst_n), .hcount(hcount), .vcount(vcount), .v_active(v_active),
        .active(1'b1), .level(level[2:0]), .sel(sel[7:0]),
        .folder_base(fbase[7:0]), .folder_files(ffiles[7:0]), .first_file(ffirst[7:0]),
        .total_rows(rows[7:0]), .settings(settings[15:0]),
        .dir_bits(dirs), .fold_cat(foldcat[1:0]), .fold_depth(fdepth[1:0]),
        .drv_listed(4'hF), .tape_listed(1'b1),
        .ren_edit(ren_edit[0]), .ren_pos(ren_pos[3:0]), .ren_keys(ren_keys), .ren_idx(ren_idx[6:0]),
        .ren_fail(ren_fail[0]), .ren_why(ren_why[0]), .drv_have(drv_have[3:0]), .drv_idxs(drv_idxs),
        .act_drive(act_drive[1:0]), .mk_stat(mk_stat[1:0]), .new_num(newnum[7:0]), .msg(msg[2:0]),
        .no_basic(no_basic[0]),
        .cfg_present(cfg_present[0]), .cfg_valid(cfg_valid[0]),
        .view_on(view_on[0]), .view_ready(1'b1), .view_start(view_start[8:0]),
        .view_len(view_len[9:0]), .view_end(view_end),
        .tape_mounted(tape_m[0]), .tape_idx(tape_ix[6:0]), .tape_home(tape_h[0]), .tape_atend(tape_end[0]),
        .rs_idx(rs_ix[6:0]), .rs_seen(rs_seen[0]), .rs_std(rs_std[0]),
        .name_addr(name_addr), .name_char(name_char), .cg_addr(cg_addr), .cg_data(cg_data),
        .ovl_on(ovl_on), .ovl_rgb(ovl_rgb));

    task arg(input [8*16-1:0] name, output integer v, input integer dflt);
        reg [8*32-1:0] fmt;
        begin
            $sformat(fmt, "%0s=%%d", name);
            if (!$value$plusargs(fmt, v)) v = dflt;
        end
    endtask

    integer f, started;
    initial begin
        $readmemh("names.hex", names);
        arg("level", level, 0);   arg("sel", sel, 0);
        arg("fbase", fbase, 0);   arg("ffiles", ffiles, 0); arg("ffirst", ffirst, 1);
        arg("rows", rows, 9);     arg("settings", settings, 1);
        arg("foldcat", foldcat, 0); arg("fdepth", fdepth, 0);
        arg("drvhave", drv_have, 0); arg("actdrive", act_drive, 0);
        arg("mkstat", mk_stat, 0); arg("newnum", newnum, 3);
        arg("msg", msg, 0);       arg("nobasic", no_basic, 0);
        arg("tapem", tape_m, 0);  arg("tapeix", tape_ix, 0);
        arg("tapeh", tape_h, 1);  arg("tapeend", tape_end, 0);
        arg("rsseen", rs_seen, 0); arg("rsstd", rs_std, 0); arg("rsix", rs_ix, 0);
        arg("renedit", ren_edit, 0); arg("renpos", ren_pos, 0); arg("renidx", ren_idx, 0);
        arg("renfail", ren_fail, 0); arg("renwhy", ren_why, 0);
        arg("cfgp", cfg_present, 1); arg("cfgv", cfg_valid, 1);
        arg("viewon", view_on, 0); arg("viewstart", view_start, 0);
        arg("viewlen", view_len, 0);
        if (!$value$plusargs("dirs=%h", dirs)) dirs = 0;
        if (!$value$plusargs("drvidxs=%h", drv_idxs)) drv_idxs = 0;
        if (!$value$plusargs("renkeys=%h", ren_keys)) ren_keys = 0;
        #100 rst_n = 1;
        f = $fopen("menu_frame.txt", "w");
        started = 0;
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
`default_nettype wire
