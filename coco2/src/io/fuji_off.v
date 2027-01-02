// ---------------------------------------------------------------------------
// fuji_off.v -- F4: the FujiNet cartridge, with its drives off
//
// F5 loads FujiDOS (/FUJI) and lets it start as it likes, which is into
// FujiNet's CONFIG screen.  F4 loads the same cartridge and then does, with
// the keyboard, what you would do to stay out of CONFIG and have the SD
// card's disks:
//
//   1. holds SHIFT through the cold start.  FujiDOS and HDB-DOS look at SHIFT
//      once, as they start, and skip the autoboot when it is down;
//   2. types DRIVE OFF and ENTER at the OK prompt, which gives drives 0-3 to
//      the card's disks (DRIVE ON gives them back to the FujiNet).
//
// `go` comes with the request for the cartridge.  sd_store then holds the
// CoCo in reset while it loads, so the cold start is the reset that follows.
// If none does within ARM_MS (the card could not be read), nothing is typed.
//
// BOOT_MS is how long SHIFT is held, and so when the typing starts: the cold
// start and half as much again.  On the whole-machine RTL simulation FujiDOS
// is at OK about 1.35 s after the reset on the CoCo 2, and sooner on the
// CoCo 3.  (The emulator says 0.8 s for the CoCo 2: do not time this by it.)  Each key is held KEY_MS and let go as
// long, as the Pico does it (HOLD_MS, GAP_MS): Color BASIC needs about 15 ms,
// and the gap to see the second F as a key of its own.  F4 to the OK after
// DRIVE OFF is about two and a half seconds.
//
// The same file serves the CoCo 2 and the CoCo 3.
// ---------------------------------------------------------------------------

`default_nettype none

module fuji_off #(
    parameter [11:0] ARM_MS  = 12'd4000,
    parameter [11:0] BOOT_MS = 12'd2000,
    parameter [11:0] KEY_MS  = 12'd20
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick,            // one clock every millisecond
    input  wire        coco_rst_n,      // the CoCo's own reset
    input  wire        go,              // pulse: F4's cartridge was asked for
    input  wire        cancel,          // pulse: something else was
    output wire        busy,            // the keyboard is this module's
    output wire        key_on,          // a key is held ...
    output reg  [5:0]  key_pos          // ... at this matrix position
);

    localparam S_IDLE = 2'd0, S_ARM = 2'd1, S_DOWN = 2'd2, S_UP = 2'd3;

    reg [1:0]  st;
    reg [3:0]  step;
    reg [11:0] ms;

    // Matrix positions: A-Z 1-26, SPACE 31, ENTER 48, SHIFT 55.
    always @(*) begin
        case (step)
        4'd0:    key_pos = 6'd55;       // SHIFT, through the cold start
        4'd1:    key_pos = 6'd4;        // D
        4'd2:    key_pos = 6'd18;       // R
        4'd3:    key_pos = 6'd9;        // I
        4'd4:    key_pos = 6'd22;       // V
        4'd5:    key_pos = 6'd5;        // E
        4'd6:    key_pos = 6'd31;       // space
        4'd7:    key_pos = 6'd15;       // O
        4'd8,
        4'd9:    key_pos = 6'd6;        // F F
        default: key_pos = 6'd48;       // ENTER
        endcase
    end

    assign key_on = (st == S_DOWN);
    assign busy   = st[1];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; step <= 4'd0; ms <= 12'd0;
        end else if (go) begin
            st <= S_ARM; step <= 4'd0; ms <= ARM_MS;
        end else if (cancel) begin
            st <= S_IDLE;
        end else if (!coco_rst_n) begin
            // The load's reset, or Pause while SHIFT is still held: start the
            // wait over.  A reset once the typing has begun ends it.
            if (st != S_IDLE) begin
                st <= (step == 4'd0) ? S_DOWN : S_IDLE;
                ms <= BOOT_MS;
            end
        end else if (tick) begin
            ms <= (ms == 12'd0) ? KEY_MS : ms - 12'd1;
            case (st)
            S_IDLE:  ;
            S_ARM:   if (ms == 12'd0) st <= S_IDLE;
            S_DOWN:  if (ms == 12'd0) st <= S_UP;
            S_UP:    if (ms == 12'd0) begin
                         step <= step + 4'd1;
                         st   <= (step == 4'd10) ? S_IDLE : S_DOWN;
                     end
            default: st <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
