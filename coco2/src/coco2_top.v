// ---------------------------------------------------------------------------
// coco2_top.v -- Tandy Color Computer 2 on a Sipeed Tang Nano 20K
//
// Clocking
//   The 27 MHz crystal feeds an rPLL that produces the 135 MHz TMDS serial
//   clock; CLKDIV divides that back to the 27 MHz pixel clock, so the pixel
//   clock and the serialiser are phase-aligned by construction.
//
//   The whole machine -- CPU, SAM, PIAs, VDG -- runs in that one 27 MHz
//   domain.  The 6809's E clock is 27 MHz / 30, stretched to exactly 57
//   cycles a VDG line (0.897 MHz), against a real
//   NTSC CoCo 2's 0.894886 MHz, a 0.2% error that is smaller than the
//   spread between real machines.  Running everything from the pixel clock
//   means the VDG is genlocked to the HDMI raster: no tearing, no clock
//   domain crossings anywhere in the design.
//
// Memory map (SAM map type 0)
//   $0000-$7FFF  RAM
//   $8000-$9FFF  Extended Color BASIC 1.1
//   $A000-$BFFF  Color BASIC 1.3
//   $C000-$FEFF  cartridge
//   $FF00-$FF1F  PIA0   keyboard, joystick comparator, HS/FS interrupts
//   $FF20-$FF3F  PIA1   DAC, cassette, VDG mode control
//   $FF40-$FF5F  cartridge I/O
//   $FFC0-$FFDF  SAM control register
//   $FFF0-$FFFF  interrupt vectors (top of the Color BASIC ROM)
//
// microSD layout
//   /CARTS   *.CCC      cartridge images
//   /DISKS   *.DSK      RS-DOS floppy images, mounted on drive 0
//   /TAPES   *.CAS *.WAV   catalogued; playback not built yet
//   /ROMS    *.ROM *.CCC   operating systems; a 16 KB image replaces the
//                          BASIC ROM, anything smaller is a cartridge
//   /COCO2.CFG          512 bytes of settings, rewritten in place
//
// Settings live in one 16-bit word held by the menu:
//   [1:0] artifact colour  [2] 16:9  [3] MC6847T1  [4] PAL  [5] PC keyboard
// ---------------------------------------------------------------------------

`default_nettype none

module coco2_top (
    input  wire        clk27,        // pin 4, 27 MHz
    input  wire        btn_s1_n,     // pin 88, active low -- menu: next entry
    input  wire        btn_s2_n,     // pin 87, active low -- menu: open/select


    // Extra copies of S1 and S2, in parallel with the module's own (the
    // first REV 6 had them on its front edge; nothing drives them now, and
    // they sit at their pull-ups).  And the CoCo Nano board's DISPLAY button,
    // a tactile switch to ground under the HDMI socket: each press steps to
    // the next display mode (menu.v, vid_next).
    input  wire        btn2_s1_n,    // pin 76
    input  wire        btn2_s2_n,    // pin 42
    input  wire        btn_vid_n,    // pin 29: DISPLAY button

    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p,   tmds_d_n,

    // (A real CoCo keyboard matrix on fifteen pins was supported until
    // 2026-09-28 and removed at the owner's request: the USB keyboard through
    // the bridge is the only keyboard now.)
    input  wire        kbd_serial,       // key state from a Pi Zero / MCU bridge

    // microSD in SPI mode: CS is DAT3, MOSI is CMD, MISO is DAT0
    output wire        sd_clk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs,
    // A second SD socket on four header pins (FPGA 27, 28, 25, 26 = Nano
    // header pads 8-11): the CoCo Nano REV 6 board's J5 (Adafruit 254).
    // Each socket has its own CS, and
    // the one not in use gets no clock either, so a card sitting in it never
    // sees a command.  sd_store picks the socket at power-up: the Nano's own
    // slot if a card comes up there, otherwise this one.  A card in both:
    // the Nano's own is used.  On a board without the socket (REV 5) these
    // pins go nowhere and the Nano's slot works as it always has.
    output wire        sd2_clk,
    output wire        sd2_mosi,
    input  wire        sd2_miso,
    output wire        sd2_cs,

    // Real CoCo joysticks: two 5-pin DIN jacks through an MCP3008 SPI ADC.
    // See docs/joysticks.md for the connector pinout and what to build.
    output wire        adc_cs_n,
    output wire        adc_sclk,
    output wire        adc_mosi,
    input  wire        adc_miso,
    input  wire        joy_btn_right_n,  // JK1 fire, momentary to ground
    input  wire        joy_btn_left_n,   // JK2 fire
    // Fire 2, the sockets' centre contact (pin 6), read as a CoCo 3 does:
    // right -> PIA0 PA2, left -> PA3.  Released on a one-button stick.
    input  wire        joy_btn2_right_n, // pin 30, JK1 pin 6
    input  wire        joy_btn2_left_n,  // pin 41, JK2 pin 6

`ifdef FUJI_PINS
    // Two header pins to the REV 7 board's ESP32-DevKitC.  The FujiNet
    // edition puts the bit-banger on them, for FujiNet (docs/fujinet.md);
    // the FujiNet Fast edition a UART behind a Becker port, for FujiNet at
    // 1,000,000 baud.  Only those editions (src/edition_*.v).
    output wire        fuji_tx,      // pin 71, pad 38: the CoCo's serial out
    input  wire        fuji_rx,      // pin 72, pad 37: the CoCo's serial in
`endif
    output wire        audio_pwm,       // 1-bit sound, for a speaker
    output wire [5:0]  led,          // active low

    // The in-package SDRAM, for extended memory (mem/xmem.v).  No pins in
    // the .cst: the Gowin tools bind these names to the device themselves,
    // on the QN88 package (build.tcl's set_device) and not on QN88P.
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

    // -----------------------------------------------------------------------
    // Clocks
    // -----------------------------------------------------------------------
`ifdef MONITOR720
    // Monitor edition (dvi720.v): the TMDS PLL makes 371.25 MHz for 720p, so
    // 27 MHz can no longer be divided from it.  The CoCo's 27 MHz comes from
    // the SDRAM PLL instead (its CLKOUTD, 54 / 2: on a global clock, which the
    // crystal pin cannot reach directly) and the video crosses to vclk in
    // dvi720's line buffer.
    wire fclk;      // 371.25 MHz
    wire vclk;      // 74.25 MHz
    wire pclk;      // 27 MHz, from sdram_clk
    wire pll_lock;

    rPLL #(
        .FCLKIN("27"), .IDIV_SEL(3), .FBDIV_SEL(54), .ODIV_SEL(2),  // 27 x 55 / 4
        .DYN_IDIV_SEL("false"), .DYN_FBDIV_SEL("false"), .DYN_ODIV_SEL("false"),
        .DYN_SDIV_SEL(2), .PSDA_SEL("0000"), .DUTYDA_SEL("1000"),
        .CLKOUT_BYPASS("false"), .CLKOUTP_BYPASS("false"), .CLKOUTD_BYPASS("false"),
        .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT"), .CLKFB_SEL("internal"),
        .DEVICE("GW2AR-18C")
    ) pll (
        .CLKOUT(fclk), .LOCK(pll_lock), .CLKIN(clk27), .CLKFB(1'b0),
        .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3()
    );

    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) clkdiv_pix (
        .CLKOUT(vclk), .HCLKIN(fclk), .RESETN(pll_lock), .CALIB(1'b0)
    );
`else
    wire fclk;      // 135 MHz
    wire pclk;      // 27 MHz
    wire pll_lock;

    rPLL #(
        .FCLKIN("27"),
        .IDIV_SEL(0),        // /1
        .FBDIV_SEL(4),       // x5   -> 135 MHz
        .ODIV_SEL(8),        // VCO = 135 * 8 = 1080 MHz, inside the 400-1200 range
        .DYN_IDIV_SEL("false"),
        .DYN_FBDIV_SEL("false"),
        .DYN_ODIV_SEL("false"),
        .DYN_SDIV_SEL(2),
        .PSDA_SEL("0000"),
        .DUTYDA_SEL("1000"),
        .CLKOUT_BYPASS("false"),
        .CLKOUTP_BYPASS("false"),
        .CLKOUTD_BYPASS("false"),
        .CLKOUTD_SRC("CLKOUT"),
        .CLKOUTD3_SRC("CLKOUT"),
        .CLKFB_SEL("internal"),
        .DEVICE("GW2AR-18C")
    ) pll (
        .CLKOUT(fclk), .LOCK(pll_lock),
        .CLKIN(clk27), .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0),
        .CLKOUTP(), .CLKOUTD(), .CLKOUTD3()
    );

    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) clkdiv_pix (
        .CLKOUT(pclk), .HCLKIN(fclk), .RESETN(pll_lock), .CALIB(1'b0)
    );
`endif

    // The SDRAM's 54 MHz and its phase-shifted copy, from the second rPLL
    // (mem/sdram_clk.v explains why not from the first).
    wire sdram_clk_i, sdram_clk_ps, sdram_lock;
    sdram_clk sdclk (
        .clk27(clk27), .sdram_clk(sdram_clk_i), .sdram_clk_ps(sdram_clk_ps),
`ifdef MONITOR720
        .clk27_out(pclk),
`else
        .clk27_out(),
`endif
        .locked(sdram_lock)
    );


    // -----------------------------------------------------------------------
    // Reset
    //
    // Held through PLL lock and then a further 64K pixel clocks (~2.4 ms) so
    // the 6809 sees a clean RESET well after the clocks are stable.
    // -----------------------------------------------------------------------
    reg [15:0] rst_cnt = 16'd0;
    reg        rst_n   = 1'b0;          // system reset: video, menu, USB

`ifdef MONITOR720
    wire clocks_locked = pll_lock && sdram_lock;     // pclk is sdram_clk's
`else
    wire clocks_locked = pll_lock;
`endif
    always @(posedge pclk) begin
        if (!clocks_locked) begin
            rst_cnt <= 16'd0;
            rst_n   <= 1'b0;
        end else if (!(&rst_cnt)) begin
            rst_cnt <= rst_cnt + 16'd1;
            rst_n   <= 1'b0;
        end else begin
            rst_n   <= 1'b1;
        end
    end

    // The CoCo side gets its own reset so a menu RESET, or finishing a
    // cartridge load, restarts the 6809 without disturbing the display or the
    // menu itself.  Held for 64K pixel clocks (~2.4 ms), well past the 6809's
    // minimum RESET width.
    wire       act_reset, act_basic, act_load, act_mount, act_eject, cart_busy;
    // `cart_busy` owns port A of the RAM AND holds the CoCo in reset.  A
    // mount raises this with it to claim the first without the second, so
    // putting a disk in no longer warm-restarts the machine.
    wire       cart_busy_wronly;
    wire       cart_busy_rst = cart_busy && !cart_busy_wronly;
    wire       act_tape, act_hard, act_trew, act_tend;
    wire [1:0] act_drive;              // DISKS: which drive to mount into
    wire [3:0] drv_have;               // which of the four drives hold a disk
    wire [27:0] drv_idxs;              // and which catalogue entry each one holds
    wire [1:0] cur_drv;                // whose sector map is resident
    wire       act_mkdisk;             // menu: make a blank .DSK
    wire [1:0] mk_stat;                // how that went
    wire [7:0] new_num;                // the NEWnn it will be called
    wire       rom_nocart;
    wire       bas_ok;            // a BASIC ROM has come off the card
    wire       no_basic = !bas_ok;
    // (ROM sets, and the rs_busy hold that went with them, were removed on
    // 2026-11-30.)
    wire       menu_nobas = no_basic;
    wire [6:0] act_idx;
    wire       decb_loaded;
    wire       dk_sig;
    reg        key_reset, key_hard;    // Pause, End: see below
    reg [15:0] coco_rst_cnt = 16'hFFFF;
    wire       coco_rst_n = rst_n && (&coco_rst_cnt);

    // The BASIC window starts empty: Color BASIC is not shipped in the
    // bitstream, and until a 16 KB ROM has been loaded off the card there is
    // nothing at $A000 for the 6809 to run.  Held in reset rather than let
    // loose on an empty window, where it would take $0000 as its reset vector
    // and run whatever the RAM powered up holding.
    always @(posedge pclk) begin
        if (!rst_n)                        coco_rst_cnt <= 16'd0;
        else if (act_reset || act_basic || cart_busy_rst || key_reset || key_hard
                 || no_basic)
                                           coco_rst_cnt <= 16'd0;
        else if (!(&coco_rst_cnt))         coco_rst_cnt <= coco_rst_cnt + 16'd1;
    end


    // -----------------------------------------------------------------------
    // Front panel buttons and the on-screen menu
    // -----------------------------------------------------------------------
    wire s1_press, s2_press;
    wire s1_level, s2_level;

    // Stretch each button press to ~180 ms so it is visible on an LED. This is
    // purely diagnostic: it makes "the button was seen" observable separately
    // from "the menu opened", which are otherwise indistinguishable on screen.
    reg [22:0] s1_blink, s2_blink;
    always @(posedge pclk) begin
        if (s1_press)          s1_blink <= 23'h7FFFFF;
        else if (|s1_blink)    s1_blink <= s1_blink - 23'd1;
        if (s2_press)          s2_blink <= 23'h7FFFFF;
        else if (|s2_blink)    s2_blink <= s2_blink - 23'd1;
    end

    // -----------------------------------------------------------------------
    // RESET and the cold start: Pause and End on the keyboard
    // -----------------------------------------------------------------------
    // A real CoCo's RESET is a warm start, and the machine only cold-starts
    // when the warm-start flag at $0071 fails its check.  Pause is that warm
    // reset, the moment the key goes down; tapped twice within half a second
    // it is the cold start the menu's HARD RESET is.  End, tapped twice, is
    // the cold start too -- one tap of End alone does nothing.  Delete empties
    // drives the same way: one tap one drive -- the DRIVE row's with the menu
    // open, otherwise the one the CoCo is using -- and two taps all four.  They were a panel switch -- tap warm, hold one
    // second cold -- until 2026-11-25: its taps were missed too often, and the
    // switch is off the board now.  kbd_bridge finds both keys in the
    // keyboard's own HID report (0xA9).
    // one millisecond tick times every button (see buttons.v)
    wire btn_tick;
    button_ms_tick btick (.clk(pclk), .rst_n(rst_n), .tick(btn_tick));
    wire kbd_pause, kbd_end, kbd_del;  // from kbd_bridge, below
    reg  kbd_pause_d, kbd_end_d, kbd_del_d;
    // One half-second window for all three, in ms, and which key opened it:
    // a second tap of the SAME key inside it is the double tap.  (One count
    // rather than one a key: the 6309 edition stopped routing with three.)
    reg  [8:0]  tap_win;
    reg  [1:0]  tap_key;               // 1 Pause, 2 End, 3 Delete
    reg         key_ej1, key_ejall;    // Delete: one drive, or all four
    wire end_press   = kbd_end   & ~kbd_end_d;
    wire pause_press = kbd_pause & ~kbd_pause_d;
    wire del_press   = kbd_del   & ~kbd_del_d;
    wire [1:0] tap_now = pause_press ? 2'd1 : end_press ? 2'd2 : 2'd3;
    wire       tap_2nd = (tap_win != 9'd0) && (tap_key == tap_now);
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            kbd_pause_d <= 1'b0; kbd_end_d <= 1'b0; kbd_del_d <= 1'b0;
            key_reset   <= 1'b0; key_hard  <= 1'b0;
            key_ej1     <= 1'b0; key_ejall <= 1'b0;
            tap_win     <= 9'd0; tap_key   <= 2'd0;
        end else begin
            kbd_pause_d <= kbd_pause;
            kbd_end_d   <= kbd_end;
            kbd_del_d   <= kbd_del;
            key_reset   <= 1'b0;
            key_hard    <= 1'b0;
            key_ej1     <= 1'b0;
            key_ejall   <= 1'b0;
            if (pause_press || end_press || del_press) begin
                if (tap_2nd) begin
                    // the second tap: Pause or End, the cold start; Delete,
                    // every drive
                    if (tap_now == 2'd3) key_ejall <= 1'b1;
                    else                 key_hard  <= 1'b1;
                    tap_win <= 9'd0;
                end else begin
                    // the first: Pause a warm reset at once, Delete one drive
                    // (which: see sd_store's mount_drv below), End nothing
                    if (tap_now == 2'd1) key_reset <= 1'b1;
                    if (tap_now == 2'd3) key_ej1   <= 1'b1;
                    tap_win <= 9'd500;            // 0.5 s of btn_tick
                    tap_key <= tap_now;
                end
            end else if ((tap_win != 9'd0) && btn_tick)
                tap_win <= tap_win - 9'd1;
        end
    end

    // (the one millisecond tick that times every button is above, with Pause)
    wire btn_arm;
    button_arm_tick barm (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm));

    button_debounce btn1 (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(btn_s1_n & btn2_s1_n),
                          .level(s1_level), .press(s1_press));
    button_debounce btn2 (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(btn_s2_n & btn2_s2_n),
                          .level(s2_level), .press(s2_press));

    // --- blind display-mode recovery ----------------------------------------
    // S2 held for 1.5 s steps to the next of the four display modes -- HDMI
    // 480p, HDMI 576p, PC MONITOR (DVI) 480p, PC MONITOR 576p -- as the CoCo
    // Nano board's DISPLAY button does with one press; S1 held for 1.5 s
    // switches the video standard alone, 480p NTSC / 576p PAL.  Each is saved.
    //
    // This exists because the menu cannot help in the one situation where the
    // output mode most needs changing.  The setting is reachable by eye and by
    // keyboard, and neither is any use to someone looking at a display that
    // shows nothing at all -- which is exactly when it has to be changed.
    //
    // So that a hold is ONLY a hold, the buttons' menu actions (S2 open and
    // select, S1 next) happen as a button is let go, and only if it was let
    // go before 1.5 s (s2_tap, s1_tap: buttons.v's button_tap).  They used to
    // happen as it went down, and with the menu left on the DISPLAY row by
    // one hold, the next hold's press switched the mode and the hold switched
    // it straight back.
    wire s1_tap, s2_tap, vid_cycle, std_cycle;
    button_tap tap1 (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .level(s1_level), .tap(s1_tap), .hold(std_cycle));
    button_tap tap2 (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .level(s2_level), .tap(s2_tap), .hold(vid_cycle));

    wire        menu_open;
    wire [2:0]  menu_level;
    wire [7:0]  menu_sel;
    wire [7:0]  menu_fbase, menu_ffiles, menu_rows;
    wire [7:0]  menu_first;
    wire [2:0]  menu_msg;
    wire [10:0] menu_name_addr;
    wire [7:0]  menu_name_char;
    wire [7:0]  n_total, b_disk, b_tape, b_rom, b_prn;
    // The menu's print viewer (menu.v, sd_store.v, menu_overlay.v)
    wire        view_on, view_req, view_ready, view_more;
    wire [7:0]  view_page;
    wire [8:0]  view_start;
    wire [9:0]  view_len, view_end;
    // Subfolders: which entries are folders, the open path, and the actions.
    wire [127:0] cat_dir_bits;
    wire [1:0]  fold_cat, fold_depth, act_cat;
    wire [3:0]  drv_listed;
    wire        act_cd, act_cdup, act_cdhome, cd_busy, dsk_listed, tape_listed;
    // Renaming from the menu.
    wire [5:0]  br_key_pos;
    wire        br_key_stb, act_ren, ren_edit, ren_ok, ren_err, ren_why, ren_fail;
    wire [47:0] ren_keys;
    wire [3:0]  ren_pos;
    wire [3:0]  sd_status;
    wire [3:0]  sd_err;

    // Machine configuration, held by the menu and saved to the card.
    //   [1:0] artifact colour   [2] 16:9   [3] MC6847T1
    //   [4]   PAL               [5] modern keyboard layout
    wire [15:0] settings;
    wire [1:0]  art_mode  = settings[1:0];
    wire        aspect16  = settings[2];
    wire        vdg_t1    = settings[3];
    wire        pal_mode  = settings[4];

    // HDMI TV or PC MONITOR (DVI): the saved setting (bit 13), changed from
    // the menu, the S2 hold or the DISPLAY button.
    wire vid_btn_press;
    button_debounce btnvid (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(btn_vid_n),
                            .level(), .press(vid_btn_press));
    wire        pc_mon = settings[13];
    wire [15:0] settings_shown = settings;
    wire [15:0] set_loaded;
    wire        set_valid, set_save, cfg_present;

    // -----------------------------------------------------------------------
    // Video timing
    // -----------------------------------------------------------------------
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire       de, hsync_n, vsync_n;

    video_timing vt (
        .clk(pclk), .rst_n(rst_n), .pal(pal_mode),
        .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_total(v_total), .v_active(v_active),
        .de(de), .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start()
    );

    // The VDG's pixel pipeline is 3 clocks deep, so the sync and data-enable
    // signals have to be delayed by the same amount to stay aligned with it.
    //
    // Equal depth here is necessary but not sufficient: it preserves whatever
    // relative lag the signals already have.  hsync_n and vsync_n used to be
    // registered inside video_timing while de was combinational, so they
    // reached hdmi_tx one pixel behind cx and de -- see the note there.
    localparam VDG_LATENCY = 3;
    reg [VDG_LATENCY-1:0] de_pipe, hs_pipe, vs_pipe;
    // HDMI data islands are placed by raster position, so cx/cy have to travel
    // down the same pipeline as the pixels they sit between.
    reg [9:0] cx_pipe [0:VDG_LATENCY-1];
    reg [9:0] cy_pipe [0:VDG_LATENCY-1];
    integer   vp;
    // On a PC MONITOR (settings[13]) only the middle 640 of the 720 pixels are
    // sent: the display is told 640x480, the one mode HDMI obliges every sink
    // to take, where plenty of monitors turn 720x480 away as a television
    // mode.  At 27 MHz with the same 858-clock line that is 31.47 kHz by
    // 59.94 Hz, VGA's own rates.  Nothing is redrawn -- the 40 pixels cut from
    // each side are border, the CoCo's picture is 104..615 and the menu
    // 120..599 -- and the VDG still sees the whole line.
    wire de_tx = de && !(pc_mon && (hcount < 10'd40 || hcount >= 10'd680));
    always @(posedge pclk) begin
        de_pipe <= {de_pipe[VDG_LATENCY-2:0], de_tx};
        hs_pipe <= {hs_pipe[VDG_LATENCY-2:0], hsync_n};
        vs_pipe <= {vs_pipe[VDG_LATENCY-2:0], vsync_n};
        cx_pipe[0] <= hcount;
        cy_pipe[0] <= vcount;
        for (vp = 1; vp < VDG_LATENCY; vp = vp + 1) begin
            cx_pipe[vp] <= cx_pipe[vp-1];
            cy_pipe[vp] <= cy_pipe[vp-1];
        end
    end

    // HDMI data islands are always on.
    //
    // This used to be a "hold S1 at reset to fall back to DVI" escape hatch,
    // built out of two registers that relied on declaration initialisers with
    // no reset. If the tools brought audio_lock up as 1 and audio_en as 0, the
    // latch never fired and audio was disabled permanently -- which is exactly
    // what the diagnostic showed: 801 audio samples per frame being generated,
    // and zero packets leaving. The safety net was the fault.
    //
    // Video is unaffected by data islands anyway, so the hatch protected
    // against nothing. If a DVI-only mode is ever wanted it belongs in the
    // menu, where it gets a proper reset.
    //
    // It is now in the menu, with a proper reset. Bit 13 SET sends plain DVI:
    // no data islands, no info frames, no audio. Some sinks that will not lock
    // to an HDMI stream will lock to DVI, and since the picture does not
    // depend on data islands at all, this costs nothing but the sound. 0 is
    // HDMI, so a settings word saved before this existed is unchanged.
    //
    // The menu calls it PC MONITOR, because that is what it is for: a
    // computer monitor with no speakers, the sound on the headphone jack.
    // DVI carries no aspect flag, and a monitor fills its 16:9 panel with
    // whatever it is sent, so in this mode ASPECT stops being a flag and does
    // the job itself -- 4:3 draws the picture pillarboxed (mc6847's `narrow`),
    // so the stretch comes out the shape of a television; 16:9 fills the
    // screen, as before.  The monitor is also sent 640 pixels, not 720: see
    // de_tx.
`ifdef MONITOR720
    // Monitor edition: always DVI at 720p, scaled in dvi720.v, so the VDG
    // draws its normal width whatever DISPLAY says.
    wire vdg_narrow = 1'b0;
`else
    wire audio_en   = ~pc_mon;
    wire vdg_narrow = pc_mon & ~aspect16;
`endif

    // -----------------------------------------------------------------------
    // 6809
    // -----------------------------------------------------------------------
    wire [15:0] cpu_addr;
    wire [7:0]  cpu_dout;
    reg  [7:0]  cpu_din;
    wire        cpu_rnw;
    // The CPU runs on pclk and acts on sam's strobes, so E and Q are only
    // timing references now, not clocks (cpu6809e.v).
    wire        cpu_e, cpu_q;
    wire        e_falling, q_falling;
    wire        irq_n, firq_n;
    wire        cpu_lic;

    cpu6809e cpu (
        .clk(pclk), .e_fall(e_falling), .q_fall(q_falling),
        .D(cpu_din), .DOut(cpu_dout), .ADDR(cpu_addr), .RnW(cpu_rnw),
        .nIRQ(irq_n), .nFIRQ(firq_n), .nNMI(~fdc_nmi),
        // HALT holds the CPU while a sector read waits on the card, if $FF40
        // asks for it -- NitrOS-9's floppy drivers need that; see fdc1793.v.
        .nHALT(~fdc_halt), .nRESET(coco_rst_n),
        .LIC(cpu_lic)
    );

    // -----------------------------------------------------------------------
    // SAM
    // -----------------------------------------------------------------------
    wire sel_ram, sel_rom, sel_cart, sel_pia0, sel_pia1, sel_cts, sel_sam, sel_vector;
    wire [15:0] vdg_base;
    wire [2:0]  sam_v;
    wire        map_type;

    // E is locked to the VDG line: see sam.v and mc6847.v's CSS capture
    wire       vdg_line_start;
    wire [5:0] vdg_line_cyc;

    // --- boot turbo (2026-10-01) ----------------------------------------------
    // From power-up to OK takes Color BASIC 1.3 s, and 95% of it is ONE loop:
    // the memory-size test at $A084-$A091, which writes, complements and
    // compares every byte of RAM at 0.89 MHz (measured with sim/coco_tb.py
    // on the real ROMs -- a real CoCo 2 spends the same second there).  So
    // the machine runs at double speed, the SAM's own R1 rate that SETTINGS
    // SPEED POKE already uses, from the moment the CPU leaves reset until
    // Color BASIC's own start-up is over:
    //   * the first instruction fetched outside $A000-$BFFF -- Extended
    //     BASIC's set-up at $8002, a disk ROM's warm start at $C0E7, a
    //     cartridge's code -- or
    //   * the first read of PIA0 port A ($FF00 and its mirrors), the keyboard
    //     and joystick comparator, which on a machine with only Color BASIC is
    //     the prompt itself, or
    //   * three seconds, whatever happens.
    // Everything a program could time -- tape, sound, a cartridge, Extended
    // and Disk BASIC's own set-up -- runs at the normal rate.  Saves about
    // 0.6 s, a little under half the boot.
    //
    // An opcode fetch is the cycle after one the core marks LIC.  The reset
    // sequence ends with the vector fetch from $FFFE, which that test also
    // catches -- so outside fetches only count once the CPU has fetched an
    // instruction inside Color BASIC (bt_in), and $FF00-$FFFF never does:
    // it is vectors and I/O.  Without that the turbo ended at the very first
    // instruction (seen in simulation, 2026-10-01).
    reg        bt_on, bt_lic_d, bt_in;
    reg [26:0] bt_cnt;
    wire       bt_basic = (cpu_addr[15:13] == 3'b101);           // $A000-$BFFF
    wire       bt_ffxx  = (cpu_addr[15:8] == 8'hFF);
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            bt_on <= 1'b1; bt_lic_d <= 1'b0; bt_in <= 1'b0; bt_cnt <= 27'd0;
        end else if (!coco_rst_n) begin
            bt_on <= 1'b1; bt_lic_d <= 1'b0; bt_in <= 1'b0; bt_cnt <= 27'd0;
        end else if (bt_on) begin
            bt_cnt <= bt_cnt + 27'd1;
            if (bt_cnt == 27'd81_000_000) bt_on <= 1'b0;          // 3 s at 27 MHz
            if (e_falling) begin
                bt_lic_d <= cpu_lic;
                if (bt_lic_d && bt_basic) bt_in <= 1'b1;
                if (bt_lic_d && bt_in && !bt_basic && !bt_ffxx) bt_on <= 1'b0;
                if (sel_pia0 && cpu_rnw && (cpu_addr[1:0] == 2'b00)) bt_on <= 1'b0;
            end
        end
    end

    sam sam_inst (
        .clk(pclk), .rst_n(rst_n), .coco_rst_n(coco_rst_n),
        .cpu_addr(cpu_addr), .cpu_rnw(cpu_rnw), .cpu_vma(1'b1),
        .cpu_e(cpu_e), .cpu_q(cpu_q), .e_falling(e_falling), .q_falling(q_falling),
        .line_start(vdg_line_start), .pal(pal_mode), .line_cyc(vdg_line_cyc),
        // The boot turbo above (R1), except while the cassette motor runs:
        // Colour BASIC times tape bits with CPU loops, so CLOAD and CSAVE
        // fail at double speed.  (SETTINGS > SPEED POKE also drove this
        // until it was removed on 2026-11-30; a program can still POKE the
        // rate itself.)
        .force_rate({bt_on, 1'b0} & {2{~(pia1_cra[5] & pia1_ca2)}}),
        .sel_ram(sel_ram), .sel_rom(sel_rom), .sel_cart(sel_cart),
        .sel_pia0(sel_pia0), .sel_pia1(sel_pia1), .sel_cts(sel_cts),
        .sel_sam(sel_sam), .sel_vector(sel_vector),
        .vdg_base(vdg_base), .sam_v(sam_v), .map_type(map_type)
    );

    // -----------------------------------------------------------------------
    // Memory
    // -----------------------------------------------------------------------
    wire [15:0] vram_addr;
    wire [7:0]  vram_data;
    wire [7:0]  ram_dout;

    // Port A is shared: the cartridge loader takes it while a load is in
    // progress, and the 6809 is held in reset for the duration.
    wire [15:0] ldr_addr;
    wire [7:0]  ldr_data;
    wire        ldr_we;

    // The one write port into main RAM, named so it can be watched as well as
    // used.  The loader owns it while the CoCo is held in reset; the CPU owns
    // it otherwise.
    // In map type 0 the CPU's RAM window is $0000-$7FFF and the SAM's P1 bit
    // picks which 32K half of the array it lands on; in map type 1 all 64K is
    // addressed linearly and P1 is don't-care.  The loader always writes flat,
    // so it bypasses the paging -- a cartridge image is placed by absolute
    // address, not through whatever page the machine happens to be in.
    //
    // The loader's write lands ONE CLOCK after it asks for it.  A RAM write
    // hands each block back the ninth bit it is outputting -- the cartridge
    // store, see coco_ram64k -- and that is the ninth bit at the write's own
    // address only once the address has been presented for a clock.  sd_store
    // raises wr_en and a new wr_addr together, so the address goes out now and
    // the write follows; wr_addr and wr_data hold between writes, which are
    // never on consecutive clocks.  Port A stays the loader's for that extra
    // clock even when `busy` has already dropped.
    //
    // A disk mount ends with one write, clearing $0982, while the CoCo keeps
    // RUNNING (busy_wronly).  Port A must not go to the loader for the whole
    // of `busy` then: the 6809 owns it, and a read or write of its landing in
    // those clocks was lost (until 20260930).  So in that case the loader owns
    // the port only for its write's two clocks -- the address clock (ldr_we)
    // and the write clock (ldr_we_d) -- and sd_store times the write to start
    // right after E falls (wr_slot), when the 6809 has just finished a bus
    // cycle and is a dozen clocks or more from its next one.
    reg        ldr_we_d;
    always @(posedge pclk) ldr_we_d <= ldr_we;
    wire        ldr_owns   = (cart_busy && !cart_busy_wronly) || ldr_we || ldr_we_d;
    // $C000-$DFFF from the loader is the cartridge store; everything else it
    // writes -- $E000-$FFFF of a 16 KB image, $0071, $0982 -- is RAM.
    wire        ldr_cart   = (ldr_addr[15:13] == 3'b110);
    wire [15:0] ram_a_addr = ldr_owns ? ldr_addr : cpu_addr;
    wire        ram_a_we   = ldr_owns ? (ldr_we_d && !ldr_cart)
                                      : (sel_ram && !cpu_rnw && e_falling);
    wire        ram_c_we   = ldr_owns && ldr_we_d && ldr_cart;
    wire [7:0]  ram_a_din  = ldr_owns ? ldr_data : cpu_dout;
    wire [7:0]  cart_dout;

    // A 16 KB image keeps its top half in RAM at $E000-$FEFF, as every image
    // did before the cartridge store existed; an 8 KB one -- any disk ROM --
    // is mirrored there, as the 2764 on a real cartridge is by the
    // undecoded A13.  So: which was the last image?  Its first byte clears
    // this and a byte at $E000 or above sets it.
    reg         cart_16k;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n)                                        cart_16k <= 1'b0;
        else if (ldr_we_d && ldr_addr == 16'hC000)         cart_16k <= 1'b0;
        else if (ldr_we_d && ldr_addr[15:13] == 3'b111)    cart_16k <= 1'b1;
    end

    wire [13:0] ldr_rom_addr;
    wire        ldr_rom_we;
    reg         cart_loaded;

    coco_ram64k ram (
        .clk(pclk),
        .a_addr(ram_a_addr),
        .a_we  (ram_a_we),
        .a_din (ram_a_din),
        .a_dout(ram_dout),
        .c_we  (ram_c_we),
        .c_dout(cart_dout),
        .b_addr(vram_addr), .b_dout(vram_data)
    );

    // Forgetting the cartridge is all it takes to get Color BASIC back: with
    // cart_loaded clear, sel_cart reads as open bus ($FF), so the ROM's "DK"
    // check at $C000 finds nothing and the CART interrupt stays deasserted.
    // The image is still in the cartridge store, but nothing can see it.
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n)                       cart_loaded <= 1'b0;
        else if (act_basic)               cart_loaded <= 1'b0;
        // HARD RESET is meant to be a reboot, and a reboot of this machine is a
        // machine with nothing plugged into it.  Clearing the cold-start flag
        // alone did the opposite: it is exactly the condition under which the
        // ROM looks at $C000 for "DK", so the cartridge that was loaded
        // autostarted again and there was no way back to BASIC except the
        // BASIC row.  Forget the image as well and the cold start finds an
        // empty slot, which is what a power cycle looks like.
        else if (act_hard || key_hard)    cart_loaded <= 1'b0;
        else if (cart_busy)               cart_loaded <= 1'b1;
        // A ROM that is not a disk ROM is not a cartridge: hold this clear and
        // the machine comes up on its built-in BASIC instead of autostarting
        // eight kilobytes of Extended BASIC as if it were a game cartridge.
        else if (rom_nocart)              cart_loaded <= 1'b0;
    end

    // The vector page is fetched from the top 16 bytes of the Color BASIC ROM
    // ($3FF0 in the combined image), in both SAM map types.
    wire [13:0] rom_addr = sel_vector ? {10'b11_1111_1111, cpu_addr[3:0]}
                                      : cpu_addr[13:0];
    wire [7:0]  rom_dout;

    // The loader can replace the whole image with a 16 KB operating system
    // out of /ROMS; the 6809 still has no write path here.
    coco_rom_basic rom (
        .clk(pclk), .addr(rom_addr), .dout(rom_dout),
        .wr_addr(ldr_rom_addr), .wr_data(ldr_data), .we(ldr_rom_we)
    );

    // -----------------------------------------------------------------------
    // PIA0 -- keyboard, joystick comparator, HS/FS interrupts
    // -----------------------------------------------------------------------
    wire [7:0] pia0_dout, pia0_pb_out, pia0_pb_ddr;
    wire       pia0_irq, pia0_ca2, pia0_cb2;
    wire [7:0] pia1_cra, pia1_crb;
    wire       vdg_hs_n, vdg_fs_n;

    // Keyboard matrix: 7 rows x 8 columns, all active low.  A row reads low
    // when a pressed key sits on a column PIA0 is currently driving low.  The
    // keys come from a USB keyboard, relayed by the Pico over the serial link
    // and turned back into matrix positions here.
    wire [55:0] br_matrix;
    wire [7:0]  br_menu;
    wire [10:0] br_extra;
    wire        br_f5, br_prtsc;
    wire        au_busy;              // F4's typing has the keyboard (fuji_off.v)
    wire        br_ok;
    wire [6:0]  tape_idx;             // the tape on the deck, for the menu's star

    wire [5:0] pad_ax0, pad_ax1, pad_ax2, pad_ax3;
    wire       pad_btn_r, pad_btn_l, pad_ok;
    wire       pad_b1_r, pad_b1_l, pad_b2_r, pad_b2_l, pad2_ok;

    kbd_bridge bridge (
        .clk(pclk), .rst_n(rst_n), .rx(kbd_serial),
        .matrix(br_matrix), .menu_keys(br_menu), .extra_keys(br_extra),
        .link_ok(br_ok),
        .pad_ax0(pad_ax0), .pad_ax1(pad_ax1),
        .pad_ax2(pad_ax2), .pad_ax3(pad_ax3),
        .key_pos(br_key_pos), .key_pos_stb(br_key_stb),
        .pad_btn_right(pad_btn_r), .pad_btn_left(pad_btn_l), .pad_ok(pad_ok),
        .pad_b1_right(pad_b1_r), .pad_b1_left(pad_b1_l),
        .pad_b2_right(pad_b2_r), .pad_b2_left(pad_b2_l), .pad2_ok(pad2_ok),
        .key_pause(kbd_pause), .key_end(kbd_end), .key_del(kbd_del), .key_f5(br_f5), .key_prtsc(br_prtsc)
    );

    // While the menu is up, typing must not reach the CoCo: the arrow keys,
    // ENTER and BREAK are all real CoCo keys, and the menu is borrowing them.
    wire [55:0] br_active = (menu_open || au_busy) ? 56'd0 : br_matrix;



    wire [7:0] cols_hi = pia0_pb_out | ~pia0_pb_ddr;   // high = not driven low
    wire [6:0] br_rows;
    genvar br;
    generate
        for (br = 0; br < 7; br = br + 1) begin : g_brrow
            assign br_rows[br] = ~|(br_active[br*8 +: 8] & ~cols_hi);
        end
    endgenerate

    // F4's typing, one key at a time, pressed into the rows as the keyboard
    // would.  See fuji_off.v.
    wire       au_inj;
    wire [5:0] au_inj_pos;
    wire       au_key = au_inj && !cols_hi[au_inj_pos[2:0]];
    wire [6:0] kb_rows = br_rows & ~({7{au_key}} & (7'd1 << au_inj_pos[5:3]));

    // The bridge reports menu keys as levels; the menu wants press events.
    reg  [7:0] br_menu_d;
    always @(posedge pclk) br_menu_d <= br_menu;
    wire [7:0] br_menu_press = br_menu & ~br_menu_d;

    // The volume keys are levels too, and repeat is deliberately NOT wired:
    // one step per press, so a held key cannot run the level to an end while
    // the indicator is still fading in.
    reg  [10:0] br_extra_d;
    always @(posedge pclk) br_extra_d <= br_extra;
    reg  br_f5_d;
    always @(posedge pclk) br_f5_d <= br_f5;
    reg  br_prtsc_d;
    always @(posedge pclk) br_prtsc_d <= br_prtsc;
    wire [10:0] br_extra_press = br_extra & ~br_extra_d;

    wire [6:0]  vol_mul;
    wire        vol_on;
    wire [23:0] vol_rgb;

    // Joysticks.  Real 6-pin DIN 45322 sticks read through an external MCP3008
    // -- 26-3008 and either Deluxe Joystick alike, they are all two 100K pots
    // and a switch; with no ADC fitted MISO's pull-up makes the null bit read
    // as 1, adc_valid
    // never rises, and every axis reads centred -- which is what an empty
    // joystick port does anyway.
    wire       joy_cmp;
    wire       joy_fire_right_n, joy_fire_left_n;
    wire       adc_valid;
    wire [6:0] adc_ax0, adc_ax1, adc_ax2, adc_ax3;
    wire       adc_btn_r_n, adc_btn_l_n;

    joystick_adc jadc (
        .clk(pclk), .rst_n(rst_n),
        .adc_cs_n(adc_cs_n), .adc_sclk(adc_sclk),
        .adc_mosi(adc_mosi), .adc_miso(adc_miso),
        .btn_right_pin_n(joy_btn_right_n), .btn_left_pin_n(joy_btn_left_n),
        .ax0(adc_ax0), .ax1(adc_ax1), .ax2(adc_ax2), .ax3(adc_ax3),
        .valid(adc_valid),
        .btn_right_n(adc_btn_r_n), .btn_left_n(adc_btn_l_n)
    );

    // Two possible sources, and they arrive in the same shape -- six bits per
    // axis and two active-low buttons -- so the choice is a mux rather than
    // two paths through the joystick model.  Real sticks win when the ADC is
    // actually fitted; otherwise a USB gamepad relayed by the Pi, which needs
    // no extra hardware at all; otherwise centred, which is what an empty
    // joystick port reads as.
    wire       src_ok  = adc_valid || pad_ok;
    // The bridge sends six bits per gamepad axis, which is the range JOYSTK
    // reports; the comparator wants seven (see coco_joystick.v).  Doubling is
    // the right map except at the very top, where 63 must become 127 and not
    // 126 -- otherwise a gamepad held hard right lands one code short, which
    // is the whole fault the seventh bit exists to fix.
    function [6:0] pad7;
        input [5:0] v;
        begin pad7 = (v == 6'd63) ? 7'd127 : {v, 1'b0}; end
    endfunction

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
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n)        begin pad_p0 <= 1'b0; pad_p1 <= 1'b0; end
        else if (!pad_ok) begin pad_p0 <= 1'b0; pad_p1 <= 1'b0; end
        else begin
            if (pad_moved(pad_ax0) || pad_moved(pad_ax1)) pad_p0 <= 1'b1;
            if (pad_moved(pad_ax2) || pad_moved(pad_ax3)) pad_p1 <= 1'b1;
        end
    end

    wire [6:0] src_ax0 = (adc_valid && !pad_p0) ? adc_ax0 : pad7(pad_ax0);
    wire [6:0] src_ax1 = (adc_valid && !pad_p0) ? adc_ax1 : pad7(pad_ax1);
    // Both ports are always read.  There was a JOYSTICK PORTS WIRED setting
    // (bit 7) for a board with one socket fitted, because an MCP3008 channel
    // with no pot on it sits near zero rather than centred; every board has
    // both sockets, so it was removed on 2026-09-29.
    wire [6:0] src_ax2 = (adc_valid && !pad_p1) ? adc_ax2 : pad7(pad_ax2);
    wire [6:0] src_ax3 = (adc_valid && !pad_p1) ? adc_ax3 : pad7(pad_ax3);
    // Fire buttons are parallel contacts, not a choice of source: the pins are
    // always live, and a gamepad button simply pulls the same line low.
    // Selecting on adc_valid here had the same fault as in coco_joystick --
    // a held button reading released for as long as the ADC was unhappy.
    // Button 1 and button 2, as the CoCo 3 Nano splits them: a bridge that
    // sends both gives the pad's second button to fire 2 (below); one that
    // does not gives fire 1 for any of them.
    wire       src_br_n = adc_btn_r_n & ~(pad_ok & (pad2_ok ? pad_b1_r : pad_btn_r));
    wire       src_bl_n = adc_btn_l_n & ~(pad_ok & (pad2_ok ? pad_b1_l : pad_btn_l));

    coco_joystick joy (
        .clk(pclk), .rst_n(coco_rst_n),
        .pia1_pa_out(pia1_pa_out),
        .sel_a(pia0_ca2), .sel_b(pia0_cb2),
        .adc_valid(src_ok),
        .adc_ax0(src_ax0), .adc_ax1(src_ax1),
        .adc_ax2(src_ax2), .adc_ax3(src_ax3),
        .adc_btn_right_n(src_br_n), .adc_btn_left_n(src_bl_n),
        .comparator(joy_cmp),
        .btn_right_n(joy_fire_right_n), .btn_left_n(joy_fire_left_n)
    );

    // Fire 2 (the sockets' pin 6): synchronised and debounced like the
    // panel buttons.  A one-button stick leaves the pin at its pull-up.
    // Like every button here (buttons.v), each counts only once its pin has
    // rested released for 100 ms: a pin 6 stuck low would otherwise hold a
    // keyboard row and BASIC would read no key at all.
    wire fire2_r, fire2_l;
    button_debounce f2r (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(joy_btn2_right_n),
                         .level(fire2_r), .press());
    button_debounce f2l (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(joy_btn2_left_n),
                         .level(fire2_l), .press());

    // PA7 is the joystick comparator.  The two fire buttons sit in parallel
    // with keyboard rows 0 and 1, exactly as they do on real hardware -- which
    // is why a joystick button can register as a keypress on a CoCo.  The
    // second buttons are on rows 2 and 3, where a CoCo 3 puts them: right
    // PA2, left PA3.  BASIC's keyboard scan already skips a row held low with
    // no column driven, as it does for fire 1, so they do not type.
    // A gamepad's second button presses fire 2 too: parallel contacts.
    wire       b2_r     = fire2_r | (pad_ok & pad2_ok & pad_b2_r);
    wire       b2_l     = fire2_l | (pad_ok & pad2_ok & pad_b2_l);
    wire [7:0] pia0_pa_in = {joy_cmp, kb_rows[6:4],
                             kb_rows[3] & ~b2_l,
                             kb_rows[2] & ~b2_r,
                             kb_rows[1] & joy_fire_left_n,
                             kb_rows[0] & joy_fire_right_n};

    pia6821 pia0 (
        .clk(pclk), .rst_n(coco_rst_n),
        .cs(sel_pia0), .rs(cpu_addr[1:0]), .rnw(cpu_rnw),
        .din(cpu_dout), .dout(pia0_dout), .e_falling(e_falling),
        .pa_in(pia0_pa_in), .pa_out(), .pa_ddr(),
        .ca1_in(vdg_hs_n), .ca2_out(pia0_ca2),
        .pb_in(8'hFF), .pb_out(pia0_pb_out), .pb_ddr(pia0_pb_ddr),
        .cb1_in(vdg_fs_n), .cb2_out(pia0_cb2),
        .irq(pia0_irq), .dbg_cra(), .dbg_crb()
    );

    // -----------------------------------------------------------------------
    // PIA1 -- DAC, cassette, VDG mode control
    //
    //   PA0     cassette data in        PA2-PA7  6-bit DAC
    //   CA2     cassette motor          CB2      sound enable
    //   PA1     serial out (printer)    PB0      printer BUSY
    //   (FujiNet edition: PA1 also goes out on pin 71, and PB0 is pin 72,
    //   the serial in, in place of the printer's BUSY)
    //   PB1     single-bit sound        PB2      RAM size (1 = 64K)
    //   PB3     CSS                     PB4-PB6  GM0-GM2      PB7  A/G
    // -----------------------------------------------------------------------
    wire [7:0] pia1_dout, pia1_pa_out, pia1_pb_out, pia1_pa_ddr, pia1_pb_ddr;
    wire       pia1_irq, pia1_ca2, pia1_cb2;
    wire [7:0] prn_byte;               // the virtual printer, below
    wire       prn_stb, prn_busy;
    wire       pia1_pb0;               // the printer's BUSY, or FujiNet's serial in

`ifdef FUJINET
    // FujiNet on the bit-banger (docs/fujinet.md).  The ESP32 speaks
    // DriveWire to the CoCo's own serial routines, which drive PA1 and poll
    // PB0 bit by bit, so all the port needs is the two lines: PA1 out as it
    // is written, idling at mark while PA1 is not an output, and the
    // ESP32's TX into PB0 through two flops, since it comes from the ESP32's
    // own clock.  Both pins are INVERTED: low for mark, high for space.
    // FujiNet's DevKitC build runs DriveWire on the ESP32's UART 2 (only the
    // Centipede board sets UART 1), and on UART 2 it inverts both lines, the
    // sense a real CoCo's bit-banger has at its DIN socket.  Sent the PIA's
    // own levels, the ESP32 saw a permanent break and never a byte.  Inside
    // the CoCo PA1 = 1 and PB0 = 1 are still mark, so the inversion is here,
    // at the pins.  The .cst gives pin 72 a pull-down, so with no ESP32
    // plugged in PB0 reads idle (mark).
    reg  [1:0] fuji_rx_s = 2'b00;
    always @(posedge pclk) fuji_rx_s <= {fuji_rx_s[0], fuji_rx};
    assign pia1_pb0 = ~fuji_rx_s[1];
    assign fuji_tx  = ~(pia1_pa_out[1] | ~pia1_pa_ddr[1]);
`else
    assign pia1_pb0 = prn_busy;
`endif

    pia6821 pia1 (
        .clk(pclk), .rst_n(coco_rst_n),
        .cs(sel_pia1), .rs(cpu_addr[1:0]), .rnw(cpu_rnw),
        .din(cpu_dout), .dout(pia1_dout), .e_falling(e_falling),
        .pa_in({7'd0, cas_in}), .pa_out(pia1_pa_out), .pa_ddr(pia1_pa_ddr),
        .ca1_in(1'b1), .ca2_out(pia1_ca2),
        .pb_in({5'b00000, 1'b1, 1'b0, pia1_pb0}), .pb_out(pia1_pb_out), .pb_ddr(pia1_pb_ddr),
        // CB1 is the cartridge slot's CART line -- see the autostart block
        // above for why this is a single edge rather than the Q clock.
        // Not for a disk ROM.  A real disk controller cartridge does not drive
        // CART at all -- it uses NMI and HALT -- and a DOS autostarts from the
        // "DK" signature on the cold path, so it never needed the interrupt.
        // Asserting it anyway leaves PIA1's CB1 flag latched with nothing to
        // clear it, which is harmless only while FIRQ stays masked.  RS-DOS
        // unmasks it with ANDCC #$AF at the end of every disk operation -- at
        // $D88B when a transfer ends and at $D863 when one is abandoned -- and
        // the stuck flag then fires FIRQ, which on a CoCo means cartridge
        // autostart: $C000, BRA $C00C, and a cold start on top of a running
        // machine.  That is the first-DIR fault, and it needs no disk in the
        // drive, because the abandoned path unmasks FIRQ just the same.
        //
        // The guard used to be `!decb_loaded`, which is set by matching the
        // literal banner "DISK EXTENDED" in the image.  Any other DOS -- or a
        // patched or renamed Disk BASIC -- fails that match, keeps the
        // cartridge interrupt, and breaks on its first disk operation.  So the
        // test is the DK signature in the image's first two bytes instead,
        // which is what Color BASIC itself uses and is true of every DOS
        // regardless of what it prints.
        .cb1_in((cart_loaded && !(decb_loaded || dk_sig)) ? cart_irq : 1'b1),
        .cb2_out(pia1_cb2),
        .irq(pia1_irq), .dbg_cra(pia1_cra), .dbg_crb(pia1_crb)
    );

    assign irq_n  = ~pia0_irq;
    assign firq_n = ~pia1_irq;

    // -----------------------------------------------------------------------
    // Cartridge autostart interrupt
    //
    // The slot's CART line drives PIA1 CB1, and Color BASIC programs CRB to
    // $37 at $A014 -- CB1 enabled, RISING edge -- then unmasks FIRQ at $80B0,
    // whose handler does CLR $71 / JMP $C000.
    //
    // One edge is all that is needed.  Driving CART from the Q clock, as a
    // real Program Pak does, means it toggles at 0.9 MHz forever; the 6809
    // masks FIRQ while servicing one, but as soon as a game re-enables it the
    // machine is buried in interrupts.  Whether that corrupts the game depends
    // on what it was doing, which is why loading a second cartridge worked
    // only sometimes.
    //
    // So: hold CART low through reset, then raise it once, about 2.4 ms later
    // -- comfortably after $A014 has selected rising-edge sensitivity, and
    // harmless if it lands after $80B0 since the FIRQ is then taken at once.
    reg [15:0] cart_irq_cnt;
    reg        cart_irq;

    always @(posedge pclk) begin
        if (!coco_rst_n) begin
            cart_irq_cnt <= 16'd0;
            cart_irq     <= 1'b0;
        end else if (!(&cart_irq_cnt)) begin
            cart_irq_cnt <= cart_irq_cnt + 16'd1;
        end else begin
            cart_irq     <= 1'b1;
        end
    end

    // -----------------------------------------------------------------------
    // Disk controller
    //
    // Disk Extended Color BASIC is a cartridge ROM: 8 KB at $C000-$DFFF with
    // the "DK" signature, so it loads through exactly the same path as a .CCC
    // and needs no separate ROM space.  What it does need is the WD1793 the
    // disk controller cartridge would have carried, at $FF40-$FF4B.
    // -----------------------------------------------------------------------
    wire [7:0] fdc_dout;
    wire       fdc_halt, fdc_nmi;
    wire       fdc_sec_req;
    wire [7:0] fdc_sec_track, fdc_sec_sector;
    wire [1:0] fdc_sec_drive;
    wire [7:0] fdc_buf_addr;

    // Sectors come off the card on demand.  With no image mounted
    // media_present is low, the controller reports "not ready", and DECB turns
    // a DIR into a clean error instead of hanging -- which is exactly what a
    // drive with no disk in it should do.
    wire       dsk_mounted;
    wire [6:0] dsk_idx;
    wire [9:0]  dsk_secs;
    wire       fdc_sec_ack, fdc_sec_err;
    wire       fdc_secw_req, fdc_secw_ack, fdc_secw_err;
    wire       fdc_wbuf_we;
    wire [7:0] fdc_wbuf_addr, fdc_wbuf_data;
    wire [7:0] fdc_buf_data;

    wire       sel_xmem = sel_cts && (cpu_addr[4:2] == 3'b100);  // $FF50-$FF53

`ifdef BECKER
    // FujiNet Fast (docs/fujinet.md): a Becker port at $FF41-$FF42, on a UART
    // to the ESP32 on pins 71 and 72 (io/becker_uart.v).  The disk
    // controller decodes only $FF40 and $FF48-$FF4B, so the two addresses
    // are free, as they are on a real CoCo with a disk cartridge (they
    // mirror $FF40 there; nothing writes them).
    wire       sel_becker = sel_cts && (cpu_addr[4:0] == 5'h01 || cpu_addr[4:0] == 5'h02);
    wire [7:0] becker_dout;
    becker_uart becker (
        .clk(pclk), .rst_n(coco_rst_n),
        .sel(sel_becker), .a1(cpu_addr[1]), .rnw(cpu_rnw),
        .din(cpu_dout), .e_falling(e_falling), .dout(becker_dout),
        .rx_pin(fuji_rx), .tx_pin(fuji_tx)
    );
`else
    wire       sel_becker = 1'b0;
    wire [7:0] becker_dout = 8'hFF;
`endif

    fdc1793 fdc (
        .clk(pclk), .rst_n(coco_rst_n),
        .cs(sel_cts && !sel_xmem && !sel_becker), .addr(cpu_addr[4:0]), .rnw(cpu_rnw),
        .din(cpu_dout), .dout(fdc_dout), .e_falling(e_falling),
        .sec_req(fdc_sec_req), .sec_track(fdc_sec_track),
        .sec_sector(fdc_sec_sector), .sec_drive(fdc_sec_drive),
        .sec_ack(fdc_sec_ack), .sec_err(fdc_sec_err),
        .secw_req(fdc_secw_req), .secw_ack(fdc_secw_ack), .secw_err(fdc_secw_err),
        .wbuf_we(fdc_wbuf_we), .wbuf_addr(fdc_wbuf_addr), .wbuf_data(fdc_wbuf_data),
        // Any drive holding a disk, not dsk_mounted: that says only that the
        // CURRENT drive's map is loaded, and emptying the current drive
        // (Delete, or LEFT in DISKS) left it low, so every read -- of a drive
        // that still held a disk too -- failed here before sd_store, which
        // loads another drive's map on demand, ever saw it (owner's report,
        // 2026-11-30: drive 0 ejected, then DIR 1 found nothing).  A read of
        // an empty drive is refused by sd_store instead (sec_err).
        .media_present(|drv_have),
        .buf_addr(fdc_buf_addr), .buf_data(fdc_buf_data),
        .irq(), .drq(),
        .halt_req(fdc_halt), .nmi_req(fdc_nmi)
    );

    // -----------------------------------------------------------------------
    // Extended memory: 8 MB, the whole SDRAM, through a port at $FF50-$FF53
    // (mem/xmem.v).  It is carved out of the
    // cartridge I/O window above the disk controller's registers.
    // -----------------------------------------------------------------------
    wire [7:0]  xmem_dout, xmem_rdata, xmem_wdata;
    wire [22:0] xmem_addr;
    wire        xmem_we, xmem_req, xmem_ack;

    xmem_port xport (
        .clk(pclk), .rst_n(rst_n),
        .sel(sel_xmem), .a(cpu_addr[1:0]), .rnw(cpu_rnw), .din(cpu_dout),
        .e_falling(e_falling), .dout(xmem_dout),
        .ram_addr(xmem_addr), .ram_din(xmem_wdata), .ram_we(xmem_we),
        .req_tgl(xmem_req), .ack_tgl(xmem_ack), .ram_dout(xmem_rdata)
    );

    xmem_ram xram (
        .clk(sdram_clk_i), .clk_sdram(sdram_clk_ps), .rst_n(rst_n && sdram_lock),
        .addr(xmem_addr), .din(xmem_wdata), .we(xmem_we),
        .req_tgl(xmem_req), .ack_tgl(xmem_ack), .dout(xmem_rdata),
        .O_sdram_clk(O_sdram_clk),     .O_sdram_cke(O_sdram_cke),
        .O_sdram_cs_n(O_sdram_cs_n),   .O_sdram_cas_n(O_sdram_cas_n),
        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm),     .O_sdram_addr(O_sdram_addr),
        .O_sdram_ba(O_sdram_ba),       .IO_sdram_dq(IO_sdram_dq)
    );


    // -----------------------------------------------------------------------
    // VDG
    // -----------------------------------------------------------------------
    wire [23:0] rgb;
    wire [10:0] vdg_cg_addr, ovl_cg_addr;
    wire [7:0]  vdg_cg_data, ovl_cg_data;

    mc6847 vdg (
        .clk(pclk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_active(v_active), .de(de),
        .ag(pia1_pb_out[7]), .gm(pia1_pb_out[6:4]), .css(pia1_pb_out[3]),
        .artifact(art_mode), .t1(vdg_t1), .narrow(vdg_narrow),
        .vdg_base(vdg_base), .sam_v(sam_v),
        .vram_addr(vram_addr), .vram_data(vram_data),
        .cg_addr(vdg_cg_addr), .cg_data(vdg_cg_data),
        .e_falling(e_falling), .line_cyc(vdg_line_cyc),
        .line_start(vdg_line_start),
        .rgb(rgb), .hs_n(vdg_hs_n), .fs_n(vdg_fs_n)
    );

    coco_charrom charrom (
        .clk(pclk),
        .a_addr(vdg_cg_addr), .a_dout(vdg_cg_data),
        .b_addr(ovl_cg_addr), .b_dout(ovl_cg_data)
    );

    // The menu is composited over the finished picture instead of being fed
    // through the VDG, so it renders identically whatever mode the CoCo is in.
    wire        ovl_on;
    wire [23:0] ovl_rgb;

    // The tape stays where it is, like a cassette: no rewinding by itself.
    // A reset winds it back (a mount and the power-up do already).
    wire [31:0] tape_head, tape_seek_pos;
    wire        tape_moved, tape_seek, tape_home, tape_atend;
    wire        tape_rew = act_reset || act_basic || act_hard || key_reset || key_hard
                        || act_trew;

    menu_overlay overlay (
        .clk(pclk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount), .v_active(v_active),
        .active(menu_open), .level(menu_level), .sel(menu_sel),
        .folder_base(menu_fbase), .folder_files(menu_ffiles),
        .first_file(menu_first), .total_rows(menu_rows),
        .settings(settings_shown),
        .dir_bits(cat_dir_bits), .fold_cat(fold_cat), .fold_depth(fold_depth),
        .drv_listed(drv_listed), .tape_listed(tape_listed),
        .ren_edit(ren_edit), .ren_pos(ren_pos), .ren_keys(ren_keys),
        .ren_idx(act_idx), .ren_fail(ren_fail), .ren_why(ren_why),
        .drv_have(drv_have), .drv_idxs(drv_idxs), .act_drive(act_drive), .mk_stat(mk_stat), .new_num(new_num),
        .msg(menu_msg), .no_basic(menu_nobas),
        .cfg_present(cfg_present), .cfg_valid(set_valid),
        .view_on(view_on), .view_ready(view_ready), .view_start(view_start),
        .view_len(view_len), .view_end(view_end),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx), .tape_home(tape_home),
        .tape_atend(tape_atend),
        .name_addr(menu_name_addr), .name_char(menu_name_char),
        .cg_addr(ovl_cg_addr), .cg_data(ovl_cg_data),
        .ovl_on(ovl_on), .ovl_rgb(ovl_rgb)
    );

    // F9 mute, F10 down, F11 up.  Ten 3 dB steps in front of both outputs.
    vol_osd volume (
        .clk(pclk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount), .v_active(v_active),
        .key_mute(br_extra_press[0]),
        .key_down(br_extra_press[1]),
        .key_up  (br_extra_press[2]),
        .vol_mul(vol_mul), .level(), .muted(),
        .osd_on(vol_on), .osd_rgb(vol_rgb)
    );

    // The settings menu wins: it is modal, the volume indicator is transient.
    wire [23:0] rgb_out = ovl_on ? ovl_rgb : vol_on ? vol_rgb : rgb;

    wire        au_ready, au_go, boot_guard;
    wire [6:0]  au_idx;
    // No auto start since 2026-11-16 (autostart.v is not built, nothing is
    // typed).  What is left of it loads the FujiNet cartridge, /FUJI/FUJI2.CCC,
    // when F5 or F4 asks (act_fuji).
    wire act_fuji;
    assign au_go = act_fuji;
    wire f4_press = br_extra_press[6];
    wire f5_press = br_f5 && !br_f5_d;
    // F5 lets the cartridge start as it likes, which is into FujiNet's CONFIG;
    // F4 holds SHIFT through the start, to skip that, and types DRIVE OFF
    // (fuji_off.v).  f4_last: which of the two the menu is answering.
    reg  f4_last;
    always @(posedge pclk)
        if (f4_press)      f4_last <= 1'b1;
        else if (f5_press) f4_last <= 1'b0;
    fuji_off fuji_off_inst (
        .clk(pclk), .rst_n(rst_n), .tick(btn_tick), .coco_rst_n(coco_rst_n),
        .go(act_fuji && f4_last),
        .cancel(act_fuji || act_load || act_basic || act_hard || key_hard),
        .busy(au_busy), .key_on(au_inj), .key_pos(au_inj_pos)
    );

    // One SPI master, two sockets.  The idle socket is held deselected with
    // its clock low and MOSI high -- exactly as sd_spi leaves the bus between
    // bytes -- and its MISO is ignored, so an empty or floating socket cannot
    // spoil the other's reads.
    wire spi_clk, spi_mosi, spi_cs, sd_slot;
    assign sd_clk   = sd_slot ? 1'b0 : spi_clk;
    assign sd_mosi  = sd_slot ? 1'b1 : spi_mosi;
    assign sd_cs    = sd_slot ? 1'b1 : spi_cs;
    assign sd2_clk  = sd_slot ? spi_clk  : 1'b0;
    assign sd2_mosi = sd_slot ? spi_mosi : 1'b1;
    assign sd2_cs   = sd_slot ? spi_cs   : 1'b1;
    wire   spi_miso = sd_slot ? sd2_miso : sd_miso;

    sd_store store (
        .dk_sig(dk_sig),
        .clk(pclk), .rst_n(rst_n),
        .sd_clk(spi_clk), .sd_mosi(spi_mosi), .sd_miso(spi_miso), .sd_cs(spi_cs),
        .slot(sd_slot),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_prn(b_prn),
        .name_addr(menu_name_addr), .name_char(menu_name_char),
        .load_req(act_load || au_go),
        .mount_req(act_mount),
        .tape_req(act_tape),
        // Delete with the menu closed empties the drive the CoCo is using
        // (cur_drv: the one Disk BASIC last read, wrote or had mounted),
        // not the menu's DRIVE row, which nobody can see then.
        .mount_drv((key_ej1 && !menu_open) ? cur_drv : act_drive), .drv_have(drv_have), .drv_idxs(drv_idxs), .cur_drv(cur_drv),
        .mkdisk_req(act_mkdisk), .mk_stat(mk_stat), .new_num(new_num),
        .cd_req(act_cd), .cd_up(act_cdup), .cd_home(act_cdhome), .cd_cat(act_cat),
        .fold_cat(fold_cat), .fold_depth(fold_depth), .dir_bits(cat_dir_bits),
        .cd_busy(cd_busy), .drv_listed(drv_listed), .dsk_listed(dsk_listed),
        .tape_listed(tape_listed),
        .ren_req(act_ren), .ren_keys(ren_keys), .ren_ok(ren_ok),
        .ren_err(ren_err), .ren_why(ren_why),
        .eject_req(act_eject || key_ej1), .eject_all_req(key_ejall),
        .forget_req(act_basic), .hard_req(act_hard || key_hard),
        .act_idx(au_go ? au_idx : act_idx),
        .au_ready(au_ready), .au_idx(au_idx), .au_go(au_go),
        .busy(cart_busy), .busy_wronly(cart_busy_wronly), .wr_slot(e_falling),
        .wr_addr(ldr_addr), .wr_data(ldr_data), .wr_en(ldr_we),
        .rom_addr(ldr_rom_addr), .rom_we(ldr_rom_we),
        .decb_loaded(decb_loaded),
        .set_data(settings), .set_save(set_save),
        .set_loaded(set_loaded), .set_valid(set_valid),
        .set_present(cfg_present),
        .rom_nocart(rom_nocart),
        .bas_ok(bas_ok),
        .sec_req(fdc_sec_req), .sec_track(fdc_sec_track),
        .sec_sector(fdc_sec_sector), .sec_drive(fdc_sec_drive),
        .sec_ack(fdc_sec_ack), .sec_err(fdc_sec_err),
        .secw_req(fdc_secw_req), .secw_ack(fdc_secw_ack), .secw_err(fdc_secw_err),
        .rec_stb(rec_stb), .rec_byte(rec_byte), .rec_idle(rec_idle),
        .rec_armed(rec_armed), .rec_busy(rec_busy),
        .wbuf_we(fdc_wbuf_we), .wbuf_addr(fdc_wbuf_addr), .wbuf_data(fdc_wbuf_data),
        .dsk_mounted(dsk_mounted), .dsk_idx(dsk_idx), .dsk_secs(dsk_secs),
        .buf_addr(fdc_buf_addr), .buf_data(fdc_buf_data),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx), .tape_size(tape_size),
        .tape_need(tape_need), .tape_pos(tape_pos), .tape_ready(tape_ready),
        .tape_head(tape_head), .tape_moved(tape_moved),
        .tape_rew_req(tape_rew), .tape_end_req(act_tend), .tape_atend(tape_atend),
        .tape_seek(tape_seek), .tape_seek_pos(tape_seek_pos),
        .tape_addr(tape_addr),
        .prn_stb(prn_stb), .prn_byte(prn_byte), .prn_busy(prn_busy),
        .prn_look(menu_open && (menu_level == 3'd5)),   // the menu's PRINTS
        .view_req(view_req), .view_page(view_page), .view_ready(view_ready),
        .view_len(view_len), .view_more(view_more),
        .status(sd_status), .err(sd_err)
    );

    // -----------------------------------------------------------------------
    // Cassette
    //
    // Tape input is a single bit on PIA1 PA0, squared by a comparator on real
    // hardware; the motor relay is PIA1 CA2.  Colour BASIC reads by timing the
    // transitions, so this reproduces the timing rather than the audio.
    // -----------------------------------------------------------------------
    wire        tape_mounted, tape_need, tape_ready, cas_in;
    wire [31:0] tape_pos, tape_size;
    wire [7:0]  tape_addr;

    // What CSAVE is putting on the cassette output, decoded back into bytes
    // for sd_store to write to the tape file.
    wire [7:0]  rec_byte;
    wire        rec_stb, rec_idle, rec_armed, rec_busy;
    tape_record #(.CLK_HZ(27_000_000)) recorder (
        .clk(pclk), .rst_n(coco_rst_n),
        .dac(pia1_pa_out),
        .motor(pia1_cra[5] && pia1_ca2),
        .hold(rec_busy),
        .byte_out(rec_byte), .byte_stb(rec_stb), .synced(),
        .idle(rec_idle)
    );

    tape_player tape (
        .clk(pclk), .rst_n(rst_n),
        // The motor only counts as running when CA2 is actually being driven
        // as an output.  A 6821 leaves CA2 high-impedance in input mode and
        // this model reports that as a 1, which the player read as "motor on"
        // -- so the tape rolled from the moment it was mounted and was already
        // somewhere in the middle of the file by the time CLOAD started.  It
        // also has to be able to stop: Colour BASIC halts the motor between
        // the filename block and the data while it prints FOUND, and a tape
        // that keeps going through that loses sync for good.
        .motor(pia1_cra[5] && pia1_ca2), .mounted(tape_mounted),
        .cas_rd(e_falling &&  cpu_rnw && sel_pia1 && cpu_addr[1:0] == 2'b00 && pia1_cra[2]),
        .cas_wr(e_falling && !cpu_rnw && sel_pia1 && cpu_addr[1:0] == 2'b00 && pia1_cra[2]),
        .need_data(tape_need), .pos(tape_pos), .data_ready(tape_ready),
        .buf_addr(tape_addr), .buf_data(fdc_buf_data), .file_size(tape_size),
        .cas_in(cas_in), .at_end(),
        .seek(tape_seek), .seek_pos(tape_seek_pos),
        .head_up(tape_head), .moved(tape_moved), .home(tape_home)
    );

    // The virtual printer.  What BASIC sends to the serial printer comes back
    // here as bytes, and sd_store files each job on the card as
    // /PRINTS/PRINTnn.TXT -- see printer_rx.v and sd_store.v.
    // Not in the FujiNet edition (NO_PRINTER): there PA1 carries DriveWire,
    // which would otherwise be filed on the card as print jobs.  FujiNet has
    // a printer of its own.
`ifdef NO_PRINTER
    assign prn_stb  = 1'b0;
    assign prn_byte = 8'd0;
`else
    printer_rx printer (
        .clk(pclk), .rst_n(coco_rst_n),
        .pa_wr(e_falling && !cpu_rnw && sel_pia1 && cpu_addr[1:0] == 2'b00 && pia1_cra[2]),
        .pa1(cpu_dout[1]),
        .pb_rd(e_falling &&  cpu_rnw && sel_pia1 && cpu_addr[1:0] == 2'b10 && pia1_crb[2]),
        .byte_out(prn_byte), .byte_stb(prn_stb)
    );
`endif

    menu menu_inst (
        .clk(pclk), .rst_n(rst_n),
        .btn_menu_press(s2_tap), .btn_next_press(s1_tap),
        .vid_cycle(vid_cycle), .std_cycle(std_cycle), .vid_next(vid_btn_press),
        .key_menu (br_menu_press[0]),   // F12
        .key_up   (br_menu_press[1]),
        .key_down (br_menu_press[2]),
        .key_enter(br_menu_press[3]),
        .key_esc  (br_menu_press[4]),
        .key_carts(br_extra_press[3]),   // F1
        .key_disks(br_extra_press[4]),   // F2,  or Super
        .key_tapes(br_extra_press[5]),   // F3
        // Print Screen: PRINTS, which was F4 until 2027-01-01.  (Bit 7, Tab,
        // was SETTINGS in the natural layout, which is gone; Tab is the
        // right arrow now.)
        .key_prints(br_prtsc && !br_prtsc_d),
        .key_fuji(f5_press || f4_press), // F5, F4: /FUJI/FUJI2.CCC
        .fuji_ok(au_ready), .act_fuji(act_fuji),
        .key_rew  (br_menu_press[7]),    // F6: rewind the tape, any time
        .key_tend (br_extra_press[8]),   // F8: fast-forward it, any time
        .key_pgup (br_extra_press[9]),   // Page Up / Down: a page of the list
        .key_pgdn (br_extra_press[10]),
        .no_basic(menu_nobas),
        .key_right(br_menu_press[6]),    // Right: a disk into a drive, or the next one
        .key_left (br_menu_press[5]),    // Left: a disk out of its drive
        .key_pos(br_key_pos), .key_pos_stb(br_key_stb),
        .ren_ok(ren_ok), .ren_err(ren_err),
        .act_ren(act_ren), .ren_keys(ren_keys), .ren_edit(ren_edit),
        .ren_pos(ren_pos), .ren_fail(ren_fail),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_prn(b_prn),
        .drv_have(drv_have), .drv_idxs(drv_idxs), .drv_listed(drv_listed),
        .set_loaded(set_loaded), .set_valid(set_valid),
        .view_ready(view_ready), .view_len(view_len), .view_more(view_more),
        .view_end(view_end), .view_on(view_on), .view_req(view_req),
        .view_page(view_page), .view_start(view_start),
        .menu_open(menu_open), .level(menu_level), .sel(menu_sel),
        .folder_base(menu_fbase), .folder_files(menu_ffiles),
        .first_file(menu_first), .total_rows(menu_rows),
        .settings(settings), .set_save(set_save),
        .act_idx(act_idx), .act_load(act_load), .act_drive(act_drive),
        .act_mkdisk(act_mkdisk),
        .act_mount(act_mount), .act_tape(act_tape), .act_trew(act_trew), .act_tend(act_tend),
        .act_eject(act_eject),
        .dir_bits(cat_dir_bits), .fold_cat(fold_cat), .fold_depth(fold_depth),
        .cd_busy(cd_busy),
        .act_cd(act_cd), .act_cdup(act_cdup), .act_cdhome(act_cdhome), .act_cat(act_cat),
        .act_reset(act_reset), .act_hard(act_hard), .act_basic(act_basic),
        .msg(menu_msg), .boot_guard(boot_guard)
    );

    // -----------------------------------------------------------------------
    // CPU read data mux
    // -----------------------------------------------------------------------
    always @(*) begin
        if      (sel_vector) cpu_din = rom_dout;
        else if (sel_rom)    cpu_din = rom_dout;
        else if (sel_ram)    cpu_din = ram_dout;
        else if (sel_pia0)   cpu_din = pia0_dout;
        else if (sel_pia1)   cpu_din = pia1_dout;
        else if (sel_xmem)   cpu_din = xmem_dout;
        else if (sel_becker) cpu_din = becker_dout;
        else if (sel_cts)    cpu_din = fdc_dout;
        // The cartridge has its own store (coco_ram64k's ninth bits), as the
        // ROM on a real cartridge is its own chip: in map type 1 this window
        // is RAM, and a program can fill it without touching the cartridge.
        // The top half of a 16 KB image is still in RAM at $E000-$FEFF.
        else if (sel_cart)   cpu_din = !cart_loaded ? 8'hFF
                                     : (cart_16k && cpu_addr[13]) ? ram_dout : cart_dout;
        else                 cpu_din = 8'hFF;   // open bus
    end

    // -----------------------------------------------------------------------
    // Sound
    // -----------------------------------------------------------------------
    wire        audio_stb;
    wire signed [15:0] audio_sample;

    // Reset from rst_n, NOT coco_rst_n, and this matters more than it looks.
    // Held in the CoCo's reset, this module stopped its 48 kHz strobe, so no
    // audio samples were generated at all and the HDMI audio stream simply
    // stopped -- the transmitter sent packets carrying zero frames and the
    // sink was left with a hole.  That is a click, and it happened with no
    // sound playing whatsoever: a menu RESET is 2.4 ms of it, and cart_busy
    // holds the CoCo in reset for as long as a cartridge or disk takes to come
    // off the card, which is hundreds of milliseconds.
    //
    // The sample stream has to be free-running.  With the CoCo in reset its
    // PIAs read back zero, which puts the mux at position 3 -- no source --
    // so the bus decays to its bias and the output is silence, arrived at
    // smoothly instead of by stopping.
    coco_audio audio (
        .clk(pclk), .rst_n(rst_n),
        .pia1_pa_out(pia1_pa_out), .pia1_pa_ddr(pia1_pa_ddr),
        .pia1_pb_out(pia1_pb_out), .pia1_pb_ddr(pia1_pb_ddr),
        .pia1_cb2(pia1_cb2), .pia0_ca2(pia0_ca2), .pia0_cb2(pia0_cb2),
        .cas_in(cas_in),
        .vol_mul(vol_mul),
        .sample_stb(audio_stb), .sample(audio_sample),
        .pwm_out(audio_pwm)
    );

    // -----------------------------------------------------------------------
    // HDMI
    // -----------------------------------------------------------------------
    // --- do not start the picture until the saved settings have arrived -----
    // The video standard, the aspect ratio and the HDMI/DVI choice all come
    // off the card, and the scan that reads them takes a few hundred
    // milliseconds.  So the output used to come up on the DEFAULTS -- NTSC,
    // HDMI, 4:3 -- and then change underneath the display once the card was
    // read.
    //
    // A display that has already locked and settled on an aspect from the
    // first mode it saw does not necessarily decide again, and in DVI there is
    // no InfoFrame to tell it otherwise: the aspect field lives in the AVI
    // packet, the AVI packet lives in a data island, and DVI mode sends none.
    // Which is exactly "the aspect is not the same between starts" -- the
    // setting was persisting all along, the race was in front of it.
    //
    // Held in reset instead, which stops the OSER10 serialisers and with them
    // the TMDS clock, so the display sees no signal and then exactly one mode.
    //
    // Four ways out, and the timer is deliberately the last of them: the
    // settings arrived; the card scan finished and there were none to arrive;
    // the card could not be read at all, so none ever will; or the backstop
    // expired.  Waiting on set_valid alone would leave a machine with no card
    // dark for ever.
    //
    // The backstop used to be two seconds and co-equal with the others, and
    // that was still racing.  Card initialisation is the slow part and it is
    // slowest from cold: ACMD41 is a poll, the SD spec allows a card one full
    // second to come ready, and a cold card takes longer than the same card
    // restarted warm.  So a cold start could hit two seconds before the
    // settings landed -- come up on the defaults, then switch -- while a warm
    // restart made it in time.  "The aspect is different when I power it back
    // on" is that, exactly: not a setting failing to persist, a deadline
    // failing to be met, and only sometimes.
    //
    // Eight seconds now, and it is unreachable in every case that matters: no
    // card answers CMD0 with 0xFF and goes to ST_ERR in microseconds, and a
    // card that works reaches ST_RDY. What is left -- a card present but
    // wedged part way through a scan -- is the one case worth waiting out,
    // because the alternative is a display that never lights.
    localparam [27:0] VID_WAIT = 28'd216_000_000;        // 8 s at 27 MHz
    localparam [3:0]  SD_READY = 4'd10;                  // sd_store's ST_RDY
    localparam [3:0]  SD_FAIL  = 4'd15;                  // ... and its ST_ERR
    reg [27:0] vid_wait;
    reg        vid_go;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            vid_wait <= 28'd0;
            vid_go   <= 1'b0;
        end else if (!vid_go) begin
            if (set_valid || (sd_status == SD_READY) || (sd_status == SD_FAIL)
                          || (vid_wait == VID_WAIT))
                vid_go <= 1'b1;
            else
                vid_wait <= vid_wait + 28'd1;
        end
    end



    // SETTINGS > HDMI AUDIO off (bit 6): silence on HDMI only.  The samples
    // still flow, so the packets and the clock regeneration are untouched and
    // the display sees a quiet stream rather than one that stops; the
    // headphone PWM is generated inside coco_audio and is not affected.
`ifdef MONITOR720
    dvi720 dvi (
        .pclk(pclk), .prst_n(rst_n), .pal(pal_mode), .aspect16(aspect16),
        .cx(cx_pipe[VDG_LATENCY-1]), .cy(cy_pipe[VDG_LATENCY-1]),
        .v_active(v_active), .rgb(rgb_out),
        .vclk(vclk), .fclk(fclk), .vrst_n(rst_n && vid_go && pll_lock),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
        .tmds_d_p(tmds_d_p),     .tmds_d_n(tmds_d_n)
    );
`else
    wire signed [15:0] hdmi_sample = settings[6] ? 16'sd0 : audio_sample;

    hdmi_tx hdmi (
        .pclk(pclk), .fclk(fclk), .rst_n(rst_n && vid_go), .audio_en(audio_en),
        .h_total(h_total), .v_active(v_active), .v_total(v_total),
        .pal(pal_mode), .aspect16(aspect16),
        .cx(cx_pipe[VDG_LATENCY-1]), .cy(cy_pipe[VDG_LATENCY-1]),
        .red(rgb_out[23:16]), .green(rgb_out[15:8]), .blue(rgb_out[7:0]),
        .hsync_n(hs_pipe[VDG_LATENCY-1]),
        .vsync_n(vs_pipe[VDG_LATENCY-1]),
        .de(de_pipe[VDG_LATENCY-1]),
        .sample_stb(audio_stb), .sample(hdmi_sample),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
        .tmds_d_p(tmds_d_p),     .tmds_d_n(tmds_d_n)
    );
`endif

    // -----------------------------------------------------------------------
    // Diagnostics: PLL lock, reset state, and the SAM's map type / VDG mode.
    // -----------------------------------------------------------------------
    // pin20..pin15: PLL lock | CoCo running | menu open | cart loaded |
    //               S2 seen  | S1 seen
    //
    // When the SD card has failed for good (sd_store's ST_ERR) the lights
    // say why instead: pin20 PLL lock as usual, pin19 the slot it was on
    // (lit = J5, dark = the Nano's own), pin18..pin15 sd_store's error code,
    // lit = 1, pin18 the MSB.  1 CMD0 refused, 2 ACMD41 timed out, 3 no
    // answer at all, 4 no data token, 5 no FAT volume, 6 file not found.
    assign led = (sd_status == SD_FAIL)
               ? ~{pll_lock, sd_slot, sd_err}
               : ~{pll_lock, coco_rst_n, menu_open, br_ok,
                   |s2_blink, |s1_blink};   // pin17 = keyboard bridge alive

endmodule

`default_nettype wire
