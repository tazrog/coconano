// ---------------------------------------------------------------------------
// buttons.v -- debounce S1/S2 and turn them into single-clock press pulses
//
// The Tang Nano 20K's tactile switches bounce for a few milliseconds. A press
// is accepted only once the raw input has held its new level for DEBOUNCE_MS,
// which at 27 MHz is a counter a little over 18 bits wide.
//
// Both buttons are active low (pulled up, shorted to ground when pressed).
// ---------------------------------------------------------------------------

`default_nettype none

module button_debounce #(
    parameter CLK_HZ      = 27_000_000,
    parameter DEBOUNCE_MS = 10
) (
    input  wire clk,
    input  wire rst_n,
    input  wire btn_n,       // raw, active low
    output reg  level,       // debounced, active high
    output reg  press        // one-clock pulse on the press edge
);

    localparam COUNT = (CLK_HZ / 1000) * DEBOUNCE_MS;
    localparam CW    = $clog2(COUNT + 1);

    // two flops first: these pins are asynchronous to everything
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
            end else if (count == COUNT[CW-1:0]) begin
                count <= {CW{1'b0}};
                level <= sync;
                press <= sync;          // pulse only on the press, not release
            end else begin
                count <= count + {{(CW-1){1'b0}}, 1'b1};
            end
        end
    end

endmodule

// ---------------------------------------------------------------------------
// button_tap -- a debounced button as a tap or a hold
//
// tap:  one clock as the button is let go, if it was down less than HOLD_N
//       clocks.  The menu acts on these, not on the press, so that a hold
//       does nothing but its own job.
// hold: one clock as the button has been down HOLD_N clocks, then nothing
//       until it is let go -- holding it down must not repeat.
// ---------------------------------------------------------------------------
module button_tap #(
    parameter HOLD_N = 40_500_000             // 1.5 s at 27 MHz
) (
    input  wire clk,
    input  wire rst_n,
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
            hold <= level && n == HOLD_N[W-1:0] - {{(W-1){1'b0}}, 1'b1};
            if (!level)                    n <= {W{1'b0}};
            else if (n != HOLD_N[W-1:0])   n <= n + {{(W-1){1'b0}}, 1'b1};
        end
    end
endmodule

`default_nettype wire
