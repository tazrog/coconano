// ---------------------------------------------------------------------------
// buttons.v -- debounce S1/S2 and turn them into single-clock press pulses
//
// The Tang Nano 20K's tactile switches bounce for a few milliseconds. A press
// is accepted only once the raw input has held its new level for DEBOUNCE_MS.
//
// Every timer here counts milliseconds, from one shared tick (button_ms_tick),
// not clocks.  Five buttons' worth of 19- and 26-bit clock counters, each with
// its own adder and compare, came to about 250 LUTs on a part that was full;
// one 15-bit prescaler and 4- and 11-bit counters do the same job.  A count
// is then only good to the millisecond, which no finger can tell.
//
// Both buttons are active low (pulled up, shorted to ground when pressed).
//
// Every button starts DISARMED: out of reset it reads released, and gives no
// press, until its pin has been seen released for a whole 100 ms period
// (button_arm_tick's).
// A pin that comes up low -- floating while the FPGA configures, a board
// fault, a stick that grounds pin 6, a switch held through power-up -- is
// then simply not a button until it is let go, instead of a press at boot:
// a reset, a menu, a display-mode change, or a fire button sitting on a
// keyboard row so that BASIC reads no key at all.
// ---------------------------------------------------------------------------

`default_nettype none

// ---------------------------------------------------------------------------
// button_ms_tick -- one clock in every CLK_HZ/1000: the buttons' time base
// ---------------------------------------------------------------------------
module button_ms_tick #(
    parameter CLK_HZ = 27_000_000
) (
    input  wire clk,
    input  wire rst_n,
    output reg  tick
);
    localparam DIV = CLK_HZ / 1000;
    localparam W   = $clog2(DIV);
    reg [W-1:0] n;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            n    <= {W{1'b0}};
            tick <= 1'b0;
        end else begin
            tick <= (n == DIV[W-1:0] - 1'b1);
            n    <= (n == DIV[W-1:0] - 1'b1) ? {W{1'b0}} : n + 1'b1;
        end
    end
endmodule

module button_debounce #(
    parameter DEBOUNCE_MS = 10
) (
    input  wire clk,
    input  wire rst_n,
    input  wire tick,        // button_ms_tick
    input  wire arm_tick,    // button_arm_tick: one clock every 100 ms
    input  wire btn_n,       // raw, active low
    output reg  level,       // debounced, active high
    output reg  press        // one-clock pulse on the press edge
);

    localparam CW = $clog2(DEBOUNCE_MS + 1);

    reg meta, sync;
    always @(posedge clk) begin
        meta <= ~btn_n;
        sync <= meta;
    end

    reg [CW-1:0] count;
    reg          armed;
    reg          dirty;      // read pressed since the last arm_tick

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= {CW{1'b0}};
            level <= 1'b0;
            press <= 1'b0;
            armed <= 1'b0;
            dirty <= 1'b1;
        end else if (!armed) begin
            // Arms at the first arm_tick that ends a whole 100 ms period
            // with no pressed sample in it: 100-200 ms of rest.  The period
            // is timed by one counter for every button, not one each -- the
            // CoCo 3 fills its FPGA to the last LUT.
            // The pin is looked at once a millisecond (tick), not every
            // clock.  Seen every clock, a single-clock glitch -- noise on a
            // long lead to a case switch -- in each 100 ms kept the button
            // from ever arming: the CoCo 2's RESET did nothing at all, tap or
            // hold.  A pin truly held low is still low at every tick.
            level <= 1'b0;
            press <= 1'b0;
            if (sync && tick)  dirty <= 1'b1;
            else if (arm_tick) begin
                if (!dirty)    armed <= 1'b1;
                dirty <= 1'b0;
            end
        end else begin
            // Looked at once a millisecond, and the count is an integrator,
            // not a run length: a millisecond at the new level adds one, a
            // millisecond back at the old one takes one away.  A run length
            // -- any sample at the old level zeroes it -- needed 10 ms of
            // unbroken contact, and a slightly chattery switch never gave a
            // short tap that: the CoCo 2's RESET did a hold's cold start
            // every time and a tap's warm one only now and then.  A press
            // that is closed most of the time now gets through; a blip
            // shorter than DEBOUNCE_MS still does not.
            press <= 1'b0;
            if (tick) begin
                if (sync != level) begin
                    if (count == DEBOUNCE_MS[CW-1:0] - {{(CW-1){1'b0}}, 1'b1}) begin
                        count <= {CW{1'b0}};
                        level <= sync;
                        press <= sync;  // pulse only on the press, not release
                    end else
                        count <= count + {{(CW-1){1'b0}}, 1'b1};
                end else if (count != {CW{1'b0}})
                    count <= count - {{(CW-1){1'b0}}, 1'b1};
            end
        end
    end

endmodule

// ---------------------------------------------------------------------------
// button_arm_tick -- one clock in every 100 of button_ms_tick's: the period
// over which button_debounce decides that a button is at rest.
// ---------------------------------------------------------------------------
module button_arm_tick (
    input  wire clk,
    input  wire rst_n,
    input  wire tick,        // button_ms_tick
    output reg  arm_tick
);
    reg [6:0] n;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            n <= 7'd0; arm_tick <= 1'b0;
        end else begin
            arm_tick <= tick && (n == 7'd99);
            if (tick) n <= (n == 7'd99) ? 7'd0 : n + 7'd1;
        end
    end
endmodule

// ---------------------------------------------------------------------------
// button_tap -- a debounced button as a tap or a hold
//
// tap:  one clock as the button is let go, if it was down less than HOLD_N
//       ticks.  The menu acts on these, not on the press, so that a hold
//       does nothing but its own job.
// hold: one clock as the button has been down HOLD_N ticks, then nothing
//       until it is let go -- holding it down must not repeat.
// ---------------------------------------------------------------------------
module button_tap #(
    parameter HOLD_N = 1500                   // 1.5 s of 1 ms ticks
) (
    input  wire clk,
    input  wire rst_n,
    input  wire tick,                         // button_ms_tick
    input  wire level,                        // debounced, active high
    output reg  tap,
    output reg  hold
);
    localparam W = $clog2(HOLD_N + 1);
    reg [W-1:0] n;
    reg         was;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            n    <= {W{1'b0}};
            was  <= 1'b0;
            tap  <= 1'b0;
            hold <= 1'b0;
        end else begin
            was  <= level;
            tap  <= was && !level && n != HOLD_N[W-1:0];
            // on the tick that takes n to HOLD_N, and so only once
            hold <= level && tick && n == HOLD_N[W-1:0] - {{(W-1){1'b0}}, 1'b1};
            if (!level)                            n <= {W{1'b0}};
            else if (tick && n != HOLD_N[W-1:0])   n <= n + {{(W-1){1'b0}}, 1'b1};
        end
    end
endmodule

`default_nettype wire

