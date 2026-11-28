// ---------------------------------------------------------------------------
// menu.v -- on-screen menu controller
//
// Pure controller: it decides what is selected and what happens when you
// press a key.  Drawing belongs to menu_overlay, which composites straight
// into the HDMI pixel stream.  (This module used to carry a second renderer
// that fed characters to the VDG; that path has been unwired since the
// overlay arrived, so it is gone.)
//
// Two levels.  The root lists the folders; entering one lists what is in it.
//
//   ROM                       drop the cart, back to the machine the card
//                             describes: its BASIC and its disk ROM
//   CARTS      >   /CARTS     *.CCC cartridge images
//   DISKS      >   /DISKS     *.DSK floppy images, on any of four drives,
//                              and NEW BLANK DISK to make one on the card
//   TAPES      >   /TAPES     *.CAS / *.WAV
//   (a folder inside CARTS, DISKS or TAPES is listed with a ">" and Enter
//    opens it, two levels deep; row 0 reads "< UP" inside one, and Escape
//    goes up too.  The title bar names the folders open.)
//   ROM SETS   >   /CUSTOM    row 1 STANDARD is the card's /ROMS; each folder
//                             of /CUSTOM is a ROM set -- a whole machine, as
//                             /ROMS is -- and Enter on one builds the machine
//                             from it now and at every power-up after
//                             (COCO3.CFG keeps it); a loose file loads once
//   SETTINGS   >              machine configuration: live at once, saved to
//                             the card once, on leaving the page
//   RESET                     reset, keeping whatever is loaded
//   HARD RESET                cold start, as at power-up
//   EXIT                      close the menu, change nothing
//
// Controls
//   S2 / F12   open the menu; inside, S2 activates the highlighted entry and
//              F12 goes back to the home page, closing any open subfolder
//   S1 / Down  next entry            Up      previous entry
//   Enter      activate              Escape  back one level, or close
//   F1 / F2 / F3   straight to CARTS / DISKS / TAPES, from anywhere
//
// Nothing opens the menu for the first two seconds after reset.  The machine
// comes up on BASIC; see BOOT_N.
//
// Escape used to mean "return to BASIC".  With folders it has to mean "back",
// so returning to the ROM is the entry at the top of the root list.
// ---------------------------------------------------------------------------

`default_nettype none

module menu (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        btn_menu_press,   // S2 tapped (acts as it is let go)
    input  wire        btn_next_press,   // S1 tapped

    // keyboard control, single-clock pulses
    input  wire        key_menu,         // F12   open / close
    input  wire        key_up,
    input  wire        key_down,
    input  wire        key_enter,
    input  wire        key_esc,

    // Folder shortcuts.  One press goes straight to the list, from anywhere --
    // closed, or already somewhere else in the menu.  Each has a function key;
    // DISKS also has the Super key, which does nothing on a CoCo and is easier
    // to find by touch.  F4 is PRINTS, the print jobs and a viewer for them,
    // as on the CoCo 2 Nano; in the 6309 edition, which has no printer, it is
    // SETTINGS.
    input  wire        key_carts,        // F1
    input  wire        key_disks,        // F2,  or the Super key
    input  wire        key_tapes,        // F3
    input  wire        key_setts,        // F4: PRINTS (6309 edition: SETTINGS)
    input  wire        key_rew,          // F6: rewind the tape, at any time
    input  wire        key_tend,         // F8: fast-forward it past the last recording, at any time
    input  wire        key_pgup,         // Page Up / Page Down: a screen of rows
    input  wire        key_pgdn,
    // No BASIC has been loaded off the card, so the CPU is held in reset and
    // there is nothing else on screen.  The menu opens itself then, and only
    // then: a machine that found its ROM boots straight into it and never
    // shows this at all.
    input  wire        no_basic,
    // Rename.  R on a file row opens the editor empty; any other letter or
    // digit typed there opens it with that character already in.  The keys
    // come as CoCo matrix positions from the bridge (1-26 A-Z, 32-41 0-9,
    // 29 left arrow and 49 CLEAR delete).  The matrix does not reach the CoCo
    // while the menu is open, so typing here cannot land in the program
    // underneath.
    //
    // RIGHT and LEFT on a disk in DISKS put it in a drive and take it out:
    // RIGHT on a disk in no drive mounts it in the first empty one (drive 0
    // if all four are full); on a disk already in drive n it moves it to
    // drive n+1, drive 3 going round to drive 0.  LEFT ejects it.
    input  wire        key_right,
    input  wire        key_left,
    input  wire [5:0]  key_pos,
    input  wire        key_pos_stb,
    input  wire        ren_ok,           // sd_store: the name was written
    input  wire        ren_err,          // sd_store: it could not be

    // catalogue shape, from sd_store
    input  wire [7:0]  n_total,
    input  wire [7:0]  b_disk,
    input  wire [7:0]  b_tape,
    input  wire [7:0]  b_rom,
    input  wire [7:0]  b_cust,           // /CUSTOM: what the ROM level lists
    input  wire [7:0]  b_prn,            // /PRINTS, up to n_total

    // Which catalogue entries are folders, how deep into one the list is, and
    // whether a folder change is under way (the list is not ready).
    input  wire [127:0] dir_bits,
    input  wire [1:0]  fold_cat,
    input  wire [1:0]  fold_depth,
    input  wire        cd_busy,

    // Which drives hold a disk, the catalogue entry in each (drive 3 first),
    // and whether that entry is one of the rows listed now.
    input  wire [3:0]  drv_have,
    input  wire [27:0] drv_idxs,
    input  wire [3:0]  drv_listed,

    // The print viewer (not in the 6309 edition).  Enter on a file in PRINTS
    // opens it: sd_store loads 512-byte page view_page into names[1536-2047]
    // (view_req), and the overlay draws it from byte view_start, a line to a
    // row.  view_end is where the overlay's last row stopped, so DOWN can
    // carry on from there.
    input  wire        view_ready,
    input  wire [9:0]  view_len,
    input  wire        view_more,
    input  wire [9:0]  view_end,
    output reg         view_on,
    output reg         view_req,
    output reg  [7:0]  view_page,
    output reg  [8:0]  view_start,

    // settings restored from the card at power-up
    input  wire [15:0] set_loaded,
    input  wire        set_valid,

    output reg         menu_open,
    output reg  [2:0]  level,            // L_ROOT .. L_PRN
    output reg  [7:0]  sel,
    output wire [7:0]  folder_base,      // catalogue index of this folder's file 0
    output wire [7:0]  folder_files,     // files in this folder
    output wire [7:0]  first_file,       // menu row the file list starts on
    output wire [7:0]  total_rows,       // rows in the current level

    output reg  [15:0] settings,
    output reg         set_save,         // pulse: persist `settings`
    // S2 held long: the next of the four display modes (HDMI TV / PC MONITOR
    // by 480p NTSC / 576p PAL); S1 held long: 480p / 576p alone.  So that a
    // display showing nothing can be recovered without being able to see this
    // menu at all.
    input  wire        vid_cycle,
    input  wire        std_cycle,
    // The CoCo Nano board's DISPLAY button (REV 6): each press steps to the
    // next of the four display modes -- HDMI 480p, HDMI 576p, MONITOR 480p,
    // MONITOR 576p, and round again -- and saves it.
    input  wire        vid_next,
    // Swaps the status row for a live joystick readout.  Not persisted either:
    // it is a bring-up aid, and a machine that came up showing it would just
    // look broken.

    output reg  [6:0]  act_idx,          // catalogue entry for load / mount
    output reg  [1:0]  act_drive,        // which drive a mount or eject is for
    output reg         act_mkdisk,       // pulse: make a blank .DSK on the card
    output reg         act_load,
    output reg         act_mount,
    output reg         act_tape,
    output reg         act_trew,         // pulse: wind the tape on the deck back
    output reg         act_tend,         // pulse: ... or on, past its last recording
    output reg         act_eject,
    output reg         act_cd,           // enter the folder at act_idx
    output reg         act_cdup,         // leave the folder the list is in
    output reg         act_cdhome,       // leave every folder
    output wire [1:0]  act_cat,          // the category act_cd is for
    output reg         act_reset,
    output reg         act_hard,
    output reg         act_basic,
    output reg         act_rset,         // pulse: use the ROM set at act_idx ...
    output reg         act_rstd,         // ... or, with this, the card's /ROMS

    output reg         act_ren,          // rename act_idx to ren_keys
    output wire [47:0] ren_keys,         // eight matrix positions, 0 = blank
    output reg         ren_edit,         // the editor is open
    output reg  [3:0]  ren_pos,          // characters typed so far
    output reg         ren_fail,         // the last rename result was a failure
    output reg  [2:0]  msg,              // transient notice, see MSG_*
    output wire        boot_guard        // the power-up guard is running
);

    localparam L_ROOT=3'd0, L_CART=3'd1, L_DISK=3'd2,
               L_TAPE=3'd3, L_ROM =3'd4, L_SET =3'd5, L_PRN=3'd6;

    // 1 is only ever shown for no_basic (msg_eff in the overlay)
    localparam MSG_NONE=3'd0, MSG_RENAME=3'd2,
               MSG_MOUNTED=3'd3, MSG_SAVED=3'd4, MSG_EMPTY=3'd5,
               MSG_TAPE=3'd6, MSG_VIDMODE=3'd7;

    // Root rows
    localparam R_BASIC=6'd0, R_CART=6'd1, R_DISK=6'd2, R_TAPE=6'd3,
               R_ROM=6'd4,   R_SET=6'd5,  R_RESET=6'd6, R_HARD=6'd7,
               R_EXIT=6'd8;
    localparam ROOT_ROWS = 8'd9;

    // Settings rows (after "< BACK")
    localparam S_ART=6'd1, S_ASPECT=6'd2, S_MON=6'd3, S_VIDEO=6'd4,
               S_HDMIMODE=6'd5, S_HDMIAUD=6'd6, S_SPEED=6'd7, S_MEM=6'd8;
    localparam SET_ROWS = 8'd9;

    // Settings word.  Bit assignments are also the on-card format, so they
    // must not be reshuffled without bumping the COCO3.CFG magic.
    //   [1:0] artifact  0 off, 1 phase A, 2 phase B
    //   [2]   aspect    0 = 4:3, 1 = 16:9
    //   [3]   monitor   0 = RGB, 1 = composite: how a GIME colour looks
    //   [4]   standard  0 = NTSC 60 Hz, 1 = PAL 50 Hz
    //   [5]   RETIRED 2026-11-15: was the keyboard layout, natural CoCo or
    //         modern PC.  Only the modern PC layout is left.
    //   [6]   HDMI audio 0 = on, 1 = muted on HDMI (headphones keep playing)
    //   [7]   memory    0 = 512K, 1 = 2 MB (eight-bit MMU registers; see
    //                   coco3_top).  Was "joystick ports wired" until
    //                   2026-09-29, held at zero since, so an old card reads 512K
    //   [8]   RETIRED 2026-09-28: was "real CoCo keyboard wired"
    //   [13]  display   0 = HDMI TV, 1 = PC MONITOR: plain DVI, no HDMI audio,
    //                   and with [2] at 4:3 the picture is pillarboxed by the
    //                   FPGA, because DVI has no way to carry the aspect
    //   [15:14] speed poke 0 off, 1 POKE 65495,0 (R0), 2 POKE 65497,0 (R1)
    //
    // RETIRED, and held at zero by SET_KEEP below: [5] the keyboard layout,
    // [8] the
    // real-keyboard enable (the matrix pins are gone, see coco3_top), [10:9]
    // sound smoothing, [11] 1-bit sound gain, [12] sound model.  Their menu
    // rows were troubleshooting controls for sound that is now right, and the
    // audio path is wired to what they defaulted to.  The BITS stay where they
    // are rather than being reused -- an existing COCO3.CFG keeps its meaning,
    // and the magic does not need bumping -- and a card written by an older
    // build with one of them set is masked back to the default rather than
    // being left in a state nothing can now change.
    //
    // Bit 6 was the tape monitor and is now HDMI AUDIO.  It was the one to
    // reuse because the SD card in use on 2026-09-16 had it clear ($3021) while
    // bit 12 was set: taking 12 would have come up with the sound muted.
    localparam [15:0] SET_KEEP = ~16'b0001_1111_0010_0000;
    // With no COCO3.CFG: artifact phase A on a composite monitor, which is
    // what most CoCo 3s were plugged into, and everything else at zero.
    localparam [15:0] SET_DEFAULT = 16'h0009;

    // --- folder geometry -----------------------------------------------------
    // Every category is a contiguous run of catalogue indices because the card
    // is scanned in this order, so the boundaries describe all of them.
    //
    // The ROM level lists **/CUSTOM**, not /ROMS.  /ROMS holds the machine
    // itself -- Color BASIC, the Extended half, the disk ROM -- which is
    // loaded at power-up and is not something to choose from a list; it is
    // still catalogued, between b_rom and b_cust, because the loader works in
    // catalogue indices.
    //
    // Except when the card gave the machine no BASIC.  Then this list is the
    // only way back, and it shows every ROM on the card -- /ROMS included --
    // so a BASIC that the scan did not recognise can still be loaded by hand.
    wire [7:0] rom_first = no_basic ? b_rom : b_cust;

    assign folder_base  = (level == L_CART) ? 8'd0   :
                          (level == L_DISK) ? b_disk :
                          (level == L_TAPE) ? b_tape :
                          (level == L_ROM ) ? rom_first :
                          (level == L_PRN ) ? b_prn : 8'd0;

    assign folder_files = (level == L_CART) ? b_disk :
                          (level == L_DISK) ? (b_tape  - b_disk) :
                          (level == L_TAPE) ? (b_rom   - b_tape) :
`ifdef NO_PRINTER
                          (level == L_ROM ) ? (n_total - rom_first) : 8'd0;
`else
                          // the print jobs are listed after /CUSTOM
                          (level == L_ROM ) ? (b_prn   - rom_first) :
                          (level == L_PRN ) ? (n_total - b_prn) : 8'd0;
`endif

    // The disks folder carries a DRIVE selector, an EJECT row and NEW BLANK
    // DISK between "< BACK" and the files.
    localparam D_DRIVE=6'd1, D_EJECT=6'd2, D_NEW=6'd3;
    // ... and the ROM list has STANDARD, the card's own /ROMS, as row 1.
    assign first_file = (level == L_DISK) ? 8'd4 : (level == L_ROM) ? 8'd2 : 8'd1;

    // An empty folder still gets one row, so it can say so rather than showing
    // nothing but "< BACK".
    assign total_rows = (level == L_ROOT) ? ROOT_ROWS :
                        (level == L_SET ) ? SET_ROWS  :
                        (first_file +
                         ((folder_files == 8'd0) ? 8'd1 : folder_files));

    // --- transient notices ---------------------------------------------------
    // 27 bits, not 26: the longest notice is three seconds at 27 MHz, and
    // 80,000,000 does not fit in 26 -- it would have wrapped to under half a
    // second, which is exactly long enough to look like a flicker.
    reg [26:0] msg_timer;

    // --- restore settings once, when the card has been read ------------------
    reg set_applied;

    // --- save on leave ---------------------------------------------------------
    // A settings row changes the live value at once, so the picture and the
    // keyboard follow it straight away, but COCO3.CFG is written only once,
    // when the SETTINGS page is left -- by < BACK, Escape, F12, a shortcut
    // key or closing the menu -- and only if a row was changed.  So stepping
    // ARTIFACT COLOR round to the one wanted is one write, not three, and a
    // display mode picked by mistake is not kept across a power cycle unless
    // the page is left in it.  "Left" is seen generically, one clock late,
    // rather than at every transition out: in_set_q is where the menu was.
    // The S1/S2 holds still save at once: they are the blind recovery, made
    // with nothing on screen to leave.
    reg set_dirty;
    reg in_set_q;
    wire in_set = menu_open && (level == L_SET);

    // --- power-up guard ------------------------------------------------------
    // Nothing may open the menu, and nothing may step the video mode, for the
    // first two seconds.  The machine is supposed to come up on BASIC, and a
    // menu nobody asked for is worse than a missing one: every keystroke meant
    // for BASIC goes into it instead.
    //
    // Two seconds, not one, because S2's long-hold is 1.5 s.  A guard shorter
    // than that would swallow the press that opens the menu but still let the
    // hold through -- which would cycle the video standard at every power-up,
    // and is the one failure mode here that loses a setting rather than just
    // showing a panel.
    localparam [26:0] BOOT_N = 27'd54_000_000;     // 2 s at 27 MHz
    reg [26:0] boot_hold;
    // This menu put itself on screen because the card had no BASIC on it, so
    // it takes itself off again the moment one arrives.
    reg        self_open;
    wire       booting = (boot_hold != 27'd0);
    assign     boot_guard = booting;     // the auto start waits for it too

    // --- helpers -------------------------------------------------------------
    wire        on_file  = (level != L_ROOT) && (level != L_SET)
                        && (sel >= first_file);
    wire [7:0]  file_ix  = folder_base + (sel - first_file);

    // L_CART..L_ROM are 1..4, so the category number is one less.
    assign      act_cat  = level[1:0] - 2'd1;
    wire        in_fold  = (level == L_CART) || (level == L_DISK) || (level == L_TAPE);
    wire        sel_dir  = in_fold && on_file && (folder_files != 8'd0)
                        && dir_bits[file_ix[6:0]];
    // Row 0 and Escape leave the subfolder before they leave the category.
    wire        can_up   = in_fold && (fold_depth != 2'd0) && (fold_cat == act_cat);

    // --- the rename editor ---------------------------------------------------
    // Eight characters as matrix positions.  A delete writes a blank one place
    // back, so inserting and deleting are the same write with another index.
    reg  [47:0] ren_buf;
    assign      ren_keys = ren_buf;
    wire        ren_bs   = key_pos_stb && ((key_pos == 6'd29) || (key_pos == 6'd49));
    wire        ren_ch   = key_pos_stb && !ren_bs
                        && ((key_pos >= 6'd1  && key_pos <= 6'd26)     // A-Z
                         || (key_pos >= 6'd32 && key_pos <= 6'd41));   // 0-9
    wire        ren_wr   = (ren_bs && (ren_pos != 4'd0))
                        || (ren_ch && (ren_pos != 4'd8));
    wire [2:0]  ren_wix  = ren_bs ? (ren_pos[2:0] - 3'd1) : ren_pos[2:0];
    wire [5:0]  ren_wch  = ren_bs ? 6'd0 : key_pos;
    // Files only, in a list that has some: CARTS, DISKS, TAPES and ROMS.
    // Not a folder: the card side matches files only.
    wire        any_dir  = on_file && (folder_files != 8'd0) && dir_bits[file_ix[6:0]];
    wire        can_ren  = on_file && (folder_files != 8'd0) && !any_dir
                        && (level != L_PRN);
    // R, matrix position 18: open the editor empty.
    wire        ren_key  = key_pos_stb && (key_pos == 6'd18);

    // --- RIGHT / LEFT on a disk ----------------------------------------------
    // Which drives hold the disk under the bar -- the same test the overlay's
    // stars use -- and the lowest of them, which is the drive the stars show.
    wire        on_disk  = (level == L_DISK) && can_ren && !cd_busy;
    wire [3:0]  drv_hit;
    genvar gd;
    generate for (gd = 0; gd < 4; gd = gd + 1) begin : g_drv_hit
        assign drv_hit[gd] = drv_have[gd] && drv_listed[gd]
                          && (file_ix[6:0] == drv_idxs[gd*7 +: 7]);
    end endgenerate
    wire        in_drv   = drv_hit != 4'd0;
    wire [1:0]  hit_drv  = drv_hit[0] ? 2'd0 : drv_hit[1] ? 2'd1
                         : drv_hit[2] ? 2'd2 : 2'd3;
    // The first empty drive, for a disk going in fresh.
    wire [1:0]  free_drv = !drv_have[0] ? 2'd0 : !drv_have[1] ? 2'd1
                         : !drv_have[2] ? 2'd2 : !drv_have[3] ? 2'd3 : 2'd0;
    // A move is an eject from the old drive and, the next clock, a mount
    // into the new one: sd_store takes both on act_drive.
    reg         mv_pend;
    reg  [1:0]  mv_drv;

    // F1 / F2 / F3 / F4.  Deliberately unconditional on menu_open: the point
    // of a shortcut is that it lands in the same place whatever the menu was
    // doing, so pressing F2 while already three rows into CARTS goes to DISKS
    // rather than being swallowed as a navigation key.
    wire        jump      = (key_carts || key_disks || key_tapes || key_setts)
                            && !booting;
`ifdef NO_PRINTER
    wire [2:0]  jump_lvl  = key_carts ? L_CART : key_disks ? L_DISK :
                            key_tapes ? L_TAPE : L_SET;
`else
    wire [2:0]  jump_lvl  = key_carts ? L_CART : key_disks ? L_DISK :
                            key_tapes ? L_TAPE : L_PRN;
`endif

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            menu_open   <= 1'b0;
            self_open   <= 1'b0;
            level       <= L_ROOT;
            sel         <= 6'd0;
            settings    <= SET_DEFAULT;
            set_save    <= 1'b0;
            set_applied <= 1'b0;
            set_dirty   <= 1'b0;
            in_set_q    <= 1'b0;
            act_idx     <= 6'd0;
            act_drive   <= 2'd0;
            act_mkdisk  <= 1'b0;
            act_load    <= 1'b0;
            act_mount   <= 1'b0;
            act_tape    <= 1'b0;
            act_trew    <= 1'b0;
            act_tend    <= 1'b0;
            act_eject   <= 1'b0;
            mv_pend     <= 1'b0;
            mv_drv      <= 2'd0;
            view_on     <= 1'b0;
            view_req    <= 1'b0;
            view_page   <= 8'd0;
            view_start  <= 9'd0;
            act_ren     <= 1'b0;
            act_cd      <= 1'b0;
            act_cdup    <= 1'b0;
            act_cdhome  <= 1'b0;
            ren_edit    <= 1'b0;
            ren_pos     <= 4'd0;
            ren_buf     <= 48'd0;
            ren_fail    <= 1'b0;
            act_reset   <= 1'b0;
            act_hard    <= 1'b0;
            act_basic   <= 1'b0;
            act_rset    <= 1'b0;
            act_rstd    <= 1'b0;
            msg         <= MSG_NONE;
            msg_timer   <= 27'd0;
            boot_hold   <= BOOT_N;
        end else begin
            if (booting) boot_hold <= boot_hold - 27'd1;

            act_load  <= 1'b0;
            act_mount <= 1'b0;
            act_tape  <= 1'b0;
            act_trew  <= 1'b0;
            act_tend  <= 1'b0;
            act_eject <= 1'b0;
            act_mkdisk <= 1'b0;
            act_ren   <= 1'b0;
            act_cd    <= 1'b0;
            act_cdup  <= 1'b0;
            act_cdhome <= 1'b0;
            act_reset <= 1'b0;
            act_hard  <= 1'b0;
            act_basic <= 1'b0;
            act_rset  <= 1'b0;
            set_save  <= 1'b0;
            view_req  <= 1'b0;

            if (msg_timer != 27'd0) msg_timer <= msg_timer - 27'd1;
            else                    msg <= MSG_NONE;

            // Settings come off the card once the scan has finished.  Doing it
            // here rather than in sd_store keeps one owner of the live value.
            if (set_valid && !set_applied) begin
                set_applied <= 1'b1;
                settings    <= set_loaded & SET_KEEP;
            end

            // The card's answer to a rename, shown on the message row.
            if (ren_ok || ren_err) begin
                ren_fail  <= ren_err;
                msg       <= MSG_RENAME;
                msg_timer <= 27'd81_000_000;          // 3 s
            end

            // F6 and F8 work the tape deck at any time -- menu closed, so
            // from BASIC, or on any page of it -- as the buttons on a
            // cassette recorder would.  F6 winds the tape on the deck back to
            // its beginning, as picking it again would; F8 fast-forwards it to
            // just past its last recording, with a blank window between, so
            // a CSAVE made now goes after everything on it.  Neither key
            // reaches the CoCo, which has no function keys, and neither
            // changes what the menu is doing.  A rewind is what every reset
            // does anyway, mid-CLOAD included; sd_store ignores F8 without a
            // tape it can record on.
            if (key_rew)  act_trew <= 1'b1;
            if (key_tend) act_tend <= 1'b1;

            // The second half of a RIGHT that moves a disk on a drive: the
            // old drive was emptied last clock, now the new one is filled.
            // act_idx is still the disk's.
            if (mv_pend) begin
                mv_pend   <= 1'b0;
                act_drive <= mv_drv;
                act_mount <= 1'b1;
            end

            if (jump) begin
                menu_open <= 1'b1;
                level     <= jump_lvl;
                sel       <= 6'd0;
                // A shortcut abandons the editor and the viewer; left open
                // they would still name an entry of the list just left.
                ren_edit  <= 1'b0;
                view_on   <= 1'b0;
            end else if (self_open && !no_basic) begin
                // The ROM turned up.  Get out of the way: the machine is
                // running now and nobody asked to see this.
                self_open <= 1'b0;
                menu_open <= 1'b0;
                ren_edit  <= 1'b0;
                view_on   <= 1'b0;
            end else if (!menu_open) begin
                ren_edit <= 1'b0;
                view_on  <= 1'b0;
                // `booting` is two seconds, which is longer than a card takes
                // to give up a ROM, so a machine that has one never flashes
                // this up on the way past.
                if ((btn_menu_press || key_menu || no_basic) && !booting) begin
                    menu_open <= 1'b1;
                    self_open <= no_basic;
                    // Straight to the ROM list when there is no BASIC: that
                    // is the one thing the machine is waiting for.  Row 0 as
                    // everywhere else, because the list may be empty.
                    // Closed from TAPES -- picking a tape closes it -- it
                    // opens there again, on the same row, ready for the next.
                    if (no_basic) begin
                        level <= L_ROM;
                        sel   <= 8'd0;
                    end else if (level != L_TAPE) begin
                        level <= L_ROOT;
                        sel   <= 8'd0;
                    end
                end
            end else if (ren_edit) begin
                // ---- rename editor ---------------------------------------
                // Every key comes here while it is open.
                if (key_esc || key_menu) begin
                    ren_edit <= 1'b0;                 // cancel, nothing written
                end else if (key_enter || btn_menu_press) begin
                    // An empty name would leave an entry nothing can open;
                    // Enter on one just closes the editor.
                    if (ren_pos != 4'd0) act_ren <= 1'b1;
                    ren_edit <= 1'b0;
                end else if (ren_wr) begin
                    ren_pos <= ren_bs ? (ren_pos - 4'd1) : (ren_pos + 4'd1);
                    case (ren_wix)
                        3'd0: ren_buf[5:0]   <= ren_wch;
                        3'd1: ren_buf[11:6]  <= ren_wch;
                        3'd2: ren_buf[17:12] <= ren_wch;
                        3'd3: ren_buf[23:18] <= ren_wch;
                        3'd4: ren_buf[29:24] <= ren_wch;
                        3'd5: ren_buf[35:30] <= ren_wch;
                        3'd6: ren_buf[41:36] <= ren_wch;
                        default: ren_buf[47:42] <= ren_wch;
                    endcase
                end
`ifndef NO_PRINTER
            end else if (view_on) begin
                // ---- print viewer ----------------------------------------
                // DOWN: on from where the screen stopped, or the next page
                // once this one is all shown.  UP: back to the top of the
                // page, then the page before.  Anything else that means
                // "back" returns to the list, on the same file.
                if (key_esc || key_enter || btn_menu_press || key_left) begin
                    view_on <= 1'b0;
                end else if (key_menu) begin
                    view_on <= 1'b0;
                    level   <= L_ROOT;
                    sel     <= 8'd0;
                end else if ((key_down || key_pgdn || btn_next_press) && view_ready) begin
                    if (view_end < view_len) begin
                        view_start <= view_end[8:0];
                    end else if (view_more) begin
                        view_page  <= view_page + 8'd1;
                        view_start <= 9'd0;
                        view_req   <= 1'b1;
                    end
                end else if ((key_up || key_pgup) && !view_ready) begin
                    // A print job took the page's buffer: read it again.
                    // (sd_store waits for the job to close.)
                    view_req <= 1'b1;
                end else if (key_up || key_pgup) begin
                    if (view_start != 9'd0) begin
                        view_start <= 9'd0;
                    end else if (view_page != 8'd0) begin
                        view_page  <= view_page - 8'd1;
                        view_req   <= 1'b1;
                    end
                end
`endif
            end else begin
                // ---- navigation ------------------------------------------
                // Two ways into the editor: R, which opens it empty, or
                // typing the first character of the new name, which goes
                // straight in.
`ifdef NO_RENAME
                // no rename from the menu (src/edition.v): the editor never opens
                if (1'b0) begin
`else
                if ((ren_key || ren_ch) && can_ren) begin
`endif
                    ren_edit <= 1'b1;
                    act_idx  <= file_ix[6:0];
                    ren_buf  <= ren_key ? 48'd0 : {42'd0, key_pos};
                    ren_pos  <= ren_key ? 4'd0 : 4'd1;
                    msg      <= MSG_NONE;
                // RIGHT on a disk: into a drive, or on to the next drive.
                end else if (key_right && on_disk && !mv_pend) begin
                    act_idx   <= file_ix[6:0];
                    msg       <= MSG_MOUNTED;
                    msg_timer <= 27'd81_000_000;    // 3 s
                    if (in_drv) begin
                        act_drive <= hit_drv;
                        act_eject <= 1'b1;
                        mv_pend   <= 1'b1;
                        mv_drv    <= hit_drv + 2'd1;
                    end else begin
                        act_drive <= free_drv;
                        act_mount <= 1'b1;
                    end
                // LEFT on a disk: out of the drive it is in.
                end else if (key_left && on_disk && in_drv && !mv_pend) begin
                    act_drive <= hit_drv;
                    act_eject <= 1'b1;
                    if (msg == MSG_MOUNTED) msg <= MSG_NONE;
                // F12 inside the menu: the home page, with every folder
                // closed, so CARTS, DISKS and TAPES open at their tops again.
                end else if (key_menu) begin
                    level      <= L_ROOT;
                    sel        <= 8'd0;
                    if (fold_depth != 2'd0) act_cdhome <= 1'b1;
                end else if (key_down || btn_next_press) begin
                    sel <= ((sel + 8'd1) >= total_rows) ? 8'd0 : sel + 8'd1;
                end else if (key_up) begin
                    sel <= (sel == 8'd0) ? (total_rows - 8'd1) : sel - 8'd1;
                // A page is the 16 rows on screen, and stops at the ends
                // rather than wrapping as the arrows do.  +-16 is the top
                // four bits only.
                end else if (key_pgdn) begin
                    sel <= ((sel + 8'd16) >= total_rows) ? (total_rows - 8'd1) : sel + 8'd16;
                end else if (key_pgup) begin
                    sel <= (sel < 8'd16) ? 8'd0 : sel - 8'd16;
                end else if (key_esc) begin
                    if (can_up) begin
                        // out of the subfolder, staying in the category
                        if (!cd_busy) act_cdup <= 1'b1;
                        sel <= 8'd0;
                    end else if (level == L_ROOT) menu_open <= 1'b0;
                    else begin
                        // come back to the folder you were in, not the top
                        // L_CART..L_ROM are 1..4, which are exactly the root
                        // rows they came from, so the cursor lands back on the
                        // folder you just left.  PRINTS has no row of its own
                        // (F4 is the way in): the top, never row 6, RESET.
                        sel   <= (level == L_PRN) ? 8'd0 : {5'd0, level};
                        level <= L_ROOT;
                    end
                // Nothing in a list is activated while a folder is being
                // read: the rows under the cursor are being rewritten, and
                // act_idx would name an entry of a half-built list.
                end else if ((key_enter || btn_menu_press) && cd_busy && in_fold) begin
                end else if (key_enter || btn_menu_press) begin
                    // ---- activate -----------------------------------------
                    if (level == L_ROOT) begin
                        case (sel)
                        R_BASIC: begin menu_open <= 1'b0; act_basic <= 1'b1; end
                        R_RESET: begin menu_open <= 1'b0; act_reset <= 1'b1; end
                        R_HARD:  begin menu_open <= 1'b0; act_hard  <= 1'b1; end
                        R_EXIT:        menu_open <= 1'b0;
                        R_CART:  begin level <= L_CART; sel <= 6'd0; end
                        R_DISK:  begin level <= L_DISK; sel <= 6'd0; end
                        R_TAPE:  begin level <= L_TAPE; sel <= 6'd0; end
                        R_ROM:   begin level <= L_ROM;  sel <= 6'd0; end
                        R_SET:   begin level <= L_SET;  sel <= 6'd0; end
                        default: ;
                        endcase
                    end else if (level == L_SET) begin
                        case (sel)
                        6'd0: begin level <= L_ROOT; sel <= R_SET; end
                        S_ART: begin
                            settings[1:0] <= (settings[1:0] == 2'd2) ? 2'd0
                                                                    : settings[1:0] + 2'd1;
                            set_dirty <= 1'b1;
                        end
                        S_ASPECT: begin
                            settings[2] <= ~settings[2];
                            set_dirty <= 1'b1;
                        end
                        S_MON: begin
                            settings[3] <= ~settings[3];
                            set_dirty <= 1'b1;
                        end
                        S_VIDEO: begin
                            settings[4] <= ~settings[4];
                            set_dirty <= 1'b1;
                        end
                        // The row showed the mode but did nothing when you
                        // pressed Enter on it: the only way to change it was
                        // S2 held for a second and a half, which is the blind
                        // recovery for a display showing nothing, not a
                        // setting.  It toggles bit 13, as the S2 hold does.
                        //
                        // Reports with MSG_VIDMODE rather than MSG_SAVED
                        // because that message names the mode and says
                        // outright when it has no sound, and dropping the
                        // audio is the whole risk of this row.
                        //
                        // The timer is the same 40,000,000 every other
                        // settings row uses, not the 81,000,000 the S2 hold
                        // uses: a distinct constant here is a second input on
                        // the 27-bit mux in front of msg_timer, and this row
                        // is not worth that.  1.5 s reads a short line.
                        S_HDMIMODE: begin
                            settings[13] <= ~settings[13];
                            set_dirty <= 1'b1;
                            msg       <= MSG_VIDMODE;
                            msg_timer <= 27'd40_000_000;
                        end
                        // HDMI AUDIO, settings[6].  Mutes the samples sent
                        // to the display and nothing else: the picture stays
                        // HDMI, so the aspect ratio still reaches the TV, and
                        // the headphone output keeps its sound.
                        S_HDMIAUD: begin
                            settings[6] <= ~settings[6];
                            set_dirty <= 1'b1;
                        end
                        // SPEED POKE, settings[15:14]: off, POKE 65495,0,
                        // POKE 65497,0.  Zero in a settings word saved before
                        // this existed, which is normal speed.
                        S_SPEED: begin
                            settings[15:14] <= (settings[15:14] == 2'd2) ? 2'd0
                                                                         : settings[15:14] + 2'd1;
                            set_dirty <= 1'b1;
                        end
                        // MEMORY, settings[7]: 512K, as Tandy sold it, or
                        // 2 MB.  Live at once, like the rest; a program that
                        // is running keeps the blocks it has already mapped.
                        S_MEM: begin
                            settings[7] <= ~settings[7];
                            set_dirty <= 1'b1;
                        end
                        default: ;
                        endcase
                    end else if ((sel == 8'd0) && can_up) begin
                        act_cdup <= 1'b1;
                    end else if (sel == 6'd0) begin
                        sel   <= (level == L_CART) ? R_CART :
                                 (level == L_DISK) ? R_DISK :
                                 (level == L_TAPE) ? R_TAPE :
                                 (level == L_PRN)  ? 8'd0   : R_ROM;
                        level <= L_ROOT;
`ifndef NO_RSETS   // the 6309 edition has no ROM sets: nothing to pick
                    end else if ((level == L_ROM) && (sel == 8'd1)) begin
                        // STANDARD: the machine the card's /ROMS describes
                        act_rset  <= 1'b1;
                        act_rstd  <= 1'b1;
                        menu_open <= 1'b0;
`endif
                    end else if ((level == L_DISK) && (sel == D_DRIVE)) begin
                        // Which drive the next mount goes into, and which one
                        // EJECT empties.  Not persisted: a machine that came
                        // up pointing at drive 3 would put the first disk you
                        // chose somewhere RS-DOS does not look by default.
                        act_drive <= act_drive + 2'd1;
                        // (the MOUNTED message names act_drive: a new drive
                        // would make it name the wrong one)
                        if (msg == MSG_MOUNTED) msg <= MSG_NONE;
                    end else if ((level == L_DISK) && (sel == D_EJECT)) begin
                        act_eject <= 1'b1;
                    end else if ((level == L_DISK) && (sel == D_NEW)) begin
                        // The menu stays OPEN, unlike a mount.  Writing 161280
                        // bytes plus the FAT is about a second, and the overlay
                        // draws straight into the pixel stream rather than
                        // through the CoCo -- so it keeps showing WRITING...
                        // while the machine is held in reset, and then says
                        // whether it worked.  Closed, a second of nothing
                        // looks like a hang.
                        act_mkdisk <= 1'b1;
                    end else if (!on_file || folder_files == 8'd0) begin
                        msg       <= MSG_EMPTY;
                        msg_timer <= 27'd40_000_000;
`ifndef NO_RSETS
                    end else if ((level == L_ROM) && any_dir) begin
                        // a ROM set: the machine is built again from it
                        act_idx   <= file_ix[6:0];
                        act_rset  <= 1'b1;
                        act_rstd  <= 1'b0;
                        menu_open <= 1'b0;
`endif
                    end else if (sel_dir) begin
                        // A folder: read it in place of its category's own,
                        // cursor at the top of what comes back.
                        act_idx <= file_ix[6:0];
                        act_cd  <= 1'b1;
                        sel     <= first_file;
                    end else begin
                        act_idx <= file_ix[6:0];
                        case (level)
`ifndef NO_PRINTER
                        // A print job: open it in the viewer, page 0.
                        L_PRN: begin
                            view_on    <= 1'b1;
                            view_page  <= 8'd0;
                            view_start <= 9'd0;
                            view_req   <= 1'b1;
                        end
`endif
                        L_CART, L_ROM: begin
                            act_load  <= 1'b1;
                            menu_open <= 1'b0;
                        end
                        L_DISK: begin
                            // Mounted whatever ROM is in: a disk ROM of any
                            // make reads it, and without one the CoCo's own
                            // ?SN ERROR on DIR says so.  The CoCo is NOT
                            // reset (sd_store's busy_wronly): a running
                            // program keeps running, so a disk can go in
                            // when it asks for one.  The menu stays open --
                            // the drive's star moves to the disk and the
                            // message says which drive -- so another disk
                            // can go into another drive; Escape leaves.
                            act_mount <= 1'b1;
                            msg       <= MSG_MOUNTED;
                            msg_timer <= 27'd81_000_000;    // 3 s
                        end
                        L_TAPE: begin
                            // Mounting only rewinds and waits.  Nothing plays
                            // until the CoCo starts the motor, which is what
                            // CLOAD does -- so the menu closes and you type
                            // CLOAD exactly as on the real machine.
                            act_tape  <= 1'b1;
                            menu_open <= 1'b0;
                            msg       <= MSG_TAPE;
                            msg_timer <= 27'd60_000_000;
                        end
                        // L_ROOT and L_SET are the only levels left, and
                        // `on_file` excludes both, so there is nothing to do
                        // here.  There used to be a "TAPE SUPPORT IS NOT BUILT
                        // YET" notice on this branch, left behind when tape
                        // support was built -- an unreachable message that was
                        // also untrue.
                        default: ;
                        endcase
                    end
                end
            end

            // --- save on leave -----------------------------------------------
            // Placed after the key handling, and before the holds, so a hold's
            // own save (which carries every change) wins and clears the flag.
            in_set_q <= in_set;
            if (in_set_q && !in_set && set_dirty) begin
                set_dirty <= 1'b0;
                set_save  <= 1'b1;
                msg       <= MSG_SAVED;
                msg_timer <= 27'd40_000_000;
            end

            // --- blind display recovery -------------------------------------
            // Bit 13 is HDMI TV or PC MONITOR (DVI), bit 4 480p or 576p: each
            // S2 hold or DISPLAY press steps to the next of their four
            // combinations, and saves it, so it survives a power cycle.
            //
            // It also closes the menu, because the press that began the hold
            // will have opened it -- and on a blank display that would leave
            // the machine taking keystrokes into a menu nobody can see.
            // S2 held, or the DISPLAY button: the next of the four modes,
            // {bit 13, bit 4} counting 00 HDMI 480p, 01 HDMI 576p, 10 MONITOR
            // 480p, 11 MONITOR 576p (owner, 2026-11-08: S2 does what the
            // button does).
            if ((vid_cycle || vid_next) && !booting) begin
                {settings[13], settings[4]} <= {settings[13], settings[4]} + 2'd1;
                set_save  <= 1'b1;
                set_dirty <= 1'b0;
                // Leave the menu OPEN, on the row this just changed.  The
                // overlay only draws while the menu is open, so closing it
                // would hide the one message that says whether the mode landed
                // on has audio -- and losing the sound silently is exactly the
                // trap this is here to avoid.  Landing on the row also makes
                // any further press act on that setting and nothing else.
                menu_open <= 1'b1;
                level     <= L_SET;
                sel       <= S_HDMIMODE;
                msg       <= MSG_VIDMODE;
                msg_timer <= 27'd81_000_000;      // 3 s, long enough to read
            end
            // S1 held: the video standard, 480p NTSC or 576p PAL, the same way
            if (std_cycle && !booting) begin
                settings[4] <= ~settings[4];
                set_save  <= 1'b1;
                set_dirty <= 1'b0;
                menu_open <= 1'b1;
                level     <= L_SET;
                sel       <= S_VIDEO;
                msg       <= MSG_VIDMODE;
                msg_timer <= 27'd81_000_000;
            end
        end
    end

endmodule

`default_nettype wire
