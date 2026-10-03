// NitrOS-9 booting from a floppy image, on the real RTL (2026-09-29).
//
// Made from tb_warm.v: the same CPU, SAM, RAM, ROM, PIAs, WD1793 and VDG, the
// same stand-in for sd_store, and RAM loaded as it stands at Disk BASIC's OK
// prompt.  It types DOS instead of DIR and runs until NitrOS-9's shell prompt
// is on the screen.  HALT is wired as coco2_top wires it (+halt=0 ties it
// off, as the FPGA was before 20260929.03b) -- NitrOS-9's floppy drivers
// wait on HALT for the first byte of every sector.
//
//   tools/nitros9_rtl_sim.sh  builds and runs it
// CPU, SAM, RAM, ROM, both PIAs, the WD1793 model and the VDG (which clocks E
// and raises the 60 Hz interrupt) are the synthesised modules themselves.
// The testbench stands in for sd_store: it puts the disk ROM into the
// cartridge window the way the loader does, mounts a .DSK the way a mount
// does (warm reset, $0982 cleared), serves sectors with SD-like latency, and
// types on the keyboard matrix.
`timescale 1ns/1ps
`default_nettype none
module tb_nitros9;
    reg pclk = 0;
    always #18.518 pclk = ~pclk;          // 27 MHz

    reg rst_n = 0;

    // ---- CoCo reset, as coco2_top does it: any request restarts a 16-bit hold
    reg rst_req = 0;
    reg [15:0] coco_rst_cnt = 16'hFFFF;
    wire coco_rst_n = rst_n && (&coco_rst_cnt);
    reg cart_busy = 0;                    // the loader holding the machine
    always @(posedge pclk) begin
        if (!rst_n)                    coco_rst_cnt <= 16'd0;
        else if (rst_req || cart_busy) coco_rst_cnt <= 16'd0;
        else if (!(&coco_rst_cnt))     coco_rst_cnt <= coco_rst_cnt + 16'd1;
    end

    // ---- video timing and VDG
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire de, hsync_n, vsync_n;
    video_timing vt (.clk(pclk), .rst_n(rst_n), .pal(1'b0),
        .hcount(hcount), .vcount(vcount), .h_total(h_total), .v_total(v_total),
        .v_active(v_active), .de(de), .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start());

    wire [15:0] cpu_addr; wire [7:0] cpu_dout; reg [7:0] cpu_din; wire cpu_rnw;
    wire cpu_e, cpu_q, e_falling, q_falling, cpu_lic;
    wire sel_ram, sel_rom, sel_cart, sel_pia0, sel_pia1, sel_cts, sel_sam, sel_vector;
    wire [15:0] vdg_base; wire [2:0] sam_v; wire map_type;
    wire vdg_line_start; wire [5:0] vdg_line_cyc;
    wire [15:0] vram_addr; wire [7:0] vram_data;
    wire [10:0] vdg_cg_addr; wire [7:0] vdg_cg_data;
    wire [23:0] rgb; wire vdg_hs_n, vdg_fs_n;
    wire [7:0] pia1_pb_out;

    mc6847 vdg (.clk(pclk), .rst_n(rst_n), .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_active(v_active), .de(de),
        .ag(pia1_pb_out[7]), .gm(pia1_pb_out[6:4]), .css(pia1_pb_out[3]),
        .artifact(2'd0), .t1(1'b0), .vdg_base(vdg_base), .sam_v(sam_v),
        .vram_addr(vram_addr), .vram_data(vram_data),
        .cg_addr(vdg_cg_addr), .cg_data(vdg_cg_data),
        .e_falling(e_falling), .line_cyc(vdg_line_cyc), .line_start(vdg_line_start),
        .rgb(rgb), .hs_n(vdg_hs_n), .fs_n(vdg_fs_n));
    coco_charrom charrom (.clk(pclk), .a_addr(vdg_cg_addr), .a_dout(vdg_cg_data),
        .b_addr(11'd0), .b_dout());

    // ---- 6809
    wire fdc_nmi;
    wire pia0_irq, pia1_irq;
    reg  use_halt = 1;
    integer halt_arg;
`ifdef OLD_CPU
    mc6809i #(.ILLEGAL_INSTRUCTIONS("GHOST")) cpu (
        .D(cpu_din), .DOut(cpu_dout), .ADDR(cpu_addr), .RnW(cpu_rnw),
        .E(cpu_e), .Q(cpu_q), .nIRQ(~pia0_irq), .nFIRQ(~pia1_irq), .nNMI(~fdc_nmi),
        .nHALT(~(fdc_halt && use_halt)), .nRESET(coco_rst_n), .nDMABREQ(1'b1),
        .BS(), .BA(), .AVMA(), .BUSY(), .LIC(cpu_lic), .RegData());
`else
    cpu6809e cpu (
        .clk(pclk), .e_fall(e_falling), .q_fall(q_falling),
        .D(cpu_din), .DOut(cpu_dout), .ADDR(cpu_addr), .RnW(cpu_rnw),
        .nIRQ(~pia0_irq), .nFIRQ(~pia1_irq), .nNMI(~fdc_nmi),
        .nHALT(~(fdc_halt && use_halt)), .nRESET(coco_rst_n), .LIC(cpu_lic));
`endif

    sam sam_inst (.clk(pclk), .rst_n(rst_n), .coco_rst_n(coco_rst_n),
        .cpu_addr(cpu_addr), .cpu_rnw(cpu_rnw), .cpu_vma(1'b1),
        .cpu_e(cpu_e), .cpu_q(cpu_q), .e_falling(e_falling), .q_falling(q_falling),
        .line_start(vdg_line_start), .pal(1'b0), .line_cyc(vdg_line_cyc),
        .force_rate(2'd0),
        .sel_ram(sel_ram), .sel_rom(sel_rom), .sel_cart(sel_cart),
        .sel_pia0(sel_pia0), .sel_pia1(sel_pia1), .sel_cts(sel_cts),
        .sel_sam(sel_sam), .sel_vector(sel_vector),
        .vdg_base(vdg_base), .sam_v(sam_v), .map_type(map_type));

    // ---- memory
    wire [7:0] ram_dout;
    wire ram_we = sel_ram && !cpu_rnw && e_falling;
    coco_ram64k ram (.clk(pclk), .a_addr(cpu_addr), .a_we(ram_we), .a_din(cpu_dout),
        .a_dout(ram_dout), .c_we(1'b0), .c_dout(), .b_addr(vram_addr), .b_dout(vram_data));
    wire [13:0] rom_addr = sel_vector ? {10'b11_1111_1111, cpu_addr[3:0]} : cpu_addr[13:0];
    wire [7:0] rom_dout;
    coco_rom_basic rom (.clk(pclk), .addr(rom_addr), .dout(rom_dout),
        .wr_addr(14'd0), .wr_data(8'd0), .we(1'b0));

    // ---- keyboard matrix from the testbench
    reg  [55:0] keys = 56'd0;
    wire [7:0] pia0_pa_out, pia0_pb_out, pia0_pa_ddr, pia0_pb_ddr, pia0_dout;
    wire pia0_ca2, pia0_cb2;
    wire [7:0] pia0_cra, pia0_crb, pia1_cra, pia1_crb;
    wire [7:0] cols_hi = pia0_pb_out | ~pia0_pb_ddr;
    wire [6:0] rows;
    genvar r;
    generate for (r = 0; r < 7; r = r + 1) begin : g_row
        assign rows[r] = ~|(keys[r*8 +: 8] & ~cols_hi);
    end endgenerate

    pia6821 pia0 (.clk(pclk), .rst_n(coco_rst_n), .cs(sel_pia0), .rs(cpu_addr[1:0]),
        .rnw(cpu_rnw), .din(cpu_dout), .dout(pia0_dout), .e_falling(e_falling),
        .pa_in({1'b0, rows}), .pa_out(pia0_pa_out), .pa_ddr(pia0_pa_ddr),
        .ca1_in(vdg_hs_n), .ca2_out(pia0_ca2),
        .pb_in(8'hFF), .pb_out(pia0_pb_out), .pb_ddr(pia0_pb_ddr),
        .cb1_in(vdg_fs_n), .cb2_out(pia0_cb2),
        .irq(pia0_irq), .dbg_cra(pia0_cra), .dbg_crb(pia0_crb));

    wire [7:0] pia1_dout, pia1_pa_out, pia1_pa_ddr, pia1_pb_ddr;
    wire pia1_ca2, pia1_cb2;
    reg  cart_loaded = 0, decb_loaded = 0;
    integer nodecb;
    reg dksig = 0;
    integer dk_arg;
    reg [15:0] cart_irq_cnt; reg cart_irq;
    always @(posedge pclk) begin
        if (!coco_rst_n) begin cart_irq_cnt <= 0; cart_irq <= 0; end
        else if (!(&cart_irq_cnt)) cart_irq_cnt <= cart_irq_cnt + 1;
        else cart_irq <= 1;
    end
    pia6821 pia1 (.clk(pclk), .rst_n(coco_rst_n), .cs(sel_pia1), .rs(cpu_addr[1:0]),
        .rnw(cpu_rnw), .din(cpu_dout), .dout(pia1_dout), .e_falling(e_falling),
        .pa_in(8'd0), .pa_out(pia1_pa_out), .pa_ddr(pia1_pa_ddr),
        .ca1_in(1'b1), .ca2_out(pia1_ca2),
        .pb_in(8'b0000_0100), .pb_out(pia1_pb_out), .pb_ddr(pia1_pb_ddr),
        // Mirrors coco2_top: the cartridge line is withheld from anything
        // carrying the DK signature, so a DOS never latches PIA1's CB1 flag.
        // +dksig=1 models that guard, +nodecb=1 removes the old banner-string
        // one; with both, this is the fixed design, and with only nodecb it is
        // the broken one.
        .cb1_in((cart_loaded && !(decb_loaded || dksig)) ? cart_irq : 1'b1),
        .cb2_out(pia1_cb2),
        .irq(pia1_irq), .dbg_cra(pia1_cra), .dbg_crb(pia1_crb));

    // ---- disk controller and the stand-in for sd_store
    wire [7:0] fdc_dout;
    wire fdc_sec_req, fdc_secw_req, fdc_wbuf_we;
    wire [7:0] fdc_sec_track, fdc_sec_sector, fdc_wbuf_addr, fdc_wbuf_data, fdc_buf_addr;
    wire [1:0] fdc_sec_drive;
    reg  fdc_sec_ack = 0, fdc_sec_err = 0, fdc_secw_ack = 0;
    reg  dsk_mounted = 0;
    reg  [7:0] buf_q;
    wire fdc_irq, fdc_drq, fdc_halt;
    fdc1793 fdc (.clk(pclk), .rst_n(coco_rst_n), .cs(sel_cts), .addr(cpu_addr[4:0]),
        .rnw(cpu_rnw), .din(cpu_dout), .dout(fdc_dout), .e_falling(e_falling),
        .sec_req(fdc_sec_req), .sec_track(fdc_sec_track), .sec_sector(fdc_sec_sector),
        .sec_drive(fdc_sec_drive), .sec_ack(fdc_sec_ack), .sec_err(fdc_sec_err),
        .secw_req(fdc_secw_req), .secw_ack(fdc_secw_ack), .secw_err(1'b0),
        .wbuf_we(fdc_wbuf_we), .wbuf_addr(fdc_wbuf_addr), .wbuf_data(fdc_wbuf_data),
        .media_present(dsk_mounted), .buf_addr(fdc_buf_addr), .buf_data(buf_q),
        .irq(fdc_irq), .drq(fdc_drq), .halt_req(fdc_halt), .nmi_req(fdc_nmi));

    always @(*) begin
        if      (sel_vector) cpu_din = rom_dout;
        else if (sel_rom)    cpu_din = rom_dout;
        else if (sel_ram)    cpu_din = ram_dout;
        else if (sel_pia0)   cpu_din = pia0_dout;
        else if (sel_pia1)   cpu_din = pia1_dout;
        else if (sel_cts)    cpu_din = fdc_dout;
        else if (sel_cart)   cpu_din = cart_loaded ? ram_dout : 8'hFF;
        else                 cpu_din = 8'hFF;
    end

    // the image, and one sector of it in the shared buffer
    reg [7:0] dsk [0:1048575];
    integer dsk_size, dsk_hdr;
    reg [7:0] secbuf [0:255];
    always @(posedge pclk) buf_q <= secbuf[fdc_buf_addr];

    integer k, lin, nreq;
    integer rd_wait, wr_wait;
    initial begin nreq = 0; rd_wait = 0; wr_wait = 0; end
    always @(posedge pclk) begin
        fdc_sec_ack <= 0; fdc_secw_ack <= 0;
        if (fdc_sec_req) begin
            nreq = nreq + 1;
            $display("%0t ms  SECTOR READ  drv %0d T%0d S%0d  (PC %h)", $time/1000000000,
                     fdc_sec_drive, fdc_sec_track, fdc_sec_sector, cpu.pc); $fflush;
            lin = fdc_sec_track * 18 + fdc_sec_sector - 1;
            for (k = 0; k < 256; k = k + 1)
                secbuf[k] = dsk[dsk_hdr + lin * 256 + k];
            rd_wait = `SD_LATENCY;
        end else if (rd_wait == 1) begin
            fdc_sec_ack <= 1; rd_wait = 0;
        end else if (rd_wait > 1) rd_wait = rd_wait - 1;
        if (fdc_secw_req) begin
            $display("%0t ms  SECTOR WRITE T%0d S%0d", $time/1000000000, fdc_sec_track, fdc_sec_sector);
            wr_wait = `SD_LATENCY;
        end else if (wr_wait == 1) begin
            fdc_secw_ack <= 1; wr_wait = 0;
        end else if (wr_wait > 1) wr_wait = wr_wait - 1;
    end

    // ---- helpers
    task ms(input integer n); begin repeat (n) #1000000; end endtask

    task poke(input [15:0] a, input [7:0] v);
        begin case (a[15:11])
            5'd0: ram.g_blk[0].blk.mem[a[10:0]] = v;
            5'd1: ram.g_blk[1].blk.mem[a[10:0]] = v;
            5'd2: ram.g_blk[2].blk.mem[a[10:0]] = v;
            5'd3: ram.g_blk[3].blk.mem[a[10:0]] = v;
            5'd4: ram.g_blk[4].blk.mem[a[10:0]] = v;
            5'd5: ram.g_blk[5].blk.mem[a[10:0]] = v;
            5'd6: ram.g_blk[6].blk.mem[a[10:0]] = v;
            5'd7: ram.g_blk[7].blk.mem[a[10:0]] = v;
            5'd8: ram.g_blk[8].blk.mem[a[10:0]] = v;
            5'd9: ram.g_blk[9].blk.mem[a[10:0]] = v;
            5'd10: ram.g_blk[10].blk.mem[a[10:0]] = v;
            5'd11: ram.g_blk[11].blk.mem[a[10:0]] = v;
            5'd12: ram.g_blk[12].blk.mem[a[10:0]] = v;
            5'd13: ram.g_blk[13].blk.mem[a[10:0]] = v;
            5'd14: ram.g_blk[14].blk.mem[a[10:0]] = v;
            5'd15: ram.g_blk[15].blk.mem[a[10:0]] = v;
            5'd16: ram.g_blk[16].blk.mem[a[10:0]] = v;
            5'd17: ram.g_blk[17].blk.mem[a[10:0]] = v;
            5'd18: ram.g_blk[18].blk.mem[a[10:0]] = v;
            5'd19: ram.g_blk[19].blk.mem[a[10:0]] = v;
            5'd20: ram.g_blk[20].blk.mem[a[10:0]] = v;
            5'd21: ram.g_blk[21].blk.mem[a[10:0]] = v;
            5'd22: ram.g_blk[22].blk.mem[a[10:0]] = v;
            5'd23: ram.g_blk[23].blk.mem[a[10:0]] = v;
            5'd24: ram.g_blk[24].blk.mem[a[10:0]] = v;
            5'd25: ram.g_blk[25].blk.mem[a[10:0]] = v;
            5'd26: ram.g_blk[26].blk.mem[a[10:0]] = v;
            5'd27: ram.g_blk[27].blk.mem[a[10:0]] = v;
            5'd28: ram.g_blk[28].blk.mem[a[10:0]] = v;
            5'd29: ram.g_blk[29].blk.mem[a[10:0]] = v;
            5'd30: ram.g_blk[30].blk.mem[a[10:0]] = v;
            5'd31: ram.g_blk[31].blk.mem[a[10:0]] = v;
        endcase end
    endtask
    function [7:0] peek(input [15:0] a);
        begin case (a[15:11])
            5'd0: peek = ram.g_blk[0].blk.mem[a[10:0]];
            5'd1: peek = ram.g_blk[1].blk.mem[a[10:0]];
            5'd2: peek = ram.g_blk[2].blk.mem[a[10:0]];
            5'd3: peek = ram.g_blk[3].blk.mem[a[10:0]];
            5'd4: peek = ram.g_blk[4].blk.mem[a[10:0]];
            5'd5: peek = ram.g_blk[5].blk.mem[a[10:0]];
            5'd6: peek = ram.g_blk[6].blk.mem[a[10:0]];
            5'd7: peek = ram.g_blk[7].blk.mem[a[10:0]];
            5'd8: peek = ram.g_blk[8].blk.mem[a[10:0]];
            5'd9: peek = ram.g_blk[9].blk.mem[a[10:0]];
            5'd10: peek = ram.g_blk[10].blk.mem[a[10:0]];
            5'd11: peek = ram.g_blk[11].blk.mem[a[10:0]];
            5'd12: peek = ram.g_blk[12].blk.mem[a[10:0]];
            5'd13: peek = ram.g_blk[13].blk.mem[a[10:0]];
            5'd14: peek = ram.g_blk[14].blk.mem[a[10:0]];
            5'd15: peek = ram.g_blk[15].blk.mem[a[10:0]];
            5'd16: peek = ram.g_blk[16].blk.mem[a[10:0]];
            5'd17: peek = ram.g_blk[17].blk.mem[a[10:0]];
            5'd18: peek = ram.g_blk[18].blk.mem[a[10:0]];
            5'd19: peek = ram.g_blk[19].blk.mem[a[10:0]];
            5'd20: peek = ram.g_blk[20].blk.mem[a[10:0]];
            5'd21: peek = ram.g_blk[21].blk.mem[a[10:0]];
            5'd22: peek = ram.g_blk[22].blk.mem[a[10:0]];
            5'd23: peek = ram.g_blk[23].blk.mem[a[10:0]];
            5'd24: peek = ram.g_blk[24].blk.mem[a[10:0]];
            5'd25: peek = ram.g_blk[25].blk.mem[a[10:0]];
            5'd26: peek = ram.g_blk[26].blk.mem[a[10:0]];
            5'd27: peek = ram.g_blk[27].blk.mem[a[10:0]];
            5'd28: peek = ram.g_blk[28].blk.mem[a[10:0]];
            5'd29: peek = ram.g_blk[29].blk.mem[a[10:0]];
            5'd30: peek = ram.g_blk[30].blk.mem[a[10:0]];
            5'd31: peek = ram.g_blk[31].blk.mem[a[10:0]];
        endcase end
    endfunction

    task screen;
        integer row, col; reg [7:0] c; reg [8*32:1] line;
        begin
            for (row = 0; row < 16; row = row + 1) begin
                line = "";
                for (col = 0; col < 32; col = col + 1) begin
                    c = peek(vdg_base + row*32 + col) & 8'h3F;
                    if (c < 8'h20) c = c + 8'h40;
                    line = {line[8*31:1], c};
                end
                $display("   |%s|", line); $fflush;
            end
        end
    endtask

    // matrix positions: row*8 + column
    function integer pos_of(input [7:0] ch);
        begin
            if (ch >= "A" && ch <= "Z") pos_of = ch - "A" + 1;
            else if (ch >= "0" && ch <= "9") pos_of = ch - "0" + 32;
            else if (ch == 13) pos_of = 48;
            else if (ch == " ") pos_of = 31;
            else pos_of = -1;
        end
    endfunction
    task typekey(input [7:0] ch);
        integer p;
        begin
            p = pos_of(ch);
            keys = 56'd1 << p;  ms(`KEY_MS);
            keys = 56'd0;       ms(`KEY_MS);
        end
    endtask

    integer fd, i, t, got3, skipmotor, cold;
    reg [8*256:1] dskpath, rampath, rompath;
    initial begin
        if (!$value$plusargs("dsk=%s", dskpath)) dskpath = "disk.dsk";
        if (!$value$plusargs("nodecb=%d", nodecb)) nodecb = 0;
        if (!$value$plusargs("dksig=%d", dk_arg)) dk_arg = 0;
        dksig = (dk_arg != 0);
        if (!$value$plusargs("ram=%s", rampath)) rampath = "ram_decb_ok.bin";
        if (!$value$plusargs("skipmotor=%d", skipmotor)) skipmotor = 0;
        if (!$value$plusargs("cold=%d", cold)) cold = 0;
        if (!$value$plusargs("rom=%s", rompath)) rompath = "disk11.rom";
        if (!$value$plusargs("halt=%d", halt_arg)) halt_arg = 1;
        use_halt = (halt_arg != 0);
        fd = $fopen(dskpath, "rb"); dsk_size = $fread(dsk, fd); $fclose(fd);
        dsk_hdr = dsk_size % 256;
        // Two ways in, and the difference is the whole point.
        //
        // +cold=1 boots the machine from nothing, with Disk BASIC's ROM in the
        // cartridge window and $0071 clear, so BASIC finds the DK signature and
        // COLD-starts it -- which is exactly what the menu's loader does, and
        // exactly what every simulation so far has skipped.  The board only
        // freezes on the first DIR after that cold start, and the controller's
        // own diagnostics say the last start before the freeze was the cold one
        // ($C0F0 called from $C0D5).
        //
        // Otherwise RAM is loaded as it stands at Disk BASIC's OK prompt, which
        // is quick but starts the machine already warm and cannot show this.
        if (cold) begin
            fd = $fopen(rompath, "rb");
            for (i = 0; i < 8192; i = i + 1) poke(16'hC000 + i, $fgetc(fd));
            $fclose(fd);
            poke(16'h0071, 8'h00);          // fail the warm-start check
        end else begin
            fd = $fopen(rampath, "rb");
            for (i = 0; i < 65536; i = i + 1) poke(i, $fgetc(fd));
            $fclose(fd);
        end
        // decb_loaded is what coco2_top used to guard the cartridge interrupt
        // with, and setting it here is what hid the first-DIR fault from every
        // simulation: the testbench was asserting the very guard it was meant
        // to be testing.  +nodecb=1 clears it, which is the state a DOS whose
        // banner is not "DISK EXTENDED" actually comes up in -- PIA1's CB1 flag
        // latches, and the first ANDCC #$AF in RS-DOS turns it into a FIRQ and
        // a cartridge autostart.  Use it when a fault will not reproduce.
        cart_loaded = 1; decb_loaded = nodecb ? 1'b0 : 1'b1;
        // the mount: disk in, $0982 cleared, warm reset (H_MNTDONE/H_MNTRST)
        dsk_mounted = 1;
        if (!cold) poke(16'h0982, 8'h00);
        #100 rst_n = 1;
        ms(`WARM_MS);
        $display("%0t ms  after the mount's warm reset:", $time/1000000000); screen;
        // Skip Disk BASIC's motor spin-up.  $D788 tests bit 3 of $0986 and
        // only calls the two 0.6 s delays at $A7D1 when the motor is off, so
        // setting it saves 1.2 s of simulation -- 12 minutes of wall clock --
        // and changes nothing about the sequence being tested.
        if (skipmotor) poke(16'h0986, 8'h08);
        typekey("D"); typekey("O"); typekey("S"); typekey(13);
        // done when "OS9:" is on the screen
        t = 0; got3 = 0;
        while (t < `LIMIT_MS && !got3) begin
            ms(10); t = t + 10;
            for (i = 0; i < 512 - 3; i = i + 1)
                if ((peek(vdg_base + i) & 8'h3F) == 8'h0F && (peek(vdg_base + i + 1) & 8'h3F) == 8'h13
                    && (peek(vdg_base + i + 2) & 8'h3F) == 8'h39 && (peek(vdg_base + i + 3) & 8'h3F) == 8'h3A)
                    got3 = 1;
            if (t % 250 == 0) begin
                $display("  +%0d ms  PC %h  reads %0d  TY %b  halted %b", t, cpu.pc, nreq, map_type, fdc_halt);
                $fflush;
            end
        end
        $display("RESULT: %0s after %0d ms, %0d sector reads, PC %h",
                 got3 ? "NITROS-9 SHELL PROMPT" : "NO PROMPT", t, nreq, cpu.pc);
        screen;
        $fflush;
        $finish;
    end
endmodule
