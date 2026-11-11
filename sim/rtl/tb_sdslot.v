// Two SD sockets on one sd_store, steered the way coco2_top steers them: the
// Tang Nano's own slot (A, slot 0) and the carrier board's (B, slot 1 --
// CoCo Nano REV 6 J5, the Full CoCo's J5).  tools/sdslot_sim.py runs it with
// a card in A only, in B only, in both and in neither.
//
//   +a=1 / +b=1   a card in that socket (otherwise the socket is empty and
//                 its MISO sits at the pull-up)
//
// Prints:  RESULT <status> <err> <slot> <A clocks> <B clocks>
`timescale 1ns/1ps
`default_nettype none
module tb_sdslot;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg have_a = 0, have_b = 0;

    // the steering in coco2_top.v
    wire spi_clk, spi_mosi, spi_cs, slot;
    wire a_clk  = slot ? 1'b0 : spi_clk;
    wire a_mosi = slot ? 1'b1 : spi_mosi;
    wire a_cs   = slot ? 1'b1 : spi_cs;
    wire b_clk  = slot ? spi_clk  : 1'b0;
    wire b_mosi = slot ? spi_mosi : 1'b1;
    wire b_cs   = slot ? spi_cs   : 1'b1;
    wire a_card, b_card;
    wire a_miso = have_a ? a_card : 1'b1;
    wire b_miso = have_b ? b_card : 1'b1;
    wire spi_miso = slot ? b_miso : a_miso;

    sd_card_model #(.IMAGE("card_a.img")) card_a (
        .sck(a_clk), .mosi(a_mosi), .cs_n(a_cs), .miso(a_card));
    sd_card_model #(.IMAGE("card_b.img")) card_b (
        .sck(b_clk), .mosi(b_mosi), .cs_n(b_cs), .miso(b_card));

    integer a_edges = 0, b_edges = 0;
    always @(posedge a_clk) a_edges = a_edges + 1;
    always @(posedge b_clk) b_edges = b_edges + 1;

    wire busy;
    wire [3:0] status, err;

    sd_store dut (
        .clk(clk), .rst_n(rst_n),
        .sd_clk(spi_clk), .sd_mosi(spi_mosi), .sd_miso(spi_miso), .sd_cs(spi_cs),
        .slot(slot),
        .n_total(), .b_disk(), .b_tape(), .b_rom(),
        .b_cust(),
        .name_addr(11'd0), .name_char(),
        .load_req(1'b0), .mount_req(1'b0), .mount_drv(2'd0),
        .tape_req(1'b0), .eject_req(1'b0), .mkdisk_req(1'b0),
        .mk_stat(), .new_num(),
        .cd_req(1'b0), .cd_up(1'b0), .cd_home(1'b0), .cd_cat(2'd0),
        .fold_cat(), .fold_depth(), .dir_bits(), .cd_busy(), .dsk_listed(),
        .drv_listed(), .tape_listed(),
        .forget_req(1'b0), .hard_req(1'b0), .act_idx(7'd0),
        .rset_req(1'b0), .rset_std(1'b0), .rs_idx(), .rs_seen(),
        .rs_std(), .rs_busy(),
        .ren_req(1'b0), .ren_keys(48'd0), .ren_ok(), .ren_err(), .ren_why(),
        .busy(busy), .busy_wronly(), .wr_slot(1'b1), .wr_addr(), .wr_data(), .wr_en(),
        .rom_addr(), .rom_we(), .decb_loaded(),
        .dk_sig(),
        .set_data(16'h0001), .set_save(1'b0), .set_loaded(), .set_valid(),
        .set_present(),
        .secw_req(1'b0), .secw_ack(), .secw_err(),
        .rec_stb(1'b0), .rec_byte(8'd0), .rec_idle(1'b0), .rec_armed(),
        .wbuf_we(1'b0), .wbuf_addr(8'd0), .wbuf_data(8'd0),
        .rom_nocart(),
        .bas_ok(),
        .sec_req(1'b0), .sec_track(8'd0), .sec_sector(8'd0), .sec_drive(2'd0),
        .sec_ack(), .sec_err(),
        .dsk_mounted(), .dsk_idx(), .drv_have(), .drv_idxs(), .cur_drv(),
        .dsk_secs(), .buf_addr(8'd0), .buf_data(),
        .tape_mounted(), .tape_idx(), .tape_size(),
        .tape_need(1'b0), .tape_pos(32'd0), .tape_ready(),
        .tape_addr(8'd0), .prn_stb(1'b0), .prn_byte(8'd0), .prn_busy(), .au_go(1'b0), .status(status), .err(err)
    );

    integer n;
    initial begin
        if ($test$plusargs("a=1")) have_a = 1;
        if ($test$plusargs("b=1")) have_b = 1;
        repeat (8) @(posedge clk); #1;
        rst_n = 1;
        // ready (10) or failed (15), and nothing still running
        n = 0;
        while (!((status == 4'd10 && dut.st == 27 && !busy) || status == 4'd15)
               && n < 27000 * 4000) begin
            @(posedge clk); n = n + 1;
        end
        repeat (100) @(posedge clk);
        $display("RESULT %0d %0d %0d %0d %0d", status, err, slot, a_edges, b_edges);
        $display("TIME_MS %0d", n / 27000);
        $finish;
    end
endmodule

`default_nettype wire
