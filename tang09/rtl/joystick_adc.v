// ---------------------------------------------------------------------------
// joystick_adc.v -- real CoCo joysticks through an MCP3008 SPI ADC
//
// Tang09: the CoCo 2 Nano's module, same wiring and same DIN sockets, but
// the axes come out as 8 bits (0-255, centre ~128) to be read directly --
// Tang09 has no DAC-and-comparator, software just reads the number.  At
// 64.8 MHz, HALF = 40 gives SCK = 810 kHz.
//
// A CoCo 2 has no ADC.  Its custom analog IC holds a 6-bit DAC, a 4-input
// multiplexer and a comparator, and the CPU converts in software by successive
// approximation (service manual 4.9).  coco_joystick.v already reproduces the
// digital half of that; what it needs is a number per axis, which is what this
// provides.
//
// The MCP3008 is read in 24-clock frames, three bytes, as its data sheet
// describes:
//
//   TX   0000_0001   1CCC_0000   0000_0000
//   RX   xxxx_xxxx   xxxxx_0_B9_B8   B7..B0
//
// so the received word is {null, B9..B0} with the null bit at rxsr[10].  That
// null bit is also how absence is detected: MISO is pulled up, so with no
// MCP3008 fitted it reads back as 1, `valid` never comes up, and
// coco_joystick stays on its centred-stick fallback instead of being fed
// noise.
//
// SCK is 27 MHz / 32 = 844 kHz, comfortably inside the part's 1.35 MHz limit
// at 3.3 V, and all four axes are sampled in about 150 us -- three orders of
// magnitude faster than anything reads them.
//
// The fire buttons are not on the ADC.  On real hardware they are momentary
// contacts straight onto PIA0 PA0 and PA1, in parallel with keyboard rows, so
// they are plain inputs here too; that also makes them testable with a meter.
// ---------------------------------------------------------------------------

`default_nettype none

module joystick_adc #(
    parameter CLK_HZ  = 27_000_000,
    parameter HALF    = 40,          // SCK half period in clocks
    parameter DEB_MS  = 2,           // fire button RELEASE filter
    parameter ATT_US  = 2000         // fire button PRESS filter (low, summed)
) (
    input  wire        clk,
    input  wire        rst_n,

    // MCP3008
    output reg         adc_cs_n,
    output reg         adc_sclk,
    output reg         adc_mosi,
    input  wire        adc_miso,

    // fire buttons, momentary to ground
    input  wire        btn_right_pin_n,
    input  wire        btn_left_pin_n,

    // to coco_joystick.  Seven bits, not six: the CoCo's DAC is six bits but
    // its full-scale code sits BELOW the top of the pot's travel, so a stick
    // pushed hard over is still above the comparator's highest trial value.
    // See the comparator note in coco_joystick.v -- six bits here made the
    // last code unreachable and cost every game its right and down edge.
    output reg  [7:0]  ax0, ax1, ax2, ax3,
    output reg         valid,
    output wire        btn_right_n,
    output wire        btn_left_n
);


    // --- SPI ----------------------------------------------------------------
    reg [1:0]  ch;
    reg [23:0] txsr, rxsr;
    reg [4:0]  bitc;
    reg [7:0]  div;
    reg [2:0]  st;
    reg [2:0]  good;     // consecutive conversions with a valid null bit
    reg [2:0]  bad;      // consecutive bad ones, so one glitch is not fatal

    localparam S_START=3'd0, S_LOW=3'd1, S_HIGH=3'd2, S_DONE=3'd3, S_GAP=3'd4;

    // start bit, then single-ended plus the channel number
    wire [23:0] cmd = {8'h01, 2'b10, ch, 4'b0000, 8'h00};

    wire       null_ok = ~rxsr[10];
    wire [9:0] result  = rxsr[9:0];

    // The top seven bits, with the last 3% at each end pulled to the stop.
    // A real pot's wiper reaches the rail at the end of its track, so a real
    // CoCo returns 0 and 63; a converter has offset and gain error of its own,
    // a DIN plug has contact resistance, and the Deluxe's trim levers shift
    // the whole travel -- so without this the end code needs 99.2% of full
    // scale and "hard right" can quietly read as 62.  Inside the travel the
    // reading is untouched.
    wire [7:0] raw8  = result[9:2];
    wire [7:0] axis8 = (raw8 >= 8'd248) ? 8'd255 :
                       (raw8 <= 8'd7)   ? 8'd0   : raw8;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            adc_cs_n <= 1'b1;
            adc_sclk <= 1'b0;
            adc_mosi <= 1'b0;
            ch       <= 2'd0;
            bitc     <= 5'd0;
            div      <= 8'd0;
            st       <= S_START;
            good     <= 3'd0;
            bad      <= 3'd0;
            valid    <= 1'b0;
            ax0 <= 8'd128; ax1 <= 8'd128; ax2 <= 8'd128; ax3 <= 8'd128;
        end else begin
            case (st)
            S_START: begin
                adc_cs_n <= 1'b0;
                adc_sclk <= 1'b0;
                txsr     <= cmd;
                bitc     <= 5'd0;
                div      <= 8'd0;
                st       <= S_LOW;
            end

            // SCK low: the MCP3008 samples DIN on the rising edge, so the bit
            // is presented for a full half period before it happens.
            S_LOW: begin
                adc_mosi <= txsr[23];
                if (div == HALF - 1) begin
                    div      <= 8'd0;
                    adc_sclk <= 1'b1;
                    st       <= S_HIGH;
                end else div <= div + 8'd1;
            end

            // SCK high: DOUT changed on the previous falling edge, half a
            // period ago, so it is settled well before this sample.
            S_HIGH: begin
                if (div == 8'd0) rxsr <= {rxsr[22:0], adc_miso};
                if (div == HALF - 1) begin
                    div      <= 8'd0;
                    adc_sclk <= 1'b0;
                    txsr     <= {txsr[22:0], 1'b0};
                    if (bitc == 5'd23) st <= S_DONE;
                    else begin bitc <= bitc + 5'd1; st <= S_LOW; end
                end else div <= div + 8'd1;
            end

            S_DONE: begin
                adc_cs_n <= 1'b1;
                if (null_ok) begin
                    // The top SEVEN bits reach the comparator.  The CoCo's DAC
                    // has six, and the extra bit is what puts the stick's end
                    // of travel above the DAC's last step, as the pot does.
                    case (ch)
                        2'd0: ax0 <= axis8;
                        2'd1: ax1 <= axis8;
                        2'd2: ax2 <= axis8;
                        2'd3: ax3 <= axis8;
                    endcase
                    if (good != 3'd4) good <= good + 3'd1;
                    else              valid <= 1'b1;
                    bad <= 3'd0;
                end else begin
                    // A single glitched frame is not evidence the ADC has gone
                    // away.  On a breadboard at 844 kHz it is evidence of a
                    // jumper wire.  Dropping `valid` on one bad frame yanked
                    // every axis to centre for the four frames it took to come
                    // back -- 150 us of the joystick simply not being there.
                    // Require four consecutive bad frames, the same margin used
                    // to declare the ADC present in the first place.
                    if (bad != 3'd3) bad <= bad + 3'd1;
                    else begin
                        good  <= 3'd0;
                        valid <= 1'b0;
                    end
                end
                ch  <= ch + 2'd1;
                div <= 8'd0;
                st  <= S_GAP;
            end

            // CS has to go high between conversions; this also gives the
            // sample-and-hold time to charge through a 100K pot.
            S_GAP: if (div == 8'd255) st <= S_START;
                   else               div <= div + 8'd1;

            default: st <= S_START;
            endcase
        end
    end

    // --- fire buttons --------------------------------------------------------
    // Each through fire_in (below): two flip-flops into this clock domain,
    // then a press that must add up to ATT_US of low and a release that must
    // hold DEB_MS of high.  A real CoCo has no debounce at all, but a bouncing
    // contact there costs a spurious keypress on row 0 or 1 as well as a
    // double shot, because the buttons sit in parallel with the keyboard
    // matrix -- and a line that blips low now and then (a released switch
    // that leaks, a long cable on a weak pull-up) would stop BASIC reading
    // the keyboard at random.
    //
    // Neither counts until its pin has rested released for 100 ms: a fire
    // pin that comes up low at power-up -- floating while the FPGA
    // configures, a board fault -- reads released, not as a button held from
    // boot (which on a CoCo also holds a keyboard row, and BASIC then reads no
    // key at all).  A stick plugged in released arms within the 100 ms.
    //
    // Both run on one 62.5 us tick (16 per ms), and the arming on one in 64
    // of those (4 ms), so that each button needs one six-bit counter rather
    // than sixteen-plus bits at the full clock: the CoCo 3 fills its FPGA to
    // the last LUT.
    localparam SB_N = CLK_HZ / 256000;     // a sub-tick, 16 to a tick
    localparam SW   = $clog2(SB_N);
    reg [SW-1:0] sb_c;
    reg [3:0]    sb_n;        // sub-ticks, 0..15: the 16th is the tick
    reg [5:0]    tk_n;        // ticks, 0..63: one in 64 (4 ms) times the arming
    reg          sb, tk, tk_slow, tk_drain;
    wire         sb_end = (sb_c == SB_N[SW-1:0] - 1'b1);
    always @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            sb_c <= {SW{1'b0}}; sb_n <= 4'd0; tk_n <= 6'd0;
            sb <= 1'b0; tk <= 1'b0; tk_slow <= 1'b0; tk_drain <= 1'b0;
        end else begin
            sb       <= sb_end && (sb_n != 4'd15);
            tk       <= sb_end && (sb_n == 4'd15);
            tk_slow  <= sb_end && (sb_n == 4'd15) && (tk_n == 6'd63);
            tk_drain <= sb_end && (sb_n == 4'd15) && (tk_n[1:0] == 2'd0);
            sb_c     <= sb_end ? {SW{1'b0}} : sb_c + 1'b1;
            if (sb_end) sb_n <= sb_n + 4'd1;
            if (sb_end && (sb_n == 4'd15)) tk_n <= tk_n + 6'd1;
        end
    fire_in #(.ATT_T(ATT_US / 62), .DEB_T(DEB_MS * 16))
        r_fire (.clk(clk), .rst_n(rst_n), .sub(sb), .tick(tk), .tick_slow(tk_slow), .drain(tk_drain),
                .pin_n(btn_right_pin_n), .state_n(btn_right_n));
    fire_in #(.ATT_T(ATT_US / 62), .DEB_T(DEB_MS * 16))
        l_fire (.clk(clk), .rst_n(rst_n), .sub(sb), .tick(tk), .tick_slow(tk_slow), .drain(tk_drain),
                .pin_n(btn_left_pin_n),  .state_n(btn_left_n));


endmodule


// ---------------------------------------------------------------------------
// pin_armed -- `armed` goes high, and stays high, once `pressed` has been low
// for ARM_MS milliseconds in a row.  A button gated by it reads released from
// power-up until its pin has shown it really is released.
// ---------------------------------------------------------------------------
module pin_armed #(
    parameter CLK_HZ = 27_000_000,
    parameter ARM_MS = 100
) (
    input  wire clk,
    input  wire rst_n,
    input  wire pressed,      // synchronised, 1 = pressed
    output reg  armed
);
    localparam MS_N = CLK_HZ / 1000;
    localparam PW   = $clog2(MS_N);
    reg [PW-1:0] pre;
    reg [7:0]    run;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pre <= {PW{1'b0}}; run <= 8'd0; armed <= 1'b0;
        end else if (!armed) begin
            if (pressed) begin
                pre <= {PW{1'b0}}; run <= 8'd0;
            end else if (pre == MS_N[PW-1:0] - 1'b1) begin
                pre <= {PW{1'b0}};
                if (run == ARM_MS[7:0] - 8'd1) armed <= 1'b1;
                else                           run   <= run + 8'd1;
            end else pre <= pre + 1'b1;
        end
    end
endmodule


// ---------------------------------------------------------------------------
// fire_filter -- one fire button: synchronised, then filtered
//
// The filter is ASYMMETRIC, and that matters more than it looks.
//
//   press    the pin must be low for ATT_US (2 ms) IN TOTAL.  Low time adds
//            up; high time drains it again at a quarter of the rate.  A fixed
//            "low for 2 ms in a row" would be a trap for a worn switch: chatter
//            whose make periods are shorter than that never presents a stable
//            low, so the press is not delayed, it is *discarded entirely* --
//            the button does nothing while reading fine on a meter.  (That is
//            why this was a plain 200 us until 2026-11-24.)  Summed, a
//            chattering press that is closed a fifth of the time or more
//            still gets through, while a stray blip on a released line -- a
//            leaky switch, a long cable on the FPGA's weak pull-up -- drains
//            away long before it adds up to a press.
//   release  the pin must be high for DEB_MS (2 ms) in a row.  Once the press
//            is latched the output is held low across the whole bounce, which
//            suppresses double shots and phantom keypresses.
// ---------------------------------------------------------------------------
module fire_filter #(
    parameter CLK_HZ = 27_000_000,
    parameter DEB_MS = 2,
    parameter ATT_US = 2000
) (
    input  wire clk,
    input  wire rst_n,
    input  wire pin_n,        // raw, active low
    output reg  state_n       // filtered, active low
);
    localparam DEB_N = (CLK_HZ / 1000)      * DEB_MS;
    localparam ATT_N = (CLK_HZ / 1_000_000) * ATT_US;
    localparam MAXN  = (DEB_N > ATT_N) ? DEB_N : ATT_N;
    localparam CW    = $clog2(MAXN + 1);

    reg [1:0]    sync;
    reg [1:0]    dk;          // the drain runs one clock in four
    reg [CW-1:0] cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync <= 2'b11; dk <= 2'd0; cnt <= {CW{1'b0}}; state_n <= 1'b1;
        end else begin
            sync <= {sync[0], pin_n};
            dk   <= dk + 2'd1;
            if (state_n) begin
                // released: add up the low time
                if (!sync[1]) begin
                    if (cnt == ATT_N[CW-1:0]) begin state_n <= 1'b0; cnt <= {CW{1'b0}}; end
                    else                         cnt <= cnt + 1'b1;
                end else if (cnt != {CW{1'b0}} && dk == 2'd0) cnt <= cnt - 1'b1;
            end else begin
                // pressed: high for DEB_N in a row
                if (!sync[1])                          cnt <= {CW{1'b0}};
                else if (cnt == DEB_N[CW-1:0]) begin   state_n <= 1'b1; cnt <= {CW{1'b0}}; end
                else                                   cnt <= cnt + 1'b1;
            end
        end
    end
endmodule


// ---------------------------------------------------------------------------
// fire_in -- one fire button on shared ticks: fire_filter's filter and
// pin_armed's power-up rule in one six-bit counter, small enough for the
// CoCo 3.
//
//   not armed  reads released until ARM_S slow ticks (25 x 4 ms = 100 ms)
//              have passed with no low sample; any low sample starts again
//   sample     a tick reads LOW if the pin was low at 12 or more of the 15
//              sub-ticks before it (3.9 us apart).  Fast flicker on a
//              released line -- a worn switch that leaks once let go -- is
//              mostly high, so it neither adds up to a press nor keeps a
//              pressed button from releasing; a pressed contact through a
//              poor joint, which pulls the line only near the threshold and
//              flickers, is mostly low, so it still presses (a little later:
//              at 70% low, in about 20 ms).  A plain majority, 8 of 15, let
//              40% flicker add up to a press.  (Sampled at the
//              tick alone, a J1 stick's fire stuck down; demanding the whole
//              tick low, J2's fire on one board never pressed: 2026-11-24.)
//   press      low samples add up, high ones drain on `drain` (a quarter of
//              the ticks); ATT_T of them (32 = 2 ms) is a press.  See
//              fire_filter for why summed and not "low in a row".
//   release    high for DEB_T ticks in a row (32 = 2 ms)
// ---------------------------------------------------------------------------
module fire_in #(
    parameter ATT_T = 32,
    parameter DEB_T = 32,
    parameter ARM_S = 25
) (
    input  wire clk,
    input  wire rst_n,
    input  wire sub,          // 3.9 us, the 15 sub-ticks between ticks
    input  wire tick,         // 62.5 us
    input  wire tick_slow,    // 4 ms
    input  wire drain,        // one tick in four
    input  wire pin_n,        // raw, active low
    output reg  state_n       // filtered, active low
);
    localparam CW = 6;
    reg [1:0]    sync;
    reg [CW-1:0] cnt;
    reg          armed;
    reg [3:0]    lc;          // sub-ticks since the last tick that found it low
    wire         lo = lc[3] & lc[2];   // 12 of 15 or more: this tick is low
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync <= 2'b11; cnt <= {CW{1'b0}}; armed <= 1'b0; state_n <= 1'b1;
            lc <= 4'd0;
        end else begin
            sync    <= {sync[0], pin_n};
            if (tick)                lc <= 4'd0;
            else if (sub && !sync[1]) lc <= lc + 4'd1;
            if (!armed) begin
                // any low sample starts it again (a whole tick low, as
                // below: flicker must not keep a button from ever arming)
                if (tick && lo)                            cnt <= {CW{1'b0}};
                else if (tick_slow) begin
                    if (cnt == ARM_S[CW-1:0] - 1'b1) begin armed <= 1'b1; cnt <= {CW{1'b0}}; end
                    else                                   cnt <= cnt + 1'b1;
                end
            end else if (tick) begin
                if (state_n) begin
                    if (lo) begin
                        if (cnt == ATT_T[CW-1:0]) begin state_n <= 1'b0; cnt <= {CW{1'b0}}; end
                        else                         cnt <= cnt + 1'b1;
                    end else if (cnt != {CW{1'b0}} && drain) cnt <= cnt - 1'b1;
                end else begin
                    if (lo)                              cnt <= {CW{1'b0}};
                    else if (cnt == DEB_T[CW-1:0]) begin state_n <= 1'b1; cnt <= {CW{1'b0}}; end
                    else                                 cnt <= cnt + 1'b1;
                end
            end
        end
    end
endmodule

`default_nettype wire
