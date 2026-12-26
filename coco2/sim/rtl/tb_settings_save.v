// SETTINGS saves on leave.  A row changes the live value at once, but
// COCO2.CFG is written once, when the page is left, and only if a row was
// changed:
//   * changing rows writes nothing while the page is open
//   * < BACK, Escape, F12, a shortcut key or closing the menu each make one
//     save, with SETTINGS SAVED shown, and the value saved is the live one
//   * leaving with nothing changed makes none
//   * an S2 hold saves at once (the blind recovery), and the page left
//     afterwards adds no second save
// menu.v alone, with everything else tied off.
`timescale 1ns/1ps
`default_nettype none
module tb_settings_save;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg set_valid = 0;
    // the keys as one vector, so a task can pulse one
    reg  [6:0] keys = 7'd0;
    localparam MENU = 0, ESC = 1, ENTER = 2, DOWN = 3, UP = 4, SETTS = 5, CARTS = 6;
    reg vid_cycle = 0;

    wire [15:0] settings;
    wire set_save, menu_open;
    wire [2:0] level;
    wire [7:0] sel;
    wire [2:0] msg;
    localparam L_ROOT = 3'd0, L_CART = 3'd1, L_SET = 3'd4;

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(1'b0), .btn_next_press(1'b0),
        .key_menu(keys[MENU]), .key_up(keys[UP]), .key_down(keys[DOWN]),
        .key_enter(keys[ENTER]), .key_esc(keys[ESC]),
        .key_carts(keys[CARTS]), .key_disks(1'b0), .key_tapes(1'b0), .key_prints(1'b0),
        .key_fuji(1'b0), .fuji_ok(1'b0), .act_fuji(),
        .key_rew(1'b0), .key_tend(1'b0), .key_pgup(1'b0), .key_pgdn(1'b0),
        .no_basic(1'b0),
        .key_right(1'b0), .key_pos(6'd0), .key_pos_stb(1'b0),
        .ren_ok(1'b0), .ren_err(1'b0),
        .n_total(8'd6), .b_prn(8'd6),
        .view_ready(1'b0), .view_len(10'd0), .view_more(1'b0), .view_end(10'd0), .b_disk(8'd2), .b_tape(8'd3), .b_rom(8'd4),
        .dir_bits(128'd0), .fold_cat(2'd0), .fold_depth(2'd0), .cd_busy(1'b0),
        .set_loaded(16'hC001), .set_valid(set_valid),   // SPEED POKE R1 from an old card
        .menu_open(menu_open), .level(level), .sel(sel),
        .folder_base(), .folder_files(), .first_file(), .total_rows(),
        .settings(settings), .set_save(set_save), .vid_cycle(vid_cycle), .std_cycle(1'b0), .vid_next(1'b0),
        .act_idx(), .act_drive(), .act_mkdisk(), .act_load(), .act_mount(),
        .act_tape(), .act_trew(), .act_tend(), .act_eject(),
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

    integer saves = 0;
    reg [15:0] saved_val;
    always @(posedge clk) if (set_save) begin saves = saves + 1; saved_val = settings; end

    // into SETTINGS, onto ARTIFACT COLOR (row 1)
    task to_art; begin open_settings; press(DOWN); end endtask

    initial begin
        repeat (8) @(posedge clk); #1; rst_n = 1;
        us(10); set_valid = 1; us(10);
        check(settings[15:14] == 2'd0 && settings[1:0] == 2'd1,
              "an old card's SPEED POKE (bits 15:14) is masked off: the row is gone");
        // past the two-second boot guard without simulating it
        force dut.boot_hold = 27'd0; us(1); release dut.boot_hold;
        check(settings == 16'h0001, "loaded: artifact phase A");

        // --- changes, then < BACK --------------------------------------
        saves = 0;
        to_art;
        check(menu_open && level == L_SET && sel == 8'd1, "SETTINGS open on ARTIFACT COLOR");
        press(ENTER); press(ENTER);              // A -> B -> OFF
        check(settings[1:0] == 2'd0, "two presses: artifact OFF, live at once");
        press(DOWN); press(ENTER);               // ASPECT -> 16:9
        check(settings[2] == 1'b1, "aspect 16:9, live at once");
        check(saves == 0, "nothing written while the page is open");
        while (sel != 8'd0) press(UP);           // to row 0, < BACK
        check(sel == 8'd0, "on < BACK");
        press(ENTER);
        check(level == L_ROOT, "< BACK: the home page");
        check(saves == 1, "leaving: one save");
        check(saved_val == settings && settings[1:0] == 2'd0 && settings[2],
              "  of the live value");
        check(msg == dut.MSG_SAVED, "  and SETTINGS SAVED shown");

        // --- nothing changed, then Escape ------------------------------
        saves = 0;
        to_art; press(ESC);
        check(level == L_ROOT && saves == 0, "Escape with nothing changed: no save");

        // --- change, then Escape ---------------------------------------
        to_art; press(ENTER); press(ESC);
        check(saves == 1, "change, Escape: one save");

        // --- change, then F12 (closes the menu) ------------------------
        saves = 0;
        to_art; press(ENTER); press(MENU);
        check(!menu_open && saves == 1, "change, F12 closes the menu: one save");
        press(MENU);
        check(menu_open && level == L_ROOT && sel == 8'd0, "F12 opens it again, at the home page");
        press(ESC);

        // --- change, then a shortcut to CARTS --------------------------
        saves = 0;
        to_art; press(ENTER); press(CARTS);
        check(level == L_CART && saves == 1, "change, F1 to CARTS: one save");

        // --- change, then the menu closed from the home page -----------
        // (the page is left first; closing from the root is the same leave)
        saves = 0;
        to_art; press(ENTER); press(ESC); press(ESC);
        check(!menu_open && saves == 1, "change, back and closed: one save");

        // --- the S2 hold saves at once, and leaving adds nothing ------
        saves = 0;
        to_art; press(ENTER);                    // dirty
        #1 vid_cycle = 1; @(posedge clk); #1 vid_cycle = 0; us(5);
        check(saves == 1, "S2 hold: saved at once, with the change made before it");
        check(saved_val == settings, "  the live value");
        while (sel != 8'd0) press(UP);           // to < BACK
        press(ENTER);
        check(level == L_ROOT && saves == 1, "leaving after the hold: no second save");

        if (fails == 0) $display("\nSETTINGS SAVE ALL PASSED");
        else $display("\n%0d FAILED", fails);
        $finish;
    end
endmodule
`default_nettype wire
