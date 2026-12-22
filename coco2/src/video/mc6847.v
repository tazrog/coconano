// ---------------------------------------------------------------------------
// mc6847.v -- Motorola MC6847 Video Display Generator
//
// Renders directly into the 720x480p raster: two HDMI pixels per VDG pixel and
// two HDMI lines per VDG scanline, so the VDG's 256x192 active area occupies
// 512x384 centred in the frame, with the rest painted as border.
//
// Modes (A/G from PIA1 PB7, GM2..GM0 from PB6..PB4, CSS from PB3):
//
//   A/G=0                  alphanumeric, and semigraphics-4 when the video
//                          byte has bit 7 set
//   A/G=1  GM=000  CG1      64x64  4 colour   16 B/row  x3 lines   1024 B
//          GM=001  RG1     128x64  2 colour   16 B/row  x3 lines   1024 B
//          GM=010  CG2     128x64  4 colour   32 B/row  x3 lines   2048 B
//          GM=011  RG2     128x96  2 colour   16 B/row  x2 lines   1536 B
//          GM=100  CG3     128x96  4 colour   32 B/row  x2 lines   3072 B
//          GM=101  RG3    128x192  2 colour   16 B/row  x1 line    3072 B
//          GM=110  CG6    128x192  4 colour   32 B/row  x1 line    6144 B
//          GM=111  RG6    256x192  2 colour   32 B/row  x1 line    6144 B
//
// Video fetch is a two-stage pipeline: RAM byte at +1 clock, character
// generator byte at +2.  The pixel-select index is delayed by the same two
// clocks, so alpha and graphics stay aligned without any special casing at
// character boundaries.
// ---------------------------------------------------------------------------

`default_nettype none

module mc6847 (
    input  wire        clk,
    input  wire        rst_n,

    // raster position from video_timing
    input  wire [9:0]  hcount,
    input  wire [9:0]  vcount,
    input  wire [9:0]  h_total,    // 858 on NTSC, 864 on PAL
    input  wire [9:0]  v_active,   // 480 on NTSC, 576 on PAL
    input  wire        de,

    // mode control from PIA1 port B
    input  wire        ag,          // PB7  0 = alpha/semigraphics, 1 = graphics
    input  wire [2:0]  gm,          // PB6..PB4
    input  wire        css,         // PB3  colour set select
    input  wire [1:0]  artifact,    // 0 = off, 1 = phase A, 2 = phase B
    input  wire        t1,          // 1 = MC6847T1
    input  wire        narrow,      // 1 = pillarbox for a monitor that fills 16:9

    // display memory, from the SAM
    input  wire [15:0] vdg_base,
    input  wire [2:0]  sam_v,       // SAM V0..V2: how its address counter walks
    output wire [15:0] vram_addr,
    input  wire [7:0]  vram_data,   // valid 1 clock after vram_addr

    // shared character generator
    output wire [10:0] cg_addr,
    input  wire [7:0]  cg_data,     // valid 1 clock after cg_addr

    output reg  [23:0] rgb,

    // the CPU clock, which the SAM locks to 57 E cycles per VDG line
    input  wire        e_falling,
    input  wire [5:0]  line_cyc,    // E cycles completed in this line
    output wire        line_start,  // HS falling edge, for the SAM's lock

    // sync strobes back to PIA0
    output wire        hs_n,        // CA1, 15.734 kHz
    output wire        fs_n         // CB1, 59.94 Hz field sync
);

    // -----------------------------------------------------------------------
    // MC6847 palette
    // -----------------------------------------------------------------------
    localparam [23:0] C_GREEN    = 24'h07FF00;
    localparam [23:0] C_YELLOW   = 24'hFFFF00;
    localparam [23:0] C_BLUE     = 24'h3B08FF;
    localparam [23:0] C_RED      = 24'hCC003B;
    localparam [23:0] C_BUFF     = 24'hFFFFFF;
    localparam [23:0] C_CYAN     = 24'h07E399;
    localparam [23:0] C_MAGENTA  = 24'hFF1CFF;
    localparam [23:0] C_ORANGE   = 24'hFF8100;
    localparam [23:0] C_BLACK    = 24'h000000;

    function [23:0] palette;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: palette = C_GREEN;
                3'd1: palette = C_YELLOW;
                3'd2: palette = C_BLUE;
                3'd3: palette = C_RED;
                3'd4: palette = C_BUFF;
                3'd5: palette = C_CYAN;
                3'd6: palette = C_MAGENTA;
                3'd7: palette = C_ORANGE;
            endcase
        end
    endfunction

    // -----------------------------------------------------------------------
    // VDG raster position
    //
    // 720 HDMI pixels = 360 VDG pixels; the 256 active ones start at 52.
    // 480 HDMI lines  = 240 VDG lines and 576 = 288, so the 192 active ones
    // start at 24 on NTSC and 48 on PAL -- centred either way.
    // -----------------------------------------------------------------------
    localparam H_OFF = 52;
    wire [8:0] V_OFF = (v_active[9:1] - 9'd192) >> 1;

    wire [8:0] px = hcount[9:1];
    wire [8:0] py = vcount[9:1];

    wire in_v = (py >= V_OFF) && (py < V_OFF + 9'd192);

    // -----------------------------------------------------------------------
    // Pillarbox, for a PC monitor
    //
    // A monitor is sent 640x480 (coco2_top's de_tx keeps hcount 40..679) with
    // no InfoFrame -- DVI sends none -- and one that fills its 16:9 panel with
    // it makes everything a third too wide.  Drawn narrow instead, the picture
    // is 3/4 of its usual width: the 256 VDG pixels take 384 HDMI pixels
    // rather than 512, and the 4:3 frame they sit in takes 480 of the 640,
    // black either side.  Stretched to 16:9 that is 4:3 again, the shape
    // 640x480 gives on a 4:3 screen.
    //
    // 384 is three HDMI pixels to every two VDG pixels, so VDG pixels are
    // alternately two HDMI pixels wide and one -- evened out at the output by
    // blending the middle pixel of each three (see "Horizontal
    // reconstruction"), which a monitor's scaler did not do well enough: the
    // uneven columns made text look blocky.  `px_last` marks the final HDMI pixel of a
    // VDG pixel -- what hcount[0] means in the normal 2:1 layout -- and every
    // place that used hcount[0] for that now uses it.
    // -----------------------------------------------------------------------
    localparam [9:0] N_ACT0 = 10'd168, N_ACT1 = 10'd552;   // 384 wide
    localparam [9:0] N_FRM0 = 10'd120, N_FRM1 = 10'd600;   // 480 of 640 = 4:3

    reg  [1:0] n_ph;        // 0,1 = the two-wide pixel, 2 = the one-wide one
    reg  [7:0] n_cx;
    always @(posedge clk) begin
        if (hcount == N_ACT0 - 10'd1) begin
            n_ph <= 2'd0;
            n_cx <= 8'd0;
        end else begin
            n_ph <= (n_ph == 2'd2) ? 2'd0 : n_ph + 2'd1;
            if (n_ph != 2'd0) n_cx <= n_cx + 8'd1;
        end
    end

    wire in_h = narrow ? (hcount >= N_ACT0 && hcount < N_ACT1)
                       : (px >= H_OFF && px < H_OFF + 256);
    wire active = in_h && in_v && de;
    wire in_frm = !narrow || (hcount >= N_FRM0 && hcount < N_FRM1);

    wire [7:0] cx = narrow ? n_cx : px[7:0] - H_OFF[7:0];
    wire px_last  = narrow ? (n_ph != 2'd0) : hcount[0];
    // The second HDMI pixel of the two-wide one -- blended at the output, so
    // every VDG pixel is one and a half wide; see "Horizontal reconstruction".
    wire n_mid    = narrow && active && (n_ph == 2'd1);

    // -----------------------------------------------------------------------
    // Per-mode geometry
    // -----------------------------------------------------------------------
    reg [5:0] bpr;      // bytes the VDG clocks per line (16 or 32)
    reg [3:0] vdiv;     // scanlines per address row -- the SAM's, see below
    reg       two_col;  // 1 bpp rather than 2 bpp

    // The VDG decides the pixel format and how many bytes it clocks along a
    // line; it does NOT decide which address those bytes come from.  That is
    // the SAM's address counter, and it follows the SAM's V bits.  Normally
    // V matches the VDG mode and the difference is invisible, but nothing
    // forces a program to keep them matched: Mega-Bug puts the VDG in RG6
    // (256 wide) and the SAM in V=4 (rows of 32 bytes, two lines each), which
    // is 256x96 with doubled lines.  Taking the row height from the VDG mode
    // drew 192 single rows instead -- the maze squashed to half height, twice
    // over, the lower copy being whatever lies in the next 3072 bytes.
    //
    // Derived from XRoar's mc6883.c counter chain, run in Python for all
    // sixteen V x bytes-per-line combinations:
    //
    //   V even (0,2,4,6)  HS clears the counter's low five bits, so each line
    //                     restarts at the row, and the row moves on by 32
    //                     every 12 / 3 / 2 / 1 lines -- whatever the VDG clocks.
    //   V odd  (1,3,5,7)  HS leaves bit 4 alone, so the row moves on by the
    //                     bytes the VDG clocked, every 3 / 2 / 1 / 1 lines.
    //
    // Not reproduced: V=1 or V=3 against a 32-byte VDG mode, where the SAM's
    // X divider re-reads each 16 bytes twice along the line.  No known
    // program does that.
    always @(*) begin
        if (!ag) begin
            bpr = 6'd32; two_col = 1'b0;                 // alpha / semigraphics
        end else begin
            two_col = gm[0];
            bpr = (gm == 3'b000 || (gm[0] && gm != 3'b111)) ? 6'd16 : 6'd32;
        end
        case (sam_v)
            3'd0:         vdiv = 4'd12;
            3'd1, 3'd2:   vdiv = 4'd3;
            3'd3, 3'd4:   vdiv = 4'd2;
            default:      vdiv = 4'd1;
        endcase
    end

    wire [5:0] row_step = sam_v[0] ? bpr : 6'd32;

    wire wide_row = (bpr == 6'd16);   // one byte spans 16 VDG pixels

    // -----------------------------------------------------------------------
    // Row address walk
    // -----------------------------------------------------------------------
    reg [15:0] row_base;
    reg [3:0]  sam_line;              // scanline within the SAM's address row
    reg [3:0]  row_line;              // the VDG's own character row, 0..11

    // end of a VDG scanline: the last HDMI pixel of the odd line of the pair
    wire vdg_line_end = (hcount == h_total - 10'd1) && vcount[0];

    // Two counters because they are two chips.  The character generator's
    // row is the VDG's, and it counts twelve lines from the top of the active
    // area whatever the SAM is doing; with them matched they were the same
    // count, which is why one counter used to serve for both.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row_base <= 16'd0;
            sam_line <= 4'd0;
            row_line <= 4'd0;
        end else if (!in_v) begin
            row_base <= 16'd0;
            sam_line <= 4'd0;
            row_line <= 4'd0;
        end else if (vdg_line_end) begin
            row_line <= (row_line == 4'd11) ? 4'd0 : row_line + 4'd1;
            if (sam_line >= vdiv - 4'd1) begin
                sam_line <= 4'd0;
                row_base <= row_base + {10'd0, row_step};
            end else begin
                sam_line <= sam_line + 4'd1;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Fetch pipeline
    // -----------------------------------------------------------------------
    wire [5:0] byte_off = wide_row ? {2'b00, cx[7:4]} : {1'b0, cx[7:3]};

    // --- one byte of lookahead, for artifact colour only --------------------
    // Cross-colour needs the two pixels to the RIGHT of the one being drawn,
    // and for the last two pixels of every byte those live in the next byte.
    // The display RAM is presented the same address for all sixteen clocks of
    // an eight-pixel span, so one of those clocks is spare: ask for byte+1 on
    // it and latch the answer separately.  data_q simply does not latch that
    // clock, which costs nothing because its input was constant anyway.
    //
    // Gated on the artifact mode, so the fetch in every other mode -- and the
    // character generator, which hangs off vram_data -- is bit-for-bit what
    // it was.  Latched at cx[2:0]==3 and first needed at cx_d2[2:0]==6, which
    // is three pixels of margin.
    wire art_mode = ag && (gm == 3'b111) && css && (artifact != 2'b00);
    wire la       = art_mode && (cx[2:0] == 3'd3) && px_last;

    assign vram_addr = vdg_base + row_base + {10'd0, byte_off}
                     + (la ? 16'd1 : 16'd0);

    // Character generator: 128 glyphs x 16 rows (12 used), 8 pixels wide.
    // Glyphs 0-63 are the MC6847's own set; 64-95 are the MC6847T1's
    // lowercase, from the real part's ROM.  The image lives in coco_charrom
    // and is shared with the menu.
    //
    // An MC6847T1 is NOT a 6847 that shows lowercase.  Out of the box it looks
    // exactly like one -- Color BASIC's lowercase comes out as inverse
    // uppercase -- and lowercase only appears once the program asks for it,
    // through the pins a 6847 calls INT/EXT and GM1/GM2 (XRoar's mc6847.c,
    // which follows the part):
    //
    //   GM0 (PB4)  lowercase on.  POKE 65314,16 is the CoCo 2B's poke.  Codes
    //              $00-$1F then use the lowercase glyphs, and ALL text is drawn
    //              the way normal text is (dark on green) except $20-$3F, whose
    //              T1 glyphs are stored pre-inverted and so stay inverse.
    //   GM1 (PB5)  inverse video: every character flipped.
    //   GM2 (PB6)  with GM1 clear, the border takes the text colour instead of
    //              black.
    //
    // Before, a T1 setting simply always showed $40-$5F as lowercase, which
    // turned Color BASIC's ordinary uppercase screen into lowercase text.
    // Bit 7 still means semigraphics on both parts.
    wire t1_lc  = t1 && gm[0];                 // lowercase switched on
    wire t1_low = t1_lc && !vram_data[7] && !vram_data[6] && !vram_data[5];
    // the character's inverse bit, as the T1 decides it
    wire t1_inv = (t1_lc ? (vram_data[6] || !vram_data[5]) : vram_data[6])
                ^ (t1 && gm[1]);
    assign cg_addr = t1_low ? {2'b10, vram_data[4:0], row_line}
                            : {1'b0,  vram_data[5:0], row_line};

    // vram_data is ALREADY one clock behind vram_addr -- the display RAM has a
    // registered read port.  Capturing it into a further register before the
    // character lookup pushed data_q and char_q to three clocks behind the
    // address while the pixel-select index cx_d2 stayed at two, so every
    // character was sampled half a pixel out of step: text came out ragged and
    // graphics byte boundaries tore.  Feeding vram_data straight into both
    // puts all three at exactly two clocks.
    wire [7:0] char_q = cg_data;   // glyph row for the byte in data_q
    reg [7:0] data_q;     // display byte
    reg [7:0] cx_d1, cx_d2;
    reg       act_d1, act_d2;
    reg       de_d1, de_d2;
    reg       last_d1, last_d2;
    reg       mid_d1, mid_d2;
    reg       inv_q;      // travels with data_q, so the inverse bit agrees

    // vram_data lags vram_addr by one clock, so the register that catches the
    // lookahead byte is selected by `la` delayed by one.
    reg       la_d;
    reg [7:0] next_q;

    // The colour-set samples (see "the colour set" below), declared here
    // because the artifact edges read them.
    reg [31:0] css_sr;      // this line's samples, byte 0 in the top bit
    reg [31:0] css_line;    // the previous line's, being drawn
    reg       mono_d1, mono_d2;

    always @(posedge clk) begin
        la_d <= la;
        // byte+1 -- except after the row's last byte, where byte+1 is the
        // NEXT row's first and the beam really meets the right border: buff
        // in the white set, so all ones (the border's luma).
        if (la_d) next_q <= (wide_row ? (cx_d1[7:4] == 4'd15) : (cx_d1[7:3] == 5'd31))
                           ? {8{css_line[0]}} : vram_data;
        else      data_q <= vram_data;      // unchanged input, safe to skip
        inv_q  <= t1_inv;

        cx_d1  <= cx;      cx_d2  <= cx_d1;
        act_d1 <= active;  act_d2 <= act_d1;
        de_d1  <= de && in_frm;  de_d2 <= de_d1;
        last_d1 <= px_last;      last_d2 <= last_d1;
        mid_d1  <= n_mid;        mid_d2  <= mid_d1;
    end

    // -----------------------------------------------------------------------
    // Pixel selection
    // -----------------------------------------------------------------------
    // alpha / semigraphics
    wire       sg_mode  = data_q[7];             // bit 7 set -> semigraphics 4
    wire [2:0] sg_col   = data_q[6:4];
    wire       lower    = (row_line >= 4'd6);    // bottom half of the 8x12 cell
    wire [1:0] sg_idx   = {lower, cx_d2[2]};     // 0=TL 1=TR 2=BL 3=BR
    wire       sg_on    = data_q[3 - sg_idx];

    wire       glyph_on = char_q[7 - cx_d2[2:0]] ^ inv_q;

    // graphics
    wire [2:0] bit_idx  = wide_row ? cx_d2[3:1] : cx_d2[2:0];
    wire       mono_on  = data_q[7 - bit_idx];

    // The two pixels to the LEFT of the one being drawn, taken off the same
    // mono_on that already renders correctly rather than re-deriving them from
    // the byte, so there is no second alignment to get wrong.  One shift per
    // VDG pixel.  Outside the active area they hold the left border, which in
    // the white set is buff -- all luma, a white pixel to the decode -- so the
    // first pixels of a line meet the border a television really sees, and
    // never the previous line's right-hand edge.
    always @(posedge clk) begin
        if (!act_d2)        begin mono_d1 <= css_line[31]; mono_d2 <= css_line[31]; end
        else if (last_d2)   begin mono_d2 <= mono_d1; mono_d1 <= mono_on; end
    end

    wire [1:0] pair_idx = wide_row ? cx_d2[3:2] : cx_d2[2:1];
    reg  [1:0] pair;
    always @(*) begin
        case (pair_idx)
            2'd0: pair = data_q[7:6];
            2'd1: pair = data_q[5:4];
            2'd2: pair = data_q[3:2];
            2'd3: pair = data_q[1:0];
        endcase
    end

    // -----------------------------------------------------------------------
    // Colour
    // -----------------------------------------------------------------------
    // --- the colour set, captured in real time ------------------------------
    // A CoCo's VDG draws a line as the CPU runs, so a colour-set write lands
    // on the screen where the beam is at that moment.  Dragonfire builds its
    // title screen out of that: a 57-cycle loop -- one scanline -- flips CSS
    // at the same two points on every line, and the towers are buff because
    // CSS is 1 over them and the sky is blue because it is 0 between.
    //
    // HDMI cannot follow the beam, because each VDG line is sent twice, each
    // copy in half the time, so the second copy is drawn after the CPU has
    // already moved on.  Colouring pixels by CSS as it stands when HDMI draws
    // them put every split in a different place on the two copies, and
    // neither was right.  So CSS is SAMPLED on the CPU's own clock, once per
    // E cycle -- which is exactly one byte of a 32-byte row -- across the VDG
    // line, and the whole line is then drawn from those samples.
    //
    // Where the samples sit.  XRoar's MC6847 (src/mc6847/mc6847.h, in
    // 14.318 MHz ticks, 16 to an E cycle) puts the first active byte 254
    // ticks = 15.9 E cycles after HS falls, and colours byte b by CSS as it
    // stood at the boundary of byte b-1.  tools/vdg_render.py drawn that way
    // matched a photograph of a real CoCo only with the samples five cycles
    // earlier than that, and two of those five are this 6809 core leaving
    // SYNC later than the Python model does (the core latches IRQ two E
    // edges after sampling it, as Greg Miller measured on a real part, and
    // cpu6809e.v keeps that timing exactly for this calibration's sake).  That predicted 14 for
    // byte 0: this is a calibration against real hardware, not a derivation,
    // and CSS_CYC0 is the one number to move if the splits sit a byte off.
    //
    // Samples are taken over the line and shown on the NEXT line pair, which
    // is why FS below is one line early: the CPU sees the raster one line
    // ahead of what HDMI draws, and so everything it times lands on the line
    // it meant.
    // A hardware photo at 14 showed the splits three bytes right, and 17 was
    // tried -- but the three bytes were a CPU bug, not this number: the core
    // of the time spent 6 cycles on PSHS #$00 instead of 5, and a three-line loop built on
    // it delayed everything below it.  With the core fixed, back to 14.
    localparam [5:0] CSS_CYC0 = 6'd14;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            css_sr   <= 32'd0;
            css_line <= 32'd0;
        end else begin
            if (e_falling && line_cyc >= CSS_CYC0 && line_cyc < CSS_CYC0 + 6'd32)
                css_sr <= {css_sr[30:0], css};
            if (vdg_line_end)
                css_line <= css_sr;
        end
    end

    // 16-byte modes latch once a byte, which is two samples; take the first.
    wire [4:0] css_idx = wide_row ? {cx_d2[7:4], 1'b0} : cx_d2[7:3];
    wire       css_b   = css_line[5'd31 - css_idx];

    // The MC6847's alphanumeric pair is the colour-set colour against BLACK,
    // not against a dark shade.  Color BASIC fills the screen with $60 -- a
    // space with the INV bit set -- so normal text comes out as black glyphs
    // on a green field, which is the CoCo's familiar boot screen.  Using a
    // dark green here instead renders text dark-green-on-green and the screen
    // looks nearly blank.
    wire [23:0] alpha_fg = css_b ? C_ORANGE : C_GREEN;
    wire [23:0] alpha_bg = C_BLACK;
    wire [23:0] mono_fg  = css_b ? C_BUFF     : C_GREEN;

    // --- NTSC artifact colour ------------------------------------------------
    // RG6 is the 256x192 mode the manual (4.5) calls "designed to be a black
    // and white mode": the CoCo 2 forces the modulator to emit colour burst
    // anyway, so a television decodes adjacent pixels as colour.  Which hue
    // lands where depends on burst phase, which is why CoCo games ask you to
    // reset until the colours look right -- hence the two selectable phases.
    //
    // Artifacting only arises from a black-or-white signal.  With CSS=0 the
    // mode is green on black, the green already carries chroma of its own, and
    // the picture stays green on black; so this applies in the white set only.
    //
    // This used to be a two-bit lookup on the pixel PAIR, which is four
    // colours: black, white, and the two saturated hues.  Real cross-colour
    // depends on a pixel's whole neighbourhood, so edges pick up intermediate
    // shades that a pair cannot produce, and the picture came out coarse next
    // to an emulator that models the decode.  This is the five-pixel window
    // that fixes it, derived from the decode rather than tabulated:
    //
    //   luma    the three centre pixels, 1-2-1.  A television's luma
    //           bandwidth is around 3.5 MHz against a 7.16 MHz pixel rate,
    //           which is about three taps -- five would throw away detail
    //           that a real set resolves.
    //   chroma  all five, 1-2-2-2-1 with alternating signs, because the
    //           pixel rate is exactly twice the 3.58 MHz subcarrier.
    //
    // The one thing that must not be got wrong: the subcarrier reference is
    // ABSOLUTE, fixed by burst, and does not move with the window.  So the
    // signs are keyed to the pixel's own parity, `cx_d2[0]`.  Key them to the
    // centre of the window instead and a solid artifact area comes out as
    // alternating blue and orange pixels, which averages to grey -- the exact
    // opposite of what a CoCo shows, where an alternating bit pattern is how
    // you ASK for a solid colour.  With parity, both the white pixels and the
    // black ones between them decode to the same hue, as they must.
    //
    // Checked against XRoar's independently-measured 5-bit table at the four
    // unambiguous points -- all black, all white, and both fully alternating
    // fields -- where it agrees exactly.  In between it produces the dark
    // blues, pale blues and creams that were missing; it cannot produce
    // XRoar's greens and magentas, which need a second chroma axis that a
    // pixel rate of exactly 2x subcarrier does not give you.
    wire art_on = art_mode;

    // Pixel cx_d2 + k comes from bit (15 - i - k) of {data_q, next_q}.
    wire [15:0] fwd = {data_q, next_q};
    wire [3:0]  fi  = {1'b0, cx_d2[2:0]};
    wire        m_p1 = fwd[14 - fi];        // one pixel right
    wire        m_p2 = fwd[13 - fi];        // two pixels right

    // luma 1-2-1 over (cx-1, cx, cx+1), 0..4
    wire [2:0] lum = {2'b00, mono_d1} + {1'b0, mono_on, 1'b0} + {2'b00, m_p1};

    reg [7:0] y8;
    always @(*) begin
        case (lum)
            3'd0:    y8 = 8'd0;
            3'd1:    y8 = 8'd64;
            3'd2:    y8 = 8'd128;
            3'd3:    y8 = 8'd191;
            default: y8 = 8'd255;
        endcase
    end

    // chroma 1-2-2-2-1 with alternating signs, -4..+4
    wire [3:0] c_pos = {3'b000, mono_d2} + {2'b00, mono_on, 1'b0} + {3'b000, m_p2};
    wire [3:0] c_neg = {2'b00, mono_d1, 1'b0} + {2'b00, m_p1, 1'b0};
    wire signed [4:0] t = $signed({1'b0, c_pos}) - $signed({1'b0, c_neg});

    // Burst phase, then the pixel's own parity.  Phase 1 is the sense that
    // matches XRoar's phase 0.
    wire        flip = cx_d2[0] ^ (artifact == 2'b01);
    wire signed [4:0] a = flip ? -t : t;

    // Calibrated so that a fully alternating field lands on the azure #0080FF
    // and orange #FF8000 a television really decodes, which are nothing like
    // the VDG's own blue and red: 128*(a/4) = 32a, giving R = y8 - 32a,
    // G = y8, B = y8 + 32a.  Only the two saturated hues reach the clamps.
    wire signed [10:0] y_s = $signed({3'b000, y8});             // 0..255
    wire signed [10:0] a_s = $signed({a[4], a, 5'd0});          // 32*a
    wire signed [10:0] r_s = y_s - a_s;
    wire signed [10:0] b_s = y_s + a_s;

    function [7:0] clamp8;
        input signed [10:0] v;
        begin
            clamp8 = (v < 11'sd0)   ? 8'd0
                   : (v > 11'sd255) ? 8'd255
                   :                  v[7:0];
        end
    endfunction

    wire [23:0] art_pix = {clamp8(r_s), y8, clamp8(b_s)};

    // There used to be a blend here: when CSS moved during a line, the next
    // line was drawn in the average of both colour sets, on the theory that a
    // program flipping CSS that fast wanted a television's vertical blur.
    // Dragonfire was the reason for it and was the proof it was wrong -- its
    // flips are a raster-locked horizontal split, which a television shows
    // exactly, and the blend turned the whole title screen pastel.  It only
    // ever looked like a barber pole because E ran at 57.2 cycles a line and
    // the Python model mis-timed PSHS; with both fixed the split is exact.

    // in graphics modes the border takes colour 0 of the active set
    // ... and from the captured samples, not live CSS: live, a cartridge that
    // splits the line striped both borders a different colour on every line.
    // The left border takes byte 0's sample and the right border byte 31's,
    // the nearest the capture has to when the beam is really there.
    wire        css_bdr = hcount[9] ? css_line[0] : css_line[31];
    // A T1 in text mode with GM2 set (and GM1 clear) borders in the text colour.
    wire [23:0] border  = ag ? (css_bdr ? C_BUFF : C_GREEN)
                        : (t1 && gm[2] && !gm[1]) ? (css_bdr ? C_ORANGE : C_GREEN)
                        : C_BLACK;

    reg [23:0] pixel;
    always @(*) begin
        if (!ag) begin
            if (sg_mode)      pixel = sg_on ? palette(sg_col) : C_BLACK;
            else              pixel = glyph_on ? alpha_fg : alpha_bg;
        end else if (two_col) pixel = art_on ? art_pix
                                             : (mono_on ? mono_fg : C_BLACK);
        else                  pixel = palette({css_b, pair});
    end

    // -----------------------------------------------------------------------
    // Horizontal reconstruction
    //
    // Each VDG pixel is two HDMI pixels, and emitting both identically is
    // plain nearest-neighbour scaling: a hard edge every second pixel, which
    // is the "blocky" half of the difference against an emulator drawing
    // through a filtered texture.  It is not authentic either -- a CoCo's luma
    // bandwidth is about 3.5 MHz against a 7.16 MHz pixel rate, so adjacent
    // pixels really do blend on real hardware.
    //
    // Averaging each HDMI pixel with the one before it turns the doubled
    // sequence A A B B C C into A, A, (A+B)/2, B, (B+C)/2, C -- a linear ramp
    // across each VDG pixel boundary, for one register and three adders.
    //
    // Graphics modes only.  Composite blurs text as well, but 8x12 glyphs on a
    // 256-pixel line need every edge they have, and the complaint this answers
    // was about graphics.  The extra register delays the picture by one HDMI
    // pixel -- half a VDG pixel -- against sync, which is invisible inside a
    // 52-pixel border.
    //
    // Pillarboxed (`narrow`) the same adders do a different job, in every
    // mode, text included.  There VDG pixels come out two HDMI pixels wide and
    // one, alternately -- A A B, C C D -- and a monitor scaling 640 up to 1920
    // makes that six panel pixels and three: every other column of a glyph
    // fat, the rest thin, which reads as blocky text.  Blending the middle one
    // of each three instead -- A (A+B)/2 B -- gives every VDG pixel one whole
    // HDMI pixel and half of a shared one, the same width everywhere.  That is
    // 1.5 each, exactly what 384 for 256 asks for.  The blended pixel needs the
    // one after it, so here the output is taken from rgb_d1, a pixel later.
    //
    // The unblended pixel is rgb_d1 in every mode, not rgb_raw: one 2:1 mux on
    // the 24 bits instead of three inputs.  It moves text one HDMI pixel to
    // the right on an HDMI TV, inside the same border.
    // -----------------------------------------------------------------------
    reg [23:0] rgb_raw, rgb_d1;
    reg        mid_r, mid_rd;       // n_mid, beside rgb_raw and rgb_d1

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rgb_raw <= 24'd0;
            rgb_d1  <= 24'd0;
            mid_r   <= 1'b0;
            mid_rd  <= 1'b0;
        end else begin
            rgb_raw <= act_d2 ? pixel : (de_d2 ? border : 24'd0);
            rgb_d1  <= rgb_raw;
            mid_r   <= mid_d2;
            mid_rd  <= mid_r;
        end
    end

    wire [8:0] sm_r = {1'b0, rgb_raw[23:16]} + {1'b0, rgb_d1[23:16]};
    wire [8:0] sm_g = {1'b0, rgb_raw[15:8]}  + {1'b0, rgb_d1[15:8]};
    wire [8:0] sm_b = {1'b0, rgb_raw[7:0]}   + {1'b0, rgb_d1[7:0]};

    wire blend = narrow ? mid_rd : ag;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) rgb <= 24'd0;
        else        rgb <= blend ? {sm_r[8:1], sm_g[8:1], sm_b[8:1]} : rgb_d1;
    end

    // -----------------------------------------------------------------------
    // Sync strobes to PIA0
    //
    // HS is one pulse per VDG scanline (15.734 kHz) and FS is asserted through
    // vertical blanking.  Color BASIC's IRQ handler counts FS to keep TIMER.
    // -----------------------------------------------------------------------
    // Timed as the MC6847 does it (XRoar's mc6847.h), because a cartridge that
    // paints with its CPU loop synchronises to these edges and nothing else:
    //
    //   HS  falls as a VDG line begins and is low for tWHS = 64 ticks, four E
    //       cycles.  The line begins at the first HDMI line of its pair.
    //       121 clocks rather than 120 because the SAM spends the line's first
    //       clock on a stretch, so cycle 4 starts at 121 -- and Dragonfire
    //       SYNCs on the RISING edge, so where it rises is what matters.
    //   FS  falls as the line after the last active one begins, 32 lines low.
    //       One line early here, for the reason given at the CSS capture.
    //
    // These are not where a television's sync goes -- hdmi_tx has its own --
    // they are only the timing the CPU sees.
    assign line_start = (hcount == 10'd0) && !vcount[0];
    assign hs_n = !((hcount < 10'd121) && !vcount[0]);

    wire [8:0] fs_beg = V_OFF + 9'd191;
    assign fs_n = !((py >= fs_beg) && (py < fs_beg + 9'd32));

endmodule

`default_nettype wire
