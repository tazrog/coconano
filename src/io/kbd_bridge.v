// ---------------------------------------------------------------------------
// kbd_bridge.v -- keyboard state received over a serial link
//
// A Raspberry Pi Zero (or any host that can read a USB keyboard) sends which
// keys are currently held; this reconstructs the CoCo's 7x8 matrix from that
// and presents it to the PIA exactly as a real keyboard would.
//
// Doing it this way rather than having the host pretend to be the switch
// matrix electrically means the host has no real-time requirement at all.  The
// CoCo steps through all eight columns in about 15 us, which Linux cannot
// reliably respond to; here the FPGA holds the matrix and answers instantly,
// and the host just refreshes the state every few milliseconds.
//
// Frame: a sync byte, seven bytes of matrix (bit n = matrix position n, the
// same row*8+column numbering the keyboard uses), one byte of menu keys, then
// an XOR checksum of those eight.  A frame with a bad checksum is dropped
// rather than applied, so a glitch on the wire cannot jam a key on.
//
// Two sync bytes, because the keyboard layout is a setting:
//
//   0xA5   natural CoCo layout -- each key does what the CoCo key in that
//          position does, so SHIFT-2 is a quote mark
//   0xA6   modern PC layout    -- the host works out which CoCo keystrokes
//          produce the symbol printed on the PC key, so SHIFT-2 is @
//
// and a third for a USB gamepad, which shares the link because it is the same
// host reading the same USB stack:
//
//   0xA7   four 6-bit joystick axes, two fire buttons, and a present flag
//
// The host sends both every refresh and the FPGA picks.  Splitting them into
// separate frames rather than widening one keeps a bridge that only knows
// about 0xA5 working: `mod_ok` never comes up, and the selector falls back to
// the natural matrix on its own.
//
// The menu byte is separate because F12 has no place in the CoCo matrix, and
// because Escape has to mean two different things depending on whether the
// menu is open -- a decision made upstream of here.
// ---------------------------------------------------------------------------

`default_nettype none

module kbd_bridge #(
    parameter CLK_HZ = 27_000_000,
    parameter BAUD   = 115_200
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rx,              // idle high
    input  wire        use_modern,      // settings: 0 = CoCo natural, 1 = PC
    output wire [55:0] matrix,          // bit set = key held
    output reg  [7:0]  menu_keys,       // F12, Up, Down, Enter, Esc, Left, Right
    // F9 mute, F10 volume down, F11 volume up.  Their own frame rather than
    // the last bit of `menu_keys`, which is one bit and these are three, and
    // because a new frame type is what keeps an un-updated cocokbd.py working:
    // the 0xA8 frames simply never arrive and the volume stays where it is.
    output reg  [7:0]  extra_keys,      // bit 0 = F9, 1 = F10, 2 = F11
    // The CoCo 3's own keys, byte 1 of the same frame: bit 0 ALT, 1 CTRL,
    // 2 F1, 3 F2, and 4 F5 / 5 F6, the folder shortcuts that stand in for F1
    // and F2.  A bridge built before them sends zero there.
    output reg  [7:0]  coco3_keys,
    output reg         link_ok,         // a good frame arrived recently
    output reg         mod_ok,          // the host is sending modern frames too

    // One matrix POSITION per key press, for the menu's rename editor.  The
    // matrix is wired "@" then A to Z in order, so position 1-26 is a letter
    // and 32-41 a digit with no lookup table -- which is why the editor carries
    // positions rather than characters.
    //
    // Row 3 is X(24) Y(25) Z(26) UP(27) DOWN(28) LEFT(29) RIGHT(30) SPACE(31).
    // 29 is the CoCo's left arrow, where a PC's Backspace and Left both arrive
    // and how a CoCo deletes a character; 49 is CLEAR (a PC's Home).  Both
    // delete.  30, RIGHT, is deliberately not passed: it opens the editor.
    output reg  [5:0]  key_pos,
    output reg         key_pos_stb,

    // USB gamepad relayed by the same host
    output reg  [5:0]  pad_ax0, pad_ax1, pad_ax2, pad_ax3,
    output reg         pad_btn_right, pad_btn_left,
    // A CoCo 3 stick has two buttons.  From a bridge that sends them (pad2_ok),
    // button 1 is any pad button but the second, and button 2 the second.
    output reg         pad_b1_right, pad_b1_left, pad_b2_right, pad_b2_left,
    output reg         pad2_ok,
    output reg         pad_ok
);

    localparam DIV = CLK_HZ / BAUD;     // 234 at 27 MHz / 115200

    // --- receiver -----------------------------------------------------------
    reg  [1:0]  sync;
    always @(posedge clk) sync <= {sync[0], rx};
    wire rxd = sync[1];

    reg [15:0] baud_cnt;
    reg [3:0]  bitno;
    reg [7:0]  shifter;
    reg        busy;
    reg        byte_stb;
    reg [7:0]  byte_out;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; byte_stb <= 1'b0; baud_cnt <= 16'd0; bitno <= 4'd0;
        end else begin
            byte_stb <= 1'b0;
            if (!busy) begin
                // start bit: sample at mid-bit to reject noise
                if (!rxd) begin
                    busy     <= 1'b1;
                    baud_cnt <= DIV[15:0] >> 1;
                    bitno    <= 4'd0;
                end
            end else if (baud_cnt != 16'd0) begin
                baud_cnt <= baud_cnt - 16'd1;
            end else begin
                baud_cnt <= DIV[15:0];
                if (bitno == 4'd0) begin
                    if (rxd) busy <= 1'b0;     // false start, give up
                    bitno <= 4'd1;
                end else if (bitno <= 4'd8) begin
                    shifter <= {rxd, shifter[7:1]};
                    bitno   <= bitno + 4'd1;
                end else begin
                    busy     <= 1'b0;
                    byte_stb <= 1'b1;
                    byte_out <= shifter;
                end
            end
        end
    end

    // --- frame assembly ------------------------------------------------------
    reg [3:0]  idx;
    reg [1:0]  ftype;                  // 0 = natural, 1 = modern, 2 = gamepad
    reg [63:0] buf_frame;
    reg [7:0]  csum;
    reg [23:0] watchdog;
    reg [23:0] mod_watchdog;
    reg [23:0] pad_watchdog;
    reg [23:0] extra_watchdog;
    reg [55:0] mat_nat, mat_mod;

    // Falling back rather than going dead is what keeps an un-updated bridge
    // usable: with no modern frames arriving the setting simply has no effect.
    assign matrix = (use_modern && mod_ok) ? mat_mod : mat_nat;

    // --- key presses, for the editor ----------------------------------------
    // Edges of the matrix the PIA would be shown, so it follows the layout
    // setting; a letter is in the same place either way.
    reg  [55:0] mat_d;
    wire [55:0] mat_press = matrix & ~mat_d;

    reg  [5:0] kp;
    reg        kps;
    // A counter, not an `integer`, so no part-select of an integer is needed.
    reg  [6:0] i;
    always @(*) begin
        kp  = 6'd0;
        kps = 1'b0;
        // Highest wins: two keys in one frame is a fast typist, and the other
        // arrives on the next frame.
        for (i = 7'd0; i < 7'd56; i = i + 7'd1)
            if (((i >= 7'd1  && i <= 7'd26)         // A-Z
              || (i >= 7'd32 && i <= 7'd41)         // 0-9
              || (i == 7'd29) || (i == 7'd49))      // left arrow, CLEAR
                && mat_press[i[5:0]]) begin
                kp  = i[5:0];
                kps = 1'b1;
            end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mat_d       <= 56'd0;
            key_pos     <= 6'd0;
            key_pos_stb <= 1'b0;
        end else begin
            mat_d       <= matrix;
            key_pos     <= kp;
            key_pos_stb <= kps;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            idx          <= 4'd0;
            mat_nat      <= 56'd0;
            mat_mod      <= 56'd0;
            menu_keys    <= 8'd0;
            extra_keys   <= 8'd0;
            coco3_keys   <= 8'd0;
            link_ok      <= 1'b0;
            mod_ok       <= 1'b0;
            watchdog     <= 24'd0;
            mod_watchdog <= 24'd0;
            pad_watchdog <= 24'd0;
            extra_watchdog <= 24'd0;
            pad_ok       <= 1'b0;
            pad_ax0 <= 6'd32; pad_ax1 <= 6'd32;
            pad_ax2 <= 6'd32; pad_ax3 <= 6'd32;
            pad_btn_right <= 1'b0; pad_btn_left <= 1'b0;
            pad_b1_right <= 1'b0; pad_b1_left <= 1'b0;
            pad_b2_right <= 1'b0; pad_b2_left <= 1'b0; pad2_ok <= 1'b0;
        end else begin
            // if the host goes quiet for ~0.5 s, release every key rather than
            // leaving one stuck down
            if (watchdog != 24'd0) watchdog <= watchdog - 24'd1;
            else begin
                mat_nat   <= 56'd0;
                mat_mod   <= 56'd0;
                menu_keys <= 8'd0;
                link_ok   <= 1'b0;
            end

            if (mod_watchdog != 24'd0) mod_watchdog <= mod_watchdog - 24'd1;
            else                       mod_ok <= 1'b0;

            // These are edge-detected upstream, so a stuck bit would be worth
            // exactly one spurious press -- but release them anyway.
            if (extra_watchdog != 24'd0) extra_watchdog <= extra_watchdog - 24'd1;
            else begin
                extra_keys <= 8'd0;
                coco3_keys <= 8'd0;
            end

            // A gamepad unplugged mid-game must centre, not stick at full
            // deflection.
            if (pad_watchdog != 24'd0) pad_watchdog <= pad_watchdog - 24'd1;
            else begin
                pad_ok  <= 1'b0;
                pad_ax0 <= 6'd32; pad_ax1 <= 6'd32;
                pad_ax2 <= 6'd32; pad_ax3 <= 6'd32;
                pad_btn_right <= 1'b0; pad_btn_left <= 1'b0;
            pad_b1_right <= 1'b0; pad_b1_left <= 1'b0;
            pad_b2_right <= 1'b0; pad_b2_left <= 1'b0; pad2_ok <= 1'b0;
            end

            if (byte_stb) begin
                if (idx == 4'd0) begin
                    if (byte_out == 8'hA5 || byte_out == 8'hA6
                                          || byte_out == 8'hA7
                                          || byte_out == 8'hA8) begin
                        idx   <= 4'd1;
                        csum  <= 8'd0;
                        // Compared, not bit-tested.  An earlier version used
                        // byte_out[0], which selects the natural and modern
                        // frames the wrong way round -- 0xA5 is the odd one --
                        // and left mat_nat, menu_keys and link_ok at reset.
                        ftype <= (byte_out == 8'hA8) ? 2'd3 :
                                 (byte_out == 8'hA7) ? 2'd2 :
                                 (byte_out == 8'hA6) ? 2'd1 : 2'd0;
                    end
                end else if (idx <= 4'd8) begin
                    buf_frame <= {byte_out, buf_frame[63:8]};
                    csum      <= csum ^ byte_out;
                    idx       <= idx + 4'd1;
                end else begin
                    if (byte_out == csum) begin
                        if (ftype == 2'd3) begin
                            extra_keys     <= buf_frame[7:0];
                            coco3_keys     <= buf_frame[15:8];
                            extra_watchdog <= 24'd13_500_000;
                        end else if (ftype == 2'd2) begin
                            // axes are 6 bit, 0..63, centre 32
                            pad_ax0 <= buf_frame[5:0];
                            pad_ax1 <= buf_frame[13:8];
                            pad_ax2 <= buf_frame[21:16];
                            pad_ax3 <= buf_frame[29:24];
                            pad_btn_right <= buf_frame[32];
                            pad_btn_left  <= buf_frame[33];
                            pad_b2_right  <= buf_frame[34];
                            pad_b2_left   <= buf_frame[35];
                            pad_b1_right  <= buf_frame[36];
                            pad_b1_left   <= buf_frame[37];
                            pad2_ok       <= buf_frame[48];
                            pad_ok        <= buf_frame[40];
                            pad_watchdog  <= 24'd13_500_000;
                        end else if (ftype == 2'd1) begin
                            mat_mod      <= buf_frame[55:0];
                            mod_ok       <= 1'b1;
                            mod_watchdog <= 24'd13_500_000;
                        end else begin
                            mat_nat   <= buf_frame[55:0];
                            menu_keys <= buf_frame[63:56];
                            link_ok   <= 1'b1;
                            watchdog  <= 24'd13_500_000;   // 0.5 s at 27 MHz
                        end
                    end
                    idx <= 4'd0;
                end
            end
        end
    end

endmodule

`default_nettype wire
