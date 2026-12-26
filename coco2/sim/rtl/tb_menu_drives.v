// RIGHT and LEFT on a disk in DISKS, and R for rename.
//
//   * RIGHT on a disk in no drive mounts it in the first empty drive.
//   * RIGHT on a disk already in drive n moves it to drive n+1 -- an eject
//     from n, then a mount into n+1 -- and drive 3 goes round to drive 0.
//   * LEFT ejects it from its drive; LEFT on a disk in no drive does nothing.
//   * There is no EJECT DISK row (2026-11-30): the files start on row 3, and
//     LEFT on the DRIVE row ejects the drive it shows.
//   * RIGHT and LEFT do nothing outside DISKS.
//   * R opens the rename editor empty; another letter opens it with that
//     letter in; RIGHT no longer opens it.
//
// menu.v alone, with a small model of sd_store's drives; 4 disks listed.
`timescale 1ns/1ps
`default_nettype none
module tb_menu_drives;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg  [8:0] keys = 9'd0;
    localparam MENU = 0, ESC = 1, DOWN = 2, DISKS = 3, RIGHT = 4, LEFT = 5, CARTS = 6,
               UP = 7, ENTER = 8;
    reg  [5:0] key_pos = 6'd0;
    reg        key_pos_stb = 1'b0;

    wire menu_open, act_mount, act_eject, ren_edit;
    wire [3:0] ren_pos;
    wire [1:0] act_drive;
    wire [6:0] act_idx;
    wire [2:0] level;
    wire [7:0] sel, total_rows, first_file;

    // sd_store, as far as the drives go: a mount lands a little later
    reg  [3:0] drv_have = 4'd0;
    reg  [6:0] drv_idx [0:3];
    integer mounts = 0, ejects = 0;
    reg  [1:0] last_mount_drv, last_eject_drv;
    always @(posedge clk) begin
        if (act_eject) begin
            drv_have[act_drive] <= 1'b0;
            ejects = ejects + 1; last_eject_drv = act_drive;
        end
        if (act_mount) begin
            drv_have[act_drive] <= 1'b1;
            drv_idx[act_drive]  <= act_idx;
            mounts = mounts + 1; last_mount_drv = act_drive;
        end
    end

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(1'b0), .btn_next_press(1'b0),
        .key_menu(keys[MENU]), .key_up(keys[UP]), .key_down(keys[DOWN]),
        .key_enter(keys[ENTER]), .key_esc(keys[ESC]),
        .key_carts(keys[CARTS]), .key_disks(keys[DISKS]), .key_tapes(1'b0), .key_prints(1'b0),
        .no_basic(1'b0),
        .key_right(keys[RIGHT]), .key_left(keys[LEFT]),
        .key_pos(key_pos), .key_pos_stb(key_pos_stb),
        .ren_ok(1'b0), .ren_err(1'b0),
        .n_total(8'd12), .b_prn(8'd12),
        .view_ready(1'b0), .view_len(10'd0), .view_more(1'b0), .view_end(10'd0), .b_disk(8'd2), .b_tape(8'd6), .b_rom(8'd12),
        .dir_bits(128'd0), .fold_cat(2'd0), .fold_depth(2'd0), .cd_busy(1'b0),
        .key_fuji(1'b0), .fuji_ok(1'b0), .act_fuji(),
        .key_rew(1'b0), .key_tend(1'b0),
        .drv_have(drv_have),
        .drv_idxs({drv_idx[3], drv_idx[2], drv_idx[1], drv_idx[0]}),
        .drv_listed(4'hF),
        .key_pgup(1'b0), .key_pgdn(1'b0),
        .set_loaded(16'h0001), .set_valid(1'b0),
        .menu_open(menu_open), .level(level), .sel(sel),
        .folder_base(), .folder_files(), .first_file(first_file),
        .total_rows(total_rows),
        .settings(), .set_save(), .vid_cycle(1'b0), .std_cycle(1'b0), .vid_next(1'b0),
        .act_idx(act_idx), .act_drive(act_drive), .act_mkdisk(), .act_load(), .act_mount(act_mount),
        .act_tape(), .act_eject(act_eject), .act_trew(), .act_tend(),
        .act_cd(), .act_cdup(), .act_cdhome(), .act_cat(),
        .act_reset(), .act_hard(), .act_basic(), .act_ren(), .ren_keys(), .ren_edit(ren_edit), .ren_pos(ren_pos), .ren_fail(),
        .msg(), .boot_guard()
    );

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s (sel %0d, level %0d, have %b, drive %0d)",
                                what, sel, level, drv_have, act_drive); fails = fails + 1; end
        end
    endtask
    task ms(input integer n); repeat (n * 27000) @(posedge clk); endtask
    task press(input integer b);
        begin @(negedge clk) keys[b] = 1'b1; @(negedge clk) keys[b] = 1'b0; repeat (4) @(posedge clk); #1; end
    endtask
    task type_pos(input [5:0] p);
        begin key_pos = p; key_pos_stb = 1'b1; @(posedge clk); #1; key_pos_stb = 1'b0;
              repeat (4) @(posedge clk); #1; end
    endtask
    // in drive d, holding the disk at entry e
    function in_drive(input integer d, input integer e);
        in_drive = drv_have[d] && (drv_idx[d] == e);
    endfunction

    integer m0, e0;
    initial begin
        repeat (8) @(posedge clk); #1; rst_n = 1;
        ms(2100);                                   // past the boot guard

        press(MENU);
        press(DISKS);
        check(level == 3'd2, "DISKS");
        check(first_file == 8'd3 && total_rows == 8'd7,
              "BACK, DRIVE, NEW BLANK DISK, then the 4 disks: no EJECT row");
        while (sel != first_file) press(DOWN);      // the first disk, entry 2

        $display("RIGHT on a disk in no drive");
        press(RIGHT);
        check(in_drive(0, 2) && drv_have == 4'b0001, "goes into drive 0");
        check(menu_open, "the menu stays open");
        $display("RIGHT again: round the drives");
        press(RIGHT);
        check(in_drive(1, 2) && drv_have == 4'b0010, "out of drive 0, into drive 1");
        check(last_eject_drv == 0 && last_mount_drv == 1, "an eject from 0, then a mount into 1");
        press(RIGHT);
        check(in_drive(2, 2) && drv_have == 4'b0100, "drive 2");
        press(RIGHT);
        check(in_drive(3, 2) && drv_have == 4'b1000, "drive 3");
        press(RIGHT);
        check(in_drive(0, 2) && drv_have == 4'b0001, "drive 3 goes round to drive 0");

        $display("a second disk goes into the first empty drive");
        press(DOWN);                                // entry 3
        press(RIGHT);
        check(in_drive(0, 2) && in_drive(1, 3), "disk 1 stays in 0, disk 2 into 1");

        $display("LEFT ejects");
        press(LEFT);
        check(drv_have == 4'b0001 && last_eject_drv == 1, "disk 2 out of drive 1, disk 1 kept");
        e0 = ejects;
        press(LEFT);
        check(ejects == e0, "LEFT on a disk in no drive: nothing");

        $display("LEFT on the DRIVE row ejects the drive it shows");
        while (sel != 8'd1) press(UP);
        // the DRIVE row shows act_drive, which the last eject left at 1;
        // Enter steps it round to 0, the drive holding disk 1
        while (act_drive != 2'd0) press(ENTER);
        check(drv_have == 4'b0001, "drive 0 still holds disk 1");
        press(LEFT);
        check(drv_have == 4'b0000 && last_eject_drv == 0, "LEFT on DRIVE 0 empties drive 0");
        check(menu_open && level == 3'd2 && sel == 8'd1, "and stays on the DRIVE row");
        press(DOWN);                                // NEW BLANK DISK
        e0 = ejects;
        press(LEFT);
        check(ejects == e0, "LEFT on NEW BLANK DISK: nothing");

        $display("not outside DISKS");
        m0 = mounts; e0 = ejects;
        press(CARTS);
        press(DOWN); press(DOWN);
        press(RIGHT); press(LEFT);
        check(mounts == m0 && ejects == e0, "RIGHT / LEFT in CARTS do nothing");
        check(!ren_edit, "and RIGHT does not open the rename editor");

        $display("R renames");
        type_pos(6'd18);
        check(ren_edit && ren_pos == 0, "R opens the editor, empty");
        press(ESC);
        check(!ren_edit, "Escape cancels");
        type_pos(6'd1);
        check(ren_edit && ren_pos == 1, "typing A opens it with the A in");
        press(ESC);

        if (fails == 0) $display("PASS"); else $display("FAILED: %0d", fails);
        $finish;
    end
endmodule

`default_nettype wire
