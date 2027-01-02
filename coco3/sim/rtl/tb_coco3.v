// ---------------------------------------------------------------------------
// tb_coco3.v -- the whole CoCo 3, from power-up, as the board runs it
// ---------------------------------------------------------------------------
// coco3_top with the real memory path -- coco3_ram, nand2mario's controller
// and sim/rtl/sdram_device.v -- and the real card path: sd_store talking SPI
// to sim/rtl/sd_card_model.v over a FAT32 image that tools/coco3_sim.py
// builds, with the CoCo 3 ROM in /ROMS.  Nothing is preloaded: the ROM gets
// into the SDRAM the way it does on the board, or the machine never starts.
//
// Every +step=<ms> (default 100) it prints one status line, and the text
// screen when the machine is in COCO mode:
//
//   T <ms> ok=<bas_ok> run=<coco_rst_n> INIT0=<$FF90> instr=<n> pc=<lo>..<hi>
//          wait=<cycles stretched> turbo=<boot turbo>
//   | <32 characters> |      sixteen rows, from the screen the GIME is showing
//
// +ms=<n> is how long to run (default 1500).
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_coco3;
    reg clk = 0;
    always #18.518 clk = ~clk;              // 27 MHz

    wire tmds_ckp, tmds_ckn;
    wire [2:0] tmds_dp, tmds_dn;
    wire sd_clk, sd_mosi, sd_miso, sd_cs, audio_pwm;
    wire [5:0] led;
    wire adc_cs_n, adc_sclk, adc_mosi;

    wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n;
    wire O_sdram_ras_n, O_sdram_wen_n;
    wire [3:0]  O_sdram_dqm;
    wire [10:0] O_sdram_addr;
    wire [1:0]  O_sdram_ba;
    wire [31:0] IO_sdram_dq;

    // 1 MB backed: the 512K, the ROM at $80000 and the cartridge at $88000.
    sdram_device #(.WORDS(1048576)) sdmem (
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
        .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n),
        .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n),
        .SDRAM_CLK(O_sdram_clk), .SDRAM_CKE(O_sdram_cke),
        .SDRAM_DQM(O_sdram_dqm)
    );

    sd_card_model #(.IMAGE("card.img")) card (
        .sck(sd_clk), .mosi(sd_mosi), .cs_n(sd_cs), .miso(sd_miso));

    integer kbreads = 0;
    reg [15:0] last_pc = 0;
    reg fire_n = 1'b1;
    reg fire2_n = 1'b1;       // the right stick's second button (REV 6 pin)

    coco3_top dut (
        .clk27(clk),
        .btn_s1_n(1'b1), .btn_s2_n(1'b1),
        .btn2_s1_n(1'b1), .btn2_s2_n(1'b1), .btn_vid_n(1'b1),
        .sd2_clk(), .sd2_mosi(), .sd2_miso(1'b1), .sd2_cs(),
        .tmds_clk_p(tmds_ckp), .tmds_clk_n(tmds_ckn),
        .tmds_d_p(tmds_dp), .tmds_d_n(tmds_dn),
        .kbd_serial(1'b1),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .adc_cs_n(adc_cs_n), .adc_sclk(adc_sclk), .adc_mosi(adc_mosi),
        .adc_miso(1'b1),
        .joy_btn_right_n(fire_n), .joy_btn_left_n(1'b1),
        .joy_btn2_right_n(fire2_n), .joy_btn2_left_n(1'b1),
        .audio_pwm(audio_pwm), .led(led),
        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke),
        .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n),
        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm), .O_sdram_addr(O_sdram_addr),
        .O_sdram_ba(O_sdram_ba), .IO_sdram_dq(IO_sdram_dq)
    );

    // --- what the CPU is doing ---------------------------------------------
    reg [15:0] pc_lo = 16'hFFFF, pc_hi = 16'h0000;
    integer    fetches = 0, waits = 0;
    reg        lic_d = 1'b0;
    always @(posedge dut.pclk) begin
        if (dut.e_falling) begin
            lic_d <= dut.cpu_lic;
            if (lic_d && dut.coco_rst_n) begin
                fetches = fetches + 1;
                if (dut.cpu_addr < pc_lo) pc_lo <= dut.cpu_addr;
                if (dut.cpu_addr > pc_hi) pc_hi <= dut.cpu_addr;
            end
        end
        if (dut.samc.hold) waits = waits + 1;
        if (dut.e_falling && lic_d) last_pc <= dut.cpu_addr;
        if (dut.e_falling && dut.sel_pia0 && dut.cpu_rnw && dut.cpu_addr[1:0] == 2'b00
            && dut.coco_rst_n && kbreads < 12) begin
            kbreads = kbreads + 1;
            $display("KB read $%04X at %0t ms, instruction at $%04X", dut.cpu_addr,
                     $time / 1_000_000_000, last_pc);
        end
    end

    // --- a cartridge, loaded the way the menu loads one ---------------------
    // +cart=<ms>: at that time, ask sd_store for catalogue entry 0, which is
    // the first thing in /CARTS.  Then watch the autostart: when CART rises,
    // how PIA1's CB1 is set up then, and whether the CPU ever gets to $C000.
    integer cart_ms = 0;
    reg     cart_seen_c000 = 0, cirq_d = 0;
    initial begin
        if ($value$plusargs("cart=%d", cart_ms)) begin
            #(cart_ms * 64'd1_000_000);
            @(posedge dut.pclk);
            force dut.act_idx  = 7'd0;
            force dut.act_load = 1'b1;
            @(posedge dut.pclk);
            force dut.act_load = 1'b0;
            #(1_000_000);
            release dut.act_idx; release dut.act_load;
            $display("CART load asked at %0d ms", cart_ms);
        end
    end
    // --- HARD RESET, the way the menu's row sends it ------------------------
    // +hard=<ms>: one act_hard pulse.  The machine should come back up as
    // from power-up: no cartridge, no disk, no tape.
    integer hard_ms = 0;
    initial begin
        if ($value$plusargs("hard=%d", hard_ms)) begin
            #(hard_ms * 64'd1_000_000);
            @(posedge dut.pclk);
            force dut.act_hard = 1'b1;
            @(posedge dut.pclk);
            force dut.act_hard = 1'b0;
            #(1_000_000);
            release dut.act_hard;
            $display("HARD RESET at %0d ms", hard_ms);
        end
    end
    // --- F4 and F5: the FujiNet cartridge ------------------------------------
    // +f4=<ms>, +f5=<ms>: that key held for 40 ms.  The menu's two-second
    // power-up guard is cut short first, to save simulating it.
    integer fk_ms = 0;
    initial begin
        if ($value$plusargs("f4=%d", fk_ms) || $value$plusargs("f5=%d", fk_ms)) begin
            #(fk_ms * 64'd1_000_000);
            force dut.menu_inst.boot_hold = 27'd0; #(1_000);
            release dut.menu_inst.boot_hold;       #(1_000);
            if ($test$plusargs("f4=")) begin
                force dut.br_extra[6] = 1'b1;  #(40_000_000);  release dut.br_extra[6];
            end else begin
                force dut.br_c3[4] = 1'b1;     #(40_000_000);  release dut.br_c3[4];
            end
            $display("FUJI key pressed at %0d ms", fk_ms);
        end
    end
    // --- the menu's PRINTS viewer, from its keys ----------------------------
    // +menukeys=<ms>: Print Screen (PRINTS), then DOWN onto the first job, then ENTER
    // to open it in the viewer, 150 ms apart: each a key held 40 ms on the
    // keyboard bridge's outputs, as the Pico sends it.
    integer menu_ms = 0;

    initial begin
        if ($value$plusargs("menukeys=%d", menu_ms)) begin
            #(menu_ms * 64'd1_000_000);
            force dut.br_prtsc = 1'b1;     #(40_000_000);   // Print Screen
            release dut.br_prtsc;          #(110_000_000);
            force dut.br_menu[2] = 1'b1;   #(40_000_000);   // DOWN
            release dut.br_menu[2];        #(110_000_000);
            force dut.br_menu[3] = 1'b1;   #(40_000_000);   // ENTER
            release dut.br_menu[3];        #(110_000_000);
            $display("MENU PRTSC, DOWN, ENTER from %0d ms", menu_ms);
        end
    end

    // --- a disk, mounted the way the menu mounts one, and typing ------------
    // +mount=<ms> +dsk=<catalogue index>: put that entry in drive 0.
    // +type=<ms>: type DIR and ENTER on the matrix, a key every 100 ms.
    // Matrix position is row*8+column: '@' then A-Z from 0, ENTER is 48.
    integer mount_ms = 0, dsk_idx = 0, type_ms = 0;
    task key(input integer pos);
        begin
            force dut.br_matrix = 56'd1 << pos;
            #(60_000_000);
            release dut.br_matrix;
            #(60_000_000);
        end
    endtask
    initial begin
        if ($value$plusargs("mount=%d", mount_ms)) begin
            if (!$value$plusargs("dsk=%d", dsk_idx)) dsk_idx = 0;
            #(mount_ms * 64'd1_000_000);
            @(posedge dut.pclk);
            force dut.act_idx   = dsk_idx;
            force dut.act_drive = 2'd0;
            force dut.act_mount = 1'b1;
            @(posedge dut.pclk);
            force dut.act_mount = 1'b0;
            #(1_000_000);
            release dut.act_idx; release dut.act_drive; release dut.act_mount;
            $display("DISK mount asked at %0d ms (entry %0d)", mount_ms, dsk_idx);
        end
    end
    // +tape=<ms> +tapeidx=<catalogue index>: put that tape on the deck, as
    // the menu does.  Type CLOAD with +k<n> keys.
    integer tape_ms = 0, tape_ix = 0;
    initial begin
        if ($value$plusargs("tape=%d", tape_ms)) begin
            if (!$value$plusargs("tapeidx=%d", tape_ix)) tape_ix = 0;
            #(tape_ms * 64'd1_000_000);
            @(posedge dut.pclk);
            force dut.act_idx  = tape_ix;
            force dut.act_tape = 1'b1;
            @(posedge dut.pclk);
            force dut.act_tape = 1'b0;
            #(1_000_000);
            release dut.act_idx; release dut.act_tape;
            $display("TAPE mount asked at %0d ms (entry %0d)", tape_ms, tape_ix);
        end
    end
    initial begin
        if ($value$plusargs("type=%d", type_ms)) begin
            #(type_ms * 64'd1_000_000);
            $display("TYPE DIR at %0d ms", type_ms);
            key(4); key(9); key(18); key(48);
        end
    end

    // --- +trace: what a running program does to the GIME ----------------------
    // Every write to $FF90-$FFDF (GIME registers, MMU, palette, SAM bits) with
    // the instruction that made it, the interrupts the CPU takes, and every
    // 20 ms the range of instructions run -- a frozen program is a tiny one.
    integer trace = 0, gw = 0, nirq = 0, nfirq = 0, nnmi = 0, tick = 0;
    integer n_dac = 0, n_rd0 = 0, n_cmp1 = 0, n_rd2 = 0;
    reg [15:0] t_lo = 16'hFFFF, t_hi = 0;
    initial if ($test$plusargs("trace")) trace = 1;
    always @(posedge dut.pclk) if (trace && dut.coco_rst_n && dut.e_falling) begin
        if (!dut.cpu_rnw && dut.cpu_addr >= 16'hFF90 && dut.cpu_addr <= 16'hFFDF && gw < 3000
            && last_pc[15:13] != 3'b010) begin
            gw = gw + 1;
            $display("W %04X=%02X pc=%04X t=%0dus", dut.cpu_addr, dut.cpu_dout, last_pc,
                     $time / 1_000_000);
        end
        // the joystick: DAC writes, port A reads and what bit 7 said
        if (!dut.cpu_rnw && dut.sel_pia1 && dut.cpu_addr[1:0] == 2'b00 && dut.pia1_cra[2])
            n_dac = n_dac + 1;
        if (dut.cpu_rnw && dut.sel_pia0 && dut.cpu_addr[1:0] == 2'b00 && dut.pia0_cra[2]) begin
            n_rd0 = n_rd0 + 1;
            if (dut.cpu_din[7]) n_cmp1 = n_cmp1 + 1;
        end
        if (dut.cpu_rnw && dut.sel_pia0 && dut.cpu_addr[1:0] == 2'b10 && dut.pia0_crb[2])
            n_rd2 = n_rd2 + 1;
        if (dut.cpu_rnw && dut.cpu_addr == 16'hFFF8) nirq = nirq + 1;
        if (dut.cpu_rnw && dut.cpu_addr == 16'hFFF6) nfirq = nfirq + 1;
        if (dut.cpu_rnw && dut.cpu_addr == 16'hFFFC) nnmi = nnmi + 1;
        if (lic_d) begin
            if (dut.cpu_addr < t_lo) t_lo = dut.cpu_addr;
            if (dut.cpu_addr > t_hi) t_hi = dut.cpu_addr;
        end
    end
    always begin
        #(20_000_000);
        if (trace) begin
            tick = tick + 20;
            $display("P %0dms pc=%04X..%04X irq=%0d firq=%0d nmi=%0d INIT0=%02X INIT1=%02X IRQEN=%02X FIRQEN=%02X TY=%0d tmr=%04X joy: dacw=%0d ff00r=%0d cmp1=%0d ff02r=%0d sel=%0d%0d dac=%02X pb=%02X pa_in=%02X cra0=%02X crb0=%02X",
                     tick, t_lo, t_hi, nirq, nfirq, nnmi, dut.regs.ctrl[0], dut.regs.ctrl[1],
                     dut.regs.ctrl[2], dut.regs.ctrl[3], dut.map_ty,
                     {dut.regs.ctrl[4], dut.regs.ctrl[5]},
                     n_dac, n_rd0, n_cmp1, n_rd2, dut.pia0_cb2, dut.pia0_ca2,
                     dut.pia1_pa_out, dut.pia0_pb_out, dut.pia0_pa_in, dut.pia0_cra, dut.pia0_crb);
            n_dac = 0; n_rd0 = 0; n_cmp1 = 0; n_rd2 = 0;
            t_lo = 16'hFFFF; t_hi = 0;
            $fflush;
        end
    end

    // --- +frame=<ms>: one frame of the picture, as HDMI would carry it -------
    // rgb_out is three clocks behind the raster, exactly as cx_pipe/cy_pipe
    // are, so those say which pixel each sample is.  Written as frame_<ms>.ppm
    // in the working folder; a frame every +frames=<n> ms after that.
    integer frame_ms = 0, frame_every = 0, fd, fx, fy;
    reg [23:0] fb [0:720*480-1];
    reg        grab = 0;
    reg [9:0]  gx, gy;
    always @(posedge dut.pclk) if (grab) begin
        gx = dut.cx_pipe[2]; gy = dut.cy_pipe[2];
        if (gx < 720 && gy < 480) fb[gy*720 + gx] <= dut.rgb_out;
    end
    task save_frame(input integer at_ms);
        reg [8*32-1:0] name;
        begin
            @(posedge dut.pclk); wait (dut.vcount == 10'd0 && dut.hcount == 10'd10);
            grab = 1;
            @(posedge dut.pclk); wait (dut.vcount == 10'd481);
            grab = 0;
            $sformat(name, "frame_%0d.ppm", at_ms);
            fd = $fopen(name, "wb");
            $fwrite(fd, "P6\n720 480\n255\n");
            for (fy = 0; fy < 480; fy = fy + 1)
                for (fx = 0; fx < 720; fx = fx + 1)
                    $fwrite(fd, "%c%c%c", fb[fy*720+fx][23:16], fb[fy*720+fx][15:8], fb[fy*720+fx][7:0]);
            $fclose(fd);
            $display("FRAME saved %0s", name);
        end
    endtask
    initial begin
        if ($value$plusargs("frame=%d", frame_ms)) begin
            if (!$value$plusargs("frames=%d", frame_every)) frame_every = 0;
            #(frame_ms * 64'd1_000_000);
            save_frame(frame_ms);
            while (frame_every > 0) begin
                #(frame_every * 64'd1_000_000);
                frame_ms = frame_ms + frame_every;
                save_frame(frame_ms);
            end
        end
    end

    // --- +k<n>=<ms>,<pos> keys and +fire<n>=<ms> presses, n = 0..15 ----------
    // Each key is held 60 ms on the matrix (position row*8+column, '@' then
    // A-Z from 0, ENTER 48); each fire press holds the right joystick's
    // button 150 ms, on the pin a real stick pulls low.
    integer ev_ms [0:31];
    integer ev_pos[0:31];
    integer nev = 0, ei, ej, tmp_ms, tmp_pos;
    reg [8*8-1:0] kname;
    initial begin
        for (ei = 0; ei < 16; ei = ei + 1) begin
            $sformat(kname, "k%0d=", ei);
            if ($value$plusargs({kname, "%d"}, tmp_ms)) begin
                $sformat(kname, "kp%0d=", ei);
                if (!$value$plusargs({kname, "%d"}, tmp_pos)) tmp_pos = 48;
                ev_ms[nev] = tmp_ms; ev_pos[nev] = tmp_pos; nev = nev + 1;
            end
            $sformat(kname, "fire%0d=", ei);
            if ($value$plusargs({kname, "%d"}, tmp_ms)) begin
                ev_ms[nev] = tmp_ms; ev_pos[nev] = -1; nev = nev + 1;
            end
            $sformat(kname, "fireb%0d=", ei);
            if ($value$plusargs({kname, "%d"}, tmp_ms)) begin
                ev_ms[nev] = tmp_ms; ev_pos[nev] = -2; nev = nev + 1;
            end
        end
        // in time order
        for (ei = 0; ei < nev; ei = ei + 1)
            for (ej = ei + 1; ej < nev; ej = ej + 1)
                if (ev_ms[ej] < ev_ms[ei]) begin
                    tmp_ms = ev_ms[ei]; ev_ms[ei] = ev_ms[ej]; ev_ms[ej] = tmp_ms;
                    tmp_pos = ev_pos[ei]; ev_pos[ei] = ev_pos[ej]; ev_pos[ej] = tmp_pos;
                end
        tmp_ms = 0;
        for (ei = 0; ei < nev; ei = ei + 1) begin
            #((ev_ms[ei] - tmp_ms) * 64'd1_000_000);
            tmp_ms = ev_ms[ei];
            if (ev_pos[ei] == -2) begin
                $display("FIRE 2 at %0d ms", tmp_ms);
                fire2_n = 1'b0; #(150_000_000); fire2_n = 1'b1;
                tmp_ms = tmp_ms + 150;
            end else if (ev_pos[ei] < 0) begin
                $display("FIRE at %0d ms", tmp_ms);
                fire_n = 1'b0; #(150_000_000); fire_n = 1'b1;
                tmp_ms = tmp_ms + 150;
            end else begin
                $display("KEY %0d at %0d ms", ev_pos[ei], tmp_ms);
                force dut.br_matrix = 56'd1 << ev_pos[ei];
                #(60_000_000);
                release dut.br_matrix;
                tmp_ms = tmp_ms + 60;
            end
        end
    end

    // --- PIA control-register writes, and a raw bus dump ---------------------
    // +busdump=<ms> +busn=<n>: n bus cycles from that time, "B addr R|W data L"
    // (L = this cycle is an opcode fetch).  Control-register writes are always
    // logged under +trace, with the instruction that made them.
    integer bus_ms = 0, bus_n = 0, bus_left = 0;
    initial begin
        if ($value$plusargs("busdump=%d", bus_ms)) begin
            if (!$value$plusargs("busn=%d", bus_n)) bus_n = 2000;
            #(bus_ms * 64'd1_000_000);
            bus_left = bus_n;
            $display("BUS dump from %0d ms", bus_ms);
        end
    end
    always @(posedge dut.pclk) if (dut.e_falling && dut.coco_rst_n) begin
        if (bus_left > 0) begin
            bus_left = bus_left - 1;
            $display("B %04X %s %02X %s", dut.cpu_addr, dut.cpu_rnw ? "R" : "W",
                     dut.cpu_rnw ? dut.cpu_din : dut.cpu_dout, lic_d ? "L" : "");
        end
        if (trace && !dut.cpu_rnw && (dut.sel_pia0 || dut.sel_pia1) && dut.cpu_addr[0])
            $display("C %04X=%02X pc=%04X t=%0dus", dut.cpu_addr, dut.cpu_dout, last_pc,
                     $time / 1_000_000);
    end

    // --- +watch=<hex>: every CPU access to 16 logical bytes from there -------
    // With the physical address the MMU sent it to, the task and TY: to tell
    // "never written" from "written through another map".
    integer watch_at = -1, wlog = 0;
    initial if ($value$plusargs("watch=%h", watch_at)) ;
    // +pwatch=<hex>: the same for 16 PHYSICAL bytes of RAM, whatever logical
    // address, task or map reaches them.
    integer pwatch_at = -1;
    initial if ($value$plusargs("pwatch=%h", pwatch_at)) ;
    always @(posedge dut.pclk) if (dut.e_falling && dut.coco_rst_n && wlog < 4000
            && ((watch_at >= 0 && dut.cpu_addr[15:4] == watch_at[15:4])
                || (pwatch_at >= 0 && dut.sel_ram && dut.phys_addr[18:4] == pwatch_at[18:4]))) begin
        if (!dut.cpu_rnw || (dut.cpu_addr == watch_at[15:0] + 6)
            || (pwatch_at >= 0 && dut.sel_ram && dut.phys_addr[18:4] == pwatch_at[18:4]
                && dut.phys_addr[3:0] == 4'h8)) begin
            wlog = wlog + 1;
            $display("M %s %04X=%02X phys=%05X ram=%0d task=%0d TY=%0d pc=%04X t=%0dus",
                     dut.cpu_rnw ? "R" : "W", dut.cpu_addr,
                     dut.cpu_rnw ? dut.cpu_din : dut.cpu_dout, dut.phys_addr, dut.sel_ram,
                     dut.task_sel, dut.map_ty, last_pc, $time / 1_000_000);
        end
    end

    reg cl_d = 0;
    always @(posedge dut.pclk) begin
        cl_d <= dut.cart_loaded;
        if (dut.cart_loaded != cl_d)
            $display("cart_loaded -> %0d at %0t us: busy=%0d wronly=%0d nocart=%0d sd=%0d",
                     dut.cart_loaded, $time / 1_000_000, dut.cart_busy,
                     dut.cart_busy_wronly, dut.rom_nocart, dut.sd_status);
    end
    always @(posedge dut.pclk) begin
        cirq_d <= dut.cart_irq;
        if (dut.cart_irq && !cirq_d)
            $display("CART rises at %0t us: PIA1 CRB=%02X cart_loaded=%0d",
                     $time / 1_000_000, dut.pia1_crb, dut.cart_loaded);
        if (dut.e_falling && lic_d && dut.coco_rst_n && dut.cpu_addr[15:14] == 2'b11
            && dut.cpu_addr < 16'hFE00 && !cart_seen_c000 && dut.cart_loaded) begin
            cart_seen_c000 = 1;
            $display("CPU runs $%04X at %0t us", dut.cpu_addr, $time / 1_000_000);
        end
    end

    // A VDG alphanumeric code back to ASCII, so the screen dump is readable.
    function [7:0] vdg2asc;
        input [7:0] c;
        begin
            if (c[7])                vdg2asc = "#";          // semigraphic
            else if (c[5:0] < 6'h20) vdg2asc = {2'b01, c[5:0]};
            else                     vdg2asc = {2'b00, c[5:0]};
        end
    endfunction

    integer ms, step, run_ms, r, k;
    reg [18:0] scr;
    reg [8*32-1:0] line;
    initial begin
        if (!$value$plusargs("ms=%d", run_ms))   run_ms = 1500;
        if (!$value$plusargs("step=%d", step))   step = 100;
        for (ms = step; ms <= run_ms; ms = ms + step) begin
            #(step * 64'd1_000_000);
            $display("T %0d ok=%0d run=%0d INIT0=%02X instr=%0d pc=%04X..%04X wait=%0d turbo=%0d sd=%0d",
                     ms, dut.bas_ok, dut.coco_rst_n, dut.regs.ctrl[0],
                     fetches, pc_lo, pc_hi, waits, dut.bt_on, dut.sd_status);
            pc_lo = 16'hFFFF; pc_hi = 16'h0000;
            if (dut.coco_mode) begin
                scr = {3'b111, dut.vdg_base};
                for (r = 0; r < 16; r = r + 1) begin
                    for (k = 0; k < 32; k = k + 1)
                        line[8*(31-k) +: 8] = vdg2asc(sdmem.peek(scr + r*32 + k));
                    $display("| %s |", line);
                end
            end
            $fflush;
        end
        $finish;
    end
endmodule

`default_nettype wire
