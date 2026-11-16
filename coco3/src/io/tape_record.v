// ---------------------------------------------------------------------------
// tape_record.v -- decode what CSAVE puts on the cassette output
//
// Colour BASIC does not send a square wave.  It writes a rounded staircase
// through the six-bit DAC every 24 us or so:
//
//   00 82 AA CA EA FA FA EA CA AA 7A 52 32 12 02 02 12 32 52 ...
//
// One full cycle carries one bit, exactly as on the read side, and the two
// tones come out at roughly 2064 Hz and 1094 Hz rather than the nominal 2400
// and 1200 -- close enough that a threshold half way between separates them
// with a wide margin.  Measured from a real CSAVE traced through the ROM:
//
//   bit 1   436 E cycles   13100 clocks at 27 MHz
//   bit 0   823 E cycles   24700 clocks
//
// So the decoder times rising crossings of the DAC midpoint and compares.
//
// Byte framing comes from the stream itself: the tape opens with a run of $55
// leader and then a $3C sync byte, so the bits are shifted continuously until
// $3C appears aligned, and bytes are taken from there.  Any pause longer than
// a bit (TOOLONG) drops the framing again, so each block after a pause lines
// itself up on its own $3C -- tools/tape_gap_test.py.
// ---------------------------------------------------------------------------

`default_nettype none

module tape_record #(
    parameter CLK_HZ = 27_000_000
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [7:0]  dac,          // PIA1 port A as the CPU drives it
    input  wire        motor,        // recording only runs with the motor on
    // The card has not taken the last window yet (sd_store: a full window
    // waiting to be written, or being written).  The leader and $3C made up
    // here wait for it; see "held" below.
    input  wire        hold,

    output reg  [7:0]  byte_out,     // a decoded byte
    output reg         byte_stb,
    output reg         synced,       // a $3C has been seen, framing is good

    // the motor has been quiet long enough that a save is finished, so any
    // part-filled block should be written out
    output reg         idle
);

    // half way between the two tones, in clocks
    localparam [23:0] THRESH  = (CLK_HZ / 900_000) * 24'd600;   // 18000
    // anything longer than this is silence or a glitch, not a bit
    localparam [23:0] TOOLONG = (CLK_HZ / 900_000) * 24'd2000;

    localparam [7:0] MID = 8'h80;

    reg [23:0] period;
    reg        above, above_d;
    reg [7:0]  shifter;
    reg [3:0]  bitcnt;
    wire [7:0] nextsh = {(period < THRESH), shifter[7:1]};
    reg [24:0] quiet;            // clocks since the motor stopped
    // Nothing is written until a $3C has been heard.  Anything the DAC does
    // with the motor on used to go to the card as bytes -- and Personal
    // Finance beeps its LOAD prompt with the motor running, so on a recordable
    // tape a load looked like a save: the tape's reads were blocked for the
    // "recording" and the beep was written over the start of the file.  A
    // beep is one steady tone and can never shift in a $3C.
    //
    // The file still needs leader in front of the sync, so it is written here
    // rather than copied from the air: LEAD_N bytes of $55 before the first
    // $3C of a burst, one before a $3C found again after a pause.
    localparam [6:0] LEAD_N = 7'd96;
    reg [6:0]  lead_out;         // leader bytes still to send
    reg        sync_out;         // then the $3C
    reg        burst;            // a $3C has been heard since the motor came on
    // The leader and $3C go out one a clock -- 97 bytes in 4 us -- into the
    // same 256-byte buffer sd_store writes each window to the card from.  A
    // window that filled part way through them was overwritten by the rest
    // before it reached the card: its first bytes became the next window's
    // leader and a stray $3C, and the load gave ?IO ERROR.  BASIC makes one
    // such burst per save; EDTASM makes one per block, so its saves hit it
    // whenever a block's leader straddled a window.  So the made-up bytes
    // wait while the card is busy (`hold`), which is a few ms -- and a real
    // byte decoded meanwhile, which can only come a whole byte later (3.3 ms
    // at the fastest), is held here and sent straight after the $3C.
    reg [7:0]  held_byte;
    reg        held;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            period <= 24'd0; above <= 1'b0; above_d <= 1'b0;
            shifter <= 8'd0; bitcnt <= 4'd0; synced <= 1'b0;
            byte_out <= 8'd0; byte_stb <= 1'b0;
            quiet <= 25'd0; idle <= 1'b0;
            lead_out <= 7'd0; sync_out <= 1'b0; burst <= 1'b0;
            held_byte <= 8'd0; held <= 1'b0;
        end else begin
            byte_stb <= 1'b0;
            idle     <= 1'b0;

            // One byte a clock: the next data byte is a whole bit period away.
            // Not while the card is still taking the last window.
            if (hold) begin
            end else if (lead_out != 7'd0) begin
                lead_out <= lead_out - 7'd1;
                byte_out <= 8'h55;
                byte_stb <= 1'b1;
            end else if (sync_out) begin
                sync_out <= 1'b0;
                byte_out <= 8'h3C;
                byte_stb <= 1'b1;
            end else if (held) begin
                held     <= 1'b0;
                byte_out <= held_byte;
                byte_stb <= 1'b1;
            end

            // half a second of quiet means the save has finished; CSAVE stops
            // the motor between blocks but only briefly
            if (motor) quiet <= 25'd0;
            else if (quiet != 25'd13_500_000) begin
                quiet <= quiet + 25'd1;
                if (quiet == 25'd13_499_999) idle <= 1'b1;
            end

            if (!motor) begin
                // between blocks the motor stops; keep what has been decoded
                // but start the next burst cleanly rather than joining a
                // half-finished bit onto it
                period  <= 24'd0;
                bitcnt  <= 4'd0;
                synced  <= 1'b0;
                burst   <= 1'b0;
                above_d <= above;
            end else begin
                above   <= (dac >= MID);
                above_d <= above;

                if (period != TOOLONG) period <= period + 24'd1;

                // one full cycle per bit, timed rising edge to rising edge
                if (above && !above_d) begin
                    if (period < TOOLONG) begin
                        // LSB first, so the new bit goes in at the top
                        shifter <= nextsh;

                        // A CAS file is leader, $3C, type, length, data,
                        // checksum.  Writing only what followed the sync once
                        // produced files with no leader, which nothing could
                        // load -- so the leader is now written above, ahead of
                        // the $3C, rather than taken from the bits before it.
                        //
                        // Only hunt for the sync while unsynced.  Shifting
                        // from type $00 into length $0F takes the register
                        // through 80 C0 E0 F0 78 3C -- so hunting on every bit
                        // re-syncs in the middle of a byte and throws the rest
                        // of the block out.  Alignment holds from one block to
                        // the next while they are written back to back; a
                        // pause (below) drops it and the next $3C re-aligns.
                        if (nextsh == 8'h3C && !synced) begin
                            synced   <= 1'b1;
                            bitcnt   <= 4'd0;
                            burst    <= 1'b1;
                            lead_out <= burst ? 7'd1 : LEAD_N;
                            sync_out <= 1'b1;
                        end else if (bitcnt == 4'd7 && !synced) begin
                            bitcnt   <= 4'd0;     // leader or noise: not kept
                        end else if (bitcnt == 4'd7) begin
                            bitcnt   <= 4'd0;
                            // behind leader or a $3C still to go out: after them
                            if (lead_out != 7'd0 || sync_out || held) begin
                                held_byte <= nextsh;
                                held      <= 1'b1;
                            end else begin
                                byte_out <= nextsh;
                                byte_stb <= 1'b1;
                            end
                        end else bitcnt <= bitcnt + 4'd1;
                    end else begin
                        // A pause between blocks.  The edge that would have
                        // closed the last bit is gone, so the framing is one
                        // bit out from here on -- hunt for the next $3C, as
                        // BASIC's own BLKIN does for every block.  CSAVE runs
                        // its blocks back to back, but Personal Finance scans
                        // the keyboard between them for BREAK, which is longer
                        // than TOOLONG: only its first block reached the card.
                        synced <= 1'b0;
                        bitcnt <= 4'd0;
                    end
                    period <= 24'd0;
                end
            end
        end
    end

endmodule

`default_nettype wire
