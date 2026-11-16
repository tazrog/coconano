// ---------------------------------------------------------------------------
// coco_joystick.v -- CoCo 2 joystick interface
//
// A real CoCo 2 has no ADC.  Its custom analog IC (IC3 in the service manual,
// section 4.9) contains a 6-bit DAC, a 4-input analog multiplexer and a
// comparator.  Software reads a stick by successive approximation: it selects
// an axis, writes a trial value to the DAC, and looks at the comparator output
// on PIA0 PA7.  Colour BASIC's JOYSTK() binary-searches that in eight steps.
//
//   axis select   {SelB, SelA} = {PIA0 CB2, PIA0 CA2}
//       0  Joy 0   right stick X        (BASIC JOYSTK(0))
//       1  Joy 1   right stick Y        (BASIC JOYSTK(1))
//       2  Joy 2   left  stick X        (BASIC JOYSTK(2))
//       3  Joy 3   left  stick Y        (BASIC JOYSTK(3))
//
//   DAC value     PIA1 PA[7:2], six bits
//   comparator    PIA0 PA7
//   fire buttons  right -> PIA0 PA0, left -> PIA0 PA1, active low, wired in
//                 parallel with the keyboard matrix rows
//
// This module reproduces that exactly, but does the comparison digitally: it
// holds a 6-bit position per axis and compares it against the DAC register.
// Software cannot tell the difference.
//
// Axis positions come from either source:
//   SRC_PAD  a USB gamepad through the Pico bridge -- works with no extra
//            hardware, digital directions snap to the end stops
//   SRC_ADC  real CoCo joysticks through an external SPI ADC on the 6-pin DIN
//            45322 jacks -- see docs/joysticks.md for the wiring.  Every Tandy
//            stick is the same five-wire arrangement, two 100K pots and a
//            switch, so 26-3008, 26-3012/A and 26-3012B all read identically
//            here.  The Deluxe's second button is its pin 6, fire 2, which
//            coco2_top.v puts on PIA0 PA2 (right) and PA3 (left), as a CoCo 3
//            does; a one-button stick has no pin 6 and is unaffected.
// ---------------------------------------------------------------------------

`default_nettype none

module coco_joystick (
    input  wire        clk,
    input  wire        rst_n,

    // from PIA1 port A: the six DAC bits are PA7..PA2
    input  wire [7:0]  pia1_pa_out,
    // from PIA0: CA2 is SelA, CB2 is SelB
    input  wire        sel_a,
    input  wire        sel_b,

    // USB gamepad, from the Pico bridge (kbd_bridge)
    input  wire        pad_present,
    input  wire        pad_l, pad_r, pad_u, pad_d,
    input  wire        pad_a, pad_b,

    // real joysticks via an external SPI ADC (see docs/joysticks.md).
    // adc_valid stays low until that hardware is fitted, and the gamepad is
    // used instead.
    input  wire        adc_valid,
    input  wire [6:0]  adc_ax0, adc_ax1, adc_ax2, adc_ax3,
    input  wire        adc_btn_right_n, adc_btn_left_n,

    output wire        comparator,        // -> PIA0 PA7
    output wire        btn_right_n,       // -> PIA0 PA0, active low
    output wire        btn_left_n         // -> PIA0 PA1, active low
);

    // Seven bits of stick position against the DAC's six.  See the comparator
    // note below: the extra bit is not resolution, it is headroom.
    localparam [6:0] CENTRE = 7'd64;
    localparam [6:0] MIN    = 7'd0;
    localparam [6:0] MAX    = 7'd127;

    // --- gamepad: digital directions snap to the end stops ------------------
    wire [6:0] pad_x = pad_l ? MIN : (pad_r ? MAX : CENTRE);
    wire [6:0] pad_y = pad_u ? MIN : (pad_d ? MAX : CENTRE);

    // --- choose the axis source ---------------------------------------------
    // With no ADC fitted and no gamepad plugged in, every axis reads centred,
    // which is what an unconnected CoCo joystick port does.
    wire [6:0] ax0 = adc_valid ? adc_ax0 : (pad_present ? pad_x : CENTRE);
    wire [6:0] ax1 = adc_valid ? adc_ax1 : (pad_present ? pad_y : CENTRE);
    wire [6:0] ax2 = adc_valid ? adc_ax2 : CENTRE;
    wire [6:0] ax3 = adc_valid ? adc_ax3 : CENTRE;

    reg [6:0] axis;
    always @(*) begin
        case ({sel_b, sel_a})
            2'd0: axis = ax0;
            2'd1: axis = ax1;
            2'd2: axis = ax2;
            2'd3: axis = ax3;
        endcase
    end

    // --- comparator ----------------------------------------------------------
    // The DAC is PIA1 PA7..PA2, MSB first.  The comparator output is high when
    // the joystick voltage exceeds the DAC's, which is the sense Colour
    // BASIC's successive-approximation loop expects.
    wire [5:0] dac = pia1_pa_out[7:2];

    // The DAC's full-scale output is 63/64 of its reference, while the pot is
    // a divider across the whole supply -- so on real hardware a stick pushed
    // hard over sits ABOVE even DAC code 63 and the comparator stays high
    // there.  Comparing six bits against six made that impossible: the last
    // trial of a successive approximation is "is the stick above 63", 63 > 63
    // is false, and the top code could never be returned.  Every axis stopped
    // at 62, so a game that tests for the end of travel -- Downland's right,
    // and the same edge on every other axis -- saw the stick as not quite
    // there however hard it was held.
    //
    // So the stick carries a seventh bit and the DAC is shifted up to meet it:
    // 127 > 126 is true, the top code comes back, and nothing else moves --
    // a centred stick still converges on 31/32 and a stick at the bottom on 0.
    wire [6:0] dac_hi = {dac, 1'b0};

    reg cmp_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) cmp_r <= 1'b0;
        else        cmp_r <= (axis > dac_hi);
    end

    assign comparator = cmp_r;

    // --- fire buttons --------------------------------------------------------
    // Momentary contacts to ground, so active low -- and they are on their own
    // FPGA pins, which do not care in the slightest whether the ADC is
    // answering.  These used to be selected by `adc_valid`, so every dropout
    // reported the button as RELEASED while it was being held: press it, PEEK
    // $FF00 at the wrong moment and you read 127 instead of 126.  A single
    // glitched SPI frame was enough to open that window, which on a breadboard
    // happens often enough to look like an unreliable button.
    //
    // Two switches wired to one PIA input are parallel contacts, so the
    // sources are ANDed active-low: either one pulled low pulls the line low.
    // That is what the hardware does and it needs no validity flag at all.
    assign btn_right_n = adc_btn_right_n & ~(pad_present & pad_a);
    assign btn_left_n  = adc_btn_left_n  & ~(pad_present & pad_b);

endmodule

`default_nettype wire
