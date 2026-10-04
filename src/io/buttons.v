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

`default_nettype wire
