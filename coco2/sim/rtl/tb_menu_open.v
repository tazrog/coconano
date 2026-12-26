// When does the menu put itself on screen?
//
// The rule, from 260920.05a: a machine that found a BASIC boots straight into
// it and never shows this; a machine that did not shows it, on the home page
// (whose message row says there is no BASIC -- the ROM list it used to open
// on went on 2026-11-30), and takes it away again the moment a ROM turns up.  menu.v alone, with
// everything else tied off.
`timescale 1ns/1ps
`default_nettype none
module tb_menu_open;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg no_basic = 1;
    reg key_menu = 0, key_esc = 0;

    wire menu_open;
    wire [2:0] level;
    localparam L_ROOT = 3'd0;

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(1'b0), .btn_next_press(1'b0),
        .key_menu(key_menu), .key_up(1'b0), .key_down(1'b0),
        .key_enter(1'b0), .key_esc(key_esc),
        .key_carts(1'b0), .key_disks(1'b0), .key_tapes(1'b0), .key_prints(1'b0),
        .no_basic(no_basic),
        .key_right(1'b0), .key_pos(6'd0), .key_pos_stb(1'b0),
        .ren_ok(1'b0), .ren_err(1'b0),
        .n_total(8'd6), .b_prn(8'd6),
        .view_ready(1'b0), .view_len(10'd0), .view_more(1'b0), .view_end(10'd0), .b_disk(8'd2), .b_tape(8'd3), .b_rom(8'd4),
        .dir_bits(128'd0), .fold_cat(2'd0), .fold_depth(2'd0), .cd_busy(1'b0),
        .key_fuji(1'b0), .fuji_ok(1'b0), .act_fuji(),
        .key_rew(1'b0),
        .set_loaded(16'h0001), .set_valid(1'b0),
        .menu_open(menu_open), .level(level), .sel(),
        .folder_base(), .folder_files(), .first_file(), .total_rows(),
        .settings(), .set_save(), .vid_cycle(1'b0), .std_cycle(1'b0), .vid_next(1'b0),
        .act_idx(), .act_drive(), .act_mkdisk(), .act_load(), .act_mount(),
        .act_tape(), .act_eject(),
        .act_cd(), .act_cdup(), .act_cdhome(), .act_cat(),
        .act_reset(), .act_hard(), .act_basic(),
        .act_ren(), .ren_keys(), .ren_edit(), .ren_pos(), .ren_fail(),
        .msg()
    );

    integer fails = 0;
    task check(input cond, input [8*64-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask

    // one simulated millisecond
    task ms(input integer n); repeat (n * 27000) @(posedge clk); endtask

    initial begin
        // ---- a card WITH a BASIC: the menu must never appear -------------
        no_basic = 0;
        repeat (8) @(posedge clk); #1; rst_n = 1;
        ms(500);
        check(!menu_open, "with a BASIC, nothing on screen after half a second");
        ms(2000);
        check(!menu_open, "nor after two and a half, past the boot guard");
        @(negedge clk) key_menu = 1; @(negedge clk) key_menu = 0; ms(1);   // one clock edge, as the keyboard sends it
        check(menu_open && level == L_ROOT, "F12 still opens it, at the home page");
        @(negedge clk) key_menu = 1; @(negedge clk) key_menu = 0; ms(1);   // one clock edge, as the keyboard sends it
        check(!menu_open, "and F12 again closes it");

        // ---- a card with NO BASIC ----------------------------------------
        rst_n = 0; repeat (8) @(posedge clk); #1;
        no_basic = 1; rst_n = 1;
        ms(500);
        check(!menu_open, "with no BASIC, still nothing during the boot guard");
        ms(2000);
        check(menu_open, "but it puts itself up once the guard is over");
        check(level == L_ROOT, "on the home page, under the no-BASIC notice");
        @(negedge clk) key_menu = 1; @(negedge clk) key_menu = 0; ms(1);   // one clock edge, as the keyboard sends it
        check(menu_open && level == L_ROOT, "F12 cannot close it: there is nothing to go back to");

        // ---- and a ROM turns up ------------------------------------------
        no_basic = 0; ms(1);
        check(!menu_open, "and takes itself away the moment a ROM is loaded");
        ms(100);
        check(!menu_open, "staying away");
        @(negedge clk) key_menu = 1; @(negedge clk) key_menu = 0; ms(1);   // one clock edge, as the keyboard sends it
        check(menu_open && level == L_ROOT, "F12 works normally afterwards");

        if (fails == 0) $display("\nMENU ALL PASSED");
        else $display("\n%0d FAILED", fails);
        $finish;
    end
endmodule
`default_nettype wire
