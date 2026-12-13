// ---------------------------------------------------------------------------
// NanoLink: a Becker port on a hardware UART (the NanoLink edition only)
// ---------------------------------------------------------------------------
// The CoCo sees the Becker port that XRoar, VCC and the CoCo3FPGA give
// DriveWire, and that HDB-DOS's and NitrOS-9's Becker drivers poll:
//
//   $FF41  read: status.  Bit 1 set: a byte is waiting at $FF42.  Other
//                bits read 0.  Writes are ignored.
//   $FF42  read: the next byte from the line (reading takes it).
//          write: a byte for the line.
//
// Behind it is a UART on the two header pins the FujiNet edition uses for
// the bit-banger (FPGA 71 out, 72 in), to an ESP32 running the NanoLink
// bridge (esp32/nanolink), which carries the bytes to a DriveWire server.
//
// 1,000,000 baud, 8N1: 27 MHz / 27, an exact divisor (921,600 would be
// 29.3 clocks a bit, 1.7% off at 29).  A byte is 10 us on the line.
//
// The CoCo reads more slowly than that: HDB-DOS's Becker read loop takes
// about 20 cycles a byte, 22 us at normal speed, so a 256-byte sector piles
// up about 140 bytes behind it.  The receive FIFO holds 256, a whole sector
// reply.  Sending, the CoCo's loop is about 19 cycles a byte: 21 us at
// normal speed, about 10.6 us at double speed, so only a short backlog can
// form; the send FIFO holds 64.  Both FIFOs are in distributed RAM: the
// block RAM is all spoken for.
//
// The pins are inverted, as the FujiNet edition's are (low is mark), so the
// pull-down on pin 72 holds the line idle with no ESP32 plugged in, and the
// bridge sets its UART to invert both lines.
//
// A CoCo reset empties both FIFOs, so a sector half-sent before it is not
// handed to whatever runs after.
// ---------------------------------------------------------------------------
module becker_uart #(
    parameter CLKS_PER_BIT = 27
) (
    input  wire       clk,            // pclk, 27 MHz
    input  wire       rst_n,          // the CoCo's reset
    input  wire       sel,            // $FF41 or $FF42
    input  wire       a1,             // address bit 1: $FF42 when set
    input  wire       rnw,
    input  wire [7:0] din,
    input  wire       e_falling,      // the CPU's access completes
    output wire [7:0] dout,
    input  wire       rx_pin,         // pin 72, inverted
    output wire       tx_pin          // pin 71, inverted
);

    // ---- the receive FIFO: line to CoCo ------------------------------------
    // The pointers have a bit more than the address needs, so a full FIFO
    // (all 256) and an empty one differ: full when only that bit differs.
    reg [7:0] rxf [0:255];
    reg [8:0] rx_wp, rx_rp;
    wire      rx_empty = (rx_wp == rx_rp);
    wire      rx_full  = (rx_wp == {~rx_rp[8], rx_rp[7:0]});

    // ---- the send FIFO: CoCo to line ---------------------------------------
    reg [7:0] txf [0:63];
    reg [6:0] tx_wp, tx_rp;
    wire      tx_empty = (tx_wp == tx_rp);
    wire      tx_full  = (tx_wp == {~tx_rp[6], tx_rp[5:0]});

    assign dout = a1 ? rxf[rx_rp[7:0]] : {6'd0, !rx_empty, 1'b0};

    // ---- the receiver -------------------------------------------------------
    reg [2:0] rx_s = 3'b000;                    // synchroniser, inverted pin
    always @(posedge clk) rx_s <= {rx_s[1:0], rx_pin};
    wire      rx = ~rx_s[2];                    // 1 is mark

    reg [4:0] rx_cnt;
    reg [3:0] rx_bit;                           // 0 idle, 1 start, 2..9 data, 10 stop
    reg [7:0] rx_sh;
    reg       rx_push;

    // ---- the sender ---------------------------------------------------------
    reg [4:0] tx_cnt;
    reg [3:0] tx_bit;                           // 0 idle, else bit times left
    reg [9:0] tx_sh;                            // stop, data, start; LSB first
    reg       tx_line;
    assign tx_pin = ~tx_line;

    wire cpu_rd = sel && e_falling && rnw && a1;
    wire cpu_wr = sel && e_falling && !rnw && a1;

    // The FIFOs' memories, written apart from the reset so they map onto
    // distributed RAM.
    always @(posedge clk) begin
        if (cpu_wr && !tx_full) txf[tx_wp[5:0]] <= din;
        if (rx_push) rxf[rx_wp[7:0]] <= rx_sh;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_wp <= 9'd0; rx_rp <= 9'd0;
            tx_wp <= 7'd0; tx_rp <= 7'd0;
            rx_cnt <= 5'd0; rx_bit <= 4'd0; rx_sh <= 8'd0; rx_push <= 1'b0;
            tx_cnt <= 5'd0; tx_bit <= 4'd0; tx_sh <= 10'h3FF; tx_line <= 1'b1;
        end else begin
            // the CoCo's side
            if (cpu_rd && !rx_empty) rx_rp <= rx_rp + 9'd1;
            if (cpu_wr && !tx_full) tx_wp <= tx_wp + 7'd1;

            // receive: a falling edge starts a frame; each bit is read at
            // its middle, the start bit checked there too
            rx_push <= 1'b0;
            if (rx_bit == 4'd0) begin
                if (!rx) begin
                    rx_bit <= 4'd1;
                    rx_cnt <= CLKS_PER_BIT / 2 - 1;
                end
            end else if (rx_cnt != 5'd0) begin
                rx_cnt <= rx_cnt - 5'd1;
            end else begin
                rx_cnt <= CLKS_PER_BIT - 1;
                if (rx_bit == 4'd1) begin
                    rx_bit <= rx ? 4'd0 : 4'd2;     // a glitch, not a start bit
                end else if (rx_bit <= 4'd9) begin
                    rx_sh  <= {rx, rx_sh[7:1]};
                    rx_bit <= rx_bit + 4'd1;
                end else begin
                    rx_bit <= 4'd0;                 // the stop bit's middle
                    if (rx && !rx_full) rx_push <= 1'b1;
                end
            end
            if (rx_push) rx_wp <= rx_wp + 9'd1;

            // send
            if (tx_bit == 4'd0) begin
                tx_line <= 1'b1;
                if (!tx_empty) begin
                    tx_sh  <= {1'b1, txf[tx_rp[5:0]], 1'b0};
                    tx_rp  <= tx_rp + 7'd1;
                    tx_bit <= 4'd11;            // start, 8 data, stop, and out
                    tx_cnt <= 5'd0;
                end
            end else if (tx_cnt != 5'd0) begin
                tx_cnt <= tx_cnt - 5'd1;
            end else begin
                tx_line <= tx_sh[0];
                tx_sh   <= {1'b1, tx_sh[9:1]};
                tx_cnt  <= CLKS_PER_BIT - 1;
                tx_bit  <= tx_bit - 4'd1;
            end
        end
    end

endmodule
