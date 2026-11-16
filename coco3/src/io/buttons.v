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

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= {CW{1'b0}};
            level <= 1'b0;
            press <= 1'b0;
        end else begin
            press <= 1'b0;
            if (sync == level) begin
                count <= {CW{1'b0}};
            end else if (count == DEBOUNCE_MS[CW-1:0]) begin
                count <= {CW{1'b0}};
                level <= sync;
                press <= sync;          // pulse only on the press, not release
            end else if (tick) begin
                count <= count + {{(CW-1){1'b0}}, 1'b1};
            end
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
