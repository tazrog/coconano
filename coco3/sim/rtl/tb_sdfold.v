// Menu subfolders, on the real sd_store against a real FAT32 image.
//
// sd_store.v is the synthesised module itself; the card is sd_card_model.v
// reading and writing the image file that tools/subfolder_sim.py builds with
// mkfs.vfat and checks with fsck.vfat afterwards.  This drives sd_store's
// ports the way menu.v does and checks, step by step:
//
//   * the power-up catalogue lists folders, with dir_bits set on them
//   * entering a folder re-lists only that category, hides the root's loose
//     carts, copies the folder's name into the title-bar slot, and a third
//     level is not offered
//   * a cartridge loads out of a second-level folder
//   * up and home go back, one level and all the way
//   * drives: a disk mounted at the top and one mounted in a folder are each
//     re-mapped by their own cluster on a drive switch, whatever the list
//     shows, and reads and writes land in the right image
//   * NEW BLANK DISK and a menu rename inside a folder
//   * CSAVE into a blank tape inside a folder, and its BLANKn -> TAPEnn rename
//
// The image is checked from outside afterwards (names, contents, fsck).
`timescale 1ns/1ps
`default_nettype none
module tb_sdfold;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    reg  [10:0] name_addr = 0;
    wire [7:0]  name_char;
    reg  load_req = 0, mount_req = 0, tape_req = 0, eject_req = 0, mkdisk_req = 0;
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
        .forget_req(1'b0), .hard_req(1'b0), .act_idx(act_idx),
        .ren_req(ren_req), .ren_keys(ren_keys), .ren_ok(ren_ok), .ren_err(ren_err),
        .ren_why(ren_why),
        .busy(busy), .busy_wronly(), .wr_slot(tb_slot), .wr_addr(wr_addr), .wr_data(wr_data), .wr_en(wr_en),
        .rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(),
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
                     && dut.dn_pending == 4'd0 && !dut.cdn_on)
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

    // ---- the run -------------------------------------------------------------
    integer ix_arcade, ix_shoot, ix_util, ix_saves, ix_games, ix_zork, ix_blank1;
    integer i, ok;
    initial begin
        repeat (20) @(posedge clk);
        #1 rst_n = 1;
        $display("power-up scan");
        wait_idle(3000);
        show_list;
        check(status == 4'd10, "card ready");
        find("ROOTCART", 0, b_disk);
        check(found_ix >= 0 && !dir_bits[found_ix], "the root's loose cart is in CARTS");
        find("ARCADE  ", 0, b_disk); ix_arcade = found_ix;
        check(ix_arcade >= 0 && dir_bits[ix_arcade], "CARTS lists the ARCADE folder, marked a folder");
        find("UTIL    ", b_disk, b_tape); ix_util = found_ix;
        check(ix_util >= 0 && dir_bits[ix_util], "DISKS lists UTIL");
        find("SAVES   ", b_tape, b_rom); ix_saves = found_ix;
        check(ix_saves >= 0 && dir_bits[ix_saves], "TAPES lists SAVES");
        find("SUB     ", b_rom, n_total);
        check(found_ix < 0, "ROMS lists no folders");
        find("GAMES   ", b_disk, b_tape); ix_games = found_ix;

        // ---- carts, two levels ---------------------------------------------
        $display("CARTS > ARCADE");
        do_cd(ix_arcade, 2'd0);
        show_list;
        check(fold_depth == 2'd1 && fold_cat == 2'd0, "one level into CARTS");
        path_name(0);
        check(nm == "ARCADE  ", "the title-bar slot holds ARCADE");
        check(dut.names[1024] == "A" && dut.names[1031] == " ",
              "... at names[1024], after the catalogue, not on top of an entry");
        find("ROOTCART", 0, b_disk);
        check(found_ix < 0, "the root's loose cart is hidden inside a folder");
        find("DIGDUG  ", 0, b_disk);
        check(found_ix >= 0, "DIGDUG is listed");
        find("GALAGA  ", 0, b_disk);
        check(found_ix < 0, "GALAGA (CARTS itself) is not");
        find("UTIL    ", b_disk, b_tape);
        check(found_ix >= 0, "DISKS still lists its own top");
        find("SHOOT   ", 0, b_disk); ix_shoot = found_ix;
        check(ix_shoot >= 0 && dir_bits[ix_shoot], "SHOOT is a folder");

        $display("CARTS > ARCADE > SHOOT");
        do_cd(ix_shoot, 2'd0);
        show_list;
        check(fold_depth == 2'd2, "two levels in");
        path_name(0); check(nm == "ARCADE  ", "slot 0 still ARCADE");
        path_name(1); check(nm == "SHOOT   ", "slot 1 holds SHOOT");
        find("DEEPER  ", 0, b_disk);
        check(found_ix < 0, "a third level is not offered");
        find("ZAXXON  ", 0, b_disk);
        check(found_ix >= 0, "ZAXXON is listed");
        do_load(found_ix);
        check(load_head == 32'h59585B5A && load_n >= 16000,
              "ZAXXON loads from the second level, all of it");

        $display("up, then home");
        do_up;
        check(fold_depth == 2'd1, "up: one level");
        find("DIGDUG  ", 0, b_disk); check(found_ix >= 0, "back in ARCADE");
        do_home;
        check(fold_depth == 2'd0, "home: top");
        find("GALAGA  ", 0, b_disk); check(found_ix >= 0, "CARTS top again");
        find("ROOTCART", 0, b_disk); check(found_ix >= 0, "loose cart back");

        // ---- disks -------------------------------------------------------------
        $display("DISKS: GAMES in drive 0 at the top, ZORK in drive 1 from UTIL");
        find("GAMES   ", b_disk, b_tape); ix_games = found_ix;
        do_mount(ix_games, 2'd0);
        check(drv_have[0] && drv_listed[0], "drive 0 holds GAMES, listed");
        slot_name(4); check(nm == "GAMES   ", "the DRIVE row's slot for drive 0 says GAMES");
        find("UTIL    ", b_disk, b_tape);
        do_cd(found_ix, 2'd1);
        show_list;
        check(fold_depth == 2'd1 && fold_cat == 2'd1, "into DISKS > UTIL");
        find("GALAGA  ", 0, b_disk); check(found_ix >= 0, "CARTS back at its top");
        check(!drv_listed[0], "GAMES is not in this list, so no star for drive 0");
        find("ZORK    ", b_disk, b_tape); ix_zork = found_ix;
        do_mount(ix_zork, 2'd1);
        check(drv_have[1] && drv_listed[1] && drv_idxs[13:7] == ix_zork,
              "drive 1 holds ZORK, starred at its row");
        slot_name(5); check(nm == "ZORK    ", "drive 1's slot says ZORK");
        slot_name(4); check(nm == "GAMES   ", "drive 0's still says GAMES, though GAMES is not listed here");
        read_sec(2'd1, 8'd0, 8'd1);
        check(!sec_bad && sbuf[0] == 8'h80 && sbuf[255] == 8'h80, "drive 1 reads ZORK sector 0");
        read_sec(2'd0, 8'd1, 8'd3);        // linear 20
        check(!sec_bad && sbuf[0] == 8'd20 && sbuf[100] == 8'd20,
              "drive 0 re-maps to GAMES by its own cluster, not the list");
        read_sec(2'd1, 8'd2, 8'd5);        // linear 40
        check(!sec_bad && sbuf[0] == 8'hA8, "and back to ZORK");
        write_sec(2'd1, 8'd17, 8'd2, 8'h3C);   // linear 307
        check(!sec_bad, "a write to ZORK is accepted");
        write_sec(2'd0, 8'd17, 8'd3, 8'hC3);   // linear 308
        check(!sec_bad, "a write to GAMES, mounted from the top, is accepted");

        $display("NEW BLANK DISK inside UTIL");
        mkdisk_req = 1; pulse_clk; mkdisk_req = 0;
        wait_idle(3000);
        check(mk_stat == 2'd2, "the disk was made");
        show_list;
        check(fold_depth == 2'd1 && fold_cat == 2'd1, "still in UTIL after the re-scan");
        find("NEW00   ", b_disk, b_tape);
        check(found_ix >= 0, "NEW00 is listed in UTIL");
        find("ZORK    ", b_disk, b_tape);
        check(drv_listed[1] && drv_idxs[13:7] == found_ix, "drive 1's star follows ZORK");
        ix_zork = found_ix;

        $display("rename ZORK to ZORK2 inside UTIL");
        saw_ren_ok = 0; saw_ren_err = 0;
        ren_keys = {6'd0, 6'd0, 6'd0, kpos("2"), kpos("K"), kpos("R"), kpos("O"), kpos("Z")};
        act_idx = ix_zork; ren_req = 1; pulse_clk; ren_req = 0;
        // the rename waits for the drive to have been quiet half a second
        wait_idle(1500);
        check(saw_ren_ok && !saw_ren_err, "renamed");
        entry_name(ix_zork); check(nm == "ZORK2   ", "the list shows ZORK2");
        slot_name(5); check(nm == "ZORK2   ", "and drive 1's slot follows the rename");

        $display("up out of UTIL");
        do_up;
        check(fold_depth == 2'd0, "DISKS top");
        slot_name(5); check(nm == "ZORK2   ", "drive 1 still named ZORK2 from outside UTIL");
        find("GAMES   ", b_disk, b_tape);
        check(drv_listed[0] && drv_idxs[6:0] == found_ix, "drive 0's star is back on GAMES");
        check(!drv_listed[1], "ZORK2 is not listed here");
        read_sec(2'd1, 8'd17, 8'd2);
        check(!sec_bad && sbuf[0] == 8'h3C && sbuf[1] == 8'h3D, "drive 1 still reads ZORK2, the written sector");

        // ---- tapes -------------------------------------------------------------
        $display("TAPES > SAVES, CSAVE into BLANK1");
        find("SAVES   ", b_tape, b_rom);
        do_cd(found_ix, 2'd2);
        show_list;
        check(fold_depth == 2'd1 && fold_cat == 2'd2, "into TAPES > SAVES");
        check(drv_listed[0] && !drv_listed[1],
              "after the re-scan: GAMES (DISKS top) starred, ZORK2 (in UTIL) not");
        find("BLANK1  ", b_tape, b_rom); ix_blank1 = found_ix;
        act_idx = ix_blank1; tape_req = 1; pulse_clk; tape_req = 0;
        wait_idle(200);
        check(tape_mounted && tape_listed && tape_idx == ix_blank1 && rec_armed,
              "BLANK1 is on the deck, recordable, starred");
        for (i = 0; i < 300; i = i + 1) begin
            // about 1 ms apart: a real CSAVE is ~190 bytes a second, so a
            // block write is long finished before the next byte comes
            rec_byte = 8'h55 ^ i[7:0]; rec_stb = 1; pulse_clk; rec_stb = 0;
            repeat (27000) @(posedge clk);
            #1;
        end
        repeat (2000) @(posedge clk);
        rec_idle = 1;
        repeat (50) @(posedge clk);
        wait_idle(1000);
        rec_idle = 0;
        entry_name(tape_idx);
        check(tape_mounted && nm == "TAPE04  ", "BLANK1 became TAPE04 in its own folder, back on the deck");

        $display("F12: home");
        do_home;
        check(fold_depth == 2'd0, "home");
        check(!tape_listed, "the tape is not in the TAPES top list, so no star");
        find("SAVES   ", b_tape, b_rom);
        check(found_ix >= 0 && dir_bits[found_ix], "SAVES listed again");
        show_list;

        $display("\nsim reads %0d writes %0d", card.reads, card.writes);
        $display("%0s", fails == 0 ? "RTL ALL PASSED" : "RTL FAILED");
        $finish;
    end

    initial begin
        #(40_000_000_000.0);
        $display("GLOBAL TIMEOUT");
        $finish;
    end
endmodule
`default_nettype wire
