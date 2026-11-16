// ---------------------------------------------------------------------------
// fdc1793.v -- WD1793 floppy disk controller, enough of one for RS-DOS
//
// Disk Extended Color BASIC talks to a disk controller cartridge through five
// registers.  disk11.rom touches exactly these:
//
//   $FF40  DSKREG   drive select, motor, density, halt enable  (write only)
//   $FF48  command (write) / status (read)
//   $FF49  track register
//   $FF4A  sector register
//   $FF4B  data register
//
// Only the read path is implemented.  Writes report the disk as
// write-protected, which DECB turns into a clean "?WP ERROR" rather than
// silently corrupting an image.
//
// Sector data is fetched on demand rather than held anywhere: a 161 KB disk
// image will not fit in block RAM.  When a Read Sector command arrives this
// asks the storage layer for one 256-byte sector, stays BUSY until it lands,
// and only then raises DRQ.  HALT (halt_req) holds the processor for that one
// wait if $FF40 asks for it, as a real controller would; after that the
// sector is in the buffer and no byte is ever late.
//
// Status bits differ by command type, which is the part most easily got wrong:
//   Type I  (restore/seek/step): BUSY, INDEX, TRACK0, CRC, SEEK ERR, HLD, WP, NOT READY
//   Type II (read/write sector): BUSY, DRQ, LOST DATA, CRC, RNF, TYPE, WP, NOT READY
// ---------------------------------------------------------------------------

`default_nettype none

module fdc1793 (
    input  wire        clk,
    input  wire        rst_n,

    // CPU side
    input  wire        cs,            // $FF40-$FF5F decoded
    input  wire [4:0]  addr,          // low five bits of the address
    input  wire        rnw,
    input  wire [7:0]  din,
    output reg  [7:0]  dout,
    input  wire        e_falling,

    // storage side
    output reg         sec_req,       // pulse: fetch the sector below
    output reg  [7:0]  sec_track,
    output reg  [7:0]  sec_sector,
    output reg  [1:0]  sec_drive,
    input  wire        sec_ack,       // pulse: sector is in the buffer
    input  wire        sec_err,       // with ack: no such sector
    input  wire        media_present,

    // writing a sector back.  A .DSK sector is 256 bytes and an SD sector is
    // 512, so the storage layer has to read-modify-write; all that happens
    // here is collecting the CPU's bytes and asking for them to be stored.
    output reg         secw_req,      // pulse: write the sector below
    input  wire        secw_ack,      // pulse: it is on the card
    input  wire        secw_err,      // with ack: it is not
    output reg         wbuf_we,       // CPU byte into the shared sector buffer
    output reg  [7:0]  wbuf_addr,
    output reg  [7:0]  wbuf_data,

    // sector buffer, filled by the storage layer
    output wire [7:0]  buf_addr,
    input  wire [7:0]  buf_data,

    output wire        irq,           // INTRQ, gated to NMI by the halt-enable bit
    output wire        drq,
    output wire        halt_req,      // hold the 6809 until the next byte is ready
    output wire        nmi_req
);

    // --- registers -----------------------------------------------------------
    reg [7:0] track, sector, data, dskreg;
    reg [7:0] cmd;
    reg       busy, drq_r, intrq, rnf, seek_err, lost;
    reg       type2;                  // last command was a read/write
    reg       writing;                // collecting bytes for a write
    reg       wpend;                  // waiting for the card to store it
    // A write-track (format) in progress.  See the command decode below for
    // why this takes the track image and throws it away.
    reg       formatting;
    reg [7:0] wr_idx;
    reg       sel_dataw_d;
    reg [7:0] rd_idx;                 // byte position within the sector
    reg       reading;
    reg       xfer;                   // a type II transfer is in progress
    reg       wp;                     // report write protect on this command
    reg [21:0] wdog;                  // transfer watchdog, see below
    // Sector reads handed to the card and not yet answered.  DECB gives up on
    // a read after about 1.2 s ($D877, counting down $008A which neither ROM
    // ever writes, so it is 65536 passes) and force-interrupts the controller.
    // The card's answer still arrives afterwards, and taking it at face value
    // is what wedged the drive: it raised DRQ and set `reading` for a command
    // that no longer existed, so the next read command found DRQ already up,
    // ran the transfer loop against the previous sector, and every read from
    // then on was one answer out of step.  Nothing short of a controller reset
    // recovered -- which is exactly why one throwaway DIR plus a reset made
    // the drive work for the rest of the session.
    //
    // So an answer is only believed when it is the newest one outstanding and
    // a transfer is still running.  Anything else is a reply to a command DECB
    // has abandoned, and gets dropped.
    reg [1:0]  rout;
    reg        sel_data_d;             // $FF4B was selected last E cycle
    reg [22:0] idx_cnt;                // index-hole counter, 300 RPM

    assign drq      = drq_r;
    assign irq      = intrq;
    assign buf_addr = rd_idx;

    // RS-DOS's sector transfer is
    //
    //     loop  LDA $FF4B
    //           STA ,X+
    //           STA $FF40     <- re-arms HALT on a real controller
    //           BRA loop      <- no counter; broken out of by NMI alone
    //
    // On real hardware HALT paces that loop, because a floppy delivers a byte
    // every 32 us and the CPU would otherwise outrun it.  Here the whole
    // sector is in a buffer before DRQ rises, so once it is up there is
    // nothing to wait for.  RS-DOS polls DRQ before it enters the loop, which
    // is why this worked for years with HALT not driven at all.
    //
    // NitrOS-9 does not poll.  boot_1773 and rb1773 set $FF40 bit 7 and go
    // straight into LDA $FF4B / STA ,X+, relying on HALT to hold the CPU
    // until the first byte -- which here is the whole SD card read, about a
    // millisecond.  Without HALT they stored 35 bytes of nothing ahead of the
    // sector, read a boot file size of zero, and the NitrOS-9 floppy boot hung
    // at its title (found 2026-09-29).  So HALT is driven for exactly that
    // wait: a read sector in flight, halt enabled, DRQ not yet up.  Every way
    // out of it raises DRQ or INTRQ -- the sector landing, the card's error
    // path, the transfer watchdog below, a force interrupt -- and a CoCo reset
    // clears the lot, so it cannot hold the machine for ever.  Writes never
    // halt: DRQ is up from the command.
    //
    // NMI is not optional: without it that loop never ends.
    //     NMI = halt enable AND INTRQ
    assign halt_req = dskreg[7] && xfer && type2 && !writing && !formatting
                      && !drq_r && !intrq;
    // Type II only.  A real 1793 raises INTRQ when a seek finishes too, but it
    // takes milliseconds to get there; ours completes in the same cycle as the
    // command write, so that interrupt lands inside code which on real
    // hardware still had a whole seek's worth of time in front of it.  DECB
    // waits for a seek by polling BUSY, never by interrupt -- checked against
    // the ROM -- so withholding NMI there costs nothing and removes an
    // interrupt that no real drive could have produced at that moment.
    // A PULSE, not a level.  The 6809 latches NMI on the falling edge of the
    // line, so a level has a trap in it: if any earlier operation leaves INTRQ
    // set -- an abort, or an error DECB never reads the status register after
    // -- then nNMI is already low when the next transfer ends, there is no new
    // edge, and no NMI is ever delivered again.  The loop that transfer sits in
    // has no other exit, so the machine stops until something resets the
    // controller.  Pulsing means every INTRQ produces its own edge whatever
    // came before it.
    //
    // Six E cycles wide: the core samples the line at Q and again at E before
    // acting, so it needs to be low across at least two full cycles.
    reg [3:0] nmi_cnt;
    reg       nmi_src_d;
    wire      nmi_src = dskreg[7] && intrq && type2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            nmi_cnt <= 4'd0; nmi_src_d <= 1'b0;
        end else if (e_falling) begin
            nmi_src_d <= nmi_src;
            if (nmi_src && !nmi_src_d)  nmi_cnt <= 4'd6;
            else if (nmi_cnt != 4'd0)   nmi_cnt <= nmi_cnt - 4'd1;
        end
    end

    assign nmi_req  = (nmi_cnt != 4'd0);

    wire [3:0] ccode = cmd[7:4];
    wire sel_dskreg  = cs && (addr == 5'h00);
    wire sel_cmd     = cs && (addr == 5'h08);
    wire sel_track   = cs && (addr == 5'h09);
    wire sel_sector  = cs && (addr == 5'h0A);
    wire sel_data    = cs && (addr == 5'h0B);

    // Drive select is one-hot in the low bits, with drive 3 up at bit 6.
    wire [1:0] drive = dskreg[0] ? 2'd0 : dskreg[1] ? 2'd1 :
                       dskreg[2] ? 2'd2 : 2'd3;

    // --- status --------------------------------------------------------------
    // WD1793 status, bit 7 down to bit 0:
    //   Type I : NOT READY, WRITE PROT, HEAD LOADED, SEEK ERR, CRC, TRACK0,
    //            INDEX, BUSY
    //   Type II: NOT READY, WRITE PROT, REC TYPE, REC NOT FOUND, CRC,
    //            LOST DATA, DRQ, BUSY
    //
    // Two things have been wrong here in turn.  First the Type I layout had
    // TRACK0 and SEEK ERR each one bit low, so DECB read "track 0" as "index"
    // and never saw the drive reach track zero.
    //
    // Then bit 6 was tied high in both, to make writes fail cleanly.  But on a
    // real 1793 bit 6 is write protect only on a WRITE; on a read it reads
    // back as 0, and in Type I status it follows the drive's WPRT pin -- which
    // for an image you can happily read is clear.  Holding it high meant DIR
    // reported ?WP ERROR on the directory read itself.
    //
    // So `wp` is raised by the write commands only.  A read sees a clean
    // status, and SAVE still gets ?WP ERROR rather than quietly corrupting the
    // image.
    // Bit 1 in Type I status is the index hole: a real drive spins at 300 RPM,
    // so it comes round every 200 ms.  Disk Extended Color BASIC never looks at
    // it -- it polls BUSY and DRQ and nothing else -- but a formatter or an
    // alternative DOS may, and a drive that never shows an index hole looks
    // like one that is not turning.
    wire index = media_present && (idx_cnt < 23'd110_000);   // ~4 ms in 200 ms

    wire [7:0] status_t1 = {~media_present, 1'b0, 1'b1, seek_err,
                            1'b0, (track == 8'd0), index, busy};
    wire [7:0] status_t2 = {~media_present, wp, 1'b0, rnf,
                            1'b0, lost, drq_r, busy};

    always @(*) begin
        case (addr)
            5'h08:   dout = type2 ? status_t2 : status_t1;
            5'h09:   dout = track;
            5'h0A:   dout = sector;
            // Straight out of the buffer at the current index.  Copying the
            // byte into a register first looked tidier but was off by one: the
            // buffer's read port is a clock behind rd_idx, so the register was
            // always reloaded with the byte just handed over rather than the
            // next one, and every byte after the first repeated.
            5'h0B:   dout = reading ? buf_data : data;
            default: dout = 8'hFF;
        endcase
    end

    // --- command handling ----------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            track <= 8'd0; sector <= 8'd1; data <= 8'd0; dskreg <= 8'd0;
            cmd   <= 8'd0; busy <= 1'b0; drq_r <= 1'b0; intrq <= 1'b0;
            rnf   <= 1'b0; seek_err <= 1'b0; lost <= 1'b0; type2 <= 1'b0;
            rd_idx <= 8'd0; reading <= 1'b0; sec_req <= 1'b0;
            xfer <= 1'b0; wp <= 1'b0; wdog <= 22'd0;
            sel_data_d <= 1'b0;
            idx_cnt    <= 23'd0;
            writing <= 1'b0; wr_idx <= 8'd0; sel_dataw_d <= 1'b0;
            formatting <= 1'b0;
            secw_req <= 1'b0; wbuf_we <= 1'b0; wpend <= 1'b0;
            rout <= 2'd0;
        end else begin
            sec_req  <= 1'b0;
            secw_req <= 1'b0;
            wbuf_we  <= 1'b0;

            // Reading the status register clears INTRQ, as on the real part.
            // The datasheet is explicit -- "INTRQ is reset by either reading
            // the Status Register or by loading the Command Register with a
            // new command" -- and only the second half of that used to be
            // implemented.
            //
            // Leaving it latched is not harmless.  RS-DOS's transfer loop
            // writes $FF40 on every pass, and NMI here is
            // dskreg[7] && intrq && type2 edge-detected: with INTRQ still set
            // and type2 still set from the finished read, the next write that
            // raises bit 7 makes that condition rise again and fires a SECOND,
            // spurious NMI.  The handler then redirects the return address of
            // whatever it interrupted.  On real hardware the status read
            // RS-DOS does between operations clears INTRQ long before that.
            //
            // It goes FIRST in the block, before anything that raises INTRQ.
            // It used to be last, which made it win over every `intrq <= 1'b1`
            // in between -- so an interrupt raised in the same E cycle as a
            // status read was thrown away.  DECB polls the status register
            // every 19 us while it waits for DRQ ($D877 BITB ,U), so that
            // collision was not a rare one.  Clearing first is also the right
            // answer on its own terms: the read returned the old status, so a
            // new INTRQ belongs to the cycle after it.
            //
            // The six-E-cycle stretch on nmi_req means a status read landing
            // in the same window as a legitimate INTRQ still delivers it.
            if (e_falling && rnw && sel_cmd) intrq <= 1'b0;

            // --- register writes ---------------------------------------------
            if (e_falling && !rnw) begin
                if (sel_dskreg) dskreg <= din;
                if (sel_track)  track  <= din;
                if (sel_sector) sector <= din;
                if (sel_data)   data   <= din;

                if (sel_cmd) begin
                    cmd   <= din;
                    intrq <= 1'b0;
                    rnf   <= 1'b0;
                    lost  <= 1'b0;
                    wp    <= 1'b0;
                    // A new command supersedes whatever the last one left set
                    // up.  Without this a DRQ left over from an abandoned read
                    // was still up when the next read command was issued, and
                    // DECB went straight into its transfer loop against the
                    // sector before.  The branches below put back whatever
                    // they need.
                    drq_r   <= 1'b0;
                    reading <= 1'b0;
                    case (din[7:4])
                        // Type I -- seeks complete immediately; there is no
                        // mechanism to wait for.
                        4'h0: begin                     // restore
                            track <= 8'd0; type2 <= 1'b0;
                            busy  <= 1'b0; intrq <= 1'b1;
                            seek_err <= 1'b0;
                        end
                        4'h1: begin                     // seek
                            track <= data; type2 <= 1'b0;
                            busy  <= 1'b0; intrq <= 1'b1;
                            seek_err <= 1'b0;
                        end
                        4'h2, 4'h3: begin type2 <= 1'b0; busy <= 1'b0; intrq <= 1'b1; end
                        4'h4, 4'h5: begin               // step in
                            track <= track + 8'd1;
                            type2 <= 1'b0; busy <= 1'b0; intrq <= 1'b1;
                        end
                        4'h6, 4'h7: begin               // step out
                            if (track != 8'd0) track <= track - 8'd1;
                            type2 <= 1'b0; busy <= 1'b0; intrq <= 1'b1;
                        end

                        4'h8, 4'h9: begin               // read sector
                            type2 <= 1'b1;
                            if (media_present) begin
                                busy       <= 1'b1;
                                reading    <= 1'b0;
                                xfer       <= 1'b1;
                                rd_idx     <= 8'd0;
                                sec_track  <= track;
                                sec_sector <= sector;
                                sec_drive  <= drive;
                                sec_req    <= 1'b1;
                            end else begin
                                busy  <= 1'b0;
                                rnf   <= 1'b1;
                                intrq <= 1'b1;
                                xfer  <= 1'b0;
                            end
                        end

                        4'hA, 4'hB: begin               // write sector
                            type2 <= 1'b1;
                            if (media_present) begin
                                busy       <= 1'b1;
                                writing    <= 1'b1;
                                xfer       <= 1'b1;
                                wr_idx     <= 8'd0;
                                sec_track  <= track;
                                sec_sector <= sector;
                                sec_drive  <= drive;
                                // RS-DOS polls status bit 1 before it will
                                // start feeding bytes ($D85A: BITB ,U), so DRQ
                                // has to be up before the loop is entered.
                                drq_r      <= 1'b1;
                            end else begin
                                busy  <= 1'b0;
                                rnf   <= 1'b1;
                                intrq <= 1'b1;
                                xfer  <= 1'b0;
                            end
                        end

                        4'hC: begin                     // read address
                            type2 <= 1'b1;
                            busy  <= 1'b0;
                            rnf   <= 1'b1;
                            intrq <= 1'b1;
                        end

                        4'hD: begin                     // force interrupt
                            busy    <= 1'b0;
                            drq_r   <= 1'b0;
                            reading <= 1'b0;
                            writing <= 1'b0;
                            formatting <= 1'b0;
                            wpend   <= 1'b0;
                            type2   <= 1'b0;
                            xfer    <= 1'b0;
                            intrq   <= 1'b1;
                        end

                        4'hF: begin                     // write track: format
                            // A .DSK holds sector DATA and nothing else -- no
                            // gaps, no address marks, no CRCs -- so a track
                            // image has nothing in it worth storing, and the
                            // right answer is to take the stream and discard
                            // it.  Answering WRITE PROTECT instead, which is
                            // what this used to do, is what stopped DSKINI
                            // before it started.
                            //
                            // What the count has to be was measured, not
                            // guessed: tools/dskini_trace.py runs the real
                            // DECB against the real 6809 and shows the format
                            // loop is unconditional and leaves only by NMI --
                            // with INTRQ withheld it issues ONE write-track on
                            // track 0 and stalls there for ever.  So the
                            // controller chooses when the track ends, and any
                            // count does: 1 and 256 both format all 35 tracks
                            // and come back OK, verify pass included.  256 is
                            // the one used because it makes wr_idx wrap
                            // exactly as it does for a sector write, so this
                            // shares that path instead of adding a counter.
                            //
                            // This does NOT erase anything.  The sectors keep
                            // whatever the image already held, so DSKINI turns
                            // a blank file into a usable blank disk but will
                            // not blank a used one.
                            type2 <= 1'b1;
                            if (media_present) begin
                                busy       <= 1'b1;
                                formatting <= 1'b1;
                                xfer       <= 1'b1;
                                wr_idx     <= 8'd0;
                                drq_r      <= 1'b1;
                            end else begin
                                busy  <= 1'b0;
                                rnf   <= 1'b1;
                                intrq <= 1'b1;
                                xfer  <= 1'b0;
                            end
                        end

                        default: begin                  // read track
                            // Nothing asks for this, and there is no track
                            // image to give it: the file has no gaps or
                            // address marks to read back.
                            type2 <= 1'b1;
                            busy  <= 1'b0;
                            rnf   <= 1'b1;
                            intrq <= 1'b1;
                        end
                    endcase
                end
            end

            // --- sector arrived ----------------------------------------------
            // Only when it is still wanted: `rout` is the number of reads the
            // card owes an answer for, so rout == 1 means this is the newest,
            // and `xfer` means a read command is still running.  See `rout`.
            if (sec_ack) begin
                busy <= 1'b0;
                if (xfer && rout == 2'd1) begin
                    if (sec_err) begin
                        rnf     <= 1'b1;
                        intrq   <= 1'b1;
                        reading <= 1'b0;
                        xfer    <= 1'b0;
                    end else begin
                        reading <= 1'b1;
                        rd_idx  <= 8'd0;
                        drq_r   <= 1'b1;
                    end
                end
            end

            // 300 RPM: one index hole every 200 ms at 27 MHz.
            idx_cnt <= (idx_cnt == 23'd5_400_000) ? 23'd0 : idx_cnt + 23'd1;

            // The 6809 core holds an address across a state boundary for some
            // addressing modes, so a single LDB $FF4B can present $FF4B for
            // more than one E cycle.  Counting cycles rather than accesses
            // would then advance the buffer twice per instruction and hand DECB
            // half a sector.  RS-DOS's transfer loop has three instructions
            // between reads, so the bus always leaves $FF4B in between and an
            // edge is an unambiguous "new access".
            if (e_falling) sel_data_d  <= sel_data && rnw;
            if (e_falling) sel_dataw_d <= sel_data && !rnw;

            // --- CPU pushing bytes into the data register ---------------------
            if (e_falling && !rnw && sel_data && !sel_dataw_d && writing) begin
                wbuf_we   <= 1'b1;
                wbuf_addr <= wr_idx;
                wbuf_data <= din;
                if (wr_idx == 8'hFF) begin
                    // RS-DOS's write loop at $D86A is unconditional --
                    // LDB ,X+ / STB $FF4B / STA $FF40 / BRA -- and leaves only
                    // by NMI, exactly like the read loop.  So INTRQ has to go
                    // up on this byte, not when the card has finished: waiting
                    // for the card let the loop run on for milliseconds,
                    // pushing hundreds of bytes past the end of the buffer and
                    // carrying X with it.
                    //
                    // BUSY stays set until the card really has the sector.
                    // RS-DOS waits on it ($D7D1) before the next command, so
                    // holding it is what stops a following sector overwriting
                    // the buffer while this one is still in flight.
                    writing  <= 1'b0;
                    drq_r    <= 1'b0;
                    xfer     <= 1'b0;
                    intrq    <= 1'b1;
                    secw_req <= 1'b1;
                    wpend    <= 1'b1;
                end else wr_idx <= wr_idx + 8'd1;
            end

            // --- formatting: take the stream and drop it ----------------------
            // Deliberately no secw_req and no wpend: there is nothing to send
            // to the card, so BUSY is released here rather than on an ack that
            // would never come.
            if (e_falling && !rnw && sel_data && !sel_dataw_d && formatting) begin
                if (wr_idx == 8'hFF) begin
                    formatting <= 1'b0;
                    drq_r      <= 1'b0;
                    xfer       <= 1'b0;
                    busy       <= 1'b0;
                    intrq      <= 1'b1;
                end else wr_idx <= wr_idx + 8'd1;
            end

            // --- the write landed ---------------------------------------------
            // The card has it (or could not take it).  INTRQ was raised when
            // the last byte arrived, so all this does is release BUSY.
            if (secw_ack) begin
                wpend <= 1'b0;
                busy  <= 1'b0;
                if (secw_err) rnf <= 1'b1;
            end

            // --- CPU pulling bytes out of the data register -------------------
            if (e_falling && rnw && sel_data && !sel_data_d && reading) begin
                if (rd_idx == 8'hFF) begin
                    // INTRQ on the same cycle as the last byte.  The 6809
                    // finishes the STA ,X+ that follows and takes the NMI at
                    // the next instruction boundary, so the loop cannot come
                    // round to LDA $FF4B again.  The delay this replaces only
                    // made sense while HALT was expected to stop it there.
                    reading <= 1'b0;
                    drq_r   <= 1'b0;
                    intrq   <= 1'b1;
                    xfer    <= 1'b0;
                end else begin
                    rd_idx <= rd_idx + 8'd1;
                end
            end

            // A transfer that never finishes would otherwise leave RS-DOS in
            // a loop with no exit, since it is broken out of by NMI alone.
            // A real 1793 gives up after a few index pulses; this gives up
            // after 150 ms and reports record-not-found, which DECB turns into
            // an error message you can actually read.
            // The card can take tens of milliseconds to program a block, and
            // that is not a stuck transfer -- only a CPU that stops feeding the
            // data register is.  So the watchdog pauses while the write is with
            // the card.
            // A read still with the card is not a stalled CPU either, for the
            // same reason a write being programmed is not: turning a slow
            // first read into RECORD NOT FOUND only hid the real answer, which
            // is that DECB waits four times longer than this and then retries
            // five times.  So the watchdog covers what it was written for -- a
            // CPU that stops feeding or draining the data register -- and
            // nothing else.
            if (xfer && !wpend && rout == 2'd0) begin
                if (wdog == 22'd4_000_000) begin
                    wdog     <= 22'd0;
                    xfer    <= 1'b0;
                    reading <= 1'b0;
                    drq_r   <= 1'b0;
                    rnf     <= 1'b1;
                    intrq   <= 1'b1;
                    writing <= 1'b0;
                end else wdog <= wdog + 22'd1;
            end else wdog <= 22'd0;

            // One place, so a request and an answer landing in the same clock
            // both count.  Saturating: the queue behind sec_req is one deep,
            // so three outstanding cannot happen, and if it ever did, holding
            // at three keeps `rout == 1` meaning "the newest".
            if (sec_req && !sec_ack) begin
                if (rout != 2'd3) rout <= rout + 2'd1;
            end else if (!sec_req && sec_ack) begin
                if (rout != 2'd0) rout <= rout - 2'd1;
            end
        end
    end

endmodule

`default_nettype wire
