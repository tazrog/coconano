// ---------------------------------------------------------------------------
// gime_sam.v -- the CPU clock and the SAM-compatibility register file
// ---------------------------------------------------------------------------
// On a CoCo 2 these two jobs belonged to the MC6883 SAM, along with the whole
// address decode.  On a CoCo 3 the GIME absorbed all three, and the address
// decode moved with it -- that part is `gime_mmu`.  What is left here is the
// half of the old SAM that the GIME kept:
//
//   1. It divides the master clock into the 6809's E and Q, and gives the
//      CPU the strobes it runs on: e_falling, the end of every bus cycle,
//      and q_falling, where IRQ, FIRQ, NMI and HALT are sampled.
//   2. It answers $FFC0-$FFDF, the write-only SAM control register, which
//      the CoCo 3 keeps for compatibility.  The boot ROM and every CoCo 2
//      program that pokes 65495/65497 depend on it existing.
//
// Control register: 16 write-only bits.  Each bit has an address pair -- the
// even address clears it, the odd address above it sets it.  The data written
// is ignored; only the address matters.
//
//   bit  0-2   V0..V2   VDG mode, used by the GIME's COCO-compatibility video
//   bit  3-9   F0..F6   display offset in 512-byte pages, likewise
//   bit  10    P1       32K page select -- no meaning on a CoCo 3, the MMU
//                       does the paging, but it is still writable
//   bit  11-12 R0,R1    MPU rate
//   bit  13-14 M0,M1    memory size -- likewise inert, the GIME knows
//   bit  15    TY       map type: 0 = ROM/RAM, 1 = all RAM.  gime_mmu's `ty`.
//
// WHAT CHANGED FROM THE CoCo 2's sam.v, and why:
//
// R0 no longer depends on the address.  On a CoCo 1/2 the SAM's R0 doubles
// only non-RAM cycles, because main DRAM is shared with the VDG's display
// fetch and cannot be hurried.  A CoCo 3 has no such constraint: the GIME
// fetches video through its own path, and on a CoCo 3 both pokes give a clean
// 1.79 MHz.  So `turbo` is a flat OR of the two bits.
//
// A bus cycle can be STRETCHED.  Memory is SDRAM behind a clock-domain
// crossing, and while the round trip is well inside a 0.89 MHz cycle, at
// 1.79 MHz a video fetch and a refresh queued ahead of the CPU can take it
// close to the end.  `mem_wait` holds E high, at the last phase before it
// falls, until the access is back -- the 6809E's own way to wait for slow
// memory, which a real CoCo 3 never needed because its DRAM was its own.
// ---------------------------------------------------------------------------

`default_nettype none

module gime_sam (
    input  wire        clk,          // 27 MHz master
    input  wire        rst_n,        // system reset -- E and Q keep running
    input  wire        coco_rst_n,   // machine reset -- control register only

    // 6809 bus
    input  wire [15:0] cpu_addr,
    input  wire        cpu_rnw,
    input  wire        sam_reg,      // gime_mmu: address is in $FFC0-$FFDF

    // generated CPU clocks
    output reg         cpu_e,
    output reg         cpu_q,
    output wire        e_falling,    // strobe: end of a bus cycle
    output wire        q_falling,    // strobe: Q falls -- IRQ, FIRQ, NMI, HALT
    input  wire        mem_wait,     // memory has not answered yet: hold E

    // raster lock (see "E is locked to the video line" below)
    input  wire        line_start,   // one clock at each 15.7 kHz line start
    input  wire        pal,          // 1728 clocks a line instead of 1716
    // SETTINGS > SPEED POKE and the boot turbo: the rate bits as if the poke
    // had been typed.  ORed in, so software can still set them itself.
    input  wire [1:0]  force_rate,
    output reg  [5:0]  line_cyc,     // E cycles completed in this line

    // to the GIME's video path
    output wire [15:0] vdg_base,     // F0..F6, the COCO-mode display start
    output wire [2:0]  sam_v,        // V0..V2
    output wire        ty            // TY, map type -- gime_mmu's input
);

    // -----------------------------------------------------------------------
    // E / Q clock generation
    //
    // 27 MHz / 30, stretched to 57 cycles a video line (below): 0.8969 MHz on
    // NTSC against a real CoCo 3's 0.894886 MHz, 0.2% fast.  Double speed
    // steps the counter by two: 1.79 MHz.  Deriving E from the pixel clock
    // keeps the CPU, the GIME's raster and HDMI in one clock domain; the only
    // crossing left in the machine is into the SDRAM's 54 MHz, and that one
    // has a toggle handshake.
    //
    // Q leads E by 90 degrees, as the 6809E expects.
    // -----------------------------------------------------------------------
    localparam E_DIV = 30;

    reg [4:0]  phase;
    reg [15:0] ctrl;

    wire turbo = ctrl[12] || ctrl[11] || force_rate[1] || force_rate[0];

    // Registered before it reaches the counter: `e_falling` is the bus write
    // strobe for every peripheral on the machine, so it must not start at
    // the 6809's address bus.  A rate change takes effect 37 ns later.
    reg turbo_d;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) turbo_d <= 1'b0;
        else        turbo_d <= turbo;
    end

    // --- E is locked to the video line -------------------------------------
    // A real CoCo gets E and the video clock from one crystal, and a line is
    // EXACTLY 57 E cycles at 0.89 MHz.  Software counts on that -- Dragonfire
    // paints its title screen with a 57-cycle loop that flips the colour set
    // at the same two points on every line.  A flat 27 MHz / 30 gives 57.2
    // cycles per 1716-clock line, so six cycles in every 57 are one clock
    // longer here (1716 = 57 x 30 + 6; PAL's 1728 needs eighteen), and once
    // all 57 are spent E waits at phase 0 for the next line.  That only ever
    // lengthens a cycle, and it re-locks by itself after anything disturbs
    // it.  At double speed there is no lock.
    localparam [5:0] LINE_CYCLES = 6'd57;
    wire [5:0] extra  = pal ? 6'd18 : 6'd6;
    reg  [5:0] err;
    reg        stretch;
    wire       stall  = !turbo_d && (stretch || line_cyc == LINE_CYCLES);
    wire [6:0] err_n  = {1'b0, err} + {1'b0, extra};

    wire [5:0]  step  = stall ? 6'd0 : turbo_d ? 6'd2 : 6'd1;
    wire [5:0]  pnext = {1'b0, phase} + step;
    // A cycle ends when the counter wraps -- unless memory is still out, and
    // then the counter simply does not move until it is back.
    wire        wrap  = (pnext >= E_DIV);
    wire        hold  = wrap && mem_wait;
    wire        cyc_end = wrap && !mem_wait;

    // Deliberately held in the SYSTEM reset domain: the CPU acts on these
    // strobes, and it has to see them while it is held in reset to reset at
    // all.  Only the register file below sees coco_rst_n.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase    <= 5'd0;
            line_cyc <= 6'd0;
            err      <= 6'd0;
            stretch  <= 1'b0;
            cpu_e    <= 1'b0;
            cpu_q    <= 1'b0;
        end else begin
            if (line_start) begin
                line_cyc <= 6'd0;
                err      <= 6'd0;
            end else if (cyc_end) begin
                line_cyc <= line_cyc + 6'd1;
                if (err_n >= {1'b0, LINE_CYCLES}) err <= err_n[5:0] - LINE_CYCLES;
                else                               err <= err_n[5:0];
            end
            stretch <= cyc_end && !turbo_d && (err_n >= {1'b0, LINE_CYCLES});
            if (!hold)
                phase <= cyc_end ? (pnext[4:0] - E_DIV[4:0]) : pnext[4:0];
            cpu_e <= (phase >= 5'd14) && (phase < 5'd29);
            cpu_q <= (phase >= 5'd6)  && (phase < 5'd21);
        end
    end

    // The bus write strobe IS the wrap, not `phase == 29`: at double speed
    // the counter steps by two and can wrap without ever being 29.
    assign e_falling = cyc_end;

    // Q falls at the edge where the expression that drives it goes low.
    assign q_falling = cpu_q && !((phase >= 5'd6) && (phase < 5'd21));

    // -----------------------------------------------------------------------
    // Control register
    //
    // `sam_reg` comes from gime_mmu rather than being decoded again here.
    // There is exactly one address decoder in this machine and it is the GIME.
    // -----------------------------------------------------------------------
    wire sam_write = sam_reg && !cpu_rnw;

    always @(posedge clk or negedge coco_rst_n) begin
        if (!coco_rst_n) begin
            // RESET clears the whole register: map type 0, display at $0000,
            // VDG mode 0.
            ctrl <= 16'h0000;
        end else if (sam_write && e_falling) begin
            ctrl[cpu_addr[4:1]] <= cpu_addr[0];
        end
    end

    assign sam_v    = ctrl[2:0];
    assign ty       = ctrl[15];

    // F0..F6 are the display offset in 512-byte pages.
    assign vdg_base = {ctrl[9:3], 9'b0};

endmodule

`default_nettype wire
