// ---------------------------------------------------------------------------
// coco_memory.v -- main memory and BASIC ROM for the CoCo 2
//
// The 64 KB main RAM is built from 32 explicitly instantiated Gowin DPX9B
// (true dual-port BSRAM, 9-bit wide) blocks rather than left to inference.  GowinSynthesis
// will not infer a dual-port array this large -- it falls back to flip-flops
// and fails with "The number(524288) of DFF used to infer mem exceeds the
// resource limit" -- and instantiating the primitive also pins the read
// latency at exactly one clock, which is the contract the VDG's fetch
// pipeline is built around.
//
// Budget on GW2AR-18 (46 BSRAM blocks):
//     64 KB main RAM  -> 32 blocks (2048 x 9 each, see below)
//     16 KB BASIC ROM ->  8 blocks
//      2 KB char ROM  ->  2 pROMs
//      sd_store       ->  4 blocks
//                        --------
//                        46 blocks, all of them.
//
// The 8 KB cartridge (in practice Disk BASIC) lives in the NINTH bit of those
// same 32 RAM blocks.  Each block is 2048 x 9 whether the ninth bit is used or
// not, so 32 x 2048 bits is exactly 8 KB that costs nothing -- which on a part
// with every block spoken for is the only place left.  See coco_ram64k.
// ---------------------------------------------------------------------------

`default_nettype none

// --- 64 KB main RAM + 8 KB cartridge, true dual port ------------------------
// Port A: 6809 read/write, and the loader.  Port B: VDG read-only fetch.
// A dedicated video port removes the SAM's real CPU/VDG cycle interleave; the
// visible behaviour is identical because the CoCo's VDG never contends for a
// cycle the CPU is using.
//
// Gowin BSRAM addresses are MSB-aligned: in 9-bit mode the word address sits
// in AD[13:3] and the low three bits are unused, hence the {addr, 3'b000}.
//
// THE CARTRIDGE STORE.  Until 2026-09-29 the cartridge image was kept in the
// RAM itself at $C000-$FEFF, which the CPU cannot see in SAM map type 0.  But
// a 64K program switches to map type 1 (all RAM) and uses that RAM -- and on
// the way it overwrote Disk BASIC, so the next disk read jumped into whatever
// it had put there.  Caladuri's title picture at $C000 did exactly that.  A
// real CoCo has the ROM on a separate chip; this is the separate chip.
//
// Cartridge byte C (13 bits) is stored bit-sliced: bit k of it is the ninth
// bit of block {C[12:11], k} at word C[10:0].  Every block already sees the
// same word address on port A, so reading a cartridge byte is one ordinary
// port A read and a pick of eight ninth bits -- no extra access, no extra
// latency, and the RAM byte at the same address arrives at the same time.
//
// Two rules keep the two stores apart:
//   * a RAM write keeps the ninth bit it found.  A BSRAM write stores all
//     nine bits, so the block is given back the ninth bit it is currently
//     outputting -- which is the one at this address only if the address was
//     presented at least one clock BEFORE the write.  The CPU's is stable for
//     most of an E cycle; the loader's is presented a clock early by
//     coco2_top (see ldr_we_d there).
//   * a cartridge write (c_we) writes eight blocks at once and gives each one
//     the cartridge byte as its low eight bits: the RAM bytes at that word
//     are lost.  That is harmless because every cartridge load holds the CoCo
//     in reset and ends in a cold start, and costs nothing, where keeping them
//     would put a 9-bit mux in front of every block.
module coco_ram64k (
    input  wire        clk,

    input  wire [15:0] a_addr,
    input  wire        a_we,        // RAM byte write
    input  wire [7:0]  a_din,
    output wire [7:0]  a_dout,

    input  wire        c_we,        // cartridge byte write, byte a_addr[12:0]
    output wire [7:0]  c_dout,      // cartridge byte a_addr[12:0], with a_dout

    input  wire [15:0] b_addr,
    output wire [7:0]  b_dout
);

    localparam NBLK = 32;

    wire [4:0] a_blk = a_addr[15:11];
    wire [4:0] b_blk = b_addr[15:11];

    // The block index has to follow the data through the BSRAM's one clock of
    // read latency, so the output mux selects with the delayed index.
    reg [4:0] a_blk_d, b_blk_d;
    reg [1:0] c_grp_d;
    always @(posedge clk) begin
        a_blk_d <= a_blk;
        b_blk_d <= b_blk;
        c_grp_d <= a_addr[12:11];
    end

    wire [17:0] doa [0:NBLK-1];
    wire [17:0] dob [0:NBLK-1];
    wire [NBLK-1:0] bit8;

    genvar i;
    generate
        for (i = 0; i < NBLK; i = i + 1) begin : g_blk
            assign bit8[i] = doa[i][8];
            // DPX9B, not DPB: DPB takes widths 1-16 only, and GowinSynthesis
            // answers BIT_WIDTH 9 on it with a WARNING (EX0205) and a quiet
            // fall back to 16 -- a different address map, every byte of RAM
            // in the wrong place.  The 9/18-bit block is its own primitive.
            DPX9B #(
                .READ_MODE0(1'b0),        // bypass: data out one clock after address
                .READ_MODE1(1'b0),
                .WRITE_MODE0(2'b00),      // normal write
                .WRITE_MODE1(2'b00),
                .BIT_WIDTH_0(9),
                .BIT_WIDTH_1(9),
                .BLK_SEL_0(3'b000),
                .BLK_SEL_1(3'b000),
                .RESET_MODE("SYNC")
            ) blk (
                .DOA(doa[i]), .DOB(dob[i]),
                .DIA({9'b0, c_we ? a_din[i % 8] : doa[i][8], a_din}),
                .DIB(18'b0),
                .ADA({a_addr[10:0], 3'b000}),
                .ADB({b_addr[10:0], 3'b000}),
                .WREA((a_we && (a_blk == i)) || (c_we && (a_addr[12:11] == i / 8))),
                .WREB(1'b0),
                .CLKA(clk), .CLKB(clk),
                .CEA(1'b1), .CEB(1'b1),
                .OCEA(1'b1), .OCEB(1'b1),
                .RESETA(1'b0), .RESETB(1'b0),
                .BLKSELA(3'b000), .BLKSELB(3'b000)
            );
        end
    endgenerate

    assign a_dout = doa[a_blk_d][7:0];
    assign b_dout = dob[b_blk_d][7:0];
    assign c_dout = bit8[{c_grp_d, 3'b000} +: 8];

endmodule


// --- 16 KB BASIC ROM ---------------------------------------------------------
// $8000-$9FFF Extended Color BASIC 1.1, $A000-$BFFF Color BASIC 1.3.
//
// Strictly it is RAM: the built-in image is what it powers up holding, and the
// SD loader can overwrite it with a 16 KB operating system out of /ROMS.  The
// 6809 can never write here -- the SAM decodes this window as ROM and the read
// mux has no write path to it -- so it behaves exactly like the mask ROM it
// stands in for.  A single port still infers cleanly as BSRAM.
module coco_rom_basic (
    input  wire        clk,
    input  wire [13:0] addr,
    output reg  [7:0]  dout,

    input  wire [13:0] wr_addr,
    input  wire [7:0]  wr_data,
    input  wire        we
);

    reg [7:0] mem [0:16383];

    initial $readmemh("rom_basic.hex", mem);

    always @(posedge clk) begin
        if (we) mem[wr_addr] <= wr_data;
        dout <= mem[addr];
    end

endmodule


// --- character generator, shared -------------------------------------------
// The VDG and the menu overlay draw from the same 2 KB image, so it is one
// module with two read ports rather than two separate copies.  Both ports have
// the one clock of read latency the two pipelines were already built around.
//
// In the bitstream it is ONE true dual-port block, the DPB primitive written
// out, because GowinSynthesis will not infer one for a ROM: inferred, it built
// two pROMs, a whole block RAM more.  The standard build took that from the
// Monitor edition on 2026-11-15, when the print viewer left the part short of
// logic: the block freed holds sd_store's dbuf, which was distributed RAM.
// Simulators get the plain array (Icarus has no DPB model).
module coco_charrom (
    input  wire        clk,
    input  wire [10:0] a_addr,
    output reg  [7:0]  a_dout,
    input  wire [10:0] b_addr,
    output reg  [7:0]  b_dout
);

`ifndef __ICARUS__
    // The 2 KB as ONE true dual-port block.  The contents are charrom.hex as
    // INIT_RAM parameters (tools/gen_charrom_init.py).  Bypass read mode: data
    // one clock after the address, as the inferred ROM gives.
    wire [15:0] doa, dob;
    DPB #(
        .READ_MODE0(1'b0), .READ_MODE1(1'b0),
        .WRITE_MODE0(2'b00), .WRITE_MODE1(2'b00),
        .BIT_WIDTH_0(8), .BIT_WIDTH_1(8),
        .BLK_SEL_0(3'b000), .BLK_SEL_1(3'b000),
        .RESET_MODE("SYNC")
`include "charrom_init.vh"
    ) rom (
        .DOA(doa), .DOB(dob), .DIA(16'd0), .DIB(16'd0),
        .BLKSELA(3'b000), .BLKSELB(3'b000),
        .ADA({a_addr, 3'b000}), .ADB({b_addr, 3'b000}),
        .WREA(1'b0), .WREB(1'b0), .CLKA(clk), .CLKB(clk),
        .CEA(1'b1), .CEB(1'b1), .OCEA(1'b1), .OCEB(1'b1),
        .RESETA(1'b0), .RESETB(1'b0)
    );
    always @(*) begin
        a_dout = doa[7:0];
        b_dout = dob[7:0];
    end
`else
    reg [7:0] mem [0:2047];

    initial $readmemh("charrom.hex", mem);

    always @(posedge clk) begin
        a_dout <= mem[a_addr];
        b_dout <= mem[b_addr];
    end
`endif

endmodule

`default_nettype wire
