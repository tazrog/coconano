// The virtual printer, on the real sd_store against a real FAT32 image.
//
// tools/printer_sim.py builds the card with mkfs.vfat, runs this, and then
// checks the image from outside (the files' bytes, and fsck.vfat).  Bytes
// are fed in the way BASIC's printer routine sends them: wait while BUSY,
// one character, wait while BUSY again.
//
//   +mode=0  a card with /PRINTS3 and an old PRINT03.TXT (and the CoCo 2's
//            /PRINTS, which must be left alone):
//              job 1, forty lines with disk reads in between, CR -> CRLF,
//              and a CR LF from the program that must not double up
//              job 2, 140000 bytes: past 128 KB, so two files; NEW BLANK
//              DISK asked for in the middle of it waits for it to close
//   +mode=1  a card with no /PRINTS3 (the CoCo 2's /PRINTS only): bytes
//            vanish, BUSY never rises
`timescale 1ns/1ps
`default_nettype none
module tb_printer;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    integer mode;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    reg  [10:0] name_addr = 0;
    wire [7:0]  name_char;
    reg  mount_req = 0, mkdisk_req = 0;
    reg  [6:0] act_idx = 0;
    reg  sec_req = 0;
    reg  [7:0] sec_track = 0, sec_sector = 0;
    reg  [7:0] buf_addr = 0;
    reg  prn_stb = 0;
    reg  [7:0] prn_byte = 0;
    wire prn_busy;

    wire [7:0] n_total, b_disk, b_tape, b_rom, b_cust, new_num;
    wire [1:0] mk_stat;
    wire busy, sec_ack, sec_err;
    wire [3:0] status, err, drv_have;
    wire [7:0] buf_data;

    reg [4:0] tb_slot_cnt = 5'd0;
    always @(posedge clk) tb_slot_cnt <= (tb_slot_cnt == 5'd29) ? 5'd0 : tb_slot_cnt + 5'd1;

    // 2^16 clocks of quiet ends a job here: 2.4 ms rather than 2.5 s
    sd_store #(.PRN_QUIET_W(16), .PRINTER(1)) dut (   // (the standard edition's printer)
        .clk(clk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(name_addr), .name_char(name_char),
        .load_req(1'b0), .mount_req(mount_req), .mount_drv(2'd0),
        .tape_req(1'b0), .eject_req(1'b0), .mkdisk_req(mkdisk_req),
        .mk_stat(mk_stat), .new_num(new_num),
        .cd_req(1'b0), .cd_up(1'b0), .cd_home(1'b0), .cd_cat(2'd0),
        .fold_cat(), .fold_depth(), .dir_bits(),
        .cd_busy(), .dsk_listed(), .drv_listed(), .tape_listed(),
        .forget_req(1'b0), .hard_req(1'b0), .act_idx(act_idx),
        .ren_req(1'b0), .ren_keys(48'd0), .ren_ok(), .ren_err(), .ren_why(),
        .busy(busy), .busy_wronly(), .wr_slot(tb_slot_cnt == 5'd0),
        .wr_addr(), .wr_data(), .wr_en(),
        .rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(),
        .secw_req(1'b0), .secw_ack(), .secw_err(),
        .rec_stb(1'b0), .rec_byte(8'd0), .rec_idle(1'b0), .rec_armed(),
        .wbuf_we(1'b0), .wbuf_addr(8'd0), .wbuf_data(8'd0),
        .rom_nocart(), .bas_ok(),
        .sec_req(sec_req), .sec_track(sec_track), .sec_sector(sec_sector),
        .sec_drive(2'd0), .sec_ack(sec_ack), .sec_err(sec_err),
        .dsk_mounted(), .dsk_idx(), .drv_have(drv_have),
        .drv_idxs(), .cur_drv(), .dsk_secs(),
        .buf_addr(buf_addr), .buf_data(buf_data),
        .tape_mounted(), .tape_idx(), .tape_size(),
        .tape_need(1'b0), .tape_pos(32'd0), .tape_ready(),
        .tape_addr(8'd0),
        .prn_stb(prn_stb), .prn_byte(prn_byte), .prn_busy(prn_busy),
        .au_go(1'b0), .status(status), .err(err)
    );

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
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
            while (!(dut.st == 27 && !busy && !dut.mk_busy && !dut.mk_pending
                     && !dut.mount_pending && !dut.secr_pending && !dut.prn_op)
                   && n < max_ms * 27000) begin
                @(posedge clk); n = n + 1;
            end
            repeat (4) @(posedge clk);
            #1;
            if (n >= max_ms * 27000) begin
                $display("  TIMEOUT waiting for idle (st=%0d err=%0d)", dut.st, err);
                fails = fails + 1;
            end
        end
    endtask

    // One character, as $A2BF sends it.  The longest BUSY ever seen is kept.
    integer busy_clks, busy_max = 0, busy_seen = 0, stuck = 0, gap = 300;
    task lpout(input [7:0] c);
        begin
            busy_clks = 0;
            while (prn_busy && busy_clks < 27000 * 3000) begin
                @(posedge clk); busy_clks = busy_clks + 1;
            end
            if (busy_clks > busy_max) busy_max = busy_clks;
            if (busy_clks > 0) busy_seen = busy_seen + 1;
            if (busy_clks >= 27000 * 3000) stuck = 1;
            #1 prn_byte = c; prn_stb = 1; pulse_clk; prn_stb = 0;
            // the routine's own time between characters, a few hundred clocks
            // even at its fastest baud rate
            repeat (gap) @(posedge clk);
            #1;
        end
    endtask

    task read_sec(input [7:0] t, input [7:0] s);
        begin
            sec_track = t; sec_sector = s;
            sec_req = 1; pulse_clk; sec_req = 0;
            @(posedge sec_ack); #1;
        end
    endtask

    task wait_closed(input integer max_ms);
        integer n;
        begin
            n = 0;
            while ((dut.prn_open || dut.prn_op || dut.prn_want) && n < max_ms * 27000) begin
                @(posedge clk); n = n + 1;
            end
            wait_idle(max_ms);
        end
    endtask

    reg [63:0] nm;
    task entry_name(input integer i);
        integer c;
        begin
            nm = 0;
            for (c = 0; c < 8; c = c + 1) begin
                name_addr = {1'b0, i[6:0], c[2:0]};
                @(posedge clk); @(posedge clk); #1;
                nm = {nm[55:0], name_char};
            end
        end
    endtask

    integer i, n0, ix_games, ln;
    reg [7:0] c;
    initial begin
        if (!$value$plusargs("mode=%d", mode)) mode = 0;
        repeat (20) @(posedge clk);
        #1 rst_n = 1;
        $display("power-up scan");
        wait_idle(3000);
        check(status == 4'd10, "card ready");
        n0 = n_total;

        if (mode == 1) begin
            check(!dut.prn_slot_have, "no /PRINTS3: nowhere to print");
            for (i = 0; i < 64; i = i + 1) lpout("A" + (i % 26));
            lpout(8'h0D);
            repeat (27000) @(posedge clk);
            check(busy_seen == 0 && !stuck, "BUSY never rose: BASIC is never held");
            check(!dut.prn_open && !dut.prn_hold_v && dut.prn_cnt == 0,
                  "and nothing was kept");
        end else begin
            check(dut.prn_slot_have, "/PRINTS3 found, with a free slot");
            check({dut.np_d1, dut.np_d0} == 8'h04, "PRINT03 is there, so the next job is PRINT04");
            ix_games = -1;
            for (i = b_disk; i < b_tape; i = i + 1) begin
                entry_name(i);
                if (nm == "GAMES   ") ix_games = i;
            end
            act_idx = ix_games; mount_req = 1; pulse_clk; mount_req = 0;
            wait_idle(500);
            check(drv_have[0], "GAMES.DSK in drive 0");

            // ---- job 1 -------------------------------------------------------
            $display("job 1: forty lines, the disk read in between");
            for (ln = 0; ln < 40; ln = ln + 1) begin
                lpout("L"); lpout("I"); lpout("N"); lpout("E"); lpout(" ");
                lpout("0" + ln / 10); lpout("0" + ln % 10);
                lpout(8'h0D);
                if (ln == 10) lpout(8'h0A);   // a CR LF of the program's own
                if (ln == 20) begin
                    // A pause longer than the quiet time, with the drive too
                    // recently busy for the job to close: the part-sector is
                    // written where it is, and the job carries on into it.
                    i = card.writes;
                    repeat (27000 * 4) @(posedge clk);
                    #1;
                    check(dut.prn_open && card.writes == i + 1 && !dut.prn_dirty,
                          "a pause: the part-sector is written, the job stays open");
                end
                if (ln % 8 == 3) begin
                    read_sec(8'd1, 8'd3);
                    buf_addr = 8'd7; @(posedge clk); @(posedge clk); #1;
                    check(!sec_err && buf_data == 8'd20, "a disk read in the middle of the job is right");
                end
            end
            check(dut.prn_open, "the job is open while it prints");
            check(n_total == n0, "and the menu's lists are untouched");
            wait_closed(3000);
            $display("  job 1 closed: first cluster %0d, %0d clusters, %0d bytes",
                     dut.mk_first, dut.mk_need, dut.mk_size);
            check({dut.np_d1, dut.np_d0} == 8'h05, "closed: the next job is PRINT05");
            check(n_total == n0 + 1, "the re-scan put PRINT04 in the PRINTS list, and nothing else");
            check(busy_seen > 0 && !stuck, "BUSY held BASIC while the job was opened");
            $display("  longest BUSY %0d us", busy_max / 27);

            // ---- job 2 -------------------------------------------------------
            if (mode == 2) begin
                $display("\nsim reads %0d writes %0d", card.reads, card.writes);
                $display("%0s", fails == 0 ? "RTL ALL PASSED" : "RTL FAILED");
                $finish;
            end
            $display("job 2: 140000 bytes, past the 128 KB of one file");
            busy_max = 0; busy_seen = 0; gap = 40;
            for (i = 0; i < 140000; i = i + 1) begin
                c = (i % 61 == 60) ? 8'h0D : ("A" + (i % 26));
                lpout(c);
                if (i == 5000) begin
                    mkdisk_req = 1; pulse_clk; mkdisk_req = 0;
                end
                if (i == 6000)
                    check(dut.mk_pending && mk_stat == 2'd1,
                          "NEW BLANK DISK waits while the job is open");
            end
            wait_closed(3000);
            wait_idle(3000);
            check(mk_stat == 2'd2, "and is made once the job has closed");
            check({dut.np_d1, dut.np_d0} == 8'h07, "two files: PRINT05 and PRINT06");
            check(!stuck, "BASIC was never held for good");
            $display("  longest BUSY %0d us", busy_max / 27);
        end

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
