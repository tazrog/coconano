// PRINTS and its viewer, in menu.v.
//
//   * Print Screen goes straight to PRINTS; the root row PRINTS opens it too, and
//     Escape from it lands back on that row.
//   * Enter on a print job opens the viewer on page 0 and asks sd_store for
//     it (view_req).
//   * DOWN carries on from where the screen stopped (view_end) while the
//     page has more; at the page's end it asks for the next page, if any.
//   * UP goes back to the top of the page, then to the page before.
//   * Escape closes the viewer, back on the list; F12 closes the menu.
//   * No rename in PRINTS: R and other letters do nothing.
//   * SETTINGS is a row only: rows renumbered without KEYBOARD LAYOUT.
//
// menu.v alone.  The catalogue: 3 prints at entries 6-8 (b_prn 6, n_total 9).
// sd_store and the overlay are modelled: a page is "ready" a few clocks after
// view_req, and view_end advances 200 bytes a screen.
`timescale 1ns/1ps
`default_nettype none
module tb_menu_prints;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg  [9:0] keys = 10'd0;
    localparam MENU = 0, ESC = 1, ENTER = 2, DOWN = 3, UP = 4, PRINTS = 5, RIGHT = 6, LEFT = 7;
    reg  [5:0] key_pos = 6'd0;
    reg        key_pos_stb = 1'b0;

    wire menu_open, ren_edit, view_on, view_req;
    wire [7:0] view_page;
    wire [8:0] view_start;
    wire [6:0] act_idx;
    wire [2:0] level;
    wire [7:0] sel, total_rows, first_file, folder_base, folder_files;

    // sd_store's side: a 1300-byte file is pages of 512, 512, 276
    reg        view_ready = 0;
    reg  [9:0] view_len = 0;
    reg        view_more = 0;
    integer    reqs = 0, ready_in = 0;
    localparam FILE = 1300;
    always @(posedge clk) begin
        if (view_req) begin
            reqs = reqs + 1; view_ready <= 0; ready_in = 20;
        end else if (ready_in > 0) begin
            ready_in = ready_in - 1;
            if (ready_in == 0) begin
                view_ready <= 1;
                view_len   <= (FILE - view_page * 512 >= 512) ? 10'd512 : (FILE - view_page * 512);
                view_more  <= (FILE > (view_page + 1) * 512);
            end
        end
    end
    // the overlay's side: 200 bytes a screen, stopping at the page's end
    wire [9:0] view_end = ({1'b0, view_start} + 10'd200 > view_len) ? view_len
                                                                     : ({1'b0, view_start} + 10'd200);

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(1'b0), .btn_next_press(1'b0),
        .key_menu(keys[MENU]), .key_up(keys[UP]), .key_down(keys[DOWN]),
        .key_enter(keys[ENTER]), .key_esc(keys[ESC]),
        .key_carts(1'b0), .key_disks(1'b0), .key_tapes(1'b0), .key_prints(keys[PRINTS]),
        .no_basic(1'b0),
        .key_right(keys[RIGHT]), .key_left(keys[LEFT]),
        .key_pos(key_pos), .key_pos_stb(key_pos_stb),
        .ren_ok(1'b0), .ren_err(1'b0),
        .n_total(8'd9), .b_prn(8'd6),
        .view_ready(view_ready), .view_len(view_len), .view_more(view_more), .view_end(view_end),
        .view_on(view_on), .view_req(view_req), .view_page(view_page), .view_start(view_start),
        .b_disk(8'd2), .b_tape(8'd3), .b_rom(8'd4), .dir_bits(128'd0), .fold_cat(2'd0), .fold_depth(2'd0), .cd_busy(1'b0),
        .key_fuji(1'b0), .fuji_ok(1'b0), .act_fuji(),
        .key_rew(1'b0), .key_tend(1'b0),
        .drv_have(4'd0), .drv_idxs(28'd0), .drv_listed(4'h0),
        .key_pgup(1'b0), .key_pgdn(1'b0),
        .set_loaded(16'h0001), .set_valid(1'b0),
        .menu_open(menu_open), .level(level), .sel(sel),
        .folder_base(folder_base), .folder_files(folder_files), .first_file(first_file),
        .total_rows(total_rows),
        .settings(), .set_save(), .vid_cycle(1'b0), .std_cycle(1'b0), .vid_next(1'b0),
        .act_idx(act_idx), .act_drive(), .act_mkdisk(), .act_load(), .act_mount(),
        .act_tape(), .act_eject(), .act_trew(), .act_tend(),
        .act_cd(), .act_cdup(), .act_cdhome(), .act_cat(),
        .act_reset(), .act_hard(), .act_basic(), .act_ren(), .ren_keys(), .ren_edit(ren_edit), .ren_pos(), .ren_fail(),
        .msg(), .boot_guard()
    );

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s (level %0d sel %0d view %b page %0d start %0d)",
                                what, level, sel, view_on, view_page, view_start); fails = fails + 1; end
        end
    endtask
    task ms(input integer n); repeat (n * 27000) @(posedge clk); endtask
    task press(input integer b);
        begin @(negedge clk) keys[b] = 1'b1; @(negedge clk) keys[b] = 1'b0; repeat (40) @(posedge clk); #1; end
    endtask
    task type_pos(input [5:0] p);
        begin key_pos = p; key_pos_stb = 1'b1; @(posedge clk); #1; key_pos_stb = 1'b0;
              repeat (4) @(posedge clk); #1; end
    endtask

    integer r0;
    initial begin
        repeat (8) @(posedge clk); #1; rst_n = 1;
        ms(2100);                                   // past the boot guard

        $display("Print Screen and the list");
        press(PRINTS);
        check(menu_open && level == 3'd5 && sel == 0, "Print Screen opens PRINTS");
        check(folder_base == 6 && folder_files == 3 && first_file == 1 && total_rows == 4,
              "three print jobs, after < BACK");
        press(ESC);
        check(level == 3'd0 && sel == 5, "Escape: home, on the PRINTS row");
        press(ENTER);
        check(level == 3'd5, "Enter on the PRINTS row opens it");
        press(DOWN); press(DOWN);
        type_pos(6'd18); type_pos(6'd1);
        check(!ren_edit, "no rename in PRINTS, by R or by typing");

        $display("the viewer");
        r0 = reqs;
        press(ENTER);
        check(view_on && act_idx == 7 && view_page == 0 && view_start == 0 && reqs == r0 + 1,
              "Enter on the second job: the viewer, page 0 asked for");
        press(DOWN);
        check(view_page == 0 && view_start == 200, "DOWN: on from where the screen stopped");
        press(DOWN);
        check(view_start == 400, "and again");
        press(DOWN);
        check(view_page == 1 && view_start == 0 && reqs == r0 + 2, "at the page's end: the next page");
        press(DOWN); press(DOWN); press(DOWN);
        check(view_page == 2 && view_start == 0 && reqs == r0 + 3, "and on to the last page");
        press(DOWN); press(DOWN);
        check(view_page == 2 && reqs == r0 + 3, "past the end of the file: nothing more");
        press(UP);
        check(view_page == 2 && view_start == 0, "UP: the top of the page");
        press(UP);
        check(view_page == 1 && view_start == 0 && reqs == r0 + 4, "UP again: the page before");
        press(ESC);
        check(!view_on && level == 3'd5 && sel == 2, "Escape: back on the list, same job");
        press(ENTER); press(MENU);
        check(!view_on && !menu_open, "F12 from the viewer: the menu closes");

        $display("SETTINGS without KEYBOARD LAYOUT or SPEED POKE, and no ROM SETS");
        press(MENU);
        check(menu_open && level == 3'd0 && sel == 0, "F12 opens it at the home page");
        check(total_rows == 9, "the home page: nine rows, ROM SETS gone");
        press(UP); press(UP); press(UP); press(UP); press(UP);   // 0 -> 8,7,6,5,4
        check(sel == 4, "the SETTINGS row");
        press(ENTER);
        check(level == 3'd4 && total_rows == 7, "SETTINGS: < BACK and six rows");

        if (fails == 0) $display("PRINTS ALL PASSED"); else $display("FAILED: %0d", fails);
        $finish;
    end
endmodule

`default_nettype wire
