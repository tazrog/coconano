// autostart.v on its own, at its real timing: what it types, and when.
//
// tools/autostart_sim.py runs this once per case and replays the keys it
// prints into the real ROMs.  Plusargs:
//   +kind=<0 cart|1 disk|2 tape>  +ml=<0|1>  +name=<8 characters>
//   +shift=1     SHIFT held from power-up
//   +menu=<ms>   the menu opened this long after the guard ends
//   +motor=1     act out CLOAD: the motor runs once ENTER is typed, stops for
//                a moment (FOUND), runs again, then stops for good
// It prints
//   GO <ns>                       the program asked for
//   K <ns> <on> <pos> <shift>     every change of the key it holds
//   M <ns> <motor>                the motor, as acted out
//   DONE <ns> <state>
`timescale 1ns/1ps
`default_nettype none
module tb_autostart;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    reg  [1:0]  kind = 1;
    reg         ml = 0;
    reg  [47:0] name = 0;
    reg         guard = 1, shift = 0, menu_open = 0, motor = 0;
    wire        go, inj_on, inj_sh;
    wire [5:0]  inj_pos;

    autostart dut (
        .clk(clk), .rst_n(rst_n), .ready(1'b1), .kind(kind), .ml(ml), .name(name),
        .guard(guard), .shift(shift), .menu_open(menu_open), .motor(motor),
        .go(go), .inj_on(inj_on), .inj_pos(inj_pos), .inj_sh(inj_sh)
    );

    // the name as sd_store hands it over: {b6, b4-b0} a character
    reg [63:0] text;
    integer i, k, menu_ms, act_motor, enters;
    initial begin
        if (!$value$plusargs("kind=%d", k)) k = 1;
        kind = k[1:0];
        if (!$value$plusargs("ml=%d", k)) k = 0;
        ml = k[0];
        if (!$value$plusargs("name=%s", text)) text = "APEX    ";
        for (i = 0; i < 8; i = i + 1)
            name[6*i +: 6] = {text[8*i + 6], text[8*i +: 5]};
        if (!$value$plusargs("shift=%d", k)) k = 0;
        shift = k[0];
        if (!$value$plusargs("menu=%d", menu_ms)) menu_ms = -1;
        if (!$value$plusargs("motor=%d", act_motor)) act_motor = 0;
    end

    reg       on_d = 0;
    reg [5:0] pos_d = 0;
    reg       sh_d = 0;
    always @(posedge clk) begin
        if (go) $display("GO %0d", $time);
        if (inj_on != on_d || inj_pos != pos_d || inj_sh != sh_d)
            $display("K %0d %0d %0d %0d", $time, inj_on, inj_pos, inj_sh);
        on_d <= inj_on; pos_d <= inj_pos; sh_d <= inj_sh;
    end

    // CLOAD acted out: ENTER typed, the motor runs 300 ms, stops 40 ms to
    // print FOUND, runs 500 ms more and stops
    initial begin
        enters = 0;
        if (act_motor) begin
            @(posedge inj_on);
            while (!(inj_on && inj_pos == 6'd48)) @(posedge inj_on);
            #100_000_000; motor = 1; $display("M %0d 1", $time);
            #300_000_000; motor = 0; $display("M %0d 0", $time);
            #40_000_000;  motor = 1; $display("M %0d 1", $time);
            #500_000_000; motor = 0; $display("M %0d 0", $time);
        end
    end

    initial begin
        repeat (8) @(posedge clk);
        rst_n = 1;
        #1_000_000;                          // the guard: 1 ms, not 2 s
        guard = 0;
        if (menu_ms >= 0) begin
            #(menu_ms * 1_000_000);
            menu_open = 1;
        end
    end

    initial begin
        #1_000;
        wait (rst_n);
        wait (dut.st == 3'd6);
        #1_000;
        $display("DONE %0d %0d", $time, dut.st);
        $finish;
    end
    initial begin
        #(64'd8_000_000_000);
        $display("DONE %0d %0d", $time, dut.st);
        $finish;
    end
endmodule
`default_nettype wire
