// An SDHC card in SPI mode, backed by a disk image file.
//
// Enough of the protocol for sd_store: CMD0, CMD8, CMD55/ACMD41, CMD58 (CCS
// set, so block addressing), CMD16, CMD17 single-block read with a real
// CRC-16 (sd_store checks it and re-reads on a mismatch) and CMD24
// single-block write with a data response and a few bytes of busy.  Reads and
// writes go straight to the image with $fseek, so the file is the card: a
// test can mkfs.vfat it beforehand and fsck.vfat it afterwards.
//
// SPI mode 0: MOSI is sampled on the rising edge of SCK and MISO changes on
// the falling edge.  Each response byte is queued when the byte that caused it
// completes and goes out from the next falling edge on.
`timescale 1ns/1ps
`default_nettype none
module sd_card_model #(
    parameter IMAGE = "card.img"
) (
    input  wire sck,
    input  wire mosi,
    input  wire cs_n,
    output reg  miso
);
    integer fd;
    initial begin
        miso = 1'b1;
        fd = $fopen(IMAGE, "r+b");
        if (fd == 0) begin
            $display("sd_card_model: cannot open %s", IMAGE);
            $finish;
        end
    end

    // outgoing byte queue
    reg [7:0] q [0:2047];
    integer qh = 0, qt = 0;
    task push(input [7:0] b);
        begin q[qt] = b; qt = (qt + 1) % 2048; end
    endtask

    function [15:0] crc16_byte(input [15:0] c, input [7:0] d);
        integer i;
        reg [15:0] t;
        begin
            t = c;
            for (i = 7; i >= 0; i = i - 1)
                t = {t[14:0], 1'b0} ^ ((t[15] ^ d[i]) ? 16'h1021 : 16'h0000);
            crc16_byte = t;
        end
    endfunction

    reg [7:0] rx_sh;
    integer   bitn = 0;
    reg [7:0] cmd [0:5];
    integer   cmd_n = 0;
    reg       app = 0;
    // write reception: 0 idle, 1 waiting for the token, 2 taking data
    integer   wst = 0, wn = 0;
    reg [31:0] wlba;
    reg [7:0] wbuf [0:513];
    integer   reads = 0, writes = 0;

    // `deadarm`: set it from the testbench and the NEXT read answers the
    // command and then never produces its data token -- a card that stalls.
    // Exactly one read is treated that way; everything after it is normal.
    // This is the stall sd_store's token timeout exists for, and the only way
    // to reach that path, so the recovery from it can be tested at all.
    //
    // Armed by the testbench rather than by a time, because the interesting
    // read is "the next sector the drive asks for" and when that happens
    // depends on how long the catalogue scan and the mount took -- 3 ms and
    // 214 ms here, which is how two earlier attempts at this stalled the
    // mount's own FAT walk instead and proved nothing.
    reg deadarm = 0;

    task do_read(input [31:0] lba);
        integer i, c;
        reg [15:0] crc;
        begin
            reads = reads + 1;
            push(8'h00);                       // R1
            push(8'hFF); push(8'hFF);          // access time
            // $time is in the enclosing timescale's unit, 1 ns, so a
            // millisecond is 1e6 -- NOT the 1e9 the older prints in this file
            // assume, which is why they all report 0.
            if (deadarm) begin
                deadarm = 0;
                $display("CARD STALLS read %0d (LBA %0d) at %0d ms: no data token",
                         reads, lba, $time / 1000000);
                $fflush;
            end else begin
            push(8'hFE);                       // start token
            crc = 16'h0000;
            $fseek(fd, lba * 512, 0);
            for (i = 0; i < 512; i = i + 1) begin
                c = $fgetc(fd);
                if (c < 0) c = 0;
                push(c[7:0]);
                crc = crc16_byte(crc, c[7:0]);
            end
            push(crc[15:8]); push(crc[7:0]);
            end
        end
    endtask

    task do_cmd;
        reg [5:0] idx;
        reg [31:0] arg;
        begin
            idx = cmd[0][5:0];
            arg = {cmd[1], cmd[2], cmd[3], cmd[4]};
            push(8'hFF);                        // NCR
            if (app && idx == 6'd41) begin
                push(8'h00);
            end else case (idx)
                6'd0:  push(8'h01);
                6'd8:  begin push(8'h01); push(8'h00); push(8'h00);
                             push(8'h01); push(8'hAA); end
                6'd55: push(8'h01);
                6'd58: begin push(8'h00); push(8'hC0); push(8'hFF);
                             push(8'h80); push(8'h00); end
                6'd16: push(8'h00);
                6'd17: do_read(arg);
                6'd24: begin push(8'h00); wst = 1; wlba = arg; end
                default: push(8'h04);           // illegal command
            endcase
            app = (idx == 6'd55);
        end
    endtask

    task got_byte(input [7:0] b);
        integer i;
        begin
            if (wst == 1) begin
                if (b == 8'hFE) begin wst = 2; wn = 0; end
            end else if (wst == 2) begin
                wbuf[wn] = b;
                wn = wn + 1;
                if (wn == 514) begin
                    $fseek(fd, wlba * 512, 0);
                    for (i = 0; i < 512; i = i + 1)
                        $fwrite(fd, "%c", wbuf[i]);
                    $fflush(fd);
                    writes = writes + 1;
                    push(8'h05);                // data accepted
                    push(8'h00); push(8'h00); push(8'h00);   // busy
                    wst = 0;
                end
            end else if (cmd_n == 0) begin
                if (b[7:6] == 2'b01) begin cmd[0] = b; cmd_n = 1; end
            end else begin
                cmd[cmd_n] = b;
                cmd_n = cmd_n + 1;
                if (cmd_n == 6) begin cmd_n = 0; do_cmd; end
            end
        end
    endtask

    reg [7:0] tx_sh;
    always @(posedge sck) if (!cs_n) begin
        rx_sh = {rx_sh[6:0], mosi};
        bitn = bitn + 1;
        if (bitn == 8) begin
            bitn = 0;
            got_byte(rx_sh);
        end
    end
    always @(negedge sck) if (!cs_n) begin
        if (bitn == 0) begin
            if (qh != qt) begin tx_sh = q[qh]; qh = (qh + 1) % 2048; end
            else tx_sh = 8'hFF;
            miso <= tx_sh[7];
            tx_sh = {tx_sh[6:0], 1'b1};
        end else begin
            miso <= tx_sh[7];
            tx_sh = {tx_sh[6:0], 1'b1};
        end
    end
    // Deselecting drops anything half-said.
    always @(posedge cs_n) begin
        bitn = 0; qh = qt; cmd_n = 0; miso <= 1'b1;
    end
endmodule
`default_nettype wire
