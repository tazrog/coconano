// ---------------------------------------------------------------------------
// sd_spi.v -- byte-level SPI transceiver for the microSD slot
//
// From the CoCo 2 Nano core; Tang09 makes the two speeds parameters.
//
// SPI mode 0: MOSI changes on the falling edge of SCK, MISO is sampled on the
// rising edge, MSB first.  Chip select is driven by the caller, because SD
// commands need CS held across several byte transfers.
//
// Two speeds.  Initialisation must happen below 400 kHz (the card is still in
// its open-drain identification state), after which the card will take the
// full SPI clock.  27 MHz / 68 = 397 kHz for init, 27 MHz / 4 = 6.75 MHz for
// everything after -- comfortably inside the 25 MHz SPI ceiling, and fast
// enough to stream a 16 KB cartridge in about 20 ms.
// ---------------------------------------------------------------------------

`default_nettype none

module sd_spi #(
    // half SCK periods in clocks.  Tang09 at 64.8 MHz: 81 -> 400 kHz, 3 -> 10.8 MHz
    parameter [7:0] DIV_SLOW = 8'd81,
    parameter [7:0] DIV_FAST = 8'd3
) (
    input  wire       clk,
    input  wire       rst_n,

    input  wire       fast,          // 0 = ~400 kHz init, 1 = ~6.75 MHz
    input  wire [7:0] tx_data,
    input  wire       tx_start,
    output reg  [7:0] rx_data,
    output reg        busy,
    output reg        done,          // one-clock pulse when a byte completes

    output reg        sck,
    output reg        mosi,
    input  wire       miso
);


    wire [7:0] half = fast ? DIV_FAST : DIV_SLOW;

    reg [7:0] divcnt;
    reg [3:0] bitcnt;
    reg [7:0] shift_tx, shift_rx;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy     <= 1'b0;
            done     <= 1'b0;
            sck      <= 1'b0;
            mosi     <= 1'b1;
            divcnt   <= 8'd0;
            bitcnt   <= 4'd0;
            shift_tx <= 8'hFF;
            shift_rx <= 8'h00;
            rx_data  <= 8'hFF;
        end else begin
            done <= 1'b0;

            if (!busy) begin
                sck <= 1'b0;
                if (tx_start) begin
                    busy     <= 1'b1;
                    shift_tx <= tx_data;
                    mosi     <= tx_data[7];
                    bitcnt   <= 4'd0;
                    divcnt   <= 8'd0;
                end
            end else if (divcnt != half - 8'd1) begin
                divcnt <= divcnt + 8'd1;
            end else begin
                divcnt <= 8'd0;
                if (!sck) begin
                    // rising edge: sample MISO
                    sck      <= 1'b1;
                    shift_rx <= {shift_rx[6:0], miso};
                end else begin
                    // falling edge: advance to the next bit
                    sck <= 1'b0;
                    if (bitcnt == 4'd7) begin
                        // the eighth rising edge already shifted the last bit
                        // into shift_rx, so it holds the whole byte here
                        busy    <= 1'b0;
                        done    <= 1'b1;
                        rx_data <= shift_rx;
                        mosi    <= 1'b1;
                    end else begin
                        bitcnt   <= bitcnt + 4'd1;
                        shift_tx <= {shift_tx[6:0], 1'b1};
                        mosi     <= shift_tx[6];
                    end
                end
            end
        end
    end

endmodule

`default_nettype wire
