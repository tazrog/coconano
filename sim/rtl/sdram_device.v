// ---------------------------------------------------------------------------
// sdram_device.v -- a behavioural SDRAM, so the real controller can be run
// ---------------------------------------------------------------------------
// This is the gap this project had: `src/sdram/sdram.v` -- nand2mario's
// controller, the thing that actually talks to the in-package die -- had never
// been simulated here at all.  sim/ram_arbiter.py models the ARBITER over it,
// and sim/rtl/ram_model.v replaces both.  Neither exercises the controller's
// own command sequence, so a misunderstanding of it would show up for the
// first time on hardware, which is exactly where it did.
//
// What is modelled: mode register set, bank activate, read and write with
// auto-precharge, auto-refresh, CAS latency, burst length 1, and DQM byte
// masking on writes.  Enough to answer "does the controller read back what it
// wrote", which is the question.
//
// What is NOT modelled: any timing constraint.  tRP, tRCD, tRC, tWR and the
// refresh interval are not checked, and the data window is driven wide on
// purpose -- see DQ_HOLD.  Getting the half-cycle alignment right is what
// PSDA_SEL does on real silicon and it cannot be settled here; what CAN be
// settled here is whether the sequence is right at all.
//
// Sized by WORDS rather than to the part's full 8 MB (the CoCo 3 used 512 KB, the
// CoCo 2's extended memory 1 MB): 2M words of four-state Verilog is a quarter of a gigabyte
// of host memory for nothing.  An access above it is reported rather than
// silently wrapped.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sdram_device #(
    parameter ROW_WIDTH  = 11,
    parameter COL_WIDTH  = 8,
    parameter BANK_WIDTH = 2,
    parameter CAS        = 2,
    // Words of memory actually backed.  512 KB = 128K words.
    parameter WORDS      = 131072,
    // Device clocks the read data is held for.  The controller samples DQ on
    // ITS clock, which the 180-degree shift puts in the middle of a device
    // cycle; holding two removes the half-cycle question from a test that is
    // not about the half cycle.
    parameter DQ_HOLD    = 2
)(
    inout  wire [31:0] SDRAM_DQ,
    input  wire [ROW_WIDTH-1:0]  SDRAM_A,
    input  wire [BANK_WIDTH-1:0] SDRAM_BA,
    input  wire        SDRAM_nCS,
    input  wire        SDRAM_nWE,
    input  wire        SDRAM_nRAS,
    input  wire        SDRAM_nCAS,
    input  wire        SDRAM_CLK,
    input  wire        SDRAM_CKE,
    input  wire [3:0]  SDRAM_DQM
);

    localparam NBANK = 1 << BANK_WIDTH;
    // Verilog-2001 has no part-select of a parameter, so these are the
    // four-bit forms the counters below actually use.
    localparam [3:0] CAS4  = CAS;
    localparam [3:0] HOLD4 = DQ_HOLD;

    localparam [2:0] CMD_MRS   = 3'b000,
                     CMD_REF   = 3'b001,
                     CMD_PRE   = 3'b010,
                     CMD_ACT   = 3'b011,
                     CMD_WRITE = 3'b100,
                     CMD_READ  = 3'b101;

    // NOT called `cell`: that is a reserved word in Verilog-2001's library and
    // config syntax, and iverilog rejects the declaration with a bare "syntax
    // error" that points at the line after it.
    reg [31:0] word [0:WORDS-1];
    reg [ROW_WIDTH-1:0] open_row [0:NBANK-1];
    reg [NBANK-1:0]     row_open;

    // Statistics, so a testbench can assert that traffic really happened
    // rather than merely that nothing broke.
    integer n_read, n_write, n_refresh, n_act, n_oob, n_norow;

    integer i;
    initial begin
        for (i = 0; i < WORDS; i = i + 1) word[i] = 32'h00000000;
        for (i = 0; i < NBANK; i = i + 1) open_row[i] = 0;
        row_open  = 0;
        n_read    = 0;  n_write = 0;  n_refresh = 0;
        n_act     = 0;  n_oob   = 0;  n_norow   = 0;
        // These MUST start defined.  `hold` gates the DQ driver, and an X
        // there makes the conditional drive X onto the bus instead of Z --
        // so every write stores X and every read returns it, which looks
        // exactly like a dead memory and is a dead testbench.
        lat       = 4'd0;
        hold      = 4'd0;
        dq_val    = 32'd0;
    end

    wire [2:0] cmd = {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE};
    wire       sel = SDRAM_CKE && !SDRAM_nCS;

    reg [31:0] dq_val;
    reg [3:0]  lat, hold;
    reg [31:0] wnew;
    integer    wa;

    assign SDRAM_DQ = (hold != 4'd0) ? dq_val : 32'bz;

    always @(posedge SDRAM_CLK) begin
        // --- the data window, scheduled CAS cycles after a READ ------------
        if (lat == 4'd1) hold <= HOLD4;
        else if (hold != 4'd0) hold <= hold - 4'd1;

        if (lat != 4'd0) lat <= lat - 4'd1;

        if (sel) begin
            case (cmd)
            CMD_ACT: begin
                open_row[SDRAM_BA] <= SDRAM_A;
                row_open[SDRAM_BA] <= 1'b1;
                n_act = n_act + 1;
            end

            CMD_READ: begin
                if (!row_open[SDRAM_BA]) n_norow = n_norow + 1;
                wa = {SDRAM_BA, open_row[SDRAM_BA], SDRAM_A[COL_WIDTH-1:0]};
                if (wa >= WORDS) begin
                    n_oob  = n_oob + 1;
                    dq_val <= 32'hDEADBEEF;
                end else begin
                    dq_val <= word[wa];
                end
                lat    <= CAS4;
                n_read = n_read + 1;
                if (SDRAM_A[10]) row_open[SDRAM_BA] <= 1'b0;   // auto-precharge
            end

            CMD_WRITE: begin
                if (!row_open[SDRAM_BA]) n_norow = n_norow + 1;
                wa = {SDRAM_BA, open_row[SDRAM_BA], SDRAM_A[COL_WIDTH-1:0]};
                if (wa >= WORDS) n_oob = n_oob + 1;
                else begin
                    // DQM is active HIGH to MASK.  The controller writes one
                    // byte and masks the other three.
                    //
                    // Read-modify-write through a plain reg: Verilog-2001 has
                    // no bit-select of an array element as an lvalue, so
                    // `word[wa][7:0] <= x` does not parse.
                    wnew = word[wa];
                    if (!SDRAM_DQM[0]) wnew[7:0]   = SDRAM_DQ[7:0];
                    if (!SDRAM_DQM[1]) wnew[15:8]  = SDRAM_DQ[15:8];
                    if (!SDRAM_DQM[2]) wnew[23:16] = SDRAM_DQ[23:16];
                    if (!SDRAM_DQM[3]) wnew[31:24] = SDRAM_DQ[31:24];
                    word[wa] <= wnew;
                end
                n_write = n_write + 1;
                if (SDRAM_A[10]) row_open[SDRAM_BA] <= 1'b0;
            end

            CMD_REF: n_refresh = n_refresh + 1;
            CMD_PRE: row_open  <= {NBANK{1'b0}};
            CMD_MRS: ;
            default: ;
            endcase
        end
    end

    // --- a byte view, for a testbench to preload and inspect ---------------
    task poke;
        input integer byte_addr;
        input [7:0]   v;
        integer w;
        reg [31:0] t;
        begin
            w = byte_addr >> 2;
            t = word[w];
            case (byte_addr[1:0])
                2'd0: t[7:0]   = v;
                2'd1: t[15:8]  = v;
                2'd2: t[23:16] = v;
                default: t[31:24] = v;
            endcase
            word[w] = t;
        end
    endtask

    function [7:0] peek;
        input integer byte_addr;
        integer w;
        reg [31:0] t;
        begin
            w = byte_addr >> 2;
            t = word[w];
            case (byte_addr[1:0])
                2'd0: peek = t[7:0];
                2'd1: peek = t[15:8];
                2'd2: peek = t[23:16];
                default: peek = t[31:24];
            endcase
        end
    endfunction

endmodule

`default_nettype wire
