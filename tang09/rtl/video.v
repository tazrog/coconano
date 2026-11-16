// ---------------------------------------------------------------------------
// video.v -- the Tang09 display: 1280x720p60, four layers, one palette
//
// Raster: CEA-861 VIC 4, 1280x720 at 60 Hz, 74.25 MHz pixel clock.
//     H  1280 active + 110 front porch + 40 sync + 220 back porch = 1650
//     V   720 active +   5 front porch +  5 sync +  20 back porch =  750
//     Both syncs positive.
//
// Layers, front to back (everything is a palette index until the very end):
//     1  sprites flagged ABOVE TEXT
//     2  text foreground
//     3  sprites
//     4  text background (attribute bg 0 is see-through when VCTRL.TRANSP)
//     5  bitmap
//     6  backdrop colour
//
// Bitmap: in SDRAM, at BM_BASE with BM_STRIDE bytes per line, fetched one
//   line ahead into a ping-pong line buffer.  Depth 8, 4, 2 or 1 bit per
//   pixel, and pixel size 1, 2, 4 or 8, so 1280x720 down to 160x90.
//   Pixels are packed big-endian within a byte (leftmost pixel in the top
//   bits).  Bytes are in address order.
//
// Text: 160 x 45 cells of 8 x 16 (or 80 x 45 cells of 16 x 16 with VCTRL.WIDE),
//   in on-chip RAM.  Cell (row, col) is at row*160 + col in the character and
//   attribute planes; TXT_SCROLL picks which stored row is shown at the top, so
//   scrolling the whole screen is one register write.
//
// Sprites: 32, each 16 x 16 at 8 bits per pixel (or 32 x 32 magnified), from 64
//   patterns in on-chip RAM.  Colour 0 is transparent; sprite 0 is in front.
//   Rendered a line ahead into a line buffer that clears itself as it is shown.
//
// Two clocks: the CPU side (VRAM port, SDRAM line fetch) runs on sysclk, and
// everything that makes pixels on pclk.  The RAMs are dual-clock, which is
// where the crossing happens; the control registers are quasi-static.
// ---------------------------------------------------------------------------

`default_nettype none

module video (
    input  wire        pclk,
    input  wire        prst_n,
    input  wire        sysclk,
    input  wire        srst_n,

    // registers (written on sysclk, quasi-static here)
    input  wire [7:0]  vmode,        // 7 TEXT 6 BITMAP 5 SPRITES 3:2 depth 1:0 scale
    input  wire [7:0]  vctrl,        // 0 WIDE 1 TRANSP 4 AUTOATTR
    input  wire [22:0] bm_base,
    input  wire [15:0] bm_stride,
    input  wire [7:0]  bm_palhi,
    input  wire [7:0]  txt_pal,
    input  wire [7:0]  backdrop,
    input  wire [7:0]  txt_scroll,
    input  wire [7:0]  cur_row,
    input  wire [7:0]  cur_col,
    input  wire [7:0]  cur_ctl,      // 0 on 1 blink 2 block
    input  wire [7:0]  txt_attr,
    input  wire [9:0]  raster_line,

    // VRAM port, sysclk
    input  wire [15:0] vaddr,
    input  wire        vwe,
    input  wire [7:0]  vwdata,
    output reg  [7:0]  vrdata,

    // SDRAM video port, sysclk
    output reg         v_req,
    output reg  [22:5] v_addr,
    input  wire        v_ack,
    input  wire        v_dvalid,
    input  wire [31:0] v_data,

    // status, sysclk
    output wire        vbl_stb,      // one sysclk at the start of vertical blank
    output wire        ras_stb,      // one sysclk when the raster line starts
    output wire        in_vblank,
    output wire        in_hblank,

    // to the HDMI transmitter, pclk
    output wire [10:0] cx,
    output wire [10:0] cy,
    output reg  [7:0]  red,
    output reg  [7:0]  green,
    output reg  [7:0]  blue,
    output wire        de,
    output wire        hsync_n,
    output wire        vsync_n
);

    // =======================================================================
    // raster timing
    // =======================================================================
    localparam H_ACT = 11'd1280, H_TOT = 11'd1650, H_SB = 11'd1390, H_SE = 11'd1430;
    localparam V_ACT = 11'd720,  V_TOT = 11'd750,  V_SB = 11'd725,  V_SE = 11'd730;

    reg [10:0] hc, vc;
    always @(posedge pclk or negedge prst_n) begin
        if (!prst_n) begin
            hc <= 11'd0; vc <= 11'd0;
        end else if (hc == H_TOT - 11'd1) begin
            hc <= 11'd0;
            vc <= (vc == V_TOT - 11'd1) ? 11'd0 : vc + 11'd1;
        end else hc <= hc + 11'd1;
    end

    wire de0 = (hc < H_ACT) && (vc < V_ACT);
    wire hs0 = (hc >= H_SB) && (hc < H_SE);
    wire vs0 = (vc >= V_SB) && (vc < V_SE);

    reg [7:0] frame;
    always @(posedge pclk or negedge prst_n)
        if (!prst_n) frame <= 8'd0;
        else if (hc == 11'd0 && vc == V_ACT) frame <= frame + 8'd1;

    // the pipeline is five clocks deep; delay everything that goes with it
    localparam PD = 5;
    reg [PD-1:0] de_d, hs_d, vs_d;
    reg [10:0]   cx_d [0:PD-1];
    reg [10:0]   cy_d [0:PD-1];
    integer k;
    always @(posedge pclk) begin
        de_d <= {de_d[PD-2:0], de0};
        hs_d <= {hs_d[PD-2:0], hs0};
        vs_d <= {vs_d[PD-2:0], vs0};
        cx_d[0] <= hc; cy_d[0] <= vc;
        for (k = 1; k < PD; k = k + 1) begin
            cx_d[k] <= cx_d[k-1]; cy_d[k] <= cy_d[k-1];
        end
    end
    assign de      = de_d[PD-1];
    assign hsync_n = ~hs_d[PD-1];
    assign vsync_n = ~vs_d[PD-1];
    assign cx      = cx_d[PD-1];
    assign cy      = cy_d[PD-1];

    // =======================================================================
    // mode decode (pclk)
    // =======================================================================
    wire       txt_en = vmode[7];
    wire       bm_en  = vmode[6];
    wire       spr_en = vmode[5];
    wire [1:0] bpp    = vmode[3:2];      // 0=8 1=4 2=2 3=1 bits per pixel
    wire [1:0] scale  = vmode[1:0];      // pixel size 1, 2, 4, 8
    wire       wide   = vctrl[0];
    wire       transp = vctrl[1];

    // =======================================================================
    // bitmap line fetch request (pclk -> sysclk)
    // =======================================================================
    // At the end of the active part of line vc, the buffer that line used is
    // free, and it is the one display line vc+2 will use.
    reg        f_tgl;
    reg [9:0]  f_line;
    wire [10:0] t2  = (vc + 11'd2 >= V_TOT) ? vc + 11'd2 - V_TOT : vc + 11'd2;
    wire [3:0]  smask = (4'd1 << scale) - 4'd1;
    always @(posedge pclk or negedge prst_n) begin
        if (!prst_n) begin
            f_tgl <= 1'b0; f_line <= 10'd0;
        end else if (hc == H_ACT && bm_en && t2 < V_ACT && (t2[3:0] & smask) == 4'd0) begin
            f_line <= t2[9:0] >> scale;
            f_tgl  <= ~f_tgl;
        end
    end

    // --- sysclk side --------------------------------------------------------
    reg [2:0]  f_sync;
    reg [9:0]  f_line_s;
    reg [22:0] f_cur;
    reg [5:0]  f_left;
    reg [8:0]  f_wptr;
    reg        f_buf;
    reg        f_start;
    wire [3:0] f_shift = {2'b00, vmode[3:2]} + {2'b00, vmode[1:0]};
    wire [10:0] f_bytes = 11'd1280 >> f_shift;
    wire [5:0]  f_bursts = (f_bytes + 11'd31) >> 5;
    wire [25:0] f_off = f_line_s * bm_stride;

    always @(posedge sysclk or negedge srst_n) begin
        if (!srst_n) begin
            f_sync <= 3'd0; v_req <= 1'b0; f_left <= 6'd0; f_wptr <= 9'd0;
            f_buf <= 1'b0; f_start <= 1'b0; f_line_s <= 10'd0; f_cur <= 23'd0;
            v_addr <= 18'd0;
        end else begin
            f_sync  <= {f_sync[1:0], f_tgl};
            f_start <= 1'b0;
            if (f_sync[2] != f_sync[1]) begin
                f_line_s <= f_line;          // stable since before the toggle
                f_start  <= 1'b1;
            end
            if (f_start) begin
                f_cur  <= {bm_base[22:5], 5'd0} + {f_off[22:5], 5'd0};
                f_left <= f_bursts;
                f_buf  <= f_line_s[0];
                f_wptr <= 9'd0;
                v_req  <= 1'b0;
            end else if (f_left != 6'd0) begin
                v_req  <= 1'b1;
                v_addr <= f_cur[22:5];
                if (v_ack) begin
                    f_cur  <= f_cur + 23'd32;
                    f_left <= f_left - 6'd1;
                    v_addr <= f_cur[22:5] + 18'd1;
                    if (f_left == 6'd1) v_req <= 1'b0;
                end
            end else v_req <= 1'b0;
            if (v_dvalid) f_wptr <= f_wptr + 9'd1;
        end
    end

    // line buffer: two lines of 512 words, written on sysclk, read on pclk
    reg [31:0] lbuf [0:1023];
    always @(posedge sysclk)
        if (v_dvalid) lbuf[{f_buf, f_wptr}] <= v_data;

    // =======================================================================
    // stage 0: addresses
    // =======================================================================
    // bitmap
    wire [9:0]  bml    = vc[9:0] >> scale;
    wire [10:0] px     = hc >> scale;
    // byte index of pixel px for each depth
    reg  [10:0] byte_i;
    always @(*) begin
        case (bpp)
            2'd0: byte_i = px;
            2'd1: byte_i = px >> 1;
            2'd2: byte_i = px >> 2;
            default: byte_i = px >> 3;
        endcase
    end
    reg [31:0] lb_q;
    always @(posedge pclk) lb_q <= lbuf[{bml[0], byte_i[10:2]}];

    // text
    reg  [12:0] line_base;          // stored row of this display line * 160
    wire [10:0] nv   = (vc == V_TOT - 11'd1) ? 11'd0 : vc + 11'd1;
    wire [5:0]  nrow = nv[9:4];
    wire [6:0]  srow = {1'b0, nrow} + {1'b0, (txt_scroll >= 8'd45) ? 6'd0 : txt_scroll[5:0]};
    wire [5:0]  rrow = (srow >= 7'd45) ? srow - 7'd45 : srow[5:0];
    always @(posedge pclk)
        if (hc == 11'd1300) line_base <= {rrow, 7'd0} + {2'b00, rrow, 5'd0};

    wire [7:0]  tcol  = wide ? {1'b0, hc[10:4]} : hc[10:3];
    wire [12:0] taddr = line_base + {5'd0, tcol};

    reg [7:0] tchar [0:8191];
    reg [7:0] tattr [0:8191];
    reg [7:0] font  [0:4095];
    reg [7:0] tc_q, ta_q, fn_q;
    always @(posedge pclk) begin
        tc_q <= tchar[taddr];
        ta_q <= tattr[taddr];
    end

    // sprite line buffers: three in rotation, so no RAM is ever read and
    // written through one port (this part's dual-port RAM has no
    // read-before-write mode).  On line vc, buffer vc%3 is shown, (vc+1)%3 is
    // rendered for the next line, and (vc+2)%3 -- the one shown last line --
    // is cleared, one pixel a clock.  750 lines is a multiple of 3, so the
    // rotation carries over frames unchanged.
    reg  [1:0] lb3;                     // vc % 3
    always @(posedge pclk or negedge prst_n)
        if (!prst_n) lb3 <= 2'd0;
        else if (hc == H_TOT - 11'd1)
            lb3 <= (vc == V_TOT - 11'd1) ? 2'd0 : (lb3 == 2'd2 ? 2'd0 : lb3 + 2'd1);
    wire [1:0] clr_buf = (lb3 == 2'd0) ? 2'd2 : lb3 - 2'd1;
    wire       clr_on  = hc < H_ACT;

    reg  [8:0] slb0 [0:1279];
    reg  [8:0] slb1 [0:1279];
    reg  [8:0] slb2 [0:1279];
    reg  [8:0] sq0, sq1, sq2;
    wire [10:0] srd = (hc < H_ACT) ? hc : 11'd0;
    always @(posedge pclk) begin sq0 <= slb0[srd]; sq1 <= slb1[srd]; sq2 <= slb2[srd]; end
    reg  [1:0] lb3_1;
    always @(posedge pclk) lb3_1 <= lb3;
    wire [8:0] sp_q = (lb3_1 == 2'd0) ? sq0 : (lb3_1 == 2'd1) ? sq1 : sq2;

    // stage 0 -> 1 registers
    reg [10:0] px1;
    reg [3:0]  fr1;
    reg [2:0]  xb1;
    reg [7:0]  col1;
    reg [5:0]  row1;
    always @(posedge pclk) begin
        px1  <= px;
        fr1  <= vc[3:0];
        xb1  <= wide ? hc[3:1] : hc[2:0];
        col1 <= tcol;
        row1 <= vc[9:4];
    end

    // =======================================================================
    // stage 1: font lookup, bitmap pixel select
    // =======================================================================
    always @(posedge pclk) fn_q <= font[{tc_q, fr1}];

    reg [7:0] bm_b;
    always @(*) begin
        case (bpp)
            2'd0: bm_b = lb_q[{px1[1:0], 3'b000} +: 8];
            2'd1: bm_b = lb_q[{px1[2:1], 3'b000} +: 8];
            2'd2: bm_b = lb_q[{px1[3:2], 3'b000} +: 8];
            default: bm_b = lb_q[{px1[4:3], 3'b000} +: 8];
        endcase
    end
    reg [7:0] bm_idx;
    always @(*) begin
        case (bpp)
            2'd0: bm_idx = bm_b;
            2'd1: bm_idx = {bm_palhi[7:4], px1[0] ? bm_b[3:0] : bm_b[7:4]};
            2'd2: bm_idx = {bm_palhi[7:2], bm_b[{~px1[1:0], 1'b0} +: 2]};
            default: bm_idx = {bm_palhi[7:1], bm_b[~px1[2:0]]};
        endcase
    end

    reg [7:0] bm2, ta2, col2;
    reg [8:0] sp2;
    reg [2:0] xb2;
    reg [3:0] fr2;
    reg [5:0] row2;
    always @(posedge pclk) begin
        bm2 <= bm_idx; ta2 <= ta_q; sp2 <= sp_q; xb2 <= xb1; fr2 <= fr1;
        col2 <= col1; row2 <= row1;
    end

    // =======================================================================
    // stage 2: compose
    // =======================================================================
    wire tbit  = fn_q[~xb2];
    wire blink_on = !cur_ctl[1] || frame[5];
    wire in_cur = cur_ctl[0] && blink_on && (row2 == cur_row[5:0]) && (col2 == cur_col) &&
                  (cur_ctl[2] || fr2 >= 4'd14);
    wire fg_on  = txt_en && (tbit ^ in_cur);
    wire bg_on  = txt_en && !(transp && ta2[7:4] == 4'd0);
    wire sp_on  = sp2[7:0] != 8'd0;
    wire [7:0] fg_idx = {txt_pal[7:4], ta2[3:0]};
    wire [7:0] bg_idx = {txt_pal[7:4], ta2[7:4]};

    reg [7:0] idx3;
    always @(posedge pclk) begin
        if (sp_on && sp2[8])  idx3 <= sp2[7:0];
        else if (fg_on)       idx3 <= fg_idx;
        else if (sp_on)       idx3 <= sp2[7:0];
        else if (bg_on)       idx3 <= bg_idx;
        else if (bm_en)       idx3 <= bm2;
        else                  idx3 <= backdrop;
    end

    // =======================================================================
    // stage 3: palette
    // =======================================================================
    reg [7:0] pal_r [0:255];
    reg [7:0] pal_g [0:255];
    reg [7:0] pal_b [0:255];
    initial begin
        $readmemh("palette_r.hex", pal_r);
        $readmemh("palette_g.hex", pal_g);
        $readmemh("palette_b.hex", pal_b);
    end
    reg [7:0] pr_q, pg_q, pb_q;
    always @(posedge pclk) begin
        pr_q <= pal_r[idx3];
        pg_q <= pal_g[idx3];
        pb_q <= pal_b[idx3];
    end
    // and once more, so the TMDS encoder starts from a flip-flop, not a RAM
    always @(posedge pclk) begin
        red <= pr_q; green <= pg_q; blue <= pb_q;
    end

    // =======================================================================
    // sprites
    // =======================================================================
    // attribute table: 32 sprites x 8 bytes, one array per byte lane
    //   0 X[11:8]  1 X[7:0]  2 Y[9:8]  3 Y[7:0]  4 pattern  5 flags
    //   flags: 7 enable  6 flip X  5 flip Y  4 magnify x2  3 above text
    reg [7:0] sa0 [0:31], sa1 [0:31], sa2 [0:31], sa3 [0:31], sa4 [0:31], sa5 [0:31];
    // patterns: 64 x 16 x 16, four pixels per word, one array per lane
    reg [7:0] sp_l0 [0:4095], sp_l1 [0:4095], sp_l2 [0:4095], sp_l3 [0:4095];

    localparam R_IDLE = 3'd0, R_ATTR = 3'd1, R_CHK = 3'd2, R_DRAW = 3'd3, R_NEXT = 3'd4;
    reg [2:0]  rs;
    reg [4:0]  rsp;               // sprite being looked at
    reg [9:0]  rtgt;              // target line
    reg  [1:0] rbuf3;
    reg [7:0]  ra0, ra1, ra2, ra3, ra4, ra5;
    reg [5:0]  ri;                // pixel counter
    reg [3:0]  rrow_s;
    reg signed [12:0] rsx;
    reg [5:0]  rsize;
    // draw pipeline
    reg        d_v;
    reg [1:0]  d_lane;
    reg signed [12:0] d_x;
    reg [31:0] pw_q;
    reg        s_we;
    reg [10:0] s_wa;
    reg [1:0]  s_wb;
    reg [8:0]  s_wd;

    wire [10:0] tgt_n = (vc == V_TOT - 11'd1) ? 11'd0 : vc + 11'd1;
    wire [11:0] rX = {ra0[3:0], ra1};
    wire [9:0]  rY = {ra2[1:0], ra3};
    wire signed [11:0] rdy = $signed({2'b00, rtgt}) + 12'sd32 - $signed({2'b00, rY});
    wire       rmag = ra5[4];
    wire [5:0] rszw = rmag ? 6'd32 : 6'd16;
    wire       rvis = ra5[7] && rdy >= 12'sd0 && rdy < $signed({6'd0, rszw});
    wire [3:0] rrow_raw = rmag ? rdy[4:1] : rdy[3:0];
    wire [3:0] rcol_raw = rmag ? ri[4:1] : ri[3:0];
    wire [3:0] rcol = ra5[6] ? ~rcol_raw : rcol_raw;
    wire [11:0] pat_a = {ra4[5:0], rrow_s, rcol[3:2]};

    always @(posedge pclk) begin
        pw_q <= {sp_l3[pat_a], sp_l2[pat_a], sp_l1[pat_a], sp_l0[pat_a]};
    end

    always @(posedge pclk or negedge prst_n) begin
        if (!prst_n) begin
            rs <= R_IDLE; rsp <= 5'd0; d_v <= 1'b0; s_we <= 1'b0; ri <= 6'd0;
        end else begin
            s_we <= 1'b0;
            // write stage of the draw pipeline
            if (d_v) begin
                if (pw_q[{d_lane, 3'b000} +: 8] != 8'd0 && d_x >= 13'sd0 && d_x < 13'sd1280) begin
                    s_we <= 1'b1;
                    s_wa <= d_x[10:0];
                    s_wb <= rbuf3;
                    s_wd <= {ra5[3], pw_q[{d_lane, 3'b000} +: 8]};
                end
            end
            d_v <= 1'b0;

            case (rs)
            R_IDLE: if (hc == 11'd0 && spr_en && tgt_n < V_ACT) begin
                rtgt <= tgt_n[9:0];
                rbuf3 <= (lb3 == 2'd2) ? 2'd0 : lb3 + 2'd1;
                rsp  <= 5'd31;
                rs   <= R_ATTR;
            end
            R_ATTR: begin
                ra0 <= sa0[rsp]; ra1 <= sa1[rsp]; ra2 <= sa2[rsp];
                ra3 <= sa3[rsp]; ra4 <= sa4[rsp]; ra5 <= sa5[rsp];
                rs  <= R_CHK;
            end
            R_CHK: begin
                if (rvis) begin
                    rrow_s <= ra5[5] ? ~rrow_raw : rrow_raw;
                    rsx    <= $signed({1'b0, rX}) - 13'sd32;
                    rsize  <= rszw;
                    ri     <= 6'd0;
                    rs     <= R_DRAW;
                end else rs <= R_NEXT;
            end
            R_DRAW: begin
                // pat_a is presented this clock; the word arrives next clock
                d_v    <= 1'b1;
                d_lane <= rcol[1:0];
                d_x    <= rsx + $signed({7'd0, ri});
                if (ri == rsize - 6'd1) rs <= R_NEXT;
                ri <= ri + 6'd1;
            end
            R_NEXT: begin
                if (rsp == 5'd0) rs <= R_IDLE;
                else begin rsp <= rsp - 5'd1; rs <= R_ATTR; end
            end
            default: rs <= R_IDLE;
            endcase
        end
    end

    // each buffer's one write port: the renderer's pixels, or the clearer
    wire w0 = (s_we && s_wb == 2'd0) || (clr_on && clr_buf == 2'd0);
    wire w1 = (s_we && s_wb == 2'd1) || (clr_on && clr_buf == 2'd1);
    wire w2 = (s_we && s_wb == 2'd2) || (clr_on && clr_buf == 2'd2);
    wire [10:0] wa0 = (s_we && s_wb == 2'd0) ? s_wa : hc;
    wire [10:0] wa1 = (s_we && s_wb == 2'd1) ? s_wa : hc;
    wire [10:0] wa2 = (s_we && s_wb == 2'd2) ? s_wa : hc;
    wire [8:0]  wd0 = (s_we && s_wb == 2'd0) ? s_wd : 9'd0;
    wire [8:0]  wd1 = (s_we && s_wb == 2'd1) ? s_wd : 9'd0;
    wire [8:0]  wd2 = (s_we && s_wb == 2'd2) ? s_wd : 9'd0;
    always @(posedge pclk) if (w0) slb0[wa0] <= wd0;
    always @(posedge pclk) if (w1) slb1[wa1] <= wd1;
    always @(posedge pclk) if (w2) slb2[wa2] <= wd2;

    // =======================================================================
    // VRAM port (sysclk)
    // =======================================================================
    //   $0000-$1FFF text characters     $2000-$3FFF text attributes
    //   $4000-$4FFF font, 16 bytes/char  $5000-$50FF sprite attributes
    //   $6000-$63FF palette, 4 bytes per entry: R G B -
    //   $8000-$BFFF sprite patterns, 256 bytes each
    wire a_txt  = vaddr[15:13] == 3'b000;
    wire a_att  = vaddr[15:13] == 3'b001;
    wire a_fnt  = vaddr[15:12] == 4'b0100;
    wire a_spa  = vaddr[15:8]  == 8'h50;
    wire a_pal  = vaddr[15:10] == 6'b011000;
    wire a_pat  = vaddr[15:14] == 2'b10;
    wire auto_attr = vctrl[4];

    reg [7:0] qc, qa, qf;
    // (write OR read on a clock: this part's dual-port RAM has no
    // read-before-write mode, which "write and read" would infer)
    always @(posedge sysclk) begin
        if (vwe && a_txt) tchar[vaddr[12:0]] <= vwdata;
        else              qc <= tchar[vaddr[12:0]];
    end
    always @(posedge sysclk) begin
        if (vwe && (a_att || (a_txt && auto_attr)))
            tattr[vaddr[12:0]] <= a_att ? vwdata : txt_attr;
        else qa <= tattr[vaddr[12:0]];
    end
    always @(posedge sysclk) begin
        if (vwe && a_fnt) font[vaddr[11:0]] <= vwdata;
        else              qf <= font[vaddr[11:0]];
    end
    initial $readmemh("font.hex", font);

    always @(posedge sysclk) begin
        if (vwe && a_spa) begin
            case (vaddr[2:0])
                3'd0: sa0[vaddr[7:3]] <= vwdata;
                3'd1: sa1[vaddr[7:3]] <= vwdata;
                3'd2: sa2[vaddr[7:3]] <= vwdata;
                3'd3: sa3[vaddr[7:3]] <= vwdata;
                3'd4: sa4[vaddr[7:3]] <= vwdata;
                3'd5: sa5[vaddr[7:3]] <= vwdata;
                default: ;
            endcase
        end
        if (vwe && a_pal) begin
            case (vaddr[1:0])
                2'd0: pal_r[vaddr[9:2]] <= vwdata;
                2'd1: pal_g[vaddr[9:2]] <= vwdata;
                2'd2: pal_b[vaddr[9:2]] <= vwdata;
                default: ;
            endcase
        end
        if (vwe && a_pat) begin
            case (vaddr[1:0])
                2'd0: sp_l0[vaddr[13:2]] <= vwdata;
                2'd1: sp_l1[vaddr[13:2]] <= vwdata;
                2'd2: sp_l2[vaddr[13:2]] <= vwdata;
                2'd3: sp_l3[vaddr[13:2]] <= vwdata;
            endcase
        end
    end

    // sprite enables cleared at configuration: every attribute byte 0
    integer si;
    initial for (si = 0; si < 32; si = si + 1) begin
        sa0[si] = 8'd0; sa1[si] = 8'd0; sa2[si] = 8'd0;
        sa3[si] = 8'd0; sa4[si] = 8'd0; sa5[si] = 8'd0;
    end

    always @(*) begin
        if (a_txt)      vrdata = qc;
        else if (a_att) vrdata = qa;
        else if (a_fnt) vrdata = qf;
        else            vrdata = 8'hFF;      // sprite and palette RAM are write-only
    end

    // =======================================================================
    // status to sysclk
    // =======================================================================
    reg vbl_t, ras_t;
    always @(posedge pclk or negedge prst_n) begin
        if (!prst_n) begin vbl_t <= 1'b0; ras_t <= 1'b0; end
        else if (hc == 11'd0) begin
            if (vc == V_ACT)                 vbl_t <= ~vbl_t;
            if (vc[9:0] == raster_line && vc < V_TOT) ras_t <= ~ras_t;
        end
    end
    reg vb_l, hb_l;
    always @(posedge pclk) begin vb_l <= (vc >= V_ACT); hb_l <= (hc >= H_ACT); end

    reg [2:0] vbs, rss;
    reg [1:0] vbl_s, hbl_s;
    always @(posedge sysclk) begin
        vbs <= {vbs[1:0], vbl_t};
        rss <= {rss[1:0], ras_t};
        vbl_s <= {vbl_s[0], vb_l};
        hbl_s <= {hbl_s[0], hb_l};
    end
    assign vbl_stb   = vbs[2] ^ vbs[1];
    assign ras_stb   = rss[2] ^ rss[1];
    assign in_vblank = vbl_s[1];
    assign in_hblank = hbl_s[1];

endmodule

`default_nettype wire
