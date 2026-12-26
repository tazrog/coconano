// S1 and S2: taps and holds, through buttons.v's button_tap into menu.v.
// A tap (let go before the hold time) is the menu's: S2 opens and selects, S1
// moves on.  A hold is only a hold: S2 steps to the next of the four display
// modes (bits 13 and 4), S1 switches 480p NTSC / 576p PAL (bit 4), each saved, and the press that
// began it does nothing -- so each hold steps on once, every time.  The
// hold time is 1 ms here (1.5 s on the board), and the
// button tick 1 us (1 ms).  Then the CoCo Nano board's DISPLAY button: each
// press steps through HDMI 480p, HDMI 576p, MONITOR 480p, MONITOR 576p,
// as an S2 hold does.
`timescale 1ns/1ps
`default_nettype none
module tb_buttons_hold;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg no_basic = 0;
    reg key_menu = 0, key_esc = 0;
    reg set_valid = 0;
    reg s1 = 0, s2 = 0;                      // the debounced levels
    reg vid_next = 0;                        // the DISPLAY button's press pulse
    wire s1_tap, s2_tap, vid_cycle, std_cycle;
    // The ticks are 1 us here (1 ms on the board), so 1000 of them still
    // make the 1 ms hold this bench has always used.
    wire tick;
    button_ms_tick #(.CLK_HZ(27_000)) tk (.clk(clk), .rst_n(rst_n), .tick(tick));
    wire [15:0] settings;
    wire set_save, menu_open;
    wire [2:0] level;
    wire [7:0] sel;

    button_tap #(.HOLD_N(1000)) t1 (.clk(clk), .rst_n(rst_n), .tick(tick), .level(s1), .tap(s1_tap), .hold(std_cycle));
    button_tap #(.HOLD_N(1000)) t2 (.clk(clk), .rst_n(rst_n), .tick(tick), .level(s2), .tap(s2_tap), .hold(vid_cycle));

    menu dut (
        .clk(clk), .rst_n(rst_n),
        .btn_menu_press(s2_tap), .btn_next_press(s1_tap),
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
        .set_loaded(16'h0001), .set_valid(set_valid),
        .menu_open(menu_open), .level(level), .sel(sel),
        .folder_base(), .folder_files(), .first_file(), .total_rows(),
        .settings(settings), .set_save(set_save), .vid_cycle(vid_cycle), .std_cycle(std_cycle), .vid_next(vid_next),
        .act_idx(), .act_drive(), .act_mkdisk(), .act_load(), .act_mount(),
        .act_tape(), .act_eject(),
        .act_cd(), .act_cdup(), .act_cdhome(), .act_cat(),
        .act_reset(), .act_hard(), .act_basic(),
        .act_ren(), .ren_keys(), .ren_edit(), .ren_pos(), .ren_fail(),
        .msg()
    );

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask
    task ms(input integer n); repeat (n * 27000) @(posedge clk); endtask
    task us(input integer n); repeat (n * 27) @(posedge clk); endtask
    integer saves = 0;
    always @(posedge clk) if (set_save) saves = saves + 1;
    task tap2;  begin s2 = 1; us(200); s2 = 0; us(200); end endtask
    task tap1;  begin s1 = 1; us(200); s1 = 0; us(200); end endtask
    task hold2; begin s2 = 1; ms(3); s2 = 0; us(200); end endtask
    task hold1; begin s1 = 1; ms(3); s1 = 0; us(200); end endtask
    reg [7:0] was;

    initial begin
        repeat (8) @(posedge clk); #1; rst_n = 1;
        ms(1); set_valid = 1; ms(1);
        check(settings[13] == 0 && settings[4] == 0, "loaded: HDMI TV, 480p NTSC");
        hold2;
        check(settings[13] == 0 && !menu_open, "nothing during the boot guard");
        ms(2100);

        s2 = 1; us(200);
        check(!menu_open, "S2 down: nothing yet (a tap acts as it is let go)");
        s2 = 0; us(200);
        check(menu_open, "S2 tapped: the menu opens");
        key_esc = 1; us(50); key_esc = 0; us(200);
        check(!menu_open, "(Escape closes it)");

        saves = 0;
        hold2;
        check(settings[13] == 0 && settings[4] == 1, "S2 held: HDMI 576p (the next of the four modes)");
        check(saves >= 1, "  and saved");
        check(menu_open && sel == dut.S_HDMIMODE, "  the menu open on the DISPLAY row");
        ms(5);
        check(settings[13] == 0 && settings[4] == 1, "  and it stays there after S2 is let go");
        hold2;
        check(settings[13] == 1 && settings[4] == 0, "S2 held again, on that row: MONITOR 480p (the press did not undo it)");
        hold2;
        check(settings[13] == 1 && settings[4] == 1, "and again: MONITOR 576p");
        hold2;
        check(settings[13] == 0 && settings[4] == 0, "and again: round to HDMI 480p -- each hold steps, and holds");

        hold1;
        check(settings[4] == 1, "S1 held: 576p PAL");
        check(menu_open && sel == dut.S_VIDEO, "  the menu open on the VIDEO STANDARD row");
        hold1;
        check(settings[4] == 0, "S1 held again: 480p NTSC");
        check(settings[13] == 0, "S1 holds never touch HDMI/DVI");

        was = sel;
        tap1;
        check(sel != was, "S1 tapped in the menu: the next row, as before");
        tap1;
        // back to the DISPLAY row the long way (a hold: 00 -> 01), then a tap
        // of S2 selects it, which flips bit 13 alone, as Enter does
        hold2;
        tap2;
        check(settings[13] == 1 && settings[4] == 1, "S2 tapped on the DISPLAY row still switches HDMI/DVI, as Enter does");

        // the DISPLAY button: one press, one step, saved, named on screen
        key_esc = 1; us(50); key_esc = 0; us(200);
        hold2;                                   // 11 -> 00: HDMI 480p
        check(settings[13] == 0 && settings[4] == 0, "(from HDMI 480p)");
        key_esc = 1; us(50); key_esc = 0; us(200);
        saves = 0;
        @(posedge clk); vid_next = 1; @(posedge clk); vid_next = 0; us(50);
        check(settings[13] == 0 && settings[4] == 1, "DISPLAY pressed: HDMI 576p");
        check(saves == 1, "  saved");
        check(menu_open && sel == dut.S_HDMIMODE, "  the menu open on the DISPLAY row, naming the mode");
        @(posedge clk); vid_next = 1; @(posedge clk); vid_next = 0; us(50);
        check(settings[13] == 1 && settings[4] == 0, "again: MONITOR 480p");
        @(posedge clk); vid_next = 1; @(posedge clk); vid_next = 0; us(50);
        check(settings[13] == 1 && settings[4] == 1, "again: MONITOR 576p");
        @(posedge clk); vid_next = 1; @(posedge clk); vid_next = 0; us(50);
        check(settings[13] == 0 && settings[4] == 0, "again: round to HDMI 480p");
        check(saves == 4, "  four presses, four saves");
        hold2;
        check(settings[13] == 0 && settings[4] == 1, "and an S2 hold carries on from where the button left it");

        if (fails == 0) $display("\nBUTTONS ALL PASSED");
        else $display("\n%0d FAILED", fails);
        $finish;
    end
endmodule
`default_nettype wire
