// ---------------------------------------------------------------------------
// Extended memory: 4 MB of the Tang Nano 20K's SDRAM behind a port
// ---------------------------------------------------------------------------
// The CoCo 2 Nano's extended memory (coco2nano src/mem/xmem.v), so the Nano
// programs -- NANO LEDGER, the games, the diagnostics disk -- run here
// unchanged under Disk Extended Color BASIC.  It sits at $FF50-$FF53, in the
// cartridge I/O space the disk controller leaves alone ($FF40-$FF4B), and a
// real CoCo has nothing there at all, which is how a program tells the two
// apart (its XMTEST: the address steps on when $FF53 is read).
//
//   $FF50  address bits 21-16 (bits 7-6 read 0)
//   $FF51  address bits 15-8
//   $FF52  address bits 7-0; writing it fetches the byte there
//   $FF53  the byte at the address.  A read gives the byte already fetched;
//          a write stores it.  Either way the address then steps on by one
//          and the byte there is fetched.
//
// The size can be read off the port: write $FF to $FF50 and read it back.
// $3F here is 4 MB; the CoCo 2 core's 8 MB reads $7F, and the 1 MB of
// firmware before 20261213 read $0F.  The address wraps at the top.
//
// So the CPU never waits on the port itself.  This module is the CoCo 2's
// xmem_port exactly; only the far side differs.  The CoCo 2 core has a
// controller of its own for this (xmem_ram), but here the SDRAM is already
// the CoCo 3's main memory, behind coco3_ram, so the 4 MB is a region of the
// same part -- $400000-$7FFFFF, its upper half, clear of the 2 MB of RAM,
// the ROM and the cartridge -- and an access is one more turn at
// coco3_top's request port: req_tgl flips to ask, and coco3_top flips ack_tgl
// back once the byte is in ram_dout.
//
// The closest two $FF53 accesses in a program are about 13 CPU cycles apart
// (7 us at the double-speed rate); a turn at the port is about 6 pclk
// (0.2 us), behind at most one CPU access and a video fetch.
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
    output reg  [21:0] ram_addr,
    output reg  [7:0]  ram_din,
    output reg         ram_we,
    output reg         req_tgl,
    input  wire        ack_tgl,        // from the 54 MHz side
    input  wire [7:0]  ram_dout        // ... valid once ack_tgl has crossed
);

    reg [21:0] addr;
    reg [7:0]  data;                   // the byte at addr, fetched
    reg        busy, busy_we;
    reg        pend_w, pend_r;         // a write to make, a fetch to make
    reg [21:0] pw_addr;
    reg [7:0]  pw_data;
    reg        ack1, ack2;

    assign dout = (a == 2'd3) ? data :
                  (a == 2'd2) ? addr[7:0] :
                  (a == 2'd1) ? addr[15:8] : {2'd0, addr[21:16]};

    wire cpu = sel && e_falling;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            addr <= 22'd0; data <= 8'd0;
            busy <= 1'b0; busy_we <= 1'b0; pend_w <= 1'b0; pend_r <= 1'b0;
            pw_addr <= 22'd0; pw_data <= 8'd0;
            ram_addr <= 22'd0; ram_din <= 8'd0; ram_we <= 1'b0; req_tgl <= 1'b0;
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
                    2'd0: addr[21:16] <= din[5:0];
                    2'd1: addr[15:8]  <= din;
                    2'd2: begin addr[7:0] <= din; pend_r <= 1'b1; end
                    2'd3: begin
                        pend_w <= 1'b1; pw_addr <= addr; pw_data <= din;
                        addr <= addr + 22'd1; pend_r <= 1'b1;
                    end
                    endcase
                end else if (a == 2'd3) begin
                    addr <= addr + 22'd1; pend_r <= 1'b1;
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
