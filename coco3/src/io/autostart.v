// ---------------------------------------------------------------------------
// autostart.v -- start the program in /AUTO at power-up, unless SHIFT is held
//
// sd_store finds the one file in /AUTO during the power-up scan.  When the
// menu's two-second power-up guard ends -- BASIC has been at OK for about a
// second by then, and the keyboard has had time to come up -- this asks for
// it the way the menu would (`go`): a cartridge is loaded, which resets the
// CoCo and starts it; a disk goes in drive 0; a tape goes on the deck.  Then
// it types what starts it, one key at a time, into the keyboard rows:
//
//   disk  NAME.DSK   RUN"NAME"
//         NAME.DSM   LOADM"NAME":EXEC
//   tape  NAME.CAS   CLOAD, and once the motor has stopped, RUN
//         NAME.CAM   CLOADM:EXEC
//
// NAME is the file's own name on the card, so the program on the disk must be
// called what its disk file is (the SD card program names it so).
//
// SHIFT held at any time before then, or the menu opened, and nothing
// happens: the machine stays on BASIC with nothing loaded.  The menu opening
// while it types stops the typing.
//
// Each key is held 2^20 clocks (39 ms) and let go as long: Color BASIC misses
// a key held under about 10 ms, and needs the gap to see a repeated letter as
// a second key.  A shifted key ("), carries SHIFT in the same stroke.
// ---------------------------------------------------------------------------

`default_nettype none

module autostart #(
    parameter KEY_W  = 20,              // a key held, and the gap: 2^KEY_W clocks
    parameter TAPE_W = 23               // motor off this long: the load is over
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ready,           // sd_store found the /AUTO program
    input  wire [1:0]  kind,            // 0 cartridge, 1 disk, 2 tape
    input  wire        ml,              // machine code: LOADM / CLOADM
    input  wire [47:0] name,            // 8 x {b6, b4-b0}, the first character on top
    input  wire        guard,           // the menu's power-up guard is running
    input  wire        shift,           // SHIFT held on the keyboard
    input  wire        menu_open,
    input  wire        motor,           // the cassette motor
    output reg         go,              // pulse: load / mount the program
    output wire        inj_on,          // a key is being typed ...
    output reg  [5:0]  inj_pos,         // ... at this matrix position
    output reg         inj_sh           // ... with SHIFT
);

    localparam A_WAIT = 3'd0, A_FETCH = 3'd1, A_PRESS = 3'd2, A_REL = 3'd3,
               A_TON = 3'd4, A_TOFF = 3'd5, A_OFF = 3'd6;

    // What is typed, a step at a time: {op, position}.  op 0 a key, 1 a key
    // with SHIFT, 2 the name, 3 control (position 0 the end, 1 wait for the
    // tape to load).  Matrix positions: @ A-Z 0-26, 0-9 32-41, : 42, ENTER 48;
    // " is SHIFT-2.
    localparam [7:0] K_A = 8'd1,  K_C = 8'd3,  K_D = 8'd4,  K_E = 8'd5,
                     K_L = 8'd12, K_M = 8'd13, K_N = 8'd14, K_O = 8'd15,
                     K_R = 8'd18, K_U = 8'd21, K_X = 8'd24,
                     K_COL = 8'd42, K_CR = 8'd48, K_QT = 8'h40 | 8'd34,
                     K_NAME = 8'h80, K_END = 8'hC0, K_WAIT = 8'hC1;

    function [7:0] tpl;
        input [1:0] t;                  // {tape, ml}
        input [3:0] i;
        begin
            tpl = K_END;
            case (t)
            2'd0: case (i)              // RUN"NAME"
                4'd0: tpl = K_R;  4'd1: tpl = K_U;  4'd2: tpl = K_N;
                4'd3: tpl = K_QT; 4'd4: tpl = K_NAME; 4'd5: tpl = K_QT;
                4'd6: tpl = K_CR;
                default: tpl = K_END;
                endcase
            2'd1: case (i)              // LOADM"NAME":EXEC
                4'd0: tpl = K_L;  4'd1: tpl = K_O;  4'd2: tpl = K_A;
                4'd3: tpl = K_D;  4'd4: tpl = K_M;  4'd5: tpl = K_QT;
                4'd6: tpl = K_NAME; 4'd7: tpl = K_QT; 4'd8: tpl = K_COL;
                4'd9: tpl = K_E;  4'd10: tpl = K_X; 4'd11: tpl = K_E;
                4'd12: tpl = K_C; 4'd13: tpl = K_CR;
                default: tpl = K_END;
                endcase
            2'd2: case (i)              // CLOAD ... RUN
                4'd0: tpl = K_C;  4'd1: tpl = K_L;  4'd2: tpl = K_O;
                4'd3: tpl = K_A;  4'd4: tpl = K_D;  4'd5: tpl = K_CR;
                4'd6: tpl = K_WAIT;
                4'd7: tpl = K_R;  4'd8: tpl = K_U;  4'd9: tpl = K_N;
                4'd10: tpl = K_CR;
                default: tpl = K_END;
                endcase
            2'd3: case (i)              // CLOADM:EXEC
                4'd0: tpl = K_C;  4'd1: tpl = K_L;  4'd2: tpl = K_O;
                4'd3: tpl = K_A;  4'd4: tpl = K_D;  4'd5: tpl = K_M;
                4'd6: tpl = K_COL; 4'd7: tpl = K_E; 4'd8: tpl = K_X;
                4'd9: tpl = K_E;  4'd10: tpl = K_C; 4'd11: tpl = K_CR;
                default: tpl = K_END;
                endcase
            endcase
        end
    endfunction

    reg [2:0]  st;
    reg [3:0]  step;
    reg [3:0]  ni;                      // the name's next character; 8 = done
    reg [TAPE_W:0] t;

    wire [7:0] op = tpl({kind[1], ml}, step);
    // The name's character: A-Z (and @) are matrix positions 0-26 as they
    // stand; 0-9 and - . / are 32-47.  A space ends the 8.3 name.
    wire [5:0] ch    = name[47 - 6*ni[2:0] -: 6];
    wire [5:0] cpos  = ch[5] ? {1'b0, ch[4:0]} : {2'b10, ch[3:0]};
    wire       c_end = ni[3] || (ch == 6'd0);

    assign inj_on = (st == A_PRESS);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= A_WAIT; step <= 4'd0; ni <= 4'd0; t <= 0;
            go <= 1'b0; inj_pos <= 6'd0; inj_sh <= 1'b0;
        end else begin
            go <= 1'b0;
            t  <= t + 1'b1;
            if (menu_open && (st != A_OFF))
                st <= A_OFF;
            else case (st)
            A_WAIT:
                if (shift)
                    st <= A_OFF;
                else if (ready && !guard) begin
                    go <= 1'b1;
                    t  <= 0;
                    st <= (kind == 2'd0) ? A_OFF : A_REL;
                end
            A_FETCH: begin
                t <= 0;
                if (op[7:6] == 2'd2) begin
                    if (c_end) begin
                        step <= step + 4'd1;
                    end else begin
                        inj_pos <= cpos;
                        inj_sh  <= 1'b0;
                        ni      <= ni + 4'd1;
                        st      <= A_PRESS;
                    end
                end else if (op[7:6] == 2'd3) begin
                    step <= step + 4'd1;
                    st   <= op[0] ? A_TON : A_OFF;
                end else begin
                    inj_pos <= op[5:0];
                    inj_sh  <= op[6];
                    step    <= step + 4'd1;
                    st      <= A_PRESS;
                end
            end
            A_PRESS: if (t[KEY_W]) begin t <= 0; st <= A_REL; end
            A_REL:   if (t[KEY_W]) st <= A_FETCH;
            // CLOAD typed: wait for the motor to start, then to stay stopped.
            // It stops for a moment after the name block, to print FOUND.
            A_TON:   if (motor) begin t <= 0; st <= A_TOFF; end
            A_TOFF:  if (motor) t <= 0;
                     else if (t[TAPE_W]) st <= A_FETCH;
            A_OFF:   ;                  // started, skipped or done: for good
            default: st <= A_OFF;
            endcase
        end
    end

endmodule

`default_nettype wire
