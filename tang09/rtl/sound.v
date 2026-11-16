// ---------------------------------------------------------------------------
// sound.v -- four-voice tone generator and an 8-bit DAC, 48 kHz
//
// Each voice has four registers (written on sysclk, used here quasi-static):
//     +0 FREQ high   +1 FREQ low    f = FREQ * 48000 / 65536 Hz  (0.73 Hz steps)
//     +2 VOLUME 0-255
//     +3 WAVE        bits 1:0  0 square  1 sawtooth  2 triangle  3 noise
//                    bits 7:4  square duty in 16ths (0 = half)
// plus a signed 8-bit DAC added to the mix for sampled sound.
//
// The mix goes to HDMI (48 kHz stereo, both channels the same) and to the
// 1-bit sigma-delta pin the CoCo 2 Nano uses for headphones.
// ---------------------------------------------------------------------------

`default_nettype none

module sound #(
    parameter CLK_HZ = 74_250_000
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [127:0] regs,          // 16 bytes, voice n at bytes 4n..4n+3
    input  wire [7:0]  dac,            // signed
    output reg         sample_stb,
    output reg signed [15:0] sample,
    output wire        pwm_out
);

    // 48 kHz strobe from a fractional divider
    reg [26:0] acc;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin acc <= 27'd0; end
        else if (acc + 27'd48000 >= CLK_HZ) acc <= acc + 27'd48000 - CLK_HZ;
        else acc <= acc + 27'd48000;
    end
    wire tick = (acc + 27'd48000 >= CLK_HZ);

    function [7:0] rbyte;
        input [127:0] r;
        input [3:0]   n;
        begin rbyte = r[n*8 +: 8]; end
    endfunction

    reg [15:0] phase [0:3];
    reg [16:0] lfsr  [0:3];
    reg [2:0]  v;                       // voice being worked on
    reg        busy;
    reg signed [19:0] mix;

    // the selected voice's settings, registered (v holds for three clocks)
    reg [15:0] freq, ph;
    reg [7:0]  vol, wav;
    reg        nbit;
    always @(posedge clk) begin
        freq <= {rbyte(regs, {v[1:0], 2'd0}), rbyte(regs, {v[1:0], 2'd1})};
        vol  <= rbyte(regs, {v[1:0], 2'd2});
        wav  <= rbyte(regs, {v[1:0], 2'd3});
        ph   <= phase[v[1:0]];
        nbit <= lfsr[v[1:0]][0];
    end
    wire [7:0]  duty = (wav[7:4] == 4'd0) ? 8'd128 : {wav[7:4], 4'd0};

    reg signed [7:0] w;
    always @(*) begin
        case (wav[1:0])
            2'd0: w = (ph[15:8] < duty) ? 8'sd127 : -8'sd128;
            2'd1: w = $signed(ph[15:8] ^ 8'h80);
            2'd2: w = $signed((ph[15] ? ~ph[14:7] : ph[14:7]) ^ 8'h80);
            default: w = nbit ? 8'sd127 : -8'sd128;
        endcase
    end
    wire signed [16:0] wv = w * $signed({1'b0, vol});     // -32768..32385

    // three clocks a voice (select, multiply, accumulate): the pipeline keeps
    // each step short enough for 74.25 MHz
    reg [1:0]  ph3;
    reg signed [16:0] wv_r;
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 4; i = i + 1) begin phase[i] <= 16'd0; lfsr[i] <= 17'h1ACE1 + i; end
            v <= 3'd0; busy <= 1'b0; mix <= 20'sd0; sample_stb <= 1'b0; sample <= 16'sd0;
            ph3 <= 2'd0; wv_r <= 17'sd0;
        end else begin
            sample_stb <= 1'b0;
            if (tick && !busy) begin
                busy <= 1'b1; v <= 3'd0; ph3 <= 2'd0;
                mix  <= $signed({{4{dac[7]}}, dac, 8'd0});
            end else if (busy) begin
                if (v == 3'd4) begin
                    busy <= 1'b0;
                    sample <= (mix > 20'sd131071) ? 16'sd32767 :
                              (mix < -20'sd131072) ? -16'sd32768 : mix[17:2];
                    sample_stb <= 1'b1;
                end else begin
                    case (ph3)
                    2'd0: ph3 <= 2'd1;                       // v's registers settle
                    2'd1: begin
                        wv_r <= wv;
                        phase[v[1:0]] <= ph + freq;
                        if ({1'b0, ph} + {1'b0, freq} > 17'h0FFFF)
                            lfsr[v[1:0]] <= {lfsr[v[1:0]][0] ^ lfsr[v[1:0]][3], lfsr[v[1:0]][16:1]};
                        ph3 <= 2'd2;
                    end
                    default: begin
                        mix <= mix + {{3{wv_r[16]}}, wv_r};
                        v   <= v + 3'd1;
                        ph3 <= 2'd0;
                    end
                    endcase
                end
            end
        end
    end

    // first-order sigma-delta for the audio pin
    reg [16:0] sd_acc;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) sd_acc <= 17'd0;
        else sd_acc <= {1'b0, sd_acc[15:0]} + {1'b0, sample[15] ^ 1'b1, sample[14:0]};
    assign pwm_out = sd_acc[16];

endmodule

`default_nettype wire
