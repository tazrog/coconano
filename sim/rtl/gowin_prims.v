// Behavioural stand-ins for the Gowin primitives the RTL instantiates, for
// iverilog.  Block RAM powers up zero, as it does on the part.
`timescale 1ns/1ps
// DPX9B is the 9/18-bit shape of the same block; coco_ram64k uses it at 9.
// tools/cartstore_sim.py runs against Gowin's own model instead when the IDE
// is installed.
module DPX9B #(
    parameter READ_MODE0 = 1'b0, parameter READ_MODE1 = 1'b0,
    parameter WRITE_MODE0 = 2'b00, parameter WRITE_MODE1 = 2'b00,
    parameter BIT_WIDTH_0 = 9, parameter BIT_WIDTH_1 = 9,
    parameter BLK_SEL_0 = 3'b000, parameter BLK_SEL_1 = 3'b000,
    parameter RESET_MODE = "SYNC"
) (
    output reg [17:0] DOA, output reg [17:0] DOB,
    input [17:0] DIA, input [17:0] DIB,
    input [13:0] ADA, input [13:0] ADB,
    input WREA, input WREB, input CLKA, input CLKB,
    input CEA, input CEB, input OCEA, input OCEB,
    input RESETA, input RESETB, input [2:0] BLKSELA, input [2:0] BLKSELB
);
    // 2048 x 9 (BIT_WIDTH 9; 18 is not modelled)
    reg [8:0] mem [0:2047];
    wire [8:0] wmask_a = (BIT_WIDTH_0 == 9) ? 9'h1FF : 9'h0FF;
    wire [8:0] rmask_a = wmask_a;
    wire [8:0] rmask_b = (BIT_WIDTH_1 == 9) ? 9'h1FF : 9'h0FF;
    integer n;
    initial begin
        for (n = 0; n < 2048; n = n + 1) mem[n] = 9'h000;
        DOA = 0; DOB = 0;
    end
    always @(posedge CLKA) begin
        if (WREA) begin
            mem[ADA[13:3]] <= (mem[ADA[13:3]] & ~wmask_a) | (DIA[8:0] & wmask_a);
            DOA <= {9'h00, DIA[8:0] & wmask_a};
        end else DOA <= {9'h00, mem[ADA[13:3]] & rmask_a};
    end
    always @(posedge CLKB) DOB <= {9'h00, mem[ADB[13:3]] & rmask_b};
endmodule
