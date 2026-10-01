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

    // Panel switch on the right header, active low against the pin's own
    // pull-up, so it is just a tactile switch to ground.
    input  wire        btn_reset_n,  // pin 49: tap = warm reset, hold = cold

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

    // Real CoCo joysticks: two 5-pin DIN jacks through an MCP3008 SPI ADC.
    // See docs/joysticks.md for the connector pinout and what to build.
    output wire        adc_cs_n,
    output wire        adc_sclk,
    output wire        adc_mosi,
    input  wire        adc_miso,
    input  wire        joy_btn_right_n,  // JK1 fire, momentary to ground
    input  wire        joy_btn_left_n,   // JK2 fire

    output wire        audio_pwm,       // 1-bit sound, for a speaker
    output wire [5:0]  led           // active low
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


    // -----------------------------------------------------------------------
    // Reset
    //
    // Held through PLL lock and then a further 64K pixel clocks (~2.4 ms) so
    // the 6809 sees a clean RESET well after the clocks are stable.
    // -----------------------------------------------------------------------
    reg [15:0] rst_cnt = 16'd0;
    reg        rst_n   = 1'b0;          // system reset: video, menu, USB

    always @(posedge pclk) begin
        if (!pll_lock) begin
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
    wire       act_tape, act_hard;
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
    wire [6:0] act_idx;
    wire       decb_loaded;
    wire       dk_sig;
    reg [15:0] coco_rst_cnt = 16'hFFFF;
    wire       coco_rst_n = rst_n && (&coco_rst_cnt);

    // The BASIC window starts empty: Color BASIC is not shipped in the
    // bitstream, and until a 16 KB ROM has been loaded off the card there is
    // nothing at $A000 for the 6809 to run.  Held in reset rather than let
    // loose on an empty window, where it would take $0000 as its reset vector
    // and run whatever the RAM powered up holding.
    always @(posedge pclk) begin
        if (!rst_n)                        coco_rst_cnt <= 16'd0;
        else if (act_reset || act_basic || cart_busy_rst || panel_reset || panel_hard
                 || ap_reset || no_basic)
                                           coco_rst_cnt <= 16'd0;
        else if (!(&coco_rst_cnt))         coco_rst_cnt <= coco_rst_cnt + 16'd1;
    end


    // -----------------------------------------------------------------------
    // Front panel buttons and the on-screen menu
    // -----------------------------------------------------------------------
    wire s1_press, s2_press;
    wire s2_level;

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
    // Panel switches: RESET and soft POWER
    // -----------------------------------------------------------------------
    // A real CoCo's RESET is a warm start, and the machine only cold-starts
    // when the warm-start flag at $0071 fails its check -- which is why the
    // folk remedy for a wedged machine is to hold reset, or press it twice.
    // The same distinction is worth having on a physical button, so a tap is
    // the warm reset the hardware had and a hold is the cold start the menu
    // offers.  One second is long enough not to be hit by accident and short
    // enough not to feel broken.
    wire       rst_btn_press, rst_btn_level;
    reg [25:0] rst_hold;
    reg        rst_hard_done;
    reg        panel_reset, panel_hard;

    localparam [25:0] HOLD_1S = 26'd27_000_000;

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            rst_hold      <= 26'd0;
            rst_hard_done <= 1'b0;
            panel_reset   <= 1'b0;
            panel_hard    <= 1'b0;
        end else begin
            panel_reset <= 1'b0;
            panel_hard  <= 1'b0;
            if (rst_btn_level) begin
                // Held.  Fire the cold start once, the moment the second
                // elapses, rather than waiting for release: the machine going
                // dead under your thumb is the feedback that it worked.
                if (rst_hold != HOLD_1S) rst_hold <= rst_hold + 26'd1;
                else if (!rst_hard_done) begin
                    rst_hard_done <= 1'b1;
                    panel_hard    <= 1'b1;
                end
            end else begin
                // Released.  A tap is a warm reset; a hold has already acted.
                if (|rst_hold && !rst_hard_done) panel_reset <= 1'b1;
                rst_hold      <= 26'd0;
                rst_hard_done <= 1'b0;
            end
        end
    end

    // Soft power lived here and is gone.  Two different pins were tried for a
    // second switch and neither responded -- 55 turned out to be a
    // configuration pin, and 79 did not work either -- so the one switch that
    // does work carries both jobs, which is what a real CoCo's single reset
    // button does anyway.
    button_debounce btnr (.clk(pclk), .rst_n(rst_n), .btn_n(btn_reset_n),
                          .level(rst_btn_level), .press(rst_btn_press));

    button_debounce btn1 (.clk(pclk), .rst_n(rst_n), .btn_n(btn_s1_n),
                          .level(), .press(s1_press));
    button_debounce btn2 (.clk(pclk), .rst_n(rst_n), .btn_n(btn_s2_n),
                          .level(s2_level), .press(s2_press));

    // --- blind display-mode recovery ----------------------------------------
    // S2 held for 1.5 s steps the video output through its four combinations
    // of {480p, 576p} x {HDMI, DVI}.
    //
    // This exists because the menu cannot help in the one situation where the
    // output mode most needs changing.  The setting is reachable by eye and by
    // keyboard, and neither is any use to someone looking at a display that
    // shows nothing at all -- which is exactly when it has to be changed.
    localparam [25:0] S2_HOLD_N = 26'd40_500_000;    // 1.5 s at 27 MHz
    reg [25:0] s2_hold;
    reg        vid_cycle;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            s2_hold   <= 26'd0;
            vid_cycle <= 1'b0;
        end else if (s2_level) begin
            // one pulse as the threshold is crossed, then nothing until the
            // button is let go -- holding it down must not cycle repeatedly
            if (s2_hold != S2_HOLD_N) begin
                s2_hold   <= s2_hold + 26'd1;
                vid_cycle <= (s2_hold == S2_HOLD_N - 26'd1);
            end else vid_cycle <= 1'b0;
        end else begin
            s2_hold   <= 26'd0;
            vid_cycle <= 1'b0;
        end
    end

    wire        menu_open;
    wire [2:0]  menu_level;
    wire [7:0]  menu_sel;
    wire [7:0]  menu_fbase, menu_ffiles, menu_rows;
    wire [7:0]  menu_first;
    wire [2:0]  menu_msg;
    wire [10:0] menu_name_addr;
    wire [7:0]  menu_name_char;
    wire [7:0]  n_total, b_disk, b_tape, b_rom, b_cust;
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
    wire [7:0]  sd_crc_errs;

    // Machine configuration, held by the menu and saved to the card.
    //   [1:0] artifact colour   [2] 16:9   [3] MC6847T1
    //   [4]   PAL               [5] modern keyboard layout
    wire [15:0] settings;
    wire [1:0]  art_mode  = settings[1:0];
    wire        aspect16  = settings[2];
    wire        vdg_t1    = settings[3];
    wire        pal_mode  = settings[4];
    wire        kbd_modern= settings[5];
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
    // the job itself -- 4:3 draws the picture pillarboxed (mc6847's `narrow`),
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
    // syn_keep stops GowinSynthesis flattening these two away: they are real
    // clock nets for the 6809 core and the SDC has to be able to name them.
    wire        cpu_e /* synthesis syn_keep=1 */;
    wire        cpu_q /* synthesis syn_keep=1 */;
    wire        e_falling;
    wire        irq_n, firq_n;
    wire        cpu_lic;

    mc6809i #(.ILLEGAL_INSTRUCTIONS("GHOST")) cpu (
        .D(cpu_din), .DOut(cpu_dout), .ADDR(cpu_addr), .RnW(cpu_rnw),
        .E(cpu_e), .Q(cpu_q),
        .nIRQ(irq_n), .nFIRQ(firq_n), .nNMI(~fdc_nmi),
        // HALT holds the CPU while a sector read waits on the card, if $FF40
        // asks for it -- NitrOS-9's floppy drivers need that; see fdc1793.v.
        .nHALT(~fdc_halt), .nRESET(coco_rst_n), .nDMABREQ(1'b1),
        .BS(), .BA(), .AVMA(), .BUSY(), .LIC(cpu_lic), .RegData()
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

    sam sam_inst (
        .clk(pclk), .rst_n(rst_n), .coco_rst_n(coco_rst_n),
        .cpu_addr(cpu_addr), .cpu_rnw(cpu_rnw), .cpu_vma(1'b1),
        .cpu_e(cpu_e), .cpu_q(cpu_q), .e_falling(e_falling),
        .line_start(vdg_line_start), .pal(pal_mode), .line_cyc(vdg_line_cyc),
        // Double speed from SETTINGS, except while the cassette motor runs:
        // Colour BASIC times tape bits with CPU loops, so CLOAD and CSAVE
        // fail at double speed on a real CoCo too -- there you would POKE it
        // back off first.  Here it steps down by itself.
        .force_rate(settings[15:14] & {2{~(pia1_cra[5] & pia1_ca2)}}),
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
    reg        ldr_we_d;
    always @(posedge pclk) ldr_we_d <= ldr_we;
    wire        ldr_owns   = cart_busy || ldr_we_d;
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
        else if (act_hard || panel_hard)  cart_loaded <= 1'b0;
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
    wire [7:0] pia0_dout, pia0_pa_out, pia0_pb_out, pia0_pa_ddr, pia0_pb_ddr;
    wire       pia0_irq, pia0_ca2, pia0_cb2;
    wire [7:0] pia0_cra, pia0_crb, pia1_cra, pia1_crb;
    wire       vdg_hs_n, vdg_fs_n;

    // Keyboard matrix: 7 rows x 8 columns, all active low.  A row reads low
    // when a pressed key sits on a column PIA0 is currently driving low.  The
    // keys come from a USB keyboard, relayed by the Pico over the serial link
    // and turned back into matrix positions here.
    wire [55:0] br_matrix;
    wire [7:0]  br_menu;
    wire [7:0]  br_extra;
    wire        br_ok, br_mod_ok;
    wire [6:0]  tape_idx;             // the tape on the deck, for the menu's star

    wire [5:0] pad_ax0, pad_ax1, pad_ax2, pad_ax3;
    wire       pad_btn_r, pad_btn_l, pad_ok;

    kbd_bridge bridge (
        .clk(pclk), .rst_n(rst_n), .rx(kbd_serial),
        .use_modern(kbd_modern),
        .matrix(br_matrix), .menu_keys(br_menu), .extra_keys(br_extra),
        .link_ok(br_ok), .mod_ok(br_mod_ok),
        .pad_ax0(pad_ax0), .pad_ax1(pad_ax1),
        .pad_ax2(pad_ax2), .pad_ax3(pad_ax3),
        .key_pos(br_key_pos), .key_pos_stb(br_key_stb),
        .pad_btn_right(pad_btn_r), .pad_btn_left(pad_btn_l), .pad_ok(pad_ok)
    );

    // While the menu is up, typing must not reach the CoCo: the arrow keys,
    // ENTER and BREAK are all real CoCo keys, and the menu is borrowing them.
    // The priming sequence below is ORed in AFTER that gate, because it has to
    // reach the CoCo while the menu is still covering the screen -- which is
    // the whole point of doing it there.  Real keys stay gated throughout, so a
    // keystroke landing mid-sequence cannot join in.
    wire [55:0] br_active = (menu_open || ap_busy) ? 56'd0 : br_matrix;

    // -----------------------------------------------------------------------
    // Priming the drive, once per session
    // -----------------------------------------------------------------------
    // The first disk operation after a DOS is loaded goes wrong: RS-DOS reads
    // track 17 sector 2 correctly and completely, takes the NMI that ends the
    // transfer, and the machine then cold-starts itself -- sometimes stopping
    // dead, sometimes leaving a screen of inverted @.  A disk operation
    // followed by a reset cures it for the rest of the session; it survives a
    // cold start and comes back only on a power cycle.
    //
    // The cause is NOT found, and the list of things measured and eliminated is
    // long enough to be worth keeping (see the README).  In short: the sector
    // read is perfect -- all 256 bytes reach the CPU, one NMI per sector, no
    // watchdog, no error, the shared buffer untouched and its read port never
    // redirected, sd_store idle.  An instruction trace frozen at the fault
    // shows Disk BASIC's cold start running correctly in order, so the CPU is
    // being SENT there rather than getting lost.  Nothing found so far explains
    // what sends it, and five candidate mechanisms have each been disproved on
    // the board.
    //
    // So the machine performs the ritual itself, once per load rather than once
    // per disk, which is the scope the fault actually has.  It is a workaround
    // standing in for a fix.
    //
    // It runs with the menu overlay held up over it (see ap_busy on the
    // overlay's `active`), so what a user sees is the menu for a few seconds
    // rather than letters typing themselves and the machine restarting.  An
    // earlier attempt hid it by blanking the CoCo layer instead; that build did
    // not work and was reverted, which is why this one covers the screen with
    // something already known to draw rather than adding a new video path.
    // **BACK ON at 260922.04a, at the user's request**, after the bare fault
    // was measured on the board and three attempts at a real fix did not cure
    // it.  What the measurements did establish, and what the fixes they
    // produced are worth keeping for, is in the notes: the card answers every
    // read correctly (RQ:001 AK:01, no error) and DECB has already
    // force-interrupted by the time it does (C:D01780D0), with two NMIs
    // delivered for one transfer (NM:2).
    //
    // Scope, which is what was asked for: **once per DOS load, on the first
    // disk mounted after it** -- `ap_done` is set when the ritual finishes and
    // cleared only when a new DECB or cartridge is loaded, so every disk after
    // the first mounts with no reset at all.  The menu overlay is held up over
    // the whole thing (`.active(menu_open || ap_busy)`), so the typing and the
    // warm reset happen out of sight.
    //
    // Set to 0 to take it away again; at 0 the whole FSM below synthesises
    // away and nothing else changes.
    localparam AUTO_DIR = 1;

    localparam AP_IDLE=3'd0, AP_WAIT=3'd1, AP_KEY=3'd2,
               AP_GAP =3'd3, AP_RUN =3'd4, AP_RST=3'd5;

    localparam [26:0] AP_SETTLE = 27'd13_500_000;   // 0.5 s for the DOS to come up
    localparam [26:0] AP_HOLD   = 27'd2_160_000;    // 80 ms, past the 60 Hz scan
    // 2.75 s.  The floor is about 1.5 s: the DIR does not reach its sector read
    // until Disk BASIC's two 0.6 s motor spin-up delays at $A7D1 have run, and
    // under that the warm reset lands before the disk operation that does the
    // priming has happened at all -- the sequence then costs the delay without
    // buying anything.  This leaves about 1.5 s of margin over the 1.2 s of
    // spin-up plus the read.
    localparam [26:0] AP_DIRRUN = 27'd74_250_000;   // 2.75 s at 27 MHz

    reg  [2:0]  ap_st;
    reg  [1:0]  ap_key;
    reg  [26:0] ap_cnt;
    reg  [55:0] ap_matrix;
    reg         ap_reset;
    reg         ap_done;          // once per load, not once per disk
    reg         ap_mnt_d, ap_decb_d, ap_cart_d;
    wire        ap_busy = (ap_st != AP_IDLE);

    // D is row 0 column 4, I row 1 column 1, R row 2 column 2, ENTER row 6
    // column 0 -- position is row*8 + column, as the matrix is wired.
    reg [55:0] ap_bit;
    always @(*) begin
        case (ap_key)
            2'd0: ap_bit = 56'd1 << 6'd4;     // D
            2'd1: ap_bit = 56'd1 << 6'd9;     // I
            2'd2: ap_bit = 56'd1 << 6'd18;    // R
            default: ap_bit = 56'd1 << 6'd48; // ENTER
        endcase
    end

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            ap_st <= AP_IDLE; ap_key <= 2'd0; ap_cnt <= 27'd0;
            ap_matrix <= 56'd0; ap_reset <= 1'b0; ap_done <= 1'b0;
            ap_mnt_d <= 1'b0; ap_decb_d <= 1'b0; ap_cart_d <= 1'b0;
        end else begin
            ap_reset  <= 1'b0;
            ap_mnt_d  <= dsk_mounted;
            ap_decb_d <= decb_loaded;
            ap_cart_d <= cart_loaded;
            // A freshly loaded ROM is a fresh session, so prime again.  Both
            // edges matter: decb_loaded only rises for a ROM whose banner reads
            // "DISK EXTENDED", and the DOS this fault was chased on does not,
            // so on its own it would arm this once at power-up and never again.
            if ((decb_loaded && !ap_decb_d) || (cart_loaded && !ap_cart_d))
                ap_done <= 1'b0;
            case (ap_st)
                AP_IDLE: if (AUTO_DIR && dsk_mounted && !ap_mnt_d && !ap_done) begin
                    ap_cnt <= 27'd0; ap_st <= AP_WAIT;
                end
                AP_WAIT: if (ap_cnt == AP_SETTLE) begin
                    ap_cnt <= 27'd0; ap_key <= 2'd0; ap_st <= AP_KEY;
                end else ap_cnt <= ap_cnt + 27'd1;
                AP_KEY: begin
                    ap_matrix <= ap_bit;
                    if (ap_cnt == AP_HOLD) begin ap_cnt <= 27'd0; ap_st <= AP_GAP; end
                    else ap_cnt <= ap_cnt + 27'd1;
                end
                AP_GAP: begin
                    ap_matrix <= 56'd0;
                    if (ap_cnt == AP_HOLD) begin
                        ap_cnt <= 27'd0;
                        if (ap_key == 2'd3) ap_st <= AP_RUN;
                        else begin ap_key <= ap_key + 2'd1; ap_st <= AP_KEY; end
                    end else ap_cnt <= ap_cnt + 27'd1;
                end
                AP_RUN: if (ap_cnt == AP_DIRRUN) begin
                    ap_cnt <= 27'd0; ap_st <= AP_RST;
                end else ap_cnt <= ap_cnt + 27'd1;
                AP_RST: begin
                    ap_reset <= 1'b1;      // warm, exactly as the panel tap is
                    ap_done  <= 1'b1;
                    ap_st    <= AP_IDLE;
                end
                default: ap_st <= AP_IDLE;
            endcase
        end
    end

    wire [55:0] br_prime = br_active | ap_matrix;

    wire [7:0] cols_hi = pia0_pb_out | ~pia0_pb_ddr;   // high = not driven low
    wire [6:0] br_rows;
    genvar br;
    generate
        for (br = 0; br < 7; br = br + 1) begin : g_brrow
            assign br_rows[br] = ~|(br_prime[br*8 +: 8] & ~cols_hi);
        end
    endgenerate

    wire [6:0] kb_rows = br_rows;

    // The bridge reports menu keys as levels; the menu wants press events.
    reg  [7:0] br_menu_d;
    always @(posedge pclk) br_menu_d <= br_menu;
    wire [7:0] br_menu_press = br_menu & ~br_menu_d;

    // The volume keys are levels too, and repeat is deliberately NOT wired:
    // one step per press, so a held key cannot run the level to an end while
    // the indicator is still fading in.
    reg  [7:0] br_extra_d;
    always @(posedge pclk) br_extra_d <= br_extra;
    wire [7:0] br_extra_press = br_extra & ~br_extra_d;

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

    wire [6:0] src_ax0 = adc_valid ? adc_ax0 : pad7(pad_ax0);
    wire [6:0] src_ax1 = adc_valid ? adc_ax1 : pad7(pad_ax1);
    // Both ports are always read.  There was a JOYSTICK PORTS WIRED setting
    // (bit 7) for a board with one socket fitted, because an MCP3008 channel
    // with no pot on it sits near zero rather than centred; every board has
    // both sockets, so it was removed on 2026-09-29.
    wire [6:0] src_ax2 = adc_valid ? adc_ax2 : pad7(pad_ax2);
    wire [6:0] src_ax3 = adc_valid ? adc_ax3 : pad7(pad_ax3);
    // Fire buttons are parallel contacts, not a choice of source: the pins are
    // always live, and a gamepad button simply pulls the same line low.
    // Selecting on adc_valid here had the same fault as in coco_joystick --
    // a held button reading released for as long as the ADC was unhappy.
    wire       src_br_n = adc_btn_r_n & ~(pad_ok & pad_btn_r);
    wire       src_bl_n = adc_btn_l_n & ~(pad_ok & pad_btn_l);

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
    wire [7:0] pia0_pa_in = {joy_cmp, kb_rows[6:2],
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
    //   PB1     single-bit sound        PB2      RAM size (1 = 64K)
    //   PB3     CSS                     PB4-PB6  GM0-GM2      PB7  A/G
    // -----------------------------------------------------------------------
    wire [7:0] pia1_dout, pia1_pa_out, pia1_pb_out, pia1_pa_ddr, pia1_pb_ddr;
    wire       pia1_irq, pia1_ca2, pia1_cb2;

    pia6821 pia1 (
        .clk(pclk), .rst_n(coco_rst_n),
        .cs(sel_pia1), .rs(cpu_addr[1:0]), .rnw(cpu_rnw),
        .din(cpu_dout), .dout(pia1_dout), .e_falling(e_falling),
        .pa_in({7'd0, cas_in}), .pa_out(pia1_pa_out), .pa_ddr(pia1_pa_ddr),
        .ca1_in(1'b1), .ca2_out(pia1_ca2),
        .pb_in(8'b0000_0100), .pb_out(pia1_pb_out), .pb_ddr(pia1_pb_ddr),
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
    wire       fdc_irq, fdc_drq, fdc_halt, fdc_nmi;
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
        .cs(sel_cts), .addr(cpu_addr[4:0]), .rnw(cpu_rnw),
        .din(cpu_dout), .dout(fdc_dout), .e_falling(e_falling),
        .sec_req(fdc_sec_req), .sec_track(fdc_sec_track),
        .sec_sector(fdc_sec_sector), .sec_drive(fdc_sec_drive),
        .sec_ack(fdc_sec_ack), .sec_err(fdc_sec_err),
        .secw_req(fdc_secw_req), .secw_ack(fdc_secw_ack), .secw_err(fdc_secw_err),
        .wbuf_we(fdc_wbuf_we), .wbuf_addr(fdc_wbuf_addr), .wbuf_data(fdc_wbuf_data),
        .media_present(dsk_mounted),
        .buf_addr(fdc_buf_addr), .buf_data(fdc_buf_data),
        .irq(fdc_irq), .drq(fdc_drq),
        .halt_req(fdc_halt), .nmi_req(fdc_nmi)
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

    menu_overlay overlay (
        .clk(pclk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount), .v_active(v_active),
        .active(menu_open || ap_busy), .level(menu_level), .sel(menu_sel),
        .folder_base(menu_fbase), .folder_files(menu_ffiles),
        .first_file(menu_first), .total_rows(menu_rows), .n_total(n_total),
        .settings(settings),
        .dir_bits(cat_dir_bits), .fold_cat(fold_cat), .fold_depth(fold_depth),
        .drv_listed(drv_listed), .dsk_listed(dsk_listed), .tape_listed(tape_listed),
        .ren_edit(ren_edit), .ren_pos(ren_pos), .ren_keys(ren_keys),
        .ren_idx(act_idx), .ren_fail(ren_fail), .ren_why(ren_why),
        .decb_loaded(decb_loaded), .dsk_mounted(dsk_mounted), .dsk_idx(dsk_idx),
        .drv_have(drv_have), .drv_idxs(drv_idxs), .act_drive(act_drive), .mk_stat(mk_stat), .new_num(new_num),
        .dsk_secs(dsk_secs), .msg(menu_msg), .no_basic(no_basic),
        .cfg_present(cfg_present), .cfg_valid(set_valid),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx),
        .sd_status(sd_status), .sd_err(sd_err), .sd_crc(sd_crc_errs),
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
    wire [23:0] rgb_out = ovl_on ? ovl_rgb : vol_on ? vol_rgb : rgb;

    sd_store store (
        .dk_sig(dk_sig),
        .clk(pclk), .rst_n(rst_n),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_miso(sd_miso), .sd_cs(sd_cs),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .name_addr(menu_name_addr), .name_char(menu_name_char),
        .load_req(act_load), .mount_req(act_mount), .tape_req(act_tape),
        .mount_drv(act_drive), .drv_have(drv_have), .drv_idxs(drv_idxs), .cur_drv(cur_drv),
        .mkdisk_req(act_mkdisk), .mk_stat(mk_stat), .new_num(new_num),
        .cd_req(act_cd), .cd_up(act_cdup), .cd_home(act_cdhome), .cd_cat(act_cat),
        .fold_cat(fold_cat), .fold_depth(fold_depth), .dir_bits(cat_dir_bits),
        .cd_busy(cd_busy), .drv_listed(drv_listed), .dsk_listed(dsk_listed),
        .tape_listed(tape_listed),
        .ren_req(act_ren), .ren_keys(ren_keys), .ren_ok(ren_ok),
        .ren_err(ren_err), .ren_why(ren_why),
        .eject_req(act_eject), .forget_req(act_basic), .hard_req(act_hard || panel_hard),
        .act_idx(act_idx),
        .busy(cart_busy), .busy_wronly(cart_busy_wronly),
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
        .rec_armed(rec_armed),
        .wbuf_we(fdc_wbuf_we), .wbuf_addr(fdc_wbuf_addr), .wbuf_data(fdc_wbuf_data),
        .dsk_mounted(dsk_mounted), .dsk_idx(dsk_idx), .dsk_secs(dsk_secs),
        .buf_addr(fdc_buf_addr), .buf_data(fdc_buf_data),
        .tape_mounted(tape_mounted), .tape_idx(tape_idx), .tape_size(tape_size),
        .tape_need(tape_need), .tape_pos(tape_pos), .tape_ready(tape_ready),
        .tape_addr(tape_addr),
        .status(sd_status), .err(sd_err), .crc_err_count(sd_crc_errs)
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
    wire        tape_end;

    // What CSAVE is putting on the cassette output, decoded back into bytes
    // for sd_store to write to the tape file.
    wire [7:0]  rec_byte;
    wire        rec_stb, rec_idle, rec_armed;
    tape_record #(.CLK_HZ(27_000_000)) recorder (
        .clk(pclk), .rst_n(coco_rst_n),
        .dac(pia1_pa_out),
        .motor(pia1_cra[5] && pia1_ca2),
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
        .cas_in(cas_in), .at_end(tape_end)
    );

    menu menu_inst (
        .clk(pclk), .rst_n(rst_n),
        .btn_menu_press(s2_press), .btn_next_press(s1_press),
        .vid_cycle(vid_cycle),
        .key_menu (br_menu_press[0]),   // F12
        .key_up   (br_menu_press[1]),
        .key_down (br_menu_press[2]),
        .key_enter(br_menu_press[3]),
        .key_esc  (br_menu_press[4]),
        .key_carts(br_extra_press[3]),   // F1,  or right Ctrl
        .key_disks(br_extra_press[4]),   // F2,  or Super
        .key_tapes(br_extra_press[5]),   // F3,  or left Alt
        // F4 in either layout; Tab (bit 7) only in the natural one, because
        // in the modern layout the Pico types Tab as the right arrow.
        .key_setts(br_extra_press[6] | (br_extra_press[7] & ~kbd_modern)),
        .no_basic(no_basic),
        .key_right(br_menu_press[6]),    // Right: rename
        .key_pos(br_key_pos), .key_pos_stb(br_key_stb),
        .ren_ok(ren_ok), .ren_err(ren_err),
        .act_ren(act_ren), .ren_keys(ren_keys), .ren_edit(ren_edit),
        .ren_pos(ren_pos), .ren_fail(ren_fail),
        .n_total(n_total), .b_disk(b_disk), .b_tape(b_tape), .b_rom(b_rom),
        .b_cust(b_cust),
        .decb_loaded(decb_loaded), .dsk_mounted(dsk_mounted),
        .set_loaded(set_loaded), .set_valid(set_valid),
        .menu_open(menu_open), .level(menu_level), .sel(menu_sel),
        .folder_base(menu_fbase), .folder_files(menu_ffiles),
        .first_file(menu_first), .total_rows(menu_rows),
        .settings(settings), .set_save(set_save),
        .act_idx(act_idx), .act_load(act_load), .act_drive(act_drive),
        .act_mkdisk(act_mkdisk),
        .act_mount(act_mount), .act_tape(act_tape),
        .act_eject(act_eject),
        .dir_bits(cat_dir_bits), .fold_cat(fold_cat), .fold_depth(fold_depth),
        .cd_busy(cd_busy),
        .act_cd(act_cd), .act_cdup(act_cdup), .act_cdhome(act_cdhome), .act_cat(act_cat),
        .act_reset(act_reset), .act_hard(act_hard), .act_basic(act_basic),
        .msg(menu_msg)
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
    assign led = ~{pll_lock, coco_rst_n, menu_open, br_ok,
                   |s2_blink, |s1_blink};   // pin17 = keyboard bridge alive

endmodule

`default_nettype wire
