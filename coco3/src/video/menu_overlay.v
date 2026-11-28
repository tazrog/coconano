// ---------------------------------------------------------------------------
// menu_overlay.v -- the menu, rendered straight into the HDMI pixel stream
//
// Composited over the finished picture rather than fed through the VDG, so it
// looks the same whatever mode the CoCo is in and cannot be disturbed by it.
//
// 60 x 21 cells of 8x16 pixels in a 480x336 panel, centred.  Three pipeline
// stages deep, matching the VDG's own latency so the composite mux lines up
// pixel for pixel.
//
// Row text is assembled as whole 24-character strings selected by row, and one
// character is then extracted by column.  Written as a per-column case
// statement instead -- which is what this used to be -- every new label costs
// another thirty lines, and the labels are now the bulk of the menu.
// ---------------------------------------------------------------------------

`default_nettype none

module menu_overlay (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [9:0]  hcount,
    input  wire [9:0]  vcount,
    input  wire [9:0]  v_active,     // 480 or 576, so the panel stays centred

    input  wire        active,       // menu_open
    input  wire [2:0]  level,
    input  wire [7:0]  sel,
    input  wire [7:0]  folder_base,
    input  wire [7:0]  folder_files,
    input  wire [7:0]  first_file,
    input  wire [7:0]  total_rows,

    input  wire [15:0] settings,
    // Which catalogue entries are folders, and how far into one the list is.
    input  wire [127:0] dir_bits,
    input  wire [1:0]  fold_cat,
    input  wire [1:0]  fold_depth,
    // drv_idxs / tape_idx really name what is loaded.  After a folder
    // change either can be outside the list, and its old index then names
    // something else.
    input  wire [3:0]  drv_listed,
    input  wire        tape_listed,
    // ROM sets: the entry of the one in use (rs_seen), or STANDARD (rs_std)
    input  wire [6:0]  rs_idx,
    input  wire        rs_seen,
    input  wire        rs_std,
    // The rename editor: open, characters typed, the eight CoCo matrix
    // positions, which entry, and how the last rename went.
    input  wire        ren_edit,
    input  wire [3:0]  ren_pos,
    input  wire [47:0] ren_keys,
    input  wire [6:0]  ren_idx,
    input  wire        ren_fail,
    input  wire        ren_why,        // with ren_fail: 0 name in use, 1 not found
    input  wire [3:0]  drv_have,        // which of the four drives hold a disk
    input  wire [27:0] drv_idxs,        // entry in each drive, drive 3 first
    input  wire [1:0]  act_drive,       // drive the DISKS rows act on
    input  wire [1:0]  mk_stat,         // 0 idle 1 running 2 made it 3 could not
    input  wire [7:0]  new_num,         // the NEWnn a new disk will get, BCD
    input  wire [2:0]  msg,
    // Nothing has been loaded into the BASIC window, so the CPU is held in
    // reset and this overlay is the whole screen.  It takes over the message
    // row for as long as that lasts.
    input  wire        no_basic,
    input  wire        tape_mounted,
    input  wire [6:0]  tape_idx,       // catalogue entry on the deck
    input  wire        tape_home,      // ... and it is wound to its beginning
    input  wire        tape_atend,     // ... or on past its last recording
    input  wire        cfg_present, cfg_valid,

    // The print viewer (not in the 6309 edition, which has no printer): a
    // page of a print file in names[1536-2047], drawn from byte view_start,
    // one line to a row.  view_end is where the last row stopped, for the
    // menu's DOWN.
    input  wire        view_on,
    input  wire        view_ready,
    input  wire [8:0]  view_start,
    input  wire [9:0]  view_len,
    output reg  [9:0]  view_end,

    output wire [10:0] name_addr,
    input  wire [7:0]  name_char,    // valid 1 clock after name_addr

    // shared character generator
    output wire [10:0] cg_addr,
    input  wire [7:0]  cg_data,      // valid 1 clock after cg_addr

    output reg         ovl_on,
    output reg  [23:0] ovl_rgb
);

    localparam L_ROOT=3'd0, L_CART=3'd1, L_DISK=3'd2,
               L_TAPE=3'd3, L_ROM =3'd4, L_SET =3'd5, L_PRN=3'd6;

    // --- panel geometry ------------------------------------------------------
    // The panel is the whole active raster, so the menu is the screen rather
    // than a box floating in the CoCo's border colour.  H_ACTIVE is 720 in both
    // standards -- video_timing uses the same constant for 480p and 576p, and
    // only the vertical total differs -- so the aspect the viewer sees comes
    // from the AVI InfoFrame's 4:3 or 16:9 flag stretching that raster, not from
    // anything here.  Filling it is therefore correct for both: in 4:3 the
    // menu fills a 4:3 screen, in 16:9 a 16:9 one, with the same pixels.
    localparam H_ACT = 10'd720;

    // The 60 x 21 text grid at 8 x 16 -- unchanged, and centred in the panel.
    // 60 columns will not divide 720 into whole 8-pixel cells (it wants 12), so
    // stretching the text to the edges would mean scaling glyphs by 1.5 and
    // 21 rows of 24 would overflow 480 anyway.  The grid keeps its size and the
    // panel grows around it.
    localparam PX0 = 10'd120;
    localparam PW  = 10'd480, PH = 10'd336;
    localparam VIS_ROWS = 16;

    wire [9:0] PY0 = (v_active - PH) >> 1;

    localparam ROW_TITLE = 5'd0;
    localparam ROW_FIRST = 5'd2;         // entries occupy rows 2..17
    localparam ROW_STAT  = 5'd18;
    localparam ROW_MSG   = 5'd19;
    localparam ROW_HELP  = 5'd20;

    // text columns
    localparam C_CUR = 6'd2;             // cursor
    localparam C_LBL = 6'd4;             // 24-character label field
    localparam C_VAL = 6'd32;            // 16-character value field

    // --- palette -------------------------------------------------------------
    localparam [23:0] K_PANEL  = 24'h141A24;
    localparam [23:0] K_EDGE   = 24'h2D7DD2;
    localparam [23:0] K_TITLE  = 24'h2D7DD2;
    localparam [23:0] K_TITLEF = 24'hFFFFFF;
    localparam [23:0] K_TEXT   = 24'hC8D2DC;
    localparam [23:0] K_DIM    = 24'h6B7684;
    localparam [23:0] K_SELBG  = 24'h2D7DD2;
    localparam [23:0] K_SELF   = 24'hFFFFFF;
    localparam [23:0] K_WARN   = 24'hE8A33D;
    localparam [23:0] K_OK     = 24'h5FD08A;

    // --- stage 0: where are we ----------------------------------------------
    // in_panel is the whole screen; in_text is the character grid inside it.
    // Everything that reads trow or tcol has to be gated on in_text, because
    // px and py underflow outside the grid and would otherwise paint the title
    // bar's and the selection's colours in stripes across the full width.
    wire in_panel = (hcount < H_ACT) && (vcount < v_active);
    wire on_edge  = in_panel && ((hcount < 10'd2) || (hcount >= H_ACT - 10'd2)
                              || (vcount < 10'd2) || (vcount >= v_active - 10'd2));
    wire in_text  = (hcount >= PX0) && (hcount < PX0 + PW)
                 && (vcount >= PY0) && (vcount < PY0 + PH);

    wire [9:0] px = hcount - PX0;
    wire [9:0] py = vcount - PY0;
    wire [5:0] tcol = px[9:3];           // 0..59
    wire [4:0] trow = py[8:4];           // 0..20
    wire [2:0] gcol = px[2:0];
    wire [3:0] gsub = py[3:0];
    wire       grow_ok = (gsub >= 4'd2) && (gsub < 4'd14);
    wire [3:0] grow = gsub - 4'd2;       // 0..11 into the character generator

    // scroll so the selection is always on screen
    wire [7:0] win = (sel >= VIS_ROWS) ? (sel - (VIS_ROWS - 1)) : 8'd0;

    wire in_list  = (trow >= ROW_FIRST) && (trow < ROW_FIRST + VIS_ROWS);
    wire [7:0] entry = win + {3'd0, (trow - ROW_FIRST)};
    // The viewer takes the list's rows over: no labels, cursor or tree.
    wire entry_ok = in_list && (entry < total_rows) && !view_on;
    wire is_sel   = entry_ok && (entry == sel);

    // A file row draws its name out of the catalogue RAM; everything else
    // draws a fixed label.
    wire on_file_row = entry_ok && (level != L_ROOT) && (level != L_SET)
                    && (entry >= first_file) && (folder_files != 8'd0);
    wire [7:0] file_ix = folder_base + (entry - first_file);

    wire in_lbl  = (tcol >= C_LBL) && (tcol < C_LBL + 6'd24);
    wire in_val  = (tcol >= C_VAL) && (tcol < C_VAL + 6'd16);
    wire [4:0] lcol = tcol - C_LBL;
    wire [3:0] vcol = tcol - C_VAL;

    // --- the file list as a tree (2026-10-01) --------------------------------
    // Every file menu draws its files as a directory tree under a dotted line:
    //
    //     < UP
    //     ..................................
    //     |  |- GAMES   >
    //     |  |- PACMAN  *
    //     |  `- ZAXXON
    //
    // One branch per file, the last one closing the tree, and inside a
    // subfolder one guide line per level above it, with the names indented
    // two columns a level.  All of it is drawn as pixels, not characters: the
    // character generator is the MC6847's, which has no box-drawing glyphs.
    //
    //   d       folder depth, 0 at the top of a category
    //   tr_col  the column the branch hangs from: 4, 6, 8
    //   n_col   where the name starts, two to the right of it
    // (Declared before tr_d, which uses it.)  Inside a subfolder of the category this list belongs to: row 0 reads
    // "< UP" and the title bar names the folders open.
    wire fold_in  = ((level == L_CART) || (level == L_DISK) || (level == L_TAPE))
                 && (fold_depth != 2'd0) && (fold_cat == (level[1:0] - 2'd1));
    wire [1:0] tr_d   = fold_in ? fold_depth : 2'd0;
    wire [5:0] tr_col = 6'd4 + {3'd0, tr_d, 1'b0};
    wire [5:0] n_col  = tr_col + 6'd2;
    wire in_name = (tcol >= n_col) && (tcol < n_col + 6'd8);
    wire [5:0] nofs  = tcol - n_col;
    wire [2:0] ncol  = nofs[2:0];

    // The tape on the deck gets a star in front of its name in TAPES.
    wire tape_star = on_file_row && (level == L_TAPE) && tape_mounted
                  && tape_listed && (file_ix[6:0] == tape_idx);
    // A tape that is not at its beginning says so instead: "<<<" after the
    // name, where the star would be "*" before it -- or ">>>" once it is at
    // the end of its last recording.  Three of one character, so no string
    // to mux; '<' and '>' differ only in bit 1.
    wire tape_rew_cols = tape_star && !tape_home
                      && (tcol > n_col + 6'd8) && (tcol < n_col + 6'd12);

    // A folder row ends its label with ">", as the root's category rows do.
    wire row_dir  = on_file_row && dir_bits[file_ix[6:0]];
    // Title bar, after the category: col 19 ">", 21-28 the first folder's
    // name, col 30 ">", 32-39 the second's.  The names are kept by sd_store
    // in the name RAM after the catalogue, entries 128 and 129.
    wire path1 = fold_in && (trow == ROW_TITLE) && (tcol >= 6'd21) && (tcol < 6'd29);
    wire path2 = fold_in && fold_depth[1] && (trow == ROW_TITLE)
              && (tcol >= 6'd32) && (tcol < 6'd40);
    wire [5:0] pcol = tcol - (path2 ? 6'd32 : 6'd21);

    // In DISKS, stars after a disk's name say which drive holds it: one for
    // drive 0 up to four for drive 3.  An image in more than one drive shows
    // the lowest.
    wire [3:0] drv_hit;
    genvar gd;
    generate for (gd = 0; gd < 4; gd = gd + 1) begin : g_drv_hit
        assign drv_hit[gd] = drv_have[gd] && drv_listed[gd]
                          && (file_ix[6:0] == drv_idxs[gd*7 +: 7]);
    end endgenerate
    wire [2:0] drv_stars = drv_hit[0] ? 3'd1 : drv_hit[1] ? 3'd2
                         : drv_hit[2] ? 3'd3 : drv_hit[3] ? 3'd4 : 3'd0;
    wire [5:0] c_star = n_col + 6'd9;   // one space after the 8-char name
    wire drv_star = on_file_row && (level == L_DISK)
                 && (tcol >= c_star) && (tcol < c_star + {3'd0, drv_stars});

    // The tree's lines.  A branch is a vertical through the middle of the
    // tr_col cell -- the full row, or down to the middle on the last file --
    // and a horizontal at the middle scanline from there to the name.  The
    // dotted line runs along the top scanline of the first file row, so it
    // takes no row of the list.  In the white of the selection bar on the
    // selected row, dim everywhere else.
    wire file_lvl = (level == L_CART) || (level == L_DISK) || (level == L_TAPE)
                 || (level == L_ROM) || (level == L_PRN);
    wire tr_last  = (entry == total_rows - 8'd1);
    wire tr_here  = (tcol == tr_col);
    wire tr_next  = (tcol == tr_col + 6'd1);
    wire tr_vert  = tr_here && (gcol == 3'd3) && (!tr_last || (gsub <= 4'd7));
    wire tr_horz  = (gsub == 4'd7) && ((tr_here && (gcol >= 3'd3)) || (tr_next && (gcol <= 3'd5)));
    wire tr_guide = (gcol == 3'd3) && (((tr_d != 2'd0) && (tcol == 6'd4))
                                    || (tr_d[1] && (tcol == 6'd6)));
    wire tr_sep   = entry_ok && file_lvl && (entry == first_file) && (gsub == 4'd0)
                 && (tcol >= 6'd4) && (tcol < 6'd58) && (px[1:0] == 2'b00);
    wire tr_line  = (on_file_row && (tr_vert || tr_horz || tr_guide)) || tr_sep;

    // The editor, on the message row:
    //   cols 2-8 "RENAME ", 9-16 the current name, 17-20 " TO ", 21-28 the new
    wire ren_row = ren_edit && (trow == ROW_MSG);
    wire ren_old = ren_row && (tcol >= 6'd9)  && (tcol < 6'd17);
    wire ren_new = ren_row && (tcol >= 6'd21) && (tcol < 6'd29);
    wire ren_cur = ren_row && (ren_pos != 4'd8) && (tcol == 6'd21 + {2'd0, ren_pos});

    // A matrix position as the character it stands for: 1-26 A-Z, 32-41 0-9,
    // and 0 -- not typed yet -- as a dot.
    function [7:0] ren_glyph;
        input [47:0] k;
        input [2:0]  i;
        reg   [5:0]  c;
        begin
            case (i)
                3'd0: c = k[5:0];   3'd1: c = k[11:6];
                3'd2: c = k[17:12]; 3'd3: c = k[23:18];
                3'd4: c = k[29:24]; 3'd5: c = k[35:30];
                3'd6: c = k[41:36]; default: c = k[47:42];
            endcase
            ren_glyph = (c == 6'd0)  ? 8'h2E :
                        (c <= 6'd26) ? (8'h40 + {2'd0, c})
                                     : (8'h10 + {2'd0, c});
        end
    endfunction
    localparam [8*7-1:0] RENLBL = "RENAME ";
    localparam [8*4-1:0] RENTO  = " TO ";

    // The DRIVE row: the name of the disk in the drive it points at, from
    // that drive's slot, so it is right whichever folder is open.
    wire drv_name = entry_ok && (level == L_DISK) && (entry == 8'd1)
                 && drv_have[act_drive]
                 && (tcol >= C_VAL + 6'd4) && (tcol < C_VAL + 6'd12);

    // The ROM list's row 1, STANDARD: its text is a name, kept by sd_store
    // in name slot 2, so the row costs no label literal.  A star in column 3
    // marks the set in use, there or on its folder's row.
    wire rs_row  = entry_ok && (level == L_ROM) && (entry == 8'd1);
    wire rs_name = rs_row && in_name;
    wire set_star = (rs_row && rs_std)
                 || (on_file_row && (level == L_ROM) && rs_seen && (file_ix[6:0] == rs_idx));

`ifndef NO_PRINTER
    // --- the print viewer ---------------------------------------------------
    // Rows 2-17, columns 2-57: 56 characters a row.  Each row starts where the
    // one above stopped -- just after a line feed, or 56 characters on -- so
    // the start of every row is worked out as the raster goes down the
    // panel: vrow is the row being drawn, and on its last scanline the first
    // line feed in it (or the end of the page's bytes) says where the next
    // one starts.  A carriage return, like every other control code, is a
    // blank, so CR LF and a bare LF both end a line.  (The CoCo 2 core's.)
    localparam [5:0] VC0 = 6'd2, VW = 6'd56;
    reg  [9:0] vrow, vnext;
    reg        veol, vfound;
    wire       in_vcols = (tcol >= VC0) && (tcol < VC0 + VW);
    wire [9:0] vaddr    = vrow + {4'd0, tcol - VC0};
    wire       vpast    = (vaddr >= view_len);
    wire       in_view  = view_on && view_ready && in_text && in_list && in_vcols;
`else
    wire       in_view  = 1'b0;
    wire [9:0] vaddr    = 10'd0;
    always @(posedge clk) view_end <= 10'd0;
`endif

    wire is_name = drv_name || ren_old || rs_name
                || (on_file_row && in_name)
                || path1 || path2;

    assign name_addr = in_view ? {2'b11, vaddr[8:0]}
                     : drv_name ? {1'b1, 4'd0, 1'b1, act_drive, vcol[2:0] - 3'd4}
                     : (path1 || path2) ? {1'b1, 4'd0, 2'b00, path2, pcol[2:0]}
                     : ren_old ? {1'b0, ren_idx, tcol[2:0] - 3'd1}
                     : rs_name ? {1'b1, 4'd0, 3'b010, ncol}
                     : {1'b0, file_ix[6:0], ncol};

    // --- text ----------------------------------------------------------------
    // 24-character label for the row being drawn
    reg [8*24-1:0] lbl;
    always @(*) begin
        lbl = "                        ";
        if (!entry_ok) ;
        else if (level == L_ROOT) begin
            case (entry)
                6'd0: lbl = "ROM                     ";
                6'd1: lbl = "CARTS                  >";
                6'd2: lbl = "DISKS                  >";
                6'd3: lbl = "TAPES                  >";
                6'd4: lbl = "ROM SETS / CUSTOM ROMS >";
                6'd5: lbl = "SETTINGS               >";
                6'd6: lbl = "RESET                   ";
                6'd7: lbl = "HARD RESET  (COLD START)";
                default: lbl = "EXIT                    ";
            endcase
        end else if (level == L_SET) begin
            case (entry)
                6'd0: lbl = "< BACK                  ";
                6'd1: lbl = "ARTIFACT COLOR          ";
                6'd2: lbl = "ASPECT RATIO            ";
                6'd3: lbl = "MONITOR                 ";
                6'd4: lbl = "VIDEO STANDARD          ";
                6'd5: lbl = "DISPLAY                 ";
                6'd6: lbl = "HDMI AUDIO              ";
                6'd7: lbl = "SPEED POKE              ";
                // row 8, the last, is the default: one less mux input
                default: lbl = "MEMORY                  ";
            endcase
        end else if (entry == 6'd0) begin
            lbl = "< BACK                  ";
        end else if ((level == L_DISK) && (entry == 6'd1)) begin
            lbl = "DRIVE                   ";
        end else if ((level == L_DISK) && (entry == 6'd2)) begin
            lbl = "EJECT DISK              ";
        end else if ((level == L_DISK) && (entry == 6'd3)) begin
            lbl = "NEW BLANK DISK          ";
        end else if (!on_file_row && !rs_row) begin
            lbl = "  (EMPTY)               ";
        end
        // Patched rather than a second literal: lbl is 192 bits wide, and a
        // whole extra input on that mux costs more than this part has spare.
        // "< BACK" becomes "< UP": label bytes 2..5, bits 175:144.
        if (entry_ok && (entry == 8'd0) && fold_in) begin
            lbl[175:168] = "U";
            lbl[167:160] = "P";
            lbl[159:152] = " ";
            lbl[151:144] = " ";
        end
        if (row_dir) lbl[7:0] = ">";
    end

    // 16-character value, on the settings rows and the two DISKS rows that act
    // on a particular drive.  The occupancy digits matter more than they look:
    // there is one sector map between four drives, so "which drives hold a
    // disk" is not visible anywhere else, and mounting into a drive RS-DOS is
    // not looking at is otherwise silent.
    reg [8*16-1:0] val;
    always @(*) begin
        val = "                ";
        if (entry_ok && (level == L_DISK) && (entry == 6'd1)) begin
            // A loaded drive shows its disk's name in columns 4-11 of the
            // field, painted from the name RAM (drv_name below).  One literal
            // and a patched digit rather than eight literals.
            val = drv_have[act_drive] ? "0               " : "0   (EMPTY)     ";
            val[127:120] = 8'h30 + {6'd0, act_drive};
        end else if (entry_ok && (level == L_DISK) && (entry == 6'd2)) begin
            // Which drives EJECT could act on, so an accidental eject of the
            // wrong one is at least visible beforehand.  Written as one
            // literal and then patched, rather than concatenated from pieces:
            // tools/check_states.py checks every string assigned to `val` is
            // exactly the field width, and a concatenation defeats that.
            val = "IN 0123 ....    ";
            if (drv_have[0]) val[63:56] = 8'h2A;   // '*'
            if (drv_have[1]) val[55:48] = 8'h2A;
            if (drv_have[2]) val[47:40] = 8'h2A;
            if (drv_have[3]) val[39:32] = 8'h2A;
        end else if (entry_ok && (level == L_DISK) && (entry == 6'd3)) begin
            // Creating a file is the one operation here that can fail for a
            // reason the card is not at fault for -- a fragmented volume with
            // no contiguous run long enough, or a directory with no usable
            // free slot -- so it says which.
            case (mk_stat)
                // The name it will get -- the first NEWnn the card does not
                // already have -- patched into the literal like EJECT's row.
                2'd0: begin
                    val = "NEW00 (ENTER)   ";
                    val[103:96] = {4'h3, new_num[7:4]};
                    val[95:88]  = {4'h3, new_num[3:0]};
                end
                2'd1: val = "WRITING...      ";
                2'd2: val = "MADE IT         ";
                2'd3: val = "NO ROOM ON CARD ";
            endcase
        end else if (entry_ok && (level == L_SET)) begin
            case (entry)
                6'd1: val = (settings[1:0] == 2'd0) ? "OFF             " :
                            (settings[1:0] == 2'd1) ? "PHASE A         " :
                                                      "PHASE B         ";
                // The aspect lives in the AVI InfoFrame, InfoFrames live in
                // data islands, and DVI sends no data islands -- so on a PC
                // MONITOR (DVI) no flag reaches the display at all.  There the
                // setting shapes the picture instead: 4:3 pillarboxes it
                // (mc6847's `narrow`) for a monitor that fills its 16:9 panel,
                // 16:9 fills the screen.  The suffix says which is in force.
                //
                // Two muxes over disjoint halves of the field, not one mux
                // with three inputs: 4 bits of select on the first four
                // characters and 12 on the rest is the same 128 2:1 muxes the
                // plain 4:3/16:9 choice already cost, where a third whole
                // literal would have doubled it.  Worth the care -- this
                // design lives at 92% of the CLS and a careless 128 LUTs
                // there is the difference between routing and not.
                6'd2: val = {settings[2]  ? "16:9" : "4:3 ",
                             settings[13] ? " ON MONITOR " : "            "};
                6'd3: val = settings[3] ? "COMPOSITE / TV  " : "RGB             ";
                6'd4: val = settings[4] ? "576P  PAL 50HZ  " : "480P  NTSC 60HZ ";
                6'd5: val = settings[13] ? "PC MONITOR (DVI)" : "HDMI TV         ";
                // One digit differs between the two pokes, so it is patched
                // rather than chosen from three whole literals: see the ASPECT
                // row for why that matters on this part.
                // Same split as ASPECT: a monitor gets no HDMI audio at all,
                // its sound is on the headphone jack.
                6'd6: val = {settings[6]  ? "OFF " : "ON  ",
                             settings[13] ? " (USE JACK) " : "            "};
                6'd7: val = {(settings[15:14] == 2'd0) ? "OFF      " : "POKE 6549",
                             (settings[15:14] == 2'd0) ? " " : settings[15] ? "7" : "5",
                             (settings[15:14] == 2'd0) ? "      " : ",0 X2 "};
                6'd8: val = settings[7] ? "2 MB            " : "512K            ";
                default: ;
            endcase
        end
    end

    // Build number, yymmdd.NNa, written by tools/version.py before each build
    // and drawn at the right-hand end of the title bar.  A constant, so it
    // costs a few LUTs of character ROM rather than another input on a mux.
    `include "version.vh"
    // yyyymmdd.NNb -- twelve characters since the beta numbering came in.
    // It is drawn right-aligned ending at column 57, so widening it moves
    // the left edge, not the right.
    localparam [8*12-1:0] VERSION_TEXT = `COCO3_VERSION;

    // title carries a breadcrumb, so you always know which folder you are in
    reg [8*24-1:0] title;
    always @(*) begin
        case (level)
`ifdef CPU6309
            // the 6309 edition says so
            L_CART: title = "COCO 3 6309 > CARTS     ";
            L_DISK: title = "COCO 3 6309 > DISKS     ";
            L_TAPE: title = "COCO 3 6309 > TAPES     ";
            L_ROM:  title = "COCO 3 6309 > ROM SETS  ";
            L_SET:  title = "COCO 3 6309 > SETTINGS  ";
            default: title = "COCO 3 6309             ";
`else
            L_CART: title = "COCO 3  >  CARTS        ";
            L_DISK: title = "COCO 3  >  DISKS        ";
            L_TAPE: title = "COCO 3  >  TAPES        ";
            L_ROM:  title = "COCO 3  >  ROM SETS     ";
            L_SET:  title = "COCO 3  >  SETTINGS     ";
            L_PRN:  title = "COCO 3  >  PRINTS       ";
            default: title = "COCO 3                  ";
`endif
        endcase
    end

    // Exactly 40 characters each, and it matters: a longer literal is
    // truncated from the TOP in Verilog, and the top byte is the FIRST
    // character.  All six of these were 41 long, so every notice had been
    // rendering from its second letter -- "ETTINGS SAVED TO COCO3.C".  Only
    // the first 24 reach the screen anyway; the guard below is tcol 2..25.
    // Slot 1 is the no-BASIC notice, which overrides whatever else is being
    // said.  A ninth message would need a fourth bit AND a ninth 320-bit mux
    // input.
    wire [2:0] msg_eff = no_basic ? 3'd1 : msg;

    reg [8*40-1:0] msgline;
    always @(*) begin
        case (msg_eff)
            3'd1: msgline = "THERE IS NO BASIC ROM -- CUSTOM ROM     ";
            // Three outcomes from two 2:1 choices over disjoint parts, not
            // three whole 320-bit literals -- see the ASPECT row in `val`.
            3'd2: msgline = {ren_fail ? "RENAME FAILED: " : "RENAMED        ",
                             !ren_fail ? "         " :
                             ren_why   ? "NOT FOUND" : "NAME USED",
                             "                "};
            // Names the drive it actually went into.  Patched rather than
            // selected from four literals: msgline is 320 bits wide, so a
            // 4-way mux on the whole thing is hundreds of LUTs and an 8-bit
            // adder on the one digit that changes is not.  "DIR 0" is valid
            // RS-DOS for drive 0 as well, so one wording covers all four.
            3'd3: begin
                msgline = "DISK MOUNTED ON DRIVE 0 -- TYPE DIR 0   ";
                msgline[143:136] = 8'h30 + {6'd0, act_drive};   // column 22
                msgline[31:24]   = 8'h30 + {6'd0, act_drive};   // column 36
            end
            // Nothing persisted without the file: sd_store could rewrite
            // COCO3.CFG's first sector in place but could not create it, so a
            // card without one silently dropped every save.  It creates the
            // file now, so the third message is no longer "NOT SAVED" -- it
            // says what is happening, because a creation takes a moment and
            // holds the CoCo in reset while it runs.
            3'd4: msgline = cfg_present
                          ? (cfg_valid ? "SETTINGS SAVED TO COCO3.CFG             "
                                       : "COCO3.CFG UNREADABLE - CHECK THE CARD   ")
                          :              "MAKING COCO3.CFG ON THE CARD            ";
            3'd5: msgline = "NOTHING IN THIS FOLDER                  ";
            3'd6: msgline = "TAPE READY -- NOW TYPE CLOAD            ";
            // Names the mode S2 just landed on, and says outright when it has
            // no sound.  Bit 13 is DVI, bit 4 is PAL.  Kept inside 24 columns,
            // which is all the message area shows.
            3'd7: msgline = settings[13]
                          ? (settings[4] ? "MONITOR 576P, AUDIO JACK                "
                                         : "MONITOR 480P, AUDIO JACK                ")
                          : (settings[4] ? "HDMI 576P                               "
                                         : "HDMI 480P                               ");
            default: msgline = "                                        ";
        endcase
    end

    // (no "R RENAME" where the menu has no rename: src/edition.v)
`ifdef NO_RENAME
    localparam [8*40-1:0] HELPLINE =
        "ENTER SELECT  ESC BACK                  ";
`else
    localparam [8*40-1:0] HELPLINE =
        "ENTER SELECT  ESC BACK  R RENAME        ";
`endif
    // In DISKS, the arrows: RIGHT puts the disk under the bar in a drive, or
    // moves it on to the next one (3 round to 0); LEFT takes it out.
`ifdef NO_RENAME
    localparam [8*40-1:0] HELPDISK =
        "RIGHT NEXT DRIVE  LEFT EJECT            ";
`else
    localparam [8*40-1:0] HELPDISK =
        "RIGHT NEXT DRIVE  LEFT EJECT  R RENAME  ";
`endif
    localparam [8*40-1:0] HELPREN =
        "TYPE A-Z 0-9   ENTER SAVE   ESC CANCEL  ";
    // In TAPES the two tape keys are what is worth knowing: F6 winds the tape
    // on the deck back to its start, F8 fast-forwards it past its last
    // recording, ready for the next CSAVE.  ENTER needs no saying there.
    localparam [8*40-1:0] HELPTAPE =
        "ESC BACK  F6 REWIND  F8 FAST FORWARD    ";

    // --- character for this cell --------------------------------------------
    reg [7:0] fixed_ascii;
    always @(*) begin
        fixed_ascii = " ";
        if (!in_text || !grow_ok) fixed_ascii = " ";
        else if (trow == ROW_TITLE) begin
            // the arrows between the category and the folders open
            if (fold_in && ((tcol == 6'd19) || (fold_depth[1] && (tcol == 6'd30))))
                fixed_ascii = ">";
            else if (tcol >= 6'd2 && tcol < 6'd26)
                fixed_ascii = title >> (8 * (6'd25 - tcol));
            else if (tcol >= 6'd46 && tcol < 6'd58)
                fixed_ascii = VERSION_TEXT >> (8 * (6'd57 - tcol));
        // ROW_STAT (18) is left blank.  Until 2026-10-01 it carried the
        // card and disk readings -- SD stage, error, CRC count, catalogue
        // size, DOS, the mounted image's name, mapped sectors -- which were
        // troubleshooting aids, not something a user reads.
        end else if (ren_row) begin
            if (tcol >= 6'd2 && tcol < 6'd9)
                fixed_ascii = RENLBL >> (8 * (6'd8 - tcol));
            else if (tcol >= 6'd17 && tcol < 6'd21)
                fixed_ascii = RENTO >> (8 * (6'd20 - tcol));
            else if (ren_new)
                fixed_ascii = ren_glyph(ren_keys, tcol[2:0] - 3'd5);
        end else if (trow == ROW_MSG) begin
            // With nothing to say, this row is blank.  (Until 2026-09-29
            // it could carry disk, tape and audio diagnostic pages, compiled
            // out with DIAGS; they are gone.)
            if (msg_eff != 3'd0) begin
                if (tcol >= 6'd2 && tcol < 6'd42)
                    fixed_ascii = msgline >> (8 * (6'd41 - tcol));
            end
        end else if (trow == ROW_HELP) begin
            if (tcol >= 6'd2 && tcol < 6'd42)
                fixed_ascii = (ren_edit ? HELPREN : (level == L_TAPE) ? HELPTAPE :
                               (level == L_DISK) ? HELPDISK : HELPLINE)
                              >> (8 * (6'd41 - tcol));
        end else if (entry_ok && (tcol == C_CUR)) begin
            fixed_ascii = is_sel ? ">" : " ";
        end else if (entry_ok && (tcol == 6'd3)) begin
            fixed_ascii = ((tape_star && tape_home) || set_star) ? "*" : " ";
        end else if (tape_rew_cols) begin
            fixed_ascii = tape_atend ? ">" : "<";
        end else if (entry_ok && in_val) begin
            fixed_ascii = val >> (8 * (4'd15 - vcol));
        end else if (drv_star) begin
            fixed_ascii = "*";
        end else if (entry_ok && in_lbl && !is_name) begin
            fixed_ascii = lbl >> (8 * (5'd23 - lcol));
        end
    end

    // --- colours -------------------------------------------------------------
    // Each cell carries a 4-bit PALETTE INDEX down the pipeline, not a 24-bit
    // colour, and the palette is looked up once, at the end.  Sixteen colours
    // then cost one 4-input LUT per output bit, and every choice below is a
    // 4-bit mux rather than a 24-bit one -- which is what made room for
    // colouring the menu by what each row does (2026-09-27) at 97% CLS.
    //
    // The categories take the CoCo's own VDG hues, so CARTS is orange, DISKS
    // cyan, TAPES yellow, SETTINGS magenta, the ROM rows buff.  The rows that
    // throw something away -- RESET, HARD RESET, EJECT DISK -- are red; NEW
    // BLANK DISK green; the way back and the folders a light blue; a setting's
    // value green beside its name.  File names stay the plain text colour, and
    // the selected row stays white on the blue bar whatever it is.
    localparam [3:0] P_PANEL = 4'd0,  P_BLUE  = 4'd1,  P_WHITE = 4'd2,  P_TEXT  = 4'd3,
                     P_DIM   = 4'd4,  P_AMBER = 4'd5,  P_GREEN = 4'd6,  P_CYAN  = 4'd7,
                     P_RED   = 4'd8,  P_YELLOW= 4'd9,  P_ORANGE= 4'd10, P_MAGENTA=4'd11,
                     P_BUFF  = 4'd12, P_NAV   = 4'd13;
    function [23:0] pal;
        input [3:0] i;
        begin
            case (i)
                P_PANEL:   pal = K_PANEL;
                P_BLUE:    pal = K_EDGE;       // edge, title bar, selection bar
                P_WHITE:   pal = K_TITLEF;
                P_TEXT:    pal = K_TEXT;
                P_DIM:     pal = K_DIM;
                P_AMBER:   pal = K_WARN;
                P_GREEN:   pal = K_OK;
                P_CYAN:    pal = 24'h56C8E8;
                P_RED:     pal = 24'hF0645A;
                P_YELLOW:  pal = 24'hF0D050;
                P_ORANGE:  pal = 24'hF08C3C;
                P_MAGENTA: pal = 24'hD884E8;
                P_BUFF:    pal = 24'hE8D8A8;
                P_NAV:     pal = 24'h8FB4F0;
                default:   pal = K_TEXT;
            endcase
        end
    endfunction

    // What an ordinary (unselected) list row is drawn in.
    reg [3:0] row_fg;
    always @(*) begin
        row_fg = P_TEXT;
        if (level == L_ROOT) begin
            case (entry)
                8'd1:        row_fg = P_ORANGE;             // CARTS
                8'd2:        row_fg = P_CYAN;               // DISKS
                8'd3:        row_fg = P_YELLOW;             // TAPES
                8'd0, 8'd4:  row_fg = P_BUFF;               // ROM, LOAD CUSTOM ROM
                8'd5:        row_fg = P_MAGENTA;            // SETTINGS
                8'd6, 8'd7:  row_fg = P_RED;                // RESET, HARD RESET
                default:     row_fg = P_DIM;                // EXIT
            endcase
        end else if (entry == 8'd0)                   row_fg = P_NAV;     // < BACK / < UP
        else if (level == L_SET)                      row_fg = in_val ? P_GREEN : P_TEXT;
        else if ((level == L_DISK) && (entry == 8'd1)) row_fg = P_CYAN;   // DRIVE
        else if ((level == L_DISK) && (entry == 8'd2)) row_fg = P_RED;    // EJECT DISK
        else if ((level == L_DISK) && (entry == 8'd3)) row_fg = P_GREEN;  // NEW BLANK DISK
        else if (row_dir)                             row_fg = P_NAV;     // a folder
        // a disk that is in a drive, and the tape on the deck: the whole row
        else if ((level == L_DISK) && on_file_row && (drv_stars != 3'd0)) row_fg = P_CYAN;
        else if (tape_star || set_star)               row_fg = P_YELLOW;
    end

    reg [3:0] fg0, bg0;
    always @(*) begin
        if (on_edge)                 begin fg0 = P_BLUE;   bg0 = P_BLUE;  end
        else if (!in_text)           begin fg0 = P_PANEL;  bg0 = P_PANEL; end
        else if (trow == ROW_TITLE)  begin fg0 = P_WHITE;  bg0 = P_BLUE;  end
        else if (is_sel)             begin fg0 = P_WHITE;  bg0 = P_BLUE;  end
        else if (ren_cur)            begin fg0 = P_PANEL;  bg0 = P_TEXT;  end
        else if (ren_row)            begin fg0 = P_TEXT;   bg0 = P_PANEL; end
        else if (trow == ROW_MSG)    begin fg0 = ((msg_eff == 3'd1) || ((msg == 3'd2) && ren_fail))
                                                 ? P_AMBER : P_GREEN;
                                           bg0 = P_PANEL; end
        else if (trow == ROW_HELP)
                                     begin fg0 = P_DIM;    bg0 = P_PANEL; end
        else if (entry_ok && !on_file_row && (level != L_ROOT) && (level != L_SET)
                 && (entry >= first_file))
                                     begin fg0 = P_DIM;    bg0 = P_PANEL; end
        else if (entry_ok)           begin fg0 = row_fg;   bg0 = P_PANEL; end
        else                         begin fg0 = P_TEXT;   bg0 = P_PANEL; end
    end

    // --- character generator -------------------------------------------------
    // 128 glyphs: the MC6847's 64, then the MC6847T1 lowercase half, held in
    // coco_charrom and shared with the VDG.
    // VDG codes run $40-$5F = ASCII $40-$5F and $20-$3F = ASCII $20-$3F, so
    // the low six bits of ASCII are the glyph index for both.  ASCII $60-$7F
    // -- lowercase -- has bits 6 and 5 both set and lands in the T1 half.
    function [10:0] glyph_ix;
        input [7:0] a;
        input [3:0] r;
        begin
            glyph_ix = (a[6] && a[5]) ? {2'b10, a[4:0], r}
                                      : {1'b0,  a[5:0], r};
        end
    endfunction

    // --- pipeline ------------------------------------------------------------
    reg [7:0]  fixedA;
    reg        isnameA, panelA, glyphA;
    reg [3:0]  growA;
    reg [2:0]  gcolA, gcolB;
    reg [3:0]  fgA, bgA, fgB, bgB;       // palette indices
    reg        panelB, glyphB;
    reg        lineA, lineB;             // a pixel of the tree's lines
    reg        lselA, lselB;             // ... on the selected row

    // The A registers plus the catalogue's answer make the glyph address; the
    // ROM's own clock of latency is the pipeline's B stage.  In the viewer,
    // anything that is not a printable character is a blank.
`ifndef NO_PRINTER
    reg        viewA, vblankA;           // a viewer cell, and one past its line
    wire       vshow   = !vblankA && !name_char[7] && (name_char[6:5] != 2'b00)
                      && (name_char != 8'h7F);
    assign cg_addr = glyph_ix(viewA ? (vshow ? name_char : 8'h20)
                            : isnameA ? name_char : fixedA, growA);

    // Where each viewer row starts (see "the print viewer" above).  name_char
    // on a cell's last pixel is that cell's byte.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vrow <= 10'd0; vnext <= 10'd0; veol <= 1'b0; vfound <= 1'b0;
            view_end <= 10'd0; viewA <= 1'b0; vblankA <= 1'b0;
        end else begin
            viewA   <= in_view;
            vblankA <= veol || vpast;
            if (hcount == 10'd0) begin
                veol   <= 1'b0;
                vfound <= 1'b0;
            end
            if (vcount == PY0) begin
                vrow <= {1'b0, view_start};
            end else if (in_text && in_list && in_vcols && (gcol == 3'd7) && !veol
                         && (vpast || (name_char == 8'h0A))) begin
                veol <= 1'b1;
                if (!vfound) begin
                    vfound <= 1'b1;
                    vnext  <= vpast ? view_len : (vaddr + 10'd1);
                end
            end
            // the end of a row's last scanline, just right of the text
            if ((hcount == PX0 + PW) && (vcount >= PY0) && (vcount < PY0 + PH)
                && in_list && (gsub == 4'd15)) begin
                vrow <= vfound ? vnext : (vrow + {4'd0, VW});
                if (trow == ROW_FIRST + VIS_ROWS - 1)
                    view_end <= vfound ? vnext : (vrow + {4'd0, VW});
            end
        end
    end
`else
    assign cg_addr = glyph_ix(isnameA ? name_char : fixedA, growA);
`endif
    wire [7:0] font_q = cg_data;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            panelA <= 1'b0; panelB <= 1'b0; ovl_on <= 1'b0;
        end else begin
            // --- stage A: everything derived from the raster position -------
            fixedA  <= fixed_ascii;
            isnameA <= is_name;
            growA   <= grow;
            gcolA   <= gcol;
            fgA     <= fg0;   bgA <= bg0;
            panelA  <= in_panel && active;
            glyphA  <= grow_ok;
            lineA   <= in_text && tr_line;
            lselA   <= is_sel;

            // --- stage B: name_char is now aligned with the A registers ------
            gcolB   <= gcolA;
            fgB     <= fgA;   bgB <= bgA;
            panelB  <= panelA;
            glyphB  <= glyphA;
            lineB   <= lineA;
            lselB   <= lselA;

            // --- stage C: paint ---------------------------------------------
            ovl_on  <= panelB;
            ovl_rgb <= pal(lineB ? (lselB ? P_WHITE : P_DIM)
                           : (glyphB && font_q[7 - gcolB]) ? fgB : bgB);
        end
    end

endmodule

`default_nettype wire
