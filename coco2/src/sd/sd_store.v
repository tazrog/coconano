// ---------------------------------------------------------------------------
// sd_store.v -- microSD catalogue, image loader, disk server and settings store
//
// Grew out of cart_store.v, which only knew about .CCC files in the root
// directory.  It now owns everything that touches the card:
//
//   * catalogues four subdirectories into one 128-entry table
//         /CARTS   *.CCC     cartridge images
//         /DISKS   *.DSK     RS-DOS floppy images
//         /TAPES   *.CAS *.WAV   catalogued only; playback is not built yet
//         /ROMS    *.ROM *.CCC   operating-system ROMs (DECB, HDB-DOS, ...)
//     plus any *.CCC left in the root, so cards made for the old layout still
//     work.  Entries are catalogued in that order, so each category occupies a
//     contiguous run of indices and the menu only needs the three boundaries.
//
//   * streams a chosen image into the cartridge window at $C000, or -- for a
//     16 KB image out of /ROMS -- into the BASIC ROM at $8000.
//
//   * mounts one .DSK and answers the WD1793's sector requests from it.  The
//     cluster chain is walked once at mount time into a table of 512-byte
//     sector LBAs, so a sector request afterwards costs exactly one SD read
//     and DECB never notices the difference from a real drive.
//
//   * files whatever the CoCo prints as /PRINTS/PRINTnn.TXT, one a print job
//     (see "the virtual printer").
//
//   * finds the auto-start program: the one file in /AUTO, catalogued after
//     everything else so no list shows it (see "auto start").
//
//   * loads and saves COCO2.CFG, a pre-allocated 512-byte file in the root.
//     Rewriting its first sector in place needs no FAT or directory update,
//     which is what makes persistent settings possible without a FAT32 writer.
//
// Everything is still parsed as bytes arrive; the only buffers are the ones
// that have to exist (catalogue, sector table, one disk sector).
//
// Structure: one FSM.  SPI byte transfer, command issue, sector read and
// sector write are subroutines that return through `ret` / `sec_ret`, so the
// high-level flow reads as a straight sequence.
// ---------------------------------------------------------------------------

`default_nettype none

module sd_store #(
    parameter CART_BASE = 16'hC000,
    parameter CART_MAX  = 32'h4000,     // 16 KB cartridge window
    parameter MAX_ENTRY = 128,
    // The last few catalogue slots belong to /ROMS and nothing else can take
    // them.  /ROMS is scanned LAST, so on a full card the operating system
    // itself was the one thing that fell off the end -- the machine had no
    // BASIC to start on and came up on the menu, with a card that was fine.
    // A cartridge or a disk that does not fit is a row missing from a list;
    // a ROM that does not fit is a machine that will not run.
    parameter ROM_KEEP  = 8,
    // Polls to wait for a sector read's data token: 18 bits, about 340 ms,
    // three times the SD specification's 100 ms read access time.
    parameter [19:0] TOK_SEC = 20'h3FFFF,
    parameter DSK_SECS  = 512,          // 512 x 512 B = 256 KB, any RS-DOS disk
    // How long the printer must be sent nothing before a job is over: 2^26
    // clocks, 2.5 s.  A parameter so a testbench can make it milliseconds.
    parameter PRN_QUIET_W = 26
) (
    input  wire        clk,
    input  wire        rst_n,

    output wire        sd_clk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output reg         sd_cs,
    // Which socket the bus is talking to: 0 = the Tang Nano's own microSD
    // slot, 1 = the carrier board's (CoCo Nano REV 6 J5, the Full CoCo's
    // J5).  The top level steers CS, CLK, MOSI and MISO with it.  Power-up
    // tries slot 0; if that card cannot be brought up -- no card, no answer,
    // no FAT -- it tries slot 1, then each again (BRING_MAX attempts in all,
    // alternating), and stays on whichever came up.
    output reg         slot,

    // --- catalogue ---------------------------------------------------------
    output reg  [7:0]  n_total,        // entries catalogued
    output reg  [7:0]  b_disk,         // first .DSK entry
    output reg  [7:0]  b_tape,         // first tape entry
    output reg  [7:0]  b_rom,          // first /ROMS entry
    output reg  [7:0]  b_cust,         // first /CUSTOM entry: where the menu
                                       // starts listing, /ROMS being the
                                       // machine's own and not a choice
    output reg  [7:0]  b_prn,          // first /PRINTS entry: the PRINTS list
                                       // is b_prn up to n_total
    // {0, entry[6:0], char[2:0]} for the catalogue; {5'b10101, slot[2:0],
    // char} for the name slots -- the folders open (0, 1), STANDARD (2), the
    // drives' disks (4-7); and the menu's labels and the print viewer's page
    // (see the name RAM's map below).
    input  wire [10:0] name_addr,
    output wire [7:0]  name_char,

    // --- actions -----------------------------------------------------------
    input  wire        load_req,       // stream entry `act_idx` into memory
    input  wire        mount_req,      // mount entry `act_idx` on `mount_drv`
    input  wire [1:0]  mount_drv,      // which of the four drives to put it in
    input  wire        tape_req,       // mount entry `act_idx` as the tape
    input  wire        eject_req,      // take the disk out of `mount_drv`
    input  wire        mkdisk_req,     // create a blank .DSK in /DISKS
    // 0 idle, 1 running, 2 made it, 3 could not
    output reg  [1:0]  mk_stat,
    output wire [7:0]  new_num,        // next NEWnn.DSK, as two BCD digits
    // --- subfolders --------------------------------------------------------
    // A folder inside /CARTS, /DISKS or /TAPES is catalogued like a file and
    // can be entered, two levels deep.  Entering one re-scans with that folder
    // standing in for its category's own, so the other categories keep their
    // contents and every catalogue boundary still holds.  /ROMS gets none:
    // the boot ROM has to be where the power-up scan looks for it.
    input  wire        cd_req,         // enter the folder at act_idx
    input  wire        cd_up,          // back out to the folder above
    input  wire        cd_home,        // back to the top of every category
    input  wire [1:0]  cd_cat,         // 0 carts, 1 disks, 2 tapes
    output reg  [1:0]  fold_cat,       // the category the open path is in
    output reg  [1:0]  fold_depth,     // folders deep into it, 0 = its own
    output wire [MAX_ENTRY-1:0] dir_bits,  // catalogue entry is a folder
    output wire        cd_busy,        // a folder change is queued or reading
    output wire        dsk_listed,     // dsk_idx names the resident disk
    output wire [3:0]  drv_listed,     // drv_idxs[n] names drive n's disk
    output reg         tape_listed,    // tape_idx names the tape on the deck

    input  wire        forget_req,     // back to bare Color BASIC
    input  wire        hard_req,       // cold start: reset and clear $0071
    // ROM sets: a folder of /CUSTOM picked off the COCO ROMS list (rset_req,
    // the folder at act_idx), or the card's own /ROMS (rset_req with
    // rset_std).  Saved in COCO2.CFG, then the machine is built again from it
    // as at power-up.  rs_idx/rs_seen: the catalogue entry of the set in use;
    // rs_std: the set in use is /ROMS.
    input  wire        rset_req,
    input  wire        rset_std,
    output reg  [6:0]  rs_idx,
    output reg         rs_seen,
    output wire        rs_std,
    output reg         rs_busy,        // the machine is being built from a set
    input  wire [6:0]  act_idx,
    // Rename act_idx.  The name comes as eight CoCo matrix positions (1-26 A-Z,
    // 32-41 0-9, 0 = no character, which pads with spaces).  Only the eight
    // NAME bytes of the directory entry are rewritten, so the extension, the
    // attributes, the cluster and the size all stay as they were.
    input  wire        ren_req,
    input  wire [47:0] ren_keys,
    output reg         ren_ok,         // pulse: written
    output reg         ren_err,        // pulse: not written
    output reg         ren_why,        // with ren_err: 0 name in use, 1 not found

    output reg         busy,           // a load is running; hold the 6809
    output reg  [15:0] wr_addr,        // into main RAM
    output reg  [7:0]  wr_data,
    output reg         wr_en,
    output reg  [13:0] rom_addr,       // into the BASIC ROM
    output reg         rom_we,

    output reg         decb_loaded,    // the image in the window is a disk ROM
    // "DK" in the image's first two bytes: the signature Color BASIC's cold
    // start looks for at $C000 to decide a cartridge autostarts itself.  Any
    // ROM carrying it is a DOS, whatever its banner says, and a DOS must never
    // be given the cartridge interrupt -- see the CB1 comment in coco2_top.
    // decb_loaded cannot answer that question: it matches the literal string
    // "DISK EXTENDED", so any other DOS, or a patched or renamed Disk BASIC,
    // reads as "not a disk ROM" and loses the guard.
    output reg         dk_sig,

    // --- settings ----------------------------------------------------------
    input  wire [15:0] set_data,       // current settings, to be saved
    input  wire        set_save,       // pulse: write them to COCO2.CFG
    output reg  [15:0] set_loaded,     // settings read back at power-up
    output reg         set_valid,      // ... and they were a valid file
    output reg         set_present,    // COCO2.CFG exists on the card

    // writing a disk sector back to the card
    input  wire        secw_req,
    output reg         secw_ack,
    output reg         secw_err,
    // CSAVE: decoded bytes arriving from tape_record, and a flag saying the
    // motor has been quiet long enough that the last part-block should go out.
    input  wire        rec_stb,
    input  wire [7:0]  rec_byte,
    input  wire        rec_idle,
    output wire        rec_armed,      // the scratch file is mounted
    output wire        rec_busy,       // a recorded window is not on the card yet

    input  wire        wbuf_we,        // the FDC filling the buffer from the CPU
    input  wire [7:0]  wbuf_addr,
    input  wire [7:0]  wbuf_data,
    // A file out of /ROMS that turns out not to be a disk ROM is not a
    // cartridge either -- an 8 KB Extended Color BASIC in the cartridge window
    // is autostarted by the CoCo and runs out of context.  Reporting it here
    // lets the top level forget the cartridge, which leaves the machine on its
    // built-in BASIC: the same place the menu's BASIC entry lands.
    output reg         rom_nocart,
    // The BASIC window is empty in the bitstream -- Color BASIC is not ours to
    // ship -- so one has to come off the card before the CPU can run at all.
    // `busy` does two jobs: it owns port A of the RAM for the loader, and it
    // holds the CoCo in reset while that happens.  A mount needs only the
    // first -- one byte, to clear DECB's transfer flag -- so it raises this
    // alongside `busy` to say "RAM port only, do not reset".  Mounting a disk
    // used to warm-restart the machine, which is not wanted.
    output reg         busy_wronly,
    // A strobe in the clock right after E falls.  While the CoCo is RUNNING
    // (busy_wronly), the mount tail's one RAM write waits for it: the 6809
    // has just finished its bus cycle and will not touch RAM again for at
    // least a dozen clocks, so taking port A for the two clocks the write
    // needs cannot cost it a read or a write.  Tie high where nothing runs.
    input  wire        wr_slot,
    output reg         bas_ok,         // a 16 KB ROM has been loaded into it

    // --- disk service, to the WD1793 ---------------------------------------
    input  wire        sec_req,
    input  wire [7:0]  sec_track,
    input  wire [7:0]  sec_sector,
    input  wire [1:0]  sec_drive,
    output reg         sec_ack,
    output reg         sec_err,
    output reg         dsk_mounted,    // the resident map is valid
    output reg  [6:0]  dsk_idx,        // catalogue entry the map belongs to
    output reg  [3:0]  drv_have,       // which of the four drives hold a disk
    output wire [27:0] drv_idxs,       // and which entry each holds, drive 3 first
    output reg  [1:0]  cur_drv,        // whose map is resident right now
    output wire [9:0]  dsk_secs,       // sectors the mount mapped; 0 = never ran
    input  wire [7:0]  buf_addr,
    output wire [7:0]  buf_data,

    // --- tape ---------------------------------------------------------------
    // Sequential only, so no sector table: the cluster chain is walked as it
    // plays.  The 256-byte window shares the disk's buffer -- a tape and a
    // floppy are never in the same drive.
    output reg         tape_mounted,
    output reg  [6:0]  tape_idx,
    output reg  [31:0] tape_size,
    input  wire        tape_need,      // pulse: fetch the window at tape_pos
    input  wire [31:0] tape_pos,
    output reg         tape_ready,
    // The tape's head, shared by playing and recording as on a cassette:
    // where a recording made now starts, a pulse each time the player
    // moves it, a request to wind it to the start, and the winding itself.
    input  wire [31:0] tape_head,
    input  wire        tape_moved,
    input  wire        tape_rew_req,
    input  wire        tape_end_req,   // wind it on past the last recording
    output wire        tape_atend,     // the head is at (or past) that end
    output reg         tape_seek,
    output wire [31:0] tape_seek_pos,
    input  wire [7:0]  tape_addr,

    // --- the virtual printer ------------------------------------------------
    // Bytes the CoCo sent to its printer, from printer_rx, and the printer's
    // BUSY line back to PIA1 PB0, which holds BASIC while a job's file is
    // being opened, written or closed.  See "the virtual printer" below.
    input  wire        prn_stb,
    input  wire [7:0]  prn_byte,
    output wire        prn_busy,
    // The menu is showing PRINTS: someone wants to read what was printed, so
    // a job ends after an eighth of the usual quiet (0.3 s, not 2.5) and is
    // in the list at once rather than a few seconds after it was opened.
    input  wire        prn_look,

    // The menu's print viewer.  view_req asks for 512-byte page `view_page`
    // of catalogue entry act_idx, which lands in names[1536-2047] -- the
    // printer's own buffer, free whenever no job is open -- where the overlay
    // reads it through name_addr.  view_len is how many of those bytes are
    // the file's, view_more whether a page follows.  view_ready drops at a
    // request, and again if a print job opens (it writes into the same
    // buffer), and rises when the page is in.
    input  wire        view_req,
    input  wire [7:0]  view_page,      // 0-255: 128 KB, a print job's most
    output reg         view_ready,
    output reg  [9:0]  view_len,
    output reg         view_more,

    // --- card state --------------------------------------------------------
    // --- auto start -----------------------------------------------------------
    // The file in /AUTO: its entry, what it is (0 cartridge, 1 disk, 2 tape:
    // the extension's first two letters, DS or CA/WA, anything else is a
    // cartridge), whether it is machine code (the extension ends in M: LOADM
    // rather than RUN), and its name, six bits a character ({b6, b4-b0}, see
    // autostart.v).  au_ready from the end of the power-up scan until a
    // re-scan moves the catalogue.  tape_req with au_go is the auto-start
    // tape, which is not remembered as the last tape.
    output reg         au_ready,
    output reg  [6:0]  au_idx,
    output reg  [1:0]  au_kind,
    output reg         au_ml,
    output reg  [47:0] au_name,
    input  wire        au_go,

    // --- card state --------------------------------------------------------
    output reg  [3:0]  status,
    output reg  [3:0]  err
);

    // status codes surfaced on screen
    localparam ST_INIT=4'd1, ST_CMD0=4'd2, ST_CMD8=4'd3, ST_ACMD=4'd4,
               ST_OCR =4'd5, ST_BLEN=4'd6, ST_MBR =4'd7, ST_VBR =4'd8,
               ST_DIR =4'd9, ST_RDY =4'd10, ST_LOAD=4'd11, ST_MNT=4'd12,
               ST_SAVE=4'd13, ST_MK  =4'd14, ST_ERR=4'd15;

    localparam E_NONE=4'd0, E_CMD0=4'd1, E_ACMD41=4'd2, E_R1=4'd3,
               E_TOKEN=4'd4, E_FS=4'd5, E_NOFILE=4'd6, E_WRITE=4'd7,
               // 8 was E_BIG, which nothing raised.  9 was E_NOCFG, "no
               // COCO2.CFG on the card", which nothing can report any more:
               // a save with no file creates one.

               // creating a file: no run of free clusters long enough, and
               // no usable end-of-directory slot to publish it in
               E_NOROOM=4'd10, E_NOSLOT=4'd11;

    // --- SPI ---------------------------------------------------------------
    reg        fast;
    reg  [7:0] tx_data;
    reg        tx_start;
    wire [7:0] rx_data;
    wire       spi_busy, spi_done;

    sd_spi spi (
        .clk(clk), .rst_n(rst_n), .fast(fast),
        .tx_data(tx_data), .tx_start(tx_start), .rx_data(rx_data),
        .busy(spi_busy), .done(spi_done),
        .sck(sd_clk), .mosi(sd_mosi), .miso(sd_miso)
    );

    // --- catalogue: 128 entries x 8 characters --------------------------------
    // Eight, not sixteen: a FAT short name is eight characters and the old
    // sixteen-wide layout spent half the RAM storing spaces.
    // Entries 0-127 are the catalogue.  After them, two more: the names of the
    // folders open (level 1, level 2), copied in as each one is entered so the
    // title bar can name it after the list has been replaced by its contents.
    // 2048 x 8 is still one block RAM, as 1024 x 8 was.
    //
    // The whole RAM, as tools/gen_menu_text.py lays it out:
    //    0-1023     the catalogue
    //    1024-1343  the menu's home-page labels, 32 bytes a row
    //    1344-1407  the name slots, 8 bytes each
    //    1408-1535  the SETTINGS labels, 16 bytes a row
    //    1536-2047  the printer's buffer, and the print viewer's page
    // The labels and STANDARD (slot 2) are in the bitstream, from
    // menu_text.hex; nothing writes them.  Every region's address is bits
    // side by side, so no reader needs an adder.
    reg [7:0] names [0:2047];
    initial $readmemh("menu_text.hex", names);
    reg [10:0] nm_waddr;
    // Name slots, at names[1344 + slot*8]: 0 and 1 the folders open (level
    // 1, level 2), 2 "STANDARD" (the ROM list's row for /ROMS), 4-7 the disk
    // in drives 0-3.  The drive's copy is what lets the DRIVE row name a disk
    // mounted from another folder, whose catalogue entry is no longer in the
    // list.
    //
    // A name is copied out of the catalogue into its slot through the read
    // port, borrowed from the overlay for eight clocks.
    reg        cdn_on;
    reg [3:0]  cdn_c;
    reg [6:0]  cpy_src;                // catalogue entry to copy from
    reg [2:0]  cpy_slot;               // slot to copy into
    reg        cpy_cd;                 // a folder change: re-scan afterwards
    reg [3:0]  dn_pending;             // drives whose name slot needs a copy
    wire [1:0] dn_k = dn_pending[0] ? 2'd0 : dn_pending[1] ? 2'd1
                    : dn_pending[2] ? 2'd2 : 2'd3;
    wire [10:0] nm_raddr;
    reg [7:0] nm_wdata;
    reg       nm_we;
    reg [7:0] name_q;

    always @(posedge clk) begin
        if (nm_we) names[nm_waddr] <= nm_wdata;
        name_q <= names[nm_raddr];
    end
    assign name_char = name_q;

    // Where each entry starts on the card, and how long it is.  Caching this
    // during the scan is what removes the old design's second directory pass:
    // a load is now a table lookup followed by a straight cluster walk.
    reg [31:0] meta_clust [0:MAX_ENTRY-1];
    reg [31:0] meta_size  [0:MAX_ENTRY-1];
    reg [31:0] mc_q, ms_q;
    reg [6:0]  meta_raddr;
    reg        meta_we;
    reg [6:0]  meta_waddr;
    // Bit 31 of a size is "this is a tape CSAVE may record into".  No image
    // this machine loads comes within a factor of a thousand of 2 GB, so the
    // bit is free, and keeping the flag here costs no block RAM -- where a
    // register per entry would have cost 64 flops and a 64-way mux.
    reg        meta_scr;
    // ... and bit 30 "this is one of the BLANK0-9 tapes", which is renamed to
    // TAPEnn once something has been saved on it.
    reg        meta_blank;

    reg [31:0] dclust, dsize;
    always @(posedge clk) begin
        if (meta_we) begin
            meta_clust[meta_waddr] <= dclust;
            meta_size [meta_waddr] <= {meta_scr, meta_blank, dsize[29:0]};
        end
        mc_q <= meta_clust[meta_raddr];
        ms_q <= meta_size [meta_raddr];
    end

    // --- mounted disk: LBA of every 512-byte sector of the image -------------
    reg [31:0] dsk_lba [0:DSK_SECS-1];
    reg [9:0]  dl_waddr, dl_raddr;
    reg [31:0] dl_wdata, dl_q;
    reg        dl_we;

    always @(posedge clk) begin
        if (dl_we) dsk_lba[dl_waddr] <= dl_wdata;
        dl_q <= dsk_lba[dl_raddr];
    end

    // --- one disk sector, 256 bytes -----------------------------------------
    // A block RAM, the one coco_charrom's single dual-port block freed: as
    // distributed RAM it was 32 RAM16s, about 190 logic cells.  Not in the
    // Monitor edition, whose 720p line buffer (dvi720.v) has that block.
`ifdef MONITOR720
    reg [7:0] dbuf [0:255];
`else
    (* syn_ramstyle = "block_ram" *) reg [7:0] dbuf [0:255];
`endif
    // A .DSK sector is 256 bytes and an SD sector is 512, so rewriting one
    // means putting the other half back unchanged.  dbuf holds the CPU's new
    // data, so the untouched half is read into here first.  Distributed RAM:
    // the block RAM is entirely spoken for.
    reg [7:0] obuf [0:255];
    reg [7:0] ob_q;
    reg       ob_we;
    reg [7:0] ob_waddr, ob_wdata;
    reg [8:0]  didx;
    always @(posedge clk) begin
        if (ob_we) obuf[ob_waddr] <= ob_wdata;
        ob_q <= obuf[didx[7:0]];
    end
    reg [7:0] rbuf_addr, rbuf_data;
    reg       rbuf_we;
    reg [7:0] db_q;
    reg [7:0] db_waddr, db_wdata;
    reg       db_we;

    // One read port, shared: the drive owns it unless a tape is playing.
    // While a disk sector is being written the buffers are addressed by the
    // byte about to go out, not by the FDC.
    reg        secw_pending, wr_disk;
    reg        wr_meta;                // a FAT or directory read-modify-write
    wire [7:0] db_raddr = (wr_disk || wr_meta) ? didx[7:0]
                        : tape_mounted ? tape_addr : buf_addr;

    always @(posedge clk) begin
        if (db_we) dbuf[db_waddr] <= db_wdata;
        else if (wbuf_we) dbuf[wbuf_addr] <= wbuf_data;
        else if (rbuf_we) dbuf[rbuf_addr] <= rbuf_data;
        db_q <= dbuf[db_raddr];
    end
    assign buf_data = db_q;

    reg        tape_scratch;           // the mounted tape may be recorded into
    assign rec_armed = tape_mounted && tape_scratch;
    // Never write past the end of the scratch file: beyond it lies whatever
    // else is on the card.
    reg [31:0] rec_pos;
    wire rec_room = (rec_pos + 32'd256) <= tape_size;

    // --- volume geometry ----------------------------------------------------
    reg [31:0] part_lba, fat_begin, cluster_begin, root_cluster, fat_size;
    reg [31:0] tot_sec;                // sectors in the volume, VBR offset 32
    reg [15:0] fsinfo_sec;             // FSInfo sector number, VBR offset 48
    reg [15:0] reserved;
    reg [7:0]  spc, nfats;
    reg        ccs;

    // --- streaming ----------------------------------------------------------
    reg [31:0] lba;
    reg [3:0]  phase;
    localparam PH_MBR=4'd0, PH_VBR=4'd1, PH_DIR=4'd2, PH_FAT=4'd3,
               PH_FILE=4'd4, PH_CFG=4'd5, PH_SEC=4'd6, PH_HDR=4'd7,
               PH_NONE=4'd8, PH_WSEC=4'd9,
               // hunting the FAT for free clusters, and reading a whole
               // sector in so a few bytes of it can be changed
               PH_FSCAN=4'd10, PH_RMW=4'd11,
               // walking /TAPES for the entry of a tape to rename
               PH_REN=4'd12,
               // a page of a print file, into names[1536 + byte]
               PH_VIEW=4'd13;

    // --- directory entry under construction ---------------------------------
    reg [7:0]  dname [0:10];
    reg [7:0]  dattr;
    reg        eval;
    // "CSAVE   CAS" in an 8.3 directory entry
    wire is_csave = (dname[0]=="C") && (dname[1]=="S") && (dname[2]=="A")
                 && (dname[3]=="V") && (dname[4]=="E") && (dname[5]==" ")
                 && (dname[6]==" ") && (dname[7]==" ") && (dname[8]=="C")
                 && (dname[9]=="A") && (dname[10]=="S");
    // ... and BLANK0.CAS to BLANK9.CAS, the ten blank tapes the SD card tool
    // puts on a card.  Any of them can be recorded into, so a user is not
    // limited to one CSAVE at a time and renaming it on a PC afterwards.
    wire is_blank = (dname[0]=="B") && (dname[1]=="L") && (dname[2]=="A")
                 && (dname[3]=="N") && (dname[4]=="K")
                 && (dname[5] >= "0") && (dname[5] <= "9")
                 && (dname[6]==" ") && (dname[7]==" ") && (dname[8]=="C")
                 && (dname[9]=="A") && (dname[10]=="S");
    reg        dir_end;

    reg [7:0]  found;
    reg [6:0]  commit_idx;             // entry the name writes below belong to
    reg [2:0]  stage;                  // 0 root, 1 carts, 2 disks, 3 tapes, 4 roms
    reg [4:0]  nw_cnt;
    reg        nw_active;
    reg [31:0] sub_clust [0:6];        // 5 is /PRINTS, 6 /AUTO
    reg [6:0]  sub_have;
    // /AUTO is walked once, at the end of the power-up scan, and its file is
    // catalogued past n_total, where no list reaches.  au_done keeps every
    // later scan out of it: they rebuild the lists, not the power-up.
    reg        au_done, au_found;
    reg [31:0] cfg_clust;

    // --- subfolders ----------------------------------------------------------
    // The open path is held as clusters, which is what the scan needs, so
    // going up a level is a pointer moving rather than a directory walk.
    // Two levels below a category folder.  FAT32 clusters are 28 bits.
    reg [MAX_ENTRY-1:0] is_dir_v;
    assign dir_bits = is_dir_v;
    reg [27:0] ov_clust [0:1];
    reg [1:0]  cd_cat_q;
    reg [6:0]  cd_idx;
    reg        cd_pending, cdup_pending, cdhome_pending;
    reg        cd_scan;                // a folder change is being served
    assign cd_busy = cd_pending || cdup_pending || cdhome_pending || cd_scan;
    // The folder /TAPES is currently listed from, and the one the tape on the
    // deck came out of.  The BLANKn -> TAPEnn rename writes into the tape's
    // own folder, and the free TAPEnn number is only known for the folder
    // listed -- so it renames only when the two are the same.
    reg [27:0] tdir_cur, tape_dir;

    // The ROM chosen from the COCO ROMS folder is remembered by its first
    // cluster rather than its catalogue index, because the index moves the
    // moment a file is added anywhere earlier on the card.  The cluster is
    // matched during the scan itself, while the directory entry is still in
    // registers, so no second read port on the name RAM is needed.
    // No boot ROM is kept.  The machine is built from /ROMS at every power-up
    // and a custom ROM is a choice for this session only, so there is nothing
    // to remember and nothing that can go stale: bytes 10-13 of COCO2.CFG are
    // written as zero and never read.
    // --- what is in the drives and on the deck, kept across a power cycle ---
    // A record each for drives 0-3 and the tape (4), eight bytes at record*8:
    // the file's first cluster (bytes 0-3, 0 = nothing) and the first cluster
    // of the folder it was picked from (bytes 4-7), little endian.  Kept in a
    // 64-byte distributed RAM that IS COCO2.CFG bytes 64-127, so the settings
    // writer sends it straight out (W_DATA, by didx) and the reader puts it
    // straight back (PH_CFG): no 40-byte mux of registers, which this part
    // has no room for.  Both ports are addressed by didx; nothing else uses
    // didx while the records are being read or written (H_REC*, H_RR*).
    //
    // Mounting a disk, picking a tape and EJECT DISK rewrite the record
    // (mw_*, served from idle in H_RECW) and save the file.  At power-up,
    // once the machine is built, each record's folder is listed as if it had
    // been opened in the menu (H_CDSCAN with the folder as the open one), the
    // file is looked for there by its first cluster (rr_hit), and if it is
    // still there it is mounted the ordinary way -- so its name, its stars
    // and everything else follow as for a menu pick.  A file gone from its
    // folder is simply not mounted: a remembered cluster is never used
    // without being found again, because another file may own it now.  The
    // SD card program clears bytes 18 up whenever it writes the settings,
    // which is when files move.  Bytes 14-17, the old one-tape memory, are
    // written as zero.
    reg [7:0]  mrec [0:63];
    integer    mi;
    initial for (mi = 0; mi < 64; mi = mi + 1) mrec[mi] = 8'h00;
    reg        mr_we;
    reg [5:0]  mr_wa;
    reg [7:0]  mr_wd, mr_q;
    always @(posedge clk) begin
        if (mr_we) mrec[mr_wa] <= mr_wd;
        mr_q <= mrec[didx[5:0]];
    end
    reg        mw_pending;             // a record to rewrite
    reg [2:0]  mw_rec;                 // ... this one
    reg [27:0] mw_file, mw_dir;        // ... with these
    wire [63:0] mw_all  = {4'd0, mw_dir, 4'd0, mw_file};
    wire [7:0]  mw_byte = mw_all[{didx[2:0], 3'b000} +: 8];
    reg [27:0] ddir_cur;               // the folder /DISKS is listed from
    reg        rr_ok;                  // COCO2.CFG was good: restore from it
    reg        rr_on;                  // restoring, record rr_k
    reg        rr_ph;                  // 0 read and list it, 1 mount it
    reg [2:0]  rr_k;
    reg [63:0] rr_sh;                  // the record read: file [27:0], folder [59:32]
    reg        rr_hit;                 // ... found in its folder
    reg [6:0]  rr_idx;                 // ... at this entry
    // HARD RESET keeps what is in the drives: the reload of the disk ROM that
    // follows must not empty them as any other non-DECB load does.
    reg        hard_keep;
    // The ROM set: the first cluster of a folder in /CUSTOM, in COCO2.CFG
    // bytes 10-13 (which held a boot ROM's once, and were zero since), or 0
    // for /ROMS.  The power-up scan walks that folder in place of /ROMS and
    // builds the machine from it the same way -- the ranked BASIC, the
    // Extended half, the disk ROM.  Its first entry must be "." -- every
    // folder's is -- or the cluster is stale (the folder went, or it is an
    // old card's boot ROM file) and /ROMS is walked after all (rs_bad).
    reg [27:0] rs_clust, cfg_rs;
    reg        rs_bad, rs_walk, rs_first, rs_new, rs_rebuild;
    reg        rset_pending, rset_stdq;
    reg [6:0]  rset_ix;
    assign rs_std = (rs_clust == 28'd0) || rs_bad;
    wire rs_go    = (stage == 3'd3) && (rs_clust != 28'd0) && !rs_bad;
    wire rs_block = (stage == 3'd4) && rs_walk && (rs_first || rs_bad);
    // The best thing in /ROMS to try as an operating system.  Ranked, because
    // "the first one in the folder" picks a cartridge ROM on a card that has
    // one listed before the BASIC:
    //   3  named COCOBAS -- what the SD card tool writes stock BASIC as
    //   2  16 KB or bigger: Extended and Color BASIC together
    //   1  8 KB: Color BASIC on its own, or the Extended half on its own
    reg [1:0]  bas_rank;
    reg [6:0]  bas_idx;
    // A Color BASIC on its own is half a machine too: Disk BASIC and much
    // else needs Extended BASIC at $8000.  A card that keeps its halves as
    // separate files says which is which by name, because a directory entry
    // is all the scan has to go on -- EXTBAS11.ROM, EXTBAS.ROM, EXT*.
    reg        ext_found;
    reg [6:0]  ext_idx;
    reg        dk_found;               // /ROMS holds a disk ROM
    reg [6:0]  dk_idx;                 // ... and this is its catalogue entry
    reg        big_found;              // /ROMS holds a BASIC + disk ROM file
    reg [6:0]  big_idx;
    reg        comb_on;                // ... and that is what the machine runs
    reg        tape_auto;              // this mount is the power-up one
    reg        cfg_done;               // settings already read this power-up

    reg [31:0] cur_cluster, next_cluster, file_size, bytes_done;
    reg [7:0]  sec_in_clust;
    reg        to_rom;                 // this load goes to the BASIC ROM
    reg        to_half;                // ... into its top half, $A000
    reg [7:0]  vec_hi;                 // the high byte of this image's last word
    reg [1:0]  ecb_sig;                // this image begins "EX": it is Extended
    reg [1:0]  rl_mode;                // re-load this file: 1 at $8000, 2 at $A000
    reg        ecb_ok;                 // $8000 holds Extended BASIC
    // What the boot ROM WOULD become, held until the file has streamed and
    // said what it is.  A half of the BASIC must not take the place of a
    // disk ROM: see H_COLD2.
    //
    // The cluster is NOT stashed: `meta_raddr` is written only in the H_IDLE
    // dispatch, and a load runs from H_LOADW to H_COLD2 without passing
    // through idle, so `mc_q` still holds this file's first cluster when the
    // decision is made.  A 32-bit copy of it cost ~160 CLS on a part that had
    // 31 cells left.
    reg        boot_after;             // the disk ROM still has to go on top
    // What goes on top of the BASIC is the card's own disk ROM, `dk_idx`, and
    // only that.  Nothing is chosen and nothing is remembered.

    // --- pending work -------------------------------------------------------
    // Requests are latched rather than acted on directly: they can arrive at
    // any time, and the FSM is usually in the middle of something.
    reg        load_pending, mount_pending, save_pending, secr_pending;
    reg        view_pending;           // a print page asked for
    reg [6:0]  view_idx;
    reg [17:0] view_last;              // the file's last byte: page, offset
    reg [7:0]  view_pg;
    // CSAVE recording.  Bytes land in the shared sector buffer 256 at a time
    // and each full block is written into the mounted scratch file, which is
    // recognised by name so a real tape can never be overwritten.
    reg        rec_pending, rec_write;
    reg [7:0]  rec_idx;
    // A full window waiting to be written, or being written: until it is on
    // the card, dbuf still holds it, so tape_record holds back its made-up
    // leader and $3C (the only bytes that come faster than the card).
    // It has to be up in the very clock the window's last byte arrives: the
    // recorder sends one burst byte a clock, so a hold that only follows
    // rec_pending let one more byte through, onto byte 0 of the full window.
    assign rec_busy  = rec_pending || rec_write
                    || (rec_stb && rec_armed && (rec_idx == 8'hFF));
    reg        rec_follow;             // the tape has played since: start at its head
    reg        rec_fill;               // padding the last window out with leader
    reg        tseek_want, tseek_rew;  // wind the player: to rec_pos, or to 0
    // F8: the tape wound on past its last recording.  The windows are read
    // from the start, each looked at as it comes in, until two in a row are
    // all zero: that is where the recordings stop.  (A recording's last
    // window is padded out with leader, and only $55 leader goes between its
    // blocks, so it never holds 512 zeros running; one blank window can be
    // the gap an earlier F8 left between two files.)  The head goes on the
    // second, the first left blank between -- or to 0, on a blank tape.
    reg        tend_want, tend_on, tend_nz, tend_z;
    reg [31:0] tape_first, tape_want;
    wire [31:0] tend_next = tape_want + 32'd256;   // the window after
    // The same walk is made, quietly (tend_q: the head left where it is),
    // when a recordable tape is mounted, for `tape_last`: the end of the
    // last recording, in windows.  The menu shows ">>>" once the head is
    // there.  Each window recorded past it moves it on; for a game's tape it
    // is the file's end.
    reg        tend_q;
    reg [21:0] tape_last;
    assign tape_atend = (tape_head[29:8] >= tape_last);
    assign tape_seek_pos = rec_pos;
    reg        w_half;
    reg        tapem_pending, taper_pending, hard_pending;
    reg [6:0]  tapem_idx;
    reg [6:0]  pending_idx, mount_idx;
    reg [1:0]  mount_into;             // drive the pending mount is for
    reg [7:0]  req_track, req_sector;
    reg [1:0]  req_drive;
    // One sector of cache, which exists for one reason: DECB gives up on a
    // slow read and retries the SAME sector, and the retry is as slow as the
    // first, so it never converges -- the first DIR after power-up freezes
    // and any reset cures it, because by then the card is warm.  The sector
    // it abandoned is already sitting in dbuf, read correctly while DECB was
    // losing patience, so the retry is answered from there in microseconds
    // and even DECB's shortest wait is satisfied.
    //
    // Identified by its place in the sector map rather than its LBA: eleven
    // bits instead of thirty-two, and it is the same comparison sec_ok makes.
    reg        sec_have;               // dbuf holds the sector named below
    reg        sec_fetch;              // ... and a fetch for it is in flight
    reg [10:0] sec_ci;                 // {tbl_index, want_half}
    reg [1:0]  sec_cd;                 // the drive it belongs to

    // --- four drives ---------------------------------------------------------
    // Only ONE sector map is resident.  dsk_lba is 512 x 32 bits of block RAM
    // and the device has 46 blocks, all 46 in use -- so a second map, let
    // alone three, does not exist to be had.
    //
    // A drive is therefore just a catalogue index plus a bit saying it holds
    // something, and switching drives rebuilds the map by walking the cluster
    // chain again.  That walk is much cheaper than it sounds: a 161 KB image on
    // a card with 4 KB clusters is 40 clusters, whose FAT entries all sit in a
    // single 512-byte FAT sector, so a switch costs a handful of SD reads.
    // RS-DOS waits for sector service anyway, and the worst case -- BACKUP,
    // which alternates drives every sector -- pays it once per sector and
    // still finishes, because a sector read it already waits milliseconds for
    // is not made qualitatively slower by doing two more.
    //
    // Each drive's disk is also held by its first cluster and size, and a
    // drive switch re-maps from those.  Re-reading the catalogue at the
    // drive's index is not safe once folders exist: a folder change re-numbers
    // the catalogue, and drive 1 would be re-mapped onto whatever image now
    // sat at its old position -- and DECB would write into it.  The index is
    // kept only to show the name and the stars, and is found again by cluster
    // whenever the catalogue is rebuilt (drv_lst says it was).
    reg [6:0]  drv_idx [0:3];
    assign drv_idxs = {drv_idx[3], drv_idx[2], drv_idx[1], drv_idx[0]};
    reg [27:0] drv_clust [0:3];
    // 20 bits, saturating: the map stops at 256 KB whatever the file says,
    // and the low byte (the JVC header length) is always exact.
    reg [19:0] drv_size [0:3];
    reg [3:0]  drv_lst;
    assign drv_listed = drv_lst;
    assign dsk_listed = drv_lst[cur_drv];
    // What a mount maps: the catalogue entry just chosen, or on a drive
    // switch the drive's own disk.
    reg        remap;                  // this mount is a drive switch
    wire [31:0] mnt_clust = remap ? {4'd0, drv_clust[cur_drv]} : mc_q;
    wire [31:0] mnt_size  = remap ? {12'd0, drv_size[cur_drv]} : ms_q;

    // --- creating a file -----------------------------------------------------
    // The card has been read-only in structure until now: settings are saved by
    // rewriting COCO2.CFG's first sector in place, which needs no FAT and no
    // directory update, and that is exactly why the file had to exist already.
    // Everything the machine could not do by itself -- make a blank disk, save
    // its own settings on a fresh card -- reduces to one missing operation,
    // which is this.
    //
    // Deliberately simple, in three ways, because each of them removes a whole
    // class of state this design has nowhere to keep:
    //
    //   * CONTIGUOUS clusters only.  A run of `mk_need` free entries is found
    //     in one forward pass of the FAT, so the chain is an ascending
    //     sequence and can be generated arithmetically rather than stored.  A
    //     fragmented card can refuse; it says so rather than half-doing it.
    //   * The directory slot is the END-OF-DIRECTORY entry found during the
    //     power-up scan, so finding it costs no walking logic at all -- the
    //     scan already reads every entry.
    //   * Data is a fill byte, not a payload.  A blank RS-DOS disk is 161280
    //     bytes of $FF and nothing else, which is the only content anything
    //     here needs to write.
    reg [7:0]  mk_name [0:10];         // the 8.3 name, space padded
    reg [31:0] mk_size;
    reg [7:0]  mk_fill;
    reg [15:0] mk_need;                // clusters
    reg [31:0] mk_first;               // first cluster of the run found
    reg [31:0] mk_lba;                 // data sector being filled
    reg [15:0] mk_cl_left;             // clusters of it still to fill
    reg [7:0]  mk_sec_in;              // sector within the current cluster
    reg [31:0] mk_dlba;                // directory sector holding the slot
    reg [8:0]  mk_doff;                // byte offset of the slot within it
    reg        mk_pending;             // a creation was asked for
    reg        mk_cfg;                 // ... and it is COCO2.CFG, not a disk
    reg        mk_busy;                // one is running
    reg        rescan;                 // the scan running is a re-scan

    // FAT hunt
    reg [31:0] fat_sec;                // sector index within one FAT copy
    reg [31:0] fat_cbase;              // lba of the FAT copy being written
    reg [31:0] fs_clust;               // cluster the entry being read describes
    reg [31:0] fs_val;
    reg [15:0] fs_run;                 // free entries in a row so far
    reg        fs_done;
    reg [7:0]  fat_copy;

    // Which source W_DATA sends from.  wr_disk used to be the only choice and
    // is kept, because the disk path also uses it to steer the buffer read
    // address and the phase.
    localparam WM_CFG=3'd0, WM_DISK=3'd1, WM_FAT=3'd2, WM_DIR=3'd3,
               WM_FILL=3'd4, WM_FSI=3'd5,
               WM_PRN=3'd6;            // a printer sector, out of names[]
    reg [2:0]  wmode;

    // Free directory slots, noted as the power-up scan runs past them.
    reg [31:0] cfg_slot_lba, dsk_slot_lba;
    reg [8:0]  cfg_slot_off, dsk_slot_off;
    reg        cfg_slot_have, dsk_slot_have;
    reg [8:0]  ent_off;                // offset of the entry being parsed
    reg [3:0]  nd_d1, nd_d0;           // next free NEWnn number, as digits
    assign new_num = {nd_d1, nd_d0};
    // --- renaming a used blank tape -------------------------------------------
    // CSAVE into BLANK3.CAS and the file becomes TAPE01.CAS (the next number
    // not already on the card), so a saved program is not left under a name
    // that says it is empty, and so the next save goes on a fresh blank rather
    // than over it: a renamed tape is no longer recordable from the next
    // power-up on.  Only the 8.3 directory entry changes -- the clusters, and
    // so the remembered-tape cluster in COCO2.CFG, stay where they are.
    reg [3:0]  nt_d1, nt_d0;           // next free TAPEnn number, as digits
    reg        tape_blank;             // the mounted tape is a BLANKn
    reg        rec_any;                // something was recorded on it
    reg        ren_want, ren_busy, ren_found;

    // --- the virtual printer -------------------------------------------------
    // Every print job becomes one file, /PRINTS/PRINTnn.TXT.  A job starts
    // with its first byte and ends when the printer has been sent nothing for
    // 2^PRN_QUIET_W clocks (2.5 s); a job longer than 256 sectors (128 KB)
    // carries on in the next number.
    //
    // It is NEW BLANK DISK's machinery, reordered so nothing on the card
    // changes until the job is over:
    //
    //   * opening a job only HUNTS the FAT for a contiguous run of free
    //     clusters and keeps it -- mk_first and mk_lba -- writing nothing;
    //   * the job's sectors are written into that run as they fill, at
    //     mk_lba counting up, because the run is contiguous;
    //   * closing it writes the chain for exactly the clusters used into
    //     every FAT, then the directory entry with the real size, then
    //     FSInfo, and re-scans -- the creation tail, unchanged.
    //
    // So a power cut part way through a job leaves no trace at all: its
    // sectors are in clusters the FAT still calls free.  Nothing else can
    // allocate in the meantime -- NEW BLANK DISK, the settings file and both
    // renames (which share mk_*) wait for the job to close.
    //
    // The CoCo is never reset for it, as NEW BLANK DISK does.  BASIC is
    // held on the printer's BUSY line instead, which it polls before and
    // after every character.
    //
    // The 512 bytes being collected live in the catalogue's block RAM,
    // names[1536-2047], which nothing else uses.  The shared sector buffer
    // could not hold them: a program that reads a disk while it prints
    // would have them overwritten by the next sector.
    localparam [7:0]  CR = 8'h0D, LF = 8'h0A;
    reg        prn_open;               // a job is open: a run is reserved
    reg        prn_op;                 // the FSM is busy for the printer
    reg        prn_hold_v;             // a byte waiting to go into the buffer
    reg [7:0]  prn_hold;
    // BASIC ends a line with CR alone, which a PC shows as one long line.
    // The printers it drove fed the paper themselves; this does it with an
    // LF after every CR, and drops an LF the program sent straight after one.
    reg        prn_lf;                 // the LF to follow a CR is owed
    reg        prn_lfdone;             // ... and the last byte stored was it
    reg [9:0]  prn_cnt;                // bytes in the buffer, 0-512
    // The buffer holds bytes the card has not got.  A job that goes quiet
    // part way through a sector has that sector written where it is, and
    // NOT moved past: if the job carries on before it is closed, the next
    // bytes fill the rest of the same sector, which is written again.
    reg        prn_dirty;
    reg [19:0] prn_bytes;              // bytes in this job's file
    reg [8:0]  prn_secs;               // sectors of it written; 256 = full
    reg [PRN_QUIET_W-1:0] prn_quiet;   // clocks since the last byte
    reg        prn_fail;               // no room: drop bytes until it goes quiet
    reg [31:0] prn_slot_lba;           // /PRINTS's end-of-directory slot
    reg [8:0]  prn_slot_off;
    reg        prn_slot_have;
    reg [3:0]  np_d1, np_d0;           // next free PRINTnn number, as digits
    wire prn_end  = &prn_quiet;
    // Quiet long enough for the job to end: the full time, or an eighth of it
    // while the menu is showing PRINTS.
    wire prn_done = prn_end
                 || (prn_look && (prn_quiet[PRN_QUIET_W-1:PRN_QUIET_W-3] != 3'd0));
    // something is owed to a file that is not open yet
    wire prn_want = prn_hold_v || prn_lf || (prn_cnt != 10'd0);
    wire prn_full = prn_secs[8];
    assign prn_busy = prn_hold_v || prn_lf || prn_cnt[9] || prn_op;
    // 128 KB in clusters, for each cluster size: a lookup, not a shift.
    wire [15:0] prn_clusts =
          (spc == 8'd1)   ? 16'd256 : (spc == 8'd2)   ? 16'd128
        : (spc == 8'd4)   ? 16'd64  : (spc == 8'd8)   ? 16'd32
        : (spc == 8'd16)  ? 16'd16  : (spc == 8'd32)  ? 16'd8
        : (spc == 8'd64)  ? 16'd4   : (spc == 8'd128) ? 16'd2 : 16'd0;

    // --- renaming from the menu ----------------------------------------------
    reg        gren_pending, gren_busy, gren_dup, gren_root, ren_nameonly;
    reg [6:0]  gren_idx;
    reg [31:0] gren_clust, gren_size;
    reg        nmatch;                 // this entry's name so far equals the new one
    // Clocks since the drive last touched the buffer.  The CoCo keeps running
    // while the menu is open, and a rename borrows the sector buffer: one that
    // landed while DECB was filling it with a sector to write would put
    // directory bytes on the disk.  So a rename waits for half a second of
    // quiet from the drive first.
    reg [23:0] fdc_quiet;
    wire       fdc_idle = &fdc_quiet;

    function [7:0] ren_name_ch;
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
            ren_name_ch = (c == 6'd0)  ? 8'h20 :
                          (c <= 6'd26) ? (8'h40 + {2'd0, c})
                                       : (8'h10 + {2'd0, c});
        end
    endfunction

    // Which category the entry is in, from the catalogue boundaries, and so
    // which folder to walk.  The cartridge list also holds the card root's
    // loose *.CCC; those are found by the root pass below.
    wire [2:0]  gren_cat = ({1'b0, gren_idx} < b_disk) ? 3'd0
                         : ({1'b0, gren_idx} < b_tape) ? 3'd1
                         : ({1'b0, gren_idx} < b_rom)  ? 3'd2
                         : ({1'b0, gren_idx} < b_cust) ? 3'd3 : 3'd4;
    // A recording in progress owns dbuf.  The player keeps running while CSAVE
    // runs -- the motor is on -- and each window it fetched landed in the same
    // buffer the CSAVE bytes are collected in, overwriting part of the save.
    // The first fetch comes about three seconds in, so only short saves ever
    // came through intact.  Tape reads wait while this is set.
    reg        rec_live;
    reg [2:0]  ren_c;

    // --- mounted geometry ---------------------------------------------------
    reg [7:0]  dsk_hdr;                // JVC header length = filesize mod 256
    reg [7:0]  dsk_spt;                // sectors per track
    reg [9:0]  dsk_nsec;               // sectors in the image (capped)
    // Surfaced on the menu's status row.  Whether the mount ran at all, and how
    // far it got, is otherwise invisible on a machine with no simulator.
    assign dsk_secs = dsk_nsec;
    reg [31:0] first_lba;              // LBA of the image's first sector

    // --- FSM ----------------------------------------------------------------
    localparam
      S_PWRUP=0,  S_PWRUP_W=1,
      S_CMD=2,    S_CMD_W=3,   S_R1=4,  S_R1_W=5, S_EXTRA=6, S_EXTRA_W=7,
      S_SEC=8,    S_TOKEN=9,   S_TOKEN_W=10, S_DATA=11, S_DATA_W=12,
      S_CRC=13,   S_CRC_W=14,
      H_CMD0=15,  H_CMD8=16,   H_A55=17, H_A41=18, H_OCR=19, H_BLEN=20,
      H_MBR=21,   H_VBR=22,
      H_DIRSEC=23, H_DIRNEXT=24, H_DIRFAT=25, H_STAGE=26,
      H_IDLE=27,
      H_FILESEC=28, H_FILENEXT=29, H_FILEFAT=30,
      H_COLD=31,  H_COLD2=32,
      H_CFG=33,   H_LOADW=34,  H_LOADSET=61, H_MNTW=62,
      H_MNT=35,   H_MNTCL=36,  H_MNTFAT=37, H_MNTHDR=38, H_MNTDONE=39,
      H_SECGO=40, H_SECRD=41,  H_SECDONE=42,
      H_SAVE=43,  H_SAVE2=44,
      W_GAP=46,    W_GAP_W=47, W_TOKEN=48, W_TOKEN_W=49,
      W_DATA=50,  W_DATA_W=51, W_CRC=52,   W_CRC_W=53,  W_DATA_P=81,
      W_RESP=54,  W_RESP_W=55, W_BUSY=56,  W_BUSY_W=57, W_END=58, W_END_W=59,
      S_ERROR=60,
      // 61 and 62 are H_LOADSET and H_MNTW above.  The tape states start at 63
      // because everything below is taken -- an earlier version put them at 45
      // and silently aliased the whole settings-write sequence, which set
      // tape_mounted from H_SAVE and handed the drive's sector buffer to the
      // tape reader.  tools/check_states.py now fails the build on a repeat.
      T_MNTW=63, T_MNT=64, T_SEEK=65, T_SEEKFAT=66, T_DONE=67,
      H_MNTRST=68, H_MNTRST2=69, H_HARD=73, H_HARD2=74,
      // the mount records: one rewritten, one read back at power-up
      H_RECW=70, H_RRW=71, H_RRD=72, H_RRGO=75,
      H_SECWGO=77, H_SECWRD=78, H_SECWCMD=79, H_SECWDONE=80,
      T_RECDONE=82,
      H_REMAPDONE=83,
      // creating a file: find free clusters, chain them, fill them, then
      // publish the directory entry
      H_MK=84,      H_MKFSCAN=85,  H_MKFSNEXT=86,
      H_MKFATR=87,  H_MKWRITE=88,  H_MKFATN=89,
      H_MKFILL=90,  H_MKFILLN=91,  H_MKFILLA=96,
      H_MKDIRR=92,
      H_MKRESCAN=94, H_MKDONE=95,
      H_MKFSIR=97,  H_MKCHK=99,
      // renaming a used blank tape: find its entry, rewrite it, fix the menu
      R_START=100, R_SEC=101, R_CHK=102, R_FAT=103, R_DONE=104, R_NAME=105,
      // renaming whatever the menu points at
      G_WAIT=106, G_START=107, G_SEC=108, G_CHK=109, G_FAT=110, G_DONE=111,
      G_NAME=112,
      // entering and leaving a subfolder; the tape back on the deck
      H_CDW0=113, H_CDW=114, H_CDN=115, H_CDSCAN=116, T_BACK=117,
      // the virtual printer: a job's run found, a sector of it written
      P_OPEN2=118, P_WDONE=119,
      // a ROM set picked
      H_RSETW=120, H_RSET2=121, H_RSCAN=122,
      // the menu's print viewer: one page of a /PRINTS file into names[]
      V_W=123, V_GO=124, V_GO2=125, V_DONE=126;

    reg [6:0]  st, ret, sec_ret, w_ret;
    // The catalogue's write port is otherwise only used by the scan and by
    // the three name copies, each a state of its own.
    wire nm_free  = !nw_active && (st != H_CDN) && (st != G_NAME) && (st != R_NAME);
    reg [5:0]  cmd_idx;
    reg [31:0] cmd_arg;
    reg [7:0]  cmd_crc;
    reg [2:0]  cmd_byte, extra_cnt, extra_want;
    reg [31:0] extra_val;
    reg [7:0]  r1_tries;
    reg [7:0]  r1;
    // Card waits are counted in polling bytes, and at 6.75 MHz one byte and its
    // two states take about 1.3 us -- so the 16-bit counters these were gave up
    // after 85 ms.  The specification allows a read 100 ms and a write's busy
    // 250 ms (500 ms on SDXC).  A card that took longer than 85 ms to program a
    // block was reported as a failed write although the block went down: a
    // menu rename then showed the old name until the next power-up re-read the
    // card, and a DECB write would have given ?IO ERROR.  20 bits is ~1.4 s.
    reg [19:0] tok_tries;
    // How long to wait for a data token.  One polling byte is about 1.3 us, so
    // the full 20 bits is 1.36 s -- and that is longer than Disk BASIC is
    // willing to wait for DRQ on a sector read.  DECB counts down $008A, which
    // neither ROM ever writes and which is therefore zero, giving 65536 passes
    // of the poll at $D877: about 1.25 s.  A read that straddles those two
    // numbers is the worst of both worlds -- DECB gives up, force-interrupts,
    // and the answer turns up afterwards for a command that no longer exists.
    // The SD specification puts read access time at 100 ms, so a sector read
    // gives up at 18 bits (about 340 ms, three times the spec) and comes back
    // as an error DECB can retry.  Everything else -- the directory scans, a
    // ROM or tape load, and the write path's own busy wait, which really does
    // need the spec's 250/500 ms -- keeps the full range.
    // A parameter so a testbench can shrink it: reaching 340 ms of stalled
    // card in simulation costs three and a half minutes of wall clock, and
    // the recovery is the part worth testing, not the wait.
    wire [19:0] tok_limit = (phase == PH_SEC) ? TOK_SEC : 20'hFFFFF;
    reg [15:0] acmd_tries;
    reg [7:0]  pwr_cnt;
    reg        card_up;      // init got as far as a FAT volume
    // Bring-up attempts so far.  One try per slot was not enough for J5 on
    // the REV 6 board: that card sits powered, with its lines floating, all
    // the while the FPGA configures, and can miss the first reset.  So the
    // slots alternate, 0 1 0 1, each attempt from the top (74+ clocks, CMD0),
    // and within an attempt CMD0 is sent up to eight times.
    localparam [2:0] BRING_MAX = 3'd4;
    reg [2:0]  bring_tries;
    reg [2:0]  cmd0_tries;
    reg [1:0]  crc_cnt;
    reg [19:0] busy_tries;

    // Every SD data block ends with a CRC-16-CCITT over its 512 bytes.  A bad
    // block is re-read rather than used, up to four times.
    reg [15:0] crc16, crc_got;
    reg [2:0]  retries;
    reg [31:0] save_bytes;
    reg [7:0]  save_found;
    reg        save_dirend;

    function [15:0] crc16_byte;
        input [15:0] c;
        input [7:0]  d;
        integer i;
        reg [15:0] t;
        begin
            t = c;
            for (i = 7; i >= 0; i = i - 1)
                t = {t[14:0], 1'b0} ^ ((t[15] ^ d[i]) ? 16'h1021 : 16'h0000);
            crc16_byte = t;
        end
    endfunction

    wire [7:0] cmd_bytes =
        (cmd_byte == 3'd0) ? {2'b01, cmd_idx} :
        (cmd_byte == 3'd1) ? cmd_arg[31:24]   :
        (cmd_byte == 3'd2) ? cmd_arg[23:16]   :
        (cmd_byte == 3'd3) ? cmd_arg[15:8]    :
        (cmd_byte == 3'd4) ? cmd_arg[7:0]     : cmd_crc;

    // lba of the first sector of a cluster
    wire [31:0] clust_lba = cluster_begin
                          + ((cur_cluster - 32'd2) * {24'd0, spc})
                          + {24'd0, sec_in_clust};

    // byte offset of this cluster's entry inside its FAT sector
    wire [8:0] fat_off = {cur_cluster[6:0], 2'b00};

    // --- how many clusters a creation needs --------------------------------
    // A lookup, not a divide.  Both sizes are fixed by what they are -- 512
    // bytes of settings, or the 161280 of a blank RS-DOS disk, which is 315
    // sectors -- so every answer can be written down.
    //
    // This replaced `(nsecs + spc - 1) >> spc_l2`, and the barrel shifters
    // behind that expression and the volume's cluster-count bound were most of
    // why adding file creation took the design from 93% of the CLS to 98% and
    // stopped it routing at all.
    wire [15:0] mk_clusts =
          mk_cfg            ? 16'd1        // 512 bytes fits any cluster
        : (spc == 8'd1)     ? 16'd315
        : (spc == 8'd2)     ? 16'd158
        : (spc == 8'd4)     ? 16'd79
        : (spc == 8'd8)     ? 16'd40
        : (spc == 8'd16)    ? 16'd20
        : (spc == 8'd32)    ? 16'd10
        : (spc == 8'd64)    ? 16'd5
        : (spc == 8'd128)   ? 16'd3
        :                     16'd0;       // 0 refuses rather than guesses

    // --- the bytes a creation writes ---------------------------------------
    // Both generators are arithmetic on `didx`, so neither needs a buffer:
    // only the bytes being CHANGED are generated, and every other byte of the
    // sector comes back out of dbuf/obuf exactly as it was read.
    wire [7:0]  rmw_byte  = didx[8] ? ob_q : db_q;

    // FAT: entry for cluster c holds c+1, and the last holds end-of-chain.
    wire [31:0] ent_clust = {fat_sec[24:0], 7'd0} + {25'd0, didx[8:2]};
    wire [31:0] mk_last   = mk_first + {16'd0, mk_need} - 32'd1;
    wire        ent_in    = (ent_clust >= mk_first) && (ent_clust <= mk_last);
    wire [31:0] ent_val   = (ent_clust == mk_last) ? 32'h0FFFFFFF
                                                   : (ent_clust + 32'd1);
    wire [7:0]  ent_byte  = (didx[1:0] == 2'd0) ? ent_val[7:0]
                          : (didx[1:0] == 2'd1) ? ent_val[15:8]
                          : (didx[1:0] == 2'd2) ? ent_val[23:16]
                          :                       ent_val[31:24];

    // FSInfo's free-cluster count at offset 488 and next-free hint at 492,
    // both set to $FFFFFFFF.
    wire        fsi_in = (didx >= 9'd488) && (didx <= 9'd495);

    // Directory: a short 8.3 entry.  Times and dates are left at zero, which
    // is legal and shows as "no date"; writing a clock this machine does not
    // have would only be inventing one.
    wire        de_in  = (didx >= mk_doff) && (didx < (mk_doff + 9'd32));
    // A directory entry is 32 bytes and every slot is 32-byte aligned, so the
    // slot's own low five bits are zero and the offset within it is just the
    // low five bits of didx.
    wire [4:0]  de_off = didx[4:0];

    // One name mapper for its three users -- the duplicate comparison while
    // the directory streams past, the write, and the catalogue's copy.  They
    // never overlap, and each mapper is an 8-way mux over 48 bits.
    // A printer sector going out reads the buffer at names[1536 + byte].
    // The menu's names read garbage for that millisecond, if it is open.
    assign nm_raddr = (wmode == WM_PRN) ? {2'b11, didx}
                    : cdn_on ? {1'b0, cpy_src, cdn_c[2:0]} : name_addr;

    wire [2:0]  ren_ix = (phase == PH_REN) ? didx[2:0]
                       : (st == G_NAME)    ? ren_c
                       :                     de_off[2:0];
    wire [7:0]  ren_cur_ch = ren_name_ch(ren_keys, ren_ix);

    reg  [7:0]  de_byte;
    always @(*) begin
        case (de_off)
            5'd0,5'd1,5'd2,5'd3,5'd4,5'd5,5'd6,5'd7:
                de_byte = ren_nameonly ? ren_cur_ch : mk_name[de_off[3:0]];
            5'd8,5'd9,5'd10: de_byte = mk_name[de_off[3:0]];
            5'd11: de_byte = 8'h20;                  // archive, nothing else
            5'd20: de_byte = mk_first[23:16];
            5'd21: de_byte = mk_first[31:24];
            5'd26: de_byte = mk_first[7:0];
            5'd27: de_byte = mk_first[15:8];
            5'd28: de_byte = mk_size[7:0];
            5'd29: de_byte = mk_size[15:8];
            5'd30: de_byte = mk_size[23:16];
            5'd31: de_byte = mk_size[31:24];
            default: de_byte = 8'h00;
        endcase
    end

    // --- directory entry classification --------------------------------------
    wire [63:0] name8 = {dname[0], dname[1], dname[2], dname[3],
                         dname[4], dname[5], dname[6], dname[7]};
    wire [23:0] ext3  = {dname[8], dname[9], dname[10]};

    wire ent_live = (dname[0] != 8'h00) && (dname[0] != 8'hE5)
                 && ((dattr & 8'h0F) != 8'h0F) && ((dattr & 8'h08) == 8'h00);
    wire ent_dir  = dattr[4];

    wire is_ccc = (ext3 == "CCC");
    wire is_dsk = (ext3 == "DSK");
    wire is_cas = (ext3 == "CAS");
    wire is_wav = (ext3 == "WAV");
    wire is_rom = (ext3 == "ROM");
    wire is_cfg = (ext3 == "CFG");

    // Which folder H_STAGE starts for the category it is about to walk: the
    // open one if it is this category, otherwise the category's own.  In
    // H_STAGE `stage` is 0 carts, 1 disks, 2 tapes, 3 roms.
    // In H_STAGE `stage` is the index of the directory about to be scanned,
    // and in the walk it is one past it.  Both comparisons are made on the
    // full three bits: `fold_cat` is only ever 0-2 (CARTS, DISKS, TAPES), so
    // /ROMS and /CUSTOM can never be mistaken for an open subfolder.  With
    // two bits, stage 5 aliased to 1 and the CUSTOM pass walked a cart folder.
    wire        ov_on  = (fold_depth != 2'd0) && ({1'b0, fold_cat} == stage);
    wire [31:0] ov_top = {4'd0, fold_depth[1] ? ov_clust[1] : ov_clust[0]};
    // The folder a menu rename walks: the one its category is listed from
    // now, which is an open subfolder if it is this category's.
    wire [31:0] gren_dir = gren_root ? root_cluster
                         : ((fold_depth != 2'd0)
                            && ({1'b0, fold_cat} == gren_cat)) ? ov_top
                         : sub_clust[gren_cat];
    // The same question for the folder being WALKED, where `stage` has
    // already moved on by one (1 carts, 2 disks, 3 tapes).
    wire        walk_ov = (fold_depth != 2'd0)
                       && ({1'b0, fold_cat} == (stage - 3'd1));
    // Levels already open in the category a request is for -- zero for a
    // different category, whose path then starts again from its own folder.
    wire [1:0]  cd_depth = (fold_cat == cd_cat_q) ? fold_depth : 2'd0;

    // A folder inside /CARTS, /DISKS or /TAPES (scan stages 1-3) is listed
    // with its files.  Not in the root, whose four category folders are
    // matched by name below, and not in /ROMS.  "." and ".." start with a
    // dot, which no real 8.3 name can.  Not at the second level either,
    // where a folder could not be opened.
    wire accept_dir = ent_live && ent_dir && (stage != 3'd0) && (stage != 3'd4)
                   && (stage[2:1] != 2'b11)
                   && (dname[0] != ".") && !dattr[1]
                   && !(walk_ov && (fold_depth == 2'd2));

    // Cartridges loose in the card's root are listed with /CARTS -- but not
    // inside a folder of /CARTS, where they would sit above its own and there
    // would be no telling which folder a row came from.
    wire root_hide = (fold_depth != 2'd0) && (fold_cat == 2'd0);

    wire accept_file = ent_live && !ent_dir &&
        ((stage == 3'd0) ? (is_ccc && !root_hide) :
         (stage == 3'd1) ? is_ccc :
         (stage == 3'd2) ? is_dsk :
         (stage == 3'd3) ? (is_cas || is_wav) :
         (stage == 3'd4) ? (is_rom || is_ccc) :
         (stage == 3'd5) ? (is_rom || is_ccc) :
         !dattr[1]);                      // /PRINTS and /AUTO: any file not hidden

    // PRINTnn.TXT, a finished print job, so the next one gets a new number
    wire is_printnn = (dname[0]=="P") && (dname[1]=="R") && (dname[2]=="I")
                   && (dname[3]=="N") && (dname[4]=="T")
                   && (dname[5] >= "0") && (dname[5] <= "9")
                   && (dname[6] >= "0") && (dname[6] <= "9")
                   && (dname[7]==" ") && (dname[8]=="T")
                   && (dname[9]=="X") && (dname[10]=="T");

    // Singular and plural both accepted, and COCO as an alias for ROMS.  A
    // directory name is the one part of this the user types by hand, and
    // /DISK versus /DISKS is not a distinction worth an empty menu over.
    wire hit_carts = ent_live && ent_dir &&
                     ((name8 == "CARTS   ") || (name8 == "CART    "));
    wire hit_disks = ent_live && ent_dir &&
                     ((name8 == "DISKS   ") || (name8 == "DISK    "));
    wire hit_tapes = ent_live && ent_dir &&
                     ((name8 == "TAPES   ") || (name8 == "TAPE    "));
    // /ROM2 is this machine's own on a card shared by the CoCo 2, the CoCo 3
    // and the Tang09 (each CoCo its ROM folder, the rest shared); it wins over
    // /ROMS wherever either comes in the directory.  /ROMS for a card that
    // is this machine's alone.
    wire hit_rom2  = ent_live && ent_dir && (name8 == "ROM2    ");
    reg  rom_pref;                     // /ROM2 found: /ROMS is not wanted
    wire hit_roms  = ent_live && ent_dir &&
                     ((name8 == "ROMS    ") || (name8 == "ROM     ") ||
                      (name8 == "COCO    "));
    // Custom ROMs: anything that is not part of the machine the card
    // describes.  A separate folder so that /ROMS holds exactly the operating
    // system -- Color BASIC, the Extended half, the disk ROM -- and the menu
    // lists only this one.
    wire hit_cust  = ent_live && ent_dir &&
                     ((name8 == "CUSTOM  ") || (name8 == "CUSTOMS "));
    // Where the virtual printer's jobs go.  Catalogued last, after /CUSTOM,
    // for the menu's PRINTS list and its viewer.
    wire hit_prints = ent_live && ent_dir &&
                      ((name8 == "PRINTS  ") || (name8 == "PRINT   "));
    wire hit_cfg   = ent_live && !ent_dir && is_cfg && (name8 == "COCO2   ");
    // The auto-start program's folder
    // No auto start any more (2026-11-16): /AUTO is passed by like any
    // folder of no meaning here, so its program is never found or loaded.
    wire hit_auto  = 1'b0;
    // The Extended half, by the only mark a directory entry carries.
    // What is actually loaded is still checked for "EX" before it counts.
    wire hit_ext = ent_live && !ent_dir && (dsize >= 32'h2000)
                   && (name8[63:40] == "EXT");
    // ... and the disk ROM, which is what a card holding one should come up
    // on without being told.  8 KB and a name beginning D covers DECB and
    // DISK, which is what these files are called; anything else is a custom
    // ROM, chosen once in the menu and remembered from then on.  A 16 KB
    // image is excluded because that is a whole operating system, not a
    // cartridge to put on top of one.
    wire hit_dk  = ent_live && !ent_dir && (dsize >= 32'h2000)
                   && !(dsize >= 32'h4000) && (name8[63:56] == "D");
    // A BASIC with its disk ROM in the same file: 16 KB of BASIC, then the
    // 8 KB disk ROM (NANO BASIC + NANO DOS is made like this).  The first
    // one in the folder is what HARD RESET and the ROM row load again.
    wire hit_big = ent_live && !ent_dir && (dsize > 32'h4000);
    // How good an operating system this /ROMS entry looks, on its directory
    // entry alone.  COCOBAS is what the SD card tool writes stock BASIC as,
    // so it beats guessing by size on a card that also carries an 8 KB
    // cartridge ROM or a lone Extended half.
    //
    // **An 8 KB file already identified as something else is not a candidate
    // at all.** Three hand-copied 8 KB ROMs -- bas13, disk11, extbas11 -- all
    // looked equally good, so the first one in the DIRECTORY won the tie, and
    // on a card where that was disk11 the machine loaded a cartridge as its
    // operating system, got no BASIC and came up on the menu.  Eliminating
    // the two that announce themselves leaves exactly one candidate, whatever
    // order the card lists them in.
    wire [1:0] ent_rank = !ent_live || ent_dir  ? 2'd0 :
                          (name8 == "COCOBAS ") ? 2'd3 :
                          (dsize >= 32'h4000)   ? 2'd2 :
                          (hit_ext || hit_dk)   ? 2'd0 :
                          (dsize >= 32'h2000)   ? 2'd1 : 2'd0;

    // How far the catalogue may be filled in THIS stage.  Everything before
    // /ROMS stops short, so /ROMS always has room: see ROM_KEEP above.
    wire [7:0] cat_lim = (stage >= 3'd4) ? MAX_ENTRY[7:0]
                                         : (MAX_ENTRY[7:0] - ROM_KEEP[7:0]);

    // --- NEWnn.DSK, so a created disk gets a name nothing else has -----------
    // Held as two digits rather than a number, which is what makes "the next
    // one" an increment instead of a divide by ten.
    // TAPEnn.CAS, the name a blank tape takes once something is saved on it
    wire is_tapenn = (dname[0]=="T") && (dname[1]=="A") && (dname[2]=="P")
                  && (dname[3]=="E")
                  && (dname[4] >= "0") && (dname[4] <= "9")
                  && (dname[5] >= "0") && (dname[5] <= "9")
                  && (dname[6]==" ") && (dname[7]==" ") && (dname[8]=="C")
                  && (dname[9]=="A") && (dname[10]=="S");

    wire is_newdsk = (dname[0]=="N") && (dname[1]=="E") && (dname[2]=="W")
                  && (dname[3] >= "0") && (dname[3] <= "9")
                  && (dname[4] >= "0") && (dname[4] <= "9")
                  && (dname[5]==" ") && (dname[6]==" ") && (dname[7]==" ")
                  && (dname[8]=="D") && (dname[9]=="S") && (dname[10]=="K");

    // --- "DISK EXTENDED", matched as the image streams past ------------------
    // Every disk operating system for this machine -- Disk Extended Color
    // BASIC 1.1 and both HDB-DOS builds -- carries this string in its banner.
    // Matching it is a definite answer to "is a disk ROM loaded", which is
    // what gates the whole disk feature, and it costs one comparator.
    reg [3:0] decb_pos;
    reg       decb_hit;
    reg       was_rom;      // this load came out of /ROMS

    function [7:0] decb_ch;
        input [3:0] i;
        begin
            case (i)
                4'd0: decb_ch = "D"; 4'd1: decb_ch = "I"; 4'd2: decb_ch = "S";
                4'd3: decb_ch = "K"; 4'd4: decb_ch = " "; 4'd5: decb_ch = "E";
                4'd6: decb_ch = "X"; 4'd7: decb_ch = "T"; 4'd8: decb_ch = "E";
                4'd9: decb_ch = "N"; 4'd10: decb_ch = "D"; 4'd11: decb_ch = "E";
                default: decb_ch = "D";
            endcase
        end
    endfunction

    // --- COCO2.CFG contents --------------------------------------------------
    // "CC2CFG01" then the settings word, little endian.  The magic is checked
    // on the way in so a card with an unrelated file of that name, or one that
    // was never initialised, falls back to defaults instead of loading noise.
    // Bytes 10-13 were zero in the original format, and cluster 0 is not a
    // legal first cluster, so a card written by the older build still loads:
    // its settings come back and it simply has no boot ROM.
    function [7:0] cfg_ch;
        input [8:0]  i;
        input [15:0] s;
        input [31:0] bc;
        begin
            case (i)
                9'd0: cfg_ch = "C"; 9'd1: cfg_ch = "C"; 9'd2: cfg_ch = "2";
                9'd3: cfg_ch = "C"; 9'd4: cfg_ch = "F"; 9'd5: cfg_ch = "G";
                9'd6: cfg_ch = "0"; 9'd7: cfg_ch = "1";
                9'd8:  cfg_ch = s[7:0];
                9'd9:  cfg_ch = s[15:8];
                9'd10: cfg_ch = bc[7:0];
                9'd11: cfg_ch = bc[15:8];
                9'd12: cfg_ch = bc[23:16];
                9'd13: cfg_ch = bc[31:24];
                default: cfg_ch = 8'h00;
            endcase
        end
    endfunction

    reg [7:0] cfg_magic_ok;
    reg [15:0] cfg_val;

    // --- disk sector arithmetic ----------------------------------------------
    // JVC images are raw sectors in track order, optionally behind a header
    // whose length is the file size modulo 256.  Byte offset of a sector is
    // therefore linear, and the table lookup turns it into an LBA directly.
    wire [15:0] lin_sector = ({8'd0, req_track} * {8'd0, dsk_spt})
                           + {8'd0, req_sector} - 16'd1;
    wire [31:0] byte_off   = ({16'd0, lin_sector} << 8) + {24'd0, dsk_hdr};
    wire [9:0]  tbl_index  = byte_off[18:9];
    wire        want_half  = byte_off[8];

    // The track bound is not redundant with the table bound: a wild track
    // number would overflow byte_off past the ten bits tbl_index keeps and
    // alias back onto a valid-looking sector.
    // The resident map has to be the one this request is for.  H_IDLE rebuilds
    // it first when it is not, so reaching here with the wrong drive means the
    // drive is empty, not that a switch is outstanding.
    // A queued request is for a drive other than the one whose map is loaded.
    // Checked BEFORE the request is served, and that ordering is the whole
    // point: H_IDLE answers a waiting sector first, ahead of everything else,
    // because RS-DOS sits in a BUSY poll while it waits -- so a remap tested
    // after that branch would never run, and every access to drives 1 to 3
    // would come back as an error from the drive-0 map.
    // Also the drive whose map IS resident, if it has been put out of use:
    // a tape mounted since (it takes the shared buffer), or a disk put back at
    // power-up, which is mapped on its first use.  Before this, a drive whose
    // map had been dropped answered every sector with an error.
    wire need_remap = drv_have[req_drive] && ((req_drive != cur_drv) || !dsk_mounted);

    wire sec_ok = dsk_mounted && drv_have[req_drive] && (req_drive == cur_drv)
               && (req_track < 8'd80)
               && (req_sector >= 8'd1) && (req_sector <= dsk_spt)
               && (tbl_index < dsk_nsec);

    integer k;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st        <= S_PWRUP;
            sd_cs     <= 1'b1;
            fast      <= 1'b0;
            tx_start  <= 1'b0;
            busy      <= 1'b0;
            wr_en     <= 1'b0;
            rom_we    <= 1'b0;
            nm_we     <= 1'b0;
            meta_we   <= 1'b0;
            dl_we     <= 1'b0;
            db_we     <= 1'b0;
            n_total   <= 8'd0;
            b_disk    <= 8'd0;
            b_tape    <= 8'd0;
            b_rom     <= 8'd0;
            b_cust    <= 8'd0;
            b_prn     <= 8'd0;
            status    <= ST_INIT;
            err       <= E_NONE;
            retries   <= 3'd0;
            pwr_cnt   <= 8'd0;
            slot      <= 1'b0;
            card_up   <= 1'b0;
            bring_tries <= 3'd0;
            cmd0_tries  <= 3'd0;
            nw_active <= 1'b0;
            eval      <= 1'b0;
            dir_end   <= 1'b0;
            acmd_tries<= 16'd0;
            cmd_byte  <= 3'd0;
            stage     <= 3'd0;
            sub_have  <= 7'd0; rom_pref <= 1'b0;
            au_done   <= 1'b0; au_found <= 1'b0; au_ready <= 1'b0;
            found     <= 8'd0;
            phase     <= PH_NONE;
            load_pending  <= 1'b0;
            view_pending  <= 1'b0;
            view_idx      <= 7'd0;
            view_pg       <= 8'd0;
            view_last     <= 18'd0;
            view_ready    <= 1'b0;
            view_len      <= 10'd0;
            view_more     <= 1'b0;
            mount_pending <= 1'b0;
            tapem_pending <= 1'b0;
            taper_pending <= 1'b0;
            tape_mounted  <= 1'b0;
            tape_ready    <= 1'b0;
            tape_idx      <= 6'd0;
            tape_size     <= 32'd0;
            save_pending  <= 1'b0;
            secw_pending <= 1'b0; wr_disk <= 1'b0; w_half <= 1'b0;
            sec_have <= 1'b0; sec_fetch <= 1'b0;
            sec_ci   <= 11'd0; sec_cd <= 2'd0;
            rec_pending <= 1'b0; rec_write <= 1'b0;
            rec_idx <= 8'd0; rec_pos <= 32'd0;
            rec_follow <= 1'b0; rec_fill <= 1'b0;
            tseek_want <= 1'b0; tseek_rew <= 1'b0;
            tend_want <= 1'b0; tend_on <= 1'b0; tend_nz <= 1'b0; tend_z <= 1'b0;
            tend_q <= 1'b0; tape_last <= 22'd0;
            tape_seek <= 1'b0;
            mr_we <= 1'b0; mr_wa <= 6'd0; mr_wd <= 8'd0;
            mw_pending <= 1'b0; mw_rec <= 3'd0; mw_file <= 28'd0; mw_dir <= 28'd0;
            ddir_cur <= 28'd0; hard_keep <= 1'b0;
            rr_ok <= 1'b0; rr_on <= 1'b0; rr_ph <= 1'b0; rr_k <= 3'd0;
            rr_sh <= 64'd0; rr_hit <= 1'b0; rr_idx <= 7'd0;
            bas_rank   <= 2'd0;  bas_idx    <= 7'd0;   bas_ok    <= 1'b0;
            ext_found  <= 1'b0;  ext_idx    <= 7'd0;
            dk_found   <= 1'b0;  dk_idx     <= 7'd0;
            big_found  <= 1'b0;  big_idx    <= 7'd0;   comb_on   <= 1'b0;
            to_half    <= 1'b0;  vec_hi     <= 8'd0;   rl_mode   <= 2'd0;
            boot_after <= 1'b0;  ecb_sig    <= 2'd0;
            ecb_ok     <= 1'b0;
            rs_clust   <= 28'd0; cfg_rs <= 28'd0; rs_bad <= 1'b0; rs_walk <= 1'b0;
            rs_first   <= 1'b0;  rs_new <= 1'b0;  rs_rebuild <= 1'b0;
            rset_pending <= 1'b0; rset_stdq <= 1'b0; rset_ix <= 7'd0;
            rs_idx     <= 7'd0;  rs_seen <= 1'b0;
            rs_busy    <= 1'b0;
            tape_auto <= 1'b0;
            tape_scratch <= 1'b0; meta_scr <= 1'b0; meta_blank <= 1'b0;
            tape_blank <= 1'b0; rec_any <= 1'b0; ren_want <= 1'b0;
            ren_busy <= 1'b0; ren_found <= 1'b0; ren_c <= 3'd0;
            nt_d1 <= 4'd0; nt_d0 <= 4'd1; rec_live <= 1'b0;
            prn_open <= 1'b0; prn_op <= 1'b0; prn_hold_v <= 1'b0; prn_hold <= 8'd0;
            prn_lf <= 1'b0; prn_lfdone <= 1'b0; prn_cnt <= 10'd0; prn_dirty <= 1'b0;
            prn_bytes <= 20'd0; prn_secs <= 9'd0; prn_quiet <= {PRN_QUIET_W{1'b0}};
            prn_fail <= 1'b0; prn_slot_have <= 1'b0;
            prn_slot_lba <= 32'd0; prn_slot_off <= 9'd0;
            np_d1 <= 4'd0; np_d0 <= 4'd1;
            is_dir_v <= {MAX_ENTRY{1'b0}};
            fold_cat <= 2'd0; fold_depth <= 2'd0; cd_cat_q <= 2'd0;
            cd_idx <= 7'd0; cd_pending <= 1'b0; cdup_pending <= 1'b0;
            cdhome_pending <= 1'b0; cd_scan <= 1'b0;
            cdn_on <= 1'b0; cdn_c <= 4'd0;
            cpy_src <= 7'd0; cpy_slot <= 3'd0; cpy_cd <= 1'b0; dn_pending <= 4'd0;
            tape_listed <= 1'b0; drv_lst <= 4'd0;
            tdir_cur <= 28'd0; tape_dir <= 28'd0;
            ov_clust[0] <= 28'd0; ov_clust[1] <= 28'd0;
            gren_pending <= 1'b0; gren_busy <= 1'b0; gren_dup <= 1'b0;
            gren_root <= 1'b0; ren_nameonly <= 1'b0; gren_idx <= 6'd0;
            gren_clust <= 32'd0; gren_size <= 32'd0; nmatch <= 1'b0;
            fdc_quiet <= 24'd0; ren_ok <= 1'b0; ren_err <= 1'b0; ren_why <= 1'b0;
            secw_ack <= 1'b0; secw_err <= 1'b0;
            ob_we <= 1'b0; ob_waddr <= 8'd0; ob_wdata <= 8'd0;
            secr_pending  <= 1'b0;
            hard_pending  <= 1'b0;
            sec_ack   <= 1'b0;
            sec_err   <= 1'b0;
            dsk_mounted <= 1'b0;
            dsk_idx   <= 6'd0;
            drv_have  <= 4'd0;
            cur_drv   <= 2'd0;
            remap     <= 1'b0;
            tot_sec   <= 32'd0; fsinfo_sec <= 16'd0;
            mk_pending <= 1'b0; mk_cfg <= 1'b0; mk_busy <= 1'b0;
            mk_stat   <= 2'd0;  rescan <= 1'b0;
            mk_need   <= 16'd0; mk_first <= 32'd0; mk_size <= 32'd0;
            mk_fill   <= 8'h00; mk_lba <= 32'd0;
            mk_cl_left <= 16'd0; mk_sec_in <= 8'd0;
            mk_dlba   <= 32'd0; mk_doff <= 9'd0;
            fat_sec   <= 32'd0; fat_cbase <= 32'd0; fat_copy <= 8'd0;
            fs_clust  <= 32'd0; fs_val <= 32'd0; fs_run <= 16'd0;
            fs_done   <= 1'b0;
            wmode     <= WM_CFG; wr_meta <= 1'b0; w_ret <= H_IDLE;
            cfg_slot_have <= 1'b0; dsk_slot_have <= 1'b0;
            cfg_slot_lba  <= 32'd0; dsk_slot_lba <= 32'd0;
            cfg_slot_off  <= 9'd0;  dsk_slot_off <= 9'd0;
            ent_off   <= 9'd0;  nd_d1 <= 4'd0; nd_d0 <= 4'd0;
            for (k = 0; k < 11; k = k + 1) mk_name[k] <= 8'h20;
            for (k = 0; k < 4; k = k + 1) begin
                drv_idx[k] <= 7'd0; drv_clust[k] <= 28'd0; drv_size[k] <= 20'd0;
            end
            dsk_spt   <= 8'd18;
            dsk_hdr   <= 8'd0;
            dsk_nsec  <= 10'd0;
            decb_loaded <= 1'b0;
            dk_sig    <= 1'b0;
            decb_pos  <= 4'd0;
            decb_hit  <= 1'b0;
            set_loaded  <= 16'd0;
            set_valid   <= 1'b0;
            set_present <= 1'b0;
            to_rom    <= 1'b0; to_half <= 1'b0;
            rom_nocart <= 1'b0; was_rom <= 1'b0; busy_wronly <= 1'b0;
            cfg_done   <= 1'b0;
        end else begin
            tx_start <= 1'b0;
            ren_ok   <= 1'b0;
            ren_err  <= 1'b0;
            wr_en    <= 1'b0;
            rom_we   <= 1'b0;
            nm_we    <= 1'b0;
            meta_we  <= 1'b0;
            dl_we    <= 1'b0;
            db_we    <= 1'b0;
            sec_ack    <= 1'b0;
            secw_ack   <= 1'b0;
            // dbuf is shared: a file or ROM load, a tape fetch, a disk write
            // and a CSAVE recording all write it, and any of them leaves the
            // cached sector stale.  `sec_fetch` is the one write that does
            // not -- the fetch filling it now.  Changing what is in the drive
            // invalidates it too.
            if ((db_we && !sec_fetch) || wbuf_we || rbuf_we
                || mount_req || eject_req || !dsk_mounted)
                sec_have <= 1'b0;
            ob_we      <= 1'b0;
            mr_we      <= 1'b0;
            rbuf_we    <= 1'b0;
            tape_ready <= 1'b0;

            // --- latch incoming requests -----------------------------------
            if (load_req)  begin load_pending  <= 1'b1; pending_idx <= act_idx; end
            if (view_req) begin
                view_pending <= 1'b1;
                view_idx     <= act_idx;
                view_pg      <= view_page;
                view_ready   <= 1'b0;
            end
            // A print job writes into the page's buffer.
            if (prn_open) view_ready <= 1'b0;
            if (mount_req) begin
                mount_pending <= 1'b1;
                mount_idx     <= act_idx;
                mount_into    <= mount_drv;
            end
            if (mkdisk_req && !mk_busy) begin
                mk_pending <= 1'b1;
                mk_cfg     <= 1'b0;
                mk_stat    <= 2'd1;
            end
            if (ren_req && !gren_busy) begin
                gren_pending <= 1'b1;
                gren_idx     <= act_idx;
            end
            if (wbuf_we || sec_req || secw_req) fdc_quiet <= 24'd0;
            else if (!fdc_idle)                 fdc_quiet <= fdc_quiet + 24'd1;
            if (tape_req)  begin
                tapem_pending <= 1'b1; tapem_idx <= act_idx; tape_auto <= au_go;
            end
            // The category is latched with the request: the menu's level can
            // have moved on by the time it is served.  cd_busy goes up at
            // once, so the menu takes no Enter on a list about to change.
            if (cd_req) begin
                cd_pending <= 1'b1; cd_idx <= act_idx; cd_cat_q <= cd_cat;
            end
            if (cd_up)   cdup_pending   <= 1'b1;
            if (cd_home) cdhome_pending <= 1'b1;
            // Only the request is noted here.  tape_want is also where a save's
            // window is going, and taking the player's position on this clock
            // could move a save that was already walking to its sector.  The
            // fetch picks the position up when it is dispatched.
            if (tape_need) taper_pending <= 1'b1;
            if (tape_moved) rec_follow <= 1'b1;
            // a reset winds the tape back to the start, as a power cycle does
            if (tape_rew_req) begin
                tseek_want <= 1'b1;
                tseek_rew  <= 1'b1;
            end
            if (tape_end_req && rec_armed) begin   // a tape to record on
                tend_want <= 1'b1;
                tend_q    <= 1'b0;
            end
            tape_seek <= 1'b0;
            if (set_save)  save_pending <= 1'b1;
            // The track and sector have to be latched here exactly as the
            // read request does it: sec_ok, tbl_index and want_half are all
            // derived from req_*, so a write that skipped this inherited the
            // last READ's address.  During SAVE that is the directory sector,
            // so the data, the FAT and the directory entry all landed on top
            // of the directory -- which reported success and left the disk
            // showing no files at all.
            // CSAVE bytes.  dbuf is free while recording: the player is not
            // playing and the drive is not reading.
            if (rec_stb && rec_armed) begin
                rec_any   <= 1'b1;
                rec_live  <= 1'b1;
                // A recording goes where the tape is.  If it has been played
                // since the last one, that is the window after the head;
                // otherwise rec_pos is already there, right after the last
                // recording -- and must stay there, because the player is only
                // wound to it once that recording is on the card.
                if (!rec_any && rec_follow && !rec_pending && !rec_write
                    && !rec_fill && (rec_idx == 8'd0)) begin
                    rec_pos    <= tape_head;
                    rec_follow <= 1'b0;
                end
                rbuf_we   <= 1'b1;
                rbuf_addr <= rec_idx;
                rbuf_data <= rec_byte;
                if (rec_idx == 8'hFF) begin
                    rec_idx     <= 8'd0;
                    rec_pending <= 1'b1;
                end else rec_idx <= rec_idx + 8'd1;
            end
            // full scratch file: drop the request rather than let it sit
            if (rec_pending && rec_armed && !rec_room) rec_pending <= 1'b0;

            // The tail of the last block, once the motor has stayed quiet.
            // The rest of its window is padded with leader first: the buffer
            // still holds whatever was in it, and on a tape that carries on
            // past this recording a CLOAD reads straight through it.  Stale
            // block bytes there were what broke a second file on one tape.
            if (rec_idle && rec_armed && (rec_idx != 8'd0) && !rec_pending
                && !rec_fill)
                rec_fill <= 1'b1;
            if (rec_fill) begin
                rbuf_we   <= 1'b1;
                rbuf_addr <= rec_idx;
                rbuf_data <= 8'h55;
                rec_idx   <= rec_idx + 8'd1;
                if (rec_idx == 8'hFF) begin
                    rec_fill    <= 1'b0;
                    rec_pending <= 1'b1;
                end
            end
            // a save on a BLANKn has finished: rename it once it is written
            // the save is over once its last window is written
            if (rec_live && !rec_any && !rec_pending && !rec_write && !rec_fill)
                rec_live <= 1'b0;
            if (rec_idle && rec_armed && rec_any) begin
                rec_any <= 1'b0;
                tseek_want <= 1'b1;     // and the tape ends up after it
                if (tape_blank && nt_d1 != 4'd10 && tape_dir == tdir_cur
                    && tape_dir >= 28'd2)
                    ren_want <= 1'b1;
            end

            // --- the virtual printer: bytes in --------------------------------
            // Taken only while there is somewhere for them to go: a job open,
            // or /PRINTS with a free slot to open one in.  Otherwise the byte
            // is dropped and BUSY never rises, which is what an unplugged
            // printer cable looks like -- a CoCo prints into nothing.
            // Quiet only counts while BASIC is free to send: while it is held
            // on BUSY it is not finished, it is waiting for us.  Opening a job
            // on a full card can take longer than the quiet time itself.
            if (prn_stb || prn_busy) prn_quiet <= {PRN_QUIET_W{1'b0}};
            else if (!prn_end) prn_quiet <= prn_quiet + 1'b1;
            if (prn_end) prn_fail <= 1'b0;
            if (prn_stb && (prn_open || (prn_slot_have && !prn_fail))) begin
                prn_hold   <= prn_byte;
                prn_hold_v <= 1'b1;
            end
            // Nowhere to open a job after all -- the folder has no free slot,
            // or the last try found no room.  Checked only in idle, because a
            // re-scan clears the slot for the moment it takes to find it again.
            if (prn_want && !prn_open && !prn_op && (st == H_IDLE)
                && (prn_fail || !prn_slot_have)) begin
                prn_hold_v <= 1'b0;
                prn_lf     <= 1'b0;
                prn_cnt    <= 10'd0;
                prn_dirty  <= 1'b0;
            end
            // Into the buffer, one byte a clock when the write port is free.
            // Not while a sector of it is going out (prn_op), and not once
            // the file is full: the bytes from then on are the next file's.
            if (prn_open && !prn_op && !prn_cnt[9] && nm_free) begin
                if (prn_lf) begin
                    nm_we      <= 1'b1;
                    nm_waddr   <= {2'b11, prn_cnt[8:0]};
                    nm_wdata   <= LF;
                    prn_cnt    <= prn_cnt + 10'd1;
                    prn_dirty  <= 1'b1;
                    if (!prn_full) prn_bytes <= prn_bytes + 20'd1;
                    prn_lf     <= 1'b0;
                    prn_lfdone <= 1'b1;
                end else if (prn_hold_v) begin
                    prn_hold_v <= 1'b0;
                    prn_lfdone <= 1'b0;
                    if (!(prn_lfdone && (prn_hold == LF))) begin
                        nm_we    <= 1'b1;
                        nm_waddr <= {2'b11, prn_cnt[8:0]};
                        nm_wdata <= prn_hold;
                        prn_cnt  <= prn_cnt + 10'd1;
                        prn_dirty <= 1'b1;
                        if (!prn_full) prn_bytes <= prn_bytes + 20'd1;
                        prn_lf   <= (prn_hold == CR);
                    end
                end
            end

            if (secw_req) begin
                secw_pending <= 1'b1;
                req_track    <= sec_track;
                req_sector   <= sec_sector;
                req_drive    <= sec_drive;
            end
            // HARD RESET is a reboot, so it starts from an empty machine:
            // no disk in the drive, no tape on the deck, and no disk ROM in
            // the cartridge window.  Whatever the reboot is supposed to bring
            // back gets put back by the reload below, not left over from here.
            // A ROM set picked: a whole new machine, so it starts as empty as
            // HARD RESET leaves one, and is built from the set at the end.
            if (rset_req) begin
                rset_pending <= 1'b1;
                rset_stdq    <= rset_std;
                rset_ix      <= act_idx;
                dsk_mounted  <= 1'b0;
                drv_have     <= 4'd0;
                tape_mounted <= 1'b0;
                decb_loaded  <= 1'b0;
            end
            // ... except that the disks in the drives and the tape on the
            // deck stay where they are: HARD RESET reboots the machine, it
            // does not empty it.  The tape is rewound (tape_rew_req, from the
            // same key).  Loading the disk ROM again does not touch the
            // sector buffer or the map, so both are still good afterwards.
            if (hard_req) begin
                hard_pending <= 1'b1;
                hard_keep    <= 1'b1;
                decb_loaded  <= 1'b0;
            end
            if (eject_req) begin
                drv_have[mount_drv] <= 1'b0;
                mw_pending <= 1'b1;            // and forgotten
                mw_rec     <= {1'b0, mount_drv};
                mw_file    <= 28'd0;
                // Only the resident map goes stale, and only if it was this
                // drive's.  Ejecting drive 2 must not stop drive 0 reading.
                if (mount_drv == cur_drv) dsk_mounted <= 1'b0;
            end
            // The menu's ROM row drops the cartridge and goes back to the
            // saved boot ROM -- reloaded, cold, exactly as at power-up -- or to
            // the built-in Color BASIC when none is set.  It used to be BASIC
            // and FORGET the boot ROM too; now only SETTINGS > BOOT ROM clears
            // that.
            if (forget_req) begin
                dsk_mounted <= 1'b0;
                drv_have    <= 4'd0;
                decb_loaded <= 1'b0;
            end
            if (forget_req && dk_found) begin
                load_pending <= 1'b1;
                pending_idx  <= dk_idx;
            end else if (forget_req && comb_on && big_found) begin
                // the disk ROM lives in the BASIC's own file: load it again
                load_pending <= 1'b1;
                pending_idx  <= big_idx;
            end
            if (sec_req) begin
                secr_pending <= 1'b1;
                req_track    <= sec_track;
                req_sector   <= sec_sector;
                req_drive    <= sec_drive;
            end

            // --- catalogue writes run in the gaps between SPI bytes ---------
            if (nw_active) begin
                nm_we    <= 1'b1;
                nm_waddr <= {1'b0, commit_idx, nw_cnt[2:0]};
                nm_wdata <= dname[nw_cnt[2:0]];
                if (nw_cnt == 5'd7) nw_active <= 1'b0;
                nw_cnt <= nw_cnt + 5'd1;
            end

            // --- evaluate a completed directory entry -----------------------
            // Runs the clock after the entry's last byte, so every field is
            // settled.  The next byte is 32 clocks away, which is room enough
            // for this plus the eight catalogue writes it may start.
            if (eval) begin
                eval <= 1'b0;
                // A ROM set's folder must begin with "."; otherwise it is not
                // a folder at all, and /ROMS is walked instead (H_STAGE).
                if (rs_first && (stage == 3'd4)) begin
                    rs_first <= 1'b0;
                    if (!(ent_dir && (dname[0] == "."))) begin
                        rs_bad  <= 1'b1;
                        dir_end <= 1'b1;
                    end
                end
                // Anywhere in /DISKS, keep the next unused NEWnn.
                if (stage == 3'd3 && is_tapenn
                    && {dname[4][3:0], dname[5][3:0]} >= {nt_d1, nt_d0}) begin
                    if (dname[5][3:0] == 4'd9) begin
                        nt_d0 <= 4'd0;
                        nt_d1 <= dname[4][3:0] + 4'd1;
                    end else begin
                        nt_d0 <= dname[5][3:0] + 4'd1;
                        nt_d1 <= dname[4][3:0];
                    end
                end
                if (stage == 3'd2 && is_newdsk
                    && {dname[3][3:0], dname[4][3:0]} >= {nd_d1, nd_d0}) begin
                    if (dname[4][3:0] == 4'd9) begin
                        nd_d0 <= 4'd0;
                        nd_d1 <= dname[3][3:0] + 4'd1;
                    end else begin
                        nd_d0 <= dname[4][3:0] + 4'd1;
                        nd_d1 <= dname[3][3:0];
                    end
                end
                // ... and in /PRINTS the next unused PRINTnn
                if (stage == 3'd6 && is_printnn
                    && {dname[5][3:0], dname[6][3:0]} >= {np_d1, np_d0}) begin
                    if (dname[6][3:0] == 4'd9) begin
                        np_d0 <= 4'd0;
                        np_d1 <= dname[5][3:0] + 4'd1;
                    end else begin
                        np_d0 <= dname[6][3:0] + 4'd1;
                        np_d1 <= dname[5][3:0];
                    end
                end
                // Only the FIRST $00 is the end of the directory.  The scan
                // reads on to the end of the sector, and every entry after it
                // is $00 as well; taking the slot at each of them put a new
                // file in the sector's last free entry, BEHIND the $00 that
                // ends the directory -- where Linux, Windows and DECB never
                // look, though fsck.vfat (which reads past it) found nothing
                // wrong.  dir_end is still the old value on this clock, so it
                // is clear only for the first.
                if (dname[0] == 8'h00) begin
                    dir_end <= 1'b1;
                    // /PRINTS takes a new entry for every job, so its slot
                    // cannot stop at the last entry of a sector the way the
                    // others do: there it moves on to the first entry of the
                    // NEXT sector -- if that is in the same cluster, which is
                    // allocated and zeroed whole, so the $00 that ends the
                    // directory is still behind it.
                    if (stage == 3'd6 && !dir_end) begin
                        if (ent_off != 9'd480) begin
                            prn_slot_lba  <= lba;
                            prn_slot_off  <= ent_off;
                            prn_slot_have <= 1'b1;
                        end else if (sec_in_clust + 8'd1 != spc) begin
                            prn_slot_lba  <= lba + 32'd1;
                            prn_slot_off  <= 9'd0;
                            prn_slot_have <= 1'b1;
                        end
                    end
                    // The end-of-directory entry is the first free slot, and
                    // noting it here is why creating a file needs no directory
                    // walk of its own -- this scan already reads every entry.
                    //
                    // Not if it is the LAST entry of the sector.  Writing a
                    // name there leaves no $00 terminator behind it, and the
                    // next entry is in a sector that may not be allocated at
                    // all; every other slot has one, because the rest of a
                    // freshly allocated directory cluster is zeroed.
                    if (ent_off != 9'd480 && !dir_end) begin
                        if (stage == 3'd0) begin
                            cfg_slot_lba  <= lba;
                            cfg_slot_off  <= ent_off;
                            cfg_slot_have <= 1'b1;
                        end else if (stage == 3'd2) begin
                            dsk_slot_lba  <= lba;
                            dsk_slot_off  <= ent_off;
                            dsk_slot_have <= 1'b1;
                        end
                    end
                end
                else if (stage == 3'd0 && hit_carts) begin
                    sub_clust[0] <= dclust; sub_have[0] <= 1'b1;
                end else if (stage == 3'd0 && hit_disks) begin
                    sub_clust[1] <= dclust; sub_have[1] <= 1'b1;
                end else if (stage == 3'd0 && hit_tapes) begin
                    sub_clust[2] <= dclust; sub_have[2] <= 1'b1;
                end else if (stage == 3'd0 && hit_rom2) begin
                    sub_clust[3] <= dclust; sub_have[3] <= 1'b1; rom_pref <= 1'b1;
                end else if (stage == 3'd0 && hit_roms && !rom_pref) begin
                    sub_clust[3] <= dclust; sub_have[3] <= 1'b1;
                end else if (stage == 3'd0 && hit_cust) begin
                    sub_clust[4] <= dclust; sub_have[4] <= 1'b1;
                end else if (stage == 3'd0 && hit_prints) begin
                    sub_clust[5] <= dclust; sub_have[5] <= 1'b1;
                end else if (stage == 3'd0 && hit_auto) begin
                    sub_clust[6] <= dclust; sub_have[6] <= !au_done;
                end else if (stage == 3'd0 && hit_cfg) begin
                    cfg_clust   <= dclust;
                    set_present <= 1'b1;
                end else if ((accept_file || accept_dir) && !rs_block) begin
                    if (found < cat_lim) begin
                        is_dir_v[found[6:0]] <= accept_dir;
                        // the ROM set in use, among /CUSTOM's folders
                        if ((stage == 3'd5) && accept_dir && !rs_std
                            && (dclust[27:0] == rs_clust)) begin
                            rs_idx  <= found[6:0];
                            rs_seen <= 1'b1;
                        end
                        // Whatever is in a drive or on the deck is found again
                        // by cluster, so its name, stars and the tape's star
                        // follow it to its new position -- or go, if this
                        // folder does not hold it.
                        if ((stage == 3'd2) && !accept_dir) begin
                            for (k = 0; k < 4; k = k + 1)
                                if (drv_have[k] && (dclust[27:0] == drv_clust[k])) begin
                                    drv_idx[k] <= found[6:0];
                                    drv_lst[k] <= 1'b1;
                                end
                        end
                        if ((stage == 3'd3) && !accept_dir && tape_mounted
                            && (dclust == tape_first)) begin
                            tape_idx    <= found[6:0];
                            tape_listed <= 1'b1;
                        end
                        // What a card with no boot ROM chosen comes up on.
                        // Strictly better than what is on record so far, so
                        // the first of equals wins and a later, worse one
                        // never displaces it.  Nothing here can tell a
                        // cartridge ROM from a BASIC -- only the bytes can --
                        // so the load checks the reset vector afterwards.
                        if ((stage == 3'd4) && (ent_rank > bas_rank)) begin
                            bas_idx  <= found[6:0];
                            bas_rank <= ent_rank;
                        end
                        if ((stage == 3'd4) && hit_ext && !ext_found) begin
                            ext_idx   <= found[6:0];
                            ext_found <= 1'b1;
                        end
                        if ((stage == 3'd4) && hit_dk && !dk_found) begin
                            dk_idx   <= found[6:0];
                            dk_found <= 1'b1;
                        end
                        if ((stage == 3'd4) && hit_big && !big_found) begin
                            big_idx   <= found[6:0];
                            big_found <= 1'b1;
                        end
                        // A record being restored, looked for in its own
                        // folder -- the one listed as open (walk_ov).
                        if (rr_on && walk_ov && !accept_dir
                            && (dclust[27:0] == rr_sh[27:0])) begin
                            rr_idx <= found[6:0];
                            rr_hit <= 1'b1;
                        end
                        // the auto-start program, the first file in /AUTO
                        if ((stage == 3'd7) && !au_found) begin
                            au_found <= 1'b1;
                            au_idx   <= found[6:0];
                            au_kind  <= (ext3[23:8] == "DS") ? 2'd1
                                      : ((ext3[23:8] == "CA") || is_wav) ? 2'd2 : 2'd0;
                            au_ml    <= (ext3[7:0] == "M");
                            for (k = 0; k < 8; k = k + 1)
                                au_name[6*k +: 6] <= {dname[7-k][6], dname[7-k][4:0]};
                        end
                        meta_scr   <= (stage == 3'd3) && !accept_dir
                                                       && (is_csave || is_blank || is_tapenn);
                        meta_blank <= (stage == 3'd3) && !accept_dir && is_blank;
                        commit_idx <= found[6:0];
                        nw_cnt     <= 5'd0;
                        nw_active  <= 1'b1;
                        meta_we    <= 1'b1;
                        meta_waddr <= found[6:0];
                        found      <= found + 8'd1;
                    end
                end
            end

            case (st)

            // ================= card power-up ================================
            S_PWRUP: begin
                sd_cs <= 1'b1;
                if (!spi_busy) begin
                    tx_data <= 8'hFF; tx_start <= 1'b1;
                    st <= S_PWRUP_W;
                end
            end
            S_PWRUP_W: if (spi_done) begin
                if (pwr_cnt == 8'd11) begin
                    sd_cs      <= 1'b0;
                    status     <= ST_CMD0;
                    cmd0_tries <= 3'd0;
                    cmd_idx    <= 6'd0;  cmd_arg <= 32'd0; cmd_crc <= 8'h95;
                    extra_want <= 3'd0;  ret <= H_CMD0;
                    cmd_byte   <= 3'd0;
                    st         <= S_CMD;
                end else begin
                    pwr_cnt <= pwr_cnt + 8'd1;
                    st      <= S_PWRUP;
                end
            end

            // ================= command subroutine ==========================
            S_CMD: if (!spi_busy) begin
                tx_data <= cmd_bytes; tx_start <= 1'b1;
                st <= S_CMD_W;
            end
            S_CMD_W: if (spi_done) begin
                if (cmd_byte == 3'd5) begin
                    cmd_byte <= 3'd0; r1_tries <= 8'd0; st <= S_R1;
                end else begin
                    cmd_byte <= cmd_byte + 3'd1; st <= S_CMD;
                end
            end
            S_R1: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= S_R1_W;
            end
            S_R1_W: if (spi_done) begin
                if (!rx_data[7]) begin
                    r1 <= rx_data;
                    if (extra_want != 3'd0) begin
                        extra_cnt <= 3'd0; st <= S_EXTRA;
                    end else st <= ret;
                end else if (r1_tries == 8'd255) begin
                    err <= E_R1; st <= S_ERROR;
                end else begin
                    r1_tries <= r1_tries + 8'd1; st <= S_R1;
                end
            end
            S_EXTRA: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= S_EXTRA_W;
            end
            S_EXTRA_W: if (spi_done) begin
                extra_val <= {extra_val[23:0], rx_data};
                if (extra_cnt == extra_want - 3'd1) st <= ret;
                else begin extra_cnt <= extra_cnt + 3'd1; st <= S_EXTRA; end
            end

            // ================= sector read subroutine ======================
            S_SEC: begin
                // Remember what a retry would have to undo.
                save_bytes  <= bytes_done;
                save_found  <= found;
                save_dirend <= dir_end;
                crc16       <= 16'd0;
                cmd_idx    <= 6'd17;
                cmd_arg    <= ccs ? lba : {lba[22:0], 9'd0};
                cmd_crc    <= 8'h01;
                extra_want <= 3'd0;
                cmd_byte   <= 3'd0;
                tok_tries  <= 20'd0;
                ret        <= S_TOKEN;
                st         <= S_CMD;
            end
            S_TOKEN: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= S_TOKEN_W;
            end
            S_TOKEN_W: if (spi_done) begin
                if (rx_data == 8'hFE) begin
                    didx <= 9'd0; st <= S_DATA;
                end else if (tok_tries == tok_limit) begin
                    err <= E_TOKEN; st <= S_ERROR;
                end else begin
                    tok_tries <= tok_tries + 20'd1; st <= S_TOKEN;
                end
            end
            S_DATA: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= S_DATA_W;
            end
            S_DATA_W: if (spi_done) begin
                crc16 <= crc16_byte(crc16, rx_data);
                case (phase)
                PH_MBR: begin
                    // a bare volume boot record starts with a jump; an MBR has
                    // a partition table at $1BE
                    if (didx == 9'd0 && (rx_data == 8'hEB || rx_data == 8'hE9))
                        part_lba <= 32'd0;
                    if (didx == 9'd454) part_lba[7:0]   <= rx_data;
                    if (didx == 9'd455) part_lba[15:8]  <= rx_data;
                    if (didx == 9'd456) part_lba[23:16] <= rx_data;
                    if (didx == 9'd457) part_lba[31:24] <= rx_data;
                end
                PH_VBR: begin
                    if (didx == 9'd13) spc            <= rx_data;
                    if (didx == 9'd14) reserved[7:0]  <= rx_data;
                    if (didx == 9'd15) reserved[15:8] <= rx_data;
                    if (didx == 9'd16) nfats          <= rx_data;
                    // Total sectors in the volume.  Only creating a file needs
                    // it, and it needs it badly: the FAT is sized with slack,
                    // so its last entries describe clusters that do not exist,
                    // and they read as free.  Allocating one of those writes a
                    // directory entry pointing off the end of the card.
                    if (didx == 9'd32) tot_sec[7:0]     <= rx_data;
                    if (didx == 9'd33) tot_sec[15:8]    <= rx_data;
                    if (didx == 9'd34) tot_sec[23:16]   <= rx_data;
                    if (didx == 9'd35) tot_sec[31:24]   <= rx_data;
                    if (didx == 9'd36) fat_size[7:0]     <= rx_data;
                    if (didx == 9'd37) fat_size[15:8]    <= rx_data;
                    if (didx == 9'd38) fat_size[23:16]   <= rx_data;
                    if (didx == 9'd39) fat_size[31:24]   <= rx_data;
                    // Which sector holds FSInfo.  Creating a file has to
                    // invalidate the free-cluster hint in it; see H_MKFSIR.
                    if (didx == 9'd48) fsinfo_sec[7:0]  <= rx_data;
                    if (didx == 9'd49) fsinfo_sec[15:8] <= rx_data;
                    if (didx == 9'd44) root_cluster[7:0]    <= rx_data;
                    if (didx == 9'd45) root_cluster[15:8]   <= rx_data;
                    if (didx == 9'd46) root_cluster[23:16]  <= rx_data;
                    if (didx == 9'd47) root_cluster[31:24]  <= rx_data;
                end
                PH_DIR: begin
                    // Where this entry starts.  Creating a file needs it: the
                    // end-of-directory entry is the slot a new one goes in, and
                    // by the time that is recognised didx has moved on.
                    if (didx[4:0] == 5'd0) ent_off <= didx;
                    if (didx[4:0] <= 5'd10) dname[didx[3:0]] <= rx_data;
                    if (didx[4:0] == 5'd11) dattr           <= rx_data;
                    if (didx[4:0] == 5'd20) dclust[23:16]   <= rx_data;
                    if (didx[4:0] == 5'd21) dclust[31:24]   <= rx_data;
                    if (didx[4:0] == 5'd26) dclust[7:0]     <= rx_data;
                    if (didx[4:0] == 5'd27) dclust[15:8]    <= rx_data;
                    if (didx[4:0] == 5'd28) dsize[7:0]      <= rx_data;
                    if (didx[4:0] == 5'd29) dsize[15:8]     <= rx_data;
                    if (didx[4:0] == 5'd30) dsize[23:16]    <= rx_data;
                    if (didx[4:0] == 5'd31) begin
                        dsize[31:24] <= rx_data;
                        eval         <= 1'b1;
                    end
                end
                PH_FAT: begin
                    if (didx == fat_off)          next_cluster[7:0]   <= rx_data;
                    if (didx == fat_off + 9'd1)   next_cluster[15:8]  <= rx_data;
                    if (didx == fat_off + 9'd2)   next_cluster[23:16] <= rx_data;
                    if (didx == fat_off + 9'd3)   next_cluster[31:24] <= rx_data;
                end
                PH_FILE: if (bytes_done < file_size &&
                             (to_rom ? (bytes_done < (to_half ? 32'h2000 : 32'h6000))
                                     : (bytes_done < CART_MAX))) begin
                    // A BASIC image longer than 16 KB carries its disk ROM:
                    // the next 8 KB go into the cartridge window, as an 8 KB
                    // DECB would.
                    if (to_rom && !bytes_done[14]) begin
                        rom_we   <= 1'b1;
                        // $8000 for a 16 KB image or an Extended half, $A000
                        // for a Color BASIC.  $BFFE is the 6809's RESET vector
                        // once this window is mapped, and a BASIC's points
                        // back into it.
                        rom_addr <= bytes_done[13:0] | (to_half ? 14'h2000 : 14'h0000);
                        if ((bytes_done[13:0] | (to_half ? 14'h2000 : 14'h0000))
                            == 14'h3FFE) vec_hi <= rx_data;
                    end else begin
                        wr_en    <= 1'b1;
                        wr_addr  <= CART_BASE + (to_rom ? {3'd0, bytes_done[12:0]}
                                                        : bytes_done[15:0]);
                    end
                    wr_data    <= rx_data;
                    bytes_done <= bytes_done + 32'd1;

                    // The DK signature, taken from the first two bytes as they
                    // stream past rather than from anything in the catalogue.
                    if (bytes_done == 32'd0) dk_sig <= (rx_data == "D");
                    if (bytes_done == 32'd1 && rx_data != "K") dk_sig <= 1'b0;
                    // What this image is, read as it goes past, wherever it is
                    // going.  "EX" at the start is how Color BASIC itself
                    // recognises Extended BASIC at $8000; the last word is the
                    // RESET vector, and a Color BASIC's points into $A000-$BFFF.
                    if (bytes_done == 32'd0) ecb_sig[0] <= (rx_data == "E");
                    if (bytes_done == 32'd1) ecb_sig[1] <= (rx_data == "X");
                    if (!to_rom && (bytes_done + 32'd2 == file_size)) vec_hi <= rx_data;

                    // rolling match for the disk-ROM banner, in what goes to
                    // the cartridge window only
                    if (!to_rom || bytes_done[14]) begin
                        if (rx_data == decb_ch(decb_pos)) begin
                            if (decb_pos == 4'd12) decb_hit <= 1'b1;
                            else                   decb_pos <= decb_pos + 4'd1;
                        end else begin
                            decb_pos <= (rx_data == "D") ? 4'd1 : 4'd0;
                        end
                    end
                end
                PH_CFG: begin
                    // Count matching magic bytes; anything else zeroes it, so
                    // only all eight in order can reach 8.
                    if (didx <= 9'd7)
                        cfg_magic_ok <= (cfg_magic_ok == didx[7:0] &&
                                         rx_data == cfg_ch(didx, 16'd0, 32'd0))
                                        ? (didx[7:0] + 8'd1) : 8'd0;
                    if (didx == 9'd8)  cfg_val[7:0]    <= rx_data;
                    if (didx == 9'd9)  cfg_val[15:8]   <= rx_data;
                    if (didx == 9'd10) cfg_rs[7:0]     <= rx_data;
                    if (didx == 9'd11) cfg_rs[15:8]    <= rx_data;
                    if (didx == 9'd12) cfg_rs[23:16]   <= rx_data;
                    if (didx == 9'd13) cfg_rs[27:24]   <= rx_data[3:0];
                    // bytes 64-127: the mount records, from a good file only
                    // (the magic is all in by now)
                    if ((didx[8:6] == 3'd1) && (cfg_magic_ok == 8'd8)) begin
                        mr_we <= 1'b1;
                        mr_wa <= didx[5:0];
                        mr_wd <= rx_data;
                    end
                end
                // Hunting the FAT for a run of free clusters.  Entries are
                // 32-bit little-endian, so shifting each byte into the TOP of
                // the register leaves the first byte in the LSB, which is the
                // value.
                PH_FSCAN: begin
                    fs_val <= {rx_data, fs_val[31:8]};
                    if (didx[1:0] == 2'd3) begin
                        // Clusters 0 and 1 are reserved and hold the media
                        // descriptor and an end-of-chain, so a valid FAT never
                        // shows them free -- but a damaged one might, and
                        // handing out cluster 0 as a file's first cluster is
                        // indistinguishable from an empty file.
                        //
                        // Whether the run lies inside the volume at all is
                        // checked ONCE, at H_MKCHK, rather than on every entry
                        // here.  Same guarantee, and it costs a comparison
                        // instead of a 32-bit divide in the fabric.
                        if ({rx_data, fs_val[31:8]} == 32'd0
                            && fs_clust >= 32'd2 && !fs_done) begin
                            if (fs_run == 16'd0) mk_first <= fs_clust;
                            if (fs_run + 16'd1 >= mk_need) fs_done <= 1'b1;
                            fs_run <= fs_run + 16'd1;
                        end else if (!fs_done) begin
                            fs_run <= 16'd0;
                        end
                        fs_clust <= fs_clust + 32'd1;
                    end
                end
                // A whole sector kept, so a few bytes of it can be changed and
                // the rest written back untouched.  Bytes 0-255 in dbuf,
                // 256-511 in obuf, which together are the 512 the writer
                // sends.
                // The same fields the power-up scan takes, and nothing else:
                // PH_DIR would catalogue every entry a second time.
                PH_REN: begin
                    if (didx[4:0] == 5'd0) ent_off <= didx;
                    if (didx[4:0] == 5'd0)  dname[0]      <= rx_data;
                    if (didx[4:0] == 5'd11) dattr         <= rx_data;
                    if (didx[4:0] == 5'd20) dclust[23:16] <= rx_data;
                    if (didx[4:0] == 5'd21) dclust[31:24] <= rx_data;
                    if (didx[4:0] == 5'd26) dclust[7:0]   <= rx_data;
                    if (didx[4:0] == 5'd27) dclust[15:8]  <= rx_data;
                    // Does this entry already carry the name being typed?
                    // Compared as the bytes arrive; the answer is one bit.
                    if (didx[4:0] == 5'd0)
                        nmatch <= (rx_data == ren_cur_ch);
                    else if (didx[4:0] <= 5'd7)
                        nmatch <= nmatch && (rx_data == ren_cur_ch);
                    // at the entry's last byte, is it the one being renamed --
                    // the menu's choice, or the tape on the deck?
                    if (didx[4:0] == 5'd31 && !ren_found
                        && dname[0] != 8'h00 && dname[0] != 8'hE5
                        && (dattr & 8'h1F) != 8'h0F && !dattr[4]
                        && dclust == (gren_busy ? gren_clust : tape_first)) begin
                        ren_found <= 1'b1;
                        mk_dlba   <= lba;
                        mk_doff   <= ent_off;
                    end
                    // Another live entry already using the name.
                    if (didx[4:0] == 5'd31 && gren_busy && nmatch
                        && dname[0] != 8'h00 && dname[0] != 8'hE5
                        && (dattr & 8'h1F) != 8'h0F
                        && dclust != gren_clust)
                        gren_dup <= 1'b1;
                end
                PH_RMW: begin
                    if (didx[8]) begin
                        ob_we    <= 1'b1;
                        ob_waddr <= didx[7:0];
                        ob_wdata <= rx_data;
                    end else begin
                        db_we    <= 1'b1;
                        db_waddr <= didx[7:0];
                        db_wdata <= rx_data;
                    end
                end
                // Rewriting half an SD sector: the other half has to go back
                // exactly as it was, so it is kept here as it streams by.
                PH_WSEC: begin
                    if (didx[8] != w_half) begin
                        ob_we    <= 1'b1;
                        ob_waddr <= didx[7:0];
                        ob_wdata <= rx_data;
                    end
                end
                PH_VIEW: begin
                    nm_we    <= 1'b1;
                    nm_waddr <= {2'b11, didx};
                    nm_wdata <= rx_data;
                end
                PH_HDR: begin
                    // A JVC header starts with the sector count per track.
                    if (didx == 9'd0) dsk_spt <= (rx_data >= 8'd1 && rx_data <= 8'd36)
                                                 ? rx_data : 8'd18;
                end
                PH_SEC: begin
                    // A window fetch that was already under way when a save
                    // began must not land on the save's bytes: they share dbuf.
                    if (didx[8] == (tape_mounted ? tape_want[8] : want_half)
                        && !(tape_mounted && (rec_live || (rec_stb && rec_armed)))) begin
                        db_we    <= 1'b1;
                        db_waddr <= didx[7:0];
                        db_wdata <= rx_data;
                        if (rx_data != 8'd0) tend_nz <= 1'b1;   // (F8's look)
                    end
                end
                default: ;
                endcase

                if (didx == 9'd511) begin crc_cnt <= 2'd0; st <= S_CRC; end
                else begin didx <= didx + 9'd1; st <= S_DATA; end
            end
            S_CRC: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= S_CRC_W;
            end
            S_CRC_W: if (spi_done) begin
                crc_got <= {crc_got[7:0], rx_data};
                if (crc_cnt == 2'd1) begin
                    if ({crc_got[7:0], rx_data} == crc16) begin
                        retries <= 3'd0;
                        st      <= sec_ret;
                    end else if (retries != 3'd4) begin
                        // Roll the parse state back and read the sector again.
                        retries    <= retries + 3'd1;
                        bytes_done <= save_bytes;
                        found      <= save_found;
                        dir_end    <= save_dirend;
                        nw_active  <= 1'b0;
                        st         <= S_SEC;
                    end else begin
                        err       <= E_R1;
                        st        <= S_ERROR;
                    end
                end else begin
                    crc_cnt <= crc_cnt + 2'd1;
                    st      <= S_CRC;
                end
            end

            // ================= initialisation sequence =====================
            H_CMD0: if (r1 == 8'h01) begin
                status     <= ST_CMD8;
                cmd_idx    <= 6'd8; cmd_arg <= 32'h000001AA; cmd_crc <= 8'h87;
                extra_want <= 3'd4; ret <= H_CMD8; cmd_byte <= 3'd0;
                st         <= S_CMD;
            end else if (cmd0_tries != 3'd7) begin
                // An answer, but not "idle": send CMD0 again.  (No answer at
                // all is E_R1, from S_R1_W, and a retry of the whole attempt.)
                cmd0_tries <= cmd0_tries + 3'd1;
                cmd_byte   <= 3'd0;
                st         <= S_CMD;
            end else begin err <= E_CMD0; st <= S_ERROR; end

            H_CMD8: begin
                status     <= ST_ACMD;
                acmd_tries <= 16'd0;
                cmd_idx    <= 6'd55; cmd_arg <= 32'd0; cmd_crc <= 8'h01;
                extra_want <= 3'd0; ret <= H_A55; cmd_byte <= 3'd0;
                st         <= S_CMD;
            end
            H_A55: begin
                cmd_idx    <= 6'd41; cmd_arg <= 32'h40000000; cmd_crc <= 8'h01;
                extra_want <= 3'd0; ret <= H_A41; cmd_byte <= 3'd0;
                st         <= S_CMD;
            end
            H_A41: if (r1 == 8'h00) begin
                status     <= ST_OCR;
                cmd_idx    <= 6'd58; cmd_arg <= 32'd0; cmd_crc <= 8'h01;
                extra_want <= 3'd4; ret <= H_OCR; cmd_byte <= 3'd0;
                st         <= S_CMD;
            end else if (acmd_tries == 16'hFFFF) begin
                err <= E_ACMD41; st <= S_ERROR;
            end else begin
                acmd_tries <= acmd_tries + 16'd1;
                cmd_idx    <= 6'd55; cmd_arg <= 32'd0; cmd_crc <= 8'h01;
                extra_want <= 3'd0; ret <= H_A55; cmd_byte <= 3'd0;
                st         <= S_CMD;
            end

            H_OCR: begin
                ccs  <= extra_val[30];
                fast <= 1'b1;
                if (extra_val[30]) begin
                    status <= ST_MBR; phase <= PH_MBR;
                    lba <= 32'd0; part_lba <= 32'd0;
                    sec_ret <= H_MBR; st <= S_SEC;
                end else begin
                    status     <= ST_BLEN;
                    cmd_idx    <= 6'd16; cmd_arg <= 32'd512; cmd_crc <= 8'h01;
                    extra_want <= 3'd0; ret <= H_BLEN; cmd_byte <= 3'd0;
                    st         <= S_CMD;
                end
            end
            H_BLEN: begin
                status <= ST_MBR; phase <= PH_MBR;
                lba <= 32'd0; part_lba <= 32'd0;
                sec_ret <= H_MBR; st <= S_SEC;
            end

            H_MBR: begin
                status  <= ST_VBR; phase <= PH_VBR;
                lba     <= part_lba;
                sec_ret <= H_VBR; st <= S_SEC;
            end

            H_VBR: if (spc == 8'd0 || nfats == 8'd0) begin
                err <= E_FS; st <= S_ERROR;
            end else begin
                fat_begin     <= part_lba + {16'd0, reserved};
                cluster_begin <= part_lba + {16'd0, reserved}
                                 + (fat_size * {24'd0, nfats});
                card_up      <= 1'b1;
                status       <= ST_DIR;
                stage        <= 3'd0;
                found        <= 8'd0;
                dir_end      <= 1'b0;
                cur_cluster  <= root_cluster;
                sec_in_clust <= 8'd0;
                st           <= H_DIRSEC;
            end

            // ================= directory walk ==============================
            H_DIRSEC: begin
                phase   <= PH_DIR;
                lba     <= clust_lba;
                sec_ret <= H_DIRNEXT;
                st      <= S_SEC;
            end
            H_DIRNEXT: if (dir_end) begin
                st <= H_STAGE;
            end else if (sec_in_clust + 8'd1 == spc) begin
                sec_in_clust <= 8'd0;
                phase        <= PH_FAT;
                lba          <= fat_begin + {25'd0, cur_cluster[31:7]};
                sec_ret      <= H_DIRFAT;
                st           <= S_SEC;
            end else begin
                sec_in_clust <= sec_in_clust + 8'd1;
                st           <= H_DIRSEC;
            end
            H_DIRFAT: if (next_cluster[27:0] >= 28'hFFFFFF8
                          || next_cluster[27:0] < 28'd2) begin
                dir_end <= 1'b1;
                st      <= H_DIRNEXT;
            end else begin
                cur_cluster <= {4'd0, next_cluster[27:0]};
                st          <= H_DIRSEC;
            end

            // Move to the next directory in the scan.  Category boundaries are
            // snapshotted here, which is what makes each category a contiguous
            // run of catalogue indices.
            H_STAGE: begin
                if (stage == 3'd1) b_disk <= found;
                if (stage == 3'd2) b_tape <= found;
                if (stage == 3'd3) b_rom  <= found;
                if (stage == 3'd4) b_cust <= found;
                if (stage == 3'd5) b_prn  <= found;

                // Settings are read between the root scan and the
                // subdirectories, not after everything.  The saved boot ROM is
                // matched by first cluster while the ROM folder's directory
                // entries go past, so its value has to be in hand before that
                // scan starts.
                if ((stage == 3'd0) && set_present && !cfg_done) begin
                    cfg_done     <= 1'b1;
                    status       <= ST_DIR;
                    phase        <= PH_CFG;
                    cfg_magic_ok <= 8'd0;
                    lba          <= cluster_begin
                                    + ((cfg_clust - 32'd2) * {24'd0, spc});
                    sec_ret      <= H_CFG;
                    st           <= S_SEC;
                // /PRINTS is walked after /CUSTOM, and its files end the
                // catalogue: n_total is where they stop.  Then /AUTO, at
                // power-up only, whose file goes in past n_total.
                end else if ((stage[2:1] == 2'b11) && (stage[0] || !sub_have[6])) begin
                    if (!stage[0]) n_total <= found;
                    if (stage[0]) begin
                        au_done  <= 1'b1;
                        au_ready <= au_found;
                    end
                    status  <= ST_RDY;
                    phase   <= PH_NONE;
                    // A re-scan after creating a file goes back to finish
                    // the creation, NOT round the power-up path again: that
                    // would reload the boot ROM and reset the machine a second
                    // time for a file the user only asked to be made.
                    if (rescan) begin
                        st <= H_MKDONE;
                    end else if (cd_scan) begin
                        // A folder change: the list is ready.  Another one
                        // queued behind it is served from idle.
                        cd_scan <= 1'b0;
                        st      <= H_IDLE;
                    end else begin
                        // What the machine comes up as, read off the card:
                        // the BASIC out of /ROMS -- both halves if both are
                        // there -- and the disk ROM on top of it if the card
                        // carries one.  Nothing has to be chosen for that to
                        // happen, because the bitstream has no BASIC of its
                        // own and a card with DECB on it is a machine with
                        // drives.  Choosing a ROM in the menu only matters
                        // for a custom one: it is saved, and then it wins.
                        // The BASIC goes in FIRST and whatever the user
                        // chose goes on top of it, because the choice is
                        // often an 8 KB DECB -- a cartridge, not an operating
                        // system -- and a machine with a disk ROM and no
                        // BASIC under it is no machine at all.  A 16 KB boot
                        // ROM is the exception: that IS the BASIC, so it goes
                        // in on its own.
                        if (bas_rank != 2'd0) begin
                            load_pending <= 1'b1;
                            pending_idx  <= bas_idx;
                            boot_after   <= dk_found;
                        end
                        rs_new <= 1'b0;
                        // and the drives and the tape as they were left,
                        // once the machine is built (see "the mount records")
                        rr_on  <= rr_ok;
                        rr_ok  <= 1'b0;
                        rr_k   <= 3'd0;
                        rr_ph  <= 1'b0;
                        st <= H_IDLE;
                    end
                end else if ((stage == 3'd4) && rs_walk && rs_bad) begin
                    // the set's cluster was no folder: /ROMS after all
                    stage   <= 3'd3;
                    rs_walk <= 1'b0;
                end else if (sub_have[stage] || rs_go) begin
                    if (stage == 3'd6) n_total <= found;
                    rs_walk      <= rs_go;
                    rs_first     <= rs_go;
                    cur_cluster  <= rs_go ? {4'd0, rs_clust}
                                  : ov_on ? ov_top : sub_clust[stage];
                    if (stage == 3'd2)
                        tdir_cur <= ov_on ? ov_top[27:0] : sub_clust[2][27:0];
                    if (stage == 3'd1)
                        ddir_cur <= ov_on ? ov_top[27:0] : sub_clust[1][27:0];
                    sec_in_clust <= 8'd0;
                    dir_end      <= 1'b0;
                    stage        <= stage + 3'd1;
                    st           <= H_DIRSEC;
                end else begin
                    // no such directory: skip it, but still record the boundary
                    stage <= stage + 3'd1;
                    st    <= H_STAGE;
                end
            end

            H_CFG: begin
                if (cfg_magic_ok == 8'd8) begin
                    set_loaded <= cfg_val;
                    set_valid  <= 1'b1;
                    rr_ok      <= 1'b1;
                    rs_clust   <= cfg_rs;
                end
                phase <= PH_NONE;
                st    <= H_STAGE;      // carry on into the subdirectories
            end

            // ================= idle ========================================
            // Order matters: a sector the drive is waiting on comes first,
            // because DECB is sitting in a BUSY poll while it waits.
            H_IDLE: begin
                busy <= 1'b0;
                // a set's machine is built once its boot chain has run out
                if (rs_busy && !rs_rebuild && !rs_new && !load_pending
                    && !save_pending && !mk_pending && !mk_busy)
                    rs_busy <= 1'b0;
                if (secr_pending && !need_remap) begin
                    secr_pending <= 1'b0;
                    if (sec_ok && sec_have && (sec_cd == req_drive)
                        && (sec_ci == {tbl_index, want_half})) begin
                        // The same sector again, already in dbuf: answer now.
                        // This is the retry after DECB aborted a slow read.
                        sec_ack <= 1'b1;
                        sec_err <= 1'b0;
                    end else if (sec_ok) begin
                        dl_raddr  <= tbl_index;
                        sec_have  <= 1'b0;
                        sec_fetch <= 1'b1;
                        sec_ci    <= {tbl_index, want_half};
                        sec_cd    <= req_drive;
                        st        <= H_SECGO;
                    end else begin
                        sec_ack <= 1'b1;
                        sec_err <= 1'b1;
                    end
                // Rebuild the map for the drive being asked for, leaving the
                // request queued: the pending flag is deliberately NOT cleared,
                // so the next pass through here serves it against its own map.
                end else if (need_remap && (secr_pending || secw_pending)) begin
                    remap       <= 1'b1;
                    dsk_mounted <= 1'b0;
                    // The drive is being used: the tape comes off the deck,
                    // as it does when a disk is mounted.  They share dbuf.
                    tape_mounted <= 1'b0;
                    cur_drv     <= req_drive;
                    dsk_idx     <= drv_idx[req_drive];
                    status      <= ST_MNT;
                    st          <= H_MNTW;
                // A mount record to rewrite: eight clocks, then saved.
                end else if (mw_pending) begin
                    mw_pending <= 1'b0;
                    didx       <= {3'd0, mw_rec, 3'd0};
                    st         <= H_RECW;
                end else if (load_pending && n_total != 8'd0) begin
                    load_pending <= 1'b0;
                    meta_raddr   <= pending_idx;
                    busy         <= 1'b1;
                    status       <= ST_LOAD;
                    decb_pos     <= 4'd0;
                    decb_hit     <= 1'b0;
                    // not the auto-start cartridge, past n_total
                    was_rom      <= ({1'b0, pending_idx} >= b_rom)
                                 && ({1'b0, pending_idx} < n_total);
                    rom_nocart   <= 1'b0;
                    st           <= H_LOADW;
                end else if (mount_pending && n_total != 8'd0) begin
                    mount_pending <= 1'b0;
                    meta_raddr    <= mount_idx;
                    dsk_idx       <= mount_idx;
                    dsk_mounted   <= 1'b0;
                    remap         <= 1'b0;
                    cur_drv            <= mount_into;
                    drv_idx[mount_into] <= mount_idx;
                    drv_lst[mount_into] <= 1'b1;
                    dn_pending[mount_into] <= 1'b1;   // its name, for DRIVE
                    // A tape and a floppy share the one sector buffer, and the
                    // tape owns its read port while it is mounted -- so a tape
                    // left in place stops the drive reading anything at all.
                    tape_mounted  <= 1'b0;
                    status        <= ST_MNT;
                    st            <= H_MNTW;
                end else if (tapem_pending && n_total != 8'd0) begin
                    tapem_pending <= 1'b0;
                    meta_raddr    <= tapem_idx;
                    tape_idx      <= tapem_idx;
                    tape_mounted  <= 1'b0;
                    dsk_mounted   <= 1'b0;      // same buffer; see above
                    st            <= T_MNTW;
                end else if (tseek_want && tape_mounted && !rec_live && !rec_pending
                             && !rec_write && !rec_fill) begin
                    // No tape read is in flight here, so the player can be
                    // moved: its next fetch reads tape_pos, which is the new
                    // place by then.
                    tseek_want    <= 1'b0;
                    tseek_rew     <= 1'b0;
                    tape_seek     <= 1'b1;      // to rec_pos, as it is next clock
                    rec_follow    <= 1'b0;
                    if (tseek_rew) rec_pos <= 32'd0;
                end else if (tend_want && tape_mounted && !rec_live && !rec_pending
                             && !rec_write && !rec_fill) begin
                    tend_want    <= 1'b0;   // F8: from the first window on
                    tend_on      <= 1'b1;
                    tend_nz      <= 1'b0;
                    tend_z       <= 1'b0;
                    tape_last    <= 22'd0;
                    tape_want    <= 32'd0;
                    cur_cluster  <= tape_first;
                    sec_in_clust <= 8'd0;
                    bytes_done   <= 32'd0;
                    st           <= T_SEEK;
                end else if (taper_pending && tape_mounted && !rec_live) begin
                    taper_pending <= 1'b0;
                    tape_want     <= tape_pos;
                    // Walk from the start of the file each time.  A tape plays
                    // at 150 bytes a second, so a window lasts nearly two
                    // seconds and the walk costs nothing anyone can hear.
                    cur_cluster  <= tape_first;
                    sec_in_clust <= 8'd0;
                    bytes_done   <= 32'd0;
                    st           <= T_SEEK;
                end else if (rec_pending && rec_armed && rec_room) begin
                    // Reuses the tape seek to find the sector and the disk
                    // write's read-modify-write tail to put it back.
                    rec_pending  <= 1'b0;
                    rec_write    <= 1'b1;
                    tape_want    <= rec_pos;
                    rec_pos      <= rec_pos + 32'd256;
                    if (rec_pos[29:8] >= tape_last) tape_last <= rec_pos[29:8] + 22'd1;
                    cur_cluster  <= tape_first;
                    sec_in_clust <= 8'd0;
                    bytes_done   <= 32'd0;
                    st           <= T_SEEK;
                // The virtual printer.  Opening a job hunts the FAT for its run
                // and writes nothing; see "the virtual printer" above.
                end else if (prn_want && !prn_open && !prn_op && prn_slot_have
                             && !prn_fail) begin
                    if (prn_clusts == 16'd0 || tot_sec == 32'd0) begin
                        prn_fail <= 1'b1;
                    end else begin
                        prn_op   <= 1'b1;
                        mk_need  <= prn_clusts;
                        fs_clust <= 32'd0;
                        fat_sec  <= 32'd0;
                        fs_run   <= 16'd0;
                        fs_done  <= 1'b0;
                        mk_first <= 32'd0;
                        st       <= H_MKFSCAN;
                    end
                // A full sector of it, or the part of one there is once the
                // job has gone quiet.  Straight out of names[] into the run.
                end else if (prn_open && !prn_op && !prn_full
                             && (prn_cnt[9] || (prn_done && prn_dirty))) begin
                    prn_op <= 1'b1;
                    lba    <= mk_lba;
                    wmode  <= WM_PRN;
                    w_ret  <= P_WDONE;
                    st     <= H_MKWRITE;
                // Closing it: the chain, the entry, FSInfo, a re-scan -- NEW
                // BLANK DISK's tail.  The entry is a read-modify-write through
                // the shared sector buffer, so it waits for the drive to be
                // quiet, as a rename does.
                end else if (prn_open && !prn_op && fdc_idle
                             && (prn_full || (prn_done && !prn_dirty
                                              && !prn_hold_v && !prn_lf))) begin
                    // Quiet: what is in the buffer is the last sector, already
                    // written.  Full: it is the start of the next file.
                    if (!prn_full) prn_cnt <= 10'd0;
                    if (!prn_slot_have || (prn_bytes == 20'd0)) begin
                        prn_open <= 1'b0;          // nowhere to put it: let it go
                    end else begin
                        prn_op     <= 1'b1;
                        // the clusters it used: every one started by a full
                        // sector, and the one the last part-sector opened
                        mk_need    <= mk_cl_left + {15'd0, !prn_full && (prn_cnt != 10'd0)
                                                           && (mk_sec_in == 8'd0)};
                        mk_name[0]<="P"; mk_name[1]<="R"; mk_name[2]<="I";
                        mk_name[3]<="N"; mk_name[4]<="T";
                        mk_name[5]<={4'h3, np_d1}; mk_name[6]<={4'h3, np_d0};
                        mk_name[7]<=" ";
                        mk_name[8]<="T"; mk_name[9]<="X"; mk_name[10]<="T";
                        mk_size    <= {12'd0, prn_bytes};
                        mk_dlba    <= prn_slot_lba;
                        mk_doff    <= prn_slot_off;
                        fat_sec    <= mk_first >> 7;
                        fat_cbase  <= fat_begin;
                        fat_copy   <= 8'd0;
                        st         <= H_MKFATR;
                    end
                // A menu rename: not while a tape save owns the buffer, and not
                // until the drive has been quiet (see fdc_quiet).  It waits;
                // it is not dropped.
                // A drive's name into its slot, while its catalogue entry is
                // still the one it was mounted from.  Ahead of the rename and
                // the folder change, both of which would move it.
                end else if (dn_pending != 4'd0) begin
                    dn_pending[dn_k] <= 1'b0;
                    if (drv_have[dn_k] && drv_lst[dn_k]) begin
                        cpy_src  <= drv_idx[dn_k];
                        cpy_slot <= {1'b1, dn_k};
                        cpy_cd   <= 1'b0;
                        cdn_on   <= 1'b1;
                        cdn_c    <= 4'd0;
                        st       <= H_CDN;
                    end
                end else if (gren_pending && n_total != 8'd0 && fdc_idle && !prn_open
                             && !rec_live && !rec_pending && !rec_write) begin
                    gren_pending <= 1'b0;
                    gren_busy    <= 1'b1;
                    gren_root    <= 1'b0;
                    meta_raddr   <= gren_idx;
                    st           <= G_WAIT;
                // Entering and leaving a folder both end in a re-scan.  Not
                // while a recording owns the buffer, and not while either
                // rename is waiting: the menu's entry number belongs to this
                // list, and the tape's TAPEnn number to this folder.
                end else if ((cd_pending || cdup_pending || cdhome_pending)
                             && !gren_pending && !ren_want
                             && !rec_live && !rec_pending && !rec_write) begin
                    if (cd_pending) begin
                        cd_pending <= 1'b0;
                        cd_scan    <= 1'b1;
                        meta_raddr <= cd_idx;
                        st         <= H_CDW0;
                    end else begin
                        cdup_pending   <= 1'b0;
                        cdhome_pending <= 1'b0;
                        if (fold_depth != 2'd0) begin
                            fold_depth <= cdhome_pending ? 2'd0 : fold_depth - 2'd1;
                            st         <= H_CDSCAN;
                        end
                    end
                // Not while the last window is still being padded either: the
                // rename's read-modify-write borrows the buffer that window is
                // in, and T_BACK then throws the window away.
                end else if (ren_want && !rec_pending && !rec_write && !rec_fill
                             && tape_mounted && !prn_open) begin
                    // The tape comes off the deck while its entry is rewritten:
                    // the read-modify-write borrows dbuf, which is its window.
                    // It goes back on afterwards, rewound, as a load would.
                    ren_want     <= 1'b0;
                    ren_busy     <= 1'b1;
                    tape_mounted <= 1'b0;
                    st           <= R_START;
                end else if (secw_pending && dsk_mounted && !need_remap) begin
                    secw_pending <= 1'b0;
                    dl_raddr     <= tbl_index;
                    st           <= H_SECWGO;
                end else if (rset_pending && n_total != 8'd0) begin
                    // the picked folder's first cluster, a clock from now
                    rset_pending <= 1'b0;
                    meta_raddr   <= rset_ix;
                    st           <= H_RSETW;
                end else if (hard_pending) begin
                    hard_pending <= 1'b0;
                    // A power cycle puts the card's disk ROM back, so a
                    // reboot has to as well, or HARD RESET would drop a
                    // DECB machine into bare BASIC with no drive.  The load
                    // path ends at H_COLD, which clears $0071 itself, so the
                    // cold start comes for free and H_HARD is only needed
                    // when there is nothing to reload.
                    if (dk_found || (comb_on && big_found)) begin
                        load_pending <= 1'b1;
                        pending_idx  <= dk_found ? dk_idx : big_idx;
                    end else begin
                        busy <= 1'b1;
                        st   <= H_HARD;
                    end
                end else if (save_pending && set_present) begin
                    save_pending <= 1'b0;
                    status       <= ST_SAVE;
                    st           <= H_SAVE;
                end else if (save_pending && !mk_busy) begin
                    // No COCO2.CFG on the card.  This used to drop the save on
                    // the floor, which is why nothing persisted on a fresh
                    // card and the video standard came back as the default
                    // every time.  Make the file instead, then save into it.
                    save_pending <= 1'b0;
                    mk_pending   <= 1'b1;
                    mk_cfg       <= 1'b1;
                    mk_stat      <= 2'd1;
                end else if (rs_rebuild && !save_pending && !mk_pending && !mk_busy) begin
                    rs_rebuild <= 1'b0;
                    st         <= H_RSCAN;
                // A page for the print viewer, while no print job holds the
                // buffer it goes into.  A job opens only from here, so none
                // can start while the page is being read.
                end else if (view_pending && !prn_open && !prn_want && !prn_op
                             && n_total != 8'd0) begin
                    view_pending <= 1'b0;
                    view_ready   <= 1'b0;
                    meta_raddr   <= view_idx;
                    st           <= V_W;
                end else if (mk_pending && !prn_open) begin
                    mk_pending <= 1'b0;
                    mk_busy    <= 1'b1;
                    // The tape comes off the deck.  Creating a file borrows
                    // dbuf, which IS the tape's window, so a tape left mounted
                    // would play whatever the FAT happened to leave there --
                    // and appending to /DISKS shifts every tape and ROM
                    // catalogue index by one, so tape_idx would name the wrong
                    // file even if the buffer survived.  The ROM index is
                    // re-derived from its cluster by the re-scan; this one is
                    // not, so it goes.
                    tape_mounted <= 1'b0;
                    // Holding the CoCo in reset for the duration, as mounting
                    // does.  A creation is up to a second of SPI traffic and it
                    // borrows dbuf, so a drive being served across it would be
                    // served the wrong bytes.
                    busy       <= 1'b1;
                    if (mk_cfg) begin
                        mk_name[0]<="C"; mk_name[1]<="O"; mk_name[2]<="C";
                        mk_name[3]<="O"; mk_name[4]<="2"; mk_name[5]<=" ";
                        mk_name[6]<=" "; mk_name[7]<=" ";
                        mk_name[8]<="C"; mk_name[9]<="F"; mk_name[10]<="G";
                        mk_size <= 32'd512;
                        mk_fill <= 8'h00;
                    end else begin
                        // NEWnn.DSK, nn being the first number /DISKS does not
                        // already have.  $30 is ASCII '0'.
                        mk_name[0]<="N"; mk_name[1]<="E"; mk_name[2]<="W";
                        mk_name[3]<={4'h3, nd_d1}; mk_name[4]<={4'h3, nd_d0};
                        mk_name[5]<=" "; mk_name[6]<=" "; mk_name[7]<=" ";
                        mk_name[8]<="D"; mk_name[9]<="S"; mk_name[10]<="K";
                        // 35 x 18 x 256 bytes of $FF.  A blank RS-DOS disk is
                        // exactly that: every granule free, every directory
                        // entry never-used.  It needs no format afterwards.
                        mk_size <= 32'd161280;
                        mk_fill <= 8'hFF;
                    end
                    st <= H_MK;
                // Putting back what was in the drives and on the deck, last of
                // all, so the machine has been built (its loads come first, and
                // one that is not a disk ROM empties the drives).  Each record
                // is read, its folder listed, and what is found there mounted
                // by the paths a menu pick takes; then the lists go back to
                // the top of every category.
                end else if (rr_on && !rr_ph) begin
                    if (rr_k == 3'd5) begin
                        rr_on <= 1'b0;
                        if (fold_depth != 2'd0) begin
                            fold_depth <= 2'd0;
                            st         <= H_CDSCAN;
                        end
                    end else begin
                        didx <= {3'd0, rr_k, 3'd0};
                        st   <= H_RRW;
                    end
                end else if (rr_on) begin
                    rr_ph <= 1'b0;
                    rr_k  <= rr_k + 3'd1;
                    if (rr_hit && rr_k[2]) begin
                        tapem_pending <= 1'b1;
                        tapem_idx     <= rr_idx;
                        tape_auto     <= 1'b1;      // not remembered again
                    end else if (rr_hit) begin
                        mount_pending <= 1'b1;
                        mount_idx     <= rr_idx;
                        mount_into    <= rr_k[1:0];
                    end
                end
            end

            // ================= the mount records ===========================
            // One record rewritten: byte didx[2:0] of {folder, file}.
            H_RECW: begin
                mr_we <= 1'b1;
                mr_wa <= didx[5:0];
                mr_wd <= mw_byte;
                didx  <= didx + 9'd1;
                if (didx[2:0] == 3'd7) begin
                    // Saved only into a COCO2.CFG that is there.  Creating one
                    // borrows the sector buffer and takes the tape off the
                    // deck; the record goes out with the next settings save.
                    if (set_present) save_pending <= 1'b1;
                    st <= H_IDLE;
                end
            end
            // One record read back, a byte a clock into the top of rr_sh.  The
            // RAM's read is registered: H_RRW is the clock the first byte
            // takes, and in H_RRD mr_q is the byte before didx.
            H_RRW: begin
                didx <= didx + 9'd1;
                st   <= H_RRD;
            end
            H_RRD: begin
                rr_sh <= {mr_q, rr_sh[63:8]};
                didx  <= didx + 9'd1;
                if (didx[2:0] == 3'd0) st <= H_RRGO;
            end
            // Nothing there (or no folder), or list its folder as the open
            // one -- the scan looks for the file (rr_hit) -- and come back to
            // idle, where rr_ph sends it to be mounted.
            H_RRGO: begin
                rr_hit <= 1'b0;
                if ((rr_sh[27:1] == 27'd0) || (rr_sh[59:33] == 27'd0)) begin
                    rr_k <= rr_k + 3'd1;
                    st   <= H_IDLE;
                end else begin
                    ov_clust[0] <= rr_sh[59:32];
                    fold_cat    <= rr_k[2] ? 2'd2 : 2'd1;
                    fold_depth  <= 2'd1;
                    rr_ph       <= 1'b1;
                    st          <= H_CDSCAN;
                end
            end

            // ================= image streaming =============================
            // The catalogue is a block RAM, so meta_raddr set in H_IDLE only
            // reaches mc_q / ms_q a clock later.  H_LOADW is that clock.
            H_LOADW: st <= H_LOADSET;
            H_LOADSET: begin
                file_size    <= ms_q;
                cur_cluster  <= mc_q;
                sec_in_clust <= 8'd0;
                bytes_done   <= 32'd0;
                phase        <= PH_FILE;
                // A full 16 KB image out of /ROMS is a replacement operating
                // system, so it goes where the BASIC ROM lives.
                //
                // An 8 KB one cannot be placed on its size: Color BASIC 1.3,
                // Extended BASIC and an 8 KB DECB are all 8 KB files in
                // /ROMS, and they belong at $A000, $8000 and $C000.  Only the
                // bytes say which, and they are not read until the file
                // streams -- so an 8 KB file goes into the cartridge window
                // first, as it always has, and H_COLD2 puts it where it
                // belongs afterwards if it turns out to be part of a BASIC.
                // rl_mode is that second pass, and its destination is known.
                to_rom       <= (rl_mode != 2'd0) ||
                                (was_rom && (ms_q >= 32'h4000));
                to_half      <= (rl_mode == 2'd2);
                vec_hi       <= 8'd0;
                ecb_sig      <= 2'd0;
                if (ms_q == 32'd0 || mc_q < 32'd2) begin
                    err <= E_NOFILE; st <= S_ERROR;
                end else st <= H_FILESEC;
            end
            H_FILESEC: begin
                phase   <= PH_FILE;
                lba     <= clust_lba;
                sec_ret <= H_FILENEXT;
                st      <= S_SEC;
            end
            H_FILENEXT: if (bytes_done >= file_size ||
                            bytes_done >= (to_rom ? 32'h6000 : CART_MAX)) begin
                st <= H_COLD;
            end else if (sec_in_clust + 8'd1 == spc) begin
                sec_in_clust <= 8'd0;
                phase        <= PH_FAT;
                lba          <= fat_begin + {25'd0, cur_cluster[31:7]};
                sec_ret      <= H_FILEFAT;
                st           <= S_SEC;
            end else begin
                sec_in_clust <= sec_in_clust + 8'd1;
                st           <= H_FILESEC;
            end
            // dl_raddr was set in H_IDLE; this is the table's read clock.
            // dl_q is a registered read of the sector table, so it is not
            // valid until the clock after dl_raddr changes.  The read path
            // spends H_SECGO waiting for exactly that; skipping it here meant
            // every write used the PREVIOUS lookup's address.  Only writes
            // whose sector happened to match the one before them landed --
            // which is why the directory survived and the FAT and the data
            // granule went astray.
            H_SECWGO: st <= H_SECWRD;
            H_SECWRD: if (!sec_ok) begin
                secw_ack <= 1'b1; secw_err <= 1'b1; st <= H_IDLE;
            end else begin
                lba      <= dl_q;
                w_half   <= want_half;
                phase   <= PH_WSEC;      // keeps the OTHER half in obuf
                sec_ret <= H_SECWCMD;
                st      <= S_SEC;
            end
            // both halves are now in hand: dbuf from the CPU, obuf from the card
            H_SECWCMD: begin
                cmd_idx    <= 6'd24;
                cmd_arg    <= ccs ? lba : {lba[22:0], 9'd0};
                cmd_crc    <= 8'h01;
                extra_want <= 3'd0;
                cmd_byte   <= 3'd0;
                wr_disk    <= 1'b1;
                wmode      <= WM_DISK;
                ret        <= W_GAP;
                st         <= S_CMD;
            end
            T_RECDONE: begin
                wr_disk   <= 1'b0;
                rec_write <= 1'b0;
                st        <= H_IDLE;
            end
            H_SECWDONE: begin
                wr_disk  <= 1'b0;
                secw_ack <= 1'b1;
                secw_err <= 1'b0;
                st       <= H_IDLE;
            end
            H_FILEFAT: if (next_cluster[27:0] >= 28'hFFFFFF8
                           || next_cluster[27:0] < 28'd2) begin
                st <= H_COLD;
            end else begin
                cur_cluster <= {4'd0, next_cluster[27:0]};
                phase       <= PH_FILE;
                st          <= H_FILESEC;
            end

            // ================= force a cold start ==========================
            // Color BASIC only runs the cartridge check on a COLD start:
            //     $A017  LDA  $71 / CMPA #$55 / BNE cold_start
            // and the "DK" compare against $C000 sits on that cold path.  After
            // the first boot $0071 holds $55, so every later reset takes the
            // warm path and silently ignores the cartridge.  Clearing the flag
            // is the hardware equivalent of POKE 113,0, and it has to happen
            // while `busy` still owns port A of the RAM.
            H_COLD: begin
                wr_en   <= 1'b1;
                wr_addr <= 16'h0071;
                wr_data <= 8'h00;
                st      <= H_COLD2;
            end
            H_COLD2: begin
                busy        <= 1'b0;
                bytes_done  <= 32'd0;
                phase       <= PH_NONE;
                decb_loaded <= decb_hit;
                // ---- what was that, and does anything follow it? --------
                // A reset vector into $A000-$BFFF is what makes an image an
                // operating system the 6809 can start on.  Set only when the
                // image went into the BASIC window: an 8 KB file passes
                // through the cartridge window first, and only its second
                // pass counts.
                if (to_rom && (vec_hi[7:5] == 3'b101)) bas_ok <= 1'b1;
                // rl_mode 1 is the Extended half going to $8000, and it only
                // gets there because the image said "EX".
                if (to_rom && (rl_mode == 2'd1)) ecb_ok <= 1'b1;
                // a BASIC that brought its own disk ROM, or one that did not
                if (to_rom) comb_on <= decb_hit;
                rl_mode <= 2'd0;
                // An 8 KB file out of /ROMS has just gone into the cartridge
                // window, because until it streamed nothing could say what it
                // was.  Now the bytes have said:
                //   "EX" at the start      Extended BASIC -> $8000
                //   a reset vector at end  Color BASIC    -> $A000
                //   neither                a cartridge ROM, and an 8 KB DECB
                //                          is exactly that, so it stays put
                // Either BASIC is loaded again, into the half it belongs in.
                if (was_rom && !to_rom && (rl_mode == 2'd0)
                    && (file_size >= 32'h2000)) begin
                    if (ecb_sig == 2'b11) begin
                        rl_mode      <= 2'd1;
                        load_pending <= 1'b1;
                    end else if (vec_hi[7:5] == 3'b101) begin
                        rl_mode      <= 2'd2;
                        load_pending <= 1'b1;
                    end
                end else if ((rl_mode == 2'd1) && !bas_ok
                             && (bas_rank != 2'd0) && (bas_idx != pending_idx)) begin
                    // Extended BASIC is at $8000 now, and it is half a
                    // machine: it calls into Color BASIC and has no reset
                    // vector of its own.  So the card is asked for one.
                    load_pending <= 1'b1;
                    pending_idx  <= bas_idx;
                end else if ((rl_mode == 2'd2) && !ecb_ok && ext_found
                             && (ext_idx != pending_idx)) begin
                    // The other way round: a Color BASIC has just gone in at
                    // $A000 and $8000 is empty, so this is a plain CoCo with
                    // no Extended BASIC -- and Disk BASIC, which is what most
                    // people load next, is an extension OF Extended BASIC and
                    // cannot start without it.  If the card keeps its halves
                    // apart, the Extended one is fetched now.
                    load_pending <= 1'b1;
                    pending_idx  <= ext_idx;
                end else if (boot_after && dk_found
                             && (dk_idx != pending_idx)) begin
                    // The BASIC is in; now the card's disk ROM goes on top of
                    // it, which for an 8 KB DECB means the cartridge window
                    // exactly as it always did.
                    boot_after   <= 1'b0;
                    load_pending <= 1'b1;
                    pending_idx  <= dk_idx;
                end
                // Out of /ROMS (or a set, or /CUSTOM) and a BASIC, or half of
                // one: not a cartridge.  Anything else that size is kept as
                // one, whatever it says inside -- a disk ROM of any make, an
                // EDTASM -- and whether it can reach a disk is its own
                // business.  It used to have to carry DISK EXTENDED.
                rom_nocart  <= was_rom && !decb_hit
                               && (to_rom || (ecb_sig == 2'b11) || (vec_hi[7:5] == 3'b101));
                // Loading anything else ejects the disk: the ROM that knew how
                // to reach it is gone.
                if (!decb_hit && !hard_keep) begin
                    dsk_mounted <= 1'b0;
                    drv_have    <= 4'd0;
                end
                hard_keep   <= 1'b0;
                status      <= ST_RDY;
                st          <= H_IDLE;
            end

            // ================= mounting a .DSK =============================
            // Walk the cluster chain once, writing the LBA of every 512-byte
            // sector into the table.  After this a sector request is a lookup
            // and a single read, with no FAT traffic at all.
            H_MNTW: st <= H_MNT;
            H_MNT: begin
                file_size    <= mnt_size;
                cur_cluster  <= mnt_clust;
                dsk_hdr      <= mnt_size[7:0];    // JVC header = size mod 256
                dsk_spt      <= 8'd18;
                dl_waddr     <= 10'd0;
                dsk_nsec     <= 10'd0;
                sec_in_clust <= 8'd0;
                if (!remap) begin
                    // remembered, unless this is the power-up putting it back
                    if (!rr_on) begin
                        mw_pending <= 1'b1;
                        mw_rec     <= {1'b0, cur_drv};
                        mw_file    <= mc_q[27:0];
                        mw_dir     <= ddir_cur;
                    end
                    drv_clust[cur_drv] <= mc_q[27:0];
                    drv_size[cur_drv]  <= {(ms_q[31:20] != 12'd0) ? 12'hFFF : ms_q[19:8],
                                           ms_q[7:0]};
                end
                if (mnt_size == 32'd0 || mnt_clust < 32'd2) begin
                    err <= E_NOFILE; st <= S_ERROR;
                end else st <= H_MNTCL;
            end
            // One table entry per sector of the current cluster.
            H_MNTCL: begin
                dl_we    <= 1'b1;
                dl_wdata <= clust_lba;
                dl_waddr <= dsk_nsec;
                dsk_nsec <= dsk_nsec + 10'd1;
                if (dsk_nsec == 10'd0) first_lba <= clust_lba;
                if ((dsk_nsec + 10'd1 >= DSK_SECS[9:0]) ||
                    ({22'd0, dsk_nsec + 10'd1} << 9) >= file_size) begin
                    st <= H_MNTHDR;
                end else if (sec_in_clust + 8'd1 == spc) begin
                    sec_in_clust <= 8'd0;
                    phase        <= PH_FAT;
                    lba          <= fat_begin + {25'd0, cur_cluster[31:7]};
                    sec_ret      <= H_MNTFAT;
                    st           <= S_SEC;
                end else begin
                    sec_in_clust <= sec_in_clust + 8'd1;
                    st           <= H_MNTCL;
                end
            end
            H_MNTFAT: if (next_cluster[27:0] >= 28'hFFFFFF8
                          || next_cluster[27:0] < 28'd2) begin
                st <= H_MNTHDR;
            end else begin
                cur_cluster <= {4'd0, next_cluster[27:0]};
                st          <= H_MNTCL;
            end
            // A JVC image may carry a short header; its first byte is the
            // sector count per track.  Headerless images -- which is most of
            // them, since 35 x 18 x 256 divides by 256 -- skip this entirely.
            H_MNTHDR: if (dsk_hdr == 8'd0) begin
                st <= remap ? H_REMAPDONE : H_MNTDONE;
            end else begin
                phase    <= PH_HDR;
                lba      <= first_lba;
                sec_ret  <= remap ? H_REMAPDONE : H_MNTDONE;
                st       <= S_SEC;
            end

            // A drive switch, not a new disk.  Everything H_MNTDONE does
            // besides making the map live would be wrong here: pulsing `busy`
            // resets the CoCo, and clearing $0982 in the middle of a transfer
            // is what the transfer is waiting on.  RS-DOS asked for a sector
            // and is owed exactly that.
            H_REMAPDONE: begin
                remap       <= 1'b0;
                dsk_mounted <= 1'b1;
                phase       <= PH_NONE;
                status      <= ST_RDY;
                st          <= H_IDLE;
            end
            // Mounting restarts the machine, and it matters that this is a
            // WARM start.  Clearing $0071 as the cartridge loader does would
            // send DECB through its full DOS initialisation, and a DIR
            // immediately after that reads the right sector, gets all 256
            // bytes and no error, and gives up anyway -- measured.  Leaving the
            // flag alone keeps the initialised state that already works, which
            // is exactly what pressing RESET by hand was doing.
            //
            // DECB survives a warm start because its hooks live in RAM, which
            // is not cleared, and its ROM is still in the cartridge window.
            H_MNTDONE: begin
                dsk_mounted       <= 1'b1;
                drv_have[cur_drv] <= 1'b1;
                phase       <= PH_NONE;
                // Port A, for the $0982 write below -- and NOT a reset: see
                // busy_wronly.  This used to warm-restart the machine on
                // every mount.
                busy        <= 1'b1;
                busy_wronly <= 1'b1;
                st          <= H_MNTRST;
            end
            // Clear DECB's transfer flag at $0982 as the disk-init routine at
            // $C0F0 would.  That routine only runs on a cold start, and the
            // mount deliberately does a warm one, so the flag survives with
            // whatever value it had.
            //
            // It matters because DSKCON toggles the flag with COM $0982 rather
            // than setting it, and the NMI handler at $D8A1 only redirects the
            // return when it is non-zero:
            //
            //     LDA $0982 / BEQ (do nothing) / LDX $0983 / STX 10,S
            //
            // So starting from $FF, the toggle makes it zero, the handler does
            // nothing, and RS-DOS's transfer loop -- which has no other exit --
            // never ends.  One value of one byte decides whether the first
            // disk operation of a session works or hangs the machine.
            // A cold start, as distinct from the menu's RESET.  Clearing the
            // warm-start flag is what makes Colour BASIC re-run its full
            // initialisation and re-check the cartridge window for the DK
            // signature, so a disk ROM comes back up initialised from scratch
            // instead of resuming whatever state it was in.  Asserting busy is
            // what pulses the machine reset.
            H_HARD: begin
                wr_en   <= 1'b1;
                wr_addr <= 16'h0071;
                wr_data <= 8'h00;
                st      <= H_HARD2;
            end
            H_HARD2: begin
                busy   <= 1'b0;
                hard_keep <= 1'b0;
                status <= ST_RDY;
                st     <= H_IDLE;
            end

            // With the CoCo running, the write waits for wr_slot; see the
            // port.  Hard reset and disk creation come through here with the
            // machine held in reset, and go straight through.
            H_MNTRST: if (!busy_wronly || wr_slot) begin
                wr_en   <= 1'b1;
                wr_addr <= 16'h0982;
                wr_data <= 8'h00;
                st      <= H_MNTRST2;
            end
            H_MNTRST2: begin
                busy        <= 1'b0;
                busy_wronly <= 1'b0;
                status      <= ST_RDY;
                st          <= H_IDLE;
            end

            // ================= serving one disk sector =====================
            // dl_raddr was set in H_IDLE; H_SECGO is the table's read clock.
            H_SECGO: st <= H_SECRD;
            H_SECRD: begin
                lba      <= dl_q;
                phase    <= PH_SEC;
                sec_ret <= H_SECDONE;
                st      <= S_SEC;
            end
            H_SECDONE: begin
                sec_ack   <= 1'b1;
                sec_err   <= 1'b0;
                sec_have  <= 1'b1;      // dbuf now holds sec_ci, for a retry
                sec_fetch <= 1'b0;
                phase     <= PH_NONE;
                st        <= H_IDLE;
            end

            // ================= tape ========================================
            // ---- the print viewer: page view_pg of entry view_idx -------
            // Printer files are written into one contiguous run of
            // clusters, so page n is n sectors on from the first: no FAT
            // walk.  (A file copied on from a PC is almost always laid out
            // the same way; one that is not shows the wrong text from its
            // second cluster on.)
            V_W: st <= V_GO;
            // Sizes in 18 bits: a page number is 8, so nothing past 128 KB
            // is reachable anyway, and anything longer reads as that long.
            // The page goes in as sec_in_clust, which clust_lba already adds.
            V_GO: begin
                cur_cluster  <= mc_q;
                sec_in_clust <= view_pg;
                view_last    <= ((ms_q[29:18] != 12'd0) ? 18'h3FFFF : ms_q[17:0]) - 18'd1;
                if (mc_q[31:1] == 31'd0 || ms_q[29:0] == 30'd0) begin
                    view_len   <= 10'd0;
                    view_more  <= 1'b0;
                    view_ready <= !view_pending;
                    st         <= H_IDLE;
                end else
                    st <= V_GO2;
            end
            V_GO2: if ({1'b0, view_pg} > view_last[17:9]) begin
                // past the end of the file
                view_len   <= 10'd0;
                view_more  <= 1'b0;
                view_ready <= !view_pending;
                st         <= H_IDLE;
            end else begin                     // clust_lba follows cur_cluster
                lba     <= clust_lba;
                phase   <= PH_VIEW;
                sec_ret <= V_DONE;
                st      <= S_SEC;
            end
            V_DONE: begin
                view_len   <= ({1'b0, view_pg} == view_last[17:9])
                              ? ({1'b0, view_last[8:0]} + 10'd1) : 10'd512;
                view_more  <= ({1'b0, view_pg} < view_last[17:9]) && (view_pg != 8'd255);
                // another page asked for meanwhile: that one, not this
                view_ready <= !view_pending;
                phase      <= PH_NONE;
                st         <= H_IDLE;
            end

            T_MNTW: st <= T_MNT;
            T_MNT: begin
                tape_first   <= mc_q;
                tape_size    <= {2'b00, ms_q[29:0]};
                tape_scratch <= ms_q[31];
                tape_blank   <= ms_q[30];
                rec_any      <= 1'b0;
                rec_live     <= 1'b0;
                if (ms_q[29:0] == 30'd0 || mc_q < 32'd2) begin
                    err <= E_NOFILE; st <= S_ERROR;
                end else begin
                    tape_mounted <= 1'b1;
                    // A mount from the menu is from the list shown now; the
                    // power-up one is from /TAPES itself, which is also what
                    // is listed then.
                    tape_listed  <= 1'b1;
                    tape_dir     <= tdir_cur;
                    // a mount is the tape put in again, rewound: recording
                    // starts at the top, and nothing wound before it counts
                    rec_pos      <= 32'd0;
                    rec_idx      <= 8'd0;
                    rec_pending  <= 1'b0;
                    rec_follow   <= 1'b0;
                    rec_fill     <= 1'b0;
                    tseek_want   <= 1'b0;
                    tseek_rew    <= 1'b0;
                    // where its recordings end: walked for, on a tape that can
                    // be recorded on; a game's ends where its file does
                    tend_want    <= ms_q[31];
                    tend_q       <= 1'b1;
                    tape_last    <= ms_q[29:8];
                    // Remember it for the next power-up -- but not when this
                    // IS the power-up mount, which would rewrite the card for
                    // nothing every time the machine is switched on.
                    if (!tape_auto) begin
                        mw_pending <= 1'b1;
                        mw_rec     <= 3'd4;
                        mw_file    <= mc_q[27:0];
                        mw_dir     <= tdir_cur;
                    end
                    tape_auto    <= 1'b0;
                    st           <= H_IDLE;
                end
            end


            // ================= renaming from the menu =======================
            // The whole folder is walked before anything is written, because
            // a name already in use may come after the entry being renamed,
            // and two identical 8.3 names in one directory is a damaged card.
            G_WAIT: st <= G_START;          // the catalogue read is registered
            G_START: begin
                gren_clust   <= mc_q;
                gren_size    <= {2'b00, ms_q[29:0]};
                cur_cluster  <= gren_dir;
                sec_in_clust <= 8'd0;
                ren_found    <= 1'b0;
                gren_dup     <= 1'b0;
                // Neither cluster may be nonsense before a directory is walked
                // and a sector written: a category with no folder leaves
                // sub_clust at zero, and walking from cluster 0 could match,
                // and rewrite, an entry nobody asked about.
                if ((mc_q < 32'd2) || (gren_dir < 32'd2)) begin
                    gren_root <= 1'b1;
                    cur_cluster <= root_cluster;
                    st <= (mc_q < 32'd2) ? G_FAT : G_SEC;
                end else st <= G_SEC;
            end
            G_SEC: begin
                lba     <= clust_lba;
                phase   <= PH_REN;
                sec_ret <= G_CHK;
                st      <= S_SEC;
            end
            G_CHK: if (sec_in_clust + 8'd1 == spc) begin
                sec_in_clust <= 8'd0;
                phase        <= PH_FAT;
                lba          <= fat_begin + {25'd0, cur_cluster[31:7]};
                sec_ret      <= G_FAT;
                st           <= S_SEC;
            end else begin
                sec_in_clust <= sec_in_clust + 8'd1;
                st           <= G_SEC;
            end
            G_FAT: if (gren_clust < 32'd2 || next_cluster[27:0] >= 28'hFFFFFF8
                       || next_cluster[27:0] < 28'd2) begin
                phase <= PH_NONE;
                if (ren_found && !gren_dup && gren_clust >= 32'd2) begin
                    ren_nameonly <= 1'b1;
                    phase        <= PH_RMW;
                    wr_meta      <= 1'b1;
                    wmode        <= WM_DIR;
                    w_ret        <= G_DONE;
                    lba          <= mk_dlba;
                    sec_ret      <= H_MKWRITE;
                    st           <= S_SEC;
                end else if (!ren_found && !gren_root && gren_clust >= 32'd2) begin
                    // Not in the category's folder: try the card's root, where
                    // the cartridge list's loose images live.  A duplicate
                    // already seen still counts -- both are one list.
                    gren_root    <= 1'b1;
                    cur_cluster  <= root_cluster;
                    sec_in_clust <= 8'd0;
                    st           <= G_SEC;
                end else begin
                    gren_busy <= 1'b0;
                    ren_err   <= 1'b1;
                    ren_why   <= !ren_found || gren_clust < 32'd2;
                    if (tape_mounted) taper_pending <= 1'b1;
                    st        <= H_IDLE;
                end
            end else begin
                cur_cluster <= {4'd0, next_cluster[27:0]};
                st          <= G_SEC;
            end
            G_DONE: begin
                wr_meta      <= 1'b0;
                wmode        <= WM_CFG;
                ren_nameonly <= 1'b0;
                phase        <= PH_NONE;
                ren_c        <= 3'd0;
                // The catalogue's copy changes with it, so the list redraws
                // with no re-scan.  A renamed BLANKn or CSAVE is somebody's
                // tape now, not a spare to record over.
                dclust     <= gren_clust;
                dsize      <= gren_size;
                meta_scr   <= 1'b0;
                meta_blank <= 1'b0;
                meta_waddr <= gren_idx;
                st         <= G_NAME;
            end
            G_NAME: begin
                meta_we  <= (ren_c == 3'd0);
                nm_we    <= 1'b1;
                nm_waddr <= {1'b0, gren_idx, ren_c};
                nm_wdata <= ren_cur_ch;
                if (ren_c == 3'd7) begin
                    gren_busy <= 1'b0;
                    ren_ok    <= 1'b1;
                    // The write borrowed the tape's window: send the player
                    // back for it.
                    if (tape_mounted) taper_pending <= 1'b1;
                    if (tape_blank && (gren_idx == tape_idx)) tape_blank <= 1'b0;
                    // A drive holding the renamed disk takes the new name too.
                    for (k = 0; k < 4; k = k + 1)
                        if (drv_have[k] && drv_lst[k] && (drv_idx[k] == gren_idx))
                            dn_pending[k] <= 1'b1;
                    st <= H_IDLE;
                end else ren_c <= ren_c + 3'd1;
            end

            // ================= renaming a used blank tape ===================
            R_START: begin
                cur_cluster  <= {4'd0, tape_dir};      // the tape's folder
                sec_in_clust <= 8'd0;
                ren_found    <= 1'b0;
                st           <= R_SEC;
            end
            R_SEC: begin
                lba     <= clust_lba;
                phase   <= PH_REN;
                sec_ret <= R_CHK;
                st      <= S_SEC;
            end
            R_CHK: if (ren_found) begin
                // TAPEnn.CAS, same clusters, same size
                mk_name[0] <= "T"; mk_name[1] <= "A"; mk_name[2] <= "P";
                mk_name[3] <= "E";
                mk_name[4] <= {4'h3, nt_d1}; mk_name[5] <= {4'h3, nt_d0};
                mk_name[6] <= " "; mk_name[7] <= " ";
                mk_name[8] <= "C"; mk_name[9] <= "A"; mk_name[10] <= "S";
                mk_first <= tape_first;
                mk_size  <= tape_size;
                phase    <= PH_RMW;
                wr_meta  <= 1'b1;
                wmode    <= WM_DIR;
                w_ret    <= R_DONE;
                lba      <= mk_dlba;
                sec_ret  <= H_MKWRITE;
                st       <= S_SEC;
            end else if (sec_in_clust + 8'd1 == spc) begin
                sec_in_clust <= 8'd0;
                phase        <= PH_FAT;
                lba          <= fat_begin + {25'd0, cur_cluster[31:7]};
                sec_ret      <= R_FAT;
                st           <= S_SEC;
            end else begin
                sec_in_clust <= sec_in_clust + 8'd1;
                st           <= R_SEC;
            end
            R_FAT: if (next_cluster[27:0] >= 28'hFFFFFF8
                       || next_cluster[27:0] < 28'd2) begin
                // not found: leave the name alone, put the tape back
                ren_busy      <= 1'b0;
                phase         <= PH_NONE;
                st            <= T_BACK;
            end else begin
                cur_cluster <= {4'd0, next_cluster[27:0]};
                st          <= R_SEC;
            end
            // Written.  The menu's copy of the name changes too, the number
            // moves on, and the tape goes back on the deck.  It is still a
            // recordable tape until the next power-up re-reads the card, so
            // another CSAVE now simply records over it from the top.
            R_DONE: begin
                wr_meta <= 1'b0;
                wmode   <= WM_CFG;
                phase   <= PH_NONE;
                ren_c   <= 3'd0;
                tape_blank <= 1'b0;
                // and the catalogue stops calling it a blank, or a second save
                // this session would rename TAPE01 again, to TAPE02
                dclust     <= tape_first;
                dsize      <= tape_size;
                meta_scr   <= 1'b1;
                meta_blank <= 1'b0;
                meta_waddr <= tape_idx;
                st      <= R_NAME;
            end
            // The catalogue copy of the name is only rewritten if this entry
            // really is the tape: a folder change can have taken it off the
            // list, and tape_idx would then name something else.
            R_NAME: begin
                meta_we  <= (ren_c == 3'd0) && tape_listed;
                nm_we    <= tape_listed;
                nm_waddr <= {1'b0, tape_idx, ren_c};
                nm_wdata <= mk_name[ren_c];
                if (ren_c == 3'd7) begin
                    if (nt_d0 == 4'd9) begin
                        nt_d0 <= 4'd0; nt_d1 <= nt_d1 + 4'd1;
                    end else nt_d0 <= nt_d0 + 4'd1;
                    ren_busy      <= 1'b0;
                    st            <= T_BACK;
                end else ren_c <= ren_c + 3'd1;
            end
            // Back on the deck from what is already known about it rather
            // than by catalogue index, which a folder change moves.  Taking it
            // off restarted the player at the top, so it is wound on again to
            // where the recording ended: a rename is not a rewind.
            T_BACK: begin
                tape_mounted <= 1'b1;
                rec_idx      <= 8'd0;
                rec_pending  <= 1'b0;
                rec_any      <= 1'b0;
                rec_live     <= 1'b0;
                tseek_want   <= 1'b1;
                st           <= H_IDLE;
            end

            // Push the folder's first cluster, copy its name out for the
            // title bar, and re-scan.
            H_CDW0: st <= H_CDW;      // the catalogue RAM's read is registered
            H_CDW: begin
                if ((mc_q >= 32'd2) && (cd_depth != 2'd2) && is_dir_v[cd_idx]) begin
                    if (cd_depth == 2'd0) ov_clust[0] <= mc_q[27:0];
                    else                  ov_clust[1] <= mc_q[27:0];
                    fold_cat   <= cd_cat_q;
                    fold_depth <= cd_depth + 2'd1;
                    cpy_src    <= cd_idx;
                    cpy_slot   <= {2'b00, cd_depth[0]};   // the new level - 1
                    cpy_cd     <= 1'b1;
                    cdn_on     <= 1'b1;
                    cdn_c      <= 4'd0;
                    st         <= H_CDN;
                end else begin
                    cd_scan <= 1'b0;          // not a folder: nothing to do
                    st      <= H_IDLE;
                end
            end
            // Eight characters through the borrowed read port, each written
            // a clock after it was addressed: names[1344 + slot*8 + c].  The
            // address is eleven bits with the top one set; ten bits would
            // land on catalogue entries instead (the first build of this did
            // exactly that).
            H_CDN: begin
                cdn_c <= cdn_c + 4'd1;
                if (cdn_c != 4'd0) begin
                    nm_we    <= 1'b1;
                    nm_waddr <= {5'b10101, cpy_slot, cdn_c[2:0] - 3'd1};
                    nm_wdata <= name_q;
                end
                if (cdn_c == 4'd7) cdn_on <= 1'b0;
                if (cdn_c == 4'd8) st <= cpy_cd ? H_CDSCAN : H_IDLE;
            end
            // The power-up scan re-entered, as H_MKRESCAN does, with cd_scan
            // in place of rescan: the catalogue is rebuilt, but the boot ROM is
            // not re-loaded and the tape stays on the deck.
            H_CDSCAN: begin
                cd_scan       <= 1'b1;
                found         <= 8'd0;
                stage         <= 3'd0;
                dir_end       <= 1'b0;
                sub_have      <= 7'd0; rom_pref <= 1'b0;
                au_ready      <= 1'b0;
                dk_found      <= 1'b0;
                big_found     <= 1'b0;
                is_dir_v      <= {MAX_ENTRY{1'b0}};
                rs_seen       <= 1'b0;
                drv_lst       <= 4'd0;
                tape_listed   <= 1'b0;
                tdir_cur      <= 28'd0;
                cfg_slot_have <= 1'b0;
                dsk_slot_have <= 1'b0;
                nd_d1         <= 4'd0;
                nd_d0         <= 4'd0;
                nt_d1         <= 4'd0;
                nt_d0         <= 4'd1;
                prn_slot_have <= 1'b0;
                np_d1         <= 4'd0;
                np_d0         <= 4'd1;
                cur_cluster   <= root_cluster;
                sec_in_clust  <= 8'd0;
                status        <= ST_DIR;
                phase         <= PH_DIR;
                st            <= H_DIRSEC;
            end

            // Skip forward to the 512-byte sector holding tape_want, following
            // the cluster chain, then read the half the player asked for.
            T_SEEK: if ((bytes_done + 32'd512) > tape_want) begin
                lba <= clust_lba;
                if (rec_write) begin
                    w_half  <= tape_want[8];
                    phase   <= PH_WSEC;        // keep the other half
                    sec_ret <= H_SECWCMD;      // then rewrite the sector
                end else begin
                    phase   <= PH_SEC;
                    sec_ret <= T_DONE;
                end
                st      <= S_SEC;
            end else if (sec_in_clust + 8'd1 == spc) begin
                bytes_done   <= bytes_done + 32'd512;
                sec_in_clust <= 8'd0;
                phase        <= PH_FAT;
                lba          <= fat_begin + {25'd0, cur_cluster[31:7]};
                sec_ret      <= T_SEEKFAT;
                st           <= S_SEC;
            end else begin
                bytes_done   <= bytes_done + 32'd512;
                sec_in_clust <= sec_in_clust + 8'd1;
                st           <= T_SEEK;
            end
            T_SEEKFAT: if (next_cluster[27:0] >= 28'hFFFFFF8
                           || next_cluster[27:0] < 28'd2) begin
                // Ran off the end of the file.  For a read that means handing
                // back stale data; for a recording it means the scratch file
                // is full.  Either way rec_write has to be dropped -- it also
                // decides where a disk write reports completion, and leaving
                // it set would hang the drive on its next SAVE.  (F8's walk:
                // the tape is recorded to its end, so the head goes there.)
                tape_ready <= !tend_on;
                rec_write  <= 1'b0;
                if (tend_on) begin
                    tend_on    <= 1'b0;
                    if (!tend_q) rec_pos <= tape_want;
                    tseek_want <= 1'b1;
                end
                st         <= H_IDLE;
            end else begin
                cur_cluster <= {4'd0, next_cluster[27:0]};
                st          <= T_SEEK;
            end
            T_DONE: begin
              if (tend_on && tend_nz) tape_last <= tend_next[29:8];  // recorded to here
              if (tend_on && (tend_nz || !tend_z) && tend_next < tape_size) begin
                // F8: not yet two blank windows running: on to the next, from
                // where the walk is (the same sector's other half, or the next)
                tape_want <= tend_next;
                tend_z    <= !tend_nz;
                tend_nz   <= 1'b0;
                phase     <= PH_NONE;
                st        <= T_SEEK;
            end else begin
                // A window for the player -- or the end of F8's walk: the
                // second of two blank windows (the head there), or the
                // tape's last window (the head past it: the tape is full)
                tape_ready <= !tend_on;
                // (the mount's quiet walk leaves the head where it is, but
                // still winds the player there: its window was overwritten)
                if (tend_on) begin
                    tend_on    <= 1'b0;
                    if (!tend_q)
                        rec_pos <= (tend_nz || !tend_z) ? tend_next
                                 : (tape_want[31:8] == 24'd1) ? 32'd0
                                 : tape_want;
                    tseek_want <= 1'b1;
                end
                phase      <= PH_NONE;
                st         <= H_IDLE;
              end
            end

            // ================= saving COCO2.CFG ============================
            // CMD24 rewrites the file's first sector where it already lies, so
            // neither the FAT nor the directory entry changes and no FAT32
            // writer is needed.  The file must already exist and be at least
            // one sector long -- mkcartsd.sh creates it.
            H_SAVE: begin
                lba <= cluster_begin + ((cfg_clust - 32'd2) * {24'd0, spc});
                st  <= H_SAVE2;
            end
            H_SAVE2: begin
                cmd_idx    <= 6'd24;
                cmd_arg    <= ccs ? lba : {lba[22:0], 9'd0};
                cmd_crc    <= 8'h01;
                extra_want <= 3'd0;
                cmd_byte   <= 3'd0;
                wmode      <= WM_CFG;
                ret        <= W_GAP;
                st         <= S_CMD;
            end
            W_GAP: if (r1 != 8'h00) begin
                err <= E_WRITE; st <= S_ERROR;
            end else if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= W_GAP_W;
            end
            W_GAP_W: if (spi_done) st <= W_TOKEN;
            W_TOKEN: if (!spi_busy) begin
                tx_data <= 8'hFE; tx_start <= 1'b1; st <= W_TOKEN_W;
            end
            W_TOKEN_W: if (spi_done) begin didx <= 9'd0; st <= W_DATA_P; end
            W_DATA: if (!spi_busy) begin
                // the replaced half comes from the CPU's bytes in dbuf, the
                // other straight back out of obuf
                case (wmode)
                WM_DISK: tx_data <= (didx[8] == w_half) ? db_q : ob_q;
                WM_FAT:  tx_data <= ent_in ? ent_byte : rmw_byte;
                WM_DIR:  tx_data <= (de_in && (!ren_nameonly || de_off <= 5'd7))
                                    ? de_byte : rmw_byte;
                WM_FILL: tx_data <= mk_fill;
                WM_PRN:  tx_data <= name_q;
                WM_FSI:  tx_data <= fsi_in ? 8'hFF : rmw_byte;
                // bytes 10-13: the ROM set's folder (0 for /ROMS)
                // bytes 64-127: the mount records, out of their RAM
                default: tx_data <= (didx[8:6] == 3'd1) ? mr_q
                                  : cfg_ch(didx, set_data, {4'd0, rs_std ? 28'd0 : rs_clust});
                endcase
                tx_start  <= 1'b1;
                st        <= W_DATA_W;
            end
            W_DATA_W: if (spi_done) begin
                if (didx == 9'd511) begin crc_cnt <= 2'd0; st <= W_CRC; end
                else begin didx <= didx + 9'd1; st <= W_DATA_P; end
            end
            // dbuf and obuf are read through a register, so the byte for the
            // new didx is not on db_q/ob_q until the clock after it changes.
            // Sending without this cycle shifts the whole sector by one byte,
            // which writes a directory DECB cannot read back.
            W_DATA_P: st <= W_DATA;
            // SPI-mode data CRC is not checked unless CMD59 turned it on, and
            // it never is here, so a dummy is correct as well as cheaper.
            W_CRC: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= W_CRC_W;
            end
            W_CRC_W: if (spi_done) begin
                busy_tries <= 20'd0;
                if (crc_cnt == 2'd1) st <= W_RESP;
                else begin crc_cnt <= crc_cnt + 2'd1; st <= W_CRC; end
            end
            W_RESP: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= W_RESP_W;
            end
            W_RESP_W: if (spi_done) begin
                if (rx_data[4:0] == 5'b00101) begin
                    busy_tries <= 20'd0; st <= W_BUSY;
                end else if (rx_data == 8'hFF && busy_tries != 20'd8) begin
                    // Not there yet: a few cards put a byte of idle ahead of
                    // the data response.  Anything else is a refusal.
                    busy_tries <= busy_tries + 20'd1; st <= W_RESP;
                end else begin
                    err <= E_WRITE; st <= S_ERROR;
                end
            end
            // The card holds MISO low while it programs the block.
            W_BUSY: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= W_BUSY_W;
            end
            W_BUSY_W: if (spi_done) begin
                if (rx_data != 8'h00) st <= W_END;
                else if (busy_tries == 20'hFFFFF) begin
                    err <= E_WRITE; st <= S_ERROR;
                end else begin
                    busy_tries <= busy_tries + 20'd1; st <= W_BUSY;
                end
            end
            W_END: if (!spi_busy) begin
                tx_data <= 8'hFF; tx_start <= 1'b1; st <= W_END_W;
            end
            W_END_W: if (spi_done) begin
                status <= ST_RDY;
                // a disk write has an FDC waiting on it; a settings save does not
                // A disk write has an FDC waiting on it and a settings save has
                // nobody; a creation is a sequence of writes and has to come
                // back to the middle of it.
                st     <= wr_disk ? (rec_write ? T_RECDONE : H_SECWDONE)
                        : (mk_busy || ren_busy || gren_busy || prn_op) ? w_ret
                        :           H_IDLE;
            end

            // ================= creating a file =============================
            // Hunt the FAT for a contiguous run, write the chain into every
            // FAT copy, fill the data, publish the directory entry, then
            // re-scan so the new file is in the menu without a power cycle.
            //
            // That order is deliberate.  The FAT goes first, so a failure part
            // way leaves clusters marked used that nothing points at -- lost
            // clusters, which any chkdsk recovers.  The other order leaves a
            // directory entry pointing at clusters the FAT still calls free,
            // which is the kind of damage that gets written over by the next
            // thing the card is plugged into.
            H_MK: begin
                mk_need <= mk_clusts;
                if (!(mk_cfg ? cfg_slot_have : dsk_slot_have)) begin
                    err <= E_NOSLOT; st <= S_ERROR;
                end else if (mk_clusts == 16'd0 || tot_sec == 32'd0
                             || spc == 8'd0) begin
                    err <= E_FS; st <= S_ERROR;
                end else begin
                    mk_dlba  <= mk_cfg ? cfg_slot_lba : dsk_slot_lba;
                    mk_doff  <= mk_cfg ? cfg_slot_off : dsk_slot_off;
                    fs_clust <= 32'd0;
                    fat_sec  <= 32'd0;
                    fs_run   <= 16'd0;
                    fs_done  <= 1'b0;
                    mk_first <= 32'd0;
                    status   <= ST_MK;
                    st       <= H_MKFSCAN;
                end
            end
            H_MKFSCAN: if (fs_done) begin
                // Borrow clust_lba to bound-check the run, which is why the
                // last cluster goes into cur_cluster here: the multiply by spc
                // already exists for it, and a second one would not be free.
                cur_cluster  <= mk_last;
                sec_in_clust <= 8'd0;
                phase        <= PH_NONE;
                st           <= H_MKCHK;
            end else if (fat_sec >= fat_size) begin
                err <= E_NOROOM; st <= S_ERROR;
            end else begin
                phase   <= PH_FSCAN;
                lba     <= fat_begin + fat_sec;
                sec_ret <= H_MKFSNEXT;
                st      <= S_SEC;
            end
            H_MKFSNEXT: begin
                fat_sec <= fat_sec + 32'd1;
                st      <= H_MKFSCAN;
            end

            // Does the run actually exist?  The FAT is sized with slack and
            // its tail describes clusters past the end of the volume, which
            // read as free -- so a run found there has to be refused.  It can
            // only ever BE there once every real cluster has been passed, so
            // checking the run that was found is as strong as checking every
            // entry, and this is one comparison.
            //
            // clust_lba is combinational from cur_cluster, assigned on the
            // clock just gone, so the state after it is where it has settled.
            H_MKCHK: if ((clust_lba + {24'd0, spc}) > (part_lba + tot_sec)) begin
                err <= E_NOROOM; st <= S_ERROR;
            end else if (prn_op) begin
                // a printer job's run: keep it, write nothing yet
                cur_cluster  <= mk_first;
                sec_in_clust <= 8'd0;
                st           <= P_OPEN2;
            end else begin
                fat_sec   <= mk_first >> 7;
                fat_cbase <= fat_begin;
                fat_copy  <= 8'd0;
                st        <= H_MKFATR;
            end

            // Read the FAT sector whole, so every entry that is not part of
            // this chain goes back exactly as it was.
            // Read the sector, then write it back: wmode and the return
            // address are set HERE, before the read, so the read can return
            // straight into H_MKWRITE and the CMD24 issue exists once.
            H_MKFATR: begin
                phase   <= PH_RMW;
                wr_meta <= 1'b1;
                wmode   <= WM_FAT;
                w_ret   <= H_MKFATN;
                lba     <= fat_cbase + fat_sec;
                sec_ret <= H_MKWRITE;
                st      <= S_SEC;
            end
            H_MKFATN: if (fat_sec < (mk_last >> 7)) begin
                fat_sec <= fat_sec + 32'd1;
                st      <= H_MKFATR;
            end else if (({1'b0, fat_copy} + 9'd1) < {1'b0, nfats}) begin
                // Every FAT copy has to say the same thing.  The second one is
                // not decoration: drivers do read it, and a card whose copies
                // disagree is a card a host may decide to repair.
                fat_copy  <= fat_copy + 8'd1;
                fat_cbase <= fat_cbase + fat_size;
                fat_sec   <= mk_first >> 7;
                st        <= H_MKFATR;
            end else begin
                wr_meta      <= 1'b0;
                cur_cluster  <= mk_first;
                sec_in_clust <= 8'd0;
                // Counted as clusters and sectors-within-a-cluster rather than
                // as one total, because the total is mk_need * spc and this
                // way there is no multiply and no shift.  The run is
                // contiguous, so the sectors are too and mk_lba just counts.
                mk_cl_left   <= mk_need;
                mk_sec_in    <= 8'd0;
                // a print job's data is already there: straight to its entry
                st           <= prn_op ? H_MKDIRR : H_MKFILL;
            end

            // clust_lba is combinational from cur_cluster, which was assigned
            // on the clock just gone, so this state is the clock it settles in.
            H_MKFILL: begin
                mk_lba <= clust_lba;
                st     <= H_MKFILLN;
            end
            H_MKFILLN: if (mk_cl_left == 16'd0) begin
                st <= H_MKDIRR;
            end else begin
                wmode <= WM_FILL;
                w_ret <= H_MKFILLA;
                lba   <= mk_lba;
                st    <= H_MKWRITE;
            end
            H_MKFILLA: begin
                mk_lba <= mk_lba + 32'd1;
                if (mk_sec_in + 8'd1 == spc) begin
                    mk_sec_in  <= 8'd0;
                    mk_cl_left <= mk_cl_left - 16'd1;
                end else begin
                    mk_sec_in <= mk_sec_in + 8'd1;
                end
                st <= H_MKFILLN;
            end

            H_MKDIRR: begin
                phase   <= PH_RMW;
                wr_meta <= 1'b1;
                wmode   <= WM_DIR;
                w_ret   <= H_MKFSIR;
                lba     <= mk_dlba;
                sec_ret <= H_MKWRITE;
                st      <= S_SEC;
            end

            // The one CMD24 a creation issues.  Written out at each of its four
            // call sites it was four copies of the same 32-bit address mux, and
            // on a part at 98% of its CLS that is not a stylistic point.
            H_MKWRITE: begin
                cmd_idx    <= 6'd24;
                cmd_arg    <= ccs ? lba : {lba[22:0], 9'd0};
                cmd_crc    <= 8'h01;
                extra_want <= 3'd0;
                cmd_byte   <= 3'd0;
                ret        <= W_GAP;
                st         <= S_CMD;
            end

            // FSInfo.  Its free-cluster count and next-free hint are stale
            // the moment clusters are taken, and although the specification
            // calls both advisory, fsck.vfat FAILS the volume over it --
            // tools/mkfile_test.py caught exactly that, with every chain and
            // entry otherwise correct -- and a host that mounts the card will
            // decide to repair it.
            //
            // $FFFFFFFF in either field is the specification's own "unknown,
            // recompute it" value, and that is the honest answer: nothing here
            // keeps a running total of free clusters, and decrementing a
            // number that may already have been wrong would only look right.
            //
            // Skipped if the volume does not name a sector inside its own
            // reserved area, which is what a FAT16 volume or a damaged VBR
            // looks like.
            H_MKFSIR: if (fsinfo_sec == 16'd0
                          || {16'd0, fsinfo_sec} >= {16'd0, reserved}) begin
                st <= H_MKRESCAN;
            end else begin
                phase   <= PH_RMW;
                wr_meta <= 1'b1;
                wmode   <= WM_FSI;
                w_ret   <= H_MKRESCAN;
                lba     <= part_lba + {16'd0, fsinfo_sec};
                sec_ret <= H_MKWRITE;
                st      <= S_SEC;
            end

            // The power-up scan, re-entered, so the new file is catalogued
            // without a power cycle.  `rescan` is the only difference: it stops
            // the end of the scan loading the boot ROM a second time.
            //
            // Everything the scan derives is cleared first.  Left alone, a
            // stale index or a stale free-slot address survives into the new
            // catalogue and points at an entry that has moved.
            // A ROM set picked: remember it, save it, then build the machine
            // again from it -- the power-up scan, with its ending (the BASIC
            // loaded, the CPU reset) and not a re-scan's.
            H_RSETW: st <= H_RSET2;
            H_RSET2: begin
                rs_clust     <= rset_stdq ? 28'd0 : mc_q[27:0];
                rs_bad       <= 1'b0;
                rs_busy      <= 1'b1;
                save_pending <= 1'b1;
                rs_rebuild   <= 1'b1;
                st           <= H_IDLE;
            end
            // As at power-up, nothing counts as a BASIC until one is loaded:
            // that holds the CPU, and is what the boot chain's choices assume.
            H_RSCAN: begin
                bas_ok     <= 1'b0;
                rs_new     <= 1'b1;
                rs_walk    <= 1'b0;
                rs_first   <= 1'b0;
                rs_seen    <= 1'b0;
                bas_rank   <= 2'd0;
                ext_found  <= 1'b0;
                ecb_ok     <= 1'b0;
                ecb_sig    <= 2'd0;
                boot_after <= 1'b0;
                busy       <= 1'b1;
                st         <= H_MKRESCAN;
            end
            H_MKRESCAN: begin
                wr_meta       <= 1'b0;
                wmode         <= WM_CFG;
                rescan        <= !rs_new;
                found         <= 8'd0;
                stage         <= 3'd0;
                dir_end       <= 1'b0;
                sub_have      <= 7'd0; rom_pref <= 1'b0;
                au_ready      <= 1'b0;
                dk_found      <= 1'b0;
                big_found     <= 1'b0;
                is_dir_v      <= {MAX_ENTRY{1'b0}};
                rs_seen       <= 1'b0;
                drv_lst       <= 4'd0;
                tape_listed   <= 1'b0;
                tdir_cur      <= 28'd0;
                cfg_slot_have <= 1'b0;
                dsk_slot_have <= 1'b0;
                nd_d1         <= 4'd0;
                nd_d0         <= 4'd0;
                nt_d1         <= 4'd0;
                nt_d0         <= 4'd1;
                prn_slot_have <= 1'b0;
                np_d1         <= 4'd0;
                np_d0         <= 4'd1;
                cur_cluster   <= root_cluster;
                sec_in_clust  <= 8'd0;
                status        <= ST_DIR;
                phase         <= PH_DIR;
                st            <= H_DIRSEC;
            end
            H_MKDONE: if (prn_op) begin
                // A print job closed.  Nothing was held in reset, so there is
                // no mount tail to go through; the tape's window was borrowed
                // by the read-modify-writes and is fetched again.
                rescan   <= 1'b0;
                prn_op   <= 1'b0;
                prn_open <= 1'b0;
                phase    <= PH_NONE;
                if (tape_mounted) taper_pending <= 1'b1;
                st       <= H_IDLE;
            end else begin
                mk_busy <= 1'b0;
                rescan  <= 1'b0;
                mk_stat <= 2'd2;
                phase   <= PH_NONE;
                // The settings file exists now but is still full of the fill
                // byte, so put the live settings in it.
                if (mk_cfg) save_pending <= 1'b1;
                // Out through the mount's tail rather than straight to idle.
                // A creation holds the CoCo in reset for up to a second, so it
                // comes out of reset afterwards -- and DECB's transfer flag at
                // $0982 has to be zero going into the first disk operation
                // after that or the NMI handler never ends its transfer loop.
                // That is the whole reason mounting goes through H_MNTRST, and
                // it applies here for the same reason.  `busy` is still
                // asserted, which is what owns port A of the RAM for the
                // write; H_MNTRST2 releases it.
                st      <= H_MNTRST;
            end

            // ================= the virtual printer =========================
            // The run is found.  clust_lba has settled on its first cluster,
            // and from here the job's sectors are mk_lba counting up.
            // mk_cl_left counts the clusters it has STARTED, which is what
            // the chain written at the close has to cover -- counted, so the
            // close needs no divide by the cluster size.
            P_OPEN2: begin
                mk_lba     <= clust_lba;
                mk_sec_in  <= 8'd0;
                mk_cl_left <= 16'd0;
                prn_secs   <= 9'd0;
                // bytes already waiting are this file's: a job that ran past
                // the end of the last one carries on here
                prn_bytes  <= {10'd0, prn_cnt};
                prn_dirty  <= (prn_cnt != 10'd0);
                prn_open   <= 1'b1;
                prn_op     <= 1'b0;
                phase      <= PH_NONE;
                st         <= H_IDLE;
            end
            // A full sector moves the job on to the next one; a part-sector,
            // written because the job went quiet, stays where it is.
            P_WDONE: begin
                wmode     <= WM_CFG;
                prn_op    <= 1'b0;
                prn_dirty <= 1'b0;
                if (prn_cnt[9]) begin
                    prn_cnt   <= 10'd0;
                    prn_secs  <= prn_secs + 9'd1;
                    mk_lba    <= mk_lba + 32'd1;
                    if (mk_sec_in == 8'd0) mk_cl_left <= mk_cl_left + 16'd1;
                    mk_sec_in <= (mk_sec_in + 8'd1 == spc) ? 8'd0 : mk_sec_in + 8'd1;
                end
                st        <= H_IDLE;
            end

            // ================= error =======================================
            // A failure while serving the drive must still answer the FDC,
            // otherwise DECB spins in its BUSY poll forever.
            // Bring-up failed: try the other socket, from the top (74+
            // clocks at the slow rate, then CMD0).  BRING_MAX attempts in
            // all, alternating 0 1 0 1, and only before a card was up, so a
            // card with no FAT in one slot and none in the other still ends
            // in ST_ERR -- on slot 1, with `err` from J5's last attempt.
            S_ERROR: if (!card_up && (bring_tries != BRING_MAX - 3'd1)) begin
                slot       <= ~slot;
                bring_tries <= bring_tries + 3'd1;
                sd_cs      <= 1'b1;
                fast       <= 1'b0;
                pwr_cnt    <= 8'd0;
                retries    <= 3'd0;
                phase      <= PH_NONE;
                err        <= E_NONE;
                status     <= ST_INIT;
                st         <= S_PWRUP;
            end else if (wr_disk) begin
                wr_disk  <= 1'b0;
                secw_ack <= 1'b1;
                secw_err <= 1'b1;
                st       <= H_IDLE;
            // A creation that cannot proceed is not a broken card -- there is
            // no room, or no directory slot -- so it must not park here with
            // the machine held in reset.  Release everything and say so.
            end else if (ren_busy || gren_busy) begin
                // A rename that fails leaves the entry as it was; carry on.
                if (gren_busy) begin ren_err <= 1'b1; ren_why <= 1'b1; end
                ren_busy <= 1'b0;
                gren_busy    <= 1'b0;
                ren_nameonly <= 1'b0;
                if (tape_mounted) taper_pending <= 1'b1;
                wr_meta  <= 1'b0;
                wmode    <= WM_CFG;
                phase    <= PH_NONE;
                status   <= ST_RDY;
                st       <= H_IDLE;
            // The printer: no room for a job, or a write the card refused.
            // The job is dropped -- nothing of it is in the FAT -- and so is
            // everything sent until the printer goes quiet, so BASIC is
            // never left waiting on BUSY.  The next job tries again.
            end else if (prn_op) begin
                prn_op     <= 1'b0;
                prn_open   <= 1'b0;
                prn_fail   <= 1'b1;
                prn_hold_v <= 1'b0;
                prn_lf     <= 1'b0;
                prn_cnt    <= 10'd0;
                prn_dirty  <= 1'b0;
                wr_meta    <= 1'b0;
                wmode      <= WM_CFG;
                rescan     <= 1'b0;
                phase      <= PH_NONE;
                status     <= ST_RDY;
                st         <= H_IDLE;
            end else if (mk_busy) begin
                mk_busy <= 1'b0;
                mk_stat <= 2'd3;
                wr_meta <= 1'b0;
                wmode   <= WM_CFG;
                rescan  <= 1'b0;
                busy    <= 1'b0;
                phase   <= PH_NONE;
                status  <= ST_RDY;
                st      <= H_IDLE;
            // A sector read that failed has to be ANSWERED, not parked on.
            //
            // `phase == PH_SEC` is the test, not `secr_pending`: H_IDLE clears
            // the pending flag when it dispatches, so by the time the read is
            // with the card there is nothing left for the old test below to
            // see, and the answer was swallowed.  What that cost, in order:
            //
            //   * fdc1793 clears its BUSY flag only on `sec_ack`, so BUSY
            //     stayed set for ever;
            //   * DECB polls BUSY with no timeout of its own, so the machine
            //     froze on the spot -- the screen with it;
            //   * the watchdog could not rescue it either, because it stands
            //     down while a read is outstanding (`rout == 0`);
            //   * S_ERROR never returned to H_IDLE, so every later request --
            //     DECB's own five retries included -- went unserved;
            //   * and **sd_store is not reset by `coco_rst_n`**, so the CoCo's
            //     reset button could not clear any of it.  One slow card read
            //     killed the disk drive until the power was cut.
            //
            // The 340 ms cap above was always meant to "come back as an error
            // DECB can retry"; this is what makes that true.  RECORD NOT FOUND
            // is a message you can read, and DECB retries five times, which is
            // what a card that is merely slow needs.
            // Both halves of the test matter.  `phase == PH_SEC` alone also
            // catches a TAPE read, which uses the same phase and is not what
            // the drive is waiting for; `sec_ret == H_SECDONE` alone survives
            // from a disk read that already finished, so a later directory
            // read failing would fire a drive answer nobody asked for.
            end else if ((phase == PH_SEC) && (sec_ret == H_SECDONE)) begin
                sec_ack   <= 1'b1;
                sec_err   <= 1'b1;
                sec_have  <= 1'b0;      // nothing usable landed in dbuf
                sec_fetch <= 1'b0;
                busy    <= 1'b0;
                phase   <= PH_NONE;
                status  <= ST_RDY;
                st      <= H_IDLE;
            // Everything else that can fail mid-read: a directory scan, the
            // settings read, a ROM or file load, a tape fetch.  These used to
            // PARK here -- no `st` assignment at all -- and since sd_store is
            // not reset by `coco_rst_n`, one stalled read left the card dead
            // for the whole power-on, through any number of CoCo resets.  A
            // transient stall during the power-up scan bricked the session.
            //
            // Going back to H_IDLE costs nothing when the card really is
            // broken -- every later request fails there too, quickly, with
            // `err` still saying why -- and it is the difference between "no
            // BASIC, pick one from the menu and carry on" and a machine that
            // has to be power-cycled.  `status` stays ST_ERR, which is what
            // the video start gate and the menu's ER field read.
            //
            // Anything the FDC is waiting on is answered on the way out: it
            // clears BUSY only on an ack, and DECB polls BUSY with no timeout.
            // Clearing the pending flags also stops the one path that would
            // otherwise spin -- a remap deliberately leaves its request
            // queued, so without this it would retry the failing read for ever.
            end else begin
                status    <= ST_ERR;
                busy      <= 1'b0;
                phase     <= PH_NONE;
                sec_have  <= 1'b0;
                sec_fetch <= 1'b0;
                cd_scan   <= 1'b0;
                if (secr_pending) begin
                    secr_pending <= 1'b0;
                    sec_ack      <= 1'b1;
                    sec_err      <= 1'b1;
                end
                if (secw_pending) begin
                    secw_pending <= 1'b0;
                    secw_ack     <= 1'b1;
                    secw_err     <= 1'b1;
                end
                st <= H_IDLE;
            end

            default: st <= S_ERROR;
            endcase
        end
    end

endmodule

`default_nettype wire
