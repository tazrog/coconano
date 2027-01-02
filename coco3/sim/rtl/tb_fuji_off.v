// F4's typing, fuji_off.v: SHIFT held through the cold start the cartridge's
// load makes, then DRIVE OFF and ENTER, one key at a time with a gap between;
// nothing typed when the load never comes, when something else is loaded, or
// after a reset in the middle of the typing.  A "millisecond" is 10 clocks.
`timescale 1ns/1ps
`default_nettype none
module tb_fuji_off;
    reg clk = 0;
    always #18.518 clk = ~clk;
    reg rst_n = 0, coco = 1, go = 0, cancel = 0;
    reg [3:0] dv = 0;
    always @(posedge clk) dv <= (dv == 4'd9) ? 4'd0 : dv + 4'd1;
    wire tick = (dv == 4'd0);
    wire busy, key_on;
    wire [5:0] key_pos;
    fuji_off dut (.clk(clk), .rst_n(rst_n), .tick(tick), .coco_rst_n(coco),
                  .go(go), .cancel(cancel), .busy(busy), .key_on(key_on), .key_pos(key_pos));

    // what is typed, and for how long each key is down and up
    integer n = 0, down = 0, up = 0, shift_ms = 0, min_down = 99999, min_up = 99999;
    reg [5:0] got [0:31];
    reg on_d = 0;
    always @(posedge clk) begin
        on_d <= key_on;
        if (key_on && !on_d) begin
            if (n > 0 && up < min_up) min_up = up;
            got[n] = key_pos; n = n + 1; down = 0;
        end
        if (!key_on && on_d) begin
            if (got[n-1] == 6'd55) shift_ms = down / 10;
            else if (down < min_down) min_down = down;
            up = 0;
        end
        if (key_on) down = down + 1; else up = up + 1;
    end

    integer fails = 0, i;
    task check(input cond, input [8*72-1:0] what);
        if (cond) $display("  ok   %0s", what);
        else begin $display("  FAIL %0s", what); fails = fails + 1; end
    endtask
    task ms(input integer k); repeat (k * 10) @(negedge clk); endtask
    task f4; begin n = 0; go = 1; @(negedge clk) go = 0; end endtask
    task load; begin coco = 0; ms(30); coco = 1; end endtask

    reg [5:0] want [0:10];
    reg same;
    initial begin
        want[0]=55; want[1]=4; want[2]=18; want[3]=9; want[4]=22; want[5]=5;
        want[6]=31; want[7]=15; want[8]=6; want[9]=6; want[10]=48;
        repeat (4) @(negedge clk); rst_n = 1;
        load; ms(4000); check(n == 0 && !busy, "a reset without F4: nothing is typed");
        f4; ms(50); check(!busy && !key_on, "F4, the cartridge still loading: nothing yet");
        load; ms(1000); check(busy && key_on && key_pos == 6'd55, "SHIFT is held through the cold start");
        ms(3500);
        same = (n == 11); for (i = 0; i < 11; i = i + 1) if (got[i] !== want[i]) same = 0;
        check(same, "then D R I V E space O F F ENTER, and no more");
        check(shift_ms >= 1990 && shift_ms <= 2050, "  SHIFT for 2 s");
        check(min_down >= 190 && min_up >= 190, "  every key 20 ms down and 20 ms up");
        check(!busy, "  and the keyboard is given back");
        load; ms(4500); check(n == 11, "the next reset types nothing");
        f4; ms(4500); check(!busy, "F4, but no load within 4 s"); load; ms(4500);
        check(n == 0, "  a later reset types nothing");
        f4; cancel = 1; @(negedge clk) cancel = 0; load; ms(4500);
        check(n == 0, "something else loaded instead: nothing");
        f4; load; ms(1000); load; ms(1000);
        check(n == 1 && key_on, "Pause while SHIFT is held: the 2 s start over");
        ms(2000); check(n == 11 && !busy, "  and then it types");
        f4; load; ms(2200); i = n; check(busy && i > 1, "typing ..."); load; ms(4500);
        check(n == i && !busy, "  a reset in the middle of it stops it");
        if (fails == 0) $display("FUJI OFF ALL PASSED"); else $display("FAILED: %0d", fails);
        $finish;
    end
endmodule
`default_nettype wire
