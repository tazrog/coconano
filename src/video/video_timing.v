// ---------------------------------------------------------------------------
// video_timing.v -- 720x480p59.94 (VIC 2) or 720x576p50 (VIC 17), selectable
//
// Both modes have a 27 MHz pixel clock, which is exactly the Tang Nano 20K's
// crystal, so switching between them needs no PLL change at all:
//
//   NTSC  720 + 16 + 62 + 60 = 858   480 + 9 + 6 + 30 = 525   -> 59.94 Hz
//   PAL   720 + 12 + 64 + 68 = 864   576 + 5 + 5 + 39 = 625   -> 50.00 Hz
//
// Both syncs are active low in both modes, as CEA-861 specifies.
//
// The CoCo raster is derived from whichever is running: two HDMI lines per VDG
// scanline and two HDMI pixels per VDG pixel.  That gives 262 VDG lines on
// NTSC and 312 on PAL -- which are the real field lengths -- and a 15.73 kHz
// or 15.62 kHz horizontal sync for PIA0's CA1, for free.
//
// `pal` may change at any time.  The counters simply wrap at the new totals
// from the next line, the sink loses lock for a moment and re-acquires; there
// is nothing to reset and no clock to relock.
// ---------------------------------------------------------------------------

`default_nettype none

module video_timing (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        pal,

    output reg  [9:0]  hcount,    // 0 .. h_total-1, 0 = first active pixel
    output reg  [9:0]  vcount,
    output wire [9:0]  h_total,
    output wire [9:0]  v_total,
    output wire [9:0]  v_active,
    output wire        de,
    output wire        hsync_n,
    output wire        vsync_n,
    output wire        frame_start
);

    localparam H_ACTIVE = 10'd720;

    assign h_total  = pal ? 10'd864 : 10'd858;
    assign v_total  = pal ? 10'd625 : 10'd525;
    assign v_active = pal ? 10'd576 : 10'd480;

    wire [9:0] h_sync_beg = pal ? 10'd732 : 10'd736;
    wire [9:0] h_sync_end = pal ? 10'd796 : 10'd798;
    wire [9:0] v_sync_beg = pal ? 10'd581 : 10'd489;
    wire [9:0] v_sync_end = pal ? 10'd586 : 10'd495;

    // >= rather than ==: a mode change can leave a counter past its new total,
    // and an equality test would run it all the way round the 10-bit range.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hcount <= 10'd0;
            vcount <= 10'd0;
        end else begin
            if (hcount >= h_total - 10'd1) begin
                hcount <= 10'd0;
                vcount <= (vcount >= v_total - 10'd1) ? 10'd0 : vcount + 10'd1;
            end else begin
                hcount <= hcount + 10'd1;
            end
        end
    end

    assign de          = (hcount < H_ACTIVE) && (vcount < v_active);
    assign frame_start = (hcount == 10'd0) && (vcount == 10'd0);

    // Combinational, for exactly the same reason `de` is.
    //
    // coco2_top delays de, hsync, vsync AND cx down pipelines of the same
    // depth to line them up with the VDG's three-clock pixel path -- so any
    // lag they start with here survives all the way to hdmi_tx.  `de` is
    // combinational from hcount, so it arrived aligned with cx; these two were
    // registered, so they arrived ONE PIXEL BEHIND it.
    //
    // That is not cosmetic.  On NTSC h_sync_beg is 736, which is exactly
    // DI_PRE, so a one-pixel lag put the hsync edge at cx 737 -- inside the
    // data island preamble at 736..743 -- and channel 0's control token
    // therefore changed in the middle of the preamble a sink uses to find the
    // packet.  Video could not show it: `de` was already aligned, and the
    // video preamble at 848..855 has hsync stable either way.  Perfect
    // picture, intermittently missed audio packets.
    //
    // Aligned, the whole data island sits inside the sync pulse with hsync
    // constant across it: NTSC hsync spans cx 736..797 and PAL 732..795,
    // against a preamble at 736..743 and guard-plus-data at 744..779.
    assign hsync_n = !((hcount >= h_sync_beg) && (hcount < h_sync_end));
    assign vsync_n = !((vcount >= v_sync_beg) && (vcount < v_sync_end));

endmodule

`default_nettype wire
