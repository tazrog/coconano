// ---------------------------------------------------------------------------
// Extended memory: 8 MB, all of the Tang Nano 20K's SDRAM, behind a port
// ---------------------------------------------------------------------------
// COCO2 NANO BASIC keeps its number arrays here (basic/src/vars.asm), so a
// program has the whole of the CoCo's own RAM for itself.  Nothing else on a
// CoCo 2 knows the port is there: it sits at $FF50-$FF53, in the cartridge
// I/O space the disk controller leaves alone ($FF40-$FF4B), and a real CoCo
// has nothing there at all, which is how the ROM tells the two apart.
//
//   $FF50  address bits 22-16 (bit 7 reads 0)
//   $FF51  address bits 15-8
//   $FF52  address bits 7-0; writing it fetches the byte there
//   $FF53  the byte at the address.  A read gives the byte already fetched;
//          a write stores it.  Either way the address then steps on by one
//          and the byte there is fetched.
//
// The size can be read off the port: write $FF to $FF50 and read it back.
// $7F here is 8 MB; the CoCo 3 core's 4 MB reads $3F, and the 1 MB of
// firmware before 20261213 read $0F.  The address wraps at the top.
//
// So the CPU never waits.  The SDRAM answers in about 0.2 us (two clock
// crossings and a 5-cycle access at 54 MHz); the closest two $FF53 accesses
// in the ROM are 13 CPU cycles apart, 7 us at the double speed rate.
//
// Two modules: xmem_port on the CoCo's pclk, holding the registers, and
// xmem_ram on the SDRAM's 54 MHz, an arbiter between the one port and
// refresh.  They talk through the toggle handshake that the CoCo 3 core's
// coco3_ram proved on the board: the requester flips req_tgl for one access,
// the other side flips ack_tgl when it is done, and an access is outstanding
// exactly while the two differ.  (A level handshake deadlocked there.)
// ---------------------------------------------------------------------------

module xmem_port (
    input  wire        clk,            // pclk
    input  wire        rst_n,
    input  wire        sel,            // $FF50-$FF53
    input  wire [1:0]  a,
    input  wire        rnw,
    input  wire [7:0]  din,
    input  wire        e_falling,      // the CPU's access completes
    output wire [7:0]  dout,

    // to xmem_ram, held steady while the request is outstanding
    output reg  [22:0] ram_addr,
    output reg  [7:0]  ram_din,
    output reg         ram_we,
    output reg         req_tgl,
    input  wire        ack_tgl,        // from the 54 MHz side
    input  wire [7:0]  ram_dout        // ... valid once ack_tgl has crossed
);

    reg [22:0] addr;
    reg [7:0]  data;                   // the byte at addr, fetched
    reg        busy, busy_we;
    reg        pend_w, pend_r;         // a write to make, a fetch to make
    reg [22:0] pw_addr;
    reg [7:0]  pw_data;
    reg        ack1, ack2;

    assign dout = (a == 2'd3) ? data :
                  (a == 2'd2) ? addr[7:0] :
                  (a == 2'd1) ? addr[15:8] : {1'd0, addr[22:16]};

    wire cpu = sel && e_falling;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            addr <= 23'd0; data <= 8'd0;
            busy <= 1'b0; busy_we <= 1'b0; pend_w <= 1'b0; pend_r <= 1'b0;
            pw_addr <= 23'd0; pw_data <= 8'd0;
            ram_addr <= 23'd0; ram_din <= 8'd0; ram_we <= 1'b0; req_tgl <= 1'b0;
            ack1 <= 1'b0; ack2 <= 1'b0;
        end else begin
            ack1 <= ack_tgl; ack2 <= ack1;

            // an access done: a fetch's byte is taken once the ack has crossed
            if (busy && ack2 == req_tgl) begin
                busy <= 1'b0;
                if (!busy_we) data <= ram_dout;
            end

            if (cpu) begin
                if (!rnw) begin
                    case (a)
                    2'd0: addr[22:16] <= din[6:0];
                    2'd1: addr[15:8]  <= din;
                    2'd2: begin addr[7:0] <= din; pend_r <= 1'b1; end
                    2'd3: begin
                        pend_w <= 1'b1; pw_addr <= addr; pw_data <= din;
                        addr <= addr + 23'd1; pend_r <= 1'b1;
                    end
                    endcase
                end else if (a == 2'd3) begin
                    addr <= addr + 23'd1; pend_r <= 1'b1;
                end
            end else if (!busy) begin
                // a write before the fetch that follows it
                if (pend_w) begin
                    ram_addr <= pw_addr; ram_din <= pw_data; ram_we <= 1'b1;
                    req_tgl <= ~req_tgl; busy <= 1'b1; busy_we <= 1'b1;
                    pend_w <= 1'b0;
                end else if (pend_r) begin
                    ram_addr <= addr; ram_we <= 1'b0;
                    req_tgl <= ~req_tgl; busy <= 1'b1; busy_we <= 1'b0;
                    pend_r <= 1'b0;
                end
            end
        end
    end

endmodule

// ---------------------------------------------------------------------------
// The SDRAM side: one request port and refresh, over nand2mario's controller.
// coco3_ram.v without its video port; its notes on refresh timing apply.
// ---------------------------------------------------------------------------
module xmem_ram #(
    parameter CLK_HZ = 54_000_000,
    parameter REFRESH_US = 7           // one per 15.6 us is the device's need
)(
    input  wire        clk,            // 54 MHz
    input  wire        clk_sdram,      // 54 MHz, phase shifted for the device
    input  wire        rst_n,

    input  wire [22:0] addr,
    input  wire [7:0]  din,
    input  wire        we,
    input  wire        req_tgl,
    output reg         ack_tgl,
    output reg  [7:0]  dout,

    // the "magic" names the Gowin tools bind to the in-package SDRAM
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

    wire        sd_busy, sd_ready;
    wire [7:0]  sd_dout;
    reg         sd_rd, sd_wr, sd_refresh;
    reg  [22:0] sd_addr;
    reg  [7:0]  sd_din;

    sdram #(.FREQ(CLK_HZ)) ctl (
        .SDRAM_DQ(IO_sdram_dq),   .SDRAM_A(O_sdram_addr),
        .SDRAM_BA(O_sdram_ba),    .SDRAM_nCS(O_sdram_cs_n),
        .SDRAM_nWE(O_sdram_wen_n),.SDRAM_nRAS(O_sdram_ras_n),
        .SDRAM_nCAS(O_sdram_cas_n),.SDRAM_CLK(O_sdram_clk),
        .SDRAM_CKE(O_sdram_cke),  .SDRAM_DQM(O_sdram_dqm),
        .clk(clk), .clk_sdram(clk_sdram), .resetn(rst_n),
        .rd(sd_rd), .wr(sd_wr), .refresh(sd_refresh),
        .addr(sd_addr), .din(sd_din),
        .dout(sd_dout), .dout32(),
        .data_ready(sd_ready), .busy(sd_busy)
    );

    reg rq1, rq2;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) begin rq1 <= 1'b0; rq2 <= 1'b0; end
        else begin rq1 <= req_tgl; rq2 <= rq1; end
    wire pending = (rq2 != ack_tgl);

    localparam [1:0] S_IDLE = 2'd0, S_CWAIT = 2'd1, S_RWAIT = 2'd2;
    reg [1:0] st;

    localparam [11:0] REF_N = (CLK_HZ / 1_000_000) * REFRESH_US;
    reg [11:0] ref_cnt;
    wire       ref_want = (ref_cnt >= REF_N);

    // Refresh is never starved: an access takes 5 cycles of the 378 between
    // refreshes, and the port asks for one at most every few microseconds.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; ref_cnt <= 12'd0;
            sd_rd <= 1'b0; sd_wr <= 1'b0; sd_refresh <= 1'b0;
            sd_addr <= 23'd0; sd_din <= 8'd0;
            ack_tgl <= 1'b0; dout <= 8'd0;
        end else begin
            sd_rd <= 1'b0; sd_wr <= 1'b0; sd_refresh <= 1'b0;
            if (!ref_want) ref_cnt <= ref_cnt + 12'd1;

            case (st)
            S_IDLE: if (!sd_busy) begin
                if (ref_want) begin
                    sd_refresh <= 1'b1;
                    ref_cnt    <= 12'd0;
                    st         <= S_RWAIT;
                end else if (pending) begin
                    sd_addr <= addr;
                    sd_din  <= din;
                    sd_rd   <= ~we;
                    sd_wr   <=  we;
                    st      <= S_CWAIT;
                end
            end

            // The controller raises busy the cycle after it takes the command,
            // so wait for busy to go high and then fall again.
            S_CWAIT: if (sd_ready) begin
                dout <= sd_dout;
            end else if (!sd_busy && !sd_rd && !sd_wr) begin
                ack_tgl <= rq2;
                st      <= S_IDLE;
            end

            S_RWAIT: if (!sd_busy && !sd_refresh) st <= S_IDLE;

            default: st <= S_IDLE;
            endcase
        end
    end

endmodule
