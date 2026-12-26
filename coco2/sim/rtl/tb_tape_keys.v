// F6 and F8 work the tape deck at any time: menu closed, or open on any page,
// and without changing what the menu is doing.
// menu.v alone, with everything else tied off.
`timescale 1ns/1ps
`default_nettype none
module tb_tape_keys;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg set_valid = 0;
    // the keys as one vector, so a task can pulse one
    reg  [8:0] keys = 9'd0;
    localparam MENU = 0, ESC = 1, ENTER = 2, DOWN = 3, UP = 4, SETTS = 5, CARTS = 6, REW = 7, TEND = 8;
    reg vid_cycle = 0;

    wire [15:0] settings;
    wire set_save, menu_open;
    wire [2:0] level;
    wire [7:0] sel;
    wire [2:0] msg;
    wire act_trew, act_tend;
    localparam L_ROOT = 3'd0, L_CART = 3'd1, L_SET = 3'd4;

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(1'b0), .btn_next_press(1'b0),
        .key_menu(keys[MENU]), .key_up(keys[UP]), .key_down(keys[DOWN]),
        .key_enter(keys[ENTER]), .key_esc(keys[ESC]),
        .key_carts(keys[CARTS]), .key_disks(1'b0), .key_tapes(1'b0), .key_prints(1'b0),
        .key_fuji(1'b0), .fuji_ok(1'b0), .act_fuji(),
        .key_rew(keys[REW]), .key_tend(keys[TEND]), .key_pgup(1'b0), .key_pgdn(1'b0),
        .no_basic(1'b0),
        .key_right(1'b0), .key_pos(6'd0), .key_pos_stb(1'b0),
        .ren_ok(1'b0), .ren_err(1'b0),
        .n_total(8'd6), .b_prn(8'd6),
        .view_ready(1'b0), .view_len(10'd0), .view_more(1'b0), .view_end(10'd0), .b_disk(8'd2), .b_tape(8'd3), .b_rom(8'd4),
        .dir_bits(128'd0), .fold_cat(2'd0), .fold_depth(2'd0), .cd_busy(1'b0),
        .set_loaded(16'h0001), .set_valid(set_valid),
        .menu_open(menu_open), .level(level), .sel(sel),
        .folder_base(), .folder_files(), .first_file(), .total_rows(),
        .settings(settings), .set_save(set_save), .vid_cycle(vid_cycle), .std_cycle(1'b0), .vid_next(1'b0),
        .act_idx(), .act_drive(), .act_mkdisk(), .act_load(), .act_mount(),
        .act_tape(), .act_trew(act_trew), .act_tend(act_tend), .act_eject(),
        .act_cd(), .act_cdup(), .act_cdhome(), .act_cat(),
        .act_reset(), .act_hard(), .act_basic(), .act_ren(), .ren_keys(), .ren_edit(), .ren_pos(), .ren_fail(),
        .msg(msg), .boot_guard()
    );

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask
    task us(input integer n); repeat (n * 27) @(posedge clk); endtask
    task press(input integer k); begin @(negedge clk) keys[k] = 1; @(negedge clk) keys[k] = 0; us(5); end endtask
    // SETTINGS has no key of its own on the CoCo 2: F12 to the home page
    // (closing the menu first if it is open), down to it, Enter
    task open_settings;
        begin
            if (menu_open) press(MENU);
            press(MENU);
            repeat (4) press(DOWN);             // row 4, SETTINGS
            press(ENTER);
        end
    endtask

    integer rews = 0, tends = 0;
    always @(posedge clk) begin if (act_trew) rews = rews + 1; if (act_tend) tends = tends + 1; end

    task both(input [8*48-1:0] where);
        begin
            rews = 0; tends = 0;
            press(REW);  check(rews == 1 && tends == 0, {where, ": F6 rewinds"});
            press(TEND); check(tends == 1 && rews == 1, {where, ": F8 fast-forwards"});
        end
    endtask

    initial begin
        repeat (8) @(posedge clk); #1; rst_n = 1;
        us(10); set_valid = 1; us(10);
        force dut.boot_hold = 27'd0; us(1); release dut.boot_hold;

        both("menu closed");
        check(!menu_open, "  and the menu stays closed");
        press(MENU);                             // F12: the home page
        both("home page");
        check(menu_open && level == L_ROOT && sel == 8'd0, "  and the menu stays where it was");
        press(CARTS);
        both("CARTS");
        check(level == L_CART, "  still in CARTS");
        open_settings; press(DOWN);
        both("SETTINGS");
        check(level == L_SET && sel == 8'd1, "  still on ARTIFACT COLOR, nothing changed");
        check(settings == 16'h0001, "  no setting touched");
        if (fails == 0) $display("\nTAPE KEYS ALL PASSED");
        else $display("\n%0d FAILED", fails);
        $finish;
    end
endmodule
`default_nettype wire
