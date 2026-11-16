// Does the FPGA see the card the SD card tool just wrote?
//
// sd_store.v itself, against sd_card_model.v reading an image that
// coco3_sdcard/tests/test_rtl.py has built with mkfs.vfat and filled by
// running the real transfer into it.  This does not check the card -- the
// tool's own tests do that -- it DUMPS what the FPGA lists: the home menu,
// then every folder it can open, one and two levels down, in the order the
// menu shows them.  The Python side compares that with what the tool said
// the menu would be.
//
//   LIST <n_total> <b_disk> <b_tape> <b_rom> <fold_cat> <fold_depth>
//   ENT  <i> <D|F> <eight-character name>
//   END
//   OPEN <cat> <folder>            (and OPEN2 <cat> <folder> <folder>)
//   BOOT <found> <index>
//   AUTO <ready> <index> <kind> <ml> <name>     the /AUTO program
//   AUTOGO <disk mounted> <drive 0 holds it> <tape on deck> <tape is it>
//                                  after asking for it as autostart.v does
`timescale 1ns/1ps
`default_nettype none
module tb_sdtool;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    reg  [10:0] name_addr = 0;
    wire [7:0]  name_char;
    reg  cd_req = 0, cd_up = 0, cd_home = 0;
    reg  [1:0] cd_cat = 0;
    reg  [6:0] act_idx = 0;

    wire [7:0] n_total, b_disk, b_tape, b_rom, b_cust;
    wire [1:0] fold_cat, fold_depth;
    wire [127:0] dir_bits;
    wire cd_busy, busy;
    wire [3:0] status, err;

    // the auto start's request, wired as coco3_top wires it
    reg  auto_go = 0;
    wire au_ready, au_ml;
    wire [6:0] au_idx;
    wire [1:0] au_kind;
    wire [47:0] au_name;
    wire dsk_mounted, tape_mounted;
    wire [6:0] dsk_idx, tape_idx;
    wire [3:0] drv_have;

    sd_store dut (
        .clk(clk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(name_addr), .name_char(name_char),
        .load_req(1'b0), .mount_req(auto_go && (au_kind == 2'd1)), .mount_drv(2'd0),
        .tape_req(auto_go && (au_kind == 2'd2)), .eject_req(1'b0), .mkdisk_req(1'b0),
        .mk_stat(), .new_num(),
        .cd_req(cd_req), .cd_up(cd_up), .cd_home(cd_home), .cd_cat(cd_cat),
        .fold_cat(fold_cat), .fold_depth(fold_depth), .dir_bits(dir_bits),
        .cd_busy(cd_busy), .dsk_listed(), .drv_listed(), .tape_listed(),
        .forget_req(1'b0), .hard_req(1'b0), .act_idx(auto_go ? au_idx : act_idx),
        .ren_req(1'b0), .ren_keys(48'd0), .ren_ok(), .ren_err(), .ren_why(),
        .busy(busy), .busy_wronly(), .wr_slot(1'b1), .wr_addr(), .wr_data(), .wr_en(),
        .rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(),
        .secw_req(1'b0), .secw_ack(), .secw_err(),
        .rec_stb(1'b0), .rec_byte(8'd0), .rec_idle(1'b0), .rec_armed(),
        .wbuf_we(1'b0), .wbuf_addr(8'd0), .wbuf_data(8'd0),
        .rom_nocart(),
        .sec_req(1'b0), .sec_track(8'd0), .sec_sector(8'd0), .sec_drive(2'd0),
        .sec_ack(), .sec_err(),
        .dsk_mounted(dsk_mounted), .dsk_idx(dsk_idx), .drv_have(drv_have), .drv_idxs(), .cur_drv(),
        .dsk_secs(), .buf_addr(8'd0), .buf_data(),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx), .tape_size(),
        .tape_need(1'b0), .tape_pos(32'd0), .tape_ready(),
        .tape_addr(8'd0), .prn_stb(1'b0), .prn_byte(8'd0), .prn_busy(),
        .au_ready(au_ready), .au_idx(au_idx), .au_kind(au_kind), .au_ml(au_ml),
        .au_name(au_name), .au_go(auto_go), .status(status), .err(err)
    );

    integer fails = 0;

    task pulse_clk; begin @(posedge clk); #1; end endtask

    task wait_idle(input integer max_ms);
        integer n;
        begin
            n = 0;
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
            repeat (4) @(posedge clk);
            #1;
            if (n >= max_ms * 27000) begin
                $display("  TIMEOUT waiting for idle (st=%0d status=%0d err=%0d)",
                         dut.st, status, err);
                fails = fails + 1;
            end
        end
    endtask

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

    task dump_list;
        integer i;
        begin
            $display("LIST %0d %0d %0d %0d %0d %0d", n_total, b_disk, b_tape,
                     b_rom, fold_cat, fold_depth);
            for (i = 0; i < n_total; i = i + 1) begin
                entry_name(i);
                $display("ENT %0d %0s %0s", i, dir_bits[i] ? "D" : "F", nm);
            end
            $display("END");
        end
    endtask

    task do_cd(input integer ix, input [1:0] cat);
        begin
            act_idx = ix; cd_cat = cat; cd_req = 1; pulse_clk; cd_req = 0;
            wait_idle(300);
        end
    endtask
    task do_up;   begin cd_up = 1;   pulse_clk; cd_up = 0;   wait_idle(300); end endtask
    task do_home; begin cd_home = 1; pulse_clk; cd_home = 0; wait_idle(300); end endtask

    // where a category's entries are in the catalogue
    integer lo, hi;
    task bounds(input integer cat);
        begin
            lo = (cat == 0) ? 0 : (cat == 1) ? b_disk : b_tape;
            hi = (cat == 0) ? b_disk : (cat == 1) ? b_tape : b_rom;
        end
    endtask

    // the nth folder row of a category, -1 when there is no such row
    integer nth_ix;
    task nth_dir(input integer cat, input integer n);
        integer i, c;
        begin
            bounds(cat);
            nth_ix = -1; c = 0;
            for (i = lo; i < hi; i = i + 1)
                if (dir_bits[i] && nth_ix < 0) begin
                    if (c == n) nth_ix = i;
                    c = c + 1;
                end
        end
    endtask

    // the name as autostart.v gets it, six bits a character, back to ASCII
    reg [63:0] au_text;
    integer k;
    always @(*) begin
        for (k = 0; k < 8; k = k + 1)
            au_text[8*k +: 8] = au_name[6*k + 5] ? {3'b010, au_name[6*k +: 5]}
                                                 : {3'b001, au_name[6*k +: 5]};
    end

    integer cat, a, b;
    reg [63:0] name1, name2;
    reg more, more2;

    initial begin
        repeat (8) @(posedge clk);
        #1;
        rst_n = 1;
        wait_idle(4000);
        $display("OPEN -1");
        dump_list;

        for (cat = 0; cat < 3; cat = cat + 1) begin
            a = 0; more = 1;
            while (more) begin
                do_home;
                nth_dir(cat, a);
                if (nth_ix < 0) more = 0;
                else begin
                    entry_name(nth_ix); name1 = nm;
                    do_cd(nth_ix, cat[1:0]);
                    $display("OPEN %0d %0s", cat, name1);
                    dump_list;
                    b = 0; more2 = 1;
                    while (more2) begin
                        nth_dir(cat, b);
                        if (nth_ix < 0) more2 = 0;
                        else begin
                            entry_name(nth_ix); name2 = nm;
                            do_cd(nth_ix, cat[1:0]);
                            $display("OPEN2 %0d %0s %0s", cat, name1, name2);
                            dump_list;
                            do_up;
                            b = b + 1;
                        end
                    end
                    a = a + 1;
                end
            end
        end
        do_home;
        $display("AUTO %0d %0d %0d %0d %0s", au_ready, au_idx, au_kind, au_ml, au_text);
        if (au_ready) begin
            auto_go = 1; pulse_clk; auto_go = 0;
            wait_idle(300);
            $display("AUTOGO %0d %0d %0d %0d", dsk_mounted && drv_have[0],
                     dut.drv_idx[0] == au_idx, tape_mounted, tape_idx == au_idx);
        end
        if (fails == 0) $display("RTL DUMP DONE");
        else             $display("RTL DUMP FAILED");
        $finish;
    end

    initial begin
        #4_000_000_000;
        $display("  TIMEOUT: the whole run took too long");
        $finish;
    end
endmodule
`default_nettype wire
