// ---------------------------------------------------------------------------
// vol_osd.v -- the output volume, and the indicator that appears when it moves
//
// A real CoCo has no volume control: the level is whatever the television's
// knob is set to.  This is not that -- it is an output attenuator in front of
// the 48 kHz stream, so it moves the HDMI audio and the 1-bit headphone pin
// together, which is the point.  The DAC, the multiplexer table, the filters
// and the x7 output gain are all upstream and all unchanged by it.
//
// Ten steps of about 3 dB, and the top step is a multiplier of exactly 64/64.
// That matters: at full volume the arithmetic is bit-for-bit what it was
// before this module existed, so the level the rest of the audio path was
// measured at is still the default.
//
//   level  10   9   8   7   6   5   4   3   2   1   0
//   x/64   64  45  32  23  16  11   8   6   4   3   0
//   dB      0  -3  -6  -9 -12 -15 -18 -21 -24 -27  mute
//
// The indicator is deliberately not built out of characters.  menu_overlay
// owns the shared character generator and arbitrating for it would cost more
// than the picture is worth, so this is rectangles and two compares: a
// speaker, ten segments, and a slash through the speaker when muted.
// ---------------------------------------------------------------------------

`default_nettype none

module vol_osd (
    input  wire        clk,           // 27 MHz pixel clock
    input  wire        rst_n,

    input  wire [9:0]  hcount,
    input  wire [9:0]  vcount,
    input  wire [9:0]  v_active,      // 480 or 576, so it sits above the edge

    input  wire        key_up,        // F11, one clock per press
    input  wire        key_down,      // F10
    input  wire        key_mute,      // F9

    output wire [6:0]  vol_mul,       // over 64, into coco_audio
    output reg  [3:0]  level,
    output reg         muted,

    output wire        osd_on,
    output wire [23:0] osd_rgb
);

    localparam [3:0]  VOL_MAX = 4'd10;
    localparam [25:0] SHOW_N  = 26'd43_000_000;      // about 1.6 s at 27 MHz

    reg [25:0] show;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            level <= VOL_MAX;
            muted <= 1'b0;
            show  <= 26'd0;
        end else begin
            if (show != 26'd0) show <= show - 26'd1;

            // Up and down also un-mute, which is what every other volume
            // control does and saves pressing F9 twice to get sound back.
            if (key_up) begin
                muted <= 1'b0;
                if (level != VOL_MAX) level <= level + 4'd1;
                show  <= SHOW_N;
            end else if (key_down) begin
                muted <= 1'b0;
                if (level != 4'd0) level <= level - 4'd1;
                show  <= SHOW_N;
            end else if (key_mute) begin
                muted <= ~muted;
                show  <= SHOW_N;
            end
        end
    end

    reg [6:0] mul;
    always @(*) begin
        case (level)
            4'd10:   mul = 7'd64;
            4'd9:    mul = 7'd45;
            4'd8:    mul = 7'd32;
            4'd7:    mul = 7'd23;
            4'd6:    mul = 7'd16;
            4'd5:    mul = 7'd11;
            4'd4:    mul = 7'd8;
            4'd3:    mul = 7'd6;
            4'd2:    mul = 7'd4;
            4'd1:    mul = 7'd3;
            default: mul = 7'd0;
        endcase
    end

    assign vol_mul = muted ? 7'd0 : mul;

    // --- the picture --------------------------------------------------------
    localparam [9:0] PX0 = 10'd192;                  // centred in 640
    localparam [9:0] PW  = 10'd256, PH = 10'd56;

    wire [9:0] PY0 = v_active - 10'd88;

    wire in_panel = (hcount >= PX0) && (hcount < PX0 + PW)
                 && (vcount >= PY0) && (vcount < PY0 + PH);

    wire [9:0] px = hcount - PX0;
    wire [9:0] py = vcount - PY0;

    wire on_edge = (px < 10'd2) || (px >= PW - 10'd2)
                || (py < 10'd2) || (py >= PH - 10'd2);

    // Speaker: a magnet, a cone that opens to the right, and two waves.  The
    // cone's half-height grows with x, which is one subtract and one shift.
    wire [9:0] cone_x   = px - 10'd27;
    wire [9:0] cone_h   = {1'b0, cone_x[9:1]} + 10'd4;

    wire sp_body = (px >= 10'd20) && (px < 10'd27)
                && (py >= 10'd23) && (py < 10'd33);
    wire sp_cone = (px >= 10'd27) && (px < 10'd41)
                && (py >= 10'd28 - cone_h) && (py < 10'd28 + cone_h);
    wire sp_wave = !muted
                && (((px >= 10'd46) && (px < 10'd49)
                  && (py >= 10'd22) && (py < 10'd34))
                 || ((px >= 10'd52) && (px < 10'd55)
                  && (py >= 10'd17) && (py < 10'd39)));

    wire slash = muted
              && (px >= 10'd16) && (px < 10'd58)
              && (py >= 10'd14) && (py < 10'd46)
              && (px >= py + 10'd2) && (px < py + 10'd8);

    // Ten segments on a 16-pixel pitch, so "which segment" is bits 7:4 of the
    // offset and "inside it" is bits 3:0 -- no division anywhere.
    wire [7:0] sub     = px[7:0] - 8'd80;
    wire       in_bar  = (px >= 10'd80) && (px < 10'd240)
                      && (py >= 10'd16) && (py < 10'd40);
    wire       seg_pix = in_bar && (sub[3:0] < 4'd12);
    wire       seg_lit = (sub[7:4] < level) && !muted;

    localparam [23:0] K_PANEL = 24'h141A24;
    localparam [23:0] K_EDGE  = 24'h2D7DD2;
    localparam [23:0] K_TEXT  = 24'hC8D2DC;
    localparam [23:0] K_DIM   = 24'h6B7684;
    localparam [23:0] K_OK    = 24'h5FD08A;
    localparam [23:0] K_WARN  = 24'hE8A33D;
    localparam [23:0] K_EMPTY = 24'h2A3140;

    wire icon = sp_body || sp_cone || sp_wave;

    assign osd_on  = (show != 26'd0) && in_panel;
    assign osd_rgb = on_edge ? K_EDGE
                   : slash   ? K_WARN
                   : icon    ? (muted ? K_DIM : K_TEXT)
                   : seg_pix ? (seg_lit ? K_OK : K_EMPTY)
                   :           K_PANEL;

endmodule

`default_nettype wire
