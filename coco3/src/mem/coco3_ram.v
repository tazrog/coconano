// ---------------------------------------------------------------------------
// The CoCo 3's 512K: a two-port arbiter over the Tang Nano 20K's SDRAM
// ---------------------------------------------------------------------------
// The 512K cannot live in block RAM.  This part has 46 BSRAM blocks of 18 Kbit
// -- 828 Kbit, about 103 KB total -- and that is the budget for every memory in
// the design.  So main memory goes in the in-package SDRAM (2M x 32, 8 MB) and
// the CoCo 3's 512K is one sixteenth of it.
//
// That is not only a necessity, it is what makes the GIME affordable: the
// CoCo 2 core holds its 64K in BSRAM and sits at 46/46 blocks, completely
// full.  64 KB is 32 byte-wide blocks, so moving it out is what buys the room
// the GIME's video line buffer will need.
//
// --- why 54 MHz -----------------------------------------------------------
// nand2mario's controller takes 5 cycles per access and his example runs it at
// 27 MHz.  At 27 MHz the CoCo 3's densest video mode does not leave enough:
//
//     640 px at 4 bpp = 320 bytes/line, fetched 4 at a time via dout32
//       27 MHz:  858 cycles/line, video 47% + CPU 33% + refresh 1% =  81%
//       54 MHz: 1716 cycles/line, video 23% + CPU 17% + refresh 0% =  40%
//
// 81% fits on paper but leaves nothing for arbitration overhead, and every
// collision stalls the CPU.  54 MHz is 2 x pclk, from a second rPLL off the
// same 27 MHz crystal.
//
// --- the handshake: TOGGLES, not levels -----------------------------------
// Requests arrive from the 27 MHz pclk domain, so they have to cross clocks.
// Each port uses a toggle: the requester FLIPS `*_req_tgl` to ask for one
// access, this side flips `*_ack_tgl` when it is done, and a request is
// outstanding exactly while the two differ.
//
// It was a four-phase level handshake first -- raise req, hold until ack, drop
// req, wait for ack to clear -- and that DEADLOCKED on the second access.  The
// arbiter cleared `ack` only once the synchronised `req` had gone, but the
// synchroniser is two flops deep, so a requester that re-asserted `req` one
// cycle after seeing `ack` kept the synchronised copy permanently high: `ack`
// never cleared, no further request was ever seen, and exactly one access
// completed for ever.  Found by sim/ram_arbiter.py, which is the whole reason
// that model exists -- nothing about reading the code suggested it.
//
// A toggle has no phase to unwind, so there is nothing to get wrong: one flip,
// one access.  It is also correct for ANY clock relationship, which matters
// because the two PLLs are frequency-locked to the crystal but their phase
// relationship is not something this design should depend on.
//
// Round trip is about 11 SDRAM cycles: 2 to synchronise the toggle, 5 for the
// access, 4 to cross back.  That is 5.5 pclk against the 30 pclk of a 0.89 MHz
// CPU cycle and the 15 of a 1.79 MHz one; when a video fetch and a refresh
// are queued ahead of it as well, gime_sam stretches the cycle.
//
// --- priority --------------------------------------------------------------
// Video first, then CPU, then refresh -- with refresh promoted above the CPU
// once it is overdue.  A missed video fetch is a visible glitch on screen; a
// delayed CPU cycle is invisible, and a real GIME steals CPU cycles for video
// anyway.  Losing refresh, though, loses the whole of memory, so it cannot be
// starved: REFRESH_MAX forces it ahead of the CPU.
// ---------------------------------------------------------------------------

module coco3_ram #(
    parameter CLK_HZ = 54_000_000,
    // The SDRAM needs 4096 refreshes per 64 ms, i.e. one per 15.6 us.
    //
    // Asking at 15 us and forcing at 20 was the first attempt and it FAILED
    // measurement: sim/ram_arbiter.py saw a worst-case gap of 15.67 us,
    // because a refresh that comes due behind a video fetch and a CPU access
    // waits for both.  Designing to the edge of this particular limit is a bad
    // trade -- losing refresh loses the entire contents of memory, and the
    // headroom costs almost nothing.  At one refresh per 7 us the refresh
    // traffic is 4 cycles in 378, about 1% of the bus.
    parameter REFRESH_US = 7,
    parameter REFRESH_MAX_US = 9
)(
    input  wire        clk,            // 54 MHz
    input  wire        clk_sdram,      // 54 MHz, phase shifted for the SDRAM
    input  wire        rst_n,

    // --- CPU port (request from the pclk domain) ---------------------------
    // 21 bits: the 512K below $080000, the ROM and the cartridge above it
    // (see coco3_top's memory map)
    input  wire [21:0] cpu_addr,
    input  wire [7:0]  cpu_din,
    input  wire        cpu_we,
    input  wire        cpu_req_tgl,    // flip to request one access
    output reg         cpu_ack_tgl,    // flipped when it is done
    output reg  [7:0]  cpu_dout,

    // --- video port, 32 bits at a time -------------------------------------
    input  wire [18:0] vid_addr,       // byte address; low 2 bits ignored
    input  wire        vid_req_tgl,    // flip to request one 32-bit fetch
    output reg         vid_ack_tgl,
    output reg  [31:0] vid_dout,

    // --- SDRAM, the "magic" names the Gowin tools bind to the SIP device ---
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

    // --- the controller -----------------------------------------------------
    wire        sd_busy, sd_ready;
    wire [7:0]  sd_dout;
    wire [31:0] sd_dout32;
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
        .dout(sd_dout), .dout32(sd_dout32),
        .data_ready(sd_ready), .busy(sd_busy)
    );

    // --- synchronise the two request toggles into this domain --------------
    reg cpu_rq1, cpu_rq2, vid_rq1, vid_rq2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cpu_rq1 <= 1'b0; cpu_rq2 <= 1'b0;
            vid_rq1 <= 1'b0; vid_rq2 <= 1'b0;
        end else begin
            cpu_rq1 <= cpu_req_tgl;  cpu_rq2 <= cpu_rq1;
            vid_rq1 <= vid_req_tgl;  vid_rq2 <= vid_rq1;
        end
    end

    // An access is outstanding exactly while the request toggle and our echo
    // of it differ.  No level to hold, nothing to unwind.
    wire cpu_pending = (cpu_rq2 != cpu_ack_tgl);
    wire vid_pending = (vid_rq2 != vid_ack_tgl);

    // --- the arbiter's state, declared here because the refresh counter
    //     below is cleared by it ------------------------------------------
    localparam [2:0] S_IDLE = 3'd0, S_VID = 3'd1, S_CPU = 3'd2, S_REF = 3'd3,
                     S_VWAIT = 3'd4, S_CWAIT = 3'd5, S_RWAIT = 3'd6;
    reg [2:0] st;

    // --- refresh timing -----------------------------------------------------
    localparam [11:0] REF_N     = (CLK_HZ / 1_000_000) * REFRESH_US;
    localparam [11:0] REF_MAX_N = (CLK_HZ / 1_000_000) * REFRESH_MAX_US;
    reg [11:0] ref_cnt;
    reg        ref_want;               // due: take it when nothing else wants
    reg        ref_force;              // overdue: take it ahead of the CPU

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ref_cnt <= 12'd0; ref_want <= 1'b0; ref_force <= 1'b0;
        end else begin
            if (st == S_REF) begin
                ref_cnt   <= 12'd0;
                ref_want  <= 1'b0;
                ref_force <= 1'b0;
            end else begin
                ref_cnt <= ref_cnt + 12'd1;
                if (ref_cnt >= REF_N)     ref_want  <= 1'b1;
                if (ref_cnt >= REF_MAX_N) ref_force <= 1'b1;
            end
        end
    end

    // --- the arbiter --------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE;
            sd_rd <= 1'b0; sd_wr <= 1'b0; sd_refresh <= 1'b0;
            sd_addr <= 23'd0; sd_din <= 8'd0;
            cpu_ack_tgl <= 1'b0; vid_ack_tgl <= 1'b0;
            cpu_dout <= 8'd0; vid_dout <= 32'd0;
        end else begin
            sd_rd <= 1'b0; sd_wr <= 1'b0; sd_refresh <= 1'b0;

            case (st)
            S_IDLE: if (!sd_busy) begin
                // The GIME's own 512K is the bottom 512K of the 8 MB part
                // (and of the 2 MB, when that is on), so a video address is
                // the GIME's 19 bits zero-extended.
                if (vid_pending) begin
                    sd_addr <= {4'd0, vid_addr[18:2], 2'b00};
                    sd_rd   <= 1'b1;
                    st      <= S_VWAIT;
                end else if (ref_force) begin
                    sd_refresh <= 1'b1;
                    st         <= S_RWAIT;
                end else if (cpu_pending) begin
                    sd_addr <= {1'd0, cpu_addr};
                    sd_din  <= cpu_din;
                    sd_rd   <= ~cpu_we;
                    sd_wr   <=  cpu_we;
                    st      <= S_CWAIT;
                end else if (ref_want) begin
                    sd_refresh <= 1'b1;
                    st         <= S_RWAIT;
                end
            end

            // The controller raises busy the cycle after it takes the command,
            // so wait for busy to go high and then fall again.
            S_VWAIT: if (sd_ready) begin
                vid_dout <= sd_dout32;
            end else if (!sd_busy && !sd_rd) begin
                vid_ack_tgl <= vid_rq2;
                st          <= S_IDLE;
            end

            S_CWAIT: if (sd_ready) begin
                cpu_dout <= sd_dout;
            end else if (!sd_busy && !sd_rd && !sd_wr) begin
                cpu_ack_tgl <= cpu_rq2;
                st          <= S_IDLE;
            end

            S_RWAIT: if (!sd_busy && !sd_refresh) st <= S_REF;
            S_REF:   st <= S_IDLE;          // one cycle, to clear the counter

            default: st <= S_IDLE;
            endcase
        end
    end

endmodule
