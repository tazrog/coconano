// ---------------------------------------------------------------------------
// dvi720.v -- the Monitor edition's video out: 1280x720 DVI, as the Tang09
//
// Some computer monitors will not show 720x480 or 720x576 at all -- they are
// television modes -- but every one of them takes 1280x720.  The Monitor
// edition (build_monitor.tcl) sends that, as plain DVI: no data islands, no
// InfoFrames, no HDMI audio.  The sound is on the headphone jack.
//
// The CoCo itself does not change.  It still runs off 27 MHz -- the crystal,
// directly, in this edition -- with video_timing's 480p or 576p raster, and
// this module turns that raster into 720p in a second clock domain:
//
//   vclk  74.25 MHz = 27 x 11/4    (rPLL 371.25 MHz, CLKDIV /5)
//
// Frame-locked, not frame-buffered
//   There is no room for a frame buffer -- one block RAM is all there is, for
//   a two-line buffer -- so the 720p raster is LOCKED to the CoCo's, and runs
//   in step with it line for line.  Both clocks come off the one crystal, so
//   their ratio is exact and the lock never drifts:
//
//   NTSC  source 858 x 525 at 27 MHz = 450450 clocks a frame (59.94 Hz)
//         x 11/4 = 1238737.5 vclk clocks = 750 lines of 1651.65
//         so lines are 1651 or 1652 clocks, 13 long in every 20 (a
//         Bresenham count), which is 720p at 59.94 Hz -- the CEA rate a
//         monitor sees from any 59.94 Hz source.  The 1-clock difference
//         lands in the back porch.
//   PAL   864 x 625 = 540000 clocks a frame, x 11/4 = 1485000 = 750 x 1980:
//         standard 720p50 exactly, every line 1980.
//
//   Each frame, when the CoCo finishes writing its first line, the 720p
//   counters are set to a fixed point in the back porch.  Once locked that
//   is where they already are, give or take a clock, so it moves nothing.
//
// Scaling
//   Vertically by the ratio of the two line counts, so a source line arrives
//   exactly as fast as the output wants one and two lines of buffer always
//   suffice: x10/7 on NTSC (480 lines -> 686) and x6/5 on PAL (576 -> 691),
//   centred in the 720.  Each output line shows whichever source line was
//   most recently completed when it started, which is nearest-neighbour.
//   Horizontally x1.5 (ASPECT 4:3: 640 -> 960, pillarboxed in black, three
//   output pixels to each VDG pixel) or x2 (ASPECT 16:9: 640 -> 1280).  The
//   640 is the middle of the 720 -- the same crop the PC MONITOR mode makes.
//
// What is buffered
//   Only the CoCo's picture and everything drawn over it, which is hcount
//   104..615: 512 pixels a line, RGB666, two lines = 1024 x 18 = one block.
//   The border either side (hcount 40..103 and 616..679) is one colour a
//   side, which the VDG decides per line (mc6847's css_bdr), so it is kept as
//   two registers a line rather than 128 RAM words.  The menu (120..599) and
//   the volume panel (192..447) are inside the picture window.
//
// Why two lines are enough
//   A source line is complete at hcount 661 (after the right border sample)
//   and is read during output lines that START before the next one is
//   complete -- at most 31.8 us later -- and each output line reads its
//   picture in under 14 us from hcount 128 or 256.  The line written two
//   later into the same slot starts at its own hcount 104, 67 us after the
//   first one began: over 7 us clear of the last read, at the worst phase.
//   The lock point is chosen half way between the moments at which line
//   completions fall relative to output line starts (1/7 of a line apart on
//   NTSC, 1/5 on PAL) so the latch at each output line start never races one.
// ---------------------------------------------------------------------------

`default_nettype none

module dvi720 (
    // --- the CoCo's side: 27 MHz -----------------------------------------
    input  wire        pclk,
    input  wire        prst_n,
    input  wire        pal,          // 576p50 source -> 720p50
    input  wire        aspect16,     // 0 = 4:3 pillarboxed, 1 = fill
    input  wire [9:0]  cx,           // source raster position, aligned with rgb
    input  wire [9:0]  cy,
    input  wire [9:0]  v_active,
    input  wire [23:0] rgb,

    // --- the monitor's side ---------------------------------------------
    input  wire        vclk,         // 74.25 MHz
    input  wire        fclk,         // 371.25 MHz, vclk x5 (CLKDIV)
    input  wire        vrst_n,       // asynchronous; released in here

    output wire        tmds_clk_p,
    output wire        tmds_clk_n,
    output wire [2:0]  tmds_d_p,
    output wire [2:0]  tmds_d_n
);

    // =======================================================================
    // Write side (pclk)
    // =======================================================================
    localparam [9:0] PIC0  = 10'd104;   // picture window, source hcount
    localparam [9:0] PIC1  = 10'd616;
    localparam [9:0] BDR_L = 10'd60;    // where each border's colour is taken
    localparam [9:0] BDR_R = 10'd660;
    localparam [9:0] DONE  = 10'd661;   // the line is complete

    wire        src_line = (cy < v_active);
    wire [17:0] px666    = {rgb[23:18], rgb[15:10], rgb[7:2]};
    wire [9:0]  wx       = cx - PIC0;

    reg [17:0] lbuf [0:1023];
    always @(posedge pclk)
        if (src_line && cx >= PIC0 && cx < PIC1)
            lbuf[{cy[0], wx[8:0]}] <= px666;

    reg [17:0] bdr_l0, bdr_l1, bdr_r0, bdr_r1;
    reg        done_slot;               // the slot of the last complete line
    reg        frame_tgl;               // toggles as line 0 completes
    always @(posedge pclk or negedge prst_n) begin
        if (!prst_n) begin
            bdr_l0 <= 18'd0; bdr_l1 <= 18'd0; bdr_r0 <= 18'd0; bdr_r1 <= 18'd0;
            done_slot <= 1'b0;
            frame_tgl <= 1'b0;
        end else if (src_line) begin
            if (cx == BDR_L) begin
                if (cy[0]) bdr_l1 <= px666; else bdr_l0 <= px666;
            end
            if (cx == BDR_R) begin
                if (cy[0]) bdr_r1 <= px666; else bdr_r0 <= px666;
            end
            if (cx == DONE) begin
                done_slot <= cy[0];
                if (cy == 10'd0) frame_tgl <= ~frame_tgl;
            end
        end
    end

    // =======================================================================
    // Read side (vclk)
    // =======================================================================
    reg [1:0] rst_s;
    always @(posedge vclk or negedge vrst_n)
        if (!vrst_n) rst_s <= 2'b00;
        else         rst_s <= {rst_s[0], 1'b1};
    wire rst_n = rst_s[1];

    // Into vclk.  pal and aspect16 are settings, done_slot changes once a
    // source line (31.8 us), frame_tgl once a frame: two flops each.
    reg [1:0] pal_s, asp_s, slot_s;
    reg [2:0] frm_s;
    always @(posedge vclk) begin
        pal_s  <= {pal_s[0],  pal};
        asp_s  <= {asp_s[0],  aspect16};
        slot_s <= {slot_s[0], done_slot};
        frm_s  <= {frm_s[1:0], frame_tgl};
    end
    wire v_pal  = pal_s[1];
    wire v_wide = asp_s[1];
    wire lock   = frm_s[2] ^ frm_s[1];

    // --- 720p timing -------------------------------------------------------
    //            active  front  sync  back   total
    //   NTSC     1280    110    40    221/222  1651/1652
    //   PAL      1280    440    40    220      1980
    //   lines     720      5     5     20       750
    // Syncs are active high, as CEA-861 has them for 720p.
    reg [10:0] hc;
    reg [9:0]  vc;
    reg [4:0]  acc;                     // Bresenham: 13 long lines in 20
    reg        long_ln;
    wire [10:0] h_last = v_pal ? 11'd1979 : (long_ln ? 11'd1651 : 11'd1650);

    // The lock point: D clocks before the line that shows source line 0.
    // NTSC D = 118 (half of 1/7 line), PAL D = 198 (half of 1/5).
    localparam [9:0]  O_TOP_N = 10'd17, O_TOP_P = 10'd14;   // first picture line
    localparam [9:0]  O_N_N   = 10'd686, O_N_P  = 10'd691;  // picture lines
    wire [10:0] h_lock = v_pal ? 11'd1781 : 11'd1532;
    wire [9:0]  o_top  = v_pal ? O_TOP_P : O_TOP_N;
    wire [9:0]  o_end  = o_top + (v_pal ? O_N_P : O_N_N);

    always @(posedge vclk or negedge rst_n) begin
        if (!rst_n) begin
            hc <= 11'd0; vc <= 10'd0; acc <= 5'd0; long_ln <= 1'b0;
        end else if (lock) begin
            hc <= h_lock;
            vc <= o_top - 10'd1;
        end else if (hc >= h_last) begin
            hc <= 11'd0;
            vc <= (vc >= 10'd749) ? 10'd0 : vc + 10'd1;
            if (acc >= 5'd7) begin acc <= acc - 5'd7;  long_ln <= 1'b1; end
            else             begin acc <= acc + 5'd13; long_ln <= 1'b0; end
        end else begin
            hc <= hc + 11'd1;
        end
    end

    wire [10:0] hs0 = v_pal ? 11'd1720 : 11'd1390;
    wire de0 = (hc < 11'd1280) && (vc < 10'd720);
    wire hs0_on = (hc >= hs0) && (hc < hs0 + 11'd40);
    wire vs0_on = (vc >= 10'd725) && (vc < 10'd730);

    // --- which source line, and its borders: latched at each line start ---
    reg        rd_slot;
    reg [17:0] rd_bl, rd_br;
    reg        row_on;
    always @(posedge vclk) begin
        if (hc == 11'd0) begin
            rd_slot <= slot_s[1];
            // stable here: written at the line's hcount 60 / 660, and not
            // again until two source lines later (see the header)
            rd_bl   <= slot_s[1] ? bdr_l1 : bdr_l0;
            rd_br   <= slot_s[1] ? bdr_r1 : bdr_r0;
            row_on  <= (vc >= o_top) && (vc < o_end);
        end
    end

    // --- horizontal: picture address, x1.5 or x2 ---------------------------
    wire [10:0] c0 = v_wide ? 11'd0    : 11'd160;    // content: picture + borders
    wire [10:0] c1 = v_wide ? 11'd1280 : 11'd1120;
    wire [10:0] p0 = v_wide ? 11'd128  : 11'd256;    // picture
    wire [10:0] p1 = v_wide ? 11'd1152 : 11'd1024;

    // ax is the buffer address for pixel hc: floor(2k/3) or floor(k/2) for
    // the k'th pixel of the picture.
    reg [8:0] ax;
    reg [1:0] ph;
    always @(posedge vclk) begin
        if (hc == p0 - 11'd1) begin
            ax <= 9'd0; ph <= 2'd0;
        end else if (v_wide) begin
            ph <= {1'b0, ~ph[0]};
            if (ph[0]) ax <= ax + 9'd1;
        end else begin
            ph <= (ph == 2'd2) ? 2'd0 : ph + 2'd1;
            if (ph != 2'd0) ax <= ax + 9'd1;
        end
    end

    // stage 1: the buffer read, and the regions for the same pixel
    reg [17:0] q;
    reg        s1_de, s1_hs, s1_vs, s1_cont, s1_pic, s1_left;
    always @(posedge vclk) begin
        q       <= lbuf[{rd_slot, ax}];
        s1_de   <= de0;
        s1_hs   <= hs0_on;
        s1_vs   <= vs0_on;
        s1_cont <= row_on && (hc >= c0) && (hc < c1);
        s1_pic  <= row_on && (hc >= p0) && (hc < p1);
        s1_left <= (hc < p0);
    end

    // stage 2: the pixel
    reg [17:0] pix;
    reg        s2_de, s2_hs, s2_vs;
    always @(posedge vclk) begin
        pix   <= !s1_cont ? 18'd0 : s1_pic ? q : s1_left ? rd_bl : rd_br;
        s2_de <= s1_de;
        s2_hs <= s1_hs;
        s2_vs <= s1_vs;
    end

    wire [7:0] red   = {pix[17:12], pix[17:16]};
    wire [7:0] green = {pix[11:6],  pix[11:10]};
    wire [7:0] blue  = {pix[5:0],   pix[5:4]};

    // =======================================================================
    // TMDS: video and control periods only -- hdmi_tx.v's encoder, with the
    // island inputs tied off so synthesis drops them
    // =======================================================================
    wire [2:0] mode = s2_de ? 3'd1 : 3'd0;
    wire [9:0] t0, t1, t2;
    hdmi_channel #(.CN(0)) ch0 (.clk(vclk), .rst_n(rst_n), .mode(mode),
        .video(blue),  .island(4'd0), .ctl({s2_vs, s2_hs}), .tmds(t0));
    hdmi_channel #(.CN(1)) ch1 (.clk(vclk), .rst_n(rst_n), .mode(mode),
        .video(green), .island(4'd0), .ctl(2'b00), .tmds(t1));
    hdmi_channel #(.CN(2)) ch2 (.clk(vclk), .rst_n(rst_n), .mode(mode),
        .video(red),   .island(4'd0), .ctl(2'b00), .tmds(t2));

    wire reset = ~rst_n;
    wire ser_clk, s0, s1, s2;
    OSER10 ser_c (.Q(ser_clk), .PCLK(vclk), .FCLK(fclk), .RESET(reset),
        .D0(1'b0), .D1(1'b0), .D2(1'b0), .D3(1'b0), .D4(1'b0),
        .D5(1'b1), .D6(1'b1), .D7(1'b1), .D8(1'b1), .D9(1'b1));
    OSER10 ser_0 (.Q(s0), .PCLK(vclk), .FCLK(fclk), .RESET(reset),
        .D0(t0[0]), .D1(t0[1]), .D2(t0[2]), .D3(t0[3]), .D4(t0[4]),
        .D5(t0[5]), .D6(t0[6]), .D7(t0[7]), .D8(t0[8]), .D9(t0[9]));
    OSER10 ser_1 (.Q(s1), .PCLK(vclk), .FCLK(fclk), .RESET(reset),
        .D0(t1[0]), .D1(t1[1]), .D2(t1[2]), .D3(t1[3]), .D4(t1[4]),
        .D5(t1[5]), .D6(t1[6]), .D7(t1[7]), .D8(t1[8]), .D9(t1[9]));
    OSER10 ser_2 (.Q(s2), .PCLK(vclk), .FCLK(fclk), .RESET(reset),
        .D0(t2[0]), .D1(t2[1]), .D2(t2[2]), .D3(t2[3]), .D4(t2[4]),
        .D5(t2[5]), .D6(t2[6]), .D7(t2[7]), .D8(t2[8]), .D9(t2[9]));

    ELVDS_OBUF ob_c (.I(ser_clk), .O(tmds_clk_p),  .OB(tmds_clk_n));
    ELVDS_OBUF ob_0 (.I(s0),      .O(tmds_d_p[0]), .OB(tmds_d_n[0]));
    ELVDS_OBUF ob_1 (.I(s1),      .O(tmds_d_p[1]), .OB(tmds_d_n[1]));
    ELVDS_OBUF ob_2 (.I(s2),      .O(tmds_d_p[2]), .OB(tmds_d_n[2]));

endmodule

`default_nettype wire
