// ---------------------------------------------------------------------------
// tang09_top.v -- the Tang09: a modern 6809 computer on a Tang Nano 20K
//
// Same board, same pins as the CoCo 2 Nano: HDMI, the Pico keyboard bridge,
// the two DIN joystick sockets through the MCP3008, the microSD slots, the
// audio pin and the buttons.  What runs on it is new:
//
//   CPU      MC6809 (cpu6809e, cycle-exact) at 1.8 / 4.05 / 5.4 / 8.1 MHz
//   memory   all 8 MB of SDRAM, through an MMU of eight 8 KB slots
//   video    1280x720p60 HDMI: 8 bpp bitmap from SDRAM (and 4/2/1 bpp, and
//            pixel sizes 1/2/4/8), 160x45 text, 32 sprites, 256 colours
//            out of 16.7 million, a blitter
//   sound    four voices and an 8-bit DAC, over HDMI and the audio pin
//   OS       TangOS in on-chip ROM: a terminal with directories on the
//            SD card, which loads and runs .BIN files
//
// CPU memory map (docs/memory_map.md has it all):
//   $0000-$BFFF  RAM, MMU slots 0-5
//   $C000-$EFFF  OS ROM (12 KB)                 \ with SYS_CTRL.ROMEN;
//   $F000-$FDFF  OS RAM (3.5 KB, on chip)       | otherwise RAM through
//   $FE00-$FEFF  I/O                (always)    | MMU slots 6 and 7
//   $FF00-$FFEF  OS RAM (direct page)           |
//   $FFF0-$FFFF  vectors (from the ROM)         /
//
// Clocks
//   clk27 -> rPLL -> 371.25 MHz TMDS -> CLKDIV/5 -> pclk 74.25 MHz (video)
//   clk27 -> rPLL -> sysclk 64.8 MHz (CPU, SDRAM, I/O) + 202.5 deg copy for
//            the SDRAM device -- the frequency and phase the CoCo 2 Nano's
//            SDRAM controller was proven at.
// ---------------------------------------------------------------------------

`default_nettype none

module tang09_top (
    input  wire        clk27,
    input  wire        btn_s1_n,          // pin 88: reset
    input  wire        btn_s2_n,          // pin 87: break (NMI)
    input  wire        btn2_s1_n,         // pin 76: reset (board copy)
    input  wire        btn2_s2_n,         // pin 42: break (board copy)
    input  wire        btn_vid_n,         // pin 29: DISPLAY -- readable at $FE0E

    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p,   tmds_d_n,

    input  wire        kbd_serial,

    output wire        sd_clk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs,
    output wire        sd2_clk,
    output wire        sd2_mosi,
    input  wire        sd2_miso,
    output wire        sd2_cs,

    output wire        adc_cs_n,
    output wire        adc_sclk,
    output wire        adc_mosi,
    input  wire        adc_miso,
    input  wire        joy_btn_right_n,
    input  wire        joy_btn_left_n,
    input  wire        joy_btn2_right_n,
    input  wire        joy_btn2_left_n,

    output wire        audio_pwm,
    output wire [5:0]  led,

    output wire        O_sdram_clk,
    output wire        O_sdram_cke,
    output wire        O_sdram_cs_n,
    output wire        O_sdram_cas_n,
    output wire        O_sdram_ras_n,
    output wire        O_sdram_wen_n,
    output wire [3:0]  O_sdram_dqm,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    inout  wire [31:0] IO_sdram_dq
);

    // =======================================================================
    // clocks
    // =======================================================================
    wire fclk, pclk, plock;
    rPLL #(
        .FCLKIN("27"), .IDIV_SEL(3), .FBDIV_SEL(54), .ODIV_SEL(2),
        .DYN_IDIV_SEL("false"), .DYN_FBDIV_SEL("false"), .DYN_ODIV_SEL("false"),
        .DYN_SDIV_SEL(2), .PSDA_SEL("0000"), .DUTYDA_SEL("1000"),
        .CLKOUT_BYPASS("false"), .CLKOUTP_BYPASS("false"), .CLKOUTD_BYPASS("false"),
        .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT"), .CLKFB_SEL("internal"),
        .DEVICE("GW2AR-18C")
    ) pll_tmds (
        .CLKOUT(fclk), .LOCK(plock), .CLKIN(clk27), .CLKFB(1'b0),
        .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3()
    );
    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) clkdiv_pix (
        .CLKOUT(pclk), .HCLKIN(fclk), .RESETN(plock), .CALIB(1'b0)
    );

    wire sysclk, sdclk_ps, slock;
    rPLL #(
        // 27 x 12 / 5 = 64.8 MHz; VCO = 64.8 x 16 = 1036.8 MHz, mid-range
        // (an earlier ODIV of 8 put the VCO at 518 MHz, at the bottom edge)
        .FCLKIN("27"), .IDIV_SEL(4), .FBDIV_SEL(11), .ODIV_SEL(16),
        .DYN_IDIV_SEL("false"), .DYN_FBDIV_SEL("false"), .DYN_ODIV_SEL("false"),
        .DYN_SDIV_SEL(2), .PSDA_SEL("1001"), .DUTYDA_SEL("1000"),
        .CLKOUT_BYPASS("false"), .CLKOUTP_BYPASS("false"), .CLKOUTD_BYPASS("false"),
        .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT"), .CLKFB_SEL("internal"),
        .DEVICE("GW2AR-18C")
    ) pll_sys (
        .CLKOUT(sysclk), .CLKOUTP(sdclk_ps), .LOCK(slock), .CLKIN(clk27), .CLKFB(1'b0),
        .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0), .CLKOUTD(), .CLKOUTD3()
    );

    // =======================================================================
    // resets
    // =======================================================================
    reg [15:0] prc = 16'd0;  reg prst_n = 1'b0;
    always @(posedge pclk)
        if (!plock) begin prc <= 16'd0; prst_n <= 1'b0; end
        else if (prc != 16'hFFFF) prc <= prc + 16'd1;
        else prst_n <= 1'b1;

    reg [15:0] src = 16'd0;  reg srst_n = 1'b0;        // power-on: everything
    always @(posedge sysclk)
        if (!slock) begin src <= 16'd0; srst_n <= 1'b0; end
        else if (src != 16'hFFFF) src <= src + 16'd1;
        else srst_n <= 1'b1;

    // buttons: each pin's level at power-up is taken as "released", and only
    // a change from it is a press -- so a switch that is active high, a pad
    // wired to something else, or a floating pin can never hold the machine
    // in reset (the Tang Nano's own S1/S2 and the board's copies differ).
    // Then two flops and 10 ms of agreement.
    // (pin 49, the board's RESET switch, is gone: 2026-11-25)
    wire [1:0] rst_pins = {btn_s1_n, btn2_s1_n};
    wire [1:0] nmi_pins = {btn_s2_n, btn2_s2_n};
    reg  [1:0] rst_s0, rst_s1, rst_idle;
    reg  [1:0] nmi_s0, nmi_s1, nmi_idle;
    always @(posedge sysclk) begin
        rst_s0 <= rst_pins; rst_s1 <= rst_s0;
        nmi_s0 <= nmi_pins; nmi_s1 <= nmi_s0;
        if (!srst_n) begin rst_idle <= rst_s1; nmi_idle <= nmi_s1; end
    end
    wire btn_rst_raw = srst_n && |(rst_s1 ^ rst_idle);
    wire btn_nmi_raw = srst_n && |(nmi_s1 ^ nmi_idle);
    reg [2:0]  b1s, b2s, b3s;
    reg [19:0] b1c, b2c;
    reg        b_rst, b_nmi, b_vid;
    // DISPLAY has no idle level to compare with (it is read by software, not a
    // reset), so it is gated instead: released for 100 ms before it counts.
    wire vid_armed;
    pin_armed #(.CLK_HZ(64_800_000)) vida (.clk(sysclk), .rst_n(srst_n), .pressed(b3s[2]), .armed(vid_armed));
    always @(posedge sysclk) begin
        b1s <= {b1s[1:0], btn_rst_raw};
        b2s <= {b2s[1:0], btn_nmi_raw};
        b3s <= {b3s[1:0], !btn_vid_n};
        if (b1s[2] == b_rst) b1c <= 20'd0;
        else if (b1c == 20'd648_000) begin b_rst <= b1s[2]; b1c <= 20'd0; end
        else b1c <= b1c + 20'd1;
        if (b2s[2] == b_nmi) b2c <= 20'd0;
        else if (b2c == 20'd648_000) begin b_nmi <= b2s[2]; b2c <= 20'd0; end
        else b2c <= b2c + 20'd1;
        b_vid <= b3s[2] & vid_armed;
    end

    wire kbd_cad;
    // Shift+End resets, as Ctrl+Alt+Delete does; Pause is BREAK, as S2 is.
    // The CoCos use plain End and Pause for their resets (2026-11-25); here
    // plain End is the line editor's K_END, so it takes Shift.
    wire kbd_shend, kbd_pause;          // from the keyboard, below
    reg  soft_rst;
    reg [7:0] warm_cnt;
    reg  crst_n;                         // CPU and I/O registers
    always @(posedge sysclk or negedge srst_n)
        if (!srst_n) begin warm_cnt <= 8'd0; crst_n <= 1'b0; end
        else if (b_rst || soft_rst || kbd_cad || kbd_shend) begin warm_cnt <= 8'd0; crst_n <= 1'b0; end
        else if (warm_cnt != 8'hFF) warm_cnt <= warm_cnt + 8'd1;
        else crst_n <= 1'b1;

    // =======================================================================
    // SDRAM
    // =======================================================================
    wire        sd_ready;
    wire        v_req, v_ack, v_dvalid;
    wire [22:5] v_addr;
    wire [31:0] v_data;
    reg         c_req, c_we;
    reg  [22:0] c_addr;
    reg  [7:0]  c_wdata;
    wire        c_take, c_ack;
    wire [31:0] c_rdata;
    wire        b_req, b_we, b_take, b_ack;
    wire [22:2] b_addr;
    wire [31:0] b_wdata, b_rdata;
    wire [3:0]  b_mask;

    sdram_ctrl #(.FREQ_HZ(64_800_000)) sdram (
        .clk(sysclk), .clk_sdram(sdclk_ps), .rst_n(srst_n), .ready(sd_ready),
        .v_req(v_req), .v_addr(v_addr), .v_ack(v_ack), .v_dvalid(v_dvalid), .v_data(v_data),
        .c_req(c_req), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata),
        .c_take(c_take), .c_ack(c_ack), .c_rdata(c_rdata),
        .b_req(b_req), .b_we(b_we), .b_addr(b_addr), .b_wdata(b_wdata), .b_mask(b_mask),
        .b_take(b_take), .b_ack(b_ack), .b_rdata(b_rdata),
        .sdram_clk(O_sdram_clk), .sdram_cke(O_sdram_cke), .sdram_cs_n(O_sdram_cs_n),
        .sdram_ras_n(O_sdram_ras_n), .sdram_cas_n(O_sdram_cas_n), .sdram_we_n(O_sdram_wen_n),
        .sdram_dqm(O_sdram_dqm), .sdram_a(O_sdram_addr), .sdram_ba(O_sdram_ba),
        .sdram_dq(IO_sdram_dq)
    );

    // =======================================================================
    // CPU
    // =======================================================================
    wire [15:0] A;
    wire [7:0]  Dout;
    wire        RnW;
    reg  [7:0]  bus_d;
    reg         e_fall, q_fall;
    wire        nIRQ, nFIRQ;
    reg         nmi_n;
    reg         cpu_rst_n;               // registered: it fans out across the core
    always @(posedge sysclk) cpu_rst_n <= crst_n & sd_ready;

    cpu6809e cpu (
        .clk(sysclk), .e_fall(e_fall), .q_fall(q_fall),
        .D(bus_d), .DOut(Dout), .ADDR(A), .RnW(RnW),
        .nIRQ(nIRQ), .nFIRQ(nFIRQ), .nNMI(nmi_n), .nHALT(1'b1),
        .nRESET(cpu_rst_n), .LIC()
    );

    // =======================================================================
    // registers
    // =======================================================================
    reg [7:0]  sys_ctrl;                 // 0 ROMEN 2:1 speed 3 ROMWE
    reg [9:0]  mmu [0:7];
    reg [7:0]  irq_stat, irq_en, firq_en;
    reg [15:0] tmr_reload, tmr_cnt;
    reg [31:0] ms_cnt;
    reg [23:0] ms_latch;
    reg [7:0]  frame_cnt;
    reg [7:0]  vmode, vctrl, bm_palhi, txt_pal, backdrop, txt_scroll;
    reg [7:0]  cur_row, cur_col, cur_ctl, txt_attr;
    reg [22:0] bm_base;
    reg [15:0] bm_stride;
    reg [15:0] vaddr;
    reg [9:0]  raster;
    reg [22:0] bl_src, bl_dst;
    reg [15:0] bl_w, bl_h, bl_ss, bl_ds;
    reg [7:0]  bl_fill;
    reg [1:0]  bl_op;
    reg        bl_start;
    reg [7:0]  kctrl;
    reg [7:0]  sdctl;
    reg [7:0]  snd [0:15];
    reg [7:0]  dac;
    reg [5:0]  leds;
    reg [15:0] mul_a, mul_b;
    reg [31:0] mul_p;

    wire romen = sys_ctrl[0];
    wire romwe = sys_ctrl[3];

    // =======================================================================
    // the bus
    // =======================================================================
    // A bus cycle starts the clock after e_fall, when the CPU has put the new
    // address out, and ends with the next e_fall.  It lasts at least `ncyc`
    // clocks and as long as memory takes, and read data is on D for at least
    // three clocks before it ends (the CPU core's logic has three clocks to
    // settle -- see constraints/tang09.sdc).
    reg  [5:0] ncyc;
    always @(*) begin
        case (sys_ctrl[2:1])
            2'd0: ncyc = 6'd36;          // 1.80 MHz
            2'd1: ncyc = 6'd16;          // 4.05 MHz
            2'd2: ncyc = 6'd12;          // 5.40 MHz
            default: ncyc = 6'd8;        // 8.10 MHz
        endcase
    end

    // address decode
    wire a_io    = A[15:8] == 8'hFE;
    wire a_rom   = romen && ((A[15:12] >= 4'hC && A[15:12] <= 4'hE) || A[15:4] == 12'hFFF);
    wire a_osram = romen && !a_io && !a_rom && A[15:12] == 4'hF;
    wire [22:0] phys = {mmu[A[15:13]], A[12:0]};

    // on-chip ROM and RAM
    reg  [7:0] rom   [0:12287];
    reg  [7:0] osram [0:4095];
    reg  [7:0] rom_q, osram_q;
    initial $readmemh("rom.hex", rom);
    wire [13:0] rom_i = (A[15:12] == 4'hF) ? {2'b10, A[11:0]} : A[13:0];

    // one-word read cache in front of the SDRAM
    reg [31:0] cw;
    reg [20:0] ctag;
    reg        cvalid;
    wire       blit_wrote;

    localparam P_START = 3'd0, P_ACC = 3'd1, P_WAIT = 3'd2, P_HOLD = 3'd3, P_END = 3'd4,
               P_SETTLE = 3'd5;
    reg [2:0]  ps;
    reg [5:0]  bc;
    reg [1:0]  rdy;
    reg        r_io, r_rom, r_osram;
    reg [22:0] r_phys;
    reg        taken;
    wire [7:0] io_q;

    wire io_rd = e_fall && RnW && r_io;
    wire io_wr = e_fall && !RnW && r_io;
    wire [7:0] ra = A[7:0];

    // write OR read on a clock (no read-before-write mode on this part)
    always @(posedge sysclk) begin
        if (e_fall && !RnW && r_osram) osram[A[11:0]] <= Dout;
        else                           osram_q <= osram[A[11:0]];
    end
    always @(posedge sysclk) begin
        if (e_fall && !RnW && r_rom && romwe && rom_i < 14'd12288) rom[rom_i] <= Dout;
        else                                                     rom_q <= rom[rom_i];
    end

    always @(posedge sysclk or negedge srst_n) begin
        if (!srst_n) begin
            ps <= P_SETTLE; bc <= 6'd0; rdy <= 2'd0; e_fall <= 1'b0; q_fall <= 1'b0;
            c_req <= 1'b0; c_we <= 1'b0; cvalid <= 1'b0; bus_d <= 8'hFF; taken <= 1'b0;
            r_io <= 1'b0; r_rom <= 1'b0; r_osram <= 1'b0;
        end else begin
            e_fall <= 1'b0;
            q_fall <= (bc == 6'd2) && ps != P_END;
            if (bc != 6'd63) bc <= bc + 6'd1;
            if (blit_wrote) cvalid <= 1'b0;

            case (ps)
            P_START: begin
                r_io    <= a_io;
                r_rom   <= a_rom && !a_io;
                r_osram <= a_osram;
                r_phys  <= phys;
                rdy     <= 2'd0;
                ps      <= P_ACC;
            end

            P_ACC: begin
                if (r_io) begin
                    bus_d <= io_q; ps <= P_HOLD;
                end else if (r_rom) begin
                    bus_d <= rom_q; ps <= P_HOLD;
                end else if (r_osram) begin
                    bus_d <= osram_q; ps <= P_HOLD;
                end else if (RnW && cvalid && ctag == r_phys[22:2]) begin
                    bus_d <= cw[{r_phys[1:0], 3'b000} +: 8]; ps <= P_HOLD;
                end else begin
                    c_req   <= 1'b1;
                    c_we    <= !RnW;
                    c_addr  <= r_phys;
                    c_wdata <= Dout;
                    taken   <= 1'b0;
                    ps      <= P_WAIT;
                end
            end

            P_WAIT: begin
                if (c_take) begin c_req <= 1'b0; taken <= 1'b1; end
                if (c_we && c_take) begin
                    // posted: the controller has the data; keep the cache true
                    if (cvalid && ctag == r_phys[22:2])
                        cw[{r_phys[1:0], 3'b000} +: 8] <= Dout;
                    ps <= P_HOLD;
                end else if (!c_we && taken && c_ack) begin
                    cw     <= c_rdata;
                    ctag   <= r_phys[22:2];
                    cvalid <= !blit_wrote;
                    bus_d  <= c_rdata[{r_phys[1:0], 3'b000} +: 8];
                    ps     <= P_HOLD;
                end
            end

            P_HOLD: begin
                if (rdy != 2'd3) rdy <= rdy + 2'd1;
                if (rdy >= 2'd2 && bc >= ncyc - 6'd2) begin
                    e_fall <= 1'b1;
                    ps     <= P_END;
                end
            end

            P_END: begin
                bc <= 6'd0;
                ps <= P_SETTLE;
            end

            // the CPU's new address, data and R/W have two clocks to settle
            // (constraints/tang09.sdc relies on this)
            P_SETTLE: ps <= P_START;

            default: ps <= P_START;
            endcase
        end
    end

    // =======================================================================
    // peripherals
    // =======================================================================
    // --- keyboard -----------------------------------------------------------
    wire        ev_avail, ev_ovf, link_ok, pad_ok;
    wire [7:0]  ev_mod, ev_key, held_mod, pad_btn;
    wire [47:0] held_keys;
    wire [5:0]  pad0, pad1, pad2, pad3;
    kbd_hid #(.CLK_HZ(64_800_000)) kbd (
        .clk(sysclk), .rst_n(srst_n), .rx(kbd_serial),
        .ev_avail(ev_avail), .ev_mod(ev_mod), .ev_key(ev_key),
        .ev_pop(io_rd && ra == 8'h62), .ev_overflow(ev_ovf),
        .ovf_clear(io_wr && ra == 8'h6A && Dout[1]), .repeat_en(kctrl[0]),
        .held_mod(held_mod), .held_keys(held_keys), .link_ok(link_ok),
        .pad_ax0(pad0), .pad_ax1(pad1), .pad_ax2(pad2), .pad_ax3(pad3),
        .pad_btn(pad_btn), .pad_ok(pad_ok), .cad(kbd_cad)
    );
    function held;                       // is this usage among the keys held?
        input [47:0] k;
        input [7:0]  u;
        begin
            held = k[7:0] == u || k[15:8] == u || k[23:16] == u
                || k[31:24] == u || k[39:32] == u || k[47:40] == u;
        end
    endfunction
    reg kbd_shend_r, kbd_pause_r;        // registered: they fan out to resets
    always @(posedge sysclk) begin
        kbd_shend_r <= (held_mod[1] | held_mod[5]) && held(held_keys, 8'h4D);
        kbd_pause_r <= held(held_keys, 8'h48);
    end
    assign kbd_shend = kbd_shend_r;
    assign kbd_pause = kbd_pause_r;

    // --- joysticks ----------------------------------------------------------
    wire [7:0] adc0, adc1, adc2, adc3;
    wire       adc_ok, jb_r_n, jb_l_n;
    joystick_adc #(.CLK_HZ(64_800_000)) jadc (
        .clk(sysclk), .rst_n(srst_n),
        .adc_cs_n(adc_cs_n), .adc_sclk(adc_sclk), .adc_mosi(adc_mosi), .adc_miso(adc_miso),
        .btn_right_pin_n(joy_btn_right_n), .btn_left_pin_n(joy_btn_left_n),
        .ax0(adc0), .ax1(adc1), .ax2(adc2), .ax3(adc3), .valid(adc_ok),
        .btn_right_n(jb_r_n), .btn_left_n(jb_l_n)
    );
    // Fire 2: through joystick_adc's fire_in, as fire 1 is -- filtered, and
    // not counted until its pin has rested released for 100 ms.  Its own
    // ticks (fire 1's are inside joystick_adc): 3.9 us, 62.5 us, every 4th, every 64th.
    reg [7:0]  f2_sc;                    // 253 clocks = 3.9 us at 64.8 MHz
    reg [3:0]  f2_sn;
    reg [5:0]  f2_tn;
    reg        f2_sb, f2_tk, f2_slow, f2_drain;
    wire       f2_end = (f2_sc == 8'd252);
    always @(posedge sysclk or negedge srst_n)
        if (!srst_n) begin
            f2_sc <= 8'd0; f2_sn <= 4'd0; f2_tn <= 6'd0;
            f2_sb <= 1'b0; f2_tk <= 1'b0; f2_slow <= 1'b0; f2_drain <= 1'b0;
        end else begin
            f2_sb    <= f2_end && (f2_sn != 4'd15);
            f2_tk    <= f2_end && (f2_sn == 4'd15);
            f2_slow  <= f2_end && (f2_sn == 4'd15) && (f2_tn == 6'd63);
            f2_drain <= f2_end && (f2_sn == 4'd15) && (f2_tn[1:0] == 2'd0);
            f2_sc    <= f2_end ? 8'd0 : f2_sc + 8'd1;
            if (f2_end) f2_sn <= f2_sn + 4'd1;
            if (f2_end && (f2_sn == 4'd15)) f2_tn <= f2_tn + 6'd1;
        end
    wire f2r_n, f2l_n;
    fire_in f2rf (.clk(sysclk), .rst_n(srst_n), .sub(f2_sb), .tick(f2_tk), .tick_slow(f2_slow), .drain(f2_drain),
                  .pin_n(joy_btn2_right_n), .state_n(f2r_n));
    fire_in f2lf (.clk(sysclk), .rst_n(srst_n), .sub(f2_sb), .tick(f2_tk), .tick_slow(f2_slow), .drain(f2_drain),
                  .pin_n(joy_btn2_left_n),  .state_n(f2l_n));
    // Which source drives each port.  The REV 6 board's MCP3008 always
    // answers, so "the ADC wins when it is there" left a USB gamepad's stick
    // with nothing to do: the port read the empty socket, floating.  So a
    // port follows the gamepad once the pad's stick for that port has been
    // moved well off centre (port 0: the first pad; port 1: a second pad, or
    // the first pad's second stick), and the DIN socket again once the pad
    // is unplugged.  A port the pad never touches keeps its DIN stick.
    function pad_moved;
        input [5:0] v;
        begin pad_moved = (v < 6'd20) || (v > 6'd44); end
    endfunction
    reg pad_p0, pad_p1;
    always @(posedge sysclk or negedge srst_n) begin
        if (!srst_n)        begin pad_p0 <= 1'b0; pad_p1 <= 1'b0; end
        else if (!pad_ok) begin pad_p0 <= 1'b0; pad_p1 <= 1'b0; end
        else begin
            if (pad_moved(pad0) || pad_moved(pad1)) pad_p0 <= 1'b1;
            if (pad_moved(pad2) || pad_moved(pad3)) pad_p1 <= 1'b1;
        end
    end
    function [7:0] pad8; input [5:0] v; pad8 = {v, v[5:4]}; endfunction
    wire [7:0] joy0x = (adc_ok && !pad_p0) ? adc0 : pad8(pad0);
    wire [7:0] joy0y = (adc_ok && !pad_p0) ? adc1 : pad8(pad1);
    wire [7:0] joy1x = (adc_ok && !pad_p1) ? adc2 : pad8(pad2);
    wire [7:0] joy1y = (adc_ok && !pad_p1) ? adc3 : pad8(pad3);
    wire [7:0] joybtn = {4'd0,
                         !f2l_n | (pad_ok & pad_btn[3]),
                         !f2r_n | (pad_ok & pad_btn[2]),
                         !jb_l_n | (pad_ok & pad_btn[1]),
                         !jb_r_n | (pad_ok & pad_btn[0])};

    // --- SD card -----------------------------------------------------------
    wire       spi_busy, spi_done, spi_sck, spi_mosi;
    wire [7:0] spi_rx;
    reg        spi_go;
    reg  [7:0] spi_tx;
    wire       slot2 = sdctl[3];
    sd_spi spi (
        .clk(sysclk), .rst_n(srst_n), .fast(sdctl[1]),
        .tx_data(spi_tx), .tx_start(spi_go), .rx_data(spi_rx),
        .busy(spi_busy), .done(spi_done),
        .sck(spi_sck), .mosi(spi_mosi), .miso(slot2 ? sd2_miso : sd_miso)
    );
    assign sd_cs    = !(sdctl[0] && !slot2);
    assign sd2_cs   = !(sdctl[0] &&  slot2);
    assign sd_clk   = slot2 ? 1'b0 : spi_sck;
    assign sd2_clk  = slot2 ? spi_sck : 1'b0;
    assign sd_mosi  = spi_mosi;
    assign sd2_mosi = spi_mosi;

    // --- blitter --------------------------------------------------------------
    wire bl_busy, bl_done;
    blitter blit (
        .clk(sysclk), .rst_n(crst_n),
        .start(bl_start), .op(bl_op), .src(bl_src), .dst(bl_dst),
        .width(bl_w), .height(bl_h), .sstride(bl_ss), .dstride(bl_ds), .fill(bl_fill),
        .busy(bl_busy), .done(bl_done), .wrote(blit_wrote),
        .b_req(b_req), .b_we(b_we), .b_addr(b_addr), .b_wdata(b_wdata), .b_mask(b_mask),
        .b_take(b_take), .b_ack(b_ack), .b_rdata(b_rdata)
    );

    // --- video --------------------------------------------------------------
    wire [10:0] cx, cy;
    wire [7:0]  vr, vg, vb, vrdata;
    wire        vde, vhs_n, vvs_n, vbl_stb, ras_stb, in_vbl, in_hbl;
    video vid (
        .pclk(pclk), .prst_n(prst_n), .sysclk(sysclk), .srst_n(srst_n),
        .vmode(vmode), .vctrl(vctrl), .bm_base(bm_base), .bm_stride(bm_stride),
        .bm_palhi(bm_palhi), .txt_pal(txt_pal), .backdrop(backdrop),
        .txt_scroll(txt_scroll), .cur_row(cur_row), .cur_col(cur_col), .cur_ctl(cur_ctl),
        .txt_attr(txt_attr), .raster_line(raster),
        .vaddr(vaddr), .vwe(io_wr && ra == 8'h30), .vwdata(Dout), .vrdata(vrdata),
        .v_req(v_req), .v_addr(v_addr), .v_ack(v_ack), .v_dvalid(v_dvalid), .v_data(v_data),
        .vbl_stb(vbl_stb), .ras_stb(ras_stb), .in_vblank(in_vbl), .in_hblank(in_hbl),
        .cx(cx), .cy(cy), .red(vr), .green(vg), .blue(vb),
        .de(vde), .hsync_n(vhs_n), .vsync_n(vvs_n)
    );

    // --- sound --------------------------------------------------------------
    wire        snd_stb;
    wire signed [15:0] snd_sample;
    wire [127:0] snd_regs = {snd[15], snd[14], snd[13], snd[12], snd[11], snd[10], snd[9], snd[8],
                             snd[7],  snd[6],  snd[5],  snd[4],  snd[3],  snd[2],  snd[1], snd[0]};
    sound #(.CLK_HZ(74_250_000)) snd_u (
        .clk(pclk), .rst_n(prst_n), .regs(snd_regs), .dac(dac),
        .sample_stb(snd_stb), .sample(snd_sample), .pwm_out(audio_pwm)
    );

    hdmi_tx #(.H_ACTIVE(1280)) hdmi (
        .pclk(pclk), .fclk(fclk), .rst_n(prst_n), .audio_en(1'b1),
        .h_total(11'd1650), .v_active(11'd720), .v_total(11'd750),
        .cx(cx), .cy(cy), .red(vr), .green(vg), .blue(vb),
        .hsync_n(vhs_n), .vsync_n(vvs_n), .de(vde),
        .sample_stb(snd_stb), .sample(snd_sample),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
        .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n)
    );

    // Until a program writes LEDS, the six LEDs show how far the machine got
    // (lit = yes), so a board that boots to a blank screen says why:
    //   0  system clock PLL locked (straight from the PLL: no clock needed)
    //   1  SDRAM initialised
    //   2  CPU out of reset
    //   3  blinks about once a second while the CPU runs bus cycles
    //   4  the CPU has written an I/O register (TangOS is running)
    //   5  the CPU has written video memory (TangOS has drawn something)
    reg        leds_owned, saw_io, saw_vram;
    reg [22:0] hb;
    always @(posedge sysclk or negedge crst_n)
        if (!crst_n) begin leds_owned <= 1'b0; saw_io <= 1'b0; saw_vram <= 1'b0; end
        else begin
            if (io_wr) saw_io <= 1'b1;
            if (io_wr && ra == 8'h30) saw_vram <= 1'b1;
            if (io_wr && ra == 8'hC0) leds_owned <= 1'b1;
        end
    always @(posedge sysclk) if (e_fall) hb <= hb + 23'd1;
    wire [5:0] boot_status = {saw_vram, saw_io, hb[21], cpu_rst_n, sd_ready, slock};
    assign led = ~(leds_owned ? leds : boot_status);

    // =======================================================================
    // interrupts and timers
    // =======================================================================
    // bit 2, KEY, is a level: the keyboard queue is not empty
    wire [7:0] irq_vec = {irq_stat[7:3], ev_avail, irq_stat[1:0]};
    assign nIRQ  = ~|(irq_vec & irq_en);
    assign nFIRQ = ~|(irq_vec & firq_en);
    always @(posedge sysclk) nmi_n <= !(b_nmi || kbd_pause);

    reg [9:0]  us_acc;
    reg [9:0]  ms_sub;
    wire       us_tick = (us_acc + 10'd10 >= 10'd648);

    // =======================================================================
    // I/O read mux
    // =======================================================================
    reg [7:0] io_r;
    always @(*) begin
        io_r = 8'hFF;
        case (ra)
        8'h00: io_r = 8'h54;                       // 'T'
        8'h01: io_r = 8'h10;                       // hardware version 1.0
        8'h02: io_r = sys_ctrl & 8'h7F;
        8'h03: io_r = irq_vec;
        8'h04: io_r = irq_en;
        8'h05: io_r = firq_en;
        8'h06: io_r = tmr_reload[15:8];
        8'h07: io_r = tmr_reload[7:0];
        8'h08: io_r = ms_cnt[31:24];
        8'h09: io_r = ms_latch[23:16];
        8'h0A: io_r = ms_latch[15:8];
        8'h0B: io_r = ms_latch[7:0];
        8'h0C: io_r = frame_cnt;
        8'h0D: io_r = 8'd8;                        // MB of SDRAM
        8'h0E: io_r = {b_vid, 7'd0};
        8'h10, 8'h12, 8'h14, 8'h16, 8'h18, 8'h1A, 8'h1C, 8'h1E:
               io_r = {6'd0, mmu[ra[3:1]][9:8]};
        8'h11, 8'h13, 8'h15, 8'h17, 8'h19, 8'h1B, 8'h1D, 8'h1F:
               io_r = mmu[ra[3:1]][7:0];
        8'h20: io_r = vmode;
        8'h21: io_r = vctrl;
        8'h22: io_r = {1'b0, bm_base[22:16]};
        8'h23: io_r = bm_base[15:8];
        8'h24: io_r = bm_base[7:0];
        8'h25: io_r = bm_stride[15:8];
        8'h26: io_r = bm_stride[7:0];
        8'h27: io_r = bm_palhi;
        8'h28: io_r = txt_pal;
        8'h29: io_r = backdrop;
        8'h2A: io_r = txt_scroll;
        8'h2B: io_r = cur_row;
        8'h2C: io_r = cur_col;
        8'h2D: io_r = cur_ctl;
        8'h2E: io_r = vaddr[15:8];
        8'h2F: io_r = vaddr[7:0];
        8'h30: io_r = vrdata;
        8'h31: io_r = txt_attr;
        8'h32: io_r = {6'd0, raster[9:8]};
        8'h33: io_r = raster[7:0];
        8'h34: io_r = {in_vbl, in_hbl, 6'd0};
        8'h4F: io_r = {bl_busy, 7'd0};
        8'h60: io_r = {link_ok, pad_ok, 4'd0, ev_ovf, ev_avail};
        8'h61: io_r = ev_mod;
        8'h62: io_r = ev_avail ? ev_key : 8'h00;
        8'h63: io_r = held_mod;
        8'h64: io_r = held_keys[7:0];
        8'h65: io_r = held_keys[15:8];
        8'h66: io_r = held_keys[23:16];
        8'h67: io_r = held_keys[31:24];
        8'h68: io_r = held_keys[39:32];
        8'h69: io_r = held_keys[47:40];
        8'h6A: io_r = kctrl;
        8'h70: io_r = joy0x;
        8'h71: io_r = joy0y;
        8'h72: io_r = joy1x;
        8'h73: io_r = joy1y;
        8'h74: io_r = joybtn;
        8'h75: io_r = {6'd0, pad_ok, adc_ok};
        8'h80: io_r = spi_rx;
        8'h81: io_r = {spi_busy | spi_go, 3'd0, sdctl[3:0]};
        8'hC0: io_r = {2'd0, leds};
        8'hD0: io_r = mul_a[15:8];
        8'hD1: io_r = mul_a[7:0];
        8'hD2: io_r = mul_b[15:8];
        8'hD3: io_r = mul_b[7:0];
        8'hD4: io_r = mul_p[31:24];
        8'hD5: io_r = mul_p[23:16];
        8'hD6: io_r = mul_p[15:8];
        8'hD7: io_r = mul_p[7:0];
        default: begin
            if (ra[7:4] == 4'h9) io_r = snd[ra[3:0]];
            else if (ra == 8'hA0) io_r = dac;
        end
        endcase
    end
    assign io_q = io_r;

    // =======================================================================
    // I/O writes and side effects (at the end of the bus cycle)
    // =======================================================================
    integer i;
    always @(posedge sysclk or negedge crst_n) begin
        if (!crst_n) begin
            sys_ctrl <= 8'h03;
            for (i = 0; i < 8; i = i + 1) mmu[i] <= i[9:0];
            irq_stat <= 8'd0; irq_en <= 8'd0; firq_en <= 8'd0;
            tmr_reload <= 16'd0; tmr_cnt <= 16'd0;
            ms_cnt <= 32'd0; ms_latch <= 24'd0; us_acc <= 10'd0; ms_sub <= 10'd0;
            frame_cnt <= 8'd0;
            vmode <= 8'h80; vctrl <= 8'h10; bm_base <= 23'h100000; bm_stride <= 16'd1280;
            bm_palhi <= 8'd0; txt_pal <= 8'd0; backdrop <= 8'd0; txt_scroll <= 8'd0;
            cur_row <= 8'd0; cur_col <= 8'd0; cur_ctl <= 8'h03; txt_attr <= 8'h07;
            vaddr <= 16'd0; raster <= 10'd0;
            bl_src <= 23'd0; bl_dst <= 23'd0; bl_w <= 16'd0; bl_h <= 16'd0;
            bl_ss <= 16'd0; bl_ds <= 16'd0; bl_fill <= 8'd0; bl_op <= 2'd0; bl_start <= 1'b0;
            kctrl <= 8'h01; sdctl <= 8'h00; spi_go <= 1'b0; spi_tx <= 8'hFF;
            for (i = 0; i < 16; i = i + 1) snd[i] <= 8'd0;
            dac <= 8'd0; leds <= 6'd0; mul_a <= 16'd0; mul_b <= 16'd0; mul_p <= 32'd0;
            soft_rst <= 1'b0;
        end else begin
            bl_start <= 1'b0;
            spi_go   <= 1'b0;
            soft_rst <= 1'b0;
            mul_p    <= mul_a * mul_b;

            // events
            if (vbl_stb) begin irq_stat[0] <= 1'b1; frame_cnt <= frame_cnt + 8'd1; end
            if (ras_stb) irq_stat[3] <= 1'b1;
            if (bl_done) irq_stat[4] <= 1'b1;

            // microsecond / millisecond / timer
            us_acc <= us_tick ? us_acc + 10'd10 - 10'd648 : us_acc + 10'd10;
            if (us_tick) begin
                if (ms_sub == 10'd999) begin ms_sub <= 10'd0; ms_cnt <= ms_cnt + 32'd1; end
                else ms_sub <= ms_sub + 10'd1;
                if (tmr_reload != 16'd0) begin
                    if (tmr_cnt <= 16'd1) begin tmr_cnt <= tmr_reload; irq_stat[1] <= 1'b1; end
                    else tmr_cnt <= tmr_cnt - 16'd1;
                end
            end

            // reads with side effects
            if (io_rd) begin
                case (ra)
                8'h08: ms_latch <= ms_cnt[23:0];
                8'h30: vaddr <= vaddr + 16'd1;
                8'h80: if (sdctl[2]) begin spi_tx <= 8'hFF; spi_go <= 1'b1; end
                default: ;
                endcase
            end

            if (io_wr) begin
                case (ra)
                8'h02: begin sys_ctrl <= {1'b0, Dout[6:0]}; if (Dout[7]) soft_rst <= 1'b1; end
                8'h03: irq_stat <= irq_stat & ~Dout;
                8'h04: irq_en  <= Dout;
                8'h05: firq_en <= Dout;
                8'h06: tmr_reload[15:8] <= Dout;
                8'h07: begin tmr_reload[7:0] <= Dout; tmr_cnt <= {tmr_reload[15:8], Dout}; end
                8'h10, 8'h12, 8'h14, 8'h16, 8'h18, 8'h1A, 8'h1C, 8'h1E:
                       mmu[ra[3:1]][9:8] <= Dout[1:0];
                8'h11, 8'h13, 8'h15, 8'h17, 8'h19, 8'h1B, 8'h1D, 8'h1F:
                       mmu[ra[3:1]][7:0] <= Dout;
                8'h20: vmode <= Dout;
                8'h21: vctrl <= Dout;
                8'h22: bm_base[22:16] <= Dout[6:0];
                8'h23: bm_base[15:8] <= Dout;
                8'h24: bm_base[7:0] <= Dout;
                8'h25: bm_stride[15:8] <= Dout;
                8'h26: bm_stride[7:0] <= Dout;
                8'h27: bm_palhi <= Dout;
                8'h28: txt_pal <= Dout;
                8'h29: backdrop <= Dout;
                8'h2A: txt_scroll <= Dout;
                8'h2B: cur_row <= Dout;
                8'h2C: cur_col <= Dout;
                8'h2D: cur_ctl <= Dout;
                8'h2E: vaddr[15:8] <= Dout;
                8'h2F: vaddr[7:0] <= Dout;
                8'h30: vaddr <= vaddr + 16'd1;
                8'h31: txt_attr <= Dout;
                8'h32: raster[9:8] <= Dout[1:0];
                8'h33: raster[7:0] <= Dout;
                8'h40: bl_src[22:16] <= Dout[6:0];
                8'h41: bl_src[15:8] <= Dout;
                8'h42: bl_src[7:0] <= Dout;
                8'h43: bl_dst[22:16] <= Dout[6:0];
                8'h44: bl_dst[15:8] <= Dout;
                8'h45: bl_dst[7:0] <= Dout;
                8'h46: bl_w[15:8] <= Dout;
                8'h47: bl_w[7:0] <= Dout;
                8'h48: bl_h[15:8] <= Dout;
                8'h49: bl_h[7:0] <= Dout;
                8'h4A: bl_ss[15:8] <= Dout;
                8'h4B: bl_ss[7:0] <= Dout;
                8'h4C: bl_ds[15:8] <= Dout;
                8'h4D: bl_ds[7:0] <= Dout;
                8'h4E: bl_fill <= Dout;
                8'h4F: begin bl_op <= Dout[1:0]; if (Dout[7] && !bl_busy) bl_start <= 1'b1; end
                8'h6A: kctrl <= {Dout[7:2], 1'b0, Dout[0]};
                8'h80: begin spi_tx <= Dout; spi_go <= 1'b1; end
                8'h81: sdctl <= Dout;
                8'hA0: dac <= Dout;
                8'hC0: leds <= Dout[5:0];
                8'hD0: mul_a[15:8] <= Dout;
                8'hD1: mul_a[7:0] <= Dout;
                8'hD2: mul_b[15:8] <= Dout;
                8'hD3: mul_b[7:0] <= Dout;
                default: if (ra[7:4] == 4'h9) snd[ra[3:0]] <= Dout;
                endcase
            end
        end
    end

endmodule

`default_nettype wire
