// Page Up / Page Down in a list, and the menu opening again in TAPES.
//
//   * Page Down moves the cursor 16 rows (the rows on screen) and stops on
//     the last row; Page Up moves it back 16 and stops on row 0.  Neither
//     wraps, as the arrows do.
//   * Picking a tape closes the menu; S2 opens it again in TAPES with the
//     cursor on the same tape.  Closed from anywhere else, it opens at the
//     home page as before.
//   * Picking a disk mounts it and the menu stays OPEN, saying which drive
//     it went into; Escape leaves.  (The CoCo is not reset by a mount.)
//
// menu.v alone, with everything else tied off; 40 tapes in the list.
`timescale 1ns/1ps
`default_nettype none
module tb_menu_keys;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    // the keys as one vector, so a task can pulse one (a task's inout
    // argument is only written back when it returns: no pulse at all)
    reg  [8:0] keys = 9'd0;
    localparam MENU = 0, ESC = 1, ENTER = 2, DOWN = 3, TAPES = 4, PGUP = 5, PGDN = 6, DISKS = 7,
               S2 = 8;
    wire key_menu = keys[MENU], key_esc = keys[ESC], key_enter = keys[ENTER],
         key_down = keys[DOWN], key_tapes = keys[TAPES],
         key_pgup = keys[PGUP], key_pgdn = keys[PGDN], key_disks = keys[DISKS];

    wire menu_open, act_tape, act_mount;
    wire [2:0] msg;
    wire [2:0] level;
    wire [7:0] sel, total_rows, first_file;
    localparam L_ROOT = 3'd0, L_DISK = 3'd2, L_TAPE = 3'd3, L_SET = 3'd4;

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(keys[S2]), .btn_next_press(1'b0),
        .key_menu(key_menu), .key_up(1'b0), .key_down(key_down),
        .key_enter(key_enter), .key_esc(key_esc),
        .key_carts(1'b0), .key_disks(key_disks), .key_tapes(key_tapes), .key_prints(1'b0),
        .no_basic(1'b0),
        .key_right(1'b0), .key_pos(6'd0), .key_pos_stb(1'b0),
        .ren_ok(1'b0), .ren_err(1'b0),
        .n_total(8'd44), .b_prn(8'd44),
        .view_ready(1'b0), .view_len(10'd0), .view_more(1'b0), .view_end(10'd0), .b_disk(8'd2), .b_tape(8'd3), .b_rom(8'd43),
        .dir_bits(128'd0), .fold_cat(2'd0), .fold_depth(2'd0), .cd_busy(1'b0),
        .key_fuji(1'b0), .fuji_ok(1'b0), .act_fuji(),
        .key_rew(1'b0), .key_tend(1'b0),
        .key_pgup(key_pgup), .key_pgdn(key_pgdn),
        .set_loaded(16'h0001), .set_valid(1'b0),
        .menu_open(menu_open), .level(level), .sel(sel),
        .folder_base(), .folder_files(), .first_file(first_file),
        .total_rows(total_rows),
        .settings(), .set_save(), .vid_cycle(1'b0), .std_cycle(1'b0), .vid_next(1'b0),
        .act_idx(), .act_drive(), .act_mkdisk(), .act_load(), .act_mount(act_mount),
        .act_tape(act_tape), .act_eject(), .act_trew(), .act_tend(),
        .act_cd(), .act_cdup(), .act_cdhome(), .act_cat(),
        .act_reset(), .act_hard(), .act_basic(),
        .act_ren(), .ren_keys(), .ren_edit(), .ren_pos(), .ren_fail(),
        .msg(msg)
    );

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s (sel %0d of %0d rows, level %0d)",
                                what, sel, total_rows, level); fails = fails + 1; end
        end
    endtask
    task ms(input integer n); repeat (n * 27000) @(posedge clk); endtask
    // a key press as the top level hands it over: one clock
    task press(input integer b);
        begin @(negedge clk) keys[b] = 1'b1; @(negedge clk) keys[b] = 1'b0; repeat (4) @(posedge clk); #1; end
    endtask

    // act_tape is a one-clock pulse: catch it
    reg tape_picked = 0;
    always @(posedge clk) if (act_tape) tape_picked <= 1'b1;
    reg disk_picked = 0;
    always @(posedge clk) if (act_mount) disk_picked <= 1'b1;

    integer k, last;
    initial begin
        repeat (8) @(posedge clk); #1; rst_n = 1;
        ms(2100);                                   // past the boot guard

        press(MENU);
        check(menu_open && level == L_ROOT && sel == 0, "F12 opens it at the home page");
        press(MENU);
        check(!menu_open, "and F12 again closes it");
        press(S2);
        check(menu_open && level == L_ROOT && sel == 0, "S2 opens it at the home page");
        press(TAPES);
        check(level == L_TAPE && sel == 0, "the TAPES shortcut: the list, row 0");
        last = total_rows - 1;
        check(total_rows > 32, "40 tapes: more than two pages");

        $display("Page Down");
        press(PGDN); check(sel == 16, "one page: row 16");
        press(PGDN); check(sel == 32, "two: row 32");
        press(PGDN); check(sel == last, "the third stops on the last row");
        press(PGDN); check(sel == last, "and stays there: no wrap");
        $display("Page Up");
        press(PGUP); check(sel == last - 16, "one page back");
        press(PGUP); press(PGUP);
        check(sel == 0, "and on to row 0, not past it");
        press(PGUP); check(sel == 0, "staying there: no wrap");

        $display("picking a tape, and opening the menu again");
        for (k = 0; k < 20; k = k + 1) press(DOWN);
        check(sel == 20, "the cursor on row 20");
        press(ENTER);
        check(tape_picked && !menu_open, "Enter mounts it and closes the menu");
        ms(1);
        press(S2);
        check(menu_open && level == L_TAPE && sel == 20,
              "S2 opens it again in TAPES, on the same tape");
        press(MENU);
        check(!menu_open, "F12 in TAPES closes it");
        press(S2);
        check(menu_open && level == L_TAPE, "(open again, in TAPES)");
        press(ESC);
        check(level == L_ROOT, "Escape: the home page");
        press(ESC);
        check(!menu_open, "and Escape again closes it there");
        press(S2);
        check(menu_open && level == L_ROOT && sel == 0,
              "closed from the home page, S2 opens it there");

        $display("picking a disk: the menu stays open");
        press(DISKS);
        check(level == L_DISK, "the DISKS shortcut: the disk list");
        for (k = 0; k < 8 && sel != first_file; k = k + 1) press(DOWN);
        check(sel == first_file, "the cursor on the disk");
        press(ENTER);
        check(disk_picked, "Enter mounts it");
        check(menu_open && level == L_DISK && sel == first_file,
              "and the menu stays open, on the same disk");
        check(msg == 3'd3, "saying DISK MOUNTED ON DRIVE n");
        press(MENU);
        check(!menu_open, "F12 in DISKS closes it");
        press(DISKS);
        check(menu_open && level == L_DISK, "(the DISKS shortcut opens it again)");
        press(ESC);
        check(menu_open && level == L_ROOT, "Escape: the home page");
        press(ESC);
        check(!menu_open, "and Escape again: back to the CoCo");

        if (fails == 0) $display("\nMENU KEYS ALL PASSED");
        else $display("\n%0d FAILED", fails);
        $finish;
    end
endmodule
`default_nettype wire
