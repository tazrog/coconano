// ---------------------------------------------------------------------------
// blitter.v -- rectangle fill / copy in SDRAM
//
// Works in physical SDRAM byte addresses (the whole 8 MB, no MMU), so it can
// move graphics between any two places: off-screen sprite sheets, the frame
// buffer, a second frame buffer.
//
//   op 0  FILL        every byte of the destination rectangle = FILL
//   op 1  COPY        source rectangle -> destination rectangle
//   op 2  COPY KEYED  as COPY, but source bytes equal to FILL are skipped
//                     (transparent blits of 8 bpp graphics)
//
// Rows are WIDTH bytes, HEIGHT of them, SSTRIDE / DSTRIDE bytes apart.
// FILL writes four bytes a word.  COPY does too when source and destination
// have the same alignment within a word, and a byte at a time otherwise.
// Rows are walked forwards, so an overlapping copy is only safe when the
// destination is below the source.
// ---------------------------------------------------------------------------

`default_nettype none

module blitter (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start,          // one clock
    input  wire [1:0]  op,
    input  wire [22:0] src,
    input  wire [22:0] dst,
    input  wire [15:0] width,
    input  wire [15:0] height,
    input  wire [15:0] sstride,
    input  wire [15:0] dstride,
    input  wire [7:0]  fill,
    output reg         busy,
    output reg         done,           // one clock when it finishes
    output reg         wrote,          // one clock per word written

    output reg         b_req,
    output reg         b_we,
    output reg  [22:2] b_addr,
    output reg  [31:0] b_wdata,
    output reg  [3:0]  b_mask,
    input  wire        b_take,
    input  wire        b_ack,
    input  wire [31:0] b_rdata
);

    localparam S_IDLE = 3'd0, S_ROW = 3'd1, S_STEP = 3'd2, S_RWAIT = 3'd3,
               S_WR = 3'd4, S_WWAIT = 3'd5;

    reg [2:0]  st;
    reg [1:0]  bop;
    reg [22:0] srow, drow, s, d;
    reg [15:0] rows, rem;
    reg [15:0] bw, bss, bds;
    reg [7:0]  key;
    reg [31:0] cache;
    reg [20:0] ctag;
    reg        cvalid;
    reg        taken;
    reg [2:0]  n;

    wire aligned = (s[1:0] == d[1:0]);
    wire wordmode = (bop == 2'd0) || aligned;
    // bytes this step: to the end of the destination word, or what is left
    wire [2:0] room = 3'd4 - {1'b0, d[1:0]};
    wire [2:0] nstep = !wordmode ? 3'd1 :
                       (rem < {13'd0, room}) ? rem[2:0] : room;

    function [3:0] lanes;            // n bytes from lane l
        input [2:0] cnt;
        input [1:0] l;
        begin
            case (cnt)
                3'd1: lanes = 4'b0001 << l;
                3'd2: lanes = 4'b0011 << l;
                3'd3: lanes = 4'b0111 << l;
                default: lanes = 4'b1111;
            endcase
        end
    endfunction

    wire [7:0] sbyte = cache[{s[1:0], 3'b000} +: 8];
    // keyed: mask off the bytes that equal the key
    wire [3:0] keymask = {cache[31:24] != key, cache[23:16] != key,
                          cache[15:8] != key,  cache[7:0] != key};
    wire [3:0] wmask = wordmode ? (lanes(n, d[1:0]) & ((bop == 2'd2) ? keymask : 4'b1111))
                                : (((bop == 2'd2) && sbyte == key) ? 4'b0000 : (4'b0001 << d[1:0]));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; busy <= 1'b0; done <= 1'b0; wrote <= 1'b0;
            b_req <= 1'b0; b_we <= 1'b0; cvalid <= 1'b0; taken <= 1'b0;
        end else begin
            done  <= 1'b0;
            wrote <= 1'b0;
            if (b_take) begin b_req <= 1'b0; taken <= 1'b1; end

            case (st)
            S_IDLE: if (start) begin
                busy <= 1'b1;
                bop  <= op;   key <= fill;
                srow <= src;  drow <= dst;
                rows <= height; bw <= width; bss <= sstride; bds <= dstride;
                cvalid <= 1'b0;
                st <= S_ROW;
            end

            S_ROW: begin
                if (rows == 16'd0 || bw == 16'd0) begin
                    busy <= 1'b0; done <= 1'b1; st <= S_IDLE;
                end else begin
                    s <= srow; d <= drow; rem <= bw;
                    st <= S_STEP;
                end
            end

            S_STEP: begin
                if (rem == 16'd0) begin
                    srow <= srow + {7'd0, bss};
                    drow <= drow + {7'd0, bds};
                    rows <= rows - 16'd1;
                    st   <= S_ROW;
                end else begin
                    n <= nstep;
                    if (bop == 2'd0) begin
                        b_req   <= 1'b1; b_we <= 1'b1; taken <= 1'b0;
                        b_addr  <= d[22:2];
                        b_wdata <= {4{key}};
                        b_mask  <= lanes(nstep, d[1:0]);
                        st      <= S_WWAIT;
                    end else if (cvalid && ctag == s[22:2]) begin
                        st <= S_WR;
                    end else begin
                        b_req  <= 1'b1; b_we <= 1'b0; taken <= 1'b0;
                        b_addr <= s[22:2];
                        st     <= S_RWAIT;
                    end
                end
            end

            S_RWAIT: if (taken && b_ack) begin
                cache  <= b_rdata;
                ctag   <= s[22:2];
                cvalid <= 1'b1;
                st     <= S_WR;
            end

            S_WR: begin
                // a write with nothing in it (keyed copy, all transparent) is
                // skipped without troubling the SDRAM at all
                if (wmask == 4'b0000) begin
                    s <= s + {20'd0, n}; d <= d + {20'd0, n}; rem <= rem - {13'd0, n};
                    st <= S_STEP;
                end else begin
                    b_wdata <= wordmode ? cache : {4{sbyte}};
                    b_mask  <= wmask;
                    b_addr  <= d[22:2];
                    b_we    <= 1'b1;
                    taken   <= 1'b0;
                    b_req   <= 1'b1;
                    st      <= S_WWAIT;
                end
            end

            S_WWAIT: if (taken && b_ack) begin
                wrote <= 1'b1;
                if (cvalid && ctag == d[22:2]) cvalid <= 1'b0;
                s <= s + {20'd0, n}; d <= d + {20'd0, n}; rem <= rem - {13'd0, n};
                st <= S_STEP;
            end

            default: st <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
