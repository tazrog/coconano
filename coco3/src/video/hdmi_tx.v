// ---------------------------------------------------------------------------
// hdmi_tx.v -- HDMI transmitter with audio, for the Tang Nano 20K
//
// Extends the previous DVI transmitter with data islands, so the stream now
// carries audio as well as video.  Video encoding is unchanged; the new work
// all happens during horizontal blanking.
//
// Per line, the blanking interval (138 pixels for 720x480p) is laid out as:
//
//   cx 720..735   control period         (16; the spec minimum is 12)
//   cx 736..743   data island preamble   (CTL0=1, CTL2=1)
//   cx 744..745   data island leading guard band
//   cx 746..777   one 32-pixel packet
//   cx 778..779   data island trailing guard band
//   cx 780..847   control period         (68)
//   cx 848..855   video preamble         (CTL0=1)
//   cx 856..857   video guard band
//
// That first control period used to be FOUR pixels, on a comment that said
// four was the minimum.  It is not: HDMI requires every Control Period to run
// for at least 12 pixel clocks, and a sink that enforces it cannot reliably
// find the data island preamble that follows.  The picture never suffered,
// because the VIDEO preamble had 80 pixels of control period ahead of it --
// which is exactly the shape of the fault it produced: perfect video with
// audio that crackled, as packets were intermittently missed.  There are 138
// blanking pixels and the layout needs 78, so the room was always there.
//
// A packet carries a 24-bit header plus four 56-bit subpackets, each followed
// by 8 BCH parity bits.  The header goes out one bit per pixel on channel 0;
// the subpackets go two bits per pixel across channels 1 and 2.  The BCH
// generator is x^8+x^7+x^6+x^4+1, applied LSB-first, which is the 8'h83 term
// in next_ecc below.
//
// Audio is 48 kHz stereo.  The sink recovers its audio clock from the N/CTS
// pair sent in the Audio Clock Regeneration packet; for 48 kHz against a
// 27 MHz TMDS clock those are N=6144 and CTS=27000 exactly.
//
// If anything here upsets a display, `audio_en` low reverts the output to
// plain DVI -- video only, no data islands at all.
// ---------------------------------------------------------------------------

`default_nettype none

module hdmi_tx #(
    parameter H_ACTIVE = 720
) (
    input  wire        pclk,
    input  wire        fclk,
    input  wire        rst_n,
    input  wire        audio_en,      // 0 = fall back to DVI

    // Raster shape, so NTSC and PAL can be switched at runtime.  Both are
    // 27 MHz modes, so nothing about the serialiser or the audio clock
    // regeneration changes with them.
    input  wire [9:0]  h_total,       // 858 (480p) or 864 (576p)
    input  wire [9:0]  v_active,      // 480 or 576
    input  wire [9:0]  v_total,       // 525 or 625
    input  wire        pal,
    input  wire        aspect16,      // 0 = 4:3, 1 = 16:9

    input  wire [9:0]  cx,            // raster position, aligned with rgb
    input  wire [9:0]  cy,
    input  wire [7:0]  red, green, blue,
    input  wire        hsync_n, vsync_n, de,

    input  wire        sample_stb,
    input  wire signed [15:0] sample,

    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p,    tmds_d_n
);

    // The sync bits on channel 0 -- the control tokens, the TERC4 nibble and
    // the island guard band alike -- are the sync LEVELS, not "in the pulse"
    // flags: DVI 1.0 and HDMI define C0/C1 as HSYNC/VSYNC themselves.  480p,
    // 576p and 640x480 are all negative polarity, so the bit is LOW during
    // the pulse.  Until 2026-11-15 these were inverted (`~hsync_n`), sending
    // positive syncs: a TV keyed on DE did not care, but a monitor matching
    // its mode table on polarity found neither 640x480 nor 720x480 -- an HP
    // Pavilion 27xw showed HDMI 480p never and PC MONITOR only after its
    // "going to sleep" re-scan.  (From the CoCo 2 Nano, 55f2e61.)
    wire hsync = hsync_n;
    wire vsync = vsync_n;

    // -----------------------------------------------------------------------
    // Period decode
    // -----------------------------------------------------------------------
    localparam DI_PRE    = H_ACTIVE + 16;   // 736
    localparam DI_GUARD1 = H_ACTIVE + 24;   // 744
    localparam DI_DATA   = H_ACTIVE + 26;   // 746
    localparam DI_GUARD2 = DI_DATA + 32;    // 778
    wire [9:0] VID_PRE   = h_total - 10'd10;
    wire [9:0] VID_GUARD = h_total - 10'd2;

    // A video preamble is only emitted when the next line actually carries
    // video, otherwise the sink is told to expect pixels that never arrive.
    wire next_line_active = (cy < v_active - 10'd1) || (cy == v_total - 10'd1);

    // Both are HDMI's, not DVI's, so `audio_en` gates them like the islands.
    // A DVI sink has no idea what a guard band is: it takes those two
    // characters for pixels, so the line appears to start two early with two
    // pixels of junk -- and on a PC MONITOR, where the active line starts at
    // 40 rather than 0 (coco3_top's de_tx), they would not even be next to it.
    wire video_pre   = audio_en && (cx >= VID_PRE) && (cx < VID_GUARD) && next_line_active;
    wire video_guard = audio_en && (cx >= VID_GUARD) && next_line_active;

    wire di_pre    = audio_en && (cx >= DI_PRE)    && (cx < DI_GUARD1);
    wire di_guard  = audio_en && (((cx >= DI_GUARD1) && (cx < DI_DATA)) ||
                                  ((cx >= DI_GUARD2) && (cx < DI_GUARD2 + 2)));
    wire di_period = audio_en && (cx >= DI_DATA) && (cx < DI_GUARD2);

    wire [4:0] pkt_cnt = cx[4:0] - DI_DATA[4:0];   // 0..31 within the packet
    // Packet contents must be settled BEFORE pixel 0, not on it.  Latching at
    // pkt_cnt==0 meant the first header bit and the first two bits of every
    // subpacket were still those of the previous packet, so the BCH parity
    // never matched what was actually sent and the sink discarded every
    // packet -- silence, with perfectly good video.  Latch during the leading
    // guard band instead, one pixel early.
    wire       pkt_start = audio_en && (cx == DI_DATA - 10'd1);

    // -----------------------------------------------------------------------
    // Audio sample buffer -- up to four frames per packet
    // -----------------------------------------------------------------------
    // Eight deep rather than four.  Four is exactly the peak fill this
    // schedule produces, i.e. no margin at all, and anything that perturbs the
    // arrival pattern starts discarding samples.
    reg signed [15:0] sbuf [0:7];
    reg [3:0]  scnt;
    reg [7:0]  frame_ctr;             // 0..191, drives the channel-status B bit

    wire [3:0] take = (scnt > 4'd4) ? 4'd4 : scnt;   // frames this packet
    wire [3:0] keep = scnt - take;                   // frames left over
    reg  [3:0] send_cnt;
    reg signed [15:0] send_s [0:3];
    reg [7:0]  send_fc;

    integer j;
    wire nx_audio;                    // assigned below, with next_slot
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            scnt      <= 4'd0;
            frame_ctr <= 8'd0;
            send_cnt  <= 4'd0;
        end else if (pkt_start && nx_audio) begin
            // Hand the buffered frames to the packet and start refilling.
            //
            // Two ways samples used to be lost here, and both crackle:
            //
            //  * the buffer was drained on EVERY packet, so whenever the slot
            //    carried clock regeneration or an info frame -- about 3% of
            //    them -- the samples collected for it were simply discarded,
            //    roughly 1400 dropped samples a second;
            //
            //  * a sample arriving on the very clock the packet started was
            //    written to the buffer and then immediately orphaned by the
            //    counter reset.
            //
            // So: only drain when this slot really is an audio packet, and
            // carry a coincident sample over rather than dropping it.
            send_cnt <= take;
            send_fc  <= frame_ctr;
            // A packet carries at most four frames; anything above that stays
            // buffered for the next one instead of being thrown away.
            for (j = 0; j < 4; j = j + 1) send_s[j] <= sbuf[j];
            frame_ctr <= (frame_ctr + {4'd0, take} >= 8'd192)
                         ? (frame_ctr + {4'd0, take} - 8'd192)
                         : (frame_ctr + {4'd0, take});
            for (j = 0; j < 4; j = j + 1) sbuf[j] <= sbuf[j + 4];
            if (sample_stb) begin
                sbuf[keep] <= sample;
                scnt       <= keep + 4'd1;
            end else begin
                scnt       <= keep;
            end
        end else if (sample_stb && (scnt < 4'd8)) begin
            sbuf[scnt[2:0]] <= sample;
            scnt <= scnt + 4'd1;
        end
    end

    // -----------------------------------------------------------------------
    // Packet scheduling
    //
    // One packet slot per line.  Audio samples take priority; the clock
    // regeneration and info frames are slow-rate housekeeping that fit easily
    // in the gaps, since 31.5k slots/second is far more than audio needs.
    // -----------------------------------------------------------------------
    localparam N_VAL   = 20'd6144;
    localparam CTS_VAL = 20'd27000;

    reg [8:0] slot;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n)         slot <= 9'd0;
        else if (pkt_start) slot <= slot + 9'd1;
    end

    wire want_acr  = (slot[5:0]  == 6'd0);
    wire want_avi  = (slot[7:0]  == 8'd16);
    wire want_aif  = (slot[8:0]  == 9'd48);
    wire want_gcp  = (slot[6:0]  == 7'd32);

    // What the slot being started will carry.  `slot` only advances at
    // pkt_start, so during the packet itself these agree with want_* above.
    wire [8:0] next_slot = slot + 9'd1;
    assign nx_audio = !((next_slot[5:0] == 6'd0)  || (next_slot[7:0] == 8'd16) ||
                      (next_slot[8:0] == 9'd48) || (next_slot[6:0] == 7'd32));

    reg [23:0] header;
    reg [55:0] sub0, sub1, sub2, sub3;
    // The four samples through wires, not straight out of the send_s array:
    // iverilog's always @(*) is not sensitive to array words, so it never
    // recomputed the subpackets when send_s changed and simulated every audio
    // packet as silence.  The same hardware either way.
    wire signed [15:0] send_w0 = send_s[0], send_w1 = send_s[1],
                       send_w2 = send_s[2], send_w3 = send_s[3];

    // --- IEC 60958 channel status -------------------------------------------
    function cs_bit;
        input [7:0] idx;
        input       right;
        begin
            case (idx)
                8'd2:  cs_bit = 1'b1;       // copyright not asserted
                8'd20: cs_bit = ~right;     // channel 1 = left
                8'd21: cs_bit = right;      // channel 2 = right
                // Sampling frequency lives in bits 24-27, transmitted LSB
                // first: 48 kHz is 0100, i.e. bit 25 -- not bit 26, which is
                // a different code entirely.
                8'd25: cs_bit = 1'b1;
                default: cs_bit = 1'b0;
            endcase
        end
    endfunction

    function [7:0] fc_at;               // frame counter for subpacket i
        input [7:0] base;
        input [1:0] i;
        reg   [8:0] t;
        begin
            t = {1'b0, base} + {7'd0, i};
            fc_at = (t >= 9'd192) ? (t - 9'd192) : t[7:0];
        end
    endfunction

    // One audio sample subpacket, laid out as HDMI 1.4 Table 5-13 has it:
    //     SB0-SB2  left sample, 24 bits      SB3-SB5  right sample, 24 bits
    //     SB6      PR CR UR VR PL CL UL VL   (bit 7 .. bit 0)
    // Until 2026-09-29 it was packed IEC-60958 style instead -- each sample
    // followed by its own four flag bits -- which put the right sample four
    // bits out of place (sixteen times too loud, wrapping on anything loud)
    // and the left sample's parity and status bits in the top of the right
    // sample.  Half of all subframes then failed parity at the sink and were
    // concealed: the "poppy" HDMI sound that the headphones never had, heard
    // only while something plays because a silent sample packs the same
    // either way.  tools/hdmi_audio_check.py decodes the output the way a sink
    // does and caught it.
    function [55:0] iec_frame;
        input signed [15:0] s;
        input [7:0] fc;
        reg [23:0] w;
        reg cl, cr, pl, pr;
        begin
            w  = {s, 8'd0};             // 16-bit sample left-justified in 24
            cl = cs_bit(fc, 1'b0);
            cr = cs_bit(fc, 1'b1);
            pl = ^{cl, 1'b0, 1'b0, w};  // parity over C,U,V and the sample
            pr = ^{cr, 1'b0, 1'b0, w};
            iec_frame = {pr, cr, 1'b0, 1'b0, pl, cl, 1'b0, 1'b0, w, w};
        end
    endfunction

    // --- info frames ---------------------------------------------------------
    // AVI: RGB, with the picture aspect ratio and video identification code
    // that match the mode actually being sent.  This is what makes the aspect
    // setting work: the sink is told 4:3 or 16:9 and scales accordingly, which
    // is the same mechanism a DVD player uses for anamorphic video.  Checksum
    // is 0x100 minus the sum of the header and payload bytes.
    localparam [7:0] AVI_PB1 = 8'h10;   // Y=RGB, active format valid
    wire [7:0] AVI_PB2 = aspect16 ? 8'h28 : 8'h18;  // M=16:9 / 4:3, R=as coded
    wire [7:0] AVI_PB4 = pal ? (aspect16 ? 8'd18 : 8'd17)    // 576p50
                             : (aspect16 ? 8'd3  : 8'd2);    // 480p59.94
    wire [7:0] AVI_SUM = 8'h82 + 8'h02 + 8'h0D + AVI_PB1 + AVI_PB2 + AVI_PB4;
    wire [7:0] AVI_CS  = 8'h00 - AVI_SUM;

    localparam [7:0] AIF_PB1 = 8'h01;   // 2 channels, coding refer to stream
    localparam [7:0] AIF_SUM = 8'h84 + 8'h01 + 8'h0A + AIF_PB1;
    localparam [7:0] AIF_CS  = 8'h00 - AIF_SUM;

    always @(*) begin
        if (want_acr) begin
            // Audio Clock Regeneration, all four subpackets identical
            header = {8'd0, 8'd0, 8'h01};
            sub0   = {N_VAL[7:0], N_VAL[15:8], {4'd0, N_VAL[19:16]},
                      CTS_VAL[7:0], CTS_VAL[15:8], {4'd0, CTS_VAL[19:16]}, 8'd0};
            sub1 = sub0; sub2 = sub0; sub3 = sub0;
        end else if (want_avi) begin
            header = {8'h0D, 8'h02, 8'h82};
            sub0   = {8'd0, 8'd0, AVI_PB4, 8'd0, AVI_PB2, AVI_PB1, AVI_CS};
            sub1   = 56'd0; sub2 = 56'd0; sub3 = 56'd0;
        end else if (want_aif) begin
            header = {8'h0A, 8'h01, 8'h84};
            sub0   = {8'd0, 8'd0, 8'd0, 8'd0, 8'd0, AIF_PB1, AIF_CS};
            sub1   = 56'd0; sub2 = 56'd0; sub3 = 56'd0;
        end else if (want_gcp) begin
            // General Control Packet.  SB0 bit 0 is Clear_AVMUTE; SB1 carries
            // colour depth and pixel packing, both zero for plain 8-bit.
            // A sink that has never been told AVMUTE is clear is entitled to
            // keep its audio muted, and this was not being sent at all -- which
            // fits video working perfectly while audio stays silent.
            header = {8'd0, 8'd0, 8'h03};
            sub0   = {40'd0, 8'h00, 8'h01};
            sub1   = 56'd0; sub2 = 56'd0; sub3 = 56'd0;
        end else if (send_cnt != 4'd0) begin
            // Audio Sample packet: HB1 holds sample_present, HB2 the B bits
            // that mark the start of a 192-frame channel-status block.
            header = {{(fc_at(send_fc,2'd3) == 8'd0) && (send_cnt > 4'd3),
                       (fc_at(send_fc,2'd2) == 8'd0) && (send_cnt > 4'd2),
                       (fc_at(send_fc,2'd1) == 8'd0) && (send_cnt > 4'd1),
                       (fc_at(send_fc,2'd0) == 8'd0) && (send_cnt > 4'd0), 4'd0},
                      {4'd0, send_cnt > 4'd3, send_cnt > 4'd2,
                             send_cnt > 4'd1, send_cnt > 4'd0},
                      8'h02};
            sub0 = iec_frame(send_w0, fc_at(send_fc, 2'd0));
            sub1 = iec_frame(send_w1, fc_at(send_fc, 2'd1));
            sub2 = iec_frame(send_w2, fc_at(send_fc, 2'd2));
            sub3 = iec_frame(send_w3, fc_at(send_fc, 2'd3));
        end else begin
            header = 24'd0;             // null packet
            sub0 = 56'd0; sub1 = 56'd0; sub2 = 56'd0; sub3 = 56'd0;
        end
    end

    // -----------------------------------------------------------------------
    // BCH parity and packet serialisation
    // -----------------------------------------------------------------------
    function [7:0] next_ecc;
        input [7:0] ecc;
        input       b;
        begin
            next_ecc = (ecc >> 1) ^ ((ecc[0] ^ b) ? 8'h83 : 8'h00);
        end
    endfunction

    reg [7:0] par0, par1, par2, par3, parh;

    wire [5:0] c2   = {pkt_cnt, 1'b0};
    wire [5:0] c2p1 = {pkt_cnt, 1'b1};

    wire [7:0] n0 = next_ecc(next_ecc(par0, sub0[c2]), sub0[c2p1]);
    wire [7:0] n1 = next_ecc(next_ecc(par1, sub1[c2]), sub1[c2p1]);
    wire [7:0] n2 = next_ecc(next_ecc(par2, sub2[c2]), sub2[c2p1]);
    wire [7:0] n3 = next_ecc(next_ecc(par3, sub3[c2]), sub3[c2p1]);
    wire [7:0] nh = next_ecc(parh, header[pkt_cnt[4:0]]);

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            par0 <= 8'd0; par1 <= 8'd0; par2 <= 8'd0; par3 <= 8'd0; parh <= 8'd0;
        end else if (di_period) begin
            if (pkt_cnt < 5'd28) begin
                par0 <= n0; par1 <= n1; par2 <= n2; par3 <= n3;
                if (pkt_cnt < 5'd24) parh <= nh;
            end else if (pkt_cnt == 5'd31) begin
                par0 <= 8'd0; par1 <= 8'd0; par2 <= 8'd0; par3 <= 8'd0; parh <= 8'd0;
            end
        end
    end

    wire [63:0] b0 = {par0, sub0};
    wire [63:0] b1 = {par1, sub1};
    wire [63:0] b2 = {par2, sub2};
    wire [63:0] b3 = {par3, sub3};
    wire [31:0] bh = {parh, header};

    // Channel 0 nibble: {not-first-pixel-of-the-island, header bit, vsync,
    // hsync}.  Bit 3 must be 0 on the very first pixel of the data island and
    // 1 thereafter -- that is how the sink finds the packet boundary.
    wire [3:0] di0 = {pkt_cnt != 5'd0, bh[pkt_cnt], vsync, hsync};
    wire [3:0] di1 = {b3[c2],   b2[c2],   b1[c2],   b0[c2]};
    wire [3:0] di2 = {b3[c2p1], b2[c2p1], b1[c2p1], b0[c2p1]};

    // -----------------------------------------------------------------------
    // Mode select
    //   0 control, 1 video, 2 video guard, 3 data island, 4 island guard
    // -----------------------------------------------------------------------
    wire [2:0] mode = di_guard    ? 3'd4 :
                      di_period   ? 3'd3 :
                      video_guard ? 3'd2 :
                      de          ? 3'd1 : 3'd0;

    // CTL0 marks both preambles, CTL2 distinguishes the data island one.
    wire [1:0] ctl_ch1 = {1'b0, video_pre || di_pre};
    wire [1:0] ctl_ch2 = {1'b0, di_pre};

    wire [9:0] t0, t1, t2;

    hdmi_channel #(.CN(0)) ch0 (
        .clk(pclk), .rst_n(rst_n), .mode(mode),
        .video(blue),  .island(di0), .ctl({vsync, hsync}), .tmds(t0));
    hdmi_channel #(.CN(1)) ch1 (
        .clk(pclk), .rst_n(rst_n), .mode(mode),
        .video(green), .island(di1), .ctl(ctl_ch1), .tmds(t1));
    hdmi_channel #(.CN(2)) ch2 (
        .clk(pclk), .rst_n(rst_n), .mode(mode),
        .video(red),   .island(di2), .ctl(ctl_ch2), .tmds(t2));

    // -----------------------------------------------------------------------
    // Serialise
    // -----------------------------------------------------------------------
    wire reset = ~rst_n;
    wire ser_clk, s0, s1, s2;

    OSER10 ser_c (.Q(ser_clk), .PCLK(pclk), .FCLK(fclk), .RESET(reset),
        .D0(1'b0), .D1(1'b0), .D2(1'b0), .D3(1'b0), .D4(1'b0),
        .D5(1'b1), .D6(1'b1), .D7(1'b1), .D8(1'b1), .D9(1'b1));

    OSER10 ser_0 (.Q(s0), .PCLK(pclk), .FCLK(fclk), .RESET(reset),
        .D0(t0[0]), .D1(t0[1]), .D2(t0[2]), .D3(t0[3]), .D4(t0[4]),
        .D5(t0[5]), .D6(t0[6]), .D7(t0[7]), .D8(t0[8]), .D9(t0[9]));
    OSER10 ser_1 (.Q(s1), .PCLK(pclk), .FCLK(fclk), .RESET(reset),
        .D0(t1[0]), .D1(t1[1]), .D2(t1[2]), .D3(t1[3]), .D4(t1[4]),
        .D5(t1[5]), .D6(t1[6]), .D7(t1[7]), .D8(t1[8]), .D9(t1[9]));
    OSER10 ser_2 (.Q(s2), .PCLK(pclk), .FCLK(fclk), .RESET(reset),
        .D0(t2[0]), .D1(t2[1]), .D2(t2[2]), .D3(t2[3]), .D4(t2[4]),
        .D5(t2[5]), .D6(t2[6]), .D7(t2[7]), .D8(t2[8]), .D9(t2[9]));

    ELVDS_OBUF ob_c (.I(ser_clk), .O(tmds_clk_p),  .OB(tmds_clk_n));
    ELVDS_OBUF ob_0 (.I(s0),      .O(tmds_d_p[0]), .OB(tmds_d_n[0]));
    ELVDS_OBUF ob_1 (.I(s1),      .O(tmds_d_p[1]), .OB(tmds_d_n[1]));
    ELVDS_OBUF ob_2 (.I(s2),      .O(tmds_d_p[2]), .OB(tmds_d_n[2]));

endmodule


// ---------------------------------------------------------------------------
// hdmi_channel -- one TMDS channel, covering all five period types
// ---------------------------------------------------------------------------
module hdmi_channel #(
    parameter CN = 0
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [2:0] mode,     // 0 ctl, 1 video, 2 video guard, 3 island, 4 island guard
    input  wire [7:0] video,
    input  wire [3:0] island,
    input  wire [1:0] ctl,
    output reg  [9:0] tmds
);

    // --- video: transition-minimised 8b/10b -------------------------------
    wire [3:0] ones = video[0] + video[1] + video[2] + video[3]
                    + video[4] + video[5] + video[6] + video[7];
    wire use_xnor = (ones > 4'd4) || ((ones == 4'd4) && (video[0] == 1'b0));

    wire [8:0] q_m;
    assign q_m[0] = video[0];
    assign q_m[1] = use_xnor ? ~(q_m[0] ^ video[1]) : (q_m[0] ^ video[1]);
    assign q_m[2] = use_xnor ? ~(q_m[1] ^ video[2]) : (q_m[1] ^ video[2]);
    assign q_m[3] = use_xnor ? ~(q_m[2] ^ video[3]) : (q_m[2] ^ video[3]);
    assign q_m[4] = use_xnor ? ~(q_m[3] ^ video[4]) : (q_m[3] ^ video[4]);
    assign q_m[5] = use_xnor ? ~(q_m[4] ^ video[5]) : (q_m[4] ^ video[5]);
    assign q_m[6] = use_xnor ? ~(q_m[5] ^ video[6]) : (q_m[5] ^ video[6]);
    assign q_m[7] = use_xnor ? ~(q_m[6] ^ video[7]) : (q_m[6] ^ video[7]);
    assign q_m[8] = use_xnor ? 1'b0 : 1'b1;

    wire [3:0] q_ones = q_m[0] + q_m[1] + q_m[2] + q_m[3]
                      + q_m[4] + q_m[5] + q_m[6] + q_m[7];
    wire signed [4:0] imbalance = {1'b0, q_ones} - 5'sd4;

    reg signed [4:0] disparity;

    // --- control tokens -----------------------------------------------------
    reg [9:0] ctl_code;
    always @(*) begin
        case (ctl)
            2'b00: ctl_code = 10'b1101010100;
            2'b01: ctl_code = 10'b0010101011;
            2'b10: ctl_code = 10'b0101010100;
            2'b11: ctl_code = 10'b1010101011;
        endcase
    end

    // --- TERC4 --------------------------------------------------------------
    reg [9:0] terc4;
    always @(*) begin
        case (island)
            4'b0000: terc4 = 10'b1010011100;
            4'b0001: terc4 = 10'b1001100011;
            4'b0010: terc4 = 10'b1011100100;
            4'b0011: terc4 = 10'b1011100010;
            4'b0100: terc4 = 10'b0101110001;
            4'b0101: terc4 = 10'b0100011110;
            4'b0110: terc4 = 10'b0110001110;
            4'b0111: terc4 = 10'b0100111100;
            4'b1000: terc4 = 10'b1011001100;
            4'b1001: terc4 = 10'b0100111001;
            4'b1010: terc4 = 10'b0110011100;
            4'b1011: terc4 = 10'b1011000110;
            4'b1100: terc4 = 10'b1010001110;
            4'b1101: terc4 = 10'b1001110001;
            4'b1110: terc4 = 10'b0101100011;
            4'b1111: terc4 = 10'b1011000011;
        endcase
    end

    // --- guard bands --------------------------------------------------------
    wire [9:0] video_gb = (CN == 1) ? 10'b0100110011 : 10'b1011001100;

    // The island guard band on channel 0 is the TERC4 word for {1,1,vsync,hsync}
    // and on channels 1 and 2 a constant.  Written as a continuous assignment:
    // as an always @(*) whose channel 1/2 branch read no signal, iverilog never
    // ran it and simulated that guard band as X (the "@* found no
    // sensitivities" warning).  The hardware was always right.
    reg [9:0] island_gb0;
    always @(*) begin
        case (ctl)
            2'b00: island_gb0 = 10'b1010001110;
            2'b01: island_gb0 = 10'b1001110001;
            2'b10: island_gb0 = 10'b0101100011;
            2'b11: island_gb0 = 10'b1011000011;
        endcase
    end
    wire [9:0] island_gb = (CN == 0) ? island_gb0 : 10'b0100110011;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tmds      <= 10'b1101010100;
            disparity <= 5'sd0;
        end else begin
            case (mode)
            3'd1: begin     // video
                if ((disparity == 5'sd0) || (imbalance == 5'sd0)) begin
                    tmds      <= {~q_m[8], q_m[8], q_m[8] ? q_m[7:0] : ~q_m[7:0]};
                    disparity <= q_m[8] ? (disparity + imbalance)
                                        : (disparity - imbalance);
                end else if ((!disparity[4] && !imbalance[4]) ||
                             ( disparity[4] &&  imbalance[4])) begin
                    tmds      <= {1'b1, q_m[8], ~q_m[7:0]};
                    disparity <= disparity + {3'b0, q_m[8], 1'b0} - imbalance;
                end else begin
                    tmds      <= {1'b0, q_m[8], q_m[7:0]};
                    disparity <= disparity - {3'b0, ~q_m[8], 1'b0} + imbalance;
                end
            end
            3'd2: begin tmds <= video_gb;  disparity <= 5'sd0; end
            3'd3: begin tmds <= terc4;     disparity <= 5'sd0; end
            3'd4: begin tmds <= island_gb; disparity <= 5'sd0; end
            default: begin tmds <= ctl_code; disparity <= 5'sd0; end
            endcase
        end
    end

endmodule

`default_nettype wire
