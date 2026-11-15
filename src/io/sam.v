// ---------------------------------------------------------------------------
// sam.v -- MC6883 / SN74LS783 Synchronous Address Multiplexer
//
// The SAM does three jobs on a CoCo 2:
//   1. decodes the 6809 address space into RAM / ROM / cartridge / I/O,
//   2. holds the display offset and VDG-mode bits used to address video RAM,
//   3. divides the master clock into the 6809's E and Q clocks.
//
// Control register: 16 write-only bits at $FFC0-$FFDF.  Each bit has an
// address pair -- an even address clears it, the odd address above it sets it.
// The data written is ignored; only the address matters.
//
//   bit  0-2   V0..V2   VDG mode (display byte count per field)
//   bit  3-9   F0..F6   display offset, in 512-byte pages
//   bit  10    P1       32K page select
//   bit  11-12 R0,R1    MPU rate -- implemented, see `turbo` below
//   bit  13-14 M0,M1    memory size
//   bit  15    TY       map type: 0 = ROM/RAM, 1 = all RAM
// ---------------------------------------------------------------------------

`default_nettype none

module sam (
    input  wire        clk,          // 27 MHz master
    input  wire        rst_n,        // system reset -- E and Q keep running
    input  wire        coco_rst_n,   // machine reset -- control register only

    // 6809 bus
    input  wire [15:0] cpu_addr,
    input  wire        cpu_rnw,
    input  wire        cpu_vma,      // address is a real bus cycle

    // generated CPU clocks
    output reg         cpu_e,
    output reg         cpu_q,
    output wire        e_falling,    // strobe: end of a bus cycle
    output wire        q_falling,    // strobe: Q falls -- the CPU samples IRQ, FIRQ, NMI, HALT

    // raster lock (see "E is locked to the VDG line" below)
    input  wire        line_start,   // one clock at each VDG line's HS fall
    input  wire        pal,          // 1728 clocks a line instead of 1716
    // SETTINGS > SPEED POKE: the rate bits as if the poke had been typed.
    // [0] = POKE 65495,0 (R0, fast except on RAM), [1] = POKE 65497,0 (R1,
    // fast everywhere).  ORed in, so software can still set them itself.
    input  wire [1:0]  force_rate,
    output reg  [5:0]  line_cyc,     // E cycles completed in this line

    // decoded selects (valid whenever cpu_vma)
    output wire        sel_ram,
    output wire        sel_rom,      // $8000-$BFFF BASIC (map type 0 only)
    output wire        sel_cart,     // $C000-$FEFF cartridge
    output wire        sel_pia0,     // $FF00-$FF1F
    output wire        sel_pia1,     // $FF20-$FF3F
    output wire        sel_cts,      // $FF40-$FF5F cartridge I/O
    output wire        sel_sam,      // $FFC0-$FFDF
    output wire        sel_vector,   // $FFF0-$FFFF

    // to the VDG
    output wire [15:0] vdg_base,     // display start address
    output wire [2:0]  sam_v,        // V0..V2
    output wire        map_type      // TY
);

    // -----------------------------------------------------------------------
    // E / Q clock generation
    //
    // 27 MHz / 30, stretched to 57 cycles a VDG line (below): 0.8969 MHz on
    // NTSC.  A real NTSC CoCo 2 runs at 0.894886 MHz (colourburst / 4), so this
    // is 0.2% fast -- well inside the spread of
    // real crystals and inaudible in generated sound.  Deriving E from the
    // pixel clock keeps the whole machine in one clock domain, which removes
    // every clock-domain crossing between the CPU, the VDG and HDMI.
    //
    // Q leads E by 90 degrees, as the 6809E expects.
    // -----------------------------------------------------------------------
    localparam E_DIV = 30;

    reg [4:0] phase;

    // --- MPU rate: R0 and R1 ------------------------------------------------
    // From the MC6883 reference (rtl/mc6883.vhd in the old build):
    //
    //     turbo <= '1' when r_mpu_rate(1) = '1'
    //                    or (r_mpu_rate(0) = '1' and sel_ram = '0') else '0';
    //
    // R1 doubles every cycle.  R0 doubles only NON-RAM cycles, because on real
    // hardware the DRAM is shared with the VDG's display fetch and cannot be
    // hurried -- which is why POKE 65497,0 (R1) corrupts the picture on a
    // CoCo 1/2 and POKE 65495,0 (R0) does not.
    //
    // This core would corrupt nothing either way: the VDG reads through its
    // own second port on the RAM.  The address-dependent rule is kept all the
    // same, and the reason is tempo.  Nine of the twenty-seven cartridges here
    // set R0, and treating it as a flat doubling would run their code FASTER
    // than a real machine instead of slower.  Canyon Climber's music is the
    // test: at 0.9 MHz it is half speed and an octave low, and at a flat
    // 1.8 MHz it would be sharp.
    //
    // Implemented as a variable STEP on the existing phase counter rather than
    // as a second divisor.  That keeps one counter and one set of E/Q
    // thresholds, so the waveform shape and the relationship between E, Q and
    // the bus write strobe hold at both speeds -- there is no second set of
    // magic numbers to get wrong, and a cycle whose address decode changes
    // part way simply lands somewhere between 15 and 30 clocks rather than
    // losing an edge.
    //
    // What does NOT change is the raster: the VDG, the HS/FS interrupts and
    // the audio sample clock all run from pclk, so the picture keeps its
    // timing while the CPU speeds up. That is what real hardware does, and it
    // is the whole point for a cartridge that writes the colour-set bit part
    // way along a scanline -- at half speed those writes land at twice the
    // horizontal spacing, which is a wrong picture however the palette is
    // handled.
    reg  [15:0] ctrl;                  // the control register, below
    wire        turbo = ctrl[12] || force_rate[1]
                     || ((ctrl[11] || force_rate[0]) && !sel_ram);

    // Registered before it reaches the counter, and that is not cosmetic.
    // `e_falling` is the bus write strobe for both PIAs, the disk controller
    // and the card interface, and it used to be a comparison on a local
    // counter.  Taken straight from `turbo` it would instead start at the
    // 6809's address bus, run through the address decode, and fan out to every
    // peripheral on the machine -- on a part whose pclk margin is 41 MHz
    // against 27 required, that is the kind of path that spends it.
    //
    // The cost is that a rate change takes effect one 27 MHz clock later,
    // which is 37 ns.
    reg turbo_d;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) turbo_d <= 1'b0;
        else        turbo_d <= turbo;
    end

    // --- E is locked to the VDG line ---------------------------------------
    // A real CoCo gets E (crystal / 16) and the VDG's clock (crystal / 4) from
    // one crystal, and a scanline is 228 VDG clocks, so a line is EXACTLY 57 E
    // cycles.  Software counts on that: Dragonfire paints its title screen with
    // a 57-cycle loop -- LDD / STA / PSHS / PSHS / STB / PSHS / LEAX / BNE, S
    // pointed at ROM so the pushes are pure delay -- that flips the colour set
    // at the same two points on every line, and those are the tower edges.
    //
    // A flat 27 MHz / 30 gives 57.2 cycles per 1716-clock HDMI line pair, so
    // the flips walked about a pixel a line into a diagonal smear.  Here six
    // cycles in every 57 are one clock longer (1716 = 57 x 30 + 6; PAL's 1728
    // needs eighteen), which is exact, and the line's cycles are counted so
    // that once all 57 are spent E simply waits at phase 0 for the next HS.
    // That only ever lengthens a cycle, never shortens one, and it re-locks on
    // its own after anything that disturbs it -- reset, the rate poke, or the
    // half line an HDMI field ends with.
    //
    // At double speed there is no lock; it takes over again one line after.
    localparam [5:0] LINE_CYCLES = 6'd57;
    wire [5:0] extra  = pal ? 6'd18 : 6'd6;
    reg  [5:0] err;
    reg        stretch;
    wire       stall  = !turbo_d && (stretch || line_cyc == LINE_CYCLES);
    wire [6:0] err_n  = {1'b0, err} + {1'b0, extra};

    wire [5:0]  step  = stall ? 6'd0 : turbo_d ? 6'd2 : 6'd1;
    wire [5:0]  pnext = {1'b0, phase} + step;
    wire        cyc_end = (pnext >= E_DIV);

    // Deliberately held in the SYSTEM reset domain, not the machine one.
    //
    // The 6809 core is a faithful 6809E: it only acts on nRESET at E and Q
    // edges. Stopping E while the machine was held in reset meant the core
    // never saw a single edge with nRESET low, so it did not reset at all --
    // it simply froze mid-instruction and resumed there when the clock came
    // back. Whether a freshly loaded cartridge then ran came down to where the
    // CPU happened to be stopped, which is why it worked about one time in
    // three. E and Q now run continuously and only the register file below
    // responds to the machine reset.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase <= 5'd0;
            line_cyc <= 6'd0;
            err      <= 6'd0;
            stretch  <= 1'b0;
            cpu_e <= 1'b0;
            cpu_q <= 1'b0;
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
            phase <= cyc_end ? (pnext[4:0] - E_DIV[4:0]) : pnext[4:0];
            cpu_e <= (phase >= 5'd14) && (phase < 5'd29);
            cpu_q <= (phase >= 5'd6)  && (phase < 5'd21);
        end
    end

    // cpu_e is high for phases 15..29 and falls as the counter wraps, so the
    // bus write strobe has to BE the wrap: that lands the register write
    // exactly on E's falling edge, which is when a 6809E's write data is
    // guaranteed valid.  Q has already fallen (phase 21) by then, so DOut is
    // settled.
    //
    // This was `phase == 29`, and that is not the same thing once the counter
    // can step by two: at double speed it reaches 28 and wraps without ever
    // being 29, so the strobe would never fire and not one write would land.
    assign e_falling = cyc_end;

    // Q falls at the edge where the expression that drives it goes low.  The
    // CPU core samples its interrupt and HALT inputs here, as a 6809E does on
    // Q's falling edge.
    assign q_falling = cpu_q && !((phase >= 5'd6) && (phase < 5'd21));

    // -----------------------------------------------------------------------
    // Control register
    // -----------------------------------------------------------------------
    // (ctrl is declared above, where `turbo` first reads it.)
    wire sam_write = cpu_vma && !cpu_rnw && (cpu_addr[15:5] == 11'b1111_1111_110);

    always @(posedge clk or negedge coco_rst_n) begin
        if (!coco_rst_n) begin
            // RESET clears the whole register: map type 0, display at $0000,
            // VDG mode 0 -- which is the alphanumeric screen Color BASIC
            // expects to find at $0400 once it sets F1.
            ctrl <= 16'h0000;
        end else if (sam_write && e_falling) begin
            ctrl[cpu_addr[4:1]] <= cpu_addr[0];
        end
    end

    assign sam_v    = ctrl[2:0];
    assign map_type = ctrl[15];


    // F0..F6 are the display offset in 512-byte pages.
    assign vdg_base = {ctrl[9:3], 9'b0};

    // -----------------------------------------------------------------------
    // Address decode
    //
    // In map type 1 the ROM and cartridge windows become RAM, which is how a
    // 64K CoCo 2 runs code out of the top half of memory.  I/O always stays
    // decoded -- there is no way to map RAM over $FF00-$FFFF.
    // -----------------------------------------------------------------------
    wire io_page = (cpu_addr[15:8] == 8'hFF);

    assign sel_pia0   = cpu_vma && io_page && (cpu_addr[7:5] == 3'b000);          // $FF00-$FF1F
    assign sel_pia1   = cpu_vma && io_page && (cpu_addr[7:5] == 3'b001);          // $FF20-$FF3F
    assign sel_cts    = cpu_vma && io_page && (cpu_addr[7:5] == 3'b010);          // $FF40-$FF5F
    assign sel_sam    = cpu_vma && io_page && (cpu_addr[7:5] == 3'b110);          // $FFC0-$FFDF
    assign sel_vector = cpu_vma && io_page && (cpu_addr[7:4] == 4'b1111);         // $FFF0-$FFFF

    // $8000-$BFFF BASIC ROM, $C000-$FEFF cartridge -- both only in map type 0.
    assign sel_rom  = cpu_vma && !map_type && (cpu_addr[15:14] == 2'b10);
    assign sel_cart = cpu_vma && !map_type && (cpu_addr[15:14] == 2'b11) && !io_page;

    // Everything else below $FF00 is RAM.  The reset vector is fetched from
    // ROM even in map type 1, so sel_vector wins over sel_ram there.
    assign sel_ram = cpu_vma && !io_page && !sel_rom && !sel_cart;

endmodule

`default_nettype wire
