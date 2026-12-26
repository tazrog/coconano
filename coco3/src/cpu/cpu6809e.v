// cpu6809e -- an MC6809E for the CoCo2 Nano, written for this project.
//
// Copyright (C) 2026 the CoCo2 Nano project.  MIT licence -- see LICENSE.
//
// One state per bus cycle.  Everything happens on `e_fall`, the machine's
// end-of-bus-cycle strobe (sam.v's e_falling): the cycle on the bus finishes
// -- read data is taken from D; the memory does a write at the same edge --
// and the next cycle's ADDR, RnW and DOut are set up.  So the core runs on
// clk alone, with no derived clocks, and ADDR is valid for the whole of every
// bus cycle.
//
// The bus behaviour cycle by cycle is the MC6809E data sheet's: Figure 17
// (cycle-by-cycle performance), Figure 6 (RESET), Figure 9 (FIRQ) and Figure
// 16 (SYNC).  Every dummy cycle reads where the data sheet says -- $FFFF with
// VMA low, NNNN+n, the stack, or a subroutine's address.  Undefined opcodes,
// and the page 2 and 3 forms of page 0 ones, behave as documented by hoglet67
// and dfffffff and modelled in XRoar.
//
// Interrupts, HALT and SYNC are timed exactly as the mc6809i core this
// replaced times them, because the machine was calibrated against it (the
// Dragonfire colour-set split is placed by when SYNC wakes): the lines are
// sampled at Q's falling edge, passed through two more stages at E's falling
// edge, and acted on at the end of an opcode fetch -- which, if an interrupt
// or HALT wins, becomes the first cycle of its sequence instead.  Greg Miller
// measured that pipeline on a real 6809.  NMI is armed by any change to S.
//
// The e_fall block is written like a C emulator: blocking "next" copies of
// every register are worked on in order and committed at the end, so the work
// of a cycle reads from top to bottom.
`default_nettype none

module cpu6809e (
    input  wire        clk,
    input  wire        e_fall,      // the bus cycle now on the bus ends here
    input  wire        q_fall,      // Q falls: the interrupt and HALT lines are sampled
    input  wire [7:0]  D,
    output reg  [7:0]  DOut,
    output reg  [15:0] ADDR,
    output reg         RnW,
    input  wire        nIRQ,
    input  wire        nFIRQ,
    input  wire        nNMI,
    input  wire        nHALT,
    input  wire        nRESET,
    output wire        LIC          // high: the last cycle of an instruction
);

    // The data bus, registered on every clock: the core takes its read data
    // one clock before the end of the bus cycle rather than on it.  The
    // address has been on the bus for the whole cycle by then (it is set up
    // at the previous e_fall), so every source has long settled, and the
    // path from block RAM through the machine's data-bus mux no longer runs
    // straight into the CPU's next-cycle logic in the same clock.
    reg [7:0] Dq;
    always @(posedge clk) Dq <= D;


    // --- states: what the cycle on the bus is -----------------------------
    localparam [4:0]
        S_RST   = 5'd0,   // RESET held: reads $FFFE
        S_VH    = 5'd1,   // vector high byte
        S_VL    = 5'd2,   // vector low byte
        S_VDEAD = 5'd3,   // the dead cycle after a vector
        S_HALT  = 5'd4,   // halted between instructions
        S_FETCH = 5'd5,   // opcode, or a page 2/3 second byte
        S_HCF   = 5'd6,   // the undefined opcodes that lock up
        S_PK    = 5'd7,   // "don't care" reads at PC + n
        S_NX    = 5'd8,   // "don't care" reads at $FFFF
        S_DIR   = 5'd9,   // direct address byte
        S_EXTH  = 5'd10,  // extended address
        S_EXTL  = 5'd11,
        S_IDX   = 5'd12,  // indexed postbyte
        S_IX8   = 5'd13,  // indexed 8-bit offset
        S_IX16H = 5'd14,  // indexed 16-bit offset or address
        S_IX16L = 5'd15,
        S_INDH  = 5'd16,  // indirect pointer
        S_INDL  = 5'd17,
        S_RD    = 5'd18,  // 8-bit operand, immediate or postbyte
        S_RDH   = 5'd19,  // 16-bit operand
        S_RDL   = 5'd20,
        S_WR    = 5'd21,  // 8-bit store
        S_WRH   = 5'd22,  // 16-bit store
        S_WRL   = 5'd23,
        S_DRD   = 5'd24,  // "don't care" read at EA: JSR, BSR, the stack
        S_PSH   = 5'd25,  // a byte pushed
        S_PUL   = 5'd26,  // a byte pulled
        S_SYNCW = 5'd27,  // SYNC waiting
        S_SYNCX = 5'd28,  // SYNC's last cycle
        S_HEXIT = 5'd29,  // the cycle after HALT is released
        S_CWAIW = 5'd30;  // CWAI waiting

    // --- instruction kinds ---------------------------------------------------
    localparam [4:0]
        K_ILL  = 5'd0,  K_RMW  = 5'd1,  K_JMP  = 5'd2,  K_NOP  = 5'd3,
        K_SYNC = 5'd4,  K_HCF  = 5'd5,  K_LBRA = 5'd6,  K_LBSR = 5'd7,
        K_CCSH = 5'd8,  K_DAA  = 5'd9,  K_CCOP = 5'd10, K_LBCC = 5'd11,
        K_SEX  = 5'd12, K_EXG  = 5'd13, K_TFR  = 5'd14, K_BRA  = 5'd15,
        K_LEA  = 5'd16, K_PSH  = 5'd17, K_PUL  = 5'd18,
        K_RTS  = 5'd20, K_ABX  = 5'd21, K_RTI  = 5'd22, K_CWAI = 5'd23,
        K_MUL  = 5'd24, K_SWI  = 5'd25, K_ALU8 = 5'd26, K_W16  = 5'd27,
        K_BSR  = 5'd28, K_STI  = 5'd29, K_ST8  = 5'd30, K_ST16 = 5'd31;
    // K_CCOP is ORCC, ANDCC and the undefined 38.  K_BSR is BSR, and JSR in
    // every mode.  K_W16 is every 16-bit read: LDx, CMPx, SUBD, ADDD and the
    // two undefined ADDs; `w16op` says which.

    // --- continuations ------------------------------------------------------
    localparam [4:0]
        C_END   = 5'd0,   // the instruction is done
        C_EA    = 5'd1,   // the effective address is ready
        C_IXT   = 5'd2,   // indexed: the dummies, then C_IXI
        C_IXI   = 5'd3,   // indexed: the indirect pointer, or done
        C_WR8   = 5'd4,   // read-modify-write: store the result
        C_STK   = 5'd5,   // stacking: one dead cycle, then the pushes
        C_PSHGO = 5'd6,   // start the push engine
        C_VH    = 5'd7,   // fetch the vector
        C_CWAI2 = 5'd8,   // CWAI stacked: an interrupt, or wait
        C_JSR   = 5'd9,   // JSR/BSR: a dead cycle, then push PC
        C_JPSH  = 5'd10,  // push the return address
        C_PSHPK = 5'd11,  // PSHS/PSHU: the read at the stack
        C_PULGO = 5'd12,  // start the pull engine
        C_BSR   = 5'd13,  // BSR/LBSR: the read at the destination
        C_SYNC  = 5'd14,  // SYNC: start waiting
        C_D1END = 5'd15,  // one dead cycle, then done
        C_D9END = 5'd16,  // nine (MUL)
        C_XF1   = 5'd17,  // TFR/EXG: write the destination
        C_XF2   = 5'd18;  // EXG: write the source

    // what a finished push or pull goes on to
    localparam [2:0]
        P_END   = 3'd0,   // done
        P_VECD  = 3'd1,   // interrupt/SWI: the dead cycle, then the vector
        P_CWAI  = 3'd2,   // CWAI: a dead cycle, then wait
        P_JDONE = 3'd3,   // JSR/BSR: jump
        P_PULDN = 3'd4,   // PULS/PULU/RTI: the read at the stack
        P_RTS   = 3'd5,   // RTS: a dead cycle
        P_RTI   = 3'd6;   // RTI: CC is in; now the rest

    localparam [1:0] I_SWI = 2'd0, I_NMI = 2'd1, I_FIRQ = 2'd2, I_IRQ = 2'd3;

    localparam [3:0] W_LDX = 4'd0, W_LDD = 4'd1, W_LDU = 4'd2, W_LDY = 4'd3, W_LDS = 4'd4,
                     W_SUBD = 4'd5, W_ADDD = 4'd6, W_CMPX = 4'd7, W_CMPD = 4'd8,
                     W_CMPY = 4'd9, W_CMPU = 4'd10, W_CMPS = 4'd11, W_XADDD = 4'd12,
                     W_XADDU = 4'd13;

    localparam [7:0] CC_E = 8'h80, CC_F = 8'h40, CC_I = 8'h10;

    // --- registers ------------------------------------------------------------
    reg [7:0]  a, b, dp, cc;
    reg [15:0] x, y, u, s, pc;

    reg [4:0]  st, kind, nxt;
    reg [7:0]  op, pb, msk;
    reg [1:0]  pg;                // 0, 2 or 3
    reg [15:0] ea, w;
    reg [3:0]  nd;                // dummies left in an S_NX run
    reg [1:0]  np;                // peeks left in an S_PK run
    reg [1:0]  pko;               // the current peek's offset from PC
    reg        pkinc;             // peeks walk PC, PC+1, PC+2
    reg        ind;               // indexed: an indirect pointer follows
    reg        src;               // operand read at PC, PC++ (not at EA)
    reg        stk;               // push/pull through U, not S
    reg        hiph;              // a word's second byte is next
    reg [2:0]  pdone;
    reg [1:0]  vmsk;              // CC bits a vector sets: {F, I}
    reg [1:0]  itype;
    reg [3:0]  w16op;

    // interrupt and HALT inputs: sampled at Q's fall, then two stages at E's
    reg i_smp, f_smp, n_smp, h_smp;
    reg i_s2, f_s2, n_s2, h_s2;
    reg i_lat, f_lat, h_lat;
    reg nmi_pend;                 // an NMI edge seen while armed
    reg nmi_armed;                // S has been changed since reset

    // next values
    reg [7:0]  an, bn, dpn, ccn;
    reg [15:0] xn, yn, un, sn, pcn;
    reg [4:0]  stn, kindn, nxtn;
    reg [7:0]  opn, pbn, mskn;
    reg [1:0]  pgn;
    reg [15:0] ean, wn;
    reg [3:0]  ndn;
    reg [1:0]  npn, pkon;
    reg        pkincn, indn, srcn, stkn, hiphn;
    reg [2:0]  pdonen;
    reg [1:0]  vmskn, itypen;
    reg [3:0]  w16opn;
    reg        armedn, pendn;
    reg [15:0] addrn;
    reg [7:0]  doutn;
    reg        rnwn;

    // scratch
    reg [15:0] t16, r16, v16;
    reg [16:0] t17;
    reg [8:0]  t9;
    reg [7:0]  t8;
    reg        taken;

    // ======================================================================
    // Decode
    // ======================================================================
    function [4:0] decode(input [1:0] p, input [7:0] o);
        begin
            casez (o)
                8'h0E, 8'h6E, 8'h7E:                decode = K_JMP;
                8'h0?, 8'h4?, 8'h5?, 8'h6?, 8'h7?:  decode = K_RMW;
                8'h12, 8'h1B:                       decode = K_NOP;
                8'h13:                              decode = K_SYNC;
                8'h14, 8'h15, 8'hCD:                decode = K_HCF;
                8'h16:                              decode = K_LBRA;
                8'h17:                              decode = K_LBSR;
                8'h18:                              decode = K_CCSH;
                8'h19:                              decode = K_DAA;
                8'h1A, 8'h1C, 8'h38:                decode = K_CCOP;
                8'h1D:                              decode = K_SEX;
                8'h1E:                              decode = K_EXG;
                8'h1F:                              decode = K_TFR;
                8'h2?:                              decode = (p == 2'd0) ? K_BRA :
                                                             (p == 2'd2) ? K_LBCC : K_ILL;
                8'h30, 8'h31, 8'h32, 8'h33:         decode = (p != 2'd3) ? K_LEA : K_ILL;
                8'h34, 8'h36:                       decode = K_PSH;
                8'h35, 8'h37:                       decode = K_PUL;
                8'h39:                              decode = K_RTS;
                8'h3A:                              decode = K_ABX;
                8'h3B:                              decode = K_RTI;
                8'h3C:                              decode = K_CWAI;
                8'h3D:                              decode = K_MUL;
                8'h3E, 8'h3F:                       decode = K_SWI;
                8'h8D:                              decode = (p == 2'd0) ? K_BSR : K_LBRA;
                8'h9D, 8'hAD, 8'hBD:                decode = K_BSR;           // JSR
                8'h8F, 8'hCF:                       decode = K_STI;
                8'h97, 8'hA7, 8'hB7,
                8'hD7, 8'hE7, 8'hF7:                decode = K_ST8;
                8'h9F, 8'hAF, 8'hBF,
                8'hDF, 8'hEF, 8'hFF:                decode = (p != 2'd3) ? K_ST16 : K_ILL;
                8'hDD, 8'hED, 8'hFD:                decode = (p == 2'd0) ? K_ST16 : K_ILL;
                8'h83, 8'h93, 8'hA3, 8'hB3,
                8'hC3, 8'hD3, 8'hE3, 8'hF3,
                8'h8C, 8'h9C, 8'hAC, 8'hBC:         decode = K_W16;
                8'h8E, 8'h9E, 8'hAE, 8'hBE,
                8'hCE, 8'hDE, 8'hEE, 8'hFE:         decode = (p != 2'd3) ? K_W16 : K_ILL;
                8'hCC, 8'hDC, 8'hEC, 8'hFC:         decode = (p == 2'd0) ? K_W16 : K_ILL;
                8'b1???_0???, 8'b1???_10??:         decode = K_ALU8;
                default:                            decode = K_ILL;
            endcase
        end
    endfunction

    function [3:0] w16sel(input [1:0] p, input [7:0] o);
        begin
            case (o[3:0])
                4'hE:    w16sel = o[6] ? ((p == 2'd2) ? W_LDS : W_LDU)
                                       : ((p == 2'd2) ? W_LDY : W_LDX);
                4'hC:    w16sel = o[6] ? W_LDD
                                       : (p == 2'd0) ? W_CMPX : (p == 2'd2) ? W_CMPY : W_CMPS;
                default: w16sel = o[6] ? ((p == 2'd0) ? W_ADDD : (p == 2'd2) ? W_XADDD : W_XADDU)
                                       : ((p == 2'd0) ? W_SUBD : (p == 2'd2) ? W_CMPD : W_CMPU);
            endcase
        end
    endfunction

    // ======================================================================
    // ALU
    // ======================================================================
    // All the 8-bit arithmetic, through ONE adder.  fam 0: two operand (80-FF
    // by low nibble; l is A or B, d the operand); fam 1: single operand (00-0F,
    // 40-7F by low nibble, d the operand); fam 2: DAA (l is A, d the
    // correction).  Returns {cc, result}.
    function [15:0] alu(input [1:0] fam, input [3:0] f, input [7:0] l, input [7:0] d,
                        input [7:0] c);
        reg [7:0] x, y, r, cn; reg ci, sub, ar; reg [8:0] sm;
        begin
            // the adder's inputs: subtraction is x + ~d + carry-in
            x = l; y = d; ci = 1'b0; sub = 1'b0; ar = 1'b1;
            case (fam)
                2'd0: case (f)
                    4'h0, 4'h1: begin y = ~d; ci = 1'b1; sub = 1'b1; end         // SUB, CMP
                    4'h2:       begin y = ~d; ci = ~c[0]; sub = 1'b1; end         // SBC
                    4'h9:       ci = c[0];                                       // ADC
                    4'hB:       ;                                                // ADD
                    default:    ar = 1'b0;
                endcase
                2'd1: case (f)
                    4'h0, 4'h1: begin x = 8'd0; y = ~d; ci = 1'b1; sub = 1'b1; end  // NEG
                    4'h2:       begin x = 8'd0; y = ~d; ci = ~c[0]; sub = 1'b1; end // NGC
                    4'hA, 4'hB: begin x = d; y = 8'hFF; sub = 1'b1; end             // DEC
                    4'hC:       begin x = d; y = 8'h00; ci = 1'b1; end              // INC
                    default:    ar = 1'b0;
                endcase
                default: ;                                                       // DAA: A + d
            endcase
            sm = {1'b0, x} + {1'b0, y} + {8'd0, ci};
            cn = c; r = sm[7:0];
            if (fam == 2'd0) case (f)
                4'h0, 4'h1, 4'h2: begin cn[1] = (x[7] == y[7]) && (sm[7] != x[7]); cn[0] = ~sm[8]; end
                4'h9, 4'hB: begin cn[5] = l[4] ^ d[4] ^ sm[4];
                                  cn[1] = (x[7] == y[7]) && (sm[7] != x[7]); cn[0] = sm[8]; end
                4'h4, 4'h5: begin r = l & d; cn[1] = 1'b0; end                 // AND, BIT
                4'h6:       begin r = d;     cn[1] = 1'b0; end                 // LD
                4'h8:       begin r = l ^ d; cn[1] = 1'b0; end                 // EOR
                4'hA:       begin r = l | d; cn[1] = 1'b0; end                 // OR
                default:    begin r = l;     cn[1] = 1'b0; end                 // 7: undefined
            endcase
            else if (fam == 2'd1) case (f)
                4'h0, 4'h1, 4'h2: begin cn[1] = (x[7] == y[7]) && (sm[7] != x[7]); cn[0] = ~sm[8]; end
                4'h3: begin r = ~d; cn[1] = 1'b0; cn[0] = 1'b1; end            // COM
                4'h4, 4'h5: begin r = {1'b0, d[7:1]}; cn[0] = d[0]; end        // LSR
                4'h6: begin r = {c[0], d[7:1]}; cn[0] = d[0]; end              // ROR
                4'h7: begin r = {d[7], d[7:1]}; cn[0] = d[0]; end              // ASR
                4'h8: begin r = {d[6:0], 1'b0}; cn[1] = d[7] ^ d[6]; cn[0] = d[7]; end  // LSL
                4'h9: begin r = {d[6:0], c[0]}; cn[1] = d[7] ^ d[6]; cn[0] = d[7]; end  // ROL
                4'hA, 4'hB: begin                                             // DEC; undefined
                    cn[1] = (x[7] == y[7]) && (sm[7] != x[7]);                  // DEC sets C
                    if (f == 4'hB) cn[0] = ~sm[8];
                end
                4'hC: cn[1] = (x[7] == y[7]) && (sm[7] != x[7]);              // INC
                4'hD: begin r = d; cn[1] = 1'b0; end                          // TST
                default: begin r = 8'd0; cn[1] = 1'b0;                        // E undefined CLR
                               if (f == 4'hF) cn[0] = 1'b0; end               //   (C kept), F CLR
            endcase
            else begin                                                        // DAA
                if (sm[8]) cn[0] = 1'b1;
                cn[1] = r[7] ^ cn[0];
            end
            if (fam == 2'd0 && f == 4'h7) begin cn[3] = 1'b1; cn[2] = 1'b0; end
            else begin cn[3] = r[7]; cn[2] = (r == 8'd0); end
            alu = {cn, r};
        end
    endfunction

    function brcond(input [3:0] o, input [7:0] c);
        reg t;
        begin
            case (o[3:1])
                3'd0: t = 1'b1;                              // BRA / BRN
                3'd1: t = !(c[2] | c[0]);                    // BHI / BLS
                3'd2: t = !c[0];                             // BCC / BCS
                3'd3: t = !c[2];                             // BNE / BEQ
                3'd4: t = !c[1];                             // BVC / BVS
                3'd5: t = !c[3];                             // BPL / BMI
                3'd6: t = !(c[3] ^ c[1]);                    // BGE / BLT
                default: t = !(c[2] | (c[3] ^ c[1]));        // BGT / BLE
            endcase
            brcond = t ^ o[0];
        end
    endfunction

    // ======================================================================
    // Shared arithmetic: each used in one place, by one state
    // ======================================================================
    wire [15:0] pc1 = pc + 16'd1;
    // the 8-bit ALU: inherent A/B ops and DAA at the opcode fetch, memory
    // ops and two-operand ops when their operand arrives (S_RD)
    wire        alu_fetch = (st == S_FETCH);
    wire [7:0]  daa_cor = {(a >= 8'hA0 || cc[0] || (a >= 8'h90 && a[3:0] >= 4'hA)) ? 4'h6 : 4'h0,
                           (a[3:0] >= 4'hA || cc[5]) ? 4'h6 : 4'h0};
    wire [1:0]  alu_fam = alu_fetch ? ((Dq == 8'h19) ? 2'd2 : 2'd1)
                                    : ((kind == K_ALU8) ? 2'd0 : 2'd1);
    wire [3:0]  alu_f   = alu_fetch ? Dq[3:0] : op[3:0];
    wire [7:0]  alu_l   = alu_fetch ? a : (op[6] ? b : a);
    wire [7:0]  alu_d   = alu_fetch ? ((Dq == 8'h19) ? daa_cor : (Dq[4] ? b : a)) : Dq;
    wire [15:0] alu_o   = alu(alu_fam, alu_f, alu_l, alu_d, cc);
    wire        br_t    = brcond(op[3:0], cc);

    // The one 16-bit adder: indexed addresses and register updates, branch
    // targets, the walking peeks, ABX and the 16-bit arithmetic -- each in
    // its own state, so they share it
    function [15:0] ireg(input [1:0] r, input [15:0] rx, input [15:0] ry, input [15:0] ru,
                         input [15:0] rs);
        case (r) 2'd0: ireg = rx; 2'd1: ireg = ry; 2'd2: ireg = ru; default: ireg = rs; endcase
    endfunction
    wire [15:0] ixreg = ireg((st == S_IDX) ? Dq[6:5] : pb[6:5], x, y, u, s);
    wire [15:0] t16w  = {w[15:8], Dq};                   // a 16-bit operand arriving
    wire [15:0] sx8   = {{8{Dq[7]}}, Dq};
    reg  [15:0] w16l, idx_off, add_a, add_b;
    reg         add_ci;
    wire        w16sub = !(w16op == W_ADDD || w16op == W_XADDD || w16op == W_XADDU);
    always @* begin
        case (w16op)
            W_SUBD, W_ADDD, W_CMPD, W_XADDD: w16l = {a, b};
            W_CMPY:  w16l = y;
            W_CMPU:  w16l = u;
            W_CMPS:  w16l = s;
            W_XADDU: w16l = u | 16'hFF00;
            default: w16l = x;
        endcase
        if (!Dq[7]) idx_off = {{11{Dq[4]}}, Dq[4:0]};
        else case (Dq[3:0])
            4'h0: idx_off = 16'd1;          4'h1: idx_off = 16'd2;
            4'h2: idx_off = 16'hFFFF;       4'h3: idx_off = 16'hFFFE;
            4'h5: idx_off = {{8{b[7]}}, b};
            4'h6, 4'h7: idx_off = {{8{a[7]}}, a};
            4'hB: idx_off = {a, b};
            default: idx_off = 16'd0;
        endcase
        add_ci = 1'b0;
        case (st)
            S_FETCH: begin add_a = x; add_b = {8'd0, b}; end                    // ABX
            S_IDX:   begin add_a = ixreg; add_b = idx_off; end
            S_IX8:   begin add_a = pb[2] ? pc1 : ixreg; add_b = sx8; end
            S_IX16L: begin add_a = (pb[3:0] == 4'hF) ? 16'd0 : (pb[2] ? pc1 : ixreg); add_b = t16w; end
            S_PK:    begin add_a = pc; add_b = {14'd0, pkinc ? pko + 2'd1 : pko}; end
            S_RD:    begin add_a = pc1; add_b = sx8; end                         // branch, BSR
            S_RDL:   if (kind == K_W16) begin
                         add_a = w16l; add_b = w16sub ? ~t16w : t16w; add_ci = w16sub;
                     end else begin add_a = pc1; add_b = t16w; end
            default: begin add_a = pc; add_b = 16'd0; end
        endcase
    end
    wire [16:0] sum = {1'b0, add_a} + {1'b0, add_b} + {16'd0, add_ci};

    wire [15:0] ea1 = ea + 16'd1;
    // the stack pointer: S or U, down for a push, up for a pull -- both fixed
    // when the instruction is decoded, so neither changes under it
    wire        spdec = (kind == K_PSH) || (kind == K_BSR) || (kind == K_LBSR) ||
                        (kind == K_SWI) || (kind == K_CWAI);
    wire [15:0] spsel = stk ? u : s;
    wire [15:0] spnx  = spsel + (spdec ? 16'hFFFF : 16'h0001);

    // ======================================================================
    // TFR and EXG: one register read and one register write
    // ======================================================================
    // The read: in the postbyte cycle the source, as the 6809 drives it onto
    // its 16-bit bus (an 8-bit one as $FF:r, CC and DP as r:r); afterwards,
    // EXG's destination, whose 8-bit registers all read $FF:r.
    wire [3:0] xf_nib = (st == S_RD) ? Dq[7:4] : pb[3:0];
    reg  [15:0] xf_val;
    always @* case (xf_nib)
        4'h0: xf_val = {a, b};   4'h1: xf_val = x;   4'h2: xf_val = y;   4'h3: xf_val = u;
        4'h4: xf_val = s;        4'h5: xf_val = (st == S_RD) ? pc1 : pc;   // past the postbyte
        4'h8: xf_val = {8'hFF, a}; 4'h9: xf_val = {8'hFF, b};
        4'hA: xf_val = (st == S_RD) ? {cc, cc} : {8'hFF, cc};
        4'hB: xf_val = (st == S_RD) ? {dp, dp} : {8'hFF, dp};
        default: xf_val = 16'hFFFF;
    endcase
    // the write, of W, into the register a nibble names
    task rput(input [3:0] n, input [15:0] v);
        case (n)
            4'h0: {an, bn} = v;   4'h1: xn = v;   4'h2: yn = v;   4'h3: un = v;
            4'h4: sn = v;         4'h5: pcn = v;
            4'h8: an = v[7:0];    4'h9: bn = v[7:0];
            4'hA: ccn = v[7:0];   4'hB: dpn = v[7:0];
            default: ;
        endcase
    endtask
    reg       put_en;
    reg [3:0] put_nib;

    // what the cycle's work asks for next, each done ONCE at the end of the
    // e_fall block, in this order: a continuation, the effective address
    // being ready, a finished push/pull, the next push/pull byte, the end of
    // the instruction.  Calling these where they are needed would inline a
    // copy of each at every call site.
    reg       ck_v, do_ea, pd_v, do_push, do_pull, do_fin;
    reg [4:0] ck;
    reg [2:0] pd;

    // ======================================================================
    // Setting up the next cycle
    // ======================================================================
    task bus_rd(input [4:0] state, input [15:0] adr);
        begin stn = state; addrn = adr; rnwn = 1'b1; end
    endtask
    task bus_wr(input [4:0] state, input [15:0] adr, input [7:0] dat);
        begin stn = state; addrn = adr; rnwn = 1'b0; doutn = dat; end
    endtask
    task dummies(input [3:0] n, input [4:0] c);
        begin ndn = n; nxtn = c; bus_rd(S_NX, 16'hFFFF); end
    endtask
    task peeks(input [1:0] n, input walk, input [4:0] c);
        begin npn = n; pkon = 2'd0; pkincn = walk; nxtn = c; bus_rd(S_PK, pcn); end
    endtask
    task stack_rd(input [4:0] c);           // a "don't care" read at the stack
        begin nxtn = c; bus_rd(S_DRD, spsel); end
    endtask

    // Push PC, U/S, Y, X, DP, B, A, CC -- a word low byte first, each byte at
    // --SP.  Pull the other way round, a word high byte first, each at SP++.
    task push_now;
        reg [15:0] sp, v; reg [7:0] d;
        begin
            sp = spnx;
            casez (mskn)
                8'b1???_????: v = pcn;
                8'b01??_????: v = stk ? sn : un;
                8'b001?_????: v = yn;
                default:      v = xn;
            endcase
            if (mskn[7:4] != 4'd0) begin
                d = hiphn ? v[15:8] : v[7:0];
                if (hiphn) casez (mskn)
                    8'b1???_????: mskn[7] = 1'b0;
                    8'b01??_????: mskn[6] = 1'b0;
                    8'b001?_????: mskn[5] = 1'b0;
                    default:      mskn[4] = 1'b0;
                endcase
                hiphn = ~hiphn;
            end else casez (mskn[3:0])
                4'b1???: begin d = dpn; mskn[3] = 1'b0; end
                4'b01??: begin d = bn;  mskn[2] = 1'b0; end
                4'b001?: begin d = an;  mskn[1] = 1'b0; end
                default: begin d = ccn; mskn[0] = 1'b0; end
            endcase
            if (stk) un = sp; else sn = sp;
            bus_wr(S_PSH, sp, d);
        end
    endtask
    task pull_now;
        reg [15:0] sp;
        begin
            if (stk) un = spnx; else sn = spnx;
            bus_rd(S_PUL, spsel);
        end
    endtask

    // ---- the end of an instruction: the next opcode fetch, which is where
    // HALT and the interrupts are looked at (S_FETCH) ----------------------
    task finish_now;
        begin pgn = 2'd0; bus_rd(S_FETCH, pcn); end
    endtask

    // CWAI: take an interrupt that is ready, straight to its vector
    task cwai_try(output t);
        begin
            t = 1'b1;
            if (nmi_pend) begin
                pendn = 1'b0;
                vmskn = 2'b11; ean = 16'hFFFC;
            end else if (!ccn[6] && f_lat) begin
                vmskn = 2'b11; ean = 16'hFFF6;
            end else if (!ccn[4] && i_lat) begin
                vmskn = 2'b01; ean = 16'hFFF8;
            end else
                t = 1'b0;
            if (t) begin
                ccn = ccn | {1'b0, vmskn[1], 1'b0, vmskn[0], 4'd0};
                bus_rd(S_VH, ean);
            end
        end
    endtask

    // ---- the effective address is ready ----------------------------------
    task ea_done_now;
        begin
            case (kind)
                K_RMW, K_ALU8: begin srcn = 1'b0; bus_rd(S_RD, ean); end
                K_JMP:  begin pcn = ean; do_fin = 1'b1; end
                K_ST8: begin
                    t8 = op[6] ? bn : an;
                    ccn[3] = t8[7]; ccn[2] = (t8 == 8'd0); ccn[1] = 1'b0;
                    bus_wr(S_WR, ean, t8);
                end
                K_W16:  begin srcn = 1'b0; bus_rd(S_RDH, ean); end
                K_ST16: begin
                    case ({pg == 2'd2, op[6], op[1]})
                        3'b010:  v16 = {an, bn};    // STD
                        3'b011:  v16 = un;          // STU
                        3'b101:  v16 = yn;          // STY
                        3'b111:  v16 = sn;          // STS
                        default: v16 = xn;          // STX
                    endcase
                    wn = v16;
                    ccn[3] = v16[15]; ccn[2] = (v16 == 16'd0); ccn[1] = 1'b0;
                    bus_wr(S_WRH, ean, v16[15:8]);
                end
                K_BSR:  begin nxtn = C_JSR; bus_rd(S_DRD, ean); end   // JSR
                K_LEA: begin
                    case (op[1:0])
                        2'd0: begin xn = ean; ccn[2] = (ean == 16'd0); end
                        2'd1: begin yn = ean; ccn[2] = (ean == 16'd0); end
                        2'd2: sn = ean;
                        default: un = ean;
                    endcase
                    dummies(4'd1, C_END);
                end
                default: do_fin = 1'b1;
            endcase
        end
    endtask

    // ---- a finished push or pull ---------------------------------------------
    task pdone_now(input [2:0] p);
        begin
            case (p)
                P_VECD:  dummies(4'd1, C_VH);
                P_CWAI:  dummies(4'd1, C_CWAI2);
                P_JDONE: begin pcn = ean; do_fin = 1'b1; end
                P_PULDN: stack_rd(C_END);
                P_RTS:   dummies(4'd1, C_END);
                P_RTI: begin
                    mskn = ccn[7] ? 8'hFE : 8'h80; hiphn = 1'b0; pdonen = P_PULDN;
                    do_pull = 1'b1;
                end
                default: do_fin = 1'b1;
            endcase
        end
    endtask

    // ---- continuations ------------------------------------------------------------
    task cont_now(input [4:0] c);
        begin
            case (c)
                C_END:   do_fin = 1'b1;
                C_EA:    do_ea = 1'b1;
                C_IXT:   if (ndn != 4'd0) dummies(ndn, C_IXI);
                         else if (indn) begin indn = 1'b0; bus_rd(S_INDH, ean); end
                         else do_ea = 1'b1;
                C_IXI:   if (indn) begin indn = 1'b0; bus_rd(S_INDH, ean); end
                         else do_ea = 1'b1;
                C_WR8:   bus_wr(S_WR, ean, wn[7:0]);
                C_STK:   begin
                    // an NMI is cleared at the end of its second read at PC,
                    // and an edge seen in that same cycle is lost with it
                    if (itypen == I_NMI) pendn = 1'b0;
                    hiphn = 1'b0; stkn = 1'b0; dummies(4'd1, C_PSHGO);
                end
                C_PSHGO: if (mskn == 8'd0) begin pd_v = 1'b1; pd = pdonen; end else do_push = 1'b1;
                C_VH:    begin
                    ccn = ccn | {1'b0, vmskn[1], 1'b0, vmskn[0], 4'd0};
                    bus_rd(S_VH, ean);
                end
                C_CWAI2: begin
                    cwai_try(taken);
                    if (!taken) bus_rd(S_CWAIW, 16'hFFFF);
                end
                C_JSR:   dummies(4'd1, C_JPSH);
                C_JPSH:  begin hiphn = 1'b0; stkn = 1'b0; mskn = 8'h80; pdonen = P_JDONE; do_push = 1'b1; end
                C_PSHPK: stack_rd(C_PSHGO);
                C_PULGO: if (mskn == 8'd0) begin pd_v = 1'b1; pd = pdonen; end else begin hiphn = 1'b0; do_pull = 1'b1; end
                C_BSR:   begin nxtn = C_JSR; bus_rd(S_DRD, ean); end
                C_SYNC:  bus_rd(S_SYNCW, 16'hFFFF);
                C_D1END: dummies(4'd1, C_END);
                C_D9END: dummies(4'd9, C_END);
                // TFR: the destination now; EXG: the destination, keeping
                // its old value in W, then the source one cycle later
                C_XF1: begin
                    put_en = 1'b1; put_nib = pb[3:0];
                    if (kind == K_TFR) dummies(4'd3, C_END);
                    else begin wn = xf_val; dummies(4'd1, C_XF2); end
                end
                C_XF2: begin put_en = 1'b1; put_nib = pb[7:4]; dummies(4'd4, C_END); end
                default: do_fin = 1'b1;
            endcase
        end
    endtask

    // the first operand cycle of a memory-addressed instruction: mode bits
    // 00 immediate, 01 direct, 10 indexed, 11 extended
    task operand_mode(input [1:0] m, input word);
        case (m)
            2'd0: begin srcn = 1'b1; if (word) bus_rd(S_RDH, pcn); else bus_rd(S_RD, pcn); end
            2'd1: bus_rd(S_DIR, pcn);
            2'd2: bus_rd(S_IDX, pcn);
            default: bus_rd(S_EXTH, pcn);
        endcase
    endtask

    initial begin
        a = 0; b = 0; dp = 0; cc = CC_F | CC_I; x = 0; y = 0; u = 0; s = 16'hFFFD; pc = 0;
        st = S_RST; kind = K_ILL; nxt = C_END; op = 0; pb = 0; msk = 0; pg = 0;
        ea = 0; w = 0; nd = 0; np = 0; pko = 0; pkinc = 0; ind = 0; src = 0;
        stk = 0; hiph = 0; pdone = P_END; vmsk = 0; itype = I_SWI; w16op = 0;
        nmi_armed = 0; nmi_pend = 0;
        i_smp = 0; f_smp = 0; n_smp = 0; h_smp = 0; i_s2 = 0; f_s2 = 0; n_s2 = 0; h_s2 = 0;
        i_lat = 0; f_lat = 0; h_lat = 0;
        ADDR = 16'hFFFE; RnW = 1'b1; DOut = 8'd0;
    end

    // ======================================================================
    // LIC: high in the last cycle of an instruction (data sheet), and -- as
    // mc6809i drives it, which the boot turbo in coco3_top reads -- through
    // an interrupt's stacking and vector fetch, while halted, in SYNC, and
    // in the reset sequence.  coco3_top takes the cycle after one with LIC
    // high as an opcode fetch.
    // ======================================================================
    wire w16ld = (w16op == W_LDX) || (w16op == W_LDD) || (w16op == W_LDU) ||
                 (w16op == W_LDY) || (w16op == W_LDS);
    assign LIC =
        (st == S_NX && nd == 4'd1 && (nxt == C_END ||
                                     (kind == K_JMP && (nxt == C_EA || (nxt == C_IXI && !ind))))) ||
        (st == S_PK && np == 2'd1 && (nxt == C_END || nxt == C_SYNC ||
                                     (kind == K_JMP && nxt == C_IXT && nd == 4'd0 && !ind))) ||
        (st == S_RD && kind == K_ALU8) ||
        (st == S_RDL && kind == K_W16 && w16ld) ||
        (st == S_WR) || (st == S_WRL) ||
        (st == S_PSH && msk == 8'd0 && (pdone == P_END || pdone == P_JDONE)) ||
        (st == S_DRD && (nxt == C_END || (nxt == C_PSHGO && msk == 8'd0))) ||
        // an interrupt's stacking (not SWI's or CWAI's), and every vector
        // fetch from the dead cycle before it to the one after
        (st == S_PSH && pdone == P_VECD && itype != I_SWI) ||
        (st == S_NX && nxt == C_VH) ||
        (st == S_VH) || (st == S_VL) || (st == S_VDEAD) ||
        // the opcode fetch HALT drops, halted, and SYNC
        (st == S_FETCH && pg == 2'd0 && h_lat) ||
        (st == S_HALT) || (st == S_SYNCW) || (st == S_SYNCX);

    // the lines, sampled when Q falls (active high from here on)
    always @(posedge clk)
        if (q_fall) begin
            i_smp <= ~nIRQ; f_smp <= ~nFIRQ; n_smp <= ~nNMI; h_smp <= ~nHALT;
        end

    // ======================================================================
    // The cycle
    // ======================================================================
    always @(posedge clk) begin
        if (e_fall) begin
            an = a; bn = b; dpn = dp; ccn = cc; xn = x; yn = y; un = u; sn = s; pcn = pc;
            stn = st; kindn = kind; nxtn = nxt; opn = op; pbn = pb; mskn = msk; pgn = pg;
            ean = ea; wn = w; ndn = nd; npn = np; pkon = pko; pkincn = pkinc;
            indn = ind; srcn = src; stkn = stk; hiphn = hiph; pdonen = pdone;
            vmskn = vmsk; itypen = itype; w16opn = w16op;
            armedn = nmi_armed; pendn = nmi_pend;
            addrn = ADDR; doutn = DOut; rnwn = 1'b1;
            put_en = 1'b0; put_nib = 4'd0;
            ck_v = 1'b0; ck = C_END; do_ea = 1'b0; pd_v = 1'b0; pd = P_END;
            do_push = 1'b0; do_pull = 1'b0; do_fin = 1'b0;

            // an NMI edge between the last two Q-fall samples
            if (!n_s2 && n_smp && nmi_armed) pendn = 1'b1;

            if (!nRESET) begin
                armedn = 1'b0; pendn = 1'b0;
                bus_rd(S_RST, 16'hFFFE);
            end else case (st)

            S_RST: begin
                // The data sheet only promises DP = 0 and F, I set.  The
                // registers are cleared and S set to $FFFD as well, as the
                // mc6809i core this replaced did, so nothing that reads a
                // register before setting it behaves differently -- and S
                // changing, if it does, arms NMI there too.
                an = 8'd0; bn = 8'd0; xn = 16'd0; yn = 16'd0; un = 16'd0; sn = 16'hFFFD;
                dpn = 8'd0; ccn = CC_F | CC_I;
                ean = 16'hFFFE; bus_rd(S_VH, 16'hFFFE);
            end
            S_VH:    begin wn[15:8] = Dq; bus_rd(S_VL, ea1); end
            S_VL:    begin pcn = {w[15:8], Dq}; bus_rd(S_VDEAD, 16'hFFFF); end
            S_VDEAD: do_fin = 1'b1;
            S_HALT:  if (h_s2) bus_rd(S_HALT, 16'hFFFF); else bus_rd(S_HEXIT, 16'hFFFF);
            S_HEXIT: do_fin = 1'b1;
            S_HCF:   bus_rd(S_HCF, 16'hFFFF);

            S_PK: begin
                npn = np - 2'd1;
                if (npn != 2'd0) begin
                    if (pkinc) pkon = pko + 2'd1;
                    bus_rd(S_PK, sum[15:0]);
                end else begin ck_v = 1'b1; ck = nxt; end
            end
            S_NX: begin
                ndn = nd - 4'd1;
                if (ndn != 4'd0) bus_rd(S_NX, 16'hFFFF);
                else begin ck_v = 1'b1; ck = nxt; end
            end
            S_DRD: begin ck_v = 1'b1; ck = nxt; end

            // ---------------- the opcode ----------------
            S_FETCH: if (pg == 2'd0 && h_lat) begin
                // HALT: this fetch is dropped, and PC stays
                bus_rd(S_HALT, 16'hFFFF);
            end else if (pg == 2'd0 && (nmi_pend || (!ccn[6] && f_lat) || (!ccn[4] && i_lat))) begin
                // an interrupt: this read at PC was the first of its
                // sequence; the second, then $FFFF and the stacking
                if (nmi_pend) begin
                    itypen = I_NMI; ccn = ccn | CC_E; mskn = 8'hFF; vmskn = 2'b11; ean = 16'hFFFC;
                end else if (!ccn[6] && f_lat) begin
                    itypen = I_FIRQ; ccn = ccn & ~CC_E; mskn = 8'h81; vmskn = 2'b11; ean = 16'hFFF6;
                end else begin
                    itypen = I_IRQ; ccn = ccn | CC_E; mskn = 8'hFF; vmskn = 2'b01; ean = 16'hFFF8;
                end
                pdonen = P_VECD; kindn = K_SWI; stkn = 1'b0;
                peeks(2'd1, 1'b0, C_STK);
            end else begin
                pcn = pc1;
                opn = Dq;
                if (Dq == 8'h10 || Dq == 8'h11) begin
                    if (pg == 2'd0) pgn = Dq[0] ? 2'd3 : 2'd2;
                    bus_rd(S_FETCH, pcn);
                end else begin
                    kindn = decode(pg, Dq);
                    w16opn = w16sel(pg, Dq);
                    stkn = (kindn == K_PSH || kindn == K_PUL) && Dq[1];
                    case (kindn)
                        K_RMW, K_JMP: case (Dq[7:4])
                            4'h4: begin ccn = alu_o[15:8]; an = alu_o[7:0]; peeks(2'd1, 1'b0, C_END); end
                            4'h5: begin ccn = alu_o[15:8]; bn = alu_o[7:0]; peeks(2'd1, 1'b0, C_END); end
                            4'h0: bus_rd(S_DIR, pcn);
                            4'h6: bus_rd(S_IDX, pcn);
                            default: bus_rd(S_EXTH, pcn);
                        endcase
                        K_NOP:  peeks(2'd1, 1'b0, C_END);
                        K_SYNC: peeks(2'd1, 1'b0, C_SYNC);
                        K_HCF:  bus_rd(S_HCF, 16'hFFFF);
                        K_LBRA, K_LBSR, K_LBCC: begin srcn = 1'b1; bus_rd(S_RDH, pcn); end
                        K_CCSH, K_STI: begin srcn = 1'b0; bus_rd(S_RD, pcn); end
                        K_DAA:  begin ccn = alu_o[15:8]; an = alu_o[7:0]; peeks(2'd1, 1'b0, C_END); end
                        K_SEX: begin
                            an = {8{bn[7]}};
                            ccn[3] = bn[7]; ccn[2] = (bn == 8'd0);
                            peeks(2'd1, 1'b0, C_END);
                        end
                        K_ABX:  begin xn = sum[15:0]; peeks(2'd1, 1'b0, C_D1END); end
                        K_MUL: begin
                            t16 = an * bn;
                            an = t16[15:8]; bn = t16[7:0];
                            ccn[2] = (t16 == 16'd0); ccn[0] = t16[7];
                            peeks(2'd1, 1'b0, C_D9END);
                        end
                        K_RTS:  begin mskn = 8'h80; stkn = 1'b0; pdonen = P_RTS;
                                      peeks(2'd1, 1'b0, C_PULGO); end
                        K_RTI:  begin mskn = 8'h01; stkn = 1'b0; pdonen = P_RTI;
                                      peeks(2'd1, 1'b0, C_PULGO); end
                        K_SWI: begin
                            // 3F SWI (sets F, I), 103F SWI2, 113F SWI3.  3E and
                            // its page 2/3 forms are undefined: E is left alone,
                            // and they vector through $FFFE, $FFF4 and $FFF6.
                            if (Dq[0]) ccn = ccn | CC_E;
                            vmskn = (Dq[0] && pg == 2'd0) ? 2'b11 : 2'b00;
                            ean   = Dq[0] ? ((pg == 2'd0) ? 16'hFFFA : (pg == 2'd2) ? 16'hFFF4 : 16'hFFF2)
                                         : ((pg == 2'd0) ? 16'hFFFE : (pg == 2'd2) ? 16'hFFF4 : 16'hFFF6);
                            itypen = I_SWI; mskn = 8'hFF; pdonen = P_VECD;
                            peeks(2'd1, 1'b0, C_STK);
                        end
                        K_CCOP, K_CWAI, K_EXG, K_TFR, K_PSH, K_PUL, K_BRA:
                            begin srcn = 1'b1; bus_rd(S_RD, pcn); end
                        K_BSR:  if (Dq == 8'h8D) begin srcn = 1'b1; bus_rd(S_RD, pcn); end
                                else operand_mode(Dq[5:4], 1'b0);
                        K_LEA:  bus_rd(S_IDX, pcn);
                        K_ALU8, K_ST8:  operand_mode(Dq[5:4], 1'b0);
                        K_W16, K_ST16:  operand_mode(Dq[5:4], 1'b1);
                        default: dummies(4'd1, C_END);          // K_ILL
                    endcase
                end
            end

            // ---------------- addressing ----------------
            S_DIR:  begin pcn = pc1; ean = {dp, Dq}; dummies(4'd1, C_EA); end
            S_EXTH: begin pcn = pc1; ean[15:8] = Dq; bus_rd(S_EXTL, pcn); end
            S_EXTL: begin pcn = pc1; ean[7:0] = Dq; dummies(4'd1, C_EA); end

            S_IDX: begin
                pcn = pc1;
                pbn = Dq;
                indn = Dq[7] & Dq[4];
                ndn = 4'd0; npn = 2'd1;
                t16 = ixreg;                        // the register afterwards
                if (!Dq[7]) begin
                    ean = sum[15:0]; indn = 1'b0; ndn = 4'd1;
                end else case (Dq[3:0])
                    4'h0: begin ean = ixreg;   t16 = sum[15:0]; ndn = 4'd2; end
                    4'h1: begin ean = ixreg;   t16 = sum[15:0]; ndn = 4'd3; end
                    4'h2: begin ean = sum[15:0]; t16 = sum[15:0]; ndn = 4'd2; end
                    4'h3: begin ean = sum[15:0]; t16 = sum[15:0]; ndn = 4'd3; end
                    4'h4: ean = ixreg;
                    4'h5, 4'h6, 4'h7: begin ean = sum[15:0]; ndn = 4'd1; end
                    4'hA: begin ean = pc1 | 16'h00FF; ndn = 4'd3; end
                    4'hB: begin ean = sum[15:0]; npn = 2'd3; ndn = 4'd2; end
                    4'hE: begin ean = 16'hFFFF; ndn = 4'd4; end
                    default: ;                      // 8, 9, C, D, F: offset bytes first
                endcase
                case (Dq[6:5])
                    2'd0: xn = t16; 2'd1: yn = t16; 2'd2: un = t16;
                    default: sn = t16;
                endcase
                if (Dq[7] && (Dq[3:0] == 4'h8 || Dq[3:0] == 4'hC))
                    bus_rd(S_IX8, pcn);
                else if (Dq[7] && (Dq[3:0] == 4'h9 || Dq[3:0] == 4'hD || Dq[3:0] == 4'hF))
                    bus_rd(S_IX16H, pcn);
                else begin
                    pkon = 2'd0; pkincn = 1'b1; nxtn = C_IXT;
                    bus_rd(S_PK, pcn);
                end
            end
            S_IX8: begin
                pcn = pc1;
                ean = sum[15:0];
                dummies(4'd1, C_IXI);
            end
            S_IX16H: begin pcn = pc1; wn[15:8] = Dq; bus_rd(S_IX16L, pcn); end
            S_IX16L: begin
                pcn = pc1;
                ean = sum[15:0];
                case (pb[3:0])
                    4'h9:    ndn = 4'd2;
                    4'hD:    ndn = 4'd3;
                    default: ndn = 4'd0;
                endcase
                npn = 2'd1; pkon = 2'd0; pkincn = 1'b0; nxtn = C_IXT;
                bus_rd(S_PK, pcn);
            end
            S_INDH: begin wn[15:8] = Dq; bus_rd(S_INDL, ea1); end
            S_INDL: begin ean = {w[15:8], Dq}; dummies(4'd1, C_EA); end

            // ---------------- operands ----------------
            S_RD: begin
                if (src) pcn = pc1;
                case (kind)
                    K_ALU8: begin
                        if (op[3:0] != 4'h1 && op[3:0] != 4'h5) begin
                            if (op[6]) bn = alu_o[7:0]; else an = alu_o[7:0];
                        end
                        ccn = alu_o[15:8];
                        do_fin = 1'b1;
                    end
                    K_RMW: begin
                        ccn = alu_o[15:8]; wn[7:0] = alu_o[7:0];
                        if (op[3:0] == 4'hD) dummies(4'd2, C_END);
                        else                 dummies(4'd1, C_WR8);
                    end
                    K_BRA: begin
                        if (br_t) pcn = sum[15:0];
                        dummies(4'd1, C_END);
                    end
                    K_BSR: begin            // BSR: the offset
                        ean = sum[15:0];
                        dummies(4'd1, C_BSR);
                    end
                    K_CCOP: begin           // 1A ORCC, 1C ANDCC, undefined 38 ANDCC
                        if (op == 8'h1A) ccn = ccn | Dq; else ccn = ccn & Dq;
                        peeks(2'd1, 1'b0, (op == 8'h38) ? C_D1END : C_END);
                    end
                    K_CWAI: begin
                        ccn = (ccn & Dq) | CC_E;
                        mskn = 8'hFF; pdonen = P_CWAI; itypen = I_SWI;
                        peeks(2'd1, 1'b0, C_STK);
                    end
                    K_TFR, K_EXG: begin
                        pbn = Dq; wn = xf_val;
                        dummies(4'd1, C_XF1);
                    end
                    K_PSH: begin
                        mskn = Dq; stkn = op[1]; hiphn = 1'b0; pdonen = P_END;
                        dummies(4'd2, C_PSHPK);
                    end
                    K_PUL: begin
                        mskn = Dq; stkn = op[1]; pdonen = P_PULDN;
                        dummies(4'd2, C_PULGO);
                    end
                    K_CCSH: begin           // undefined 18: CC = (CC & data) << 1, V |= N
                        t8 = (ccn & Dq) << 1;
                        t8[1] = t8[1] | t8[3];
                        ccn = t8;
                        dummies(4'd1, C_END);
                    end
                    K_STI: begin            // undefined STX/STU immediate
                        pcn = pc1;
                        ccn[3] = 1'b1; ccn[2] = 1'b0; ccn[1] = 1'b0;
                        bus_wr(S_WR, pcn, op[6] ? un[7:0] : xn[7:0]);
                    end
                    default: do_fin = 1'b1;
                endcase
            end
            S_RDH: begin
                if (src) pcn = pc1;
                wn[15:8] = Dq;
                bus_rd(S_RDL, src ? pcn : ea1);
            end
            S_RDL: begin
                if (src) pcn = pc1;
                t16 = {w[15:8], Dq};
                case (kind)
                    K_W16: case (w16op)
                        W_LDX, W_LDD, W_LDU, W_LDY, W_LDS: begin
                            case (w16op)
                                W_LDX: xn = t16; W_LDD: {an, bn} = t16; W_LDU: un = t16;
                                W_LDY: yn = t16; default: sn = t16;
                            endcase
                            ccn[3] = t16[15]; ccn[2] = (t16 == 16'd0); ccn[1] = 1'b0;
                            do_fin = 1'b1;
                        end
                        default: begin
                            ccn[3] = sum[15]; ccn[2] = (sum[15:0] == 16'd0);
                            ccn[1] = (add_a[15] == add_b[15]) && (sum[15] != add_a[15]);
                            ccn[0] = sum[16] ^ w16sub;
                            if (w16op == W_SUBD || w16op == W_ADDD) {an, bn} = sum[15:0];
                            dummies(4'd1, C_END);
                        end
                    endcase
                    K_LBRA: begin pcn = sum[15:0]; dummies(4'd2, C_END); end
                    K_LBSR: begin ean = sum[15:0]; dummies(4'd2, C_BSR); end
                    default: begin          // K_LBCC
                        if (br_t) begin pcn = sum[15:0]; dummies(4'd2, C_END); end
                        else dummies(4'd1, C_END);
                    end
                endcase
            end
            S_WR:  begin if (kind == K_STI) pcn = pc1; do_fin = 1'b1; end
            S_WRH: bus_wr(S_WRL, ea1, w[7:0]);
            S_WRL: do_fin = 1'b1;

            S_PSH: if (mskn == 8'd0) begin pd_v = 1'b1; pd = pdonen; end else do_push = 1'b1;
            S_PUL: begin
                casez (msk)
                    8'b????_???1: begin ccn = Dq; mskn[0] = 1'b0; end
                    8'b????_??10: begin an = Dq;  mskn[1] = 1'b0; end
                    8'b????_?100: begin bn = Dq;  mskn[2] = 1'b0; end
                    8'b????_1000: begin dpn = Dq; mskn[3] = 1'b0; end
                    8'b???1_0000: begin if (!hiph) xn[15:8] = Dq; else begin xn[7:0] = Dq; mskn[4] = 1'b0; end
                                        hiphn = ~hiph; end
                    8'b??10_0000: begin if (!hiph) yn[15:8] = Dq; else begin yn[7:0] = Dq; mskn[5] = 1'b0; end
                                        hiphn = ~hiph; end
                    8'b?100_0000: begin
                        if (stk) begin
                            if (!hiph) sn[15:8] = Dq; else begin sn[7:0] = Dq; mskn[6] = 1'b0; end
                        end else begin
                            if (!hiph) un[15:8] = Dq; else begin un[7:0] = Dq; mskn[6] = 1'b0; end
                        end
                        hiphn = ~hiph;
                    end
                    default: begin if (!hiph) pcn[15:8] = Dq; else begin pcn[7:0] = Dq; mskn[7] = 1'b0; end
                                   hiphn = ~hiph; end
                endcase
                if (mskn != 8'd0) do_pull = 1'b1; else begin pd_v = 1'b1; pd = pdonen; end
            end

            // SYNC wakes on any interrupt, masked or not, and HALT is only
            // looked at by the fetch it wakes into
            S_SYNCW: if (nmi_pend | f_lat | i_lat) bus_rd(S_SYNCX, 16'hFFFF);
                     else bus_rd(S_SYNCW, 16'hFFFF);
            S_SYNCX: do_fin = 1'b1;
            S_CWAIW: begin
                cwai_try(taken);
                if (!taken) bus_rd(S_CWAIW, 16'hFFFF);
            end
            default: bus_rd(S_HCF, 16'hFFFF);
            endcase

            if (ck_v)    cont_now(ck);
            if (do_ea)   ea_done_now;
            if (pd_v)    pdone_now(pd);
            if (do_push) push_now;
            if (do_pull) pull_now;
            if (do_fin)  finish_now;

            if (put_en) rput(put_nib, w);

            // NMI is armed by any change to S (and disarmed by RESET)
            if (nRESET && sn != s) armedn = 1'b1;

            a <= an; b <= bn; dp <= dpn; cc <= ccn; x <= xn; y <= yn; u <= un; s <= sn; pc <= pcn;
            st <= stn; kind <= kindn; nxt <= nxtn; op <= opn; pb <= pbn; msk <= mskn; pg <= pgn;
            ea <= ean; w <= wn; nd <= ndn; np <= npn; pko <= pkon; pkinc <= pkincn;
            ind <= indn; src <= srcn; stk <= stkn; hiph <= hiphn; pdone <= pdonen;
            vmsk <= vmskn; itype <= itypen; w16op <= w16opn;
            nmi_armed <= armedn; nmi_pend <= pendn;
            i_s2 <= i_smp; f_s2 <= f_smp; n_s2 <= n_smp; h_s2 <= h_smp;
            i_lat <= i_s2; f_lat <= f_s2; h_lat <= h_s2;
            ADDR <= addrn; RnW <= rnwn; DOut <= doutn;
        end
    end
endmodule

`default_nettype wire
