// ---------------------------------------------------------------------------
// pia6821.v -- Motorola MC6821 Peripheral Interface Adapter
//
// Register map (RS = address bits 1:0):
//   00  Data Direction A / Output A   (selected by CRA[2])
//   01  Control A
//   10  Data Direction B / Output B   (selected by CRB[2])
//   11  Control B
//
// Control register:
//   [0]    CA1/CB1 interrupt enable
//   [1]    CA1/CB1 edge:  0 = falling, 1 = rising
//   [2]    0 = access DDR, 1 = access data register
//   [3:5]  CA2/CB2 control -- [5]=1 puts CA2/CB2 in output mode, where [3]
//          is the level in the "set/reset" mode selected by [4]=1
//   [6]    CA2/CB2 interrupt flag  (read-only)
//   [7]    CA1/CB1 interrupt flag  (read-only)
//
// Reading the data register clears that side's interrupt flags -- this is how
// Color BASIC acknowledges the 60 Hz field-sync interrupt.
//
// Port A reads the pin level on every bit.  Port B reads back the output
// register on bits programmed as outputs.  That asymmetry is real 6821
// behaviour and the CoCo's keyboard scan depends on it.
// ---------------------------------------------------------------------------

`default_nettype none

module pia6821 (
    input  wire       clk,
    input  wire       rst_n,

    // CPU interface
    input  wire       cs,          // chip select
    input  wire [1:0] rs,          // register select (address 1:0)
    input  wire       rnw,
    input  wire [7:0] din,
    output reg  [7:0] dout,
    input  wire       e_falling,   // write strobe / flag-clear strobe

    // Port A
    input  wire [7:0] pa_in,
    output wire [7:0] pa_out,
    output wire [7:0] pa_ddr,
    input  wire       ca1_in,
    output wire       ca2_out,

    // Port B
    input  wire [7:0] pb_in,
    output wire [7:0] pb_out,
    output wire [7:0] pb_ddr,
    input  wire       cb1_in,
    output wire       cb2_out,

    output wire       irq,         // active high; invert at the CPU
    output wire [7:0] dbg_cra,     // bit 0 = CA1 enable, bit 7 = CA1 flag
    output wire [7:0] dbg_crb
);

    reg [7:0] ddra, ora, cra;
    reg [7:0] ddrb, orb, crb;

    assign dbg_cra = cra;
    assign dbg_crb = crb;

    assign pa_ddr  = ddra;
    assign pb_ddr  = ddrb;
    assign pa_out  = ora;
    assign pb_out  = orb;
    assign ca2_out = cra[5] ? cra[3] : 1'b1;
    assign cb2_out = crb[5] ? crb[3] : 1'b1;

    // --- CA1 / CB1 edge detection ------------------------------------------
    reg ca1_d, cb1_d;
    always @(posedge clk) begin
        ca1_d <= ca1_in;
        cb1_d <= cb1_in;
    end

    wire ca1_edge = cra[1] ? (ca1_in & ~ca1_d) : (~ca1_in & ca1_d);
    wire cb1_edge = crb[1] ? (cb1_in & ~cb1_d) : (~cb1_in & cb1_d);

    // --- read data ----------------------------------------------------------
    // Both ports read the output register where driven.  A real 6821 port A
    // reads its pins, but a driven pin sits at the level driving it, and on
    // PIA1 those are the DAC bits: Canyon Climber's footstep is
    // LDB $FF20 / EORB #$40 / STB $FF20, which never toggled while this read
    // the cassette input alone -- leaving only the pops of its DC steps.
    wire [7:0] pa_read = (ora & ddra) | (pa_in & ~ddra);
    wire [7:0] pb_read = (orb & ddrb) | (pb_in & ~ddrb);

    always @(*) begin
        case (rs)
            2'b00: dout = cra[2] ? pa_read : ddra;
            2'b01: dout = cra;
            2'b10: dout = crb[2] ? pb_read : ddrb;
            2'b11: dout = crb;
        endcase
    end

    wire access   = cs && e_falling;
    wire rd_pa    = access &&  rnw && (rs == 2'b00) && cra[2];
    wire rd_pb    = access &&  rnw && (rs == 2'b10) && crb[2];
    wire wr       = access && !rnw;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ddra <= 8'h00; ora <= 8'h00; cra <= 8'h00;
            ddrb <= 8'h00; orb <= 8'h00; crb <= 8'h00;
        end else begin
            // Interrupt flags set on the programmed edge and are cleared by a
            // read of the corresponding data register.
            if (ca1_edge) cra[7] <= 1'b1;
            if (cb1_edge) crb[7] <= 1'b1;
            if (rd_pa) begin cra[7] <= 1'b0; cra[6] <= 1'b0; end
            if (rd_pb) begin crb[7] <= 1'b0; crb[6] <= 1'b0; end

            if (wr) begin
                case (rs)
                    2'b00: if (cra[2]) ora  <= din; else ddra <= din;
                    2'b01: cra[5:0] <= din[5:0];   // flags are read-only
                    2'b10: if (crb[2]) orb  <= din; else ddrb <= din;
                    2'b11: crb[5:0] <= din[5:0];
                endcase
            end
        end
    end

    assign irq = (cra[7] & cra[0]) | (cra[6] & cra[3])
               | (crb[7] & crb[0]) | (crb[6] & crb[3]);

endmodule

`default_nettype wire
