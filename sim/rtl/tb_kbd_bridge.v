// kbd_bridge.v with the natural layout gone: frames over the real serial link.
//
//   * The matrix is the 0xA6 (modern) frame's.  The 0xA5 frame's matrix bytes
//     are ignored, but its menu-key byte is used and it keeps the link up.
//   * Every key is released if the frames stop.
//   * A frame with a bad checksum changes nothing.
`timescale 1ns/1ps
`default_nettype none
module tb_kbd_bridge;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;
    reg rx = 1;

    wire [55:0] matrix;
    wire [7:0]  menu_keys;
    wire        link_ok;
    kbd_bridge br (
        .clk(clk), .rst_n(rst_n), .rx(rx),
        .matrix(matrix), .menu_keys(menu_keys), .extra_keys(), .link_ok(link_ok),
        .key_pos(), .key_pos_stb(),
        .pad_ax0(), .pad_ax1(), .pad_ax2(), .pad_ax3(),
        .pad_btn_right(), .pad_btn_left(), .pad_ok()
    );

    localparam integer BIT = 27_000_000 / 115_200;
    task uart(input [7:0] b);
        integer i;
        begin
            rx = 0; repeat (BIT) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin rx = b[i]; repeat (BIT) @(posedge clk); end
            rx = 1; repeat (BIT) @(posedge clk);
        end
    endtask
    // sync, seven matrix bytes, one more byte, checksum (XOR of the eight)
    task frame(input [7:0] sync, input [55:0] m, input [7:0] last, input bad);
        integer i;
        reg [7:0] cs;
        begin
            cs = 8'd0;
            uart(sync);
            for (i = 0; i < 7; i = i + 1) begin uart(m[i*8 +: 8]); cs = cs ^ m[i*8 +: 8]; end
            uart(last); cs = cs ^ last;
            uart(bad ? ~cs : cs);
            repeat (20) @(posedge clk); #1;
        end
    endtask

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s (matrix %h menu %h)", what, matrix, menu_keys); fails = fails + 1; end
        end
    endtask

    initial begin
        repeat (8) @(posedge clk); #1 rst_n = 1;
        frame(8'hA5, 56'h0000_0000_0000_04, 8'h08, 0);    // natural: some key; menu: Enter
        check(link_ok && menu_keys == 8'h08, "0xA5: the menu keys arrive, the link is up");
        check(matrix == 56'd0, "  but its matrix is not used");
        frame(8'hA6, 56'h0000_0000_0000_02, 8'h00, 0);    // modern: A
        check(matrix == 56'h02, "0xA6: the matrix");
        frame(8'hA5, 56'hFF, 8'h00, 0);
        check(matrix == 56'h02 && menu_keys == 8'h00, "another 0xA5 leaves the matrix alone");
        frame(8'hA6, 56'h10, 8'h00, 1);
        check(matrix == 56'h02, "a bad checksum changes nothing");
        // the bridge goes quiet: every key is let go
        repeat (27000 * 600) @(posedge clk);
        #1;
        check(!link_ok && matrix == 56'd0, "no frames for over half a second: every key up");
        if (fails == 0) $display("KBD BRIDGE ALL PASSED"); else $display("FAILED: %0d", fails);
        $finish;
    end
endmodule
`default_nettype wire
