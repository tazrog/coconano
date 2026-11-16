// ---------------------------------------------------------------------------
// pillarbox.v -- the picture at 3/4 width, for a PC monitor in 4:3
// ---------------------------------------------------------------------------
// A PC MONITOR is sent 640x480 DVI (coco3_top's de_tx keeps hcount 40..679)
// with no InfoFrame, and one that fills its 16:9 panel with it makes
// everything a third too wide.  So with ASPECT at 4:3 the FPGA draws the
// picture narrow instead: 3/4 of its width, centred in a 4:3 frame of 480
// that is black either side.  Stretched to 16:9 that is 4:3 again.
//
// The CoCo 2 core does this inside its VDG, which only ever has one pixel
// width to deal with.  The GIME has five, so here it is done to the FINISHED
// picture: each HDMI line is written into a line buffer as it is drawn, and
// the line after reads it back squeezed, four source pixels to three:
//
//     P0 P1 P2 P3  ->  P0, (P1 + P2) / 2, P3
//
// For the CoCo's doubled pixels -- A A B B -- that is A, (A+B)/2, B: every
// CoCo pixel one and a half HDMI pixels wide, the same width everywhere,
// exactly what the CoCo 2 core draws.  Reading a line late costs nothing to
// see: every picture line is sent twice, so the pair simply starts one HDMI
// line lower.
//
// Source pixels 40..679 become output 120..599.  The middle pixel reads two
// source pixels at once, so the buffer is held twice, one read port each, and
// both copies are ping-ponged by line: 4 block RAMs, of which this part has
// plenty since the 512K moved to the SDRAM.
//
// Timing: `rgb_in` is the picture three clocks behind hcount, as gime_video
// makes it, written at its own position `wx` / `wy`.  `rgb_out` is the same
// three clocks behind, so it drops into the same place in coco3_top.
// ---------------------------------------------------------------------------
`default_nettype none

module pillarbox (
    input  wire        clk,
    input  wire [9:0]  hcount,     // where the raster is now
    input  wire [9:0]  vcount,
    input  wire [9:0]  wx,         // where rgb_in belongs: hcount 3 clocks ago
    input  wire [9:0]  wy,
    input  wire [23:0] rgb_in,
    output reg  [23:0] rgb_out
);
    // --- write: source pixels 40..679 of every line, into bank wy[0] ---------
    reg [23:0] buf_a [0:1279];
    reg [23:0] buf_b [0:1279];

    wire        w_in   = (wx >= 10'd40) && (wx < 10'd680);
    wire [9:0]  w_off  = wx - 10'd40;
    wire [10:0] w_addr = wy[0] ? {1'b0, w_off} + 11'd640 : {1'b0, w_off};

    always @(posedge clk) begin
        if (w_in) begin
            buf_a[w_addr] <= rgb_in;
            buf_b[w_addr] <= rgb_in;
        end
    end

    // --- read: output pixels 120..599, from the OTHER bank ------------------
    // k = hcount - 120 = 3q + r, and the source is 4q + {0; 1 and 2; 3}.
    // Counted rather than divided.
    reg  [1:0] r;
    reg  [9:0] s4;            // 4q, the source offset of this group of three
    wire       r_on = (hcount >= 10'd120) && (hcount < 10'd600);

    always @(posedge clk) begin
        if (hcount == 10'd119) begin
            r  <= 2'd0;
            s4 <= 10'd0;
        end else if (r_on) begin
            if (r == 2'd2) begin
                r  <= 2'd0;
                s4 <= s4 + 10'd4;
            end else begin
                r  <= r + 2'd1;
            end
        end
    end

    // Read the bank written on the previous line.
    wire        rbank = ~vcount[0];
    wire [9:0]  ra    = s4 + ((r == 2'd0) ? 10'd0 : (r == 2'd1) ? 10'd1 : 10'd3);
    wire [9:0]  rb    = s4 + 10'd2;
    wire [10:0] a_addr = rbank ? {1'b0, ra} + 11'd640 : {1'b0, ra};
    wire [10:0] b_addr = rbank ? {1'b0, rb} + 11'd640 : {1'b0, rb};

    // stage 1: the reads
    reg [23:0] qa, qb;
    reg        on1, mid1;
    always @(posedge clk) begin
        qa   <= buf_a[a_addr];
        qb   <= buf_b[b_addr];
        on1  <= r_on;
        mid1 <= r_on && (r == 2'd1);
    end

    // stage 2: the middle pixel of three is the average of two
    wire [8:0] sm_r = {1'b0, qa[23:16]} + {1'b0, qb[23:16]};
    wire [8:0] sm_g = {1'b0, qa[15:8]}  + {1'b0, qb[15:8]};
    wire [8:0] sm_b = {1'b0, qa[7:0]}   + {1'b0, qb[7:0]};

    reg [23:0] px2;
    always @(posedge clk)
        px2 <= !on1 ? 24'd0 : mid1 ? {sm_r[8:1], sm_g[8:1], sm_b[8:1]} : qa;

    // stage 3
    always @(posedge clk) rgb_out <= px2;

endmodule

`default_nettype wire
