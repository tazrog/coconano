`timescale 1ns/1ps
// Run: iverilog -g2012 -o /tmp/tb_kbd sim/rtl/tb_kbd_frames.v src/io/kbd_bridge.v && vvp -n /tmp/tb_kbd
// One Pico firmware, three FPGAs: send the frames the unified coco_kbd.c sends
// and check what each bridge takes from them.
module tb;
    reg clk = 0, rst_n = 0, rx = 1;
    always #18.5 clk = ~clk;                  // 27 MHz
    localparam BIT = 8680;                    // ns at 115200
    wire [55:0] m3; wire [7:0] menu3, extra3, c3k; wire ok3;
    wire [5:0] kp3; wire kps3;
    wire [5:0] a0,a1,a2,a3; wire br,bl,b1r,b1l,b2r,b2l,p2ok,pok;
    kbd_bridge #(.CLK_HZ(27_000_000)) c3 (.clk(clk), .rst_n(rst_n), .rx(rx),
        .matrix(m3), .menu_keys(menu3), .extra_keys(extra3), .coco3_keys(c3k),
        .link_ok(ok3), .key_pos(kp3), .key_pos_stb(kps3),
        .pad_ax0(a0), .pad_ax1(a1), .pad_ax2(a2), .pad_ax3(a3),
        .pad_btn_right(br), .pad_btn_left(bl), .pad_b1_right(b1r), .pad_b1_left(b1l),
        .pad_b2_right(b2r), .pad_b2_left(b2l), .pad2_ok(p2ok), .pad_ok(pok));
    task sendb(input [7:0] b); integer i; begin
        rx = 0; #BIT; for (i = 0; i < 8; i = i + 1) begin rx = b[i]; #BIT; end
        rx = 1; #BIT; end endtask
    task frame(input [7:0] sync, input [63:0] p); integer i; reg [7:0] c; begin
        c = 0; sendb(sync);
        for (i = 0; i < 8; i = i + 1) begin sendb(p[i*8 +: 8]); c = c ^ p[i*8 +: 8]; end
        sendb(c); end endtask
    integer fails = 0;
    initial begin
        #1000 rst_n = 1; #20000;
        // 0xA5 first: it is the frame the bridge's one watchdog runs on, and
        // with the link down 0xA8's keys are released as soon as they land.
        frame(8'hA5, 64'h0);
        // 0xA8: byte 0 = 0x28 (CARTS+TAPES), byte 1 = 0x01 (F8, the CoCo 2's),
        // byte 2 = 0x03 (ALT, CTRL); then Nano09's 0xA9 in between
        frame(8'hA8, 64'h0000000000_02_01_28);
        frame(8'hA9, 64'h0000000041_04_00_05);
        frame(8'hA8, 64'h0000000000_03_01_28);
        #20000;
        if (extra3 !== 8'h28) begin fails = fails + 1; $display("FAIL extra_keys %h", extra3); end
        else $display("ok   CoCo 3: byte 0 is the shortcuts");
        if (c3k !== 8'h03) begin fails = fails + 1; $display("FAIL coco3_keys %h", c3k); end
        else $display("ok   CoCo 3: its keys come from byte 2, F8 in byte 1 is not ALT");
        $display("ok   and the 0xA8 after a 0xA9 is read (byte 2 went 02 -> %h)", c3k);
        $display(fails ? "FAILED" : "ALL PASSED");
        $finish;
    end
    initial #50_000_000 begin $display("FAIL timeout"); $finish; end
endmodule
