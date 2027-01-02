// ---------------------------------------------------------------------------
// coco3_top.v -- Tandy Color Computer 3 on a Sipeed Tang Nano 20K
//
// Clocking
//   The 27 MHz crystal feeds an rPLL that produces the 135 MHz TMDS serial
//   clock; CLKDIV divides that back to the 27 MHz pixel clock, so the pixel
//   clock and the serialiser are phase-aligned by construction.
//
//   The whole machine -- CPU, GIME, PIAs -- runs in that one 27 MHz domain.
//   The 6809's E is 27 MHz / 30, stretched to exactly 57 cycles a video line
//   (0.897 MHz), or twice that at the GIME's double speed.  The only other
//   clock is the SDRAM's: 54 MHz from the second rPLL, crossed with a toggle
//   handshake (coco3_ram.v).
//
// Memory: everything the CPU reads lives in the in-package SDRAM, 8 MB
//   $000000-$07FFFF  the 512K, through the GIME's MMU (gime_mmu.v)
//   $080000-$1FFFFF  the rest of 2 MB, with SETTINGS > MEMORY at 2 MB
//   $200000-$207FFF  the 32 KB internal ROM, loaded off the card
//   $208000-$20FFFF  the cartridge, up to 32 KB, loaded off the card
//   $400000-$7FFFFF  the extended memory, 4 MB, through the port at $FF50
//
// CPU address map: the GIME's, see gime_mmu.v.  I/O as on a CoCo 2 --
//   $FF00 PIA0, $FF20 PIA1, $FF40 the disk controller -- plus the GIME's
//   registers at $FF90-$FFBF and the SAM-compatibility bits at $FFC0-$FFDF.
//
// microSD layout
//   /CARTS   *.CCC      cartridge images
//   /DISKS   *.DSK      RS-DOS floppy images, four drives
//   /TAPES   *.CAS *.WAV
//   /ROMS    *.ROM      the 32 KB CoCo 3 ROM and a disk ROM
//   /COCO3.CFG          512 bytes of settings, rewritten in place
// ---------------------------------------------------------------------------

`default_nettype none

module coco3_top (
    input  wire        clk27,        // pin 4, 27 MHz
    input  wire        btn_s1_n,     // pin 88, active low -- menu: next entry
    input  wire        btn_s2_n,     // pin 87, active low -- menu: open/select


    // Extra copies of S1 and S2, in parallel with the module's own, and the
    // CoCo Nano REV 6 board's DISPLAY button, a tactile switch to ground
    // under the HDMI socket: each press steps to the next display mode
    // (menu.v, vid_next).  All three sit at their pull-ups on a board
    // without them.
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
    // A second SD socket on four header pins (FPGA 27, 28, 25, 26): the CoCo
    // Nano REV 6 board's J5.  Each socket has its own CS, and the one not in
    // use gets no clock either.  sd_store picks the socket at power-up: the
    // Nano's own slot if a card comes up there, otherwise this one.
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
    // Fire 2, the sockets' centre contact (pin 6) on the REV 6 board, where
    // a CoCo 3 reads it: right -> PIA0 PA2, left -> PA3.  Released on a
    // one-button stick, and on a board that leaves the contact unwired.
    input  wire        joy_btn2_right_n, // pin 30, JK1 pin 6
    input  wire        joy_btn2_left_n,  // pin 41, JK2 pin 6

`ifdef FUJI_PINS
    // Two header pins to the REV 7 board's ESP32-DevKitC.  The FujiNet
    // edition (src/edition_fujinet.v) puts the bit-banger serial port on
    // them, for FujiNet (docs/fujinet.md); the FujiNet Fast
    // edition (src/edition_fujifast.v) a Becker port's UART, for FujiNet at
    // 1,000,000 baud.
    output wire        fuji_tx,      // pin 71, pad 38: the CoCo's serial out
    input  wire        fuji_rx,      // pin 72, pad 37: the CoCo's serial in
`endif
    output wire        audio_pwm,       // 1-bit sound, for a speaker
    output wire [5:0]  led,          // active low

    // The in-package SDRAM.  No pins in the .cst: these names are what the
    // Gowin tools bind to the device (QN88 package only).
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

    // The SDRAM's 54 MHz, and a phase-shifted copy for the device pins, from
    // the part's second rPLL.  Frequency-locked to pclk through the crystal
    // but not phase-related to it: everything that crosses is a handshake.
    wire sdram_clk_i, sdram_clk_ps, sdram_lock;

    sdram_clk sdclk (
        .clk27(clk27),
        .sdram_clk(sdram_clk_i),
        .sdram_clk_ps(sdram_clk_ps),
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

    always @(posedge pclk) begin
        if (!pll_lock || !sdram_lock) begin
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
    // Declared here, ahead of their first use, because a simulator need not
    // look forward for a name: each is driven where its block is, below.
    reg        key_reset, key_hard;
    reg        cart_irq;
    wire       sel_pia0;
    wire [7:0] pia1_cra, pia1_crb, pia1_pa_out;
    wire       pia1_ca2;
    wire       fdc_halt, fdc_nmi;
    wire        tape_mounted, tape_need, tape_ready, cas_in;
    wire        tape_home, tape_atend;
    wire [31:0] tape_pos, tape_size;
    wire [7:0]  tape_addr;
    wire [7:0]  rec_byte;
    wire        rec_stb, rec_idle, rec_armed, rec_busy;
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

    // (the one millisecond tick that times every button is above, with End)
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
    // output mode most needs changing: a display that shows nothing at all.
    //
    // So that a hold is ONLY a hold, the buttons' menu actions (S2 open and
    // select, S1 next) happen as a button is let go, and only if it was let
    // go before 1.5 s (buttons.v's button_tap).
    wire s1_tap, s2_tap, vid_cycle, std_cycle;
    button_tap tap1 (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .level(s1_level), .tap(s1_tap), .hold(std_cycle));
    button_tap tap2 (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .level(s2_level), .tap(s2_tap), .hold(vid_cycle));

    wire vid_btn_press;
    button_debounce btnvid (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(btn_vid_n),
                            .level(), .press(vid_btn_press));

    wire        menu_open;
    wire [2:0]  menu_level;
    wire [7:0]  menu_sel;
    wire [7:0]  menu_fbase, menu_ffiles, menu_rows;
    wire [7:0]  menu_first;
    wire [2:0]  menu_msg;
    wire [10:0] menu_name_addr;
    wire [7:0]  menu_name_char;
    wire [7:0]  n_total, b_disk, b_tape, b_rom, b_prn;
    // the menu's print viewer (menu.v, sd_store.v, menu_overlay.v)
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
    wire [3:0]  sd_status, sd_err;

    // Machine configuration, held by the menu and saved to the card.
    //   [1:0] artifact colour   [2] 16:9   [3] composite monitor
    //   [4]   PAL               [5] retired (was the keyboard layout)
    wire [15:0] settings;
    wire [1:0]  art_mode  = settings[1:0];
    wire        aspect16  = settings[2];
    wire        pal_mode  = settings[4];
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
    wire de_tx = de && !(settings[13] && (hcount < 10'd40 || hcount >= 10'd680));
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
    // the job itself -- 4:3 draws the picture pillarboxed (pillarbox.v),
    // so the stretch comes out the shape of a television; 16:9 fills the
    // screen, as before.  The monitor is also sent 640 pixels, not 720: see
    // de_tx.
    wire audio_en   = ~settings[13];
    wire vdg_narrow = settings[13] & ~aspect16;

    // -----------------------------------------------------------------------
    // 6809
    // -----------------------------------------------------------------------
    wire [15:0] cpu_addr;
    wire [7:0]  cpu_dout;
    reg  [7:0]  cpu_din;
    wire        cpu_rnw;
    // The CPU runs on pclk and acts on gime_sam's strobes, so E and Q are
    // only timing references, not clocks (cpu6809e.v).
    wire        cpu_e, cpu_q;
    wire        e_falling, q_falling;
    wire        irq_n, firq_n;
    wire        cpu_lic;

`ifdef CPU6309
    // The 6309 edition: an HD6309 (src/cpu/cpu6309e.v), which starts in
    // emulation mode and runs everything the 6809 does the same, cycle for
    // cycle, until a program switches it to native mode.  It has no LIC; its
    // FETCH, high for each opcode fetch, is what the boot turbo wants.
    wire cpu_fetch;
    cpu6309e cpu (
        .clk(pclk), .e_fall(e_falling), .q_fall(q_falling),
        .D(cpu_din), .DOut(cpu_dout), .ADDR(cpu_addr), .RnW(cpu_rnw),
        .nIRQ(irq_n), .nFIRQ(firq_n), .nNMI(~fdc_nmi),
        .nHALT(~fdc_halt), .nRESET(coco_rst_n),
        .FETCH(cpu_fetch)
    );
    assign cpu_lic = 1'b0;
`else
    cpu6809e cpu (
        .clk(pclk), .e_fall(e_falling), .q_fall(q_falling),
        .D(cpu_din), .DOut(cpu_dout), .ADDR(cpu_addr), .RnW(cpu_rnw),
        .nIRQ(irq_n), .nFIRQ(firq_n), .nNMI(~fdc_nmi),
        // HALT holds the CPU while a sector read waits on the card, if $FF40
        // asks for it -- NitrOS-9's floppy drivers need that; see fdc1793.v.
        .nHALT(~fdc_halt), .nRESET(coco_rst_n),
        .LIC(cpu_lic)
    );
`endif

    // -----------------------------------------------------------------------
    // GIME -- address decode, MMU, and the CPU clock
    //
    // A CoCo 3 has no SAM: the GIME absorbed the address decode, the display
    // addressing and the E/Q clock generator, and kept the SAM's control
    // register at $FFC0-$FFDF for compatibility.  gime_mmu is the decode and
    // the 512K map, gime_sam is the clock and that register, and gime_regs --
    // instantiated further down, next to the video it mostly configures -- is
    // $FF90-$FFBF.
    // -----------------------------------------------------------------------
    wire [18:0] phys_addr;
    wire        ras;
    wire [2:0]  sel;
    wire        gime_reg, sam_reg;

    // Every one of these is driven by gime_regs, below.  They are declared
    // here because gime_mmu consumes them and it has to come first.
    wire        coco_mode, mmu_en, mc3, mc2, mc1, mc0, task_sel, tins;
    wire        gime_irq_n, gime_firq_n;
    wire [5:0]  mmu_bank_0,  mmu_bank_1,  mmu_bank_2,  mmu_bank_3;
    wire [5:0]  mmu_bank_4,  mmu_bank_5,  mmu_bank_6,  mmu_bank_7;
    wire [5:0]  mmu_bank_8,  mmu_bank_9,  mmu_bank_10, mmu_bank_11;
    wire [5:0]  mmu_bank_12, mmu_bank_13, mmu_bank_14, mmu_bank_15;
    wire [7:0]  gime_dout;
    wire        gime_read;
    wire        bp_mode;
    wire [2:0]  lpr;
    wire [1:0]  lpf;
    wire [2:0]  hres;
    wire [1:0]  cres;
    wire [5:0]  brdr;
    wire [3:0]  vsc;
    wire [18:0] voff;
    wire        hven;
    wire [7:0]  hoff;
    wire [3:0]  pal_index;
    wire [5:0]  pal_colour;

    wire [15:0] vdg_base;
    wire [2:0]  sam_v;
    wire        map_ty;
    wire [5:0]  line_cyc;
    wire        mem_wait;

    // One 15.7 kHz line is two HDMI lines; it starts on the even one.
    wire line_start = (hcount == 10'd0) && !vcount[0];

    // --- boot turbo -----------------------------------------------------------
    // A CoCo 3 cold start writes and checks the whole 512K before it prints a
    // thing, which at 0.89 MHz is most of the boot.  So the machine runs at
    // double speed from the moment the CPU leaves reset until BASIC first
    // reads the keyboard -- PIA0 port A, $FF00, the prompt waiting for a key
    // -- or for three seconds, whatever happens.  Everything a program could
    // time runs at the normal rate.
    //
    // The ROM's start-up code, which it copies to $4000-$5FFF and runs from
    // RAM, reads $FF00 too, to see whether a key is held at power-up; those
    // reads do not count.  An opcode fetch is the cycle after one the core
    // marks LIC, and its page is all that is kept.
    reg        bt_on, bt_lic_d;
    reg [2:0]  bt_pg;
    reg [26:0] bt_cnt;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            bt_on <= 1'b1; bt_lic_d <= 1'b0; bt_pg <= 3'd0; bt_cnt <= 27'd0;
        end else if (!coco_rst_n) begin
            bt_on <= 1'b1; bt_lic_d <= 1'b0; bt_pg <= 3'd0; bt_cnt <= 27'd0;
        end else if (bt_on) begin
            bt_cnt <= bt_cnt + 27'd1;
            if (bt_cnt == 27'd81_000_000) bt_on <= 1'b0;          // 3 s at 27 MHz
            if (e_falling) begin
                bt_lic_d <= cpu_lic;
`ifdef CPU6309
                if (cpu_fetch) bt_pg <= cpu_addr[15:13];
`else
                if (bt_lic_d) bt_pg <= cpu_addr[15:13];
`endif
                if (sel_pia0 && cpu_rnw && (cpu_addr[1:0] == 2'b00)
                    && (bt_pg != 3'b010))
                    bt_on <= 1'b0;
            end
        end
    end

    gime_sam samc (
        .clk(pclk), .rst_n(rst_n), .coco_rst_n(coco_rst_n),
        .cpu_addr(cpu_addr), .cpu_rnw(cpu_rnw), .sam_reg(sam_reg),
        .cpu_e(cpu_e), .cpu_q(cpu_q),
        .e_falling(e_falling), .q_falling(q_falling), .mem_wait(mem_wait),
        .line_start(line_start), .pal(pal_mode), .line_cyc(line_cyc),
        // The boot turbo (R1), except while the cassette motor runs: Colour
        // BASIC times tape bits with CPU loops, so CLOAD and CSAVE fail at
        // double speed.  (SETTINGS > SPEED POKE also drove this until it was
        // removed on 2026-11-30; a program can still POKE the rate itself.)
        .force_rate({bt_on, 1'b0} & {2{~(pia1_cra[5] & pia1_ca2)}}),
        .vdg_base(vdg_base), .sam_v(sam_v), .ty(map_ty)
    );

    gime_mmu #(.RAM_KB(512)) mmu (
        .cpu_addr(cpu_addr),
        .mmu_en(mmu_en), .mc3(mc3), .mc2(mc2), .mc1(mc1), .mc0(mc0),
        .task_sel(task_sel), .ty(map_ty),
        .mmu_bank_0(mmu_bank_0),   .mmu_bank_1(mmu_bank_1),
        .mmu_bank_2(mmu_bank_2),   .mmu_bank_3(mmu_bank_3),
        .mmu_bank_4(mmu_bank_4),   .mmu_bank_5(mmu_bank_5),
        .mmu_bank_6(mmu_bank_6),   .mmu_bank_7(mmu_bank_7),
        .mmu_bank_8(mmu_bank_8),   .mmu_bank_9(mmu_bank_9),
        .mmu_bank_10(mmu_bank_10), .mmu_bank_11(mmu_bank_11),
        .mmu_bank_12(mmu_bank_12), .mmu_bank_13(mmu_bank_13),
        .mmu_bank_14(mmu_bank_14), .mmu_bank_15(mmu_bank_15),
        .phys_addr(phys_addr), .ras(ras), .sel(sel),
        .gime_reg(gime_reg), .sam_reg(sam_reg)
    );

    // gime_mmu keeps XRoar's S numbering.  `ras` is NOT "the ROM did not
    // match" -- it is a separate, higher-priority answer (corner 3 in
    // gime_mmu.v), so every select below is gated on !ras.
    localparam [2:0] S_ROM = 3'd0, S_CTS = 3'd1, S_PIA = 3'd2, S_SCS = 3'd6;

    wire sel_ram    = ras;
    wire sel_rom    = !ras && (sel == S_ROM);
    wire sel_cart   = !ras && (sel == S_CTS);
    wire sel_io     = !ras && (sel == S_PIA);
    assign sel_pia0 = sel_io && !cpu_addr[5];       // $FF00-$FF1F
    wire sel_pia1   = sel_io &&  cpu_addr[5];       // $FF20-$FF3F
    wire sel_cts    = !ras && (sel == S_SCS);       // cartridge I/O, the FDC
    // The CoCo 2 Nano's extended memory port (mem/xmem_port.v), above the
    // disk controller's registers; the FDC is not selected for it.
    wire sel_xmem   = sel_cts && (cpu_addr[4:2] == 3'b100);  // $FF50-$FF53
`ifdef BECKER
    // The FujiNet Fast edition's Becker port, $FF41-$FF42 (docs/fujinet.md):
    // DriveWire on a 1,000,000-baud UART to FujiNet on the ESP32.
    // The disk controller decodes only $FF40 and $FF48-$FF4B, so it loses
    // nothing; the 32K cartridge bank latch below is kept off it.
    wire sel_becker = sel_cts && (cpu_addr[4:0] == 5'h01 || cpu_addr[4:0] == 5'h02);
    wire [7:0] becker_dout;
    becker_uart becker (
        .clk(pclk), .rst_n(coco_rst_n),
        .sel(sel_becker), .a1(cpu_addr[1]), .rnw(cpu_rnw),
        .din(cpu_dout), .e_falling(e_falling), .dout(becker_dout),
        .rx_pin(fuji_rx), .tx_pin(fuji_tx)
    );
`else
    wire sel_becker = 1'b0;
    wire [7:0] becker_dout = 8'hFF;
`endif
    // Corner 4: $FFE0-$FFFF always reads the internal ROM, from the top of
    // the 32K image rather than through the MMU.
    wire sel_vector = sel_rom && (cpu_addr[15:5] == 11'h7FF);

    // -----------------------------------------------------------------------
    // Memory
    //
    // One request port into the SDRAM, shared by the CPU and the card loader
    // (gime_video has its own).  The CPU puts a new address out as E falls,
    // so its access is asked for on the next clock, read or write alike --
    // cpu6809e has the write data out for the whole cycle -- and if it is not
    // back by the end of the cycle gime_sam holds E until it is.  The loader's
    // writes take the next free turn; while it loads an image the CoCo is
    // held in reset, and the one write it makes on a running machine -- a
    // disk mount clearing $0982 -- just slots in between two CPU accesses.
    // -----------------------------------------------------------------------
    wire [15:0] ldr_addr;
    wire        ldr_cart;
    wire [7:0]  ldr_data;
    wire        ldr_we;
    wire [14:0] ldr_rom_addr;
    wire        ldr_rom_we;
    reg         cart_loaded;

    // How big the cartridge image is: 8, 16 or 32 KB.  Its first byte clears
    // both flags and a byte past 8 or 16 KB sets one.
    //
    // A CoCo 3 hands the cartridge its address with A14 INVERTED (XRoar's
    // coco3.c reads it at A ^ $4000): in the 16K + 16K mode the CoCo 3 resets
    // into, $C000-$FEFF shows the image's FIRST 16 KB, and the 32 KB-external
    // mode puts its second 16 KB at $8000.  A 16 KB image is mirrored in both
    // halves, and an 8 KB one -- any disk ROM -- in every 8 KB, as the 2764 on
    // a real cartridge is by its undecoded lines.
    reg         cart_16k, cart_32k;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            cart_16k <= 1'b0; cart_32k <= 1'b0;
        end else if (ldr_we && ldr_cart) begin
            if (ldr_addr[14:0] == 15'd0) begin
                cart_16k <= 1'b0; cart_32k <= 1'b0;
            end else if (ldr_addr[14]) cart_32k <= 1'b1;
            else if (ldr_addr[13])     cart_16k <= 1'b1;
        end
    end

    // Where the CPU's access lands in the SDRAM.  The ROM and the cartridge
    // are regions of their own, which nothing but the loader writes: the
    // 6809 only ever writes when `ras` says RAM.
    // Bank-switched 32K cartridges.  Some 32 KB cartridges are not one 32K
    // ROM but two 16K banks behind a latch: a write to an even address in
    // the cartridge I/O space ($FF40-$FF5F) picks the bank from D0, and
    // every cartridge read then comes out of that bank -- at $C000 and, in
    // the 32K-external map, at $8000 as well.  Mind Roll (Tandy 26-3100)
    // is one: it writes 1 to $FF40 first thing and draws everything from
    // bank 1, so read flat its pictures and text came out of the wrong half.
    // XRoar calls this the GMC cartridge (gmc.c) and knows which images
    // are which from a table of CRCs; this can't, so a 32K image is flat
    // until it writes a bank number and banked from then on.  The flat 32K
    // ones -- RAD Warrior, Rampage, GFL Football II, Silpheed -- never write
    // there, and nothing changes for 8 and 16K images (a disk ROM's $FF40
    // writes are the disk controller's, as before).  The bank is 0 after a
    // reset, as the latch is; until the first write both maps agree on the
    // CoCo 3's reset view, $C000 = the image's first 16K.
    reg         cart_banked, cart_bank;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            cart_banked <= 1'b0; cart_bank <= 1'b0;
        end else if (ldr_we && ldr_cart && (ldr_addr[14:0] == 15'd0)) begin
            cart_banked <= 1'b0; cart_bank <= 1'b0;       // a new cartridge
        end else if (!coco_rst_n) begin
            cart_bank <= 1'b0;
        end else if (e_falling && !cpu_rnw && sel_cts && !sel_xmem && !sel_becker && !cpu_addr[0]
                     && cart_32k && cart_loaded) begin
            cart_banked <= 1'b1;
            cart_bank   <= cpu_dout[0];
        end
    end

    wire [14:0] cart_off = cart_banked
                         ? {cart_bank, phys_addr[13:0]}
                         : {cart_32k & ~phys_addr[14],
                            (cart_16k | cart_32k) & phys_addr[13], phys_addr[12:0]};
    //
    // 2 MB (SETTINGS > MEMORY, settings[7]).  A GIME has six-bit bank
    // registers, 64 x 8K = 512K, and every memory board that took a CoCo 3
    // past that did it the same way: two more bits latched beside each of
    // the sixteen registers, from D6 and D7 of the same write, steering the
    // top two address lines.  That is all this is -- mmu_hi, written with
    // $FFA0-$FFAF and read back with them.  The GIME itself knows nothing of
    // it: its ROM decode, its MMU-off map ($38-$3F) and its video all work
    // on the six bits, so they stay in the first 512K, and a program that
    // writes $00-$3F -- everything written for a stock machine -- runs
    // exactly as it does at 512K.  With the setting off the two bits are
    // never stored and read back as zeros, as on a stock GIME.
    wire        mem2m   = settings[7];
    reg  [1:0]  mmu_hi [0:15];
    integer     mh;
    always @(posedge pclk) begin
        if (!coco_rst_n || !mem2m) begin
            for (mh = 0; mh < 16; mh = mh + 1) mmu_hi[mh] <= 2'b00;
        end else if (e_falling && !cpu_rnw && gime_reg && (cpu_addr[7:4] == 4'hA))
            mmu_hi[cpu_addr[3:0]] <= cpu_dout[7:6];
    end
    // as gime_mmu picks the six: not with the MMU off, not in the $FExx page
    wire        mmu_on  = mmu_en && !(mc3 && (cpu_addr[15:8] == 8'hFE));
    wire [1:0]  ram_hi  = mmu_on ? mmu_hi[{task_sel, cpu_addr[15:13]}] : 2'b00;
    wire [1:0]  mmu_hi_rd = mmu_hi[cpu_addr[3:0]];

    wire [21:0] cpu_maddr = sel_ram    ? {1'b0, ram_hi, phys_addr}
                          : sel_vector ? {7'b1000000, 10'h3FF, cpu_addr[4:0]}
                          : sel_rom    ? {7'b1000000, phys_addr[14:0]}
                          :              {7'b1000001, cart_off};
    wire        cpu_mem   = sel_ram || sel_rom || sel_cart;

    // A cartridge byte comes with its offset into the image; anything else
    // the loader writes -- $0071, $0982 -- is RAM, in the last 64K of the
    // 512K, which is where the CPU sees $0000-$FFFF before the MMU is set up
    // and where the boot ROM's own task-0 map leaves it.
    wire [21:0] ldr_maddr = ldr_cart ? {7'b1000001, ldr_addr[14:0]}
                                     : {6'b000111, ldr_addr};

    // Extended memory: 4 MB through the port at $FF50-$FF53, as on the CoCo 2
    // Nano, so its programs run here unchanged.  The bytes are the SDRAM's
    // upper half, $400000-$7FFFFF -- above the 2 MB of RAM ($000000), the ROM
    // ($200000) and the cartridge ($208000) -- and each access is one more
    // turn at the request port below, after the loader and the CPU.  (The
    // SDRAM is 8 MB, so 4 MB is what a power of two leaves the port.)
    wire [7:0]  xmem_dout, xmem_wdata;
    wire [21:0] xmem_addr;
    wire        xmem_we, xmem_req;
    reg         xmem_ack;                  // pclk here, so its sync is spare
    reg  [7:0]  xmem_q;                    // the byte a fetch brought back
    reg         rq_xm;                     // the one outstanding is the port's

`ifdef NO_XMEM
    // The 6309 edition leaves the port out for room: $FF50-$FF53 read 0 and
    // nothing ever asks the SDRAM for a turn.
    assign xmem_dout = 8'd0; assign xmem_wdata = 8'd0; assign xmem_addr = 22'd0;
    assign xmem_we = 1'b0;   assign xmem_req = 1'b0;
`else
    xmem_port xport (
        .clk(pclk), .rst_n(rst_n),
        .sel(sel_xmem), .a(cpu_addr[1:0]), .rnw(cpu_rnw), .din(cpu_dout),
        .e_falling(e_falling), .dout(xmem_dout),
        .ram_addr(xmem_addr), .ram_din(xmem_wdata), .ram_we(xmem_we),
        .req_tgl(xmem_req), .ack_tgl(xmem_ack), .ram_dout(xmem_q)
    );
`endif

    reg         cyc_start;                 // the clock after E falls
    reg         cpu_pend;                  // the CPU's access wants the port
    reg         cpu_wait;                  // ... and is not back yet
    reg         ldr_pend;
    reg  [21:0] ldr_q_addr;
    reg  [7:0]  ldr_q_data;
    reg  [22:0] ram_addr;            // the SDRAM's byte, all 8 MB
    reg  [7:0]  ram_din;
    reg         ram_we;
    reg         ram_req_tgl;
    reg         rq_cpu;                    // the one outstanding is the CPU's
    wire        ram_ack_tgl;
    wire [7:0]  ram_dout;
    reg  [7:0]  ram_q;                     // the CPU's read data, in pclk
    reg         ack_s1, ack_s2;

    // The CPU sees its data in the clock before E falls (cpu6809e registers
    // D every clock), so E is held until one clock AFTER ram_q has it.
    assign mem_wait = cpu_wait;

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            cyc_start <= 1'b0; cpu_pend <= 1'b0; cpu_wait <= 1'b0;
            ldr_pend  <= 1'b0; ldr_q_addr <= 22'd0; ldr_q_data <= 8'd0;
            ram_addr  <= 23'd0; ram_din <= 8'd0; ram_we <= 1'b0;
            ram_req_tgl <= 1'b0; rq_cpu <= 1'b0; ram_q <= 8'hFF;
            ack_s1 <= 1'b0; ack_s2 <= 1'b0;
            xmem_ack <= 1'b0; xmem_q <= 8'd0; rq_xm <= 1'b0;
        end else begin
            ack_s1    <= ram_ack_tgl;
            ack_s2    <= ack_s1;
            cyc_start <= e_falling;

            if (ldr_rom_we) begin
                ldr_pend   <= 1'b1;
                ldr_q_addr <= {7'b1000000, ldr_rom_addr};
                ldr_q_data <= ldr_data;
            end else if (ldr_we) begin
                ldr_pend   <= 1'b1;
                ldr_q_addr <= ldr_maddr;
                ldr_q_data <= ldr_data;
            end

            if (cyc_start && coco_rst_n && cpu_mem) begin
                cpu_pend <= 1'b1;
                cpu_wait <= 1'b1;
            end

            if (ram_req_tgl == ack_s2) begin
                // The port is free.  Collect a CPU access that just finished.
                if (rq_cpu) begin
                    rq_cpu   <= 1'b0;
                    ram_q    <= ram_dout;
                end else if (cpu_wait && !cpu_pend) begin
                    cpu_wait <= 1'b0;          // one clock after ram_q
                end
                // ... or an extended-memory one: its byte, then the ack.
                if (rq_xm) begin
                    rq_xm    <= 1'b0;
                    xmem_q   <= ram_dout;
                    xmem_ack <= xmem_req;
                end
                // Then start the next: the loader first, it never waits long.
                if (ldr_pend && !(ldr_rom_we || ldr_we)) begin
                    ldr_pend    <= 1'b0;
                    ram_addr    <= {1'b0, ldr_q_addr};
                    ram_din     <= ldr_q_data;
                    ram_we      <= 1'b1;
                    ram_req_tgl <= ~ram_req_tgl;
                end else if (cpu_pend && !rq_cpu) begin
                    cpu_pend    <= 1'b0;
                    rq_cpu      <= 1'b1;
                    ram_addr    <= {1'b0, cpu_maddr};
                    ram_din     <= cpu_dout;
                    ram_we      <= !cpu_rnw && sel_ram;
                    ram_req_tgl <= ~ram_req_tgl;
                // The port last, and never in the clock the CPU's access is
                // being raised (cyc_start), so it does not hold the CPU up:
                // it goes in the gap after the CPU's access, well before the
                // next E edge.
                end else if ((xmem_req != xmem_ack) && !rq_xm && !rq_cpu
                             && !cyc_start) begin
                    rq_xm       <= 1'b1;
                    ram_addr    <= {1'b1, xmem_addr};
                    ram_din     <= xmem_wdata;
                    ram_we      <= xmem_we;
                    ram_req_tgl <= ~ram_req_tgl;
                end
            end
        end
    end

    wire [18:0] vid_addr;
    wire        vid_req_tgl, vid_ack_tgl;
    wire [31:0] vid_dout;

    coco3_ram ram (
        .clk(sdram_clk_i), .clk_sdram(sdram_clk_ps), .rst_n(rst_n),
        .cpu_addr(ram_addr), .cpu_din(ram_din), .cpu_we(ram_we),
        .cpu_req_tgl(ram_req_tgl), .cpu_ack_tgl(ram_ack_tgl),
        .cpu_dout(ram_dout),
        .vid_addr(vid_addr), .vid_req_tgl(vid_req_tgl),
        .vid_ack_tgl(vid_ack_tgl), .vid_dout(vid_dout),
        .O_sdram_clk(O_sdram_clk),   .O_sdram_cke(O_sdram_cke),
        .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n),
        .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm),   .O_sdram_addr(O_sdram_addr),
        .O_sdram_ba(O_sdram_ba),     .IO_sdram_dq(IO_sdram_dq)
    );

    // Forgetting the cartridge is all it takes to get BASIC back: with
    // cart_loaded clear, the cartridge reads as open bus ($FF), so the ROM's
    // "DK" check at $C000 finds nothing.  The image is still in the SDRAM,
    // but nothing can see it.
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n)                       cart_loaded <= 1'b0;
        else if (act_basic)               cart_loaded <= 1'b0;
        // HARD RESET is a reboot, and a reboot of this machine is a machine
        // with nothing plugged into it.  Clearing the cold-start flag alone
        // would autostart the loaded cartridge again.
        else if (act_hard || key_hard)    cart_loaded <= 1'b0;
        // Only an image written into the cartridge window makes a cartridge.
        // This used to be any `cart_busy`, and sd_store is busy for other
        // things too -- HARD RESET's own $0071 write (H_HARD) on a card with
        // no disk ROM, a disk mount, making a disk -- each of which put the
        // forgotten cartridge straight back.
        else if (ldr_we && ldr_cart)      cart_loaded <= 1'b1;
        // A ROM that is not a disk ROM is not a cartridge.
        else if (rom_nocart)              cart_loaded <= 1'b0;
    end

    // -----------------------------------------------------------------------
    // PIA0 -- keyboard, joystick comparator, HS/FS interrupts
    // -----------------------------------------------------------------------
    wire [7:0] pia0_dout, pia0_pa_out, pia0_pb_out, pia0_pa_ddr, pia0_pb_ddr;
    wire       pia0_irq, pia0_ca2, pia0_cb2;
    wire [7:0] pia0_cra, pia0_crb;
    wire       vdg_hs_n, vdg_fs_n;

    // Keyboard matrix: 7 rows x 8 columns, all active low.  A row reads low
    // when a pressed key sits on a column PIA0 is currently driving low.  The
    // keys come from a USB keyboard, relayed by the Pico over the serial link
    // and turned back into matrix positions here.
    wire [55:0] br_matrix;
    wire [7:0]  br_menu;
    wire [10:0] br_extra;
    wire [7:0]  br_c3;
    wire        br_f7, br_prtsc;
    wire        au_busy;              // F4's typing has the keyboard (fuji_off.v)
    wire        br_ok;
    wire [6:0]  tape_idx;             // the tape on the deck, for the menu's star

    wire [5:0] pad_ax0, pad_ax1, pad_ax2, pad_ax3;
    wire       pad_btn_r, pad_btn_l, pad_ok;
    wire       pad_b1_r, pad_b1_l, pad_b2_r, pad_b2_l, pad2_ok;

    kbd_bridge bridge (
        .clk(pclk), .rst_n(rst_n), .rx(kbd_serial),
        .matrix(br_matrix), .menu_keys(br_menu), .extra_keys(br_extra),
        .coco3_keys(br_c3),
        .link_ok(br_ok),
        .pad_ax0(pad_ax0), .pad_ax1(pad_ax1),
        .pad_ax2(pad_ax2), .pad_ax3(pad_ax3),
        .key_pos(br_key_pos), .key_pos_stb(br_key_stb),
        .pad_btn_right(pad_btn_r), .pad_btn_left(pad_btn_l), .pad_ok(pad_ok),
        .pad_b1_right(pad_b1_r), .pad_b1_left(pad_b1_l),
        .pad_b2_right(pad_b2_r), .pad_b2_left(pad_b2_l), .pad2_ok(pad2_ok),
        .key_pause(kbd_pause), .key_end(kbd_end), .key_del(kbd_del), .key_f7(br_f7), .key_prtsc(br_prtsc)
    );

    // While the menu is up, typing must not reach the CoCo: the arrow keys,
    // ENTER and BREAK are all real CoCo keys, and the menu is borrowing them.
    //
    // ALT, CTRL, F1 and F2 are the CoCo 3's own keys, in row 6 beside SHIFT
    // (columns 3-6).  The bridge reports them on their own, so they are
    // simply ORed into the matrix.  The CoCo 3's F1 and F2 come from the PC's
    // F7 and F6 (bridge bit 5): the PC's F1 and F2 are the menu's CARTS and
    // DISKS, as on the CoCo 2 (since 2026-11-16), and F5, which was the CoCo
    // 3's F1 until 2026-12-25, loads the FujiNet cartridge on both.
    wire [55:0] br_keys   = br_matrix | {1'b0, br_c3[5], br_f7, br_c3[1:0], 51'd0};
    wire [55:0] br_active = (menu_open || au_busy) ? 56'd0 : br_keys;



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
    always @(posedge pclk) br_f5_d <= br_c3[4];
    reg  br_prtsc_d;
    always @(posedge pclk) br_prtsc_d <= br_prtsc;
    wire [10:0] br_extra_press = br_extra & ~br_extra_d;

    wire [6:0]  vol_mul;
    wire [3:0]  vol_level;
    wire        vol_muted;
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
    // A CoCo 3 stick's button 1 and button 2.  A bridge that sends both splits
    // the pad's buttons; one that does not gives button 1 for any of them.
    wire       src_br_n = adc_btn_r_n & ~(pad_ok & (pad2_ok ? pad_b1_r : pad_btn_r));
    wire       src_bl_n = adc_btn_l_n & ~(pad_ok & (pad2_ok ? pad_b1_l : pad_btn_l));
    // Button 2: the socket's own Fire 2 contact (REV 6 board), debounced
    // like the panel buttons, or a gamepad's second button.  Parallel
    // contacts again, so either one presses it.
    // Like every button here (buttons.v), each counts only once its pin has
    // rested released for 100 ms: a pin 6 stuck low would otherwise hold a
    // keyboard row and BASIC would read no key at all.
    wire fire2_r, fire2_l;
    button_debounce f2r (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(joy_btn2_right_n),
                         .level(fire2_r), .press());
    button_debounce f2l (.clk(pclk), .rst_n(rst_n), .tick(btn_tick), .arm_tick(btn_arm), .btn_n(joy_btn2_left_n),
                         .level(fire2_l), .press());
    wire       b2_r_n   = ~(fire2_r | (pad_ok & pad2_ok & pad_b2_r));
    wire       b2_l_n   = ~(fire2_l | (pad_ok & pad2_ok & pad_b2_l));

    coco_joystick joy (
        .clk(pclk), .rst_n(coco_rst_n),
        .pia1_pa_out(pia1_pa_out),
        .sel_a(pia0_ca2), .sel_b(pia0_cb2),
        .pad_present(1'b0),
        .pad_l(1'b0), .pad_r(1'b0), .pad_u(1'b0), .pad_d(1'b0),
        .pad_a(1'b0), .pad_b(1'b0),
        .adc_valid(src_ok),
        .adc_ax0(src_ax0), .adc_ax1(src_ax1),
        .adc_ax2(src_ax2), .adc_ax3(src_ax3),
        .adc_btn_right_n(src_br_n), .adc_btn_left_n(src_bl_n),
        .comparator(joy_cmp),
        .btn_right_n(joy_fire_right_n), .btn_left_n(joy_fire_left_n)
    );

    // PA7 is the joystick comparator.  The two fire buttons sit in parallel
    // with keyboard rows 0 and 1, exactly as they do on real hardware -- which
    // is why a joystick button can register as a keypress on a CoCo.
    //
    // A CoCo 3's two-button sticks put button 2 on PA2 (right) and PA3 (left),
    // in parallel with rows 2 and 3 the same way (XRoar's coco3.c: the four
    // buttons are PA0-PA3).  RAMPAGE jumps on button 2.  A gamepad's second
    // button presses it, and so does a real two-button stick on a REV 6
    // board, which wires the sockets' Fire 2 contact.
    wire [7:0] pia0_pa_in = {joy_cmp, kb_rows[6:4],
                             kb_rows[3] & b2_l_n,
                             kb_rows[2] & b2_r_n,
                             kb_rows[1] & joy_fire_left_n,
                             kb_rows[0] & joy_fire_right_n};

    pia6821 pia0 (
        .clk(pclk), .rst_n(coco_rst_n),
        .cs(sel_pia0), .rs(cpu_addr[1:0]), .rnw(cpu_rnw),
        .din(cpu_dout), .dout(pia0_dout), .e_falling(e_falling),
        .pa_in(pia0_pa_in), .pa_out(pia0_pa_out), .pa_ddr(pia0_pa_ddr),
        .ca1_in(vdg_hs_n), .ca2_out(pia0_ca2),
        .pb_in(8'hFF), .pb_out(pia0_pb_out), .pb_ddr(pia0_pb_ddr),
        .cb1_in(vdg_fs_n), .cb2_out(pia0_cb2),
        .irq(pia0_irq), .dbg_cra(pia0_cra), .dbg_crb(pia0_crb)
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
    wire [7:0] pia1_dout, pia1_pb_out, pia1_pa_ddr, pia1_pb_ddr;
    wire       pia1_irq, pia1_cb2;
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

    // The PIAs' interrupts reach the CPU directly, as on a CoCo 2, and the
    // GIME's own are ORed in beside them.
    assign irq_n  = ~pia0_irq & gime_irq_n;
    assign firq_n = ~pia1_irq & gime_firq_n;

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
    // So it is raised ONCE -- but only when the CoCo is listening.  A CoCo 2
    // sets CRB within microseconds of reset, so the CoCo 2 core simply waited
    // 2.4 ms.  A CoCo 3 first copies its ROM, the cartridge with it, into RAM
    // and only then runs Color BASIC's start-up, so 2.4 ms in CRB is still
    // $00 and that edge was lost: no cartridge ever started (seen on the
    // board, then in sim/rtl/tb_coco3.v).  Here CART is held low until CRB
    // has CB1's interrupt on and set for a RISING edge, and rises 256 clocks
    // later -- the first edge a real Program Pak's toggling CART would give
    // the machine that it could see.
    reg [7:0] cart_irq_cnt;

    always @(posedge pclk) begin
        if (!coco_rst_n) begin
            cart_irq_cnt <= 8'd0;
            cart_irq     <= 1'b0;
        end else if (!cart_irq && (pia1_crb[1:0] == 2'b11)) begin
            if (&cart_irq_cnt) cart_irq     <= 1'b1;
            else               cart_irq_cnt <= cart_irq_cnt + 8'd1;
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
    wire       fdc_irq, fdc_drq;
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
        .irq(fdc_irq), .drq(fdc_drq),
        .halt_req(fdc_halt), .nmi_req(fdc_nmi)
    );


    // -----------------------------------------------------------------------
    // GIME -- registers and video
    //
    // gime_regs sits here rather than up with the MMU because almost
    // everything it holds is video state, and because it needs signals the
    // video and the PIAs produce.  The MMU's half of its output is wired back
    // up through the declarations above.
    // -----------------------------------------------------------------------
    wire [23:0] rgb;
    wire [10:0] vdg_cg_addr, ovl_cg_addr;
    wire [7:0]  vdg_cg_data, ovl_cg_data;
    wire        int_hbord, int_vbord;

    // The timer's TINS=0 source is one tick per scanline, which is the falling
    // edge of the same HS the PIA sees.
    reg  hs_d;
    always @(posedge pclk) hs_d <= vdg_hs_n;
    wire hs_falling = hs_d && !vdg_hs_n;

    // TINS=1 counts at 3.58 MHz, which is not a division of 27.  A phase
    // accumulator gets it to 0.01% for fifteen flops.
    reg [14:0] tmr_acc;
    reg        tmr_tick_358;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            tmr_acc      <= 15'd0;
            tmr_tick_358 <= 1'b0;
        end else if (tmr_acc + 15'd3580 >= 15'd27000) begin
            tmr_acc      <= tmr_acc + 15'd3580 - 15'd27000;
            tmr_tick_358 <= 1'b1;
        end else begin
            tmr_acc      <= tmr_acc + 15'd3580;
            tmr_tick_358 <= 1'b0;
        end
    end

    gime_regs regs (
        .clk(pclk), .rst_n(coco_rst_n),
        .cpu_addr(cpu_addr), .cpu_dout(cpu_dout), .cpu_rnw(cpu_rnw),
        .reg_hit(gime_reg), .e_falling(e_falling),
        .reg_data(gime_dout), .reg_read(gime_read),
        .hs_falling(hs_falling), .tmr_tick_358(tmr_tick_358),
        .int_hbord(int_hbord), .int_vbord(int_vbord),
        // EI0 cartridge, EI1 keyboard, EI2 serial.  There is no serial port.
        .il0(cart_loaded && !(decb_loaded || dk_sig) && cart_irq),
        // EI1, the keyboard, is a LEVEL: any row of PIA0 port A reading low
        // -- a key held, or a joystick button, which shares rows 0 and 1 --
        // as XRoar's coco3.c has it.  It was PIA0's own interrupt output,
        // which is something else entirely.
        .il1(~&pia0_pa_in[6:0]), .il2(1'b0),
        .gime_irq_n(gime_irq_n), .gime_firq_n(gime_firq_n),
        .coco_mode(coco_mode), .mmu_en(mmu_en),
        .mc3(mc3), .mc2(mc2), .mc1(mc1), .mc0(mc0),
        .task_sel(task_sel), .tins(tins),
        .bp(bp_mode), .bpi(), .moch(), .h50(),
        .lpr(lpr), .lpf(lpf), .hres(hres), .cres(cres),
        .brdr(brdr), .vsc(vsc), .voff(voff), .hven(hven), .hoff(hoff),
        .mmu_bank_0(mmu_bank_0),   .mmu_bank_1(mmu_bank_1),
        .mmu_bank_2(mmu_bank_2),   .mmu_bank_3(mmu_bank_3),
        .mmu_bank_4(mmu_bank_4),   .mmu_bank_5(mmu_bank_5),
        .mmu_bank_6(mmu_bank_6),   .mmu_bank_7(mmu_bank_7),
        .mmu_bank_8(mmu_bank_8),   .mmu_bank_9(mmu_bank_9),
        .mmu_bank_10(mmu_bank_10), .mmu_bank_11(mmu_bank_11),
        .mmu_bank_12(mmu_bank_12), .mmu_bank_13(mmu_bank_13),
        .mmu_bank_14(mmu_bank_14), .mmu_bank_15(mmu_bank_15),
        .pal_index(pal_index), .pal_colour(pal_colour)
    );

    // The GIME is not told the VDG mode in COCO mode -- it SNOOPS PIA1 port B,
    // which is why these come from the PIA's output register rather than from
    // a register of the GIME's own.  A program that only ever writes $FF22 and
    // never touches $FF90 gets a CoCo 2 picture, which is the whole point.
    gime_video video (
        .clk(pclk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_active(v_active), .de(de),
        .coco_mode(coco_mode), .bp(bp_mode),
        .lpr(lpr), .lpf(lpf), .hres(hres), .cres(cres),
        .brdr(brdr), .vsc(vsc), .voff(voff), .hven(hven), .hoff(hoff),
        .pal_index(pal_index), .pal_colour(pal_colour), .cmp(settings[3]),
        .artifact(art_mode), .e_falling(e_falling), .line_cyc(line_cyc),
        .ag(pia1_pb_out[7]), .gm(pia1_pb_out[6:4]), .css(pia1_pb_out[3]),
        .vdg_base(vdg_base), .sam_v(sam_v),
        .vid_addr(vid_addr), .vid_req_tgl(vid_req_tgl),
        .vid_ack_tgl(vid_ack_tgl), .vid_dout(vid_dout),
        .cg_addr(vdg_cg_addr), .cg_data(vdg_cg_data),
        .rgb(rgb), .hs_n(vdg_hs_n), .fs_n(vdg_fs_n),
        .int_hbord(int_hbord), .int_vbord(int_vbord)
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

    menu_overlay overlay (
        .clk(pclk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount), .v_active(v_active),
        .active(menu_open), .level(menu_level), .sel(menu_sel),
        .folder_base(menu_fbase), .folder_files(menu_ffiles),
        .first_file(menu_first), .total_rows(menu_rows),
        .settings(settings),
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
        .vol_mul(vol_mul), .level(vol_level), .muted(vol_muted),
        .osd_on(vol_on), .osd_rgb(vol_rgb)
    );

    // The settings menu wins: it is modal, the volume indicator is transient.
    // PC MONITOR at 4:3: the picture drawn at 3/4 width (pillarbox.v).  The
    // menu and the volume indicator are drawn over it as they are.
    wire [23:0] rgb_narrow;
    pillarbox pbox (
        .clk(pclk), .hcount(hcount), .vcount(vcount),
        .wx(cx_pipe[VDG_LATENCY-1]), .wy(cy_pipe[VDG_LATENCY-1]),
        .rgb_in(rgb), .rgb_out(rgb_narrow)
    );
    wire [23:0] rgb_pic = vdg_narrow ? rgb_narrow : rgb;

    wire [23:0] rgb_out = ovl_on ? ovl_rgb : vol_on ? vol_rgb : rgb_pic;

    // The program in /AUTO, started at power-up unless SHIFT is held.  The
    // guard is the menu's two seconds AND the boot turbo: a CoCo 3 is still
    // sizing its memory when a CoCo 2 is at OK, and the turbo ends at BASIC's
    // first keyboard read -- the first moment typing can reach it.
    wire        au_ready, au_go, boot_guard;
    wire [6:0]  au_idx;
    // No auto start since 2026-11-16 (autostart.v is not built, nothing is
    // typed).  What is left of it loads the FujiNet cartridge, /FUJI/FUJI3.CCC,
    // when F5 or F4 asks (act_fuji).
    wire act_fuji;
    assign au_go = act_fuji;
    wire f4_press = br_extra_press[6];
    wire f5_press = br_c3[4] && !br_f5_d;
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

    // The tape stays where it is, like a cassette: no rewinding by itself.
    // A reset winds it back (a mount and the power-up do already).
    wire [31:0] tape_head, tape_seek_pos;
    wire        tape_moved, tape_seek;
    wire        tape_rew = act_reset || act_basic || act_hard || key_reset || key_hard
                        || act_trew;

    // The virtual printer is in the standard edition only: the 6309 one
    // (NO_PRINTER, src/edition_6309.v) is full without it, and the FujiNet
    // one (src/edition_fujinet.v) uses PA1 for DriveWire.
    sd_store #(
`ifdef NO_PRINTER
        .PRINTER(0)
`else
        .PRINTER(1)
`endif
    ) store (
        .dk_sig(dk_sig),
        .clk(pclk), .rst_n(rst_n),
        .sd_clk(spi_clk), .sd_mosi(spi_mosi), .sd_miso(spi_miso), .sd_cs(spi_cs),
        .slot(sd_slot),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_prn(b_prn),
        .view_req(view_req), .view_page(view_page), .view_ready(view_ready),
        .view_len(view_len), .view_more(view_more),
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
        .busy(cart_busy), .busy_wronly(cart_busy_wronly), .wr_slot(1'b1),
        .wr_addr(ldr_addr), .wr_cart(ldr_cart), .wr_data(ldr_data), .wr_en(ldr_we),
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
        .status(sd_status), .err(sd_err)
    );

    // -----------------------------------------------------------------------
    // Cassette
    //
    // Tape input is a single bit on PIA1 PA0, squared by a comparator on real
    // hardware; the motor relay is PIA1 CA2.  Colour BASIC reads by timing the
    // transitions, so this reproduces the timing rather than the audio.
    // -----------------------------------------------------------------------
    wire        tape_end;

`ifdef NO_TAPE
    // The 6309 edition has no cassette: the room went to the 6309.  The deck
    // is idle -- no input, nothing recorded, the head never moves -- so a
    // tape can still be chosen in the menu but nothing plays it.
    assign cas_in = 1'b0;   assign tape_end = 1'b0;
    assign tape_need = 1'b0; assign tape_pos = 32'd0;
    assign tape_head = 32'd0; assign tape_moved = 1'b0; assign tape_home = 1'b1;
    assign tape_addr = 8'd0;
    assign rec_byte = 8'd0; assign rec_stb = 1'b0; assign rec_idle = 1'b1;
`else
    // What CSAVE is putting on the cassette output, decoded back into bytes
    // for sd_store to write to the tape file.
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
        .cas_in(cas_in), .at_end(tape_end),
        .seek(tape_seek), .seek_pos(tape_seek_pos),
        .head_up(tape_head), .moved(tape_moved), .home(tape_home)
    );
`endif

    // The virtual printer, as on the CoCo 2 Nano.  What BASIC sends to the
    // serial printer comes back here as bytes, and sd_store files each job
    // on the card as /PRINTS/PRINTnn.TXT -- see printer_rx.v and sd_store.v.
    // Not in the 6309 edition (NO_PRINTER): the part is full there, so PB0,
    // the printer's BUSY line, reads ready and LLIST and PRINT #-2 run
    // through into nothing, as on a CoCo with no printer cable.
    // Not in the FujiNet edition either (src/edition_fujinet.v): there PA1
    // carries DriveWire, which would otherwise be filed as print jobs.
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

    wire f6_tape = menu_open && (menu_level == 3'd3);       // menu.v's L_TAPE

    menu menu_inst (
        .clk(pclk), .rst_n(rst_n),
        .btn_menu_press(s2_tap), .btn_next_press(s1_tap),
        .vid_cycle(vid_cycle), .std_cycle(std_cycle), .vid_next(vid_btn_press),
        .key_menu (br_menu_press[0]),   // F12
        .key_up   (br_menu_press[1]),
        .key_down (br_menu_press[2]),
        .key_enter(br_menu_press[3]),
        .key_esc  (br_menu_press[4]),
        // The bridge reports F1 on one bit, F2 and Super on another, F3 on a
        // third -- the CoCo 2's shortcuts, the same here.  (Until 2026-11-16
        // F1 and F2 were the CoCo 3's own keys and F5/F6 stood in for them;
        // now F7 and F6 are the CoCo 3's F1 and F2, see br_keys.)  An old
        // Pico still sends left Ctrl and left Alt as CARTS and TAPES, which
        // is why CTRL and ALT still gate them.
        .key_carts(br_extra_press[3] && !br_c3[1]),
        .key_disks(br_extra_press[4]),
        .key_tapes(br_extra_press[5] && !br_c3[0]),
        // Print Screen: PRINTS (the 6309 edition, which has no printer:
        // SETTINGS), which was F4 until 2027-01-01.  (Bit 7, Tab, was SETTINGS
        // in the natural layout, which is gone; Tab is the right arrow now.)
        .key_setts(br_prtsc && !br_prtsc_d),
        .key_fuji(f5_press || f4_press), // F5, F4: /FUJI/FUJI3.CCC
        .fuji_ok(au_ready), .act_fuji(act_fuji),
        .key_rew  (br_menu_press[7] && f6_tape),  // F6 in TAPES: rewind
        .key_tend (br_extra_press[8]),   // F8: fast-forward the tape, any time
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
        .view_ready(view_ready), .view_len(view_len), .view_more(view_more),
        .view_end(view_end), .view_on(view_on), .view_req(view_req),
        .view_page(view_page), .view_start(view_start),
        .drv_have(drv_have), .drv_idxs(drv_idxs), .drv_listed(drv_listed),
        .set_loaded(set_loaded), .set_valid(set_valid),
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
    // RAM FIRST: gime_mmu's `ras` outranks its `sel` (corner 3).
    always @(*) begin
        if      (sel_ram)    cpu_din = ram_q;
        else if (sel_rom)    cpu_din = ram_q;       // the vector page too
        else if (sel_pia0)   cpu_din = pia0_dout;
        else if (sel_pia1)   cpu_din = pia1_dout;
        else if (sel_xmem)   cpu_din = xmem_dout;
        else if (sel_becker) cpu_din = becker_dout;
        else if (sel_cts)    cpu_din = fdc_dout;
        // The GIME returns six bits and leaves the top two to whatever the bus
        // last held.  On a real CoCo 3 that is the 6809's dummy cycle just
        // before the read, a fetch of $FFFF -- the RESET vector's low byte,
        // $1B -- so they read as ZEROS.  Tetris (Tandy) depends on it: it
        // writes $3F down to $00 into $FFBF and compares each one read back,
        // and if they differ it decides the machine is a CoCo 2 and runs its
        // CoCo 2 version.  (They read as ones here until 2026-11-16.)
        // Only $FF92/$FF93, the MMU banks and the palette read back at all.
        // At 2 MB a bank register reads back all eight bits it was given.
        else if (gime_read)  cpu_din = {(mem2m && (cpu_addr[7:4] == 4'hA))
                                        ? mmu_hi_rd : 2'b00, gime_dout[5:0]};
        else if (sel_cart)   cpu_din = cart_loaded ? ram_q : 8'hFF;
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
