`timescale 1ns/1ps
`default_nettype none
module tb_mountsave;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    reg  [10:0] name_addr = 0;
    wire [7:0]  name_char;
    reg  load_req = 0, mount_req = 0, tape_req = 0, eject_req = 0, mkdisk_req = 0;
    reg  hard_req = 0;
    reg  cd_req = 0, cd_up = 0, cd_home = 0, ren_req = 0;
    reg  [1:0] mount_drv = 0, cd_cat = 0;
    reg  [6:0] act_idx = 0;
    reg  [47:0] ren_keys = 0;
    reg  secw_req = 0, sec_req = 0;
    reg  [7:0] sec_track = 0, sec_sector = 0;
    reg  [1:0] sec_drive = 0;
    reg  rec_stb = 0, rec_idle = 0;
    reg  [7:0] rec_byte = 0;
    reg  wbuf_we = 0;
    reg  [7:0] wbuf_addr = 0, wbuf_data = 0;
    reg  [7:0] buf_addr = 0;

    wire [7:0] n_total, b_disk, b_tape, b_rom, b_cust, new_num;
    wire [1:0] mk_stat, fold_cat, fold_depth, cur_drv;
    wire [127:0] dir_bits;
    wire set_present;
    wire cd_busy, dsk_listed, tape_listed, ren_ok, ren_err, ren_why, busy;
    wire [3:0] drv_listed, drv_have, status, err;
    wire [27:0] drv_idxs;
    wire [15:0] wr_addr; wire [7:0] wr_data; wire wr_en;
    wire secw_ack, secw_err, sec_ack, sec_err, rec_armed, dsk_mounted, tape_mounted;
    wire [6:0] dsk_idx, tape_idx;
    wire [7:0] buf_data;

    // wr_slot as coco3_top drives it: one clock in every E cycle (about 30)
    reg [4:0] tb_slot_cnt = 5'd0;
    always @(posedge clk) tb_slot_cnt <= (tb_slot_cnt == 5'd29) ? 5'd0 : tb_slot_cnt + 5'd1;
    wire tb_slot = (tb_slot_cnt == 5'd0);
    sd_store dut (
        .clk(clk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(name_addr), .name_char(name_char),
        .load_req(load_req), .mount_req(mount_req), .mount_drv(mount_drv),
        .tape_req(tape_req), .eject_req(eject_req), .mkdisk_req(mkdisk_req),
        .mk_stat(mk_stat), .new_num(new_num),
        .cd_req(cd_req), .cd_up(cd_up), .cd_home(cd_home), .cd_cat(cd_cat),
        .fold_cat(fold_cat), .fold_depth(fold_depth), .dir_bits(dir_bits),
        .cd_busy(cd_busy), .dsk_listed(dsk_listed), .drv_listed(drv_listed),
        .tape_listed(tape_listed),
        .forget_req(1'b0), .hard_req(hard_req), .act_idx(act_idx),
        .ren_req(ren_req), .ren_keys(ren_keys), .ren_ok(ren_ok), .ren_err(ren_err),
        .ren_why(ren_why),
        .busy(busy), .busy_wronly(), .wr_slot(tb_slot), .wr_addr(wr_addr), .wr_data(wr_data), .wr_en(wr_en),
        .rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(set_present),
        .secw_req(secw_req), .secw_ack(secw_ack), .secw_err(secw_err),
        .rec_stb(rec_stb), .rec_byte(rec_byte), .rec_idle(rec_idle),
        .rec_armed(rec_armed),
        .wbuf_we(wbuf_we), .wbuf_addr(wbuf_addr), .wbuf_data(wbuf_data),
        .rom_nocart(),
        .sec_req(sec_req), .sec_track(sec_track), .sec_sector(sec_sector),
        .sec_drive(sec_drive), .sec_ack(sec_ack), .sec_err(sec_err),
        .dsk_mounted(dsk_mounted), .dsk_idx(dsk_idx), .drv_have(drv_have),
        .drv_idxs(drv_idxs), .cur_drv(cur_drv), .dsk_secs(),
        .buf_addr(buf_addr), .buf_data(buf_data),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx), .tape_size(),
        .tape_need(1'b0), .tape_pos(32'd0), .tape_ready(),
        .tape_addr(8'd0), .prn_stb(1'b0), .prn_byte(8'd0), .prn_busy(),
        .au_go(1'b0), .status(status), .err(err)
    );

    // ---- bookkeeping -------------------------------------------------------
    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask

    reg saw_ren_ok = 0, saw_ren_err = 0;
    always @(posedge clk) begin
        if (ren_ok)  saw_ren_ok  <= 1;
        if (ren_err) saw_ren_err <= 1;
    end
    // What a load put into memory at $C000-$C003, and how many bytes it wrote.
    reg [31:0] load_head = 0;
    integer load_n = 0;
    always @(posedge clk) if (wr_en && busy) begin
        if (wr_addr >= 16'hC000 && wr_addr < 16'hC004)
            load_head[8*(wr_addr - 16'hC000) +: 8] <= wr_data;
        if (wr_addr >= 16'hC000) load_n = load_n + 1;
    end

    task pulse_clk; begin @(posedge clk); #1; end endtask

    task wait_idle(input integer max_ms);
        integer n;
        begin
            n = 0;
            // two idle clocks in a row, so a request latched this clock has
            // had its chance to be picked up
            while (!(dut.st == 27 && !cd_busy && !busy && !dut.gren_busy
                     && !dut.ren_busy && !dut.mk_busy && !dut.mk_pending
                     && !dut.load_pending && !dut.mount_pending
                     && !dut.tapem_pending && !dut.secr_pending
                     && !dut.secw_pending && !dut.gren_pending
                     && !dut.ren_want && !dut.rec_pending && !dut.rec_write
                     && dut.dn_pending == 4'd0 && !dut.cdn_on
                     && !dut.rr_on && !dut.mw_pending && !dut.save_pending
                     && !dut.hard_pending)
                   && n < max_ms * 27000) begin
                @(posedge clk); n = n + 1;
            end
            // and off the edge, so what the caller drives next is seen by
            // the DUT on exactly one clock
            repeat (4) @(posedge clk);
            #1;
            if (n >= max_ms * 27000) begin
                $display("  TIMEOUT waiting for idle (st=%0d status=%0d err=%0d)",
                         dut.st, status, err);
                fails = fails + 1;
            end
        end
    endtask

    // ---- the name RAM, read as the overlay reads it -------------------------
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
    task entry_name(input integer i); read_name({1'b0, i[6:0], 3'd0}); endtask
    // the slots after the catalogue: 0-1 folders open, 4-7 drives 0-3
    task slot_name(input integer slot); read_name({1'b1, 4'd0, slot[2:0], 3'd0}); endtask
    task path_name(input integer slot); slot_name(slot); endtask

    // first catalogue entry in [lo, hi) with this name; -1 if none
    integer found_ix;
    task find(input [63:0] want, input integer lo, input integer hi);
        integer i;
        begin
            found_ix = -1;
            for (i = lo; i < hi && found_ix < 0; i = i + 1) begin
                entry_name(i);
                if (nm == want) found_ix = i;
            end
        end
    endtask

    task show_list;
        integer i;
        begin
            $write("    list:");
            for (i = 0; i < n_total; i = i + 1) begin
                if (i == b_disk || i == b_tape || i == b_rom) $write(" |");
                entry_name(i);
                $write(" %0s%0s", nm, dir_bits[i] ? "/" : "");
            end
            $write("   (depth %0d cat %0d)\n", fold_depth, fold_cat);
        end
    endtask

    // ---- actions, as menu.v issues them --------------------------------------
    task do_cd(input integer ix, input [1:0] cat);
        begin
            act_idx = ix; cd_cat = cat; cd_req = 1; pulse_clk; cd_req = 0;
            wait_idle(200);
        end
    endtask
    task do_up;   begin cd_up = 1;   pulse_clk; cd_up = 0;   wait_idle(200); end endtask
    task do_home; begin cd_home = 1; pulse_clk; cd_home = 0; wait_idle(200); end endtask
    task do_load(input integer ix);
        begin
            load_n = 0; load_head = 0;
            act_idx = ix; load_req = 1; pulse_clk; load_req = 0;
            wait_idle(500);
        end
    endtask
    task do_mount(input integer ix, input [1:0] d);
        begin
            act_idx = ix; mount_drv = d; mount_req = 1; pulse_clk; mount_req = 0;
            wait_idle(500);
        end
    endtask
    // One RS-DOS sector (1-based) through the drive; its bytes into sbuf.
    reg [7:0] sbuf [0:255];
    reg       sec_bad;
    task read_sec(input [1:0] d, input [7:0] t, input [7:0] s);
        integer i;
        begin
            sec_drive = d; sec_track = t; sec_sector = s;
            sec_req = 1; pulse_clk; sec_req = 0;
            @(posedge sec_ack); #1;
            sec_bad = sec_err;
            wait_idle(200);
            for (i = 0; i < 256; i = i + 1) begin
                buf_addr = i; @(posedge clk); @(posedge clk); #1;
                sbuf[i] = buf_data;
            end
        end
    endtask
    task write_sec(input [1:0] d, input [7:0] t, input [7:0] s, input [7:0] fill);
        integer i;
        begin
            for (i = 0; i < 256; i = i + 1) begin
                wbuf_addr = i; wbuf_data = fill ^ i[7:0]; wbuf_we = 1; pulse_clk;
            end
            wbuf_we = 0;
            sec_drive = d; sec_track = t; sec_sector = s;
            secw_req = 1; pulse_clk; secw_req = 0;
            @(posedge secw_ack); #1;
            sec_bad = secw_err;
            wait_idle(200);
        end
    endtask
    function [5:0] kpos(input [7:0] ch);
        kpos = (ch >= "A" && ch <= "Z") ? ch - 8'h40 : ch - 8'h10;
    endfunction


    task do_tape(input integer ix);
        begin
            act_idx = ix; tape_req = 1; pulse_clk; tape_req = 0;
            wait_idle(500);
        end
    endtask
    task do_eject(input [1:0] d);
        begin
            mount_drv = d; eject_req = 1; pulse_clk; eject_req = 0;
            wait_idle(500);
        end
    endtask
    task do_hard;
        begin
            hard_req = 1; pulse_clk; hard_req = 0;
            wait_idle(1000);
        end
    endtask
    // record r's file cluster, as the RAM holds it
    function [31:0] rec_file(input integer r);
        rec_file = {dut.mrec[r*8+3], dut.mrec[r*8+2], dut.mrec[r*8+1], dut.mrec[r*8]};
    endfunction
    function [31:0] rec_dir(input integer r);
        rec_dir = {dut.mrec[r*8+7], dut.mrec[r*8+6], dut.mrec[r*8+5], dut.mrec[r*8+4]};
    endfunction

    integer phase, ix, saves0;
    initial begin
        if (!$value$plusargs("phase=%d", phase)) phase = 1;
        repeat (20) @(posedge clk);
        #1 rst_n = 1;
        $display("phase %0d: power-up", phase);
        wait_idle(6000);
        show_list;
        check(status == 4'd10, "card ready");
        check(set_present, "COCO3.CFG is on the card");

        if (phase == 1) begin
            check(drv_have == 4'd0 && !tape_mounted, "nothing mounted on a fresh card");
            find("GAMES   ", b_disk, b_tape);
            do_mount(found_ix, 2'd0);
            find("UTIL    ", b_disk, b_tape);
            do_cd(found_ix, 2'd1);
            find("ZORK    ", b_disk, b_tape);
            do_mount(found_ix, 2'd2);
            find("ZORK    ", b_disk, b_tape);
            do_mount(found_ix, 2'd3);
            do_home;
            find("SAVES   ", b_tape, b_rom);
            do_cd(found_ix, 2'd2);
            find("TAPE03  ", b_tape, b_rom);
            do_tape(found_ix);
            do_home;
            check(drv_have == 4'b1101 && tape_mounted, "drives 0, 2, 3 and the tape mounted");
            check(rec_file(0) == {4'd0, dut.drv_clust[0]} && rec_file(2) == {4'd0, dut.drv_clust[2]}
                  && rec_file(3) == {4'd0, dut.drv_clust[3]},
                  "records 0, 2, 3 hold the drives' clusters");
            check(rec_file(1) == 0, "record 1 empty");
            check(rec_file(4) == dut.tape_first && rec_dir(4) == dut.tape_dir,
                  "record 4 holds the tape and its folder");
            check(rec_dir(2) != rec_dir(0) && rec_dir(2) == rec_dir(3),
                  "ZORK's folder (UTIL) is not GAMES's (DISKS)");
            do_eject(2'd3);
            check(drv_have == 4'b0101 && rec_file(3) == 0, "EJECT drive 3 clears its record");
            saves0 = card.writes;

            $display("HARD RESET");
            do_hard;
            check(drv_have == 4'b0101, "HARD RESET keeps drives 0 and 2");
            check(tape_mounted, "... and the tape");
            read_sec(2'd2, 8'd0, 8'd1);
            check(!sec_bad && sbuf[0] == 8'h80 && sbuf[255] == 8'h80, "drive 2 reads ZORK after it");
            read_sec(2'd0, 8'd1, 8'd2);
            check(!sec_bad && sbuf[0] == 8'd19, "drive 0 reads GAMES after it");
        end

        if (phase == 2) begin
            $display("after a power cycle");
            check(drv_have == 4'b0101, "drives 0 and 2 are back, 1 and 3 empty");
            slot_name(4); check(nm == "GAMES   ", "drive 0's name is GAMES");
            slot_name(6); check(nm == "ZORK    ", "drive 2's name is ZORK (from UTIL)");
            check(drv_listed[0] && !drv_listed[2], "GAMES starred at the top, ZORK not (in UTIL)");
            check(tape_mounted && dut.tape_size == 32'd3000, "the tape is back on the deck (TAPE03, in SAVES)");
            check(fold_depth == 2'd0, "the lists are back at the top");
            find("GAMES   ", b_disk, b_tape); check(found_ix >= 0, "DISKS lists its top");
            read_sec(2'd2, 8'd0, 8'd1);
            check(!sec_bad && sbuf[0] == 8'h80, "drive 2 reads ZORK");
            check(!tape_mounted, "reading a disk takes the tape off the deck");
            read_sec(2'd0, 8'd0, 8'd5);
            check(!sec_bad && sbuf[7] == 8'd4, "drive 0 reads GAMES");
            read_sec(2'd2, 8'd1, 8'd1);
            check(!sec_bad && sbuf[0] == 8'h92, "drive 2 again, by remap");
        end

        if (phase == 3) begin
            $display("after ZORK.DSK was deleted on a PC");
            check(drv_have == 4'b0001, "only drive 0 comes back: ZORK is gone");
            slot_name(4); check(nm == "GAMES   ", "drive 0 is GAMES");
            check(tape_mounted, "the tape is back");
        end

        if (fails == 0) $display("RTL ALL PASSED");
        else $display("RTL FAILURES: %0d", fails);
        $finish;
    end
endmodule
