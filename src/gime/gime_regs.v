// ---------------------------------------------------------------------------
// GIME (TCC1014) register file: $FF90-$FFBF, the timer, and the interrupts
// ---------------------------------------------------------------------------
// Three banks of sixteen, and they behave differently from each other in a way
// that matters:
//
//   $FF90-$FF9F  control.  WRITE ONLY, with exactly two exceptions -- $FF92
//                and $FF93 return the pending interrupt bits and CLEAR them
//                as a side effect of being read.  XRoar's comment on this is
//                worth keeping: "Contrary to my earlier understanding, _none_
//                of the other registers in this region are readable."  A core
//                that lets them read back will run software that then behaves
//                differently from real hardware, and read-modify-write on
//                $FF90 is common enough for that to matter.
//   $FFA0-$FFAF  the MMU, 6 bits each, readable.
//   $FFB0-$FFBF  the palette, 6 bits each, readable.
//
// Reads return 6 bits with the top two left to the caller, matching XRoar's
// `*CPUD = (*CPUD & ~0x3f) | value` -- on real hardware the undriven bits
// float to whatever the bus last held.
//
// Transcribed from XRoar's tcc1014.c (tcc1014_write_register, schedule_timer,
// the $FF92/$FF93 read path; GPL, Ciaran Anscomb).
// ---------------------------------------------------------------------------

module gime_regs #(
    // The 1986 and 1987 GIMEs reload the timer with a different offset.  Not a
    // detail worth hiding: software that measures the timer sees it, and the
    // two parts are both out there in real machines.
    parameter TIMER_OFFSET = 2          // 2 = 1986 part, 1 = 1987 part
)(
    input  wire        clk,             // pixel clock
    input  wire        rst_n,

    // --- CPU side -----------------------------------------------------------
    input  wire [15:0] cpu_addr,
    input  wire [7:0]  cpu_dout,        // CPU -> GIME
    input  wire        cpu_rnw,
    input  wire        reg_hit,         // gime_mmu's gime_reg, $FF90-$FFBF
    input  wire        e_falling,       // one CPU access per E fall
    output reg  [7:0]  reg_data,        // GIME -> CPU (6 bits meaningful)
    output wire        reg_read,        // this cycle returns data

    // --- the machine's own timing -------------------------------------------
    input  wire        hs_falling,      // start of a scanline: TINS=0 tick
    input  wire        tmr_tick_358,    // 3.58 MHz strobe: TINS=1 tick

    // --- interrupt requests in (edge-sensitive, as the GIME sees them) ------
    input  wire        int_hbord,
    input  wire        int_vbord,
    input  wire        il0, il1, il2,   // cartridge, keyboard, serial

    // --- to the CPU ---------------------------------------------------------
    output wire        gime_irq_n,
    output wire        gime_firq_n,

    // --- INIT0 / INIT1 ------------------------------------------------------
    output wire        coco_mode,       // $FF90.7  1 = VDG compatibility
    output wire        mmu_en,          // $FF90.6
    output wire        mc3, mc2, mc1, mc0,
    output wire        task_sel,        // $FF91.0
    output wire        tins,            // $FF91.5  timer source

    // --- video --------------------------------------------------------------
    output wire        bp,              // $FF98.7  1 = graphics, 0 = text
    output wire        bpi,             // $FF98.5  inverted burst
    output wire        moch,            // $FF98.4  monochrome
    output wire        h50,             // $FF98.3  50 Hz
    output wire [2:0]  lpr,             // $FF98.2:0 lines per row
    output wire [1:0]  lpf,             // $FF99.6:5 lines per field
    output wire [2:0]  hres,            // $FF99.4:2
    output wire [1:0]  cres,            // $FF99.1:0
    output wire [5:0]  brdr,            // $FF9A    border colour
    output wire [3:0]  vsc,             // $FF9C    vertical scroll
    output wire [18:0] voff,            // $FF9D/9E video origin, 19 bits
    output wire        hven,            // $FF9F.7  horizontal virtual enable
    output wire [7:0]  hoff,            // $FF9F.6:0 << 1

    // --- MMU, one port for gime_mmu ----------------------------------------
    output wire [5:0]  mmu_bank_0,  output wire [5:0] mmu_bank_1,
    output wire [5:0]  mmu_bank_2,  output wire [5:0] mmu_bank_3,
    output wire [5:0]  mmu_bank_4,  output wire [5:0] mmu_bank_5,
    output wire [5:0]  mmu_bank_6,  output wire [5:0] mmu_bank_7,
    output wire [5:0]  mmu_bank_8,  output wire [5:0] mmu_bank_9,
    output wire [5:0]  mmu_bank_10, output wire [5:0] mmu_bank_11,
    output wire [5:0]  mmu_bank_12, output wire [5:0] mmu_bank_13,
    output wire [5:0]  mmu_bank_14, output wire [5:0] mmu_bank_15,

    // --- palette, read by the video path -----------------------------------
    input  wire [3:0]  pal_index,
    output wire [5:0]  pal_colour
);

    // --- storage ------------------------------------------------------------
    reg [7:0] ctrl  [0:15];             // $FF90-$FF9F
    reg [5:0] mmub  [0:15];             // $FFA0-$FFAF
    reg [5:0] pal   [0:15];             // $FFB0-$FFBF

    wire [3:0] ix   = cpu_addr[3:0];
    wire       is_ctrl = reg_hit && (cpu_addr[7:4] == 4'h9);
    wire       is_mmu  = reg_hit && (cpu_addr[7:4] == 4'hA);
    wire       is_pal  = reg_hit && (cpu_addr[7:4] == 4'hB);

    // --- interrupts ---------------------------------------------------------
    // Bit positions are the GIME's, not ours: TMR HBORD VBORD SER KBD CART.
    localparam [5:0] INT_TMR   = 6'h20, INT_HBORD = 6'h10, INT_VBORD = 6'h08,
                     INT_EI2   = 6'h04, INT_EI1   = 6'h02, INT_EI0   = 6'h01;

    // Declared here because int_set below uses tmr_zero: Verilog wants the
    // identifier to exist before the continuous assignment that reads it.
    localparam [12:0] TOFF = TIMER_OFFSET;
    reg  [12:0] tmr_cnt;                // 13 bits: reload + TOFF can carry out
                                        // of 12 at the top of the range
    reg         tmr_zero;               // one-cycle pulse at the wrap
    reg         blink;                  // the GIME's own blink, toggled here

    reg  [5:0] irq_pend,  firq_pend;    // latched, cleared by reading
    wire [5:0] irq_en  = ctrl[2][5:0];  // $FF92
    wire [5:0] firq_en = ctrl[3][5:0];  // $FF93
    wire       ien     = ctrl[0][5];    // $FF90.5 master IRQ enable
    wire       fen     = ctrl[0][4];    // $FF90.4 master FIRQ enable

    // Edge detect on every source.  The GIME latches an EDGE, so a level that
    // is already high when its enable bit is set does NOT raise an interrupt
    // -- which is why these are registered rather than used directly.
    reg  il0_d, il1_d, il2_d, hb_d, vb_d;
    wire [5:0] int_set = ({6{ il2 && !il2_d      }} & INT_EI2)
                       | ({6{ il1 && !il1_d      }} & INT_EI1)
                       | ({6{ il0 && !il0_d      }} & INT_EI0)
                       | ({6{ int_hbord && !hb_d }} & INT_HBORD)
                       | ({6{ int_vbord && !vb_d }} & INT_VBORD)
                       | ({6{ tmr_zero           }} & INT_TMR);

    // --- the 12-bit timer ---------------------------------------------------
    // Reload comes from $FF94 (low nibble) and $FF95.  A reload of ZERO stops
    // the timer -- it does not mean 4096.  Writing $FF94 reloads; writing
    // $FF95 only stores, which is why a program must write the high byte last.
    wire [11:0] tmr_reload = {ctrl[4][3:0], ctrl[5]};
    wire        tmr_run  = (tmr_reload != 12'd0);
    wire        tmr_step = tins ? tmr_tick_358 : hs_falling;
    wire [12:0] tmr_load = {1'b0, tmr_reload} + TOFF;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tmr_cnt <= 13'd0; tmr_zero <= 1'b0; blink <= 1'b0;
        end else begin
            tmr_zero <= 1'b0;
            // A write to $FF94 reloads, exactly as schedule_timer() does when
            // register 4 is written.  So does a change of TINS.
            if (is_ctrl && !cpu_rnw && e_falling && (ix == 4'h4)) begin
                tmr_cnt <= {1'b0, cpu_dout[3:0], ctrl[5]} + TOFF;
            end else if (tmr_run && tmr_step) begin
                if (tmr_cnt <= 13'd1) begin
                    tmr_cnt  <= tmr_load;
                    tmr_zero <= 1'b1;
                    blink    <= !blink;
                end else begin
                    tmr_cnt <= tmr_cnt - 13'd1;
                end
            end
        end
    end

    // --- what is asserted right now, for an enable that is newly set --------
    // Writing $FF92 or $FF93 does two things beyond storing the enables
    // (XRoar's tcc1014.c, cases 2 and 3): a pending bit whose enable is now
    // clear is DROPPED, and a source that is already asserted when its enable
    // is newly SET interrupts at once.  For the timer, "asserted" is a counter
    // at zero -- which a timer written as 0 is.  RAMPAGE runs its whole game
    // on that: its timer FIRQ handler stops the timer and re-enables TMR,
    // which is the next FIRQ.  With edges alone it took two FIRQs and then
    // waited for ever, on a black screen.  HBORD and VBORD are not levels the
    // GIME holds, so they only ever arrive as edges.
    wire [5:0] int_lvl = {(tmr_reload == 12'd0), 2'b00, il2, il1, il0};
    wire [5:0] wr_val  = cpu_dout[5:0];

    // --- register writes, edge trackers, interrupt latches ------------------
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Power-up state.  INIT0 = 0 means COCO mode with the MMU off,
            // which is how a CoCo 3 comes up looking like a 64K CoCo 2 --
            // gime_mmu's corner 1 is what makes that work.
            for (i = 0; i < 16; i = i + 1) begin
                ctrl[i] <= 8'h00;
                mmub[i] <= 6'h00;
                pal[i]  <= 6'h00;
            end
            irq_pend  <= 6'd0;  firq_pend <= 6'd0;
            il0_d <= 1'b0; il1_d <= 1'b0; il2_d <= 1'b0;
            hb_d  <= 1'b0; vb_d  <= 1'b0;
        end else begin
            il0_d <= il0; il1_d <= il1; il2_d <= il2;
            hb_d  <= int_hbord; vb_d <= int_vbord;

            // Latch new requests regardless of the enables: the enable gates
            // whether the CPU is interrupted, not whether the bit is recorded.
            irq_pend  <= irq_pend  | (int_set & irq_en);
            firq_pend <= firq_pend | (int_set & firq_en);

            if (e_falling && reg_hit) begin
                if (!cpu_rnw) begin
                    if (is_ctrl) ctrl[ix] <= cpu_dout;
                    if (is_ctrl && (ix == 4'h2))
                        irq_pend  <= (irq_pend & wr_val) | (int_set & wr_val)
                                   | (int_lvl & wr_val & ~ctrl[2][5:0]);
                    if (is_ctrl && (ix == 4'h3))
                        firq_pend <= (firq_pend & wr_val) | (int_set & wr_val)
                                   | (int_lvl & wr_val & ~ctrl[3][5:0]);
                    if (is_mmu)  mmub[ix] <= cpu_dout[5:0];
                    if (is_pal)  pal[ix]  <= cpu_dout[5:0];
                end else begin
                    // Reading $FF92/$FF93 acknowledges.  Nothing else in
                    // $FF90-$FF9F reads back at all.
                    if (is_ctrl && (ix == 4'h2)) irq_pend  <= 6'd0;
                    if (is_ctrl && (ix == 4'h3)) firq_pend <= 6'd0;
                end
            end
        end
    end

    // --- read data ----------------------------------------------------------
    always @(*) begin
        reg_data = 8'h00;
        if (is_mmu)       reg_data = {2'b00, mmub[ix]};
        else if (is_pal)  reg_data = {2'b00, pal[ix]};
        else if (is_ctrl && (ix == 4'h2)) reg_data = {2'b00, irq_pend};
        else if (is_ctrl && (ix == 4'h3)) reg_data = {2'b00, firq_pend};
    end

    assign reg_read = reg_hit && cpu_rnw
                   && (is_mmu || is_pal
                       || (is_ctrl && ((ix == 4'h2) || (ix == 4'h3))));

    // --- decoded outputs ----------------------------------------------------
    assign coco_mode = ctrl[0][7];
    assign mmu_en    = ctrl[0][6];
    assign mc3       = ctrl[0][3];
    assign mc2       = ctrl[0][2];
    assign mc1       = ctrl[0][1];
    assign mc0       = ctrl[0][0];
    assign tins      = ctrl[1][5];
    assign task_sel  = ctrl[1][0];

    assign bp        = ctrl[8][7];
    assign bpi       = ctrl[8][5];
    assign moch      = ctrl[8][4];
    assign h50       = ctrl[8][3];
    assign lpr       = ctrl[8][2:0];
    assign lpf       = ctrl[9][6:5];
    assign hres      = ctrl[9][4:2];
    assign cres      = ctrl[9][1:0];
    assign brdr      = ctrl[10][5:0];
    assign vsc       = ctrl[12][3:0];
    // Y = (r$9D << 11) | (r$9E << 3): a 19-bit origin, so the screen can start
    // anywhere in the 512K on an 8-byte boundary.
    assign voff      = {ctrl[13], ctrl[14], 3'b000};
    assign hven      = ctrl[15][7];
    assign hoff      = {ctrl[15][6:0], 1'b0};

    assign mmu_bank_0  = mmub[0];   assign mmu_bank_1  = mmub[1];
    assign mmu_bank_2  = mmub[2];   assign mmu_bank_3  = mmub[3];
    assign mmu_bank_4  = mmub[4];   assign mmu_bank_5  = mmub[5];
    assign mmu_bank_6  = mmub[6];   assign mmu_bank_7  = mmub[7];
    assign mmu_bank_8  = mmub[8];   assign mmu_bank_9  = mmub[9];
    assign mmu_bank_10 = mmub[10];  assign mmu_bank_11 = mmub[11];
    assign mmu_bank_12 = mmub[12];  assign mmu_bank_13 = mmub[13];
    assign mmu_bank_14 = mmub[14];  assign mmu_bank_15 = mmub[15];

    assign pal_colour = pal[pal_index];

    // Active low to the CPU core, and gated by the master enables in $FF90.
    assign gime_irq_n  = ~(ien && (irq_pend  != 6'd0));
    assign gime_firq_n = ~(fen && (firq_pend != 6'd0));

endmodule
