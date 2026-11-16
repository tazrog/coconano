// tape_player.v: a motor that stops inside a file byte plays that byte again
// after the run-in -- the right byte, even when it is the last of a window and
// the next window has already been copied in over the player's buffer.
//
// EDTASM stops the motor after every block, so wherever a block ends is where
// the tape stops.  Before the fix, stopping in byte 255 of a window came back
// to byte 255 of the NEXT window.
//
// The player alone: a card stand-in serves 256-byte windows of a tape whose
// byte at offset n is (n * 7 + n / 256) & 255, so every position is
// distinguishable.  Each file byte the player starts is checked against it.
`timescale 1ns/1ps
`default_nettype none
module tb_tape_replay;
    reg clk = 0;
    always #18.518 clk = ~clk;               // 27 MHz
    reg rst_n = 0;

    localparam TAPE_DIV = 10;                // tones 10x faster; nothing depends on it
    reg  motor = 0, listen = 0;
    reg  [9:0] rd_cnt = 0;
    always @(posedge clk) rd_cnt <= rd_cnt + 10'd1;
    wire cas_rd = listen && motor && (rd_cnt == 10'd0);

    wire        need_data;
    wire [31:0] pos;
    reg         data_ready = 0;
    wire [7:0]  buf_addr;
    reg  [7:0]  buf_data = 0;
    wire        cas_in, at_end;
    wire [31:0] head_up;
    wire        moved, home;

    tape_player #(.CLK_HZ(27_000_000 / TAPE_DIV)) tp (
        .clk(clk), .rst_n(rst_n),
        .motor(motor), .cas_rd(cas_rd), .cas_wr(1'b0), .mounted(1'b1),
        .need_data(need_data), .pos(pos), .data_ready(data_ready),
        .buf_addr(buf_addr), .buf_data(buf_data), .file_size(32'd8192),
        .cas_in(cas_in), .at_end(at_end), .fmt(),
        .seek(1'b0), .seek_pos(32'd0),
        .head_up(head_up), .moved(moved), .home(home)
    );

    function [7:0] tape_at(input [31:0] n);
        tape_at = (n * 7 + (n >> 8)) & 8'hFF;
    endfunction

    // the card: a window fetch answers after ~50 us, then reads come from it
    // through a registered port, as sd_store's shared buffer does
    reg [31:0] fetch_base = 0;
    integer    fetch_wait = 0;
    always @(posedge clk) begin
        data_ready <= 1'b0;
        if (need_data) begin fetch_base <= pos; fetch_wait <= 1350; end
        else if (fetch_wait != 0) begin
            fetch_wait <= fetch_wait - 1;
            if (fetch_wait == 1) data_ready <= 1'b1;
        end
        buf_data <= tape_at(fetch_base + buf_addr);
    end

    // every file byte as it starts (S_PLAY = 6 -> S_CAS = 7), against the tape
    reg [3:0] st_d = 0;
    integer played = 0, bad = 0, last_off = -1, out_of_order = 0;
    integer off;
    always @(posedge clk) begin
        st_d <= tp.st;
        if (tp.st == 4'd7 && st_d == 4'd6 && !tp.in_lead) begin
            off = tp.play_base + tp.play_idx;
            if (tp.cur_byte != tape_at(off)) begin
                bad = bad + 1;
                $display("  byte at %0d played as %02x, the tape has %02x", off, tp.cur_byte, tape_at(off));
            end
            if (off != last_off && off != last_off + 1) out_of_order = out_of_order + 1;
            last_off = off;
            played = played + 1;
        end
    end

    integer fails = 0;
    task check(input cond, input [8*72-1:0] what);
        begin
            if (cond) $display("  ok   %0s", what);
            else begin $display("  FAIL %0s", what); fails = fails + 1; end
        end
    endtask

    // run with the CPU listening until the byte at `off` is in progress
    // (bit `b` of it), then stop the motor there for a while
    task stop_in(input integer off_want, input integer b);
        begin
            motor = 1; listen = 1;
            while (!(tp.st == 4'd7 && !tp.in_lead
                     && (tp.play_base + tp.play_idx) == off_want && tp.bit_no == b))
                @(posedge clk);
            #1 motor = 0; listen = 0;
            repeat (27000) @(posedge clk);   // 1 ms stopped
        end
    endtask

    initial begin
        repeat (8) @(posedge clk); #1 rst_n = 1;
        repeat (27000) @(posedge clk);

        $display("motor stopped in byte 255 of window 0, after the copy-ahead");
        stop_in(255, 3);
        check(tp.play_idx == 8'hFF && tp.copy_done, "stopped there, with window 1 already in the buffer");
        check(tp.tbuf[255] != tape_at(255), "  (so the buffer no longer holds byte 255)");
        motor = 1; listen = 1;
        while (last_off < 300) @(posedge clk);

        $display("motor stopped in the middle of a window");
        stop_in(400, 5);
        motor = 1; listen = 1;
        while (last_off < 520) @(posedge clk);

        $display("stopped in byte 255 again, and stopped once more during the run-in");
        stop_in(767, 0);
        motor = 1; listen = 0;                 // run-in, not listening yet
        repeat (27000) @(posedge clk);
        #1 motor = 0;
        repeat (27000) @(posedge clk);
        motor = 1; listen = 1;
        while (last_off < 900) @(posedge clk);
        motor = 0;

        check(bad == 0, "every file byte played as the tape has it");
        check(out_of_order == 0, "and in order, the interrupted ones once more");
        $display("  %0d file bytes", played);
        $display("%0s", fails == 0 ? "\nTAPE REPLAY ALL PASSED" : "\nTAPE REPLAY FAILED");
        $finish;
    end
endmodule
`default_nettype wire
