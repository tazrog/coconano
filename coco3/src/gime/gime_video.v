// ---------------------------------------------------------------------------
// gime_video.v -- the GIME's video generator, and the MC6847 it replaces
// ---------------------------------------------------------------------------
// This is the block that makes the CoCo 3 a different machine from the CoCo 2.
// It does four jobs that used to be split between the MC6847 and the SAM:
//
//   1. the GIME's own modes -- 40/80-column text with attributes, and
//      graphics up to 640x225 in 4 colours or 320x225 in 16,
//   2. COCO compatibility -- the MC6847's alphanumeric, semigraphic and six
//      graphics modes, driven from a snooped copy of PIA1 port B,
//   3. the programmable palette, borders, and VSC/HVEN/HOFF scrolling,
//   4. fetching all of it out of the 512K, which now lives in SDRAM and
//      cannot be read a byte at a time as block RAM could.
//
// There is no separate mc6847.v any more.  A CoCo 3 has no MC6847 in it: the
// GIME emulates one, and the emulation shares this module's fetch path,
// palette and raster rather than being a second video generator bolted on.
// That is also what makes it affordable -- see the budget note at the end.
//
// --- ONE PIPELINE, FIVE MODE FAMILIES --------------------------------------
// Every mode here is the same shape: some number of BYTES PER ROW, some number
// of PIXELS PER BYTE, and some number of SCANLINES PER ROW.  Give those three
// numbers and a horizontal scale, and one byte-serial pipeline draws all of
// them.  The mode decode below is therefore the only place the families
// differ; everything after it is common.
//
// --- THE RASTER ------------------------------------------------------------
// video_timing gives 720x480p59.94 or 720x576p50.  One GIME line is TWO HDMI
// lines, which puts 240 GIME lines on NTSC and 288 on PAL -- so 192, 200 and
// 225-line screens all fit with a border, and the 15.7 kHz horizontal sync
// PIA0 wants falls out for free.
//
// Horizontally the picture is either 640 or 512 HDMI pixels wide, centred:
//
//     640 -> 640, 320, 160, 80 and 40-pixel modes, scaled 1x 2x 4x 8x 16x
//     512 -> 512, 256, 128, 64 and 32-pixel modes, likewise
//
// and which family a mode belongs to turns out to be exactly HRES bit 0, in
// both text and graphics.  That is not a coincidence: HRES0 is the bit that
// picks 40 columns over 32, or 20 bytes per row over 16, and those are the 5:4
// pairs that separate the two widths.
//
// --- WHY A LINE BUFFER -----------------------------------------------------
// The CoCo 2 core reads display bytes straight out of block RAM, one byte per
// address, with a one-clock latency and no handshake.  Main memory is SDRAM
// now: each access is a toggle handshake across a clock domain plus five
// cycles in the controller, about 5.5 pixel clocks round trip.  The densest
// mode needs 160 bytes per line and there are only 138 pixel clocks of
// horizontal blanking, so fetching on demand cannot work at any word width.
//
// So the row for line N+1 is fetched during the whole of line N -- 1716 pixel
// clocks for about 400 pixel clocks of work -- into the half of a double
// buffer that is not being displayed.  The halves swap at the end of each GIME
// line.  The buffer is 32 bits wide because the controller returns 32 bits per
// access: 160 bytes is 40 accesses rather than 160.
//
// --- COLOUR ----------------------------------------------------------------
// Two deliberate deviations, both documented in docs/gime.md:
//
// 1. Palette values are taken in their RGB interpretation, never the composite
//    one.  A 6-bit GIME colour means two different things depending on which
//    output you were looking at, and the composite reading needs a phase and
//    amplitude decode that costs more than this part has spare.  The output is
//    HDMI, so the RGB reading is the one a CoCo 3 owner with an RGB monitor
//    saw.  $FF98's MOCH bit is ignored for the same reason: it monochromed the
//    composite output and did nothing on RGB.
//
// 2. COCO mode runs through the palette registers, as on a real GIME, with
//    the slots XRoar's tcc1014.c uses: 0-7 the MC6847's eight colours (the
//    four-colour graphics take 0-3 or 4-7 by CSS, semigraphics 0-7 on 8),
//    8-11 the two-colour graphics' background and foreground for each colour
//    set, and 12-15 text's dark and bright green and orange.  The boot ROM
//    loads those with CoCo-compatible values, so CoCo 2 software looks as it
//    always did; a CoCo 3 program that reprograms them while in a COCO mode
//    -- many cartridges do, for colours a CoCo 2 never had -- gets its own.
//    (Until 2026-11-15 COCO mode used the 6847's fixed colours and ignored
//    the palette.)  A slot still holding the boot ROM's own value is drawn
//    in the 6847's colour, as it always was here, because the measured GIME
//    colours for those values are much darker (see "the ROM's own palette").
//    Artifact colour in PMODE 4 is decoded from the pixel pattern, as a
//    television does, not looked up.
// ---------------------------------------------------------------------------

`default_nettype none

module gime_video (
    input  wire        clk,
    input  wire        rst_n,

    // --- raster, from video_timing -----------------------------------------
    input  wire [9:0]  hcount,
    input  wire [9:0]  vcount,
    input  wire [9:0]  h_total,
    input  wire [9:0]  v_active,
    input  wire        de,

    // --- GIME video registers, from gime_regs -------------------------------
    input  wire        coco_mode,   // $FF90.7
    input  wire        bp,          // $FF98.7  1 = graphics, 0 = text
    input  wire [2:0]  lpr,         // $FF98.2:0
    input  wire [1:0]  lpf,         // $FF99.6:5
    input  wire [2:0]  hres,        // $FF99.4:2
    input  wire [1:0]  cres,        // $FF99.1:0
    input  wire [5:0]  brdr,        // $FF9A
    input  wire [3:0]  vsc,         // $FF9C
    input  wire [18:0] voff,        // $FF9D/9E
    input  wire        hven,        // $FF9F.7
    input  wire [7:0]  hoff,        // $FF9F.6:0 << 1

    // combinational palette lookup, inside gime_regs
    output wire [3:0]  pal_index,
    input  wire [5:0]  pal_colour,
    input  wire        cmp,         // SETTINGS > MONITOR: 1 = composite
    input  wire [1:0]  artifact,    // SETTINGS > ARTIFACT: 0 off, 1/2 phase

    // The CPU's own clock, for the colour-set capture
    input  wire        e_falling,
    input  wire [5:0]  line_cyc,    // E cycles completed in this video line

    // --- COCO compatibility -------------------------------------------------
    // The GIME does not get told the VDG mode: it SNOOPS PIA1 port B, which is
    // why these come from the PIA's output register and not from a register of
    // its own.  vdg_base and sam_v are the SAM-compatibility bits.
    input  wire        ag,
    input  wire [2:0]  gm,
    input  wire        css,
    input  wire [15:0] vdg_base,
    input  wire [2:0]  sam_v,       // the SAM's V2-V0: rows' bytes and lines

    // --- video port on the 512K --------------------------------------------
    output reg  [18:0] vid_addr,
    output reg         vid_req_tgl,
    input  wire        vid_ack_tgl,
    input  wire [31:0] vid_dout,

    // --- character generator, shared with the menu overlay ------------------
    output wire [10:0] cg_addr,
    input  wire [7:0]  cg_data,

    // --- outputs ------------------------------------------------------------
    output reg  [23:0] rgb,
    output wire        hs_n,          // PIA0 CA1, 15.7 kHz
    output wire        fs_n,          // PIA0 CB1, field sync
    output wire        int_hbord,     // GIME interrupt sources
    output wire        int_vbord
);

    // -----------------------------------------------------------------------
    // The MC6847's colours, for COCO mode
    // -----------------------------------------------------------------------
    localparam [23:0] C_GREEN   = 24'h07FF00;
    localparam [23:0] C_YELLOW  = 24'hFFFF00;
    localparam [23:0] C_BLUE    = 24'h3B08FF;
    localparam [23:0] C_RED     = 24'hCC003B;
    localparam [23:0] C_BUFF    = 24'hFFFFFF;
    localparam [23:0] C_CYAN    = 24'h07E399;
    localparam [23:0] C_MAGENTA = 24'hFF1CFF;
    localparam [23:0] C_ORANGE  = 24'hFF8100;
    localparam [23:0] C_BLACK   = 24'h000000;

    function [23:0] vdg_colour;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: vdg_colour = C_GREEN;
                3'd1: vdg_colour = C_YELLOW;
                3'd2: vdg_colour = C_BLUE;
                3'd3: vdg_colour = C_RED;
                3'd4: vdg_colour = C_BUFF;
                3'd5: vdg_colour = C_CYAN;
                3'd6: vdg_colour = C_MAGENTA;
                3'd7: vdg_colour = C_ORANGE;
            endcase
        end
    endfunction

    // -----------------------------------------------------------------------
    // Mode decode -- the only place the five families differ
    // -----------------------------------------------------------------------
    wire m_text  = !coco_mode && !bp;   // GIME text, 32/40/64/80 columns
    wire m_gfx   = !coco_mode &&  bp;   // GIME graphics
    wire m_alpha =  coco_mode && !ag;   // MC6847 alphanumeric / semigraphics
    wire att     = m_text && cres[0];   // text: each character has an attribute

    // Graphics bytes per row, straight off HRES: 16 20 32 40 64 80 128 160.
    reg [7:0] gbpr;
    always @(*) begin
        case (hres)
            3'd0: gbpr = 8'd16;   3'd1: gbpr = 8'd20;
            3'd2: gbpr = 8'd32;   3'd3: gbpr = 8'd40;
            3'd4: gbpr = 8'd64;   3'd5: gbpr = 8'd80;
            3'd6: gbpr = 8'd128;  default: gbpr = 8'd160;
        endcase
    end

    // Text columns: 32 40 32 40 64 80 64 80.  HRES2 picks the 32/64 pair and
    // HRES0 the wider of it, which is the same HRES0 that picks the 640-wide
    // family below.
    wire [7:0] cols = hres[2] ? (hres[0] ? 8'd80 : 8'd64)
                              : (hres[0] ? 8'd40 : 8'd32);

    // Pixels per byte as a log2: 3 = 8 pixels (1 bpp), 2 = 4 (2 bpp),
    // 1 = 2 (4 bpp).  Text is always 8 pixels to a character.
    wire [2:0] gppbl = (cres == 2'b00) ? 3'd3 : (cres == 2'b01) ? 3'd2 : 3'd1;

    // LPR: scanlines per character row.  111 means "the whole screen is one
    // row" on real hardware; 12 is the largest value that is useful here and
    // it keeps the row counter four bits.
    reg [3:0] lpr_lines;
    always @(*) begin
        case (lpr)
            3'd0: lpr_lines = 4'd1;   3'd1: lpr_lines = 4'd1;
            3'd2: lpr_lines = 4'd2;   3'd3: lpr_lines = 4'd8;
            3'd4: lpr_lines = 4'd9;   3'd5: lpr_lines = 4'd10;
            3'd6: lpr_lines = 4'd11;  default: lpr_lines = 4'd12;
        endcase
    end

    // The CoCo 2 graphics modes.  As on a CoCo 2, two chips decide the
    // picture: the VDG's mode (PIA1 port B, `gm`) how a byte becomes pixels --
    // GM0 picks 1 bpp over 2 bpp -- and the SAM's V bits how many bytes make a
    // row and how many scanlines each row is shown for.  The GIME does the
    // same (XRoar's tcc1014: BPR 16 for an odd V, else 32; lines per row from
    // SAM_V_rowmask), so a program that sets the two differently on purpose
    // -- Megabug and Popcorn put the VDG in RG6 and the SAM in V=100, a
    // 256x96 picture with each line shown twice -- gets what it drew.  Until
    // 2026-11-16 both came from the VDG's mode alone: such a picture filled
    // only the top half, and the bottom half showed the memory after it.
    // BASIC's PMODEs set the two to match, and look as they always did.
    wire [7:0] vdg_bpr = sam_v[0] ? 8'd16 : 8'd32;
    reg  [3:0] vdg_lines;
    always @(*) begin
        case (sam_v)
            3'd0, 3'd1, 3'd2: vdg_lines = 4'd3;
            3'd3, 3'd4:       vdg_lines = 4'd2;
            default:          vdg_lines = 4'd1;
        endcase
    end
    // 512 HDMI pixels across: 16 bytes a row is 32 a byte (cell_log 5), 32
    // bytes is 16 (4); the pixel's width is what is left after GM0's
    // pixels per byte
    wire [2:0] vdg_cell   = sam_v[0] ? 3'd5 : 3'd4;
    wire [2:0] vdg_hshift = vdg_cell - (gm[0] ? 3'd3 : 3'd2);

    // hshift = 5 - HRES[2:1] - ppbl for every non-COCO mode, which is why
    // cell_log is simply 5 - HRES[2:1]: the two shifts cancel.  It goes
    // negative only for HRES 110/111 with CRES 00, the 1024- and 1280-pixel
    // modes no real software uses; those clamp to 1x and show the leftmost
    // 640 pixels rather than costing logic to handle properly.
    wire [3:0] hs_calc = 4'd5 - {2'b00, hres[2:1]} - {1'b0, gppbl};
    wire [2:0] hs_gfx  = hs_calc[3] ? 3'd0 : hs_calc[2:0];

    reg  [7:0] bpr;        // bytes per row of display memory
    reg  [2:0] ppbl;       // log2 pixels per byte
    reg  [2:0] hshift;     // log2 HDMI pixels per GIME pixel
    reg  [2:0] cell_log;   // log2 HDMI pixels per BYTE -- ppbl + hshift
    reg  [3:0] lines;      // scanlines per row of display memory
    reg        wide;       // 640 HDMI pixels wide, rather than 512

    always @(*) begin
        if (m_text) begin
            bpr      = cres[0] ? {cols[6:0], 1'b0} : cols;
            ppbl     = 3'd3;
            hshift   = hres[2] ? 3'd0 : 3'd1;
            cell_log = hres[2] ? 3'd3 : 3'd4;
            lines    = lpr_lines;
            wide     = hres[0];
        end else if (m_gfx) begin
            bpr      = gbpr;
            ppbl     = gppbl;
            hshift   = hs_gfx;
            cell_log = 3'd5 - {1'b0, hres[2:1]};
            lines    = lpr_lines;
            wide     = hres[0];
        end else if (m_alpha) begin
            // 32 characters by 16 rows of 12 scanlines: the CoCo screen.
            bpr      = 8'd32;
            ppbl     = 3'd3;
            hshift   = 3'd1;
            cell_log = 3'd4;
            lines    = 4'd12;
            wide     = 1'b0;
        end else begin
            bpr      = vdg_bpr;
            ppbl     = gm[0] ? 3'd3 : 3'd2;
            hshift   = vdg_hshift;
            cell_log = vdg_cell;
            lines    = vdg_lines;
            wide     = 1'b0;
        end
    end

    // Lines per field.  COCO mode is always the MC6847's 192.
    reg [8:0] vres;
    always @(*) begin
        if (coco_mode) vres = 9'd192;
        else case (lpf)
            2'd0:    vres = 9'd192;
            2'd1:    vres = 9'd200;
            default: vres = 9'd225;
        endcase
    end

    // -----------------------------------------------------------------------
    // Where the picture sits in the frame
    // -----------------------------------------------------------------------
    wire [8:0] gline = vcount[9:1];       // one GIME line per two HDMI lines
    wire [8:0] gmax  = v_active[9:1];     // 240 on NTSC, 288 on PAL
    wire [8:0] vtop  = (gmax - vres) >> 1;

    wire in_v = (gline >= vtop) && (gline < vtop + vres);

    wire [9:0] hstart = wide ? 10'd40  : 10'd104;
    wire [9:0] hwidth = wide ? 10'd640 : 10'd512;
    wire [9:0] hend   = hstart + hwidth;

    wire in_h   = (hcount >= hstart) && (hcount < hend);
    wire active = in_h && in_v && de;

    // -----------------------------------------------------------------------
    // Row address walk
    //
    // row_base and row_line describe the row the NEXT GIME line will want,
    // because that is the row being fetched right now.  The reset test is
    // `gline + 1 < vtop` and not `gline < vtop`: at the end of line vtop-1 the
    // walk has to have advanced once already, or the first two displayed lines
    // both show row 0.
    // -----------------------------------------------------------------------
    // COCO mode's start is the SAM's F0-F6 for bits 15-9 and $FF9D/$FF9E for
    // the rest -- XRoar: B = (Y & $701FF) | (F << 9).  The boot ROM sets
    // $FF9D to $E0, the top 64K, which is where a CoCo 2 program expects its
    // screen; a CoCo 3 program can move a COCO-mode screen anywhere in the
    // 512K by changing it.  (Until 2026-11-15 bits 18-16 were wired to 111.)
    wire [18:0] base   = coco_mode ? {voff[18:16], vdg_base[15:9], voff[8:0]}
                                   : voff;
    // ... and it is taken ONCE a frame, at the top of the raster, ahead of the
    // top border: XRoar sets B from Y and F as vertical sync ends and never
    // again in that frame.  A program that flips pages by writing $FF9D (or
    // the SAM's F bits) after the field interrupt gets the new page whole on
    // the next frame.  Until 2026-11-15 the live value was added on every
    // line, so a flip landed part way down the screen -- the top of one page
    // over the bottom of the other for a frame.
    reg  [18:0] base_q;
    always @(posedge clk or negedge rst_n)
        if (!rst_n)                                     base_q <= 19'd0;
        else if ((hcount == 10'd0) && (vcount == 10'd0)) base_q <= base;
    wire [18:0] stride = (hven && !coco_mode) ? 19'd256 : {11'd0, bpr};

    reg [18:0] row_base;
    reg [3:0]  row_line;
    reg [3:0]  row_line_d;      // the row_line the displayed buffer was fetched at
    reg        buf_sel;

    wire gline_end = (hcount == h_total - 10'd1) && vcount[0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row_base   <= 19'd0;
            row_line   <= 4'd0;
            row_line_d <= 4'd0;
            buf_sel    <= 1'b0;
        end else if (gline_end) begin
            buf_sel    <= ~buf_sel;
            row_line_d <= row_line;
            if (gline + 9'd1 < vtop) begin
                row_base <= 19'd0;
                // VSC scrolls the first displayed row by starting part way
                // down it.  Meaningless where a row is one scanline, and the
                // >= test below keeps it from running away there.
                row_line <= coco_mode ? 4'd0 : vsc;
            end else if (row_line >= lines - 4'd1) begin
                row_line <= 4'd0;
                row_base <= row_base + stride;
            end else begin
                row_line <= row_line + 4'd1;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Line fetch
    //
    // 32 bits per access, so 160 bytes is 40 accesses and not 160.  Kicked at
    // the start of the first HDMI line of each pair and given the whole GIME
    // line: about 400 pixel clocks of work in 1716.
    //
    // The row address is NOT necessarily a multiple of four -- HOFF is only
    // even, and a 20-byte row stride walks through every alignment -- so the
    // fetch starts at the word below it and the byte offset is carried into
    // the read index.  Getting that wrong shifts the picture by up to three
    // bytes on some rows and not others, which looks like memory corruption
    // rather than like an alignment bug.
    // -----------------------------------------------------------------------
    reg [31:0] linebuf [0:127];       // 2 halves x 64 words of 4 bytes
    reg [31:0] lb_q;
    reg [6:0]  lb_raddr;

    reg [5:0] fcnt;
    reg [5:0] nfetch;
    reg [1:0] row_off;
    reg       fbusy;
    reg       ack_d;

    // vid_ack_tgl is generated in the SDRAM's 54 MHz domain and consumed here
    // in pclk.  The two PLLs are frequency-locked to the same crystal but
    // their PHASE relationship is not something this design may depend on, so
    // this is a real clock-domain crossing and it needs a real synchroniser:
    // two flops, and only then a comparison.
    //
    // It was ONE flop, with the comparison taken against the raw toggle -- and
    // `lb_we` below, a block-RAM write enable, is combinational from it.  A
    // toggle caught mid-transition can therefore glitch the write strobe or
    // make the fetch miscount, which corrupts the LINE BUFFER rather than the
    // arbiter: the screen fills with whatever the buffer last held instead of
    // what is in memory.
    //
    // It never shows in simulation.  sim/rtl/ram_model.v answers on the same
    // clock the testbench drives, so every transition is aligned and a single
    // flop is enough.  On the board it is two independent PLLs.
    //
    // coco3_ram synchronises the request coming the other way -- cpu_rq1/rq2,
    // vid_rq1/rq2 -- so the crossing was done properly in one direction and
    // not the other.  The CPU port escaped only by accident: coco3_top never
    // waits on its ack at all, because the round trip is far shorter than a
    // 6809 cycle.  This was the one place in the machine where an
    // unsynchronised crossing could do damage.
    reg        ack_s1, ack_s2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ack_s1 <= 1'b0;
            ack_s2 <= 1'b0;
        end else begin
            ack_s1 <= vid_ack_tgl;
            ack_s2 <= ack_s1;
        end
    end

    wire       fack      = (ack_s2 != ack_d);

    // NOT a register.  It has to be evaluated at the same clock edge as the
    // `fcnt` it indexes: registering it puts the strobe one cycle after the
    // increment, so word N lands in slot N+1, slot 0 is never written at all,
    // and the whole line is four bytes to the right.  On an 80-column screen
    // that is two characters of shift -- which looks like a start-address bug
    // and is not one.
    wire       lb_we     = fbusy && fack;
    // HOFF, HVEN and VSC are the GIME's OWN scroll registers, and COCO mode
    // must not see them.  The CoCo 3's boot ROM writes $FF9F while setting the
    // machine up, which put hoff at $22 and slid the whole COCO screen 34
    // bytes -- one text row and two characters -- and made every row's fetch
    // 2-byte misaligned, so nfetch went from 8 to 9.  Measured on hardware:
    // the row addresses read 70422, 70442 ... 70602 instead of 70400 ...
    // 705E0.  A real CoCo 3 boots into COCO mode with an unshifted screen, so
    // whatever the ROM leaves in $FF9F, the VDG-compatible path ignores it.
    wire [7:0]  coco_hoff = coco_mode ? 8'd0 : hoff;
    wire [18:0] line_addr = base_q + row_base + {11'd0, coco_hoff};
    wire       kick      = (hcount == 10'd0) && !vcount[0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fcnt        <= 6'd0;
            nfetch      <= 6'd1;
            row_off     <= 2'd0;
            fbusy       <= 1'b0;
            vid_req_tgl <= 1'b0;
            vid_addr    <= 19'd0;
            ack_d       <= 1'b0;
        end else begin
            if (kick) begin
                fcnt        <= 6'd0;
                fbusy       <= 1'b1;
                ack_d       <= ack_s2;
                row_off     <= line_addr[1:0];
                nfetch      <= (bpr + {6'd0, line_addr[1:0]} + 8'd3) >> 2;
                vid_addr    <= {line_addr[18:2], 2'b00};
                vid_req_tgl <= ~vid_req_tgl;
            end else if (fbusy && fack) begin
                ack_d <= ack_s2;
                if (fcnt + 6'd1 >= nfetch) begin
                    fbusy <= 1'b0;
                end else begin
                    fcnt        <= fcnt + 6'd1;
                    vid_addr    <= vid_addr + 19'd4;
                    vid_req_tgl <= ~vid_req_tgl;
                end
            end
        end
    end

    // --- the write, staged through pclk flip-flops first -------------------
    // vid_dout comes from the SDRAM's 54 MHz domain, and the SDC declares the
    // two clocks asynchronous -- which means the timing engine does not
    // constrain these 32 paths AT ALL.  Feeding them straight into a BSRAM's
    // data port is asking for trouble: a block RAM's setup requirement is far
    // tighter than a flip-flop's, it sits at a fixed place on the die, and the
    // router has no reason to keep the path short.
    //
    // Measured on hardware: a fabric register captures vid_dout perfectly
    // (diagnostic mode 3 read back 52504F43, the real banner) and the BSRAM
    // captures a pclk-domain value perfectly (mode 5 read back every row's
    // own number), but vid_dout straight into the BSRAM read 60606060 on
    // every row (mode 4).  One cycle of ordinary flip-flop in between is what
    // that combination was missing.
    //
    // The address and the write enable travel with it, so the BSRAM sees all
    // three from pclk registers and the fetch simply finishes one clock later
    // -- about hcount 61 instead of 60, against a display that starts at 87.
    reg        lb_we_q;
    reg [6:0]  lb_waddr_q;
    reg [31:0] lb_wdata_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lb_we_q    <= 1'b0;
            lb_waddr_q <= 7'd0;
            lb_wdata_q <= 32'd0;
        end else begin
            lb_we_q    <= lb_we;
            lb_waddr_q <= {~buf_sel, fcnt};
            lb_wdata_q <= vid_dout;
        end
    end

    // One always block, so GowinSynthesis infers a simple dual-port BSRAM
    // rather than scattering 512 bytes across flip-flops.
    always @(posedge clk) begin
        if (lb_we_q) linebuf[lb_waddr_q] <= lb_wdata_q;
        lb_q <= linebuf[lb_raddr];
    end

    // -----------------------------------------------------------------------
    // The cell machine
    //
    // A "cell" is one byte's worth of picture: eight pixels of a character, or
    // however many pixels the byte holds in a graphics mode, times the
    // horizontal scale.  It is 4, 8, 16 or 32 HDMI pixels wide -- always a
    // power of two -- and it starts one whole cell BEFORE the picture does, so
    // the first cell of the line has its data ready.
    //
    //   slot 0   ask the line buffer for the data byte's word
    //   slot 1   take it; ask for the attribute byte's word
    //   slot 2   take that; the character generator address is now valid
    //   slot 3   take the glyph row
    //   last     shift the three into the registers the pixels come from
    //
    // Slots 2 and 3 are idle in graphics.  The smallest cell is four pixels --
    // 16-colour graphics at 1x -- and that mode has no glyph, so slot 3 never
    // has to share the last slot with the shift.
    // -----------------------------------------------------------------------
    wire [9:0] cell_len  = 10'd1 << cell_log;
    wire [4:0] cell_mask = cell_len[4:0] - 5'd1;

    reg  [4:0] cpos;
    reg        run;
    reg  [8:0] faddr;          // byte offset into the row, for the NEXT cell

    wire cell_end = (cpos == cell_mask);

    reg [7:0] cur_data, nxt_data;
    reg [4:0] cur_idx;         // which byte of the row cur_data is
    reg [7:0] cur_attr, nxt_attr;
    reg [7:0] cur_glyph, nxt_glyph;

    // Combinational, so the word arrives in lb_q on the following clock --
    // which is what slots 1 and 2 expect.
    wire [8:0] daddr = ((cpos == 5'd0) ? faddr : faddr + 9'd1)
                     + {7'd0, row_off};

    // Byte out of the 32-bit word, little endian: byte 0 is bits 7:0.
    reg [1:0] lb_sel;
    reg [7:0] lb_byte;
    always @(*) begin
        case (lb_sel)
            2'd0:    lb_byte = lb_q[7:0];
            2'd1:    lb_byte = lb_q[15:8];
            2'd2:    lb_byte = lb_q[23:16];
            default: lb_byte = lb_q[31:24];
        endcase
    end

    // lb_sel has to travel with the word, not with the address: the address is
    // presented one clock before lb_q answers it.
    always @(posedge clk) lb_sel <= daddr[1:0];

    always @(*) lb_raddr = {buf_sel, daddr[7:2]};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cpos <= 5'd0;  run <= 1'b0;  faddr <= 9'd0;
            cur_data  <= 8'd0; nxt_data  <= 8'd0;
            cur_attr  <= 8'd0; nxt_attr  <= 8'd0;
            cur_glyph <= 8'd0; nxt_glyph <= 8'd0;
        end else begin
            // One pixel BEFORE the cell would otherwise start, because this
            // assignment is registered: trigger at hstart-cell_len and cpos is
            // 0 at hstart-cell_len+1, which puts the shift-in one pixel into
            // the picture.  The whole line then sits one pixel right and the
            // first visible column is the pre-roll cell's last pixel -- a
            // single wrong pixel down the left edge of every line, which looks
            // like noise rather than like an off-by-one.
            if (hcount == hstart - cell_len - 10'd1) begin
                run   <= 1'b1;
                cpos  <= 5'd0;
                faddr <= 9'd0;
            end else if (hcount == hend) begin
                run  <= 1'b0;
            end else if (run) begin
                cpos <= cell_end ? 5'd0 : cpos + 5'd1;
            end

            if (run) begin
                if (cpos == 5'd1) nxt_data  <= lb_byte;
                if (cpos == 5'd2) nxt_attr  <= lb_byte;
                if (cpos == 5'd3) nxt_glyph <= cg_data;
                if (cell_end) begin
                    cur_data  <= nxt_data;
                    cur_idx   <= faddr[4:0];
                    cur_attr  <= nxt_attr;
                    cur_glyph <= nxt_glyph;
                    faddr     <= faddr + (att ? 9'd2 : 9'd1);
                end
            end
        end
    end

    // -----------------------------------------------------------------------
    // Character generator
    //
    // The image is the MC6847's 5x7 font in an 8x12 cell, shared with the menu
    // overlay -- NOT the GIME's own 8x8 font, which is not available on this
    // machine and would cost a second 2 KB ROM to carry.  The visible
    // difference is that CoCo 3 text is a little lighter than a real machine's;
    // the glyph set is the same.
    //
    // Index is {half, code[5:0], row[3:0]}, where half 1 holds the lowercase
    // glyphs.  A GIME text code is 7-bit ASCII and the two halves line up with
    // it exactly:
    //
    //     $00-$1F and $40-$5F -> half 0, codes $00-$1F   @ A..Z [ \ ] ^ _
    //     $20-$3F             -> half 0, codes $20-$3F   space ! " # .. ?
    //     $60-$7F             -> half 1, codes $20-$3F   ` a..z { | } ~
    //
    // so the whole mapping is "half = (code[6:5] == 11)".
    //
    // In COCO mode the row index is used directly: the glyph sits on rows 2-8
    // of the twelve, which centres it.  In GIME text a row is one to twelve
    // scanlines and the same +2 puts the glyph at the top of the cell with a
    // descender gap below it.
    wire [3:0] cg_row = m_text ? (row_line_d + 4'd2) : row_line_d;

    // Half 1 is indexed by code $00-$1F, NOT $20-$3F: gen_charrom.py puts
    // the lowercase set in glyphs 64-95 and leaves 96-127 blank.
    //
    // COCO mode is the MC6847T1's, as the real GIME's is: with GM0 set
    // ($FF22 bit 4, POKE 65314,16) codes $00-$1F are TRUE LOWERCASE, and
    // GM1 inverts every character (see "COCO mode colour").  With GM0 clear
    // they are the ordinary uppercase @ A..Z, so Color BASIC's screen looks
    // as it always did.  Bit 7 is semigraphics either way.
    wire       cg_lc   = m_alpha && gm[0] && (nxt_data[7:5] == 3'b000);
    wire       cg_half = (m_text && (nxt_data[6:5] == 2'b11)) || cg_lc;
    wire [5:0] cg_code = cg_half ? {1'b0, nxt_data[4:0]} : nxt_data[5:0];

    assign cg_addr = {cg_half, cg_code, cg_row};

    // -----------------------------------------------------------------------
    // Pixel selection
    // -----------------------------------------------------------------------
    reg [2:0] sub;             // pixel within the byte, 0..7
    always @(*) begin
        case (hshift)
            3'd0:    sub = cpos[2:0];
            3'd1:    sub = cpos[3:1];
            3'd2:    sub = cpos[4:2];
            3'd3:    sub = {1'b0, cpos[4:3]};
            default: sub = {2'b00, cpos[4]};
        endcase
    end

    wire       bit1 = cur_data[3'd7 - sub];
    reg  [1:0] bit2;
    always @(*) begin
        case (sub[1:0])
            2'd0:    bit2 = cur_data[7:6];
            2'd1:    bit2 = cur_data[5:4];
            2'd2:    bit2 = cur_data[3:2];
            default: bit2 = cur_data[1:0];
        endcase
    end
    wire [3:0] bit4 = sub[0] ? cur_data[3:0] : cur_data[7:4];

    // --- blink, for the text attribute --------------------------------------
    reg [22:0] blink_cnt;
    reg        blink_ph;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            blink_cnt <= 23'd0;
            blink_ph  <= 1'b0;
        end else if (blink_cnt >= 23'd6_750_000) begin   // 4 Hz phase, 2 Hz blink
            blink_cnt <= 23'd0;
            blink_ph  <= ~blink_ph;
        end else begin
            blink_cnt <= blink_cnt + 23'd1;
        end
    end

    // --- GIME text ----------------------------------------------------------
    // Attribute byte: blink(7) underline(6) background(5:3) foreground(2:0),
    // the foreground taken from palette 8-15 and the background from 0-7.
    wire glyph_px = cur_glyph[3'd7 - sub];
    wire underln  = att && cur_attr[6] && (row_line_d == lines - 4'd1);
    wire blink_of = att && cur_attr[7] && blink_ph;
    wire text_on  = (glyph_px || underln) && !blink_of;

    // --- the palette index --------------------------------------------------
    reg [3:0] coco_idx;         // COCO mode's slot, worked out further down
    reg [3:0] pidx;
    always @(*) begin
        if (coco_mode)
            pidx = coco_idx;
        else if (m_text)
            pidx = att ? (text_on ? {1'b1, cur_attr[2:0]} : {1'b0, cur_attr[5:3]})
                       : (text_on ? 4'd1 : 4'd0);
        else case (ppbl)
            3'd3:    pidx = {3'b000, bit1};
            3'd2:    pidx = {2'b00, bit2};
            default: pidx = bit4;
        endcase
    end
    assign pal_index = pidx;

    // A 6-bit GIME colour means two different things: on an RGB monitor it
    // is two bits each of red, green and blue, and on a composite monitor or
    // TV it is an intensity and a hue.  Software was written for one or the
    // other -- most games for composite -- so SETTINGS > MONITOR picks which
    // reading the picture gets.  Both come out of one 128-entry table in a
    // block RAM, worked out from voltages measured on a real GIME
    // (tools/gen_palette.py), and it costs no logic at all.
    reg [23:0] pal_rom [0:127];
    initial $readmemh("palette.hex", pal_rom);

    // -----------------------------------------------------------------------
    // COCO mode colour
    // -----------------------------------------------------------------------
    // --- the colour set, captured in real time ------------------------------
    // A CoCo draws a line as the CPU runs, so a colour-set write lands on the
    // screen where the beam is at that moment.  Dragonfire builds its title
    // screen out of that: a 57-cycle loop -- one line -- flips CSS at the same
    // two points on every line.  HDMI cannot follow the beam, because each
    // line is sent twice, each copy in half the time.  So CSS is SAMPLED on
    // the CPU's own clock, once per E cycle -- one byte of a 32-byte row --
    // across the line, and the line is drawn from those samples one line
    // later, when the fetch made during this one is shown.  That is also why
    // FS below is one line early.
    //
    // CSS_CYC0 is the CoCo 2 core's, calibrated there against a photograph of
    // a real CoCo 2 (see its mc6847.v): byte 0 is sampled 14 E cycles after
    // the line starts.
    localparam [5:0] CSS_CYC0 = 6'd14;

    reg [31:0] css_sr;      // this line's samples, byte 0 in the top bit
    reg [31:0] css_line;    // the previous line's, being drawn

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            css_sr   <= 32'd0;
            css_line <= 32'd0;
        end else begin
            if (e_falling && line_cyc >= CSS_CYC0 && line_cyc < CSS_CYC0 + 6'd32)
                css_sr <= {css_sr[30:0], css};
            if (gline_end)
                css_line <= css_sr;
        end
    end

    // 16-byte modes take a byte per two samples; take the first.
    wire [4:0] css_idx = (bpr == 8'd16) ? {cur_idx[3:0], 1'b0} : cur_idx;
    wire       css_b   = css_line[5'd31 - css_idx];
    // The left border takes byte 0's sample and the right border byte 31's,
    // the nearest the capture has to when the beam is really there.
    wire       css_bdr = hcount[9] ? css_line[0] : css_line[31];

    // --- text and semigraphics ----------------------------------------------
    // Alphanumerics: the colour-set colour against BLACK, not a dark shade.
    // Color BASIC fills the screen with $60 -- a space with the inverse bit
    // set -- so normal text is black glyphs on a green field, which is the
    // familiar boot screen.
    wire       sg_mode = cur_data[7];
    // The T1's inverse rule: with lowercase on, $00-$1F draw like $40-$5F
    // (dark on the colour, as Color BASIC's own text does), and GM1 flips all.
    wire       inv     = (gm[0] ? (cur_data[6] || !cur_data[5]) : cur_data[6])
                       ^ gm[1];
    wire [2:0] sg_col  = cur_data[6:4];
    wire [1:0] sg_idx  = {(row_line_d >= 4'd6), sub[2]};
    wire       sg_on   = cur_data[2'd3 - sg_idx];
    wire       alpha_on = cur_glyph[3'd7 - sub] ^ inv;

    // --- NTSC artifact colour ------------------------------------------------
    // RG6 -- PMODE 4, 256x192 -- in the white colour set is a black-and-white
    // picture, and a composite monitor decodes adjacent pixels of it as
    // colour.  Games are drawn for that, so ARTIFACT COLOR decodes it the way
    // the CoCo 2 core does (its mc6847.v has the derivation): a five-pixel
    // window, luma 1-2-1 over the centre three and chroma 1-2-2-2-1 with
    // signs keyed to the pixel's own parity -- the subcarrier reference is
    // fixed by burst, it does not move with the window.  The two phases are
    // the two a real machine could come up in.
    //
    // The two pixels to the right come from the next byte for the last two
    // pixels of each one, and the cell machine already has it: nxt_data is
    // loaded two clocks into a cell and the last pixels are drawn at the end.
    // After the row's last byte it holds whatever lies past the row, so
    // there the right border stands in: buff in the white set, all luma.
    // Outside the picture the two pixels to the left hold the left border.
    wire art_mode = ag && (gm == 3'b111) && css_b && (artifact != 2'b00);

    reg  mono_d1, mono_d2;     // the two pixels to the LEFT
    always @(posedge clk) begin
        if (!active)       begin mono_d1 <= css_line[31]; mono_d2 <= css_line[31]; end
        else if (cpos[0])  begin mono_d2 <= mono_d1; mono_d1 <= bit1; end
    end

    wire [7:0]  nxt_px = (cur_idx == bpr[4:0] - 5'd1) ? {8{css_line[0]}} : nxt_data;
    wire [15:0] fwd  = {cur_data, nxt_px};
    wire [3:0]  fi   = {1'b0, sub};
    wire        m_p1 = fwd[4'd14 - fi];        // one pixel right
    wire        m_p2 = fwd[4'd13 - fi];        // two pixels right

    wire [2:0] lum = {2'b00, mono_d1} + {1'b0, bit1, 1'b0} + {2'b00, m_p1};
    reg  [7:0] y8;
    always @(*) begin
        case (lum)
            3'd0:    y8 = 8'd0;
            3'd1:    y8 = 8'd64;
            3'd2:    y8 = 8'd128;
            3'd3:    y8 = 8'd191;
            default: y8 = 8'd255;
        endcase
    end

    wire [3:0] c_pos = {3'b000, mono_d2} + {2'b00, bit1, 1'b0} + {3'b000, m_p2};
    wire [3:0] c_neg = {2'b00, mono_d1, 1'b0} + {2'b00, m_p1, 1'b0};
    wire signed [4:0] t = $signed({1'b0, c_pos}) - $signed({1'b0, c_neg});
    wire        flip = sub[0] ^ (artifact == 2'b01);
    wire signed [4:0] a = flip ? -t : t;

    // A fully alternating field lands on the azure #0080FF and orange
    // #FF8000 a television really decodes: R = Y - 32a, B = Y + 32a.
    wire signed [10:0] y_s = $signed({3'b000, y8});
    wire signed [10:0] a_s = $signed({a[4], a, 5'd0});
    wire signed [10:0] r_s = y_s - a_s;
    wire signed [10:0] b_s = y_s + a_s;

    function [7:0] clamp8;
        input signed [10:0] v;
        begin
            clamp8 = (v < 11'sd0)   ? 8'd0
                   : (v > 11'sd255) ? 8'd255
                   :                  v[7:0];
        end
    endfunction

    wire [23:0] art_pix = {clamp8(r_s), y8, clamp8(b_s)};

    // The palette slot for a COCO-mode pixel (see the header: XRoar's).
    // Outside the picture it is the border: in graphics the colour set's
    // foreground slot, 9 or 11, as XRoar has it; in text the border is black
    // and takes no slot (coco_bdr_blk).
    always @(*) begin
        if (!active)       coco_idx = {2'b10, css_bdr, 1'b1};
        else if (m_alpha) begin
            if (sg_mode)   coco_idx = sg_on ? {1'b0, sg_col} : 4'd8;
            else           coco_idx = {2'b11, css_b, alpha_on};
        end else if (gm[0])
            // 1 bpp: the colour set's background or foreground
                           coco_idx = {2'b10, css_b, bit1};
        else
            // 2 bpp: four colours from the set, slot {CSS, pair}
                           coco_idx = {1'b0, css_b, bit2};
    end
    wire coco_bdr_blk = coco_mode && !active && !ag;

    // --- the ROM's own palette, drawn as the CoCo 2 core always drew it -------
    // The boot ROM fills the sixteen slots from one of two tables (composite
    // at $E654, RGB at $E664; they differ only in slots 1-3 and 5-6).  Through
    // the measured GIME colours those come out darker than a CoCo 2's 6847 --
    // the boot screen's green is #428C00 against #07FF00 -- and every CoCo 2
    // program, which never touches the palette, went dim with them.  So a
    // slot that still holds the ROM's value for it is drawn in the 6847's own
    // colour, as before 2026-11-15; a value a program has put there (Mind
    // Roll's blues, say) is looked up like any GIME colour.
    function [5:0] rom_cmp;
        input [3:0] i;
        case (i)
            4'd0: rom_cmp = 6'h12; 4'd1: rom_cmp = 6'h24; 4'd2: rom_cmp = 6'h0B;
            4'd3: rom_cmp = 6'h07; 4'd4: rom_cmp = 6'h3F; 4'd5: rom_cmp = 6'h1F;
            4'd6: rom_cmp = 6'h09; 4'd7: rom_cmp = 6'h26;
            4'd9, 4'd13: rom_cmp = 6'h12;  4'd11: rom_cmp = 6'h3F;
            4'd15: rom_cmp = 6'h26;
            default: rom_cmp = 6'h00;   // 8, 10, 12, 14: black
        endcase
    endfunction
    function [5:0] rom_rgb;
        input [3:0] i;
        case (i)
            4'd1: rom_rgb = 6'h36; 4'd2: rom_rgb = 6'h09; 4'd3: rom_rgb = 6'h24;
            4'd5: rom_rgb = 6'h1B; 4'd6: rom_rgb = 6'h2D;
            default: rom_rgb = rom_cmp(i);
        endcase
    endfunction
    function [23:0] slot_6847;
        input [3:0] i;
        case (i)
            4'd0, 4'd9, 4'd13: slot_6847 = C_GREEN;
            4'd1:  slot_6847 = C_YELLOW;   4'd2: slot_6847 = C_BLUE;
            4'd3:  slot_6847 = C_RED;      4'd5: slot_6847 = C_CYAN;
            4'd4, 4'd11: slot_6847 = C_BUFF;
            4'd6:  slot_6847 = C_MAGENTA;
            4'd7, 4'd15: slot_6847 = C_ORANGE;
            default: slot_6847 = C_BLACK;
        endcase
    endfunction
    wire coco_rom_col = coco_mode && !coco_bdr_blk
                     && ((pal_colour == rom_cmp(coco_idx)) || (pal_colour == rom_rgb(coco_idx)));

    // -----------------------------------------------------------------------
    // Output
    //
    // Three registers deep: the menu overlay is three stages deep, and
    // coco3_top delays de, the syncs and the HDMI raster position by the same
    // three.  The palette table's registered read is the first of them, so a
    // GIME colour is looked up in stage 1 and chosen in stage 2.
    // -----------------------------------------------------------------------
    wire [5:0] gcol = (active || coco_mode) ? (coco_bdr_blk ? 6'd0 : pal_colour)
                                            : brdr;

    reg [23:0] pal_q, art_q, fix_q, px_prev, rgb_d2;
    reg        de1, art1, fix1, blend;
    always @(posedge clk) pal_q <= pal_rom[{cmp, gcol}];
    // stage 1: the palette's colour, the 6847's for a slot the ROM set, or
    // the artifact decode beside them
    wire [23:0] px1 = !de1 ? 24'd0 : art1 ? art_q : fix1 ? fix_q : pal_q;

    // COCO graphics are smoothed the way a television's luma bandwidth does
    // it: each HDMI pixel averaged with the one before, so the doubled
    // A A B B becomes A A (A+B)/2 B -- a ramp across every pixel boundary
    // instead of a hard step.  Graphics only; text needs every edge it has.
    wire [8:0] sm_r = {1'b0, px1[23:16]} + {1'b0, px_prev[23:16]};
    wire [8:0] sm_g = {1'b0, px1[15:8]}  + {1'b0, px_prev[15:8]};
    wire [8:0] sm_b = {1'b0, px1[7:0]}   + {1'b0, px_prev[7:0]};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            de1     <= 1'b0;
            art1    <= 1'b0;
            art_q   <= 24'd0;
            fix_q   <= 24'd0;
            fix1    <= 1'b0;
            blend   <= 1'b0;
            px_prev <= 24'd0;
            rgb_d2  <= 24'd0;
            rgb     <= 24'd0;
        end else begin
            de1     <= de;
            art1    <= coco_mode && active && m_alpha == 1'b0 && gm[0] && art_mode;
            art_q   <= art_pix;
            fix_q   <= slot_6847(coco_idx);
            fix1    <= coco_rom_col;
            blend   <= coco_mode && ag;
            px_prev <= px1;
            rgb_d2  <= blend ? {sm_r[8:1], sm_g[8:1], sm_b[8:1]} : px1;
            rgb     <= rgb_d2;
        end
    end

    // -----------------------------------------------------------------------
    // Sync strobes and the GIME's border interrupts
    //
    // Timed as the MC6847 does it, because a cartridge that paints with its
    // CPU loop synchronises to these edges and nothing else (the CoCo 2
    // core's mc6847.v has the measurements):
    //
    //   HS  falls as a line begins -- the first HDMI line of its pair -- and
    //       is low for 121 clocks: four E cycles, plus the clock the SAM's
    //       line lock spends first.  Dragonfire SYNCs on the RISING edge.
    //   FS  falls as the line after the last picture line begins, 32 lines
    //       low.  One line early, for the reason given at the CSS capture.
    //
    // HBORD and VBORD are levels, not pulses: gime_regs latches the rising
    // edge of each source itself.  HBORD is gated on the even HDMI line of the
    // pair so it fires once per GIME line and not twice.
    // -----------------------------------------------------------------------
    assign hs_n = !((hcount < 10'd121) && !vcount[0]);

    wire [8:0] fs_beg = vtop + vres - 9'd1;
    assign fs_n = !((gline >= fs_beg) && (gline < fs_beg + 9'd32));

    assign int_hbord = (hcount >= hend) && in_v && !vcount[0];
    assign int_vbord = !in_v;

endmodule

`default_nettype wire
