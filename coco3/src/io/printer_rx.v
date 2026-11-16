// ---------------------------------------------------------------------------
// printer_rx.v -- what the CoCo sends to its printer, as bytes
//
// A CoCo has no printer port.  Its printer hangs off the serial socket, and
// Color BASIC drives that one bit at a time from software: PIA1 PA1 ($FF20
// bit 1) is the data line, PIA1 PB0 ($FF22 bit 0) the printer's BUSY.  The
// routine at $A2BF, which LLIST and PRINT #-2 both end up in, does for
// every character:
//
//     wait while BUSY                        LDB $FF22 / LSRB / BCS
//     mark, start bit, 8 data bits LSB first, stop
//                                            one STB $FF20 for each, with a
//                                            delay loop between them
//     wait while BUSY
//
// So this counts WRITES rather than timing bits.  Each bit is exactly one
// write to $FF20, whatever the delay between them, which makes it right at
// every baud rate BASIC can be POKEd to (150/151) and at either CPU speed.
//
// $FF20 is also the sound DAC.  BASIC keeps bit 1 high in everything else
// it writes there -- SOUND, PLAY, the cassette's sine table and the
// joystick comparator all OR in 2 -- but a game playing samples need not,
// and its writes could frame as characters.  What tells a real character
// apart is the BUSY poll just before it: a start bit only counts if $FF22
// was read in the last POLL_WIN clocks (19 ms; BASIC's poll comes one bit
// time before the start bit, 1.7 ms at 600 baud).  Nothing but a printer
// routine reads $FF22 in a loop like that.
// ---------------------------------------------------------------------------
`default_nettype none

module printer_rx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       pa_wr,       // the CPU wrote PIA1 data register A
    input  wire       pa1,         // ... and this was bit 1 of it
    input  wire       pb_rd,       // the CPU read PIA1 data register B: BUSY
    output reg  [7:0] byte_out,
    output reg        byte_stb     // one clock: byte_out is a character
);
    reg [18:0] since_poll;         // clocks since the last BUSY poll, saturating
    reg        line;               // the level last written to PA1
    reg [3:0]  n;                  // 0 waiting, 1-8 data bits, 9 the stop bit
    reg [7:0]  sh;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            since_poll <= {19{1'b1}};
            line       <= 1'b1;
            n          <= 4'd0;
            sh         <= 8'd0;
            byte_out   <= 8'd0;
            byte_stb   <= 1'b0;
        end else begin
            byte_stb <= 1'b0;
            if (pb_rd)              since_poll <= 19'd0;
            else if (!(&since_poll)) since_poll <= since_poll + 19'd1;

            if (pa_wr) begin
                line <= pa1;
                if (n == 4'd0) begin
                    // a fall from mark is a start bit, if a poll came first
                    if (line && !pa1 && !(&since_poll)) n <= 4'd1;
                end else if (n == 4'd9) begin
                    // a stop bit that is not a mark was never a character
                    n <= 4'd0;
                    if (pa1) begin
                        byte_out <= sh;
                        byte_stb <= 1'b1;
                    end
                end else begin
                    sh <= {pa1, sh[7:1]};
                    n  <= n + 4'd1;
                end
            end
        end
    end
endmodule

`default_nettype wire
