// A card that stalls one sector read: does the drive survive it?
//
// This is the one fault path no other testbench can reach.  tb_dskcon and
// tb_dir STAND IN for sd_store, so a failure inside it is invisible to them;
// this drives the real sd_store against sim/rtl/sd_card_model.v with
// +deadms=<n>, which makes one read answer its command and then never send a
// data token.  sd_store's token wait (TOK_SEC, shrunk here) then expires.
//
// What must happen, and did not before 260921.06a: the failure is ANSWERED --
// sec_ack with sec_err -- and sd_store goes back to H_IDLE ready to serve the
// next request.  Swallowing it left fdc1793's BUSY set for ever, which froze
// the machine, and left sd_store parked where no CoCo reset could reach it.
//
// Prints, for the Python side to check:
//   MOUNT <ok>
//   SEC1 <ack> <err>        the stalled read
//   IDLE1 <st>              where sd_store went after it
//   SEC2 <ack> <err>        a read straight after it
//   BYTES <n>               non-zero bytes the second read delivered
`timescale 1ns/1ps
`default_nettype none
module tb_secfail;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    wire sd_clk, sd_mosi, sd_miso, sd_cs;
    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    wire [7:0] n_total, b_disk, b_tape, b_rom, b_cust;
    wire busy, dsk_mounted, sec_ack, sec_err;
    wire [3:0] status, err;
    reg  mount_req = 0, sec_req = 0;
    reg  [7:0] want_sector = 8'd2;
    reg  [6:0] act_idx = 0;
    reg  [7:0] buf_addr = 0;
    wire [7:0] buf_data;

    // 200 polls instead of 262143: the recovery is the point, not the wait.
    sd_store #(.TOK_SEC(20'd200)) dut (
        .clk(clk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(11'd0), .name_char(),
        .load_req(1'b0), .mount_req(mount_req), .mount_drv(2'd0),
        .tape_req(1'b0), .eject_req(1'b0), .mkdisk_req(1'b0),
        .mk_stat(), .new_num(),
        .cd_req(1'b0), .cd_up(1'b0), .cd_home(1'b0), .cd_cat(2'd0),
        .fold_cat(), .fold_depth(), .dir_bits(), .cd_busy(), .dsk_listed(),
        .drv_listed(), .tape_listed(),
        .forget_req(1'b0), .hard_req(1'b0), .act_idx(act_idx),
        .ren_req(1'b0), .ren_keys(48'd0), .ren_ok(), .ren_err(), .ren_why(),
        .busy(busy), .busy_wronly(), .wr_slot(1'b1), .wr_addr(), .wr_data(), .wr_en(),
        .rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(), .secw_req(1'b0), .secw_ack(), .secw_err(),
        .rec_stb(1'b0), .rec_byte(8'd0), .rec_idle(1'b0), .rec_armed(),
        .wbuf_we(1'b0), .wbuf_addr(8'd0), .wbuf_data(8'd0),
        .rom_nocart(), .bas_ok(),
        .sec_req(sec_req), .sec_track(8'd17), .sec_sector(want_sector),
        .sec_drive(2'd0), .sec_ack(sec_ack), .sec_err(sec_err),
        .dsk_mounted(dsk_mounted), .dsk_idx(), .drv_have(), .drv_idxs(),
        .cur_drv(), .dsk_secs(),
        .buf_addr(buf_addr), .buf_data(buf_data),
        .tape_mounted(), .tape_idx(), .tape_size(),
        .tape_need(1'b0), .tape_pos(32'd0), .tape_ready(),
        .tape_addr(8'd0), .prn_stb(1'b0), .prn_byte(8'd0), .prn_busy(), .au_go(1'b0), .status(status), .err(err)
    );

    task wait_idle(input integer max_ms);
        integer n;
        begin
            n = 0;
            while (!(dut.st == 27 && !busy && dut.status == 4'd10)
                   && n < max_ms * 27000) begin @(posedge clk); n = n + 1; end
            repeat (4) @(posedge clk); #1;
        end
    endtask

    // One sector request, answered or not.  Returns what came back.
    reg got_ack, got_err;
    task read_sector(input integer max_ms);
        integer n;
        begin
            got_ack = 0; got_err = 0;
            sec_req = 1; @(posedge clk); #1; sec_req = 0;
            n = 0;
            while (!got_ack && n < max_ms * 27000) begin
                @(posedge clk);
                if (sec_ack) begin got_ack = 1; got_err = sec_err; end
                n = n + 1;
            end
            repeat (8) @(posedge clk); #1;
        end
    endtask

    integer i, nz, stall, nreads, stallmount;
    initial begin
        if (!$value$plusargs("stall=%d", stall)) stall = 0;
        // +stallmount=1 stalls a read inside the MOUNT's own cluster-chain
        // walk, not the sector read.  That failure used to park sd_store in
        // S_ERROR for ever, where no CoCo reset could reach it: the card was
        // dead for the whole power-on.
        if (!$value$plusargs("stallmount=%d", stallmount)) stallmount = 0;
        repeat (8) @(posedge clk); #1;
        rst_n = 1;
        wait_idle(4000);
        $display("T_SCANDONE %0d ms", $time / 1000000);
        // mount the one .DSK on the card: with no cartridges it is entry 0
        act_idx = b_disk[6:0];
        if (stallmount != 0) begin
            card.deadarm = 1'b1;
            $display("  (stall armed for the mount's own read)");
        end
        mount_req = 1; @(posedge clk); #1; mount_req = 0;
        wait_idle(4000);
        // the mount finishes a little after the card goes idle
        // The mount ends with a warm reset of the CoCo (H_MNTRST), so wait
        // for the card to be idle AND the drive to be there, not just for
        // dsk_mounted to go high once.
        i = 0;
        while (!(dsk_mounted && dut.st == 27 && status == 4'd10)
               && i < 900 * 27000) begin @(posedge clk); i = i + 1; end
        repeat (8) @(posedge clk); #1;
        $display("MOUNT %0d  (st=%0d status=%0d drv=%b) at %0d ms",
                 dsk_mounted, dut.st, status, dut.drv_have, $time / 1000000);
        // A mount whose read stalled must leave the card ALIVE: it has to
        // REACH H_IDLE, ready to be asked again.  Sampling `st` once is no
        // good -- the power-up chain carries on and it may be busy with
        // something else by then -- so wait for it.
        // The window has to clear the token timeout, which is the long
        // 20'hFFFFF one outside PH_SEC -- about 1.2 s, not the 200 ticks the
        // harness sets for a sector read.  Measured, hence 2500 ms.
        i = 0;
        while (dut.st != 27 && i < 2500 * 27000) begin @(posedge clk); i = i + 1; end
        $display("MSTATE %0d", (dut.st == 27) ? 1 : 0);
        $display("  (H_IDLE again at %0d ms)", $time / 1000000);
        if (stallmount != 0) begin
            // ... and a second attempt must work, the card now answering.
            mount_req = 1; @(posedge clk); #1; mount_req = 0;
            i = 0;
            while (!(dsk_mounted && dut.st == 27 && status == 4'd10)
                   && i < 900 * 27000) begin @(posedge clk); i = i + 1; end
            repeat (8) @(posedge clk); #1;
            $display("REMOUNT %0d", dsk_mounted);
        end

        // Arm the stall for the very next read: the sector one.
        if (stall != 0) begin
            card.deadarm = 1'b1;
            $display("  (stall armed for the next read)");
        end

        $display("T_SEC1 %0d ms", $time / 1000000);
        read_sector(2000);
        $display("SEC1 %0d %0d", got_ack, got_err);
        $display("T_SEC1DONE %0d ms", $time / 1000000);
        $display("IDLE1 %0d", dut.st);

        read_sector(2000);
        $display("SEC2 %0d %0d", got_ack, got_err);
        nz = 0;
        for (i = 0; i < 256; i = i + 1) begin
            buf_addr = i[7:0];
            repeat (3) @(posedge clk); #1;
            if (buf_data != 8'h00) nz = nz + 1;
        end
        $display("BYTES %0d", nz);

        // --- the one-sector cache -------------------------------------
        // DECB gives up on a slow read and asks for the SAME sector again.
        // That retry must be answered out of dbuf without going back to the
        // card, or it is just as slow as the read it is retrying and the
        // machine never gets past it.
        nreads = card.reads;
        read_sector(2000);
        $display("SAME %0d %0d %0d", got_ack, got_err, card.reads - nreads);
        nz = 0;
        for (i = 0; i < 256; i = i + 1) begin
            buf_addr = i[7:0];
            repeat (3) @(posedge clk); #1;
            if (buf_data != 8'h00) nz = nz + 1;
        end
        $display("SAMEBYTES %0d", nz);

        // A different sector must still go to the card.
        want_sector = 8'd3;
        nreads = card.reads;
        read_sector(2000);
        $display("OTHER %0d %0d %0d", got_ack, got_err, card.reads - nreads);
        $display("TB DONE");
        $finish;
    end

    initial begin
        #4_000_000_000;
        $display("TIMEOUT st=%0d status=%0d err=%0d", dut.st, status, err);
        $finish;
    end
endmodule
`default_nettype wire
