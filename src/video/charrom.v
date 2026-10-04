// ---------------------------------------------------------------------------
// charrom.v -- the character generator, shared by the GIME and the menu
// ---------------------------------------------------------------------------
`default_nettype none


// --- character generator, shared -------------------------------------------
// The VDG and the menu overlay draw from the same 2 KB image, so it is one
// module with two read ports rather than two separate copies.  GowinSynthesis
// still builds it out of two pROMs -- it has no true dual-port ROM -- so this
// costs exactly what the duplicate did; what it buys is one definition of the
// contents.  Both ports have the one clock of read latency the two pipelines
// were already built around.
module coco_charrom (
    input  wire        clk,
    input  wire [10:0] a_addr,
    output reg  [7:0]  a_dout,
    input  wire [10:0] b_addr,
    output reg  [7:0]  b_dout
);

    reg [7:0] mem [0:2047];

    initial $readmemh("charrom.hex", mem);

    always @(posedge clk) begin
        a_dout <= mem[a_addr];
        b_dout <= mem[b_addr];
    end

endmodule

`default_nettype wire
