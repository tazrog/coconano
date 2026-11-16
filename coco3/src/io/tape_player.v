// ---------------------------------------------------------------------------
// tape_player.v -- cassette input for CLOAD / CLOADM / anything using tape
//
// A CoCo reads tape through a comparator that squares the audio into a single
// bit on PIA1 PA0.  Colour BASIC never sees a waveform: it measures the time
// between transitions on that bit.  So the job here is not to reproduce audio,
// it is to reproduce the transition timing.
//
//   bit 1   one cycle of 2400 Hz   417 us
//   bit 0   one cycle of 1200 Hz   833 us
//
// Bytes are eight bits, least significant first, with no start or stop bits.
//
// Two source formats, told apart by sniffing the first four bytes:
//
//   .CAS    the raw byte stream.  The tones are synthesised here, so the
//           timing is exact rather than as-digitised, and a whole program is
//           a few tens of kilobytes.  This is how most CoCo tape software is
//           distributed.
//   .WAV    8-bit mono PCM.  Samples are streamed and thresholded at mid
//           scale.  Roughly a hundred times the data for the same program,
//           and only as good as whoever recorded it, but it is what a real
//           tape digitises to and what CSAVE will produce.
//
// The motor line (PIA1 CA2) gates everything: with the motor off the tape
// stops where it is, exactly as the real thing does, which is what lets
// Colour BASIC find a named file by starting and stopping between blocks.
//
// And it stays there.  Like a cassette, the tape does not rewind by itself:
// a second CLOAD carries on from where the first one stopped, which is what
// lets one tape hold several programs.  It goes back to the start only when
// it is mounted again (picked in the menu, or at power-up) or when sd_store
// seeks it -- to the start on a reset, or to the end of what CSAVE has just
// recorded, which is where a real tape would be.
// ---------------------------------------------------------------------------

`default_nettype none

module tape_player #(
    parameter CLK_HZ = 27_000_000
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        motor,          // PIA1 CA2, high = running
    // The CPU reading / writing PIA1 port A ($FF20), one pclk each.  A run of
    // reads with no write between them is a cassette read loop.
    input  wire        cas_rd,
    input  wire        cas_wr,
    input  wire        mounted,        // a tape file is loaded

    // byte source: 256-byte windows fetched from the card on demand
    output reg         need_data,      // pulse: fill the buffer from `pos`
    output reg  [31:0] pos,            // byte offset into the file
    input  wire        data_ready,     // pulse: the window is in the buffer
    output wire [7:0]  buf_addr,
    input  wire [7:0]  buf_data,
    input  wire [31:0] file_size,

    output reg         cas_in,         // -> PIA1 PA0
    output reg         at_end,
    output reg  [1:0]  fmt,            // 0 = idle, 1 = CAS, 2 = WAV, 3 = bad

    // Where the tape is.  `head_up` is the play position rounded up to a
    // whole 256-byte window, which is where a recording made now would
    // start; `moved` pulses each time a byte of the file plays; `home` says
    // the tape is at its beginning.
    input  wire        seek,           // pulse: wind the tape to seek_pos
    input  wire [31:0] seek_pos,       // a multiple of 256
    output wire [31:0] head_up,
    output reg         moved,
    output wire        home
);

    localparam HALF_1200 = CLK_HZ / 2400;   // 11250
    localparam HALF_2400 = CLK_HZ / 4800;   // 5625

    localparam F_NONE = 2'd0, F_CAS = 2'd1, F_WAV = 2'd2, F_BAD = 2'd3;

    // --- the tape's own 256-byte window --------------------------------------
    // The player cannot read straight out of the shared sector buffer while
    // the card is being read into it, and stopping the tape for the ~1 ms that
    // takes is not an option: at 1200 baud that is longer than a whole bit, so
    // one byte was being mangled at every window boundary.  A real tape has no
    // gaps in it.
    //
    // So the window is copied here first, and the NEXT window is requested
    // immediately afterwards -- the card read then overlaps with nearly two
    // seconds of playback and has finished long before it is needed.  Async
    // read, so this is distributed RAM rather than one of the block RAMs,
    // which are all spoken for.
    reg [7:0] tbuf [0:255];
    reg [7:0] tb_waddr, tb_wdata;
    reg       tb_we;
    reg [7:0] play_idx;
    reg [31:0] play_base;   // first byte of the window in tbuf
    wire [7:0] tb_q = tbuf[play_idx];

    always @(posedge clk) if (tb_we) tbuf[tb_waddr] <= tb_wdata;

    reg [7:0]  copy_idx;
    // Colour BASIC turns the motor on and waits about 510 ms before it looks
    // at the cassette line at all, the way it would wait for a real deck to
    // come up to speed.  A $55 leader byte lasts 5 ms, so half a second is a
    // hundred bytes of tape thrown away -- more leader than most files carry,
    // which ate the namefile block and gave ?IO ERROR with no F <name>.  Blank
    // tape is what covers this on real hardware; this is that blank tape.
    localparam LEAD_BYTES = 9'd256;              // 1.28 s, 2.5x the wait
    reg [8:0]  lead_left;
    // The run-in shares S_CAS with the file, and S_CAS advances play_idx at
    // every byte -- so 256 leader bytes walked play_idx up to 255 and sprang
    // the window wrap mid-run-in, skipping a real window.  This says which of
    // the two is playing so the byte end can be handled accordingly.
    reg        in_lead;
    // A cassette does not stop dead on the last checksum byte -- there is
    // always tape after it.  Stopping the line dead leaves Colour BASIC with
    // nothing to measure if it is still mid-routine, so run out the same
    // leader at the end as at the start.
    reg        tail_done;
    // A real deck takes time to reach speed, and Colour BASIC allows for it:
    // about 510 ms after every motor-on before it samples anything.  It stops
    // the motor between the namefile block and the data blocks, so the run-in
    // has to be given on EVERY start, not just the first -- otherwise those
    // 510 ms eat the leader in front of the next block and the block's $3C is
    // missed.  A block that is never seen is never checksummed, so the load
    // reports success with a whole block missing.
    reg        motor_d;
    // The file byte the motor stopped in, to play again after the run-in.
    // Re-reading it from tbuf is not safe: as the last byte of a window
    // starts, the next window is copied in over tbuf, so a motor that stops
    // in byte 255 came back to byte 255 of the NEXT window.  EDTASM stops
    // the motor after every block, and that one wrong byte lands wherever
    // the block happened to end -- so it is kept here instead (now_byte),
    // and `replay` says the next file byte is it rather than tbuf's.
    reg [7:0]  now_byte;
    reg        replay;
    // A real deck does not move until PLAY is pressed, and programs rely on
    // it.  Personal Finance turns the motor on, shows its prompt and waits for
    // ENTER with the motor still running, and only then reads the tape.  A
    // tape that ran from motor-on played the start of the file into that
    // wait; BLKIN then picked up at whatever block came next, reported
    // nothing, and left the wrong data in memory.  So the run-in is held,
    // playing leader, until the CPU is actually sampling the cassette line:
    // LISTEN_READS reads of $FF20 with no write between them.  The prompt's
    // beep reads $FF20 too, but writes it back every time.
    localparam [5:0] LISTEN_READS = 6'd32;
    localparam [8:0] LISTEN_LEAD  = 9'd128;  // run-in left once it is listening
    reg [5:0]  rd_run;
    reg        listening;
    reg        have;
    reg        copy_run, copy_done, copy_ph;
    assign buf_addr = copy_idx;

    // --- WAV header ----------------------------------------------------------
    reg [15:0] wav_rate_div;
    reg [15:0] hdr_shift;

    // --- bit engine ----------------------------------------------------------
    reg [7:0]  cur_byte;
    reg [2:0]  bit_no;
    reg [15:0] tick;
    reg        phase;

    localparam S_IDLE=0, S_FILL=1, S_FILLW=2, S_COPY=3, S_COPY2=4,
               S_SNIFF=5, S_PLAY=6, S_CAS=7, S_WAV=8, S_END=9,
               S_SNIFF1=10, S_SNIFF2=11;
    reg [3:0] st;

    // A 1 bit is 2400 Hz and a 0 bit is 1200 Hz.  This was the wrong way round
    // and it is not a subtle failure: Colour BASIC decodes every byte as its
    // bit-complement, so a block header looks like a filename, a filename looks
    // like noise, and the checksum never matches.  Confirmed by running both
    // mappings through the testbench against a real .CAS -- one stops halfway
    // with ?IO ERROR, the other plays the whole file clean.
    wire [15:0] half   = cur_byte[0] ? HALF_2400[15:0] : HALF_1200[15:0];
    // `pos` is the offset being FETCHED, which runs a whole window ahead of
    // what is being played -- so testing it against the file size stopped the
    // tape 256 bytes early and cut the last block in half.  Colour BASIC then
    // waits for a remainder that never arrives, which looks like a freeze with
    // the cursor stopped mid-blink.
    wire        at_eof = (play_base + {24'd0, play_idx}) >= file_size;

    // play_base is always a whole window, so the position is its top 24 bits
    // and play_idx; a WAV's first 44 bytes are its header, not tape.
    assign head_up = {play_base[31:8] + {23'd0, (play_idx != 8'd0)}, 8'd0};
    assign home    = (play_base == 32'd0) && !at_end
                  && ((play_idx == 8'd0) || ((fmt == F_WAV) && (play_idx == 8'd44)));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; need_data <= 1'b0; pos <= 32'd0;
            copy_idx <= 8'd0; play_idx <= 8'd0; have <= 1'b0;
            cas_in <= 1'b0; at_end <= 1'b0; fmt <= F_NONE;
            tick <= 16'd0; phase <= 1'b0; bit_no <= 3'd0;
            wav_rate_div <= 16'd612; tb_we <= 1'b0;
            play_base <= 32'd0; lead_left <= 9'd0;
            in_lead <= 1'b0; tail_done <= 1'b0; motor_d <= 1'b0;
            now_byte <= 8'd0; replay <= 1'b0;
            rd_run <= 6'd0; listening <= 1'b0; moved <= 1'b0;
            copy_run <= 1'b0; copy_done <= 1'b0; copy_ph <= 1'b0;
        end else begin
            need_data <= 1'b0;
            tb_we     <= 1'b0;
            moved     <= 1'b0;

            if (data_ready) have <= 1'b1;

            // motor coming back on part way through: run the leader out again
            // before carrying on with the byte we were on
            motor_d <= motor;
            if (cas_wr) rd_run <= 6'd0;
            else if (cas_rd && !listening) begin
                if (rd_run == LISTEN_READS - 6'd1) begin
                    listening <= 1'b1;
                    if (lead_left > LISTEN_LEAD) lead_left <= LISTEN_LEAD;
                end else rd_run <= rd_run + 6'd1;
            end
            if (motor && !motor_d && st != S_IDLE && fmt != F_WAV) begin
                lead_left <= LEAD_BYTES;
                listening <= 1'b0;
                rd_run    <= 6'd0;
                st        <= S_PLAY;
                // stopped in a file byte (or in a run-in that was itself
                // waiting to replay one): play that byte again from now_byte
                if (!in_lead) replay <= 1'b1;
            end

            // The window copy runs on its own, alongside whatever the bit
            // engine is doing, so it never has to stop the tape.  Two clocks
            // per byte: the shared sector buffer has a registered read port.
            if (copy_run) begin
                if (!copy_ph) copy_ph <= 1'b1;
                else begin
                    copy_ph  <= 1'b0;
                    tb_we    <= 1'b1;
                    tb_waddr <= copy_idx;
                    tb_wdata <= buf_data;
                    if (copy_idx == 8'hFF) begin
                        copy_run   <= 1'b0;
                        copy_done  <= 1'b1;
                    end else copy_idx <= copy_idx + 8'd1;
                end
            end

            case (st)
            S_IDLE: if (mounted) begin
                pos <= 32'd0; play_base <= 32'd0;
                have <= 1'b0; at_end <= 1'b0;
                fmt <= F_NONE;
                st  <= S_FILL;
            end

            S_FILL: begin
                replay    <= 1'b0;
                lead_left <= LEAD_BYTES;
                listening <= 1'b0;
                rd_run    <= 6'd0;
                in_lead   <= 1'b0;
                tail_done <= 1'b0;
                have      <= 1'b0;
                copy_done <= 1'b0;
                need_data <= 1'b1;
                st        <= S_FILLW;
            end

            // Only the very first window comes through here, and it has to
            // wait for the card.  Copying before the card has answered plays
            // 256 bytes of whatever the shared buffer still held from mounting;
            // if a $3C turns up in that junk Colour BASIC reads it as a block
            // header and swallows the real leader and namefile block behind it,
            // then hunts to the end of the tape and hangs.  That is a freeze
            // rather than an error, and it depends on what was last read at
            // mount time, so it comes and goes.
            //
            // The wrap is the one place that must never wait -- waiting there
            // is what wedged the tape at the third window.
            S_FILLW: if (copy_done) begin
                copy_done <= 1'b0;
                play_base <= pos;
                pos       <= pos + 32'd256;
                have      <= 1'b0;
                need_data <= 1'b1;
                play_idx  <= 8'd0;
                st        <= (fmt == F_NONE) ? S_SNIFF : S_PLAY;
            end else if (have && !copy_run) begin
                copy_idx <= 8'd0;
                copy_ph  <= 1'b0;
                copy_run <= 1'b1;
            end

            // "RIFF" means a WAV; anything else is a raw CAS byte stream.
            //
            // Read through tb_q, the window's one read port, a byte a clock.
            // Indexing tbuf[0], [24] and [25] directly gave the buffer three
            // more read ports, which is not a RAM any more: it was built as
            // 2048 flip-flops and a 256-way mux, over a thousand CLS.
            // play_idx is 0 on the way in (S_FILLW).
            S_SNIFF: begin
                fmt      <= (tb_q == "R") ? F_WAV : F_CAS;
                play_idx <= 8'd24;
                st       <= S_SNIFF1;
            end
            S_SNIFF1: begin
                hdr_shift[7:0] <= tb_q;
                play_idx       <= 8'd25;
                st             <= S_SNIFF2;
            end
            S_SNIFF2: begin
                hdr_shift[15:8] <= tb_q;
                play_idx <= (fmt == F_WAV) ? 8'd44 : 8'd0;   // PCM header length
                st       <= S_PLAY;
            end

            S_PLAY: begin
                if (fmt == F_WAV)
                    wav_rate_div <=
                        (hdr_shift == 16'd8000)  ? 16'd3375 :
                        (hdr_shift == 16'd11025) ? 16'd2449 :
                        (hdr_shift == 16'd22050) ? 16'd1224 :
                        (hdr_shift == 16'd44100) ? 16'd612  :
                        (hdr_shift == 16'd48000) ? 16'd562  : 16'd612;
                // play the run-in first, and only then the file
                if (lead_left != 9'd0 && fmt != F_WAV) begin
                    cur_byte  <= 8'h55;
                    in_lead   <= 1'b1;
                    // held at full until the CPU is listening
                    if (listening) lead_left <= lead_left - 9'd1;
                    bit_no    <= 3'd0;
                    tick      <= 16'd0;
                    phase     <= 1'b0;
                    cas_in    <= 1'b1;
                    st        <= S_CAS;
                end
                else if (at_eof) begin
                    // run out trailing leader once, then stop
                    if (!tail_done) begin
                        tail_done <= 1'b1;
                        lead_left <= LEAD_BYTES;
                    end else st <= S_END;
                end
                else if (fmt == F_WAV) st <= S_WAV;
                else begin
                    cur_byte <= replay ? now_byte : tb_q;
                    if (!replay) now_byte <= tb_q;
                    replay   <= 1'b0;
                    in_lead  <= 1'b0;
                    bit_no   <= 3'd0;
                    tick     <= 16'd0;
                    phase    <= 1'b0;
                    cas_in   <= 1'b1;
                    st       <= S_CAS;
                    // Once the last byte of the window is in cur_byte, nothing
                    // else in the window is needed -- so the next one can be
                    // copied in over the top of it while this byte plays.  A
                    // whole byte is 417 us at the fastest; the copy is 19 us.
                    //
                    // Doing it between windows instead, as this used to, put a
                    // 19 us stall in the middle of the bit stream every 256
                    // bytes.  That is survivable in the leader and fatal
                    // inside a data block, which is why it took until the
                    // second boundary to show up.
                    if (play_idx == 8'hFF && have && !copy_run) begin
                        copy_idx  <= 8'd0;
                        copy_ph   <= 1'b0;
                        copy_run  <= 1'b1;
                        copy_done <= 1'b0;
                    end
                end
            end

            // --- CAS: one byte becomes eight tone cycles ---------------------
            // with the motor off the tape simply stands where it is
            S_CAS: if (!motor) begin
            end else if (tick + 16'd1 >= half) begin
                tick <= 16'd0;
                if (!phase) begin
                    phase  <= 1'b1;
                    cas_in <= 1'b0;
                end else begin
                    phase  <= 1'b0;
                    cas_in <= 1'b1;
                    cur_byte <= {1'b0, cur_byte[7:1]};   // LSB first
                    if (bit_no == 3'd7) begin
                        moved <= !in_lead;
                        // run-in bytes are not part of the window
                        if (in_lead) st <= S_PLAY;
                        else if (play_idx == 8'hFF) begin
                            // Always advance.  Waiting here for the next window
                            // to be confirmed ready is what wedged the tape at
                            // the third window: one fetch that never reports in
                            // stops the tape dead, where carrying on merely
                            // repeats 256 bytes.
                            copy_done <= 1'b0;
                            play_base <= pos;      // the window now in tbuf
                                    pos       <= pos + 32'd256;
                            have      <= 1'b0;
                            need_data <= 1'b1;
                            play_idx  <= 8'd0;
                            st        <= S_PLAY;
                        end else begin
                            play_idx <= play_idx + 8'd1;
                            st       <= S_PLAY;
                        end
                    end else bit_no <= bit_no + 3'd1;
                end
            end else tick <= tick + 16'd1;

            // --- WAV: stream samples and square them up ----------------------
            S_WAV: if (!motor) begin
            end else if (tick >= wav_rate_div) begin
                tick   <= 16'd0;
                moved  <= 1'b1;
                cas_in <= (tb_q >= 8'd128);      // 8-bit PCM, silence at 128
                if (play_idx == 8'hFF) begin
                    copy_done <= 1'b0;
                    play_base <= pos;
                    pos       <= pos + 32'd256;
                    have      <= 1'b0;
                    need_data <= 1'b1;
                    play_idx  <= 8'd0;
                    st        <= S_PLAY;
                end else begin
                    play_idx <= play_idx + 8'd1;
                    st       <= S_PLAY;
                end
            end else tick <= tick + 16'd1;

            // the end of the tape, until it is wound back
            S_END: begin
                at_end <= 1'b1;
                cas_in <= 1'b0;
            end

            default: st <= S_IDLE;
            endcase

            // Winding: to the start is a fresh mount, sniff and all; anywhere
            // else is the window there, fetched as the first one is.  A copy
            // still running belongs to the old place, so it is stopped.
            if (seek && mounted) begin
                replay    <= 1'b0;
                play_base <= seek_pos;
                play_idx  <= 8'd0;
                pos       <= seek_pos;
                at_end    <= 1'b0;
                copy_run  <= 1'b0;
                copy_done <= 1'b0;
                if (seek_pos == 32'd0) st <= S_IDLE;
                else begin
                    if (fmt == F_NONE) fmt <= F_CAS;    // only CAS is recorded
                    st <= S_FILL;
                end
            end

            if (!mounted && st != S_IDLE) st <= S_IDLE;
        end
    end

endmodule

`default_nettype wire
