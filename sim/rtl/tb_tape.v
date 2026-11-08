// The tape as a cassette, on the real sd_store and tape_player against a real
// FAT32 image (tools/tape_multi_sim.py builds it and checks it afterwards).
//
// The tape no longer rewinds by itself.  Checked here, step by step:
//
//   * a CSAVE goes in at the head, and the head ends up after it; the end of
//     each recording's last window is leader, not whatever the buffer held
//   * a second CSAVE goes on after the first: two files on one tape, through
//     the BLANKn -> TAPEnn rename, which does not rewind it
//   * a reset winds it back to the start (`home`), and so does a mount
//   * playing carries on from where the last play stopped, even after the
//     motor has been off for longer than the old three-second auto-rewind
//   * a CSAVE after playing goes in at the window after the play head
//   * F8 winds it on past the last recording, a blank window left between,
//     and a CSAVE then goes in there; a second F8 is not stopped by that
//     blank window; on a blank tape, F8 leaves it at the start
//   * the menu's ">>>": the head at the end of the last recording, known
//     from a walk at mount (and the file's end on a game's tape), and moved
//     on by each recording past it
//
// The player runs at CLK_HZ / TAPE_DIV, so its tones are TAPE_DIV times
// faster than a real tape's; nothing in sd_store depends on the tape speed.
//
// +phase2: the power-up after, on the card phase 1 left: the remembered
// TAPE01 is back on the deck, rewound, and can still be recorded on.
`timescale 1ns/1ps
`default_nettype none
module tb_tape;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    reg  [10:0] name_addr = 0;
    wire [7:0]  name_char;
    reg  tape_req = 0, rew_req = 0, end_req = 0;
    reg  [6:0] act_idx = 0;
    reg  rec_stb = 0, rec_idle = 0;
    reg  [7:0] rec_byte = 0;

    wire [7:0] n_total, b_disk, b_tape, b_rom, b_cust;
    wire tape_listed, busy, rec_armed, tape_mounted;
    wire [3:0] status, err;
    wire [6:0] tape_idx;
    wire [7:0] buf_data, tape_addr;
    wire [31:0] tape_size, tape_pos, tape_head, tape_seek_pos;
    wire tape_need, tape_ready, tape_moved, tape_seek, tape_home, cas_in, at_end;

    reg [4:0] tb_slot_cnt = 5'd0;
    always @(posedge clk) tb_slot_cnt <= (tb_slot_cnt == 5'd29) ? 5'd0 : tb_slot_cnt + 5'd1;
    wire tb_slot = (tb_slot_cnt == 5'd0);

    sd_store dut (
        .clk(clk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(name_addr), .name_char(name_char),
        .load_req(1'b0), .mount_req(1'b0), .mount_drv(2'd0),
        .tape_req(tape_req), .eject_req(1'b0), .mkdisk_req(1'b0),
        .mk_stat(), .new_num(),
        .cd_req(1'b0), .cd_up(1'b0), .cd_home(1'b0), .cd_cat(2'd0),
        .fold_cat(), .fold_depth(), .dir_bits(), .cd_busy(), .dsk_listed(),
        .drv_listed(), .tape_listed(tape_listed),
        .forget_req(1'b0), .hard_req(1'b0), .act_idx(act_idx),
        .rset_req(1'b0), .rset_std(1'b0), .rs_idx(), .rs_seen(), .rs_std(), .rs_busy(),
        .ren_req(1'b0), .ren_keys(48'd0), .ren_ok(), .ren_err(), .ren_why(),
        .busy(busy), .busy_wronly(), .wr_slot(tb_slot), .wr_addr(), .wr_data(), .wr_en(),
        .rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(),
        .secw_req(1'b0), .secw_ack(), .secw_err(),
        .rec_stb(rec_stb), .rec_byte(rec_byte), .rec_idle(rec_idle),
        .rec_armed(rec_armed),
        .wbuf_we(1'b0), .wbuf_addr(8'd0), .wbuf_data(8'd0),
        .rom_nocart(), .bas_ok(),
        .sec_req(1'b0), .sec_track(8'd0), .sec_sector(8'd0), .sec_drive(2'd0),
        .sec_ack(), .sec_err(),
        .dsk_mounted(), .dsk_idx(), .drv_have(), .drv_idxs(), .cur_drv(),
        .dsk_secs(), .buf_addr(8'd0), .buf_data(buf_data),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx), .tape_size(tape_size),
        .tape_need(tape_need), .tape_pos(tape_pos), .tape_ready(tape_ready),
        .tape_head(tape_head), .tape_moved(tape_moved),
        .tape_rew_req(rew_req), .tape_end_req(end_req), .tape_seek(tape_seek), .tape_seek_pos(tape_seek_pos),
        .tape_addr(tape_addr), .prn_stb(1'b0), .prn_byte(8'd0), .prn_busy(),
        .au_go(1'b0), .status(status), .err(err)
    );

    // The CPU side of a CLOAD: the motor, and reads of $FF20 once listening.
    reg motor = 0, listen = 0;
    reg [9:0] rd_cnt = 0;
    always @(posedge clk) rd_cnt <= rd_cnt + 10'd1;
    wire cas_rd = listen && motor && (rd_cnt == 10'd0);

    localparam TAPE_DIV = 10;
    tape_player #(.CLK_HZ(27_000_000 / TAPE_DIV)) tp (
        .clk(clk), .rst_n(rst_n),
        .motor(motor), .cas_rd(cas_rd), .cas_wr(1'b0), .mounted(tape_mounted),
        .need_data(tape_need), .pos(tape_pos), .data_ready(tape_ready),
        .buf_addr(tape_addr), .buf_data(buf_data), .file_size(tape_size),
        .cas_in(cas_in), .at_end(at_end), .fmt(),
        .seek(tape_seek), .seek_pos(tape_seek_pos),
        .head_up(tape_head), .moved(tape_moved), .home(tape_home)
    );

    // ---- what the player plays: each file byte as it starts, and where -----
    // (S_PLAY = 6 hands a byte to S_CAS = 7; run-in bytes are not the file's)
    reg [3:0] st_d = 0;
    integer played = 0, first_off = -1, last_off = -1, bad_play = 0, gaps = 0;
    reg [7:0] expect_b;
    reg [7:0] tapeimg [0:4095];     // what the tape should hold, from +img
    always @(posedge clk) begin
        st_d <= tp.st;
        if (tp.st == 4'd7 && st_d == 4'd6 && !tp.in_lead) begin
            if (first_off < 0) first_off = tp.play_base + tp.play_idx;
            else if ((tp.play_base + tp.play_idx) != last_off + 1
                     && (tp.play_base + tp.play_idx) != last_off) gaps = gaps + 1;
            last_off = tp.play_base + tp.play_idx;
            if (last_off < 4096 && tp.cur_byte != tapeimg[last_off]) bad_play = bad_play + 1;
            played = played + 1;
        end
    end
    task play_reset; begin played = 0; first_off = -1; last_off = -1; bad_play = 0; gaps = 0; end endtask

    // ---- bookkeeping -------------------------------------------------------
    integer fails = 0;
    task check(input cond, input [8*80-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask
    task pulse_clk; begin @(posedge clk); #1; end endtask
    task wait_idle(input integer max_ms);
        integer n;
        begin
            n = 0;
            while (!(dut.st == 27 && !busy && !dut.ren_busy && !dut.ren_want
                     && !dut.tapem_pending && !dut.rec_pending && !dut.rec_write
                     && !dut.rec_fill && !dut.tseek_want && !dut.taper_pending
                     && !dut.tend_want && !dut.tend_on
                     && !dut.save_pending && !dut.mk_busy && !dut.mk_pending)
                   && n < max_ms * 27000) begin
                @(posedge clk); n = n + 1;
            end
            repeat (4) @(posedge clk);
            #1;
            if (n >= max_ms * 27000) begin
                $display("  TIMEOUT waiting for idle (st=%0d status=%0d err=%0d)",
                         dut.st, status, err);
                fails = fails + 1;
            end
        end
    endtask
    // the player has its window in: wait for the fetch the seek asked for
    task settle; begin repeat (27000 * 5) @(posedge clk); wait_idle(200); end endtask

    reg [63:0] nm;
    task read_name(input [10:0] base);
        integer c;
        begin
            nm = 0;
            for (c = 0; c < 8; c = c + 1) begin
                name_addr = base + c;
                @(posedge clk); @(posedge clk); #1;
                nm = {nm[55:0], name_char};
            end
        end
    endtask
    integer found_ix;
    task find(input [63:0] want);
        integer k;
        begin
            found_ix = -1;
            for (k = b_tape; k < b_rom && found_ix < 0; k = k + 1) begin
                read_name({1'b0, k[6:0], 3'd0});
                if (nm == want) found_ix = k;
            end
        end
    endtask
    task mount(input integer ix);
        begin
            act_idx = ix; tape_req = 1; pulse_clk; tape_req = 0;
            wait_idle(500); settle;
        end
    endtask

    // A CSAVE as tape_record hands it over: n bytes, then the motor quiet.
    // Bytes come 2000 clocks apart -- far faster than a real save, and still
    // slow enough that each window is on the card before the next one fills.
    task csave(input integer n, input [7:0] seed);
        integer k;
        begin
            motor = 1;
            for (k = 0; k < n; k = k + 1) begin
                rec_byte = seed + k[7:0]; rec_stb = 1; pulse_clk; rec_stb = 0;
                repeat (2000) @(posedge clk);
                #1;
            end
            motor = 0;
            repeat (2000) @(posedge clk);
            rec_idle = 1;
            repeat (50) @(posedge clk);
            #1;
            rec_idle = 0;
            wait_idle(1000);
            settle;
        end
    endtask
    // play until the head passes `upto`, then stop the motor
    task play_to(input integer upto, input integer max_ms);
        integer n;
        begin
            motor = 1; listen = 1;
            n = 0;
            while (last_off < upto && n < max_ms * 27000) begin
                @(posedge clk); n = n + 1;
            end
            motor = 0; listen = 0;
            repeat (100) @(posedge clk);
            #1;
            if (n >= max_ms * 27000) begin
                $display("  TIMEOUT playing (head %0d)", last_off); fails = fails + 1;
            end
        end
    endtask

    task f8; begin end_req = 1; pulse_clk; end_req = 0; wait_idle(1000); settle; end endtask
    integer ix_blank, ix_blank1, ix_game, k, head_was;
    initial begin
        if (!$test$plusargs("phase2")) $readmemh("tape_expect.hex", tapeimg);
        repeat (8) @(posedge clk); #1;
        rst_n = 1;
        wait_idle(4000);
        settle;

        if ($test$plusargs("phase2")) begin
            $display("PHASE 2: the power-up after");
            find("TAPE01  ");
            check(found_ix >= 0, "TAPE01 is in the list");
            check(tape_mounted && tape_idx == found_ix, "and back on the deck by itself");
            check(tape_home, "rewound");
            check(dut.tape_last == 7, "and the mount's walk found the end after FIVE");
            check(rec_armed, "and it can still be recorded on: a TAPEnn is a tape, not a game");
            find("GAME    ");
            mount(found_ix);
            check(tape_mounted && !rec_armed, "a game's tape cannot be recorded over");
            $display("%0s", fails == 0 ? "RTL ALL PASSED" : "RTL FAILED");
            $finish;
        end

        $display("BLANK0 on the deck");
        find("BLANK0  "); ix_blank = found_ix;
        find("GAME    "); ix_game  = found_ix;
        check(ix_blank >= 0 && ix_game >= 0, "BLANK0 and GAME are listed");
        mount(ix_blank);
        check(tape_mounted && rec_armed, "mounted, recordable");
        check(dut.tape_last == 0, "the mount's walk: nothing recorded on it");
        check(tape_home, "at the beginning: the menu shows *");

        $display("CSAVE ONE: 100 bytes");
        csave(100, 8'h10);
        read_name({1'b0, tape_idx, 3'd0});
        check(nm == "TAPE01  ", "BLANK0 was renamed TAPE01");
        check(dut.rec_pos == 32'd256, "the recording took one window");
        check(!tape_home && tp.play_base == 32'd256,
              "the tape is after it, not rewound by the rename");
        check(dut.tape_last == 1 && dut.tape_atend,
              "and that is the end of the last recording: the menu shows >>>");

        $display("CSAVE TWO: 300 bytes, after it");
        csave(300, 8'h80);
        check(dut.rec_pos == 32'd768, "two more windows, from 256");
        check(tp.play_base == 32'd768 && !tape_home, "and the tape is after that");
        check(dut.tape_last == 3 && dut.tape_atend, "the end moved on with it: >>>");

        $display("a reset winds it back");
        rew_req = 1; pulse_clk; rew_req = 0;
        wait_idle(200); settle;
        check(tape_home && dut.rec_pos == 32'd0, "at the beginning again, and so is the recorder");
        check(!dut.tape_atend, "not at the end now");

        $display("CLOAD: play into the second file");
        play_reset;
        play_to(300, 3000);
        check(first_off == 0, "playing starts at the top of the tape");
        check(gaps == 0 && bad_play == 0 && played > 290,
              "every byte as recorded, in order: ONE, its leader, then TWO");
        head_was = last_off;
        check(!dut.tape_atend, "inside TWO: not at the end, the menu shows <<<");

        $display("the motor off for 3.2 s, longer than the old auto-rewind");
        repeat (86_400_000 / TAPE_DIV * TAPE_DIV) @(posedge clk);
        #1;
        check(!tape_home && tp.play_base == (head_was & ~255), "still where it stopped");
        play_reset;
        play_to(head_was + 200, 3000);
        check(first_off == head_was || first_off == head_was + 1,
              "and playing carries on from there, not from the top");
        check(gaps == 0 && bad_play == 0, "with every byte right");
        head_was = last_off;

        $display("CSAVE THREE after playing: at the window after the head");
        csave(50, 8'hC0);
        check(dut.rec_pos == ((head_was + 256) & ~255) + 256,
              "one window, starting at the next one after where the play stopped");
        check(tp.play_base == dut.rec_pos, "and the tape is after it");
        $display("THREE_AT %0d", dut.rec_pos - 256);

        $display("picking a tape in the menu rewinds it");
        mount(ix_game);
        check(tape_home && !rec_armed, "GAME: at the beginning, not recordable");
        check(dut.tape_last == 5, "its end is its file's: 1500 bytes, windows 0-5");
        mount(ix_blank);
        check(tape_home && rec_armed && dut.rec_pos == 32'd0, "TAPE01 again: rewound");
        check(dut.tape_last == 3 && !dut.tape_atend,
              "the mount's walk found the recordings end at 768");

        $display("F8: past the last recording");
        f8;
        check(dut.rec_pos == 32'd1024 && tp.play_base == 32'd1024 && !tape_home,
              "the head at 1024: the recordings end at 768, one blank window left");
        check(dut.tape_atend && dut.tape_last == 3, "the menu shows >>>");
        $display("CSAVE FOUR there");
        csave(60, 8'h40);
        check(dut.rec_pos == 32'd1280, "FOUR took the window at 1024");
        check(dut.tape_last == 5 && dut.tape_atend, "and the end is after FOUR: >>>");
        rew_req = 1; pulse_clk; rew_req = 0; wait_idle(200); settle;
        $display("F8 again, from the start");
        f8;
        check(dut.rec_pos == 32'd1536 && tp.play_base == 32'd1536,
              "the head at 1536: past FOUR, not stopped by the blank window before it");
        csave(20, 8'hE0);
        check(dut.rec_pos == 32'd1792, "FIVE took the window at 1536");
        check(dut.tape_last == 7 && dut.tape_atend, "the end after FIVE: >>>");
        $display("a CSAVE in the middle leaves the end where it is");
        rew_req = 1; pulse_clk; rew_req = 0; wait_idle(200); settle;
        csave(10, 8'h33);
        check(dut.rec_pos == 32'd256 && dut.tape_last == 7 && !dut.tape_atend,
              "over ONE: the end still after FIVE, the menu shows <<<");
        $display("F8 on a game's tape does nothing");
        mount(ix_game);
        f8;
        check(tape_home && dut.rec_pos == 32'd0, "still at the start");
        $display("F8 on a blank tape");
        find("BLANK1  "); ix_blank1 = found_ix;
        mount(ix_blank1);
        check(tape_home && rec_armed, "BLANK1 on the deck");
        f8;
        check(tape_home && dut.rec_pos == 32'd0, "left at the start: nothing to wind past");
        mount(ix_blank);                       // TAPE01 the one remembered, for +phase2

        $display("\nsim reads %0d writes %0d", card.reads, card.writes);
        $display("%0s", fails == 0 ? "RTL ALL PASSED" : "RTL FAILED");
        $finish;
    end

    initial begin
        #(60_000_000_000.0);
        $display("GLOBAL TIMEOUT");
        $finish;
    end
endmodule
`default_nettype wire
