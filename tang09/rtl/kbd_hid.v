// ---------------------------------------------------------------------------
// kbd_hid.v -- the Pico keyboard bridge, as Tang09 uses it
//
// The same Pico, the same firmware and the same wire as the CoCo 2 / CoCo 3
// Nano: 115200 8N1, frames of  sync | 8 payload | XOR of the payload.  Tang09
// reads two of the frame types the Pico sends every 10 ms:
//
//   0xA9  the keyboard as a USB boot report:
//           [0] modifiers  [1] reserved  [2..7] up to six key usages held
//   0xA7  the gamepad(s):
//           [0..3] axes, 6 bits, centre 32  (pad 0 X, Y, pad 1 X, Y)
//           [4] buttons: 0 pad0 A, 1 pad1 A, 2 pad0 B, 3 pad1 B
//           [5] bit 0: a pad is present
//
// and ignores the CoCo matrix frames (0xA5/0xA6/0xA8) entirely.
//
// From the reports this makes a queue of key PRESSES -- {modifiers, usage}
// -- 16 deep, with typematic repeat (500 ms, then every 33 ms) for the last
// key pressed.  The OS turns usages into characters; games can read the
// held-keys report directly.  Ctrl+Alt+Delete is caught here and resets the
// machine.
// ---------------------------------------------------------------------------

`default_nettype none

module kbd_hid #(
    parameter CLK_HZ = 64_800_000,
    parameter BAUD   = 115_200
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rx,

    // event queue
    output wire        ev_avail,
    output wire [7:0]  ev_mod,
    output wire [7:0]  ev_key,
    input  wire        ev_pop,         // one clock
    output reg         ev_overflow,
    input  wire        ovf_clear,
    input  wire        repeat_en,

    // the live report
    output reg  [7:0]  held_mod,
    output reg  [47:0] held_keys,      // six usages, key 0 in [7:0]
    output reg         link_ok,

    // gamepad
    output reg  [5:0]  pad_ax0, pad_ax1, pad_ax2, pad_ax3,
    output reg  [7:0]  pad_btn,
    output reg         pad_ok,

    output reg         cad              // Ctrl+Alt+Delete held
);

    localparam DIV  = CLK_HZ / BAUD;
    localparam MS   = CLK_HZ / 1000;

    // --- receiver (as in the CoCo 2's kbd_bridge) ----------------------------
    reg [1:0]  sync;
    always @(posedge clk) sync <= {sync[0], rx};
    wire rxd = sync[1];

    reg [15:0] baud_cnt;
    reg [3:0]  bitno;
    reg [7:0]  shifter;
    reg        busy, byte_stb;
    reg [7:0]  byte_out;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; byte_stb <= 1'b0; baud_cnt <= 16'd0; bitno <= 4'd0;
        end else begin
            byte_stb <= 1'b0;
            if (!busy) begin
                if (!rxd) begin
                    busy <= 1'b1; baud_cnt <= DIV[15:0] >> 1; bitno <= 4'd0;
                end
            end else if (baud_cnt != 16'd0) baud_cnt <= baud_cnt - 16'd1;
            else begin
                baud_cnt <= DIV[15:0];
                if (bitno == 4'd0) begin
                    if (rxd) busy <= 1'b0;
                    bitno <= 4'd1;
                end else if (bitno <= 4'd8) begin
                    shifter <= {rxd, shifter[7:1]};
                    bitno   <= bitno + 4'd1;
                end else begin
                    busy <= 1'b0; byte_stb <= 1'b1; byte_out <= shifter;
                end
            end
        end
    end

    // --- frames -------------------------------------------------------------
    reg [3:0]  idx;
    reg [1:0]  ftype;                // 1 keyboard, 2 gamepad, 0 skip
    reg [63:0] fb;
    reg [7:0]  csum;
    reg        kbd_frame;            // one clock: a good keyboard frame in fb
    reg [24:0] kwd, pwd;             // link watchdogs

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            idx <= 4'd0; ftype <= 2'd0; kbd_frame <= 1'b0; link_ok <= 1'b0;
            kwd <= 25'd0; pwd <= 25'd0; pad_ok <= 1'b0;
            pad_ax0 <= 6'd32; pad_ax1 <= 6'd32; pad_ax2 <= 6'd32; pad_ax3 <= 6'd32;
            pad_btn <= 8'd0;
        end else begin
            kbd_frame <= 1'b0;
            if (kwd != 25'd0) kwd <= kwd - 25'd1; else link_ok <= 1'b0;
            if (pwd != 25'd0) pwd <= pwd - 25'd1;
            else begin
                pad_ok <= 1'b0; pad_btn <= 8'd0;
                pad_ax0 <= 6'd32; pad_ax1 <= 6'd32; pad_ax2 <= 6'd32; pad_ax3 <= 6'd32;
            end
            if (byte_stb) begin
                if (idx == 4'd0) begin
                    if (byte_out[7:4] == 4'hA && byte_out[3:0] >= 4'h5 && byte_out[3:0] <= 4'h9) begin
                        idx   <= 4'd1;
                        csum  <= 8'd0;
                        ftype <= (byte_out == 8'hA9) ? 2'd1 : (byte_out == 8'hA7) ? 2'd2 : 2'd0;
                    end
                end else if (idx <= 4'd8) begin
                    fb   <= {byte_out, fb[63:8]};
                    csum <= csum ^ byte_out;
                    idx  <= idx + 4'd1;
                end else begin
                    if (byte_out == csum) begin
                        if (ftype == 2'd1) begin
                            kbd_frame <= 1'b1;
                            link_ok   <= 1'b1;
                            kwd       <= MS * 500;
                        end else if (ftype == 2'd2) begin
                            pad_ax0 <= fb[5:0];   pad_ax1 <= fb[13:8];
                            pad_ax2 <= fb[21:16]; pad_ax3 <= fb[29:24];
                            pad_btn <= fb[39:32];
                            pad_ok  <= fb[40];
                            pwd     <= MS * 500;
                        end
                    end
                    idx <= 4'd0;
                end
            end
        end
    end

    // --- report differencing --------------------------------------------------
    // fb after a keyboard frame: [7:0] modifiers, [15:8] reserved, [63:16] keys
    reg [47:0] new_keys;
    reg [2:0]  scan;                 // 0..5 comparing, 6 idle
    reg        scanning;
    reg [7:0]  scan_key;
    reg        in_old;
    reg [47:0] old_keys;

    // FIFO
    reg [15:0] fifo [0:15];
    reg [3:0]  wp, rp;
    reg [4:0]  count;
    assign ev_avail = count != 5'd0;
    wire [15:0] head = fifo[rp];
    assign ev_mod = head[15:8];
    assign ev_key = head[7:0];

    reg        push;
    reg [15:0] push_v;

    // repeat
    reg [7:0]  rep_key;
    reg [9:0]  rep_ms;
    reg [16:0] ms_cnt;
    reg        first_rep;

    integer j;
    always @(*) begin
        scan_key = new_keys[scan*8 +: 8];
        in_old = 1'b0;
        for (j = 0; j < 6; j = j + 1)
            if (old_keys[j*8 +: 8] == scan_key) in_old = 1'b1;
    end

    reg rep_held;
    always @(*) begin
        rep_held = 1'b0;
        for (j = 0; j < 6; j = j + 1)
            if (held_keys[j*8 +: 8] == rep_key && rep_key != 8'd0) rep_held = 1'b1;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            held_mod <= 8'd0; held_keys <= 48'd0; old_keys <= 48'd0;
            scanning <= 1'b0; scan <= 3'd0; push <= 1'b0; cad <= 1'b0;
            rep_key <= 8'd0; rep_ms <= 10'd0; ms_cnt <= 17'd0; first_rep <= 1'b0;
            new_keys <= 48'd0;
        end else begin
            push <= 1'b0;
            if (kbd_frame) begin
                // ErrorRollOver (usage 1 in every slot): too many keys; keep
                // the last good report rather than read it as "all released"
                if (fb[23:16] != 8'h01) begin
                    old_keys  <= held_keys;
                    new_keys  <= fb[63:16];
                    held_keys <= fb[63:16];
                    held_mod  <= fb[7:0];
                    scanning  <= 1'b1;
                    scan      <= 3'd0;
                end
            end else if (!link_ok) begin
                held_keys <= 48'd0; held_mod <= 8'd0;
            end

            if (scanning) begin
                if (scan_key >= 8'h04 && !in_old) begin
                    push    <= 1'b1;
                    push_v  <= {held_mod, scan_key};
                    rep_key <= scan_key;
                    rep_ms  <= 10'd0;
                    first_rep <= 1'b1;
                end
                if (scan == 3'd5) scanning <= 1'b0;
                scan <= scan + 3'd1;
            end else if (repeat_en && rep_held) begin
                if (ms_cnt == MS - 1) begin
                    ms_cnt <= 17'd0;
                    if (rep_ms == (first_rep ? 10'd500 : 10'd33)) begin
                        rep_ms    <= 10'd0;
                        first_rep <= 1'b0;
                        push      <= 1'b1;
                        push_v    <= {held_mod, rep_key};
                    end else rep_ms <= rep_ms + 10'd1;
                end else ms_cnt <= ms_cnt + 17'd1;
            end else begin
                ms_cnt <= 17'd0; rep_ms <= 10'd0;
                if (!rep_held) rep_key <= 8'd0;
            end

            // Ctrl (either) + Alt (either) + Delete (0x4C)
            cad <= (held_mod[0] | held_mod[4]) && (held_mod[2] | held_mod[6]) &&
                   (held_keys[7:0] == 8'h4C || held_keys[15:8] == 8'h4C ||
                    held_keys[23:16] == 8'h4C || held_keys[31:24] == 8'h4C ||
                    held_keys[39:32] == 8'h4C || held_keys[47:40] == 8'h4C);
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wp <= 4'd0; rp <= 4'd0; count <= 5'd0; ev_overflow <= 1'b0;
        end else begin
            if (ovf_clear) ev_overflow <= 1'b0;
            case ({push && count != 5'd16, ev_pop && count != 5'd0})
                2'b10: begin fifo[wp] <= push_v; wp <= wp + 4'd1; count <= count + 5'd1; end
                2'b01: begin rp <= rp + 4'd1; count <= count - 5'd1; end
                2'b11: begin fifo[wp] <= push_v; wp <= wp + 4'd1; rp <= rp + 4'd1; end
                default: ;
            endcase
            if (push && count == 5'd16 && !ev_pop) ev_overflow <= 1'b1;
        end
    end

endmodule

`default_nettype wire
