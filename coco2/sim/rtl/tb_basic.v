// Where does the BASIC ROM come from, now that the bitstream has none?
//
// sd_store.v against sim/rtl/sd_card_model.v and a real FAT32 image that
// tools/basic_rom_sim.py builds three ways: a card with a 16 KB ROM and no
// COCO2.CFG, a card with no 16 KB ROM at all, and a card whose COCO2.CFG
// names one.  What this prints, for the Python side to check:
//
//   BOOT <found> <index>     the ROM COCO2.CFG remembered, if any
//   BAS  <found> <index>     the first 16 KB ROM in /ROMS, if any
//   OK   <bas_ok>            a ROM reached the BASIC window
//   ROM  <n> <8 bytes>       how much went in, and the first eight bytes
`timescale 1ns/1ps
`default_nettype none
module tb_basic;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    wire [7:0] n_total, b_disk, b_tape, b_rom, b_cust, wr_data;
    wire [15:0] wr_addr;
    wire wr_en;
    reg  load_req = 0;
    reg  rset_req = 0, rset_std = 0;
    reg  forget_req = 0, hard_req = 0;
    wire [6:0] rs_idx;
    wire rs_seen, rs_std;
    reg  [6:0] act_idx = 0;
    // what a load put into the cartridge window at $C000
    reg  [7:0] cart0 = 0, cart1 = 0;
    reg        cart_seen = 0;
    wire [13:0] rom_addr;
    wire rom_we, bas_ok, busy, decb_loaded, rom_nocart, dk_sig;
    wire [3:0] status, err;

    sd_store dut (
        .clk(clk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(11'd0), .name_char(),
        .load_req(load_req), .mount_req(1'b0), .mount_drv(2'd0),
        .tape_req(1'b0), .eject_req(1'b0), .mkdisk_req(1'b0),
        .mk_stat(), .new_num(),
        .cd_req(1'b0), .cd_up(1'b0), .cd_home(1'b0), .cd_cat(2'd0),
        .fold_cat(), .fold_depth(), .dir_bits(), .cd_busy(), .dsk_listed(),
        .drv_listed(), .tape_listed(),
        .forget_req(forget_req), .hard_req(hard_req), .act_idx(act_idx),
        .rset_req(rset_req), .rset_std(rset_std), .rs_idx(rs_idx), .rs_seen(rs_seen),
        .rs_std(rs_std), .rs_busy(),
        .ren_req(1'b0), .ren_keys(48'd0), .ren_ok(), .ren_err(), .ren_why(),
        .busy(busy), .busy_wronly(), .wr_slot(1'b1), .wr_addr(wr_addr), .wr_data(wr_data), .wr_en(wr_en),
        .rom_addr(rom_addr), .rom_we(rom_we), .decb_loaded(decb_loaded),
        .dk_sig(dk_sig),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(),
        .secw_req(1'b0), .secw_ack(), .secw_err(),
        .rec_stb(1'b0), .rec_byte(8'd0), .rec_idle(1'b0), .rec_armed(),
        .wbuf_we(1'b0), .wbuf_addr(8'd0), .wbuf_data(8'd0),
        .rom_nocart(rom_nocart),
        .bas_ok(bas_ok),
        .sec_req(1'b0), .sec_track(8'd0), .sec_sector(8'd0), .sec_drive(2'd0),
        .sec_ack(), .sec_err(),
        .dsk_mounted(), .dsk_idx(), .drv_have(), .drv_idxs(), .cur_drv(),
        .dsk_secs(), .buf_addr(8'd0), .buf_data(),
        .tape_mounted(), .tape_idx(), .tape_size(),
        .tape_need(1'b0), .tape_pos(32'd0), .tape_ready(),
        .tape_addr(8'd0), .prn_stb(1'b0), .prn_byte(8'd0), .prn_busy(), .au_go(1'b0), .status(status), .err(err)
    );

    // what reached the BASIC window, and where
    // A model of the BASIC window, so the checks can read what the machine
    // would actually run rather than guess from write counts.
    reg [7:0] win [0:16383];
    integer nrom = 0, a;
    initial for (a = 0; a < 16384; a = a + 1) win[a] = 8'h00;
    always @(posedge clk) if (rom_we) begin
        a = rom_addr;
        win[a] = wr_data;
        nrom = nrom + 1;
    end
    // ... and of the cartridge window, $C000-$DFFF
    reg [7:0] cwin [0:8191];
    initial for (a = 0; a < 8192; a = a + 1) cwin[a] = 8'h00;
    always @(posedge clk) if (wr_en) begin
        if (wr_addr == 16'hC000) begin cart0 = wr_data; cart_seen = 1; end
        if (wr_addr == 16'hC001) cart1 = wr_data;
        if (wr_addr[15:13] == 3'b110) cwin[wr_addr[12:0]] = wr_data;
    end
    // a sum of each window, to compare with the file that went in
    integer sum_w, sum_c;
    task sums;
        begin
            sum_w = 0; sum_c = 0;
            for (a = 0; a < 16384; a = a + 1) sum_w = sum_w + win[a];
            for (a = 0; a < 8192; a = a + 1)  sum_c = sum_c + cwin[a];
            $display("SUMS %0d %0d", sum_w, sum_c);
        end
    endtask

    task wait_idle(input integer max_ms);
        integer n;
        begin
            n = 0;
            while (!(dut.st == 27 && !busy && !dut.load_pending
                     && !dut.tapem_pending && dut.status == 4'd10)
                   && n < max_ms * 27000) begin
                @(posedge clk); n = n + 1;
            end
            repeat (4) @(posedge clk);
            #1;
        end
    endtask

    // Pick a ROM off the COCO ROMS list, the way menu.v does.
    task pick(input integer ix);
        begin
            act_idx = ix; load_req = 1;
            @(posedge clk); #1; load_req = 0;
            wait_idle(4000);
            repeat (27000) @(posedge clk);
            wait_idle(4000);
        end
    endtask

    // Pick a ROM set, the way menu.v does: a folder of /CUSTOM, or STANDARD.
    // The machine saves it and is built again, so wait for all of that.
    task pickset(input integer ix, input integer std);
        begin
            act_idx = ix; rset_std = std; rset_req = 1;
            @(posedge clk); #1; rset_req = 0;
            repeat (27000 * 20) @(posedge clk);
            wait_idle(4000);
            repeat (27000) @(posedge clk);
            wait_idle(4000);
        end
    endtask

    task report;
        begin
            $display("OK %0d", bas_ok);
            $display("ROM %0d", nrom);
            $write("EXT");
            for (i = 0; i < 4; i = i + 1) $write(" %02x", win[i]);
            $write("\n");
            $write("COL");
            for (i = 0; i < 4; i = i + 1) $write(" %02x", win[14'h2000 + i]);
            $write("\n");
            $display("VEC %02x%02x", win[14'h3FFE], win[14'h3FFF]);
            $display("CART %0d %02x%02x %0d %0d %0d",
                 cart_seen, cart0, cart1, decb_loaded, rom_nocart, dk_sig);
            $display("RS %0d %0d %0d %0d %07x", rs_std, rs_seen, rs_idx, dut.rs_bad, dut.rs_clust);
            sums;
            $display("ENTRIES %0d %0d %0d", n_total, b_rom, b_cust);
            $write("DIRS");
            for (i = 0; i < 128; i = i + 1) if (dut.is_dir_v[i]) $write(" %0d", i);
            $write("\n");
        end
    endtask

    integer i;
    initial begin
        repeat (8) @(posedge clk); #1;
        rst_n = 1;
        wait_idle(4000);
        // a load that is still running has not finished writing the window
        repeat (27000) @(posedge clk);
        wait_idle(4000);
        $display("BAS %0d %0d", dut.bas_rank, dut.bas_idx);
        $display("OK %0d", bas_ok);
        // What the 6809 would see: the two halves' first four bytes, and the
        // reset vector it would take out of $BFFE.
        $display("ROM %0d", nrom);
        $write("EXT");
        for (i = 0; i < 4; i = i + 1) $write(" %02x", win[i]);
        $write("\n");
        $write("COL");
        for (i = 0; i < 4; i = i + 1) $write(" %02x", win[14'h2000 + i]);
        $write("\n");
        $display("VEC %02x%02x", win[14'h3FFE], win[14'h3FFF]);
        $display("ENTRIES %0d %0d %0d", n_total, b_rom, b_cust);
        $display("CART %0d %02x%02x %0d %0d %0d",
                 cart_seen, cart0, cart1, decb_loaded, rom_nocart, dk_sig);
        sums;
        // +pick=<n> then picks that catalogue entry and reports again
        if ($value$plusargs("pick=%d", i)) begin
            nrom = 0; cart_seen = 0;
            pick(i);
            $display("-- picked");
            $display("OK %0d", bas_ok);
            $display("ROM %0d", nrom);
            $write("EXT");
            for (i = 0; i < 4; i = i + 1) $write(" %02x", win[i]);
            $write("\n");
            $write("COL");
            for (i = 0; i < 4; i = i + 1) $write(" %02x", win[14'h2000 + i]);
            $write("\n");
            $display("VEC %02x%02x", win[14'h3FFE], win[14'h3FFF]);
            $display("CART %0d %02x%02x %0d %0d %0d",
                 cart_seen, cart0, cart1, decb_loaded, rom_nocart, dk_sig);
            sums;
        end
        // +rset=<n>: pick the folder at entry n as the ROM set; +rstd: STANDARD
        if ($value$plusargs("rset=%d", i)) begin
            nrom = 0; cart_seen = 0;
            pickset(i, 0);
            $display("-- picked");
            report;
        end
        // +hard: HARD RESET; +forget: the menu's ROM row.  The cartridge
        // window is wiped first, so what is there after was loaded again.
        if ($test$plusargs("hard") || $test$plusargs("forget")) begin
            for (a = 0; a < 8192; a = a + 1) cwin[a] = 8'h00;
            nrom = 0; cart_seen = 0;
            if ($test$plusargs("hard")) hard_req = 1; else forget_req = 1;
            @(posedge clk); #1; hard_req = 0; forget_req = 0;
            wait_idle(4000);
            repeat (27000) @(posedge clk);
            wait_idle(4000);
            $display("-- picked");
            report;
        end
        if ($test$plusargs("rstd")) begin
            nrom = 0; cart_seen = 0;
            pickset(0, 1);
            $display("-- picked");
            report;
        end
        $display("RS %0d %0d %0d %0d %07x", rs_std, rs_seen, rs_idx, dut.rs_bad, dut.rs_clust);
        $write("DIRS");
        for (i = 0; i < 128; i = i + 1) if (dut.is_dir_v[i]) $write(" %0d", i);
        $write("\n");
        $display("TB DONE");
        $finish;
    end

    initial begin
        #3_000_000_000;
        $display("TIMEOUT status=%0d err=%0d st=%0d", status, err, dut.st);
        $finish;
    end
endmodule
`default_nettype wire
