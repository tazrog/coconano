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

// The PLL.  CLKOUT is CLKIN multiplied per FBDIV_SEL/IDIV_SEL, generated from
// a real-number half period so the ratios the design depends on are right even
// though nothing here is a phase-locked loop.  CLKOUTP is CLKOUT inverted,
// which is the 180 degrees the SDRAM controller asks for.
module rPLL #(
    parameter FCLKIN = "27", parameter IDIV_SEL = 0, parameter FBDIV_SEL = 0,
    parameter ODIV_SEL = 8, parameter DYN_IDIV_SEL = "false",
    parameter DYN_FBDIV_SEL = "false", parameter DYN_ODIV_SEL = "false",
    parameter DYN_SDIV_SEL = 2, parameter PSDA_SEL = "0000",
    parameter DUTYDA_SEL = "1000", parameter DYN_DA_EN = "false",
    parameter CLKOUT_BYPASS = "false", parameter CLKOUTP_BYPASS = "false",
    parameter CLKOUTD_BYPASS = "false", parameter CLKOUTD_SRC = "CLKOUT",
    parameter CLKOUTD3_SRC = "CLKOUT", parameter CLKFB_SEL = "internal",
    parameter DEVICE = "GW2AR-18C"
) (
    output reg CLKOUT, output reg CLKOUTP, output CLKOUTD, output CLKOUTD3,
    output LOCK,
    input CLKIN, input CLKFB, input RESET, input RESET_P,
    input [5:0] FBDSEL, input [5:0] IDSEL, input [5:0] ODSEL,
    input [3:0] PSDA, input [3:0] DUTYDA, input [3:0] FDLY
);
    // 27 MHz in, times (FBDIV_SEL+1) / (IDIV_SEL+1).
    real half_ns;
    real skew;
    initial begin
        half_ns = 1000.0 / (27.0 * (FBDIV_SEL + 1) / (IDIV_SEL + 1)) / 2.0;
`ifdef SIM_FAST_CLK
        // coco3_sim.py --fast: nothing uses the 135 MHz serial clock once the
        // HDMI transmitter is a stub, and every one of its edges is a pass
        // of the simulator.  Run that PLL at the pixel rate and let CLKDIV
        // pass it through: pclk's edges fall exactly where they did.
        if (half_ns < 4.0) half_ns = half_ns * 5.0;
`endif
        CLKOUT  = 1'b0;
        CLKOUTP = 1'b1;
        // The SDRAM's PLL is a SECOND, independent rPLL on the board.  Both
        // lock to the same 27 MHz crystal, so 54 MHz and pclk are
        // frequency-locked at exactly 2:1 -- but their phase is not, and
        // their insertion delays differ by 4.667 ns.  Free-running generators
        // that both start at t=0 reproduce the ratio and lose the phase,
        // which is the half of it that finds missing synchronisers.
        //
        // So slide this one, and only this one: 54 MHz is the SDRAM clock.
        // +pllskew=<ns> overrides, and `make cdc` sweeps it.
        if (half_ns > 9.0 && half_ns < 9.5) begin
            skew = 7.3;
            if ($value$plusargs("pllskew=%f", skew)) ;
            #(skew);
        end
        forever begin
            #(half_ns) CLKOUT = ~CLKOUT; CLKOUTP = ~CLKOUT;
        end
    end
    assign LOCK      = 1'b1;
    assign CLKOUTD   = 1'b0;
    assign CLKOUTD3  = 1'b0;
endmodule

module CLKDIV #(
    parameter DIV_MODE = "5", parameter GSREN = "false"
) (
    output reg CLKOUT, input HCLKIN, input RESETN, input CALIB
);
    // Counts BOTH edges of HCLKIN, so an odd divide comes out at the right
    // frequency: /5 is a toggle every five half periods.
    integer div, cnt;
    initial begin
        div = (DIV_MODE == "2") ? 2 : (DIV_MODE == "3") ? 3 :
              (DIV_MODE == "4") ? 4 : (DIV_MODE == "5") ? 5 : 5;
`ifdef SIM_FAST_CLK
        div = 1;
`endif
        cnt = 0; CLKOUT = 1'b0;
    end
    always @(HCLKIN) begin
        cnt = cnt + 1;
        if (cnt >= div) begin cnt = 0; CLKOUT = ~CLKOUT; end
    end
endmodule

// The TMDS path only has to exist: nothing here looks at a serial bit.
module OSER10 #(
    parameter GSREN = "false", parameter LSREN = "true"
) (
    output Q, input D0, input D1, input D2, input D3, input D4,
    input D5, input D6, input D7, input D8, input D9,
    input PCLK, input FCLK, input RESET
);
    assign Q = D0;
endmodule

module ELVDS_OBUF (output O, output OB, input I);
    assign O  = I;
    assign OB = ~I;
endmodule
