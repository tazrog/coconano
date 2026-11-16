// ---------------------------------------------------------------------------
// sdram_ctrl.v -- three-port controller for the Tang Nano 20K's 8 MB SDRAM
//
// The GW2AR-18's in-package SDRAM: 2K rows x 256 columns x 4 banks x 32 bits.
// Byte address mapping (same as nand2mario's controller that the CoCo 2 core
// uses, so the device's behaviour is a known quantity):
//
//      addr[22:21] bank   addr[20:10] row   addr[9:2] column   addr[1:0] byte
//
// Ports, highest priority first (with one fairness rule, below):
//   refresh   internal, every ~7.7 us
//   video     8-word (32-byte) read bursts into the line buffer
//   cpu       one byte write, or one 32-bit word read (the bus keeps it as a
//             one-word cache, so straight-line code costs one access per four
//             opcode bytes)
//   blit      one 32-bit word read, or a word write with a byte mask
//
// Fairness: after each video burst, one waiting CPU or blitter access goes
// before the next burst.  A full 1280x720x8bpp line is 40 bursts; with the
// interleave that is ~800 of the 1500 clocks a line lasts at 64.8 MHz.
//
// Every access is ACTIVATE then READ/WRITE with auto-precharge, so no row is
// ever left open and nothing has to track them.  The device runs with burst
// length 1; a "burst" here is eight READ commands on consecutive clocks to one
// open row, the last with auto-precharge.
//
// Timing, at 64.8 MHz (15.43 ns): tRCD 2, tRP 2, CL 2, tWR 2, tRFC 5.  Read
// data is taken three clocks after the READ command is registered, exactly
// the relationship of the controller the CoCo 2 runs on this board.
// ---------------------------------------------------------------------------

`default_nettype none

module sdram_ctrl #(
    parameter FREQ_HZ = 64_800_000
) (
    input  wire        clk,
    input  wire        clk_sdram,      // phase-shifted copy for the device
    input  wire        rst_n,
    output reg         ready,          // init done

    // video burst port
    input  wire        v_req,          // level; burst address below
    input  wire [22:5] v_addr,
    output reg         v_ack,          // one clock: the burst has been taken
    output reg         v_dvalid,       // one clock per word, eight per burst
    output reg  [31:0] v_data,

    // CPU port
    input  wire        c_req,          // level until c_ack
    input  wire        c_we,
    input  wire [22:0] c_addr,
    input  wire [7:0]  c_wdata,
    output reg         c_take,         // one clock: the request was accepted
    output reg         c_ack,          // one clock: write issued / read data valid
    output reg  [31:0] c_rdata,

    // blitter port
    input  wire        b_req,
    input  wire        b_we,
    input  wire [22:2] b_addr,
    input  wire [31:0] b_wdata,
    input  wire [3:0]  b_mask,         // 1 = write that byte
    output reg         b_take,
    output reg         b_ack,
    output reg  [31:0] b_rdata,

    // device
    output wire        sdram_clk,
    output wire        sdram_cke,
    output wire        sdram_cs_n,
    output reg         sdram_ras_n,
    output reg         sdram_cas_n,
    output reg         sdram_we_n,
    output reg  [3:0]  sdram_dqm,
    output reg  [10:0] sdram_a,
    output reg  [1:0]  sdram_ba,
    inout  wire [31:0] sdram_dq
);

    assign sdram_clk  = clk_sdram;
    assign sdram_cke  = 1'b1;
    assign sdram_cs_n = 1'b0;

    reg        dq_oe;
    reg [31:0] dq_out;
    assign sdram_dq = dq_oe ? dq_out : 32'hzzzz_zzzz;
    wire [31:0] dq_in = sdram_dq;

    localparam [2:0] CMD_MRS = 3'b000, CMD_REF = 3'b001, CMD_PRE = 3'b010,
                     CMD_ACT = 3'b011, CMD_WR  = 3'b100, CMD_RD  = 3'b101,
                     CMD_NOP = 3'b111;

    localparam CL = 2;
    // mode register: CL2, sequential, burst length 1
    localparam [10:0] MODE = {4'b0000, 3'd2, 1'b0, 3'b000};

    localparam INIT_WAIT = FREQ_HZ / 1000 * 200 / 1000;   // 200 us
    localparam REF_EVERY = FREQ_HZ / 1000 * 77 / 10000;   // 7.7 us

    localparam [3:0] S_INIT = 4'd0, S_CFG = 4'd1, S_IDLE = 4'd2, S_RD = 4'd3,
                     S_WR = 4'd4, S_BURST = 4'd5, S_REF = 4'd6;

    reg [3:0]  state;
    reg [4:0]  cyc;
    reg [15:0] init_cnt;
    reg [9:0]  ref_cnt;
    reg        ref_due;

    reg [1:0]  who;          // 0 cpu, 1 blit, 2 video
    reg        last_video;
    reg [7:0]  col;
    reg [31:0] wdata;
    reg [3:0]  wmask;

    // read capture pipeline: a shift register marks which clocks carry data
    reg [CL+1:0] rd_pipe_v;      // video word in flight
    reg [CL+1:0] rd_pipe_c;      // cpu word in flight
    reg [CL+1:0] rd_pipe_b;      // blit word in flight

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_INIT; cyc <= 5'd0; init_cnt <= 16'd0; ready <= 1'b0;
            ref_cnt <= 10'd0; ref_due <= 1'b0;
            {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_NOP;
            sdram_dqm <= 4'b1111; sdram_a <= 11'd0; sdram_ba <= 2'd0;
            dq_oe <= 1'b0; dq_out <= 32'd0;
            v_ack <= 1'b0; c_ack <= 1'b0; b_ack <= 1'b0; v_dvalid <= 1'b0;
            c_take <= 1'b0; b_take <= 1'b0;
            rd_pipe_v <= 0; rd_pipe_c <= 0; rd_pipe_b <= 0;
            last_video <= 1'b0; who <= 2'd0;
            c_rdata <= 32'd0; b_rdata <= 32'd0; v_data <= 32'd0;
        end else begin
            {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_NOP;
            v_ack <= 1'b0; c_ack <= 1'b0; b_ack <= 1'b0; v_dvalid <= 1'b0;
            c_take <= 1'b0; b_take <= 1'b0;
            dq_oe <= 1'b0;

            // --- refresh timer ---------------------------------------------
            if (ref_cnt == REF_EVERY[9:0]) begin
                ref_cnt <= 10'd0;
                ref_due <= 1'b1;
            end else ref_cnt <= ref_cnt + 10'd1;

            // --- read data capture -----------------------------------------
            rd_pipe_v <= rd_pipe_v << 1;
            rd_pipe_c <= rd_pipe_c << 1;
            rd_pipe_b <= rd_pipe_b << 1;
            if (rd_pipe_v[CL]) begin v_data <= dq_in; v_dvalid <= 1'b1; end
            if (rd_pipe_c[CL]) begin c_rdata <= dq_in; c_ack <= 1'b1; end
            if (rd_pipe_b[CL]) begin b_rdata <= dq_in; b_ack <= 1'b1; end

            cyc <= cyc + 5'd1;

            case (state)
            S_INIT: begin
                if (init_cnt == INIT_WAIT[15:0]) begin
                    state <= S_CFG; cyc <= 5'd0;
                end else init_cnt <= init_cnt + 16'd1;
            end

            // precharge all, two refreshes, mode register
            S_CFG: begin
                case (cyc)
                5'd0:  begin {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_PRE;
                             sdram_a[10] <= 1'b1; end
                5'd3:  {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_REF;
                5'd10: {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_REF;
                5'd17: begin {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_MRS;
                             sdram_a <= MODE; sdram_ba <= 2'd0; end
                5'd20: begin state <= S_IDLE; ready <= 1'b1; sdram_dqm <= 4'b0000; end
                default: ;
                endcase
            end

            S_IDLE: begin
                cyc <= 5'd1;
                if (ref_due) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_REF;
                    ref_due <= 1'b0;
                    state   <= S_REF;
                end else if (v_req && !(last_video && (c_req || b_req))) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_ACT;
                    sdram_ba   <= v_addr[22:21];
                    sdram_a    <= v_addr[20:10];
                    col        <= {v_addr[9:5], 3'b000};
                    v_ack      <= 1'b1;
                    last_video <= 1'b1;
                    state      <= S_BURST;
                end else if (c_req) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_ACT;
                    sdram_ba   <= c_addr[22:21];
                    sdram_a    <= c_addr[20:10];
                    col        <= c_addr[9:2];
                    wdata      <= {4{c_wdata}};
                    wmask      <= 4'b0001 << c_addr[1:0];
                    who        <= 2'd0;
                    c_take     <= 1'b1;
                    last_video <= 1'b0;
                    state      <= c_we ? S_WR : S_RD;
                end else if (b_req) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_ACT;
                    sdram_ba   <= b_addr[22:21];
                    sdram_a    <= b_addr[20:10];
                    col        <= b_addr[9:2];
                    wdata      <= b_wdata;
                    wmask      <= b_mask;
                    who        <= 2'd1;
                    b_take     <= 1'b1;
                    last_video <= 1'b0;
                    state      <= b_we ? S_WR : S_RD;
                end else if (v_req) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_ACT;
                    sdram_ba   <= v_addr[22:21];
                    sdram_a    <= v_addr[20:10];
                    col        <= {v_addr[9:5], 3'b000};
                    v_ack      <= 1'b1;
                    last_video <= 1'b1;
                    state      <= S_BURST;
                end
            end

            // ACT at cyc 0, READ+AP at 2, data at 5, bank idle at 5
            S_RD: begin
                if (cyc == 5'd2) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_RD;
                    sdram_a   <= {1'b1, 2'b00, col};        // A10 = auto precharge
                    sdram_dqm <= 4'b0000;
                    if (who == 2'd0) rd_pipe_c[0] <= 1'b1;
                    else             rd_pipe_b[0] <= 1'b1;
                end
                if (cyc == 5'd5) state <= S_IDLE;
            end

            // ACT at 0, WRITE+AP at 2, tWR 2 then tRP 2: idle at 6
            S_WR: begin
                if (cyc == 5'd2) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_WR;
                    sdram_a   <= {1'b1, 2'b00, col};
                    sdram_dqm <= ~wmask;
                    dq_out    <= wdata;
                    dq_oe     <= 1'b1;
                    if (who == 2'd0) c_ack <= 1'b1;
                    else             b_ack <= 1'b1;
                end
                if (cyc == 5'd3) sdram_dqm <= 4'b0000;
                if (cyc == 5'd6) state <= S_IDLE;
            end

            // ACT at 0, READs at 2..9 (AP on the last), idle at 12
            S_BURST: begin
                if (cyc >= 5'd2 && cyc <= 5'd9) begin
                    {sdram_ras_n, sdram_cas_n, sdram_we_n} <= CMD_RD;
                    sdram_a      <= {(cyc == 5'd9), 2'b00, col};
                    sdram_dqm    <= 4'b0000;
                    col          <= col + 8'd1;
                    rd_pipe_v[0] <= 1'b1;
                end
                if (cyc == 5'd12) state <= S_IDLE;
            end

            S_REF: begin
                if (cyc == 5'd5) state <= S_IDLE;
            end

            default: state <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
