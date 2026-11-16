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
    parameter ATT_US  = 200          // fire button PRESS filter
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

    localparam DEB_N = (CLK_HZ / 1000)      * DEB_MS;   // 54000 = 2 ms
    localparam ATT_N = (CLK_HZ / 1_000_000) * ATT_US;   //  5400 = 200 us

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
    // Two flip-flops to cross into this clock domain, then a counter that only
    // lets a level through once it has held long enough.  A real CoCo has no
    // debounce at all, but a bouncing contact there costs a spurious keypress
    // on row 0 or 1 as well as a double shot, because the buttons sit in
    // parallel with the keyboard matrix.
    //
    // The filter is ASYMMETRIC, and that matters more than it looks.  A single
    // 2 ms threshold in both directions is a trap for a worn switch: chatter
    // whose make periods are shorter than 2 ms never presents a stable low for
    // long enough, so the press is not delayed, it is *discarded entirely* --
    // the button simply does nothing while reading fine on a meter and working
    // on a real CoCo.  So:
    //
    //   press    200 us, long enough to throw out noise picked up on a
    //            breadboard wire, short enough that any real contact closure
    //            gets through
    //   release  2 ms, unchanged, and it is this half that does the real work
    //            -- once the press is latched the output is held low across
    //            the whole bounce, which suppresses double shots and phantom
    //            keypresses better than the symmetric version did, because the
    //            output no longer oscillates during chatter
    reg [1:0]  r_sync, l_sync;
    reg [17:0] r_cnt, l_cnt;
    reg        r_state, l_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_sync  <= 2'b11; l_sync <= 2'b11;
            r_cnt   <= 18'd0; l_cnt  <= 18'd0;
            r_state <= 1'b1;  l_state <= 1'b1;
        end else begin
            r_sync <= {r_sync[0], btn_right_pin_n};
            l_sync <= {l_sync[0], btn_left_pin_n};

            // active low, so a high `_state` is "released" and the pending
            // change is a press
            if (r_sync[1] == r_state) r_cnt <= 18'd0;
            else if (r_cnt == (r_state ? ATT_N[17:0] : DEB_N[17:0])) begin
                r_state <= r_sync[1];
                r_cnt   <= 18'd0;
            end else r_cnt <= r_cnt + 18'd1;

            if (l_sync[1] == l_state) l_cnt <= 18'd0;
            else if (l_cnt == (l_state ? ATT_N[17:0] : DEB_N[17:0])) begin
                l_state <= l_sync[1];
                l_cnt   <= 18'd0;
            end else l_cnt <= l_cnt + 18'd1;
        end
    end

    assign btn_right_n = r_state;
    assign btn_left_n  = l_state;


endmodule

`default_nettype wire
