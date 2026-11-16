// ---------------------------------------------------------------------------
// A drop-in coco3_ram for simulation: the 512K as a plain array.
// ---------------------------------------------------------------------------
// This deliberately does NOT model the SDRAM.  The controller and the arbiter
// over it are verified by sim/ram_arbiter.py, which is a cycle model of the
// real handshake and is where the four-phase deadlock was found; re-deriving
// that here would test the model against itself.  What this is for is
// everything ELSE -- the GIME, the MMU, the ROM, the CPU and the video -- and
// for those the only thing that matters about memory is that it answers.
//
// It keeps the real module's contract exactly: the toggle handshake, a few
// cycles of latency, 32 bits on the video port, and the low two address bits
// ignored there.  Same module name and same ports, so a testbench compiles it
// instead of src/mem/coco3_ram.v and changes nothing else.
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module coco3_ram #(
    parameter CLK_HZ = 54_000_000,
    parameter REFRESH_US = 7,
    parameter REFRESH_MAX_US = 9
)(
    input  wire        clk,
    input  wire        clk_sdram,
    input  wire        rst_n,

    input  wire [20:0] cpu_addr,
    input  wire [7:0]  cpu_din,
    input  wire        cpu_we,
    input  wire        cpu_req_tgl,
    output reg         cpu_ack_tgl,
    output reg  [7:0]  cpu_dout,

    input  wire [18:0] vid_addr,
    input  wire        vid_req_tgl,
    output reg         vid_ack_tgl,
    output reg  [31:0] vid_dout,

    output wire        O_sdram_clk,
    output wire        O_sdram_cke,
    output wire        O_sdram_cs_n,
    output wire        O_sdram_cas_n,
    output wire        O_sdram_ras_n,
    output wire        O_sdram_wen_n,
    output wire [3:0]  O_sdram_dqm,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    inout  wire [31:0] IO_sdram_dq
);

    assign O_sdram_clk = 1'b0;   assign O_sdram_cke  = 1'b0;
    assign O_sdram_cs_n = 1'b1;  assign O_sdram_cas_n = 1'b1;
    assign O_sdram_ras_n = 1'b1; assign O_sdram_wen_n = 1'b1;
    assign O_sdram_dqm = 4'd0;   assign O_sdram_addr = 11'd0;
    assign O_sdram_ba  = 2'd0;   assign IO_sdram_dq  = 32'bz;

    reg [7:0] mem [0:524287];
    integer i;
    initial for (i = 0; i < 524288; i = i + 1) mem[i] = 8'h00;

    // Six clocks, which is the real thing's round trip: two to synchronise the
    // toggle, five for the access, four to cross back, at 54 MHz.
    localparam LAT = 6;

    // NOTE ON THE CLOCKS.  The real coco3_ram runs EVERYTHING -- arbiter,
    // synchronisers, refresh counter -- on `clk`, and coco3_top drives that
    // with the 54 MHz SDRAM clock, not with pclk.  `clk_sdram` is only its
    // 180-degree copy, used to clock the device pins.  So this model runs on
    // `clk` too, and a testbench must hand it 54 MHz on BOTH ports.
    //
    // The real arbiter synchronises both incoming request toggles with two
    // flops before comparing them -- cpu_rq1/rq2 and vid_rq1/rq2 in
    // coco3_ram.v.  The model has to do the same, or the crossing it is
    // standing in for does not exist and the testbench cannot see a
    // synchroniser that is missing on the other side.
    reg       cpu_rq1, cpu_rq2, vid_rq1, vid_rq2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cpu_rq1 <= 1'b0; cpu_rq2 <= 1'b0;
            vid_rq1 <= 1'b0; vid_rq2 <= 1'b0;
        end else begin
            cpu_rq1 <= cpu_req_tgl;  cpu_rq2 <= cpu_rq1;
            vid_rq1 <= vid_req_tgl;  vid_rq2 <= vid_rq1;
        end
    end

    reg [3:0] cw, vw;
    reg       cpu_req_d, vid_req_d;
    reg [18:0] ca, va;
    reg [7:0]  cd;
    reg        cwe;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cpu_ack_tgl <= 1'b0; cpu_req_d <= 1'b0; cw <= 4'd0;
            cpu_dout <= 8'd0;
        end else if (cw == 4'd0) begin
            if (cpu_rq2 != cpu_req_d) begin
                cpu_req_d <= cpu_rq2;
                ca <= cpu_addr; cd <= cpu_din; cwe <= cpu_we;
                cw <= LAT;
            end
        end else if (cw == 4'd1) begin
            cw <= 4'd0;
            if (cwe) mem[ca] <= cd;
            else     cpu_dout <= mem[ca];
            cpu_ack_tgl <= ~cpu_ack_tgl;
        end else begin
            cw <= cw - 4'd1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vid_ack_tgl <= 1'b0; vid_req_d <= 1'b0; vw <= 4'd0;
            vid_dout <= 32'd0;
        end else if (vw == 4'd0) begin
            if (vid_rq2 != vid_req_d) begin
                vid_req_d <= vid_rq2;
                va <= {vid_addr[18:2], 2'b00};
                vw <= LAT;
            end
        end else if (vw == 4'd1) begin
            vw <= 4'd0;
            vid_dout    <= {mem[va + 3], mem[va + 2], mem[va + 1], mem[va]};
            vid_ack_tgl <= ~vid_ack_tgl;
        end else begin
            vw <= vw - 4'd1;
        end
    end

endmodule

`default_nettype wire
