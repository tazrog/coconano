// ---------------------------------------------------------------------------
// tb_video.v -- does the GIME draw what is in memory?
// ---------------------------------------------------------------------------
// gime_video against video_timing, the real character generator and the same
// memory model the boot test uses, with the mode registers driven directly so
// any mode can be reached without waiting for software to select it.
//
// Waiting for BASIC to put something on the screen means waiting out a 512K
// memory test; this puts a known pattern in memory and looks at the pixels a
// few frames later.  It prints each case as ASCII art as well as checking it,
// because a geometry bug is obvious in the picture and invisible in a count.
//
// Prints, per case:
//   CASE <name>
//   <rows of art>
//   OK <name> <what was checked>     or   FAIL <name> ...
// ---------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module tb_video;
    reg clk = 0;
    always #18.518 clk = ~clk;

    // --- the SDRAM's own clock ---------------------------------------------
    // 54 MHz from the part's SECOND rPLL.  It is frequency-locked to pclk at
    // exactly 2:1 -- both PLLs take the same crystal -- but its PHASE is not
    // something the design may depend on, and the two insertion delays differ
    // by 4.667 ns on the board.
    //
    // This testbench used to pass `clk` in for BOTH, so coco3_ram's state
    // machine ran at 27 MHz edge-aligned with its consumer and there was no
    // second clock domain in the simulation at all.  Every toggle transition
    // landed exactly on a receiving edge, which is why a missing synchroniser
    // on the video ack simulated perfectly and failed on the board.
    //
    // SKEW slides the 54 MHz clock against pclk.  Override it per run --
    //     vvp tb_video.vvp +skew=11.3
    // -- and `make cdc` sweeps it, so a handshake that only works at one
    // phase alignment is a failure here instead of a photograph of a TV.
    // coco3_ram runs EVERYTHING on its `clk` port and coco3_top drives that
    // with the 54 MHz clock; `clk_sdram` is only the 180-degree copy for the
    // device pins.  So both get 54 MHz here, as on the board.
    real skew;
    reg  sdclk = 0;
    wire sdclk_ps = ~sdclk;
    initial begin
        skew = 7.3;
        if ($value$plusargs("skew=%f", skew)) ;
        #(skew);
        forever #9.259 sdclk = ~sdclk;
    end
    reg rst_n = 0;

    // --- mode registers, driven by the cases below --------------------------
    // 0 here, so the first case setting it is a CHANGE: an always @(*) that
    // never sees one of its inputs move is never evaluated in iverilog.
    reg        coco_mode = 0, bp = 0;
    reg [2:0]  lpr = 3'd3;
    reg [1:0]  lpf = 2'd0;
    reg [2:0]  hres = 3'd0;
    reg [1:0]  cres = 2'd0;
    reg [5:0]  brdr = 6'd0;
    reg [3:0]  vsc = 4'd0;
    reg [18:0] voff = 19'd0;
    reg        hven = 0;
    reg [7:0]  hoff = 8'd0;
    reg        ag = 0;
    reg [2:0]  gm = 3'd0;
    reg        css = 0;
    reg [15:0] vdg_base = 16'h0400;
    reg [2:0]  sam_v = 3'd0;
    reg [1:0]  artifact = 2'b00;

    // --- the palette --------------------------------------------------------
    wire [3:0] pal_index;
    reg  [5:0] pal [0:15];
    wire [5:0] pal_colour = pal[pal_index];

    // --- raster -------------------------------------------------------------
    wire [9:0] hcount, vcount, h_total, v_total, v_active;
    wire       de, hsync_n, vsync_n;
    video_timing vt (
        .clk(clk), .rst_n(rst_n), .pal(1'b0),
        .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_total(v_total), .v_active(v_active),
        .de(de), .hsync_n(hsync_n), .vsync_n(vsync_n), .frame_start()
    );

    // --- memory -------------------------------------------------------------
    wire [18:0] vid_addr;
    wire        vid_req_tgl, vid_ack_tgl;
    wire [31:0] vid_dout;

    coco3_ram mem (
        .clk(sdclk), .clk_sdram(sdclk_ps), .rst_n(rst_n),
        .cpu_addr(21'd0), .cpu_din(8'd0), .cpu_we(1'b0),
        .cpu_req_tgl(1'b0), .cpu_ack_tgl(), .cpu_dout(),
        .vid_addr(vid_addr), .vid_req_tgl(vid_req_tgl),
        .vid_ack_tgl(vid_ack_tgl), .vid_dout(vid_dout),
        .O_sdram_clk(), .O_sdram_cke(), .O_sdram_cs_n(), .O_sdram_cas_n(),
        .O_sdram_ras_n(), .O_sdram_wen_n(), .O_sdram_dqm(), .O_sdram_addr(),
        .O_sdram_ba(), .IO_sdram_dq()
    );

    wire [10:0] cg_addr;
    wire [7:0]  cg_data;
    coco_charrom crom (
        .clk(clk), .a_addr(cg_addr), .a_dout(cg_data),
        .b_addr(11'd0), .b_dout()
    );

    wire [23:0] rgb;
    gime_video dut (
        .clk(clk), .rst_n(rst_n),
        .hcount(hcount), .vcount(vcount),
        .h_total(h_total), .v_active(v_active), .de(de),
        .coco_mode(coco_mode), .bp(bp),
        .lpr(lpr), .lpf(lpf), .hres(hres), .cres(cres),
        .brdr(brdr), .vsc(vsc), .voff(voff), .hven(hven), .hoff(hoff),
        .pal_index(pal_index), .pal_colour(pal_colour), .cmp(1'b0),
        .artifact(artifact), .e_falling(1'b0), .line_cyc(6'd0),
        .ag(ag), .gm(gm), .css(css), .vdg_base(vdg_base), .sam_v(sam_v),
        .vid_addr(vid_addr), .vid_req_tgl(vid_req_tgl),
        .vid_ack_tgl(vid_ack_tgl), .vid_dout(vid_dout),
        .cg_addr(cg_addr), .cg_data(cg_data),
        .rgb(rgb), .hs_n(), .fs_n(), .int_hbord(), .int_vbord()
    );

    // -----------------------------------------------------------------------
    // Capture one GIME line into an array, indexed by HDMI pixel.
    // rgb is three registers behind hcount, so the sample taken at hcount h
    // belongs to pixel h-3.
    // -----------------------------------------------------------------------
    reg [23:0] line [0:719];
    integer    px;

    task capture(input [8:0] gl);
        begin
            @(negedge clk);
            wait (vcount == {gl, 1'b0} && hcount == 10'd0);
            // rgb is three registers behind the pixel it describes, and this
            // samples AFTER the clock edge -- by which point hcount has moved
            // on -- so the sample on the edge that ends hcount N is pixel N-2,
            // not N-3.  Off by one here looks exactly like an off-by-one in
            // the RTL; the probe below is what settles which it is, because it
            // reads cpos and cur_data against hcount with nothing in between.
            for (px = 0; px < 720; px = px + 1) begin
                @(posedge clk);
                #1;
                if (px >= 2) line[px-2] = rgb;
            end
            @(posedge clk); #1; line[718] = rgb;
            @(posedge clk); #1; line[719] = rgb;
        end
    endtask

    // A pixel as one character: '.' background/black, '#' anything else, with
    // the palette index printed where it is not 0 or 1.
    function [7:0] art;
        input [23:0] c;
        begin
            if (c === 24'hxxxxxx)     art = "?";
            else if (c == 24'h000000) art = ".";
            else                      art = "#";
        end
    endfunction

    task show(input integer x0, input integer n);
        integer k;
        begin
            $write("    ");
            for (k = x0; k < x0 + n; k = k + 1) $write("%c", art(line[k]));
            $write("\n");
        end
    endtask

    integer i, r, fails = 0;
    integer lit, dark;
    reg [18:0] rowa [0:7];

    task check(input cond, input [1023:0] name);
        begin
            if (cond) $display("OK   %0s", name);
            else begin $display("FAIL %0s", name); fails = fails + 1; end
        end
    endtask

    initial begin
        for (i = 0; i < 16; i = i + 1) pal[i] = 6'd0;
        #2000 rst_n = 1;

        // ===================================================================
        // 1. COCO alphanumerics -- the boot screen's mode
        // ===================================================================
        // VDG code $01 is 'A'; $20 is a space.  Two cells, so a glyph and the
        // gap beside it are both visible.
        mem.mem[19'h70400] = 8'h01;      // A
        mem.mem[19'h70401] = 8'h20;      // space
        mem.mem[19'h70402] = 8'h02;      // B
        coco_mode = 1; ag = 0; css = 0; vdg_base = 16'h0400;
        #(33_400_000);                   // two frames

        $display("CASE coco-alpha  (A _ B at 32x16, green on black)");
        $display("  probe buf_sel=%0d nfetch=%0d fcnt=%0d fbusy=%0d row_base=%05X vid_addr=%05X",
                 dut.buf_sel, dut.nfetch, dut.fcnt, dut.fbusy, dut.row_base, dut.vid_addr);
        $display("  probe bpr=%0d ppbl=%0d hshift=%0d cell_log=%0d lines=%0d wide=%0d vtop=%0d",
                 dut.bpr, dut.ppbl, dut.hshift, dut.cell_log, dut.lines, dut.wide, dut.vtop);
        $display("  lb0 %08X %08X %08X %08X", dut.linebuf[0], dut.linebuf[1], dut.linebuf[2], dut.linebuf[3]);
        $display("  lb1 %08X %08X %08X %08X", dut.linebuf[64], dut.linebuf[65], dut.linebuf[66], dut.linebuf[67]);
        $display("  mem %02X %02X %02X", mem.mem[19'h70400], mem.mem[19'h70401], mem.mem[19'h70402]);
        // 192 lines start at GIME line 24; the cell is 12 lines.
        for (r = 0; r < 12; r = r + 1) begin
            capture(24 + r);
            show(104, 48);
        end
        // Cell row 4 is the glyph's "#...#": two HDMI pixels lit at the very
        // start of the cell, six dark, then two lit.
        capture(24 + 4);
        $write("  edge:"); for (i = 102; i < 116; i = i + 1) $write(" %06X", line[i]); $write("\n");
        @(negedge clk); wait (vcount == 10'd54 && hcount == 10'd100);
        repeat (10) begin
            @(negedge clk);
            $display("  h=%0d act=%b run=%b cpos=%0d sub=%0d cur_data=%02X cur_glyph=%02X faddr=%0d pixel=%06X",
                     hcount, dut.active, dut.run, dut.cpos, dut.sub,
                     dut.cur_data, dut.cur_glyph, dut.faddr, rgb);
        end
        check(line[103] === 24'h000000, "coco-alpha border is black");
        // Row 3 of 'A' is "#...#" -- cell columns 0 and 4, doubled, so the
        // first two HDMI pixels of the cell are lit and the next two are not.
        check(line[104] === 24'h07FF00 && line[105] === 24'h07FF00
              && line[106] === 24'h000000 && line[111] === 24'h000000
              && line[112] === 24'h07FF00 && line[113] === 24'h07FF00,
              "coco-alpha 'A' is #...# at two HDMI pixels per VDG pixel");

        // ===================================================================
        // 2. GIME text, 80 columns with attributes
        // ===================================================================
        // Character $41 'A' with attribute $0A: foreground 2 (palette 10),
        // background 1 (palette 1).
        pal[10] = 6'b111111;             // white
        pal[1]  = 6'b000000;             // black
        mem.mem[19'h10000] = 8'h41;
        mem.mem[19'h10001] = 8'h0A;
        mem.mem[19'h10002] = 8'h42;
        mem.mem[19'h10003] = 8'h0A;
        coco_mode = 0; bp = 0;
        hres = 3'b111;                   // 80 columns
        cres = 2'b01;                    // attributes on
        lpr  = 3'd3;                     // 8 lines per row
        lpf  = 2'd0;                     // 192 lines
        voff = 19'h10000;
        #(33_400_000);

        $display("CASE gime-text80  (A B, white on black, 8 pixels per cell)");
        for (r = 0; r < 8; r = r + 1) begin
            capture(24 + r);
            show(40, 24);
        end
        capture(24 + 2);
        $write("  edge:"); for (i = 36; i < 50; i = i + 1) $write(" %06X", line[i]); $write("\n");
        check(line[39] === 24'h000000, "text80 border is the border colour");
        // "#...#" at 80 columns is one HDMI pixel per glyph pixel, and the
        // next character's cell starts eight pixels along.
        check(line[40] === 24'hFFFFFF && line[41] === 24'h000000
              && line[43] === 24'h000000 && line[44] === 24'hFFFFFF
              && line[48] === 24'hFFFFFF,
              "text80 'A' is #...# and 'B' starts at cell 1");

        // ===================================================================
        // 3. GIME graphics, 320 x 192 in 16 colours
        // ===================================================================
        // Each byte is two pixels of four bits.  $12 is palette 1 then 2.
        // A 6-bit GIME colour is R1 G1 B1 R0 G0 B0, so a saturated primary is
        // the two bits four apart -- not the top two.  Choosing them this way
        // makes the check test the interleave as well as the pixel order:
        // read the bits as pairs instead and these come out yellow, magenta
        // and cyan, which the expected values below would catch.
        pal[1] = 6'b100100;              // R1+R0 -> FF0000
        pal[2] = 6'b010010;              // G1+G0 -> 00FF00
        pal[3] = 6'b001001;              // B1+B0 -> 0000FF
        for (i = 0; i < 160; i = i + 1) mem.mem[19'h20000 + i] = 8'h12;
        mem.mem[19'h20000] = 8'h31;
        coco_mode = 0; bp = 1;
        hres = 3'b111;                   // 160 bytes per row
        cres = 2'b10;                    // 4 bpp
        lpr  = 3'd0;                     // one scanline per row
        voff = 19'h20000;
        #(33_400_000);

        $display("CASE gime-320x16  (first byte $31, rest $12)");
        capture(24);
        show(40, 24);
        check(line[40] === 24'h0000FF && line[41] === 24'h0000FF,
              "320x16 first pixel is palette 3, and the palette is R1G1B1R0G0B0");
        check(line[42] === 24'hFF0000 && line[43] === 24'hFF0000,
              "320x16 second pixel is palette 1");
        // Each pixel is two HDMI pixels wide at this resolution.
        check(line[40] === line[41], "320x16 pixels are two HDMI pixels wide");
        $write("  px:"); for (i = 40; i < 52; i = i + 1) $write(" %06X", line[i]); $write("\n");
        check(line[44] === 24'hFF0000 && line[45] === 24'hFF0000
              && line[46] === 24'h00FF00 && line[47] === 24'h00FF00,
              "320x16 the $12 bytes give palette 1 then palette 2");

        // ===================================================================
        // 4. COCO alphanumerics, an INVERSE character
        // ===================================================================
        // This is the case that was broken on hardware for a day.  COCO mode
        // must never select the character ROM's second half: the half bit was
        // taken as `data[6:5] == 2'b11` with no mode guard, so every byte
        // $60-$7F addressed the blank quarter, the glyph came out empty, and
        // inverting an empty glyph gives a SOLID block.
        //
        // That is why $60 -- inverse space -- looked perfectly correct: a
        // blank glyph inverted is a solid block either way.  Every OTHER
        // inverse character, the digits and the punctuation, drew as a solid
        // square instead of a character, and nothing in this file noticed
        // because both test characters were $41 and $42.
        //
        // $70 is an inverse '0': low six bits $30. Inverted it must be mostly
        // lit WITH DARK PIXELS IN IT. All-lit means the glyph is missing.
        mem.mem[19'h70400] = 8'h70;      // inverse '0'
        mem.mem[19'h70401] = 8'h20;
        mem.mem[19'h70402] = 8'h02;
        coco_mode = 1; ag = 0; css = 0; vdg_base = 16'h0400;
        #(33_400_000);

        $display("CASE coco-inverse  (inverse '0' -- the charrom half guard)");
        lit = 0; dark = 0;
        for (r = 0; r < 12; r = r + 1) begin
            capture(24 + r);
            show(104, 16);
            for (i = 104; i < 120; i = i + 1)
                if (line[i] === 24'h07FF00) lit = lit + 1; else dark = dark + 1;
        end
        $display("  lit=%0d dark=%0d of 192", lit, dark);
        check(lit > 0, "coco-inverse the cell is lit (inverse video is on)");
        check(dark > 0,
              "coco-inverse the glyph is PRESENT -- COCO mode never selects charrom half 1");

        // ===================================================================
        // 5. GIME text from the character ROM's SECOND half
        // ===================================================================
        // The other side of the same bug.  In GIME text a code is 7 bits, and
        // $60-$7F live in half 1 at offsets $00-$1F -- so the half bit and the
        // code are two separate fields and both have to be rebuilt:
        //   cg_code = cg_half ? {1'b0, data[4:0]} : data[5:0]
        // Carrying data[5:0] through unchanged reaches glyphs 96-127, which
        // are blank. $61 is 'a'; all it has to do here is draw something.
        pal[10] = 6'b111111;
        pal[1]  = 6'b000000;
        mem.mem[19'h10000] = 8'h61;      // 'a', charrom half 1
        mem.mem[19'h10001] = 8'h0A;
        coco_mode = 0; bp = 0;
        hres = 3'b111; cres = 2'b01; lpr = 3'd3; lpf = 2'd0;
        voff = 19'h10000;
        #(33_400_000);

        $display("CASE gime-half1  ('a' from the charrom's second half)");
        lit = 0;
        for (r = 0; r < 8; r = r + 1) begin
            capture(24 + r);
            show(40, 8);
            for (i = 40; i < 48; i = i + 1)
                if (line[i] === 24'hFFFFFF) lit = lit + 1;
        end
        $display("  lit=%0d of 64", lit);
        check(lit > 0, "gime-half1 'a' draws a glyph, not the blank quarter");

        // ===================================================================
        // 6. COCO mode must ignore the GIME's own scroll registers
        // ===================================================================
        // The CoCo 3's boot ROM writes $FF9F on its way up. Applying HOFF in
        // COCO mode slid the whole screen 34 bytes and made every fetch
        // 2-byte misaligned -- measured on hardware as row addresses reading
        // 70422, 70442 ... instead of 70400, 70420 ... A real CoCo 3 boots
        // into COCO mode with an unshifted screen, so the VDG-compatible path
        // must not see HOFF, HVEN or VSC at all.
        mem.mem[19'h70400] = 8'h01;      // A
        mem.mem[19'h70401] = 8'h20;
        mem.mem[19'h70402] = 8'h02;      // B
        coco_mode = 1; ag = 0; css = 0; vdg_base = 16'h0400;
        hoff = 8'h22; hven = 1'b1; vsc = 4'd5;   // what the ROM leaves behind
        #(33_400_000);

        $display("CASE coco-scroll  (HOFF/HVEN/VSC set, COCO mode)");
        // Just after a fetch starts, vid_addr is the row's first word.
        @(negedge clk); wait (vcount == 10'd50 && hcount == 10'd2);
        $display("  addr=%05X nfetch=%0d (want 70400 and 8)",
                 dut.vid_addr, dut.nfetch);
        check(dut.vid_addr === 19'h70400,
              "coco-scroll HOFF does not move the COCO screen");
        check(dut.nfetch === 6'd8,
              "coco-scroll the row stays 4-byte aligned, so nfetch is 8");
        hoff = 8'd0; hven = 1'b0; vsc = 4'd0;

        // ===================================================================
        // COCO lowercase -- the GIME's VDG mode is the MC6847T1's
        // ===================================================================
        // With GM0 set, code $01 is a TRUE lowercase 'a' (charrom half 1),
        // drawn inverse like Color BASIC's own text: lit where the glyph is
        // not.  Checked pixel for pixel against the character ROM.
        mem.mem[19'h70400] = 8'h01;
        coco_mode = 1; ag = 0; gm = 3'b001; css = 0; vdg_base = 16'h0400;
        #(33_400_000);
        $display("CASE coco-lowercase  (GM0 set: $01 is 'a', dark on green)");
        lit = 0;
        for (r = 0; r < 12; r = r + 1) begin
            capture(24 + r);
            show(104, 16);
            for (i = 0; i < 8; i = i + 1)
                if ((line[104 + 2*i] != 24'h000000)
                    !== !crom.mem[{1'b1, 1'b0, 5'd1, r[3:0]}][7 - i]) lit = lit + 1;
        end
        check(lit == 0, "coco-lowercase every pixel is the inverse of glyph 64+1");
        gm = 3'b000;

        // ===================================================================
        // Artifact colour -- PMODE 4, white set, alternating pixels
        // ===================================================================
        // $AA is 10101010: a fully alternating field, which a television
        // decodes as one solid colour -- the whole point of the mode.  The
        // colour set is forced to white (the capture needs the CPU's E clock,
        // which this bench does not run).
        for (i = 0; i < 6144; i = i + 1) mem.mem[19'h70400 + i] = 8'hAA;
        coco_mode = 1; ag = 1; gm = 3'b111; vdg_base = 16'h0400; artifact = 2'b01;
        force dut.css_line = 32'hFFFFFFFF;
        #(33_400_000);
        $display("CASE coco-artifact  ($AA field, phase 1)");
        capture(24 + 50);
        $write("  px:"); for (i = 200; i < 208; i = i + 1) $write(" %06X", line[i]); $write("\n");
        check(line[200] === line[201] && line[201] === line[202] && line[202] === line[203]
              && line[300] === line[200],
              "coco-artifact an alternating field is ONE solid colour");
        check(line[200] === 24'hFF8000 || line[200] === 24'h0080FF,
              "coco-artifact and it is the orange or azure a television shows");
        artifact = 2'b10;
        #(33_400_000);
        capture(24 + 50);
        $display("  phase 2: %06X", line[200]);
        check(line[200] !== 24'h000000 && line[200] !== line[100] && line[200] !== 24'hFFFFFF,
              "coco-artifact phase 2 is a colour too");
        release dut.css_line;
        artifact = 2'b00; ag = 0; gm = 3'b000;

        // ===================================================================
        // 9. The SAM's V bits set the rows, the VDG's mode the pixels
        // ===================================================================
        // Megabug and Popcorn put the VDG in RG6 (256 across) and the SAM in
        // V=100: 32 bytes a row, each row on two scanlines -- a 256x96 picture.
        // So the address each scanline fetches must step by 32 every SECOND
        // line, and with V=110 (BASIC's PMODE 4) every line.  (Pixels cannot
        // show it here: this bench has no E clock to set the colour set by.)
        // Until 2026-11-16 the rows came from the VDG's mode alone, and V=100
        // drew the 96 rows in the top half and the memory after them below.
        coco_mode = 1; ag = 1; gm = 3'b111; vdg_base = 16'h0400; sam_v = 3'd4;
        #(33_400_000);
        $display("CASE sam-rows  (RG6, SAM V=100)");
        for (r = 0; r < 6; r = r + 1) begin
            @(negedge clk); wait (vcount == {9'd24 + r[8:0], 1'b0} && hcount == 10'd8);
            rowa[r] = dut.line_addr;
        end
        $display("  row addresses: %05X %05X %05X %05X %05X %05X",
                 rowa[0], rowa[1], rowa[2], rowa[3], rowa[4], rowa[5]);
        // (the address is the NEXT line's, so the pairs may start on either)
        check((rowa[1] - rowa[0] == 0 && rowa[2] - rowa[1] == 32 && rowa[3] - rowa[2] == 0
               && rowa[4] - rowa[3] == 32 && rowa[5] - rowa[4] == 0)
              || (rowa[1] - rowa[0] == 32 && rowa[2] - rowa[1] == 0 && rowa[3] - rowa[2] == 32
               && rowa[4] - rowa[3] == 0 && rowa[5] - rowa[4] == 32),
              "sam-rows V=100: 32 bytes a row, each row on two scanlines");
        @(negedge clk); wait (vcount == {9'd24 + 9'd191, 1'b0} && hcount == 10'd8);
        rowa[6] = dut.line_addr;
        check(rowa[6] - rowa[0] == 95 * 32 || rowa[6] - rowa[0] == 96 * 32,
              "sam-rows V=100: the last line is the 96th row, not memory past it");
        sam_v = 3'd6;
        #(33_400_000);
        for (r = 0; r < 3; r = r + 1) begin
            @(negedge clk); wait (vcount == {9'd24 + r[8:0], 1'b0} && hcount == 10'd8);
            rowa[r] = dut.line_addr;
        end
        $display("  V=110 row addresses: %05X %05X %05X", rowa[0], rowa[1], rowa[2]);
        check(rowa[1] - rowa[0] == 32 && rowa[2] - rowa[1] == 32,
              "sam-rows V=110: PMODE 4, one scanline a row, as before");
        sam_v = 3'd5;
        #(33_400_000);
        for (r = 0; r < 2; r = r + 1) begin
            @(negedge clk); wait (vcount == {9'd24 + r[8:0], 1'b0} && hcount == 10'd8);
            rowa[r] = dut.line_addr;
        end
        check(rowa[1] - rowa[0] == 16, "sam-rows V=101: 16 bytes a row");
        ag = 0; gm = 3'b000; sam_v = 3'd0;

        $display("FAILS %0d", fails);
        $finish;
    end

endmodule

`default_nettype wire
