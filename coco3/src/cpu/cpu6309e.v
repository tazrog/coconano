// cpu6309e -- an HD6309E for the CoCo 3 Nano's 6309 edition.
//
// Copyright (C) 2026 the CoCo Nano project.  GNU GPL v3 -- see LICENSES/GPL-3.0.txt.
//
// cpu6809e.v with the Hitachi 6309's additions, written the same way: one
// state per bus cycle, everything on `e_fall`, blocking "next" copies of the
// registers worked on in order and committed at the end.
//
// What the 6309 adds, all here:
//   - the registers E and F (W = E:F, Q = D:W), V, and MD: native mode (NM),
//     FIRQ-stacks-all (FM), and the illegal-instruction and divide-by-zero
//     flags (IL, /0)
//   - native mode's cycle counts, and E and F stacked by interrupts, SWIs,
//     CWAI and the traps when NM is set (and pulled by RTI)
//   - the new instructions: AIM OIM EIM TIM; SEXW; LDQ STQ; the D and W
//     inherent ops; ADDR ADCR SUBR SBCR ANDR ORR EORR CMPR; PSHSW PULSW
//     PSHUW PULUW; SUBW CMPW ADDW SBCD ANDD BITD EORD ADCD ORD LDW STW; the
//     E and F ops; BAND BIAND BOR BIOR BEOR BIEOR LDBT STBT; TFM in all four
//     forms; BITMD LDMD; DIVD DIVQ MULD
//   - the indexed modes on W (,W  n16,W  ,W++  ,--W and their indirect
//     forms) and the E, F and W offsets
//   - TFR and EXG with W, V, E, F and the zero registers, by the 6309's own
//     rules (an 8-bit register reads as r:r)
//   - every opcode the 6309 does not define traps through $FFF0, with IL set
//
// The reference is XRoar's hd6309.c (Ciaran Anscomb; GPL v3+), which follows
// Hitachi's data sheet, David Banks' (hoglet67) measurements of real parts
// and Tim Lindner's fuzzing; sim/cpu/ref6309 runs it as a bus-cycle oracle and
// sim/cpu/lockstep6309.py compares this core against it.
//
// Where this core does NOT follow XRoar, deliberately:
//   - In emulation mode every bus cycle is cpu6809e's -- the MC6809E data
//     sheet's, which the CoCo 3 core was calibrated on.  So inherent TST is
//     two cycles, not XRoar's three (and TSTE/TSTF three, native one fewer),
//     and some dummy cycles read an address where XRoar reads $FFFF.
//   - The internal "M" register hoglet67 found is not kept: ADDR and its
//     kind with DP as a 16-bit source read DP:00, not DP:M.
//   - MULD sets Z from the upper half of the result (XRoar sets N there,
//     which reads as a typo for Z).
//
// LIC is not provided.  FETCH is high for the whole of every page-0 opcode
// fetch -- the one thing coco3_top's boot turbo wanted from LIC.
`default_nettype none

module cpu6309e (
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
    output reg         FETCH        // this cycle is an opcode fetch (page 0)
);

    // The data bus, registered on every clock (see cpu6809e.v)
    reg [7:0] Dq;
    always @(posedge clk) Dq <= D;

    // --- states: what the cycle on the bus is -----------------------------
    localparam [5:0]
        S_RST   = 6'd0,   // RESET held: reads $FFFE
        S_VH    = 6'd1,   // vector high byte
        S_VL    = 6'd2,   // vector low byte
        S_VDEAD = 6'd3,   // the dead cycle after a vector
        S_HALT  = 6'd4,   // halted between instructions
        S_FETCH = 6'd5,   // opcode, or a page 2/3 second byte
        S_PK    = 6'd7,   // "don't care" reads at PC + n
        S_NX    = 6'd8,   // "don't care" reads at $FFFF
        S_DIR   = 6'd9,   // direct address byte
        S_EXTH  = 6'd10,  // extended address
        S_EXTL  = 6'd11,
        S_IDX   = 6'd12,  // indexed postbyte
        S_IX8   = 6'd13,  // indexed 8-bit offset
        S_IX16H = 6'd14,  // indexed 16-bit offset or address
        S_IX16L = 6'd15,
        S_INDH  = 6'd16,  // indirect pointer
        S_INDL  = 6'd17,
        S_RD    = 6'd18,  // 8-bit operand, immediate or postbyte
        S_RDH   = 6'd19,  // 16-bit operand
        S_RDL   = 6'd20,
        S_WR    = 6'd21,  // 8-bit store
        S_WRH   = 6'd22,  // 16-bit store
        S_WRL   = 6'd23,
        S_DRD   = 6'd24,  // "don't care" read at EA: JSR, BSR, the stack
        S_PSH   = 6'd25,  // a byte pushed
        S_PUL   = 6'd26,  // a byte pulled
        S_SYNCW = 6'd27,  // SYNC waiting
        S_SYNCX = 6'd28,  // SYNC's last cycle
        S_HEXIT = 6'd29,  // the cycle after HALT is released
        S_CWAIW = 6'd30,  // CWAI waiting
        S_TFR   = 6'd31,  // TFM: the read
        S_TFN   = 6'd32,  // TFM: the dead cycle
        S_TFW   = 6'd33;  // TFM: the write

    // --- instruction kinds ---------------------------------------------------
    localparam [5:0]
        K_TRAP = 6'd0,  K_RMW  = 6'd1,  K_JMP  = 6'd2,  K_NOP  = 6'd3,
        K_SYNC = 6'd4,  K_SEXW = 6'd5,  K_LBRA = 6'd6,  K_LBSR = 6'd7,
        K_IM   = 6'd8,  K_DAA  = 6'd9,  K_CCOP = 6'd10, K_LBCC = 6'd11,
        K_SEX  = 6'd12, K_EXG  = 6'd13, K_TFR  = 6'd14, K_BRA  = 6'd15,
        K_LEA  = 6'd16, K_PSH  = 6'd17, K_PUL  = 6'd18, K_LDQ  = 6'd19,
        K_RTS  = 6'd20, K_ABX  = 6'd21, K_RTI  = 6'd22, K_CWAI = 6'd23,
        K_MUL  = 6'd24, K_SWI  = 6'd25, K_ALU8 = 6'd26, K_W16  = 6'd27,
        K_BSR  = 6'd28, K_STQ  = 6'd29, K_ST8  = 6'd30, K_ST16 = 6'd31,
        K_R16  = 6'd32, K_RR   = 6'd33, K_PSHW = 6'd34, K_PULW = 6'd35,
        K_BIT  = 6'd36, K_TFM  = 6'd37, K_MD   = 6'd38, K_DIV  = 6'd39,
        K_MULD = 6'd40;
    // K_RMW is the read-modify-write ops on memory and on A, B, E and F.
    // K_IM is AIM, OIM, EIM and TIM.  K_R16 is the D and W inherent ops.
    // K_RR is ADDR and its kind.  K_BSR is BSR, and JSR in every mode.
    // K_W16 is every 16-bit read and compare: `w16op` says which.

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
        C_D9END = 5'd16,  // MUL's dead cycles
        C_XF1   = 5'd17,  // TFR/EXG: write the destination
        C_XF2   = 5'd18,  // EXG: write the source
        C_RR    = 5'd19,  // ADDR and its kind: the work
        C_TFM0  = 5'd20,  // TFM: started
        C_DIV1  = 5'd21,  // DIVD/DIVQ: divide by zero, or the signs
        C_DIV2  = 5'd22,  // range overflow, or the division
        C_DIV3  = 5'd23,  // the result
        C_MUL2  = 5'd24;  // MULD: the result

    // what a finished push or pull goes on to
    localparam [2:0]
        P_END   = 3'd0,   // done
        P_VECD  = 3'd1,   // interrupt/SWI/trap: the dead cycle, then the vector
        P_CWAI  = 3'd2,   // CWAI: a dead cycle, then wait
        P_JDONE = 3'd3,   // JSR/BSR: jump
        P_PULDN = 3'd4,   // PULS/PULU/RTI: the read at the stack
        P_RTS   = 3'd5,   // RTS: a dead cycle
        P_RTI   = 3'd6;   // RTI: CC is in; now the rest

    localparam [1:0] I_SWI = 2'd0, I_NMI = 2'd1, I_FIRQ = 2'd2, I_IRQ = 2'd3;

    localparam [4:0] W_LDX = 5'd0,  W_LDD = 5'd1,  W_LDU = 5'd2,  W_LDY = 5'd3,
                     W_LDS = 5'd4,  W_SUBD = 5'd5, W_ADDD = 5'd6, W_CMPX = 5'd7,
                     W_CMPD = 5'd8, W_CMPY = 5'd9, W_CMPU = 5'd10, W_CMPS = 5'd11,
                     W_LDW = 5'd12, W_SUBW = 5'd13, W_CMPW = 5'd14, W_ADDW = 5'd15,
                     W_SBCD = 5'd16, W_ANDD = 5'd17, W_BITD = 5'd18, W_EORD = 5'd19,
                     W_ADCD = 5'd20, W_ORD = 5'd21;

    localparam [7:0] CC_E = 8'h80, CC_F = 8'h40, CC_I = 8'h10;

    // The push/pull mask, one bit a register, in stacking order from the
    // bottom of the frame: CC A B E F DP X Y U/S PC.  A PSH/PUL postbyte maps
    // onto it with E and F left out.
    localparam [9:0] M_PC = 10'h200, M_CC = 10'h001, M_W = 10'h018,
                     M_ALL9 = 10'h3E7, M_ALL3 = 10'h3FF, M_FIRQ = 10'h201;
    function [9:0] m10(input [7:0] p);
        m10 = {p[7:3], 2'b00, p[2:0]};
    endfunction

    // --- registers ------------------------------------------------------------
    reg [7:0]  a, b, e, f, dp, cc;
    reg [15:0] x, y, u, s, pc, v;
    reg        md_nm, md_fm, md_il, md_d0;
    wire [7:0] md = {md_d0, md_il, 4'd0, md_fm, md_nm};

    reg [5:0]  st, kind;
    reg [4:0]  nxt;
    reg [7:0]  op, pb;
    reg [9:0]  msk;
    reg [1:0]  pg;                // 0, 2 or 3
    reg [15:0] ea, w;
    reg [4:0]  nd;                // dummies left in an S_NX run
    reg [1:0]  np;                // peeks left in an S_PK run
    reg [1:0]  pko;               // the current peek's offset from PC
    reg        pkinc;             // peeks walk PC, PC+1, PC+2
    reg        ind;               // indexed: an indirect pointer follows
    reg        iw;                // indexed on W
    reg        src;               // operand read at PC, PC++ (not at EA)
    reg        stk;               // push/pull through U, not S
    reg        hiph;              // a word's second byte is next; LDQ/STQ: W
    reg [2:0]  pdone;
    reg [1:0]  vmsk;              // CC bits a vector sets: {F, I}
    reg [1:0]  itype;
    reg [4:0]  w16op;
    reg        dv_ns, dv_vs;      // DIVD/DIVQ: dividend, divisor negative
    reg [4:0]  dcnt;              // division steps left

    // interrupt and HALT inputs: sampled at Q's fall, then two stages at E's
    reg i_smp, f_smp, n_smp, h_smp;
    reg i_s2, f_s2, n_s2, h_s2;
    reg i_lat, f_lat, h_lat;
    reg nmi_pend;                 // an NMI edge seen while armed
    reg nmi_armed;                // S has been changed since reset

    // next values
    reg [7:0]  an, bn, en, fn, dpn, ccn;
    reg [15:0] xn, yn, un, sn, pcn, vn;
    reg        nmn, fmn, iln, d0n;
    reg [5:0]  stn, kindn;
    reg [4:0]  nxtn;
    reg [7:0]  opn, pbn;
    reg [9:0]  mskn;
    reg [1:0]  pgn;
    reg [15:0] ean, wn;
    reg [4:0]  ndn;
    reg [1:0]  npn, pkon;
    reg        pkincn, indn, iwn, srcn, stkn, hiphn;
    reg [2:0]  pdonen;
    reg [1:0]  vmskn, itypen;
    reg [4:0]  w16opn;
    reg        nsn, vsn;
    reg [4:0]  dcntn;
    reg        armedn, pendn;
    reg [15:0] addrn;
    reg [7:0]  doutn;
    reg        rnwn;

    // scratch
    reg [15:0] t16, v16;
    reg [7:0]  t8;
    reg        taken, bt, ovf, w16ld, w16lg;

    wire nm = md_nm;
    wire [9:0] m_full = nm ? M_ALL3 : M_ALL9;

    // ======================================================================
    // Decode
    // ======================================================================
    // The read-modify-write low nibbles that exist: NEG COM LSR ROR ASR LSL
    // ROL DEC INC TST CLR
    function rmw_ok(input [3:0] n);
        case (n) 4'h1, 4'h2, 4'h5, 4'hB, 4'hE: rmw_ok = 1'b0; default: rmw_ok = 1'b1; endcase
    endfunction

    function [5:0] decode(input [1:0] p, input [7:0] o);
        begin
            decode = K_TRAP;
            if (p == 2'd0) casez (o)
                8'h01, 8'h02, 8'h05, 8'h0B,
                8'h61, 8'h62, 8'h65, 8'h6B,
                8'h71, 8'h72, 8'h75, 8'h7B:         decode = K_IM;
                8'h0E, 8'h6E, 8'h7E:                decode = K_JMP;
                8'h0?, 8'h4?, 8'h5?, 8'h6?, 8'h7?:  decode = rmw_ok(o[3:0]) ? K_RMW : K_TRAP;
                8'h12:                              decode = K_NOP;
                8'h13:                              decode = K_SYNC;
                8'h14:                              decode = K_SEXW;
                8'h16:                              decode = K_LBRA;
                8'h17:                              decode = K_LBSR;
                8'h19:                              decode = K_DAA;
                8'h1A, 8'h1C:                       decode = K_CCOP;
                8'h1D:                              decode = K_SEX;
                8'h1E:                              decode = K_EXG;
                8'h1F:                              decode = K_TFR;
                8'h2?:                              decode = K_BRA;
                8'h30, 8'h31, 8'h32, 8'h33:         decode = K_LEA;
                8'h34, 8'h36:                       decode = K_PSH;
                8'h35, 8'h37:                       decode = K_PUL;
                8'h39:                              decode = K_RTS;
                8'h3A:                              decode = K_ABX;
                8'h3B:                              decode = K_RTI;
                8'h3C:                              decode = K_CWAI;
                8'h3D:                              decode = K_MUL;
                8'h3F:                              decode = K_SWI;
                8'h8D, 8'h9D, 8'hAD, 8'hBD:         decode = K_BSR;           // BSR, JSR
                8'hCD:                              decode = K_LDQ;
                8'h97, 8'hA7, 8'hB7,
                8'hD7, 8'hE7, 8'hF7:                decode = K_ST8;
                8'h9F, 8'hAF, 8'hBF, 8'hDD, 8'hED,
                8'hFD, 8'hDF, 8'hEF, 8'hFF:         decode = K_ST16;
                8'b1???_0011, 8'b10??_1100,
                8'b11??_1100, 8'b1???_1110:         decode = K_W16;
                8'b1???_0???, 8'b1???_10??:         decode = (o[3:0] == 4'h7) ? K_TRAP : K_ALU8;
                default:                            decode = K_TRAP;
            endcase
            else if (p == 2'd2) casez (o)
                8'h20:                              decode = K_TRAP;
                8'h2?:                              decode = K_LBCC;
                8'h30, 8'h31, 8'h32, 8'h33,
                8'h34, 8'h35, 8'h36, 8'h37:         decode = K_RR;
                8'h38, 8'h3A:                       decode = K_PSHW;
                8'h39, 8'h3B:                       decode = K_PULW;
                8'h3F:                              decode = K_SWI;
                8'h4?:                              decode = rmw_ok(o[3:0]) ? K_R16 : K_TRAP;
                8'h53, 8'h54, 8'h56, 8'h59, 8'h5A,
                8'h5C, 8'h5D, 8'h5F:                decode = K_R16;
                8'h97, 8'hA7, 8'hB7,
                8'h9F, 8'hAF, 8'hBF,
                8'hDF, 8'hEF, 8'hFF:                decode = K_ST16;    // STW STY STS
                8'hDC, 8'hEC, 8'hFC:                decode = K_LDQ;
                8'hDD, 8'hED, 8'hFD:                decode = K_STQ;
                8'hCE, 8'hDE, 8'hEE, 8'hFE:         decode = K_W16;     // LDS
                8'b10??_????: case (o[3:0])
                    4'h7, 4'hD, 4'hF:               decode = K_TRAP;
                    default:                        decode = K_W16;
                endcase
                default:                            decode = K_TRAP;
            endcase
            else casez (o)                          // page 3
                8'h30, 8'h31, 8'h32, 8'h33,
                8'h34, 8'h35, 8'h36, 8'h37:         decode = K_BIT;
                8'h38, 8'h39, 8'h3A, 8'h3B:         decode = K_TFM;
                8'h3C, 8'h3D:                       decode = K_MD;
                8'h3F:                              decode = K_SWI;
                8'h43, 8'h4A, 8'h4C, 8'h4D, 8'h4F,
                8'h53, 8'h5A, 8'h5C, 8'h5D, 8'h5F:  decode = K_RMW;     // E and F
                8'h97, 8'hA7, 8'hB7,
                8'hD7, 8'hE7, 8'hF7:                decode = K_ST8;     // STE STF
                8'b1???_0000, 8'b1???_0001,
                8'b1???_0110, 8'b1???_1011:         decode = K_ALU8;
                8'b10??_0011, 8'b10??_1100:         decode = K_W16;     // CMPU CMPS
                8'b10??_1101, 8'b10??_1110:         decode = K_DIV;
                8'b10??_1111:                       decode = K_MULD;
                default:                            decode = K_TRAP;
            endcase
        end
    endfunction

    function [4:0] w16sel(input [1:0] p, input [7:0] o);
        begin
            if (p == 2'd0) case (o[3:0])
                4'h3:    w16sel = o[6] ? W_ADDD : W_SUBD;
                4'hC:    w16sel = o[6] ? W_LDD : W_CMPX;
                default: w16sel = o[6] ? W_LDU : W_LDX;
            endcase
            else if (p == 2'd2) case (o[3:0])
                4'h0: w16sel = W_SUBW;  4'h1: w16sel = W_CMPW;  4'h2: w16sel = W_SBCD;
                4'h3: w16sel = W_CMPD;  4'h4: w16sel = W_ANDD;  4'h5: w16sel = W_BITD;
                4'h6: w16sel = W_LDW;   4'h8: w16sel = W_EORD;  4'h9: w16sel = W_ADCD;
                4'hA: w16sel = W_ORD;   4'hB: w16sel = W_ADDW;  4'hC: w16sel = W_CMPY;
                default: w16sel = o[6] ? W_LDS : W_LDY;
            endcase
            else w16sel = o[3] ? W_CMPS : W_CMPU;
        end
    endfunction

    // ======================================================================
    // ALU
    // ======================================================================
    // All the 8-bit arithmetic, through ONE adder (cpu6809e.v's, less the
    // 6809's undefined forms).  fam 0: two operand (by low nibble: 0 SUB,
    // 1 CMP, 2 SBC, 4 AND, 5 BIT, 6 LD, 8 EOR, 9 ADC, A OR, B ADD); fam 1:
    // single operand (00-0F, 40-7F by low nibble); fam 2: DAA (l is A, d the
    // correction).  Returns {cc, result}.
    function [15:0] alu(input [1:0] fam, input [3:0] fn_, input [7:0] l, input [7:0] d,
                        input [7:0] c);
        reg [7:0] xx, yy, r, cn; reg ci; reg [8:0] sm;
        begin
            xx = l; yy = d; ci = 1'b0;
            case (fam)
                2'd0: case (fn_)
                    4'h0, 4'h1: begin yy = ~d; ci = 1'b1; end         // SUB, CMP
                    4'h2:       begin yy = ~d; ci = ~c[0]; end        // SBC
                    4'h9:       ci = c[0];                           // ADC
                    default:    ;
                endcase
                2'd1: case (fn_)
                    4'h0:       begin xx = 8'd0; yy = ~d; ci = 1'b1; end  // NEG
                    4'hA:       begin xx = d; yy = 8'hFF; end             // DEC
                    4'hC:       begin xx = d; yy = 8'h00; ci = 1'b1; end  // INC
                    default:    ;
                endcase
                default: ;                                           // DAA: A + d
            endcase
            sm = {1'b0, xx} + {1'b0, yy} + {8'd0, ci};
            cn = c; r = sm[7:0];
            if (fam == 2'd0) case (fn_)
                4'h0, 4'h1, 4'h2: begin cn[1] = (xx[7] == yy[7]) && (sm[7] != xx[7]); cn[0] = ~sm[8]; end
                4'h9, 4'hB: begin cn[5] = l[4] ^ d[4] ^ sm[4];
                                  cn[1] = (xx[7] == yy[7]) && (sm[7] != xx[7]); cn[0] = sm[8]; end
                4'h4, 4'h5: begin r = l & d; cn[1] = 1'b0; end      // AND, BIT
                4'h6:       begin r = d;     cn[1] = 1'b0; end      // LD
                4'h8:       begin r = l ^ d; cn[1] = 1'b0; end      // EOR
                default:    begin r = l | d; cn[1] = 1'b0; end      // A: OR
            endcase
            else if (fam == 2'd1) case (fn_)
                4'h0: begin cn[1] = (xx[7] == yy[7]) && (sm[7] != xx[7]); cn[0] = ~sm[8]; end
                4'h3: begin r = ~d; cn[1] = 1'b0; cn[0] = 1'b1; end            // COM
                4'h4: begin r = {1'b0, d[7:1]}; cn[0] = d[0]; end              // LSR
                4'h6: begin r = {c[0], d[7:1]}; cn[0] = d[0]; end              // ROR
                4'h7: begin r = {d[7], d[7:1]}; cn[0] = d[0]; end              // ASR
                4'h8: begin r = {d[6:0], 1'b0}; cn[1] = d[7] ^ d[6]; cn[0] = d[7]; end  // LSL
                4'h9: begin r = {d[6:0], c[0]}; cn[1] = d[7] ^ d[6]; cn[0] = d[7]; end  // ROL
                4'hA: cn[1] = (xx[7] == yy[7]) && (sm[7] != xx[7]);           // DEC
                4'hC: cn[1] = (xx[7] == yy[7]) && (sm[7] != xx[7]);           // INC
                4'hD: begin r = d; cn[1] = 1'b0; end                          // TST
                default: begin r = 8'd0; cn[1] = 1'b0; cn[0] = 1'b0; end      // F: CLR
            endcase
            else begin                                                        // DAA
                if (sm[8]) cn[0] = 1'b1;
                cn[1] = r[7] ^ cn[0];
            end
            cn[3] = r[7]; cn[2] = (r == 8'd0);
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
    // Register files as the postbytes name them
    // ======================================================================
    // TFR, EXG and the register-to-register ops number the registers
    // 0 D 1 X 2 Y 3 U 4 S 5 PC 6 W 7 V 8 A 9 B A CC B DP C,D zero E E F F.
    // (Every register a function reads is passed in: a function that reads
    // module registers directly is not re-evaluated by a simulator when they
    // change, only when its arguments do.)
    function [15:0] r16f(input [2:0] n, input [15:0] rd, input [15:0] rx, input [15:0] ry,
                         input [15:0] ru, input [15:0] rs, input [15:0] rpc, input [15:0] rw,
                         input [15:0] rv);
        case (n)
            3'd0: r16f = rd; 3'd1: r16f = rx; 3'd2: r16f = ry; 3'd3: r16f = ru;
            3'd4: r16f = rs; 3'd5: r16f = rpc; 3'd6: r16f = rw; default: r16f = rv;
        endcase
    endfunction
    function [7:0] r8f(input [2:0] n, input [7:0] ra, input [7:0] rb, input [7:0] rcc,
                       input [7:0] rdp, input [7:0] re, input [7:0] rf);
        case (n)
            3'd0: r8f = ra; 3'd1: r8f = rb; 3'd2: r8f = rcc; 3'd3: r8f = rdp;
            3'd6: r8f = re; 3'd7: r8f = rf; default: r8f = 8'd0;
        endcase
    endfunction
    // a 16-bit register 0-7, an 8-bit one 8-F
    `define R16(n) r16f(n, {a, b}, x, y, u, s, pc, {e, f}, v)
    `define R8(n)  r8f(n, a, b, cc, dp, e, f)

    wire [15:0] pc1 = pc + 16'd1;

    // ---- the register read port, by postbyte nibble ----
    // The read: in the postbyte cycle the source; afterwards EXG's
    // destination.  An 8-bit register reads as r:r, a zero register as 0.
    // ... and TFM's pointers: the source as it starts and after each write,
    // the destination in the dead cycle (TFM's registers are all 0-4)
    wire [3:0] xf_nib = (st == S_RD) ? Dq[7:4] :
                        ((st == S_NX && kind == K_TFM) || st == S_TFW) ? pb[7:4] : pb[3:0];
    reg  [15:0] xf_val;
    always @* begin
        if (!xf_nib[3])                xf_val = (xf_nib[2:0] == 3'd5) ? ((st == S_RD) ? pc1 : pc)
                                                                      : `R16(xf_nib[2:0]);
        else if (xf_nib[2:1] == 2'b10) xf_val = 16'd0;
        else                           xf_val = {`R8(xf_nib[2:0]), `R8(xf_nib[2:0])};
    end

    // ======================================================================
    // Shared arithmetic: each used in one place, by one state
    // ======================================================================
    wire [15:0] wreg = {e, f};

    // ---- the register-to-register ops' operands (pb is the postbyte) ----
    // 16-bit: the destination is 0-7; a source of A or B reads D, CC reads
    // 00:CC, DP reads DP:00 (DP:M on a real part), E or F reads W
    wire        rr16  = !pb[3];
    wire [15:0] rr_d16 = xf_val;                               // pb[3:0], 0-7
    wire [7:0]  rr_d8  = xf_val[7:0];                          // 8-F; C, D read 0
    reg  [15:0] rr_s16;
    always @* case (pb[7:4])
        4'h8, 4'h9: rr_s16 = {a, b};
        4'hA:       rr_s16 = {8'd0, cc};
        4'hB:       rr_s16 = {dp, 8'd0};
        4'hC, 4'hD: rr_s16 = 16'd0;
        4'hE, 4'hF: rr_s16 = wreg;
        default:    rr_s16 = `R16(pb[6:4]);
    endcase
    wire [15:0] rr_s8w = `R16(pb[6:4]);
    wire [7:0]  rr_s8 = pb[7] ? `R8(pb[6:4]) : rr_s8w[7:0];   // low byte of a 16-bit one
    wire        rr_sub = (op[2:0] == 3'd2) || (op[2:0] == 3'd3) || (op[2:0] == 3'd7);
    reg  [3:0]  rr_f;                                          // as the 8-bit ALU's fam 0
    always @* case (op[2:0])
        3'd0: rr_f = 4'hB; 3'd1: rr_f = 4'h9; 3'd2: rr_f = 4'h0; 3'd3: rr_f = 4'h2;
        3'd4: rr_f = 4'h4; 3'd5: rr_f = 4'hA; 3'd6: rr_f = 4'h8; default: rr_f = 4'h1;
    endcase
    wire        in_rr = (st == S_NX) && (kind == K_RR);

    // the 8-bit ALU: inherent ops and DAA at the opcode fetch, memory and
    // two-operand ops when their operand arrives (S_RD), AIM and its kind,
    // and the 8-bit register-to-register ops
    wire        alu_fetch = (st == S_FETCH);
    wire [7:0]  daa_cor = {(a >= 8'hA0 || cc[0] || (a >= 8'h90 && a[3:0] >= 4'hA)) ? 4'h6 : 4'h0,
                           (a[3:0] >= 4'hA || cc[5]) ? 4'h6 : 4'h0};
    wire        is_daa = (Dq == 8'h19) && (pg == 2'd0);
    wire [7:0]  ab_op  = (pg == 2'd3) ? (op[6] ? f : e) : (op[6] ? b : a);
    reg  [1:0]  alu_fam;
    reg  [3:0]  alu_f;
    reg  [7:0]  alu_l, alu_d;
    reg  [3:0]  im_f;
    always @* begin
        case (op[3:0]) 4'h1: im_f = 4'hA; 4'h5: im_f = 4'h8; default: im_f = 4'h4; endcase
        if (alu_fetch) begin
            alu_fam = is_daa ? 2'd2 : 2'd1; alu_f = Dq[3:0]; alu_l = a;
            alu_d = is_daa ? daa_cor : (pg == 2'd3) ? (Dq[4] ? f : e) : (Dq[4] ? b : a);
        end else if (in_rr) begin
            alu_fam = 2'd0; alu_f = rr_f; alu_l = rr_d8; alu_d = rr_s8;
        end else if (kind == K_IM) begin
            alu_fam = 2'd0; alu_f = im_f; alu_l = w[7:0]; alu_d = Dq;
        end else begin
            alu_fam = (kind == K_ALU8) ? 2'd0 : 2'd1; alu_f = op[3:0]; alu_l = ab_op; alu_d = Dq;
        end
    end
    wire [15:0] alu_o = alu(alu_fam, alu_f, alu_l, alu_d, cc);
    wire        br_t  = brcond(op[3:0], cc);

    // The one 16-bit adder: indexed addresses and register updates, branch
    // targets, the walking peeks, ABX and the D/W inherent ops, the 16-bit
    // arithmetic, the register-to-register ops and TFM's pointers -- each in
    // its own state, so they share it
    function [15:0] ireg(input [1:0] r, input [15:0] rx, input [15:0] ry, input [15:0] ru,
                         input [15:0] rs);
        case (r) 2'd0: ireg = rx; 2'd1: ireg = ry; 2'd2: ireg = ru; default: ireg = rs; endcase
    endfunction
    // the indexed modes on W: 8F 90 ,W  AF B0 n16,W  CF D0 ,W++  EF F0 ,--W
    wire        iw_now = Dq[7] && ((Dq[3:0] == 4'hF && !Dq[4]) || (Dq[3:0] == 4'h0 && Dq[4]));
    wire [15:0] ixreg = (st == S_IDX) ? (iw_now ? wreg : ireg(Dq[6:5], x, y, u, s))
                                      : (iw ? wreg : ireg(pb[6:5], x, y, u, s));
    wire [15:0] t16w  = {w[15:8], Dq};                   // a 16-bit operand arriving
    wire [15:0] sx8   = {{8{Dq[7]}}, Dq};
    wire [15:0] r16in = Dq[4] ? wreg : {a, b};           // D/W inherent: the operand
    // the D/W inherent op now being fetched: NEG, DEC and INC use the adder
    wire        r16_ng = (Dq[3:0] == 4'h0);
    wire        r16_dc = (Dq[3:0] == 4'hA);
    wire        r16_ic = (Dq[3:0] == 4'hC);
    wire        w16sub = (w16op == W_SUBD) || (w16op == W_CMPX) || (w16op == W_CMPD) ||
                         (w16op == W_CMPY) || (w16op == W_CMPU) || (w16op == W_CMPS) ||
                         (w16op == W_SUBW) || (w16op == W_CMPW) || (w16op == W_SBCD);
    // TFM's pointer steps: 38 +,+  39 -,-  3A +,0  3B 0,+
    wire [15:0] tfm_smod = (op[1:0] == 2'd3) ? 16'd0 : (op[1:0] == 2'd1) ? 16'hFFFF : 16'd1;
    wire [15:0] tfm_dmod = (op[1:0] == 2'd2) ? 16'd0 : (op[1:0] == 2'd1) ? 16'hFFFF : 16'd1;
    reg  [15:0] w16l, idx_off, add_a, add_b;
    reg         add_ci;
    always @* begin
        case (w16op)
            W_SUBD, W_ADDD, W_CMPD, W_SBCD, W_ANDD, W_BITD, W_EORD, W_ADCD, W_ORD:
                     w16l = {a, b};
            W_SUBW, W_CMPW, W_ADDW: w16l = wreg;
            W_CMPY:  w16l = y;
            W_CMPU:  w16l = u;
            W_CMPS:  w16l = s;
            default: w16l = x;
        endcase
        if (!Dq[7]) idx_off = {{11{Dq[4]}}, Dq[4:0]};
        else if (iw_now) idx_off = !Dq[6] ? 16'd0 : Dq[5] ? 16'hFFFE : 16'd2;
        else case (Dq[3:0])
            4'h0: idx_off = 16'd1;          4'h1: idx_off = 16'd2;
            4'h2: idx_off = 16'hFFFF;       4'h3: idx_off = 16'hFFFE;
            4'h5: idx_off = {{8{b[7]}}, b};
            4'h6: idx_off = {{8{a[7]}}, a};
            4'h7: idx_off = {{8{e[7]}}, e};
            4'hA: idx_off = {{8{f[7]}}, f};
            4'hB: idx_off = {a, b};
            4'hE: idx_off = wreg;
            default: idx_off = 16'd0;
        endcase
        add_ci = 1'b0;
        case (st)
            S_FETCH: if (pg == 2'd2) begin                                  // D/W ops
                         add_a = r16_ng ? 16'd0 : r16in;
                         add_b = r16_ng ? ~r16in : r16_dc ? 16'hFFFF : 16'd0;
                         add_ci = r16_ng | r16_ic;
                     end else begin add_a = x; add_b = {8'd0, b}; end        // ABX
            S_IDX:   begin add_a = ixreg; add_b = idx_off; end
            S_IX8:   begin add_a = pb[2] ? pc1 : ixreg; add_b = sx8; end
            S_IX16L: begin add_a = iw ? wreg : (pb[3:0] == 4'hF) ? 16'd0 : (pb[2] ? pc1 : ixreg);
                           add_b = t16w; end
            S_PK:    begin add_a = pc; add_b = {14'd0, pkinc ? pko + 2'd1 : pko}; end
            S_RD:    begin add_a = pc1; add_b = sx8; end                    // branch, BSR
            S_RDL:   if (kind == K_W16) begin
                         add_a = w16l; add_b = w16sub ? ~t16w : t16w;
                         add_ci = (w16op == W_SBCD) ? ~cc[0] : (w16op == W_ADCD) ? cc[0] : w16sub;
                     end else begin add_a = pc1; add_b = t16w; end
            S_NX:    begin                                                  // ADDR and its kind
                         add_a = rr_d16; add_b = rr_sub ? ~rr_s16 : rr_s16;
                         add_ci = (op[2:0] == 3'd1) ? cc[0] : (op[2:0] == 3'd3) ? ~cc[0] : rr_sub;
                     end
            S_TFR:   begin add_a = pc; add_b = 16'hFFFD; end                // back to the TFM
            S_TFN:   begin add_a = xf_val; add_b = tfm_dmod; end       // the destination
            S_TFW:   begin add_a = xf_val; add_b = tfm_smod; end       // the source
            default: begin add_a = pc; add_b = 16'd0; end
        endcase
    end
    wire [16:0] sum = {1'b0, add_a} + {1'b0, add_b} + {16'd0, add_ci};
    wire        sum_v = (add_a[15] == add_b[15]) && (sum[15] != add_a[15]);
    // the 16-bit logic ops, on the adder's operands (never inverted for them)
    wire [15:0] land = add_a & add_b, lor = add_a | add_b, leor = add_a ^ add_b;

    wire [15:0] ea1  = ea + 16'd1;
    wire [15:0] wdec = wreg - 16'd1;
    // the stack pointer: S or U, down for a push, up for a pull -- both fixed
    // when the instruction is decoded, so neither changes under it
    wire        spdec = (kind == K_PSH) || (kind == K_PSHW) || (kind == K_BSR) ||
                        (kind == K_LBSR) || (kind == K_SWI) || (kind == K_CWAI);
    wire [15:0] spsel = stk ? u : s;
    wire [15:0] spnx  = spsel + (spdec ? 16'hFFFF : 16'h0001);

    // DIVD and DIVQ: one 32-bit negator for the dividend and the remainder,
    // one 16-bit one for the divisor and the quotient, and one step of the
    // division a dead cycle
    wire        divq   = op[1];                          // 8E DIVQ, 8D DIVD
    reg  [31:0] ng32_in;
    reg  [15:0] ng16_in;
    always @* begin
        if (nxt == C_DIV3 || st != S_NX) begin            // the result
            ng32_in = divq ? {a, b, 16'd0} : {a, 24'd0};
            ng16_in = divq ? wreg : {8'd0, b};
        end else begin                                    // the signs
            ng32_in = divq ? {a, b, e, f} : {a, b, 16'd0};
            ng16_in = divq ? w : {8'd0, w[7:0]};
        end
    end
    wire [31:0] ng32 = -ng32_in;
    wire [15:0] ng16 = -ng16_in;
    wire [17:0] dq_t = {1'b0, a, b, e[7]} - {2'b0, w};    // DIVQ step
    wire [9:0]  dd_t = {1'b0, a, b[7]} - {2'b0, w[7:0]};  // DIVD step
    // MULD
    wire signed [31:0] mprod = $signed({a, b}) * $signed(w);

    // ======================================================================
    // TFR and EXG: one register read and one register write
    // ======================================================================
    // the write, of W, into the register a nibble names: A, DP and E take
    // the high byte, B, CC and F the low
    task rput(input [3:0] n, input [15:0] vv);
        case (n)
            4'h0: {an, bn} = vv;  4'h1: xn = vv;  4'h2: yn = vv;  4'h3: un = vv;
            4'h4: sn = vv;        4'h5: pcn = vv; 4'h6: {en, fn} = vv; 4'h7: vn = vv;
            4'h8: an = vv[15:8];  4'h9: bn = vv[7:0];
            4'hA: ccn = vv[7:0];  4'hB: dpn = vv[15:8];
            4'hE: en = vv[15:8];  4'hF: fn = vv[7:0];
            default: ;
        endcase
    endtask
    reg       put_en;
    reg [3:0] put_nib;
    reg [15:0] put_val;

    // what the cycle's work asks for next, each done ONCE at the end of the
    // e_fall block, in this order (see cpu6809e.v)
    reg       ck_v, do_ea, pd_v, do_push, do_pull, do_fin;
    reg [4:0] ck;
    reg [2:0] pd;

    // ======================================================================
    // Setting up the next cycle
    // ======================================================================
    task bus_rd(input [5:0] state, input [15:0] adr);
        begin stn = state; addrn = adr; rnwn = 1'b1; end
    endtask
    task bus_wr(input [5:0] state, input [15:0] adr, input [7:0] dat);
        begin stn = state; addrn = adr; rnwn = 1'b0; doutn = dat; end
    endtask
    task dummies(input [4:0] n, input [4:0] c);
        begin ndn = n; nxtn = c; bus_rd(S_NX, 16'hFFFF); end
    endtask
    task peeks(input [1:0] n, input walk, input [4:0] c);
        begin npn = n; pkon = 2'd0; pkincn = walk; nxtn = c; bus_rd(S_PK, pcn); end
    endtask
    task stack_rd(input [4:0] c);           // a "don't care" read at the stack
        begin nxtn = c; bus_rd(S_DRD, spsel); end
    endtask

    // Push PC, U/S, Y, X, DP, F, E, B, A, CC -- a word low byte first, each
    // byte at --SP.  Pull the other way round, a word high byte first.
    task push_now;
        reg [15:0] sp, vv; reg [7:0] d;
        begin
            sp = spnx;
            casez (mskn)
                10'b1?_????_????: vv = pcn;
                10'b01_????_????: vv = stk ? sn : un;
                10'b00_1???_????: vv = yn;
                default:          vv = xn;
            endcase
            if (mskn[9:6] != 4'd0) begin
                d = hiphn ? vv[15:8] : vv[7:0];
                if (hiphn) casez (mskn)
                    10'b1?_????_????: mskn[9] = 1'b0;
                    10'b01_????_????: mskn[8] = 1'b0;
                    10'b00_1???_????: mskn[7] = 1'b0;
                    default:          mskn[6] = 1'b0;
                endcase
                hiphn = ~hiphn;
            end else casez (mskn[5:0])
                6'b1?????: begin d = dpn; mskn[5] = 1'b0; end
                6'b01????: begin d = fn;  mskn[4] = 1'b0; end
                6'b001???: begin d = en;  mskn[3] = 1'b0; end
                6'b0001??: begin d = bn;  mskn[2] = 1'b0; end
                6'b00001?: begin d = an;  mskn[1] = 1'b0; end
                default:   begin d = ccn; mskn[0] = 1'b0; end
            endcase
            if (stk) un = sp; else sn = sp;
            bus_wr(S_PSH, sp, d);
        end
    endtask
    task pull_now;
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

    // An interrupt taken at an instruction boundary: `two` peeks at PC
    // still to come (one if the opcode fetch was the first), then $FFFF and
    // the stacking
    task irq_take(input [1:0] npk);
        begin
            if (nmi_pend) begin
                itypen = I_NMI; ccn = ccn | CC_E; mskn = m_full; vmskn = 2'b11; ean = 16'hFFFC;
            end else if (!ccn[6] && f_lat) begin
                itypen = I_FIRQ; vmskn = 2'b11; ean = 16'hFFF6;
                if (md_fm) begin ccn = ccn | CC_E; mskn = m_full; end
                else begin ccn = ccn & ~CC_E; mskn = M_FIRQ; end
            end else begin
                itypen = I_IRQ; ccn = ccn | CC_E; mskn = m_full; vmskn = 2'b01; ean = 16'hFFF8;
            end
            pdonen = P_VECD; kindn = K_SWI; stkn = 1'b0;
            peeks(npk, 1'b0, C_STK);
        end
    endtask

    // A trap -- an undefined opcode, a divide by zero, a TFM on registers
    // it cannot use: the whole machine stacked, then the vector at $FFF0
    task trap_setup;
        begin
            ccn = ccn | CC_E; mskn = m_full; vmskn = 2'b11; ean = 16'hFFF0;
            itypen = I_SWI; pdonen = P_VECD; kindn = K_SWI; stkn = 1'b0;
        end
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
                K_RMW, K_ALU8, K_IM, K_BIT: begin srcn = 1'b0; bus_rd(S_RD, ean); end
                K_DIV:  begin srcn = 1'b0; bus_rd(divq ? S_RDH : S_RD, ean); end
                K_JMP:  begin pcn = ean; do_fin = 1'b1; end
                K_ST8: begin
                    t8 = ab_op;
                    ccn[3] = t8[7]; ccn[2] = (t8 == 8'd0); ccn[1] = 1'b0;
                    bus_wr(S_WR, ean, t8);
                end
                K_W16, K_MULD, K_LDQ: begin srcn = 1'b0; hiphn = 1'b0; bus_rd(S_RDH, ean); end
                K_ST16, K_STQ: begin
                    if (kind == K_STQ) v16 = {an, bn};
                    else if (pg == 2'd2 && op[3:0] == 4'h7) v16 = {en, fn};   // STW
                    else case ({pg == 2'd2, op[6], op[1]})
                        3'b010:  v16 = {an, bn};    // STD
                        3'b011:  v16 = un;          // STU
                        3'b101:  v16 = yn;          // STY
                        3'b111:  v16 = sn;          // STS
                        default: v16 = xn;          // STX
                    endcase
                    wn = v16; hiphn = 1'b0;
                    ccn[3] = v16[15]; ccn[1] = 1'b0;
                    ccn[2] = (kind == K_STQ) ? ({an, bn, en, fn} == 32'd0) : (v16 == 16'd0);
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
                    dummies(5'd1, C_END);
                end
                default: do_fin = 1'b1;
            endcase
        end
    endtask

    // ---- a finished push or pull ---------------------------------------------
    task pdone_now(input [2:0] p);
        begin
            case (p)
                P_VECD:  dummies(5'd1, C_VH);
                P_CWAI:  dummies(5'd1, C_CWAI2);
                P_JDONE: begin pcn = ean; do_fin = 1'b1; end
                P_PULDN: stack_rd(C_END);
                P_RTS:   dummies(5'd1, C_END);
                P_RTI: begin
                    mskn = ccn[7] ? (nm ? 10'h3FE : 10'h3E6) : M_PC;
                    hiphn = 1'b0; pdonen = P_PULDN;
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
                C_IXT:   if (ndn != 5'd0) dummies(ndn, C_IXI);
                         else if (indn) begin indn = 1'b0; bus_rd(S_INDH, ean); end
                         else do_ea = 1'b1;
                C_IXI:   if (indn) begin indn = 1'b0; bus_rd(S_INDH, ean); end
                         else do_ea = 1'b1;
                C_WR8:   bus_wr(S_WR, ean, wn[7:0]);
                C_STK:   begin
                    // an NMI is cleared at the end of its second read at PC,
                    // and an edge seen in that same cycle is lost with it
                    if (itypen == I_NMI) pendn = 1'b0;
                    hiphn = 1'b0; stkn = 1'b0; dummies(5'd1, C_PSHGO);
                end
                C_PSHGO: if (mskn == 10'd0) begin pd_v = 1'b1; pd = pdonen; end else do_push = 1'b1;
                C_VH:    begin
                    ccn = ccn | {1'b0, vmskn[1], 1'b0, vmskn[0], 4'd0};
                    bus_rd(S_VH, ean);
                end
                C_CWAI2: begin
                    cwai_try(taken);
                    if (!taken) bus_rd(S_CWAIW, 16'hFFFF);
                end
                C_JSR:   dummies(5'd1, C_JPSH);
                C_JPSH:  begin hiphn = 1'b0; stkn = 1'b0; mskn = M_PC; pdonen = P_JDONE; do_push = 1'b1; end
                C_PSHPK: stack_rd(C_PSHGO);
                C_PULGO: if (mskn == 10'd0) begin pd_v = 1'b1; pd = pdonen; end else begin hiphn = 1'b0; do_pull = 1'b1; end
                C_BSR:   begin nxtn = C_JSR; bus_rd(S_DRD, ean); end
                C_SYNC:  bus_rd(S_SYNCW, 16'hFFFF);
                C_D1END: dummies(5'd1, C_END);
                C_D9END: dummies(nm ? 5'd8 : 5'd9, C_END);
                // TFR: the destination now; EXG: the destination, keeping
                // its old value in W, then the source one cycle later
                C_XF1: begin
                    put_en = 1'b1; put_nib = pb[3:0]; put_val = w;
                    if (kind == K_TFR) dummies(nm ? 5'd1 : 5'd3, C_END);
                    else begin wn = xf_val; dummies(5'd1, C_XF2); end
                end
                C_XF2: begin put_en = 1'b1; put_nib = pb[7:4]; put_val = w; dummies(nm ? 5'd1 : 5'd4, C_END); end
                // ADDR ADCR SUBR SBCR ANDR ORR EORR CMPR: dest op= source
                C_RR: begin
                    if (rr16) begin
                        case (op[2:0])
                            3'd4: t16 = land; 3'd5: t16 = lor; 3'd6: t16 = leor;
                            default: t16 = sum[15:0];
                        endcase
                        ccn[3] = t16[15]; ccn[2] = (t16 == 16'd0);
                        if (op[2]) ccn[1] = 1'b0;
                        else begin ccn[1] = sum_v; ccn[0] = sum[16] ^ rr_sub; end
                        if (op[2:0] != 3'd7) begin put_en = 1'b1; put_nib = pb[3:0]; put_val = t16; end
                    end else begin
                        ccn = alu_o[15:8];
                        if (op[2:0] != 3'd7) begin
                            put_en = 1'b1; put_nib = pb[3:0]; put_val = {alu_o[7:0], alu_o[7:0]};
                        end
                    end
                    do_fin = 1'b1;
                end
                // TFM: Z cleared; registers it cannot use trap (IL stays
                // clear); a count of 0 is done at once
                C_TFM0: begin
                    ccn[2] = 1'b0;
                    if ((pb[7:4] > 4'd4) || (pb[3:0] > 4'd4)) begin
                        trap_setup; hiphn = 1'b0; dummies(5'd1, C_PSHGO);
                    end else if (wreg == 16'd0) begin
                        ccn[2] = 1'b1; do_fin = 1'b1;
                    end else bus_rd(S_TFR, xf_val);
                end
                // DIVD/DIVQ after the operand and three dead cycles
                C_DIV1: if (divq ? (w == 16'd0) : (w[7:0] == 8'd0)) begin
                    d0n = 1'b1; ccn[3] = 1'b0; ccn[2] = 1'b1; ccn[1] = 1'b0;
                    trap_setup; hiphn = 1'b0; dummies(5'd1, C_PSHGO);
                end else begin
                    nsn = a[7];                             // D's sign, or Q's
                    vsn = divq ? w[15] : w[7];
                    // the dividend's negation shows in D (Q), whatever happens
                    if (nsn) begin
                        {an, bn} = ng32[31:16];
                        if (divq) {en, fn} = ng32[15:0];
                    end
                    if (vsn) wn = ng16;
                    dummies(5'd6 + {4'd0, nsn} + {4'd0, vsn}, C_DIV2);
                end
                // a quotient too big for the result: V, and N if the
                // dividend was negative, and nothing else
                C_DIV2: begin
                    ovf = divq ? ({a, b} >= w) : (a >= w[7:0]);
                    if (ovf) begin
                        ccn[3] = dv_ns; ccn[2] = 1'b0; ccn[1] = 1'b1; ccn[0] = 1'b0;
                        do_fin = 1'b1;
                    end else begin
                        dcntn = divq ? 5'd16 : 5'd8;
                        dummies(divq ? 5'd21 : 5'd12, C_DIV3);
                    end
                end
                // remainder in A (D), quotient in B (W), and the signs
                C_DIV3: begin
                    if (dv_ns) begin
                        if (divq) {an, bn} = ng32[31:16]; else an = ng32[31:24];
                    end
                    // the quotient is negated only if that makes it negative
                    bt = (dv_ns != dv_vs) && (divq ? (ng16[15] && !e[7]) : (ng16[7] && !b[7]));
                    if (divq) begin
                        if (bt) {en, fn} = ng16;
                        t16 = {en, fn};
                    end else begin
                        if (bt) bn = ng16[7:0];
                        t16 = {8'd0, bn};
                    end
                    ccn[0] = t16[0];
                    ovf = bt ^ (divq ? t16[15] : t16[7]);    // two's complement overflow
                    if (!ovf) begin
                        ccn[3] = divq ? t16[15] : t16[7];
                        ccn[2] = divq ? (t16 == 16'd0) : (t16[7:0] == 8'd0);
                        ccn[1] = 1'b0;
                        if (divq) do_fin = 1'b1; else dummies(5'd1, C_END);
                    end else begin
                        ccn[3] = 1'b1; ccn[2] = 1'b0; ccn[1] = 1'b1;
                        do_fin = 1'b1;
                    end
                end
                C_MUL2: begin
                    {an, bn, en, fn} = mprod;
                    ccn[3] = mprod[31]; ccn[2] = (mprod[31:16] == 16'd0);
                    do_fin = 1'b1;
                end
                default: do_fin = 1'b1;
            endcase
        end
    endtask

    // the first operand cycle of a memory-addressed instruction: mode bits
    // 00 immediate, 01 direct, 10 indexed, 11 extended
    task operand_mode(input [1:0] m, input word);
        case (m)
            2'd0: begin srcn = 1'b1; hiphn = 1'b0; if (word) bus_rd(S_RDH, pcn); else bus_rd(S_RD, pcn); end
            2'd1: bus_rd(S_DIR, pcn);
            2'd2: bus_rd(S_IDX, pcn);
            default: bus_rd(S_EXTH, pcn);
        endcase
    endtask

    initial begin
        a = 0; b = 0; e = 0; f = 0; dp = 0; cc = CC_F | CC_I; x = 0; y = 0; u = 0; s = 16'hFFFD;
        pc = 0; v = 0; md_nm = 0; md_fm = 0; md_il = 0; md_d0 = 0;
        st = S_RST; kind = K_TRAP; nxt = C_END; op = 0; pb = 0; msk = 0; pg = 0;
        ea = 0; w = 0; nd = 0; np = 0; pko = 0; pkinc = 0; ind = 0; iw = 0; src = 0;
        stk = 0; hiph = 0; pdone = P_END; vmsk = 0; itype = I_SWI; w16op = 0;
        dv_ns = 0; dv_vs = 0; dcnt = 0;
        nmi_armed = 0; nmi_pend = 0;
        i_smp = 0; f_smp = 0; n_smp = 0; h_smp = 0; i_s2 = 0; f_s2 = 0; n_s2 = 0; h_s2 = 0;
        i_lat = 0; f_lat = 0; h_lat = 0;
        ADDR = 16'hFFFE; RnW = 1'b1; DOut = 8'd0; FETCH = 1'b0;
    end

    // the lines, sampled when Q falls (active high from here on)
    always @(posedge clk)
        if (q_fall) begin
            i_smp <= ~nIRQ; f_smp <= ~nFIRQ; n_smp <= ~nNMI; h_smp <= ~nHALT;
        end

    // an interrupt that would be taken at the next opcode fetch
    wire int_now = nmi_pend || (!cc[6] && f_lat) || (!cc[4] && i_lat);

    // ======================================================================
    // The cycle
    // ======================================================================
    always @(posedge clk) begin
        if (e_fall) begin
            an = a; bn = b; en = e; fn = f; dpn = dp; ccn = cc;
            xn = x; yn = y; un = u; sn = s; pcn = pc; vn = v;
            nmn = md_nm; fmn = md_fm; iln = md_il; d0n = md_d0;
            stn = st; kindn = kind; nxtn = nxt; opn = op; pbn = pb; mskn = msk; pgn = pg;
            ean = ea; wn = w; ndn = nd; npn = np; pkon = pko; pkincn = pkinc;
            indn = ind; iwn = iw; srcn = src; stkn = stk; hiphn = hiph; pdonen = pdone;
            vmskn = vmsk; itypen = itype; w16opn = w16op;
            nsn = dv_ns; vsn = dv_vs; dcntn = dcnt;
            armedn = nmi_armed; pendn = nmi_pend;
            addrn = ADDR; doutn = DOut; rnwn = 1'b1;
            put_en = 1'b0; put_nib = 4'd0; put_val = 16'd0;
            ck_v = 1'b0; ck = C_END; do_ea = 1'b0; pd_v = 1'b0; pd = P_END;
            do_push = 1'b0; do_pull = 1'b0; do_fin = 1'b0;

            // an NMI edge between the last two Q-fall samples
            if (!n_s2 && n_smp && nmi_armed) pendn = 1'b1;

            if (!nRESET) begin
                armedn = 1'b0; pendn = 1'b0;
                bus_rd(S_RST, 16'hFFFE);
            end else case (st)

            S_RST: begin
                // as cpu6809e: the registers cleared and S at $FFFD; and MD
                // cleared, so the 6309 starts in emulation mode
                an = 8'd0; bn = 8'd0; en = 8'd0; fn = 8'd0;
                xn = 16'd0; yn = 16'd0; un = 16'd0; sn = 16'hFFFD;
                dpn = 8'd0; ccn = CC_F | CC_I;
                nmn = 1'b0; fmn = 1'b0; iln = 1'b0; d0n = 1'b0;
                ean = 16'hFFFE; bus_rd(S_VH, 16'hFFFE);
            end
            S_VH:    begin wn[15:8] = Dq; bus_rd(S_VL, ea1); end
            S_VL:    begin pcn = {w[15:8], Dq}; bus_rd(S_VDEAD, 16'hFFFF); end
            S_VDEAD: do_fin = 1'b1;
            S_HALT:  if (h_s2) bus_rd(S_HALT, 16'hFFFF); else bus_rd(S_HEXIT, 16'hFFFF);
            S_HEXIT: do_fin = 1'b1;

            S_PK: begin
                npn = np - 2'd1;
                if (npn != 2'd0) begin
                    if (pkinc) pkon = pko + 2'd1;
                    bus_rd(S_PK, sum[15:0]);
                end else begin ck_v = 1'b1; ck = nxt; end
            end
            S_NX: begin
                // DIVD/DIVQ: a step of the division a dead cycle
                if (kind == K_DIV && dcnt != 5'd0) begin
                    dcntn = dcnt - 5'd1;
                    if (divq) begin
                        if (!dq_t[17]) {an, bn} = dq_t[15:0]; else {an, bn} = {a[6:0], b, e[7]};
                        {en, fn} = {e[6:0], f, !dq_t[17]};
                    end else begin
                        if (!dd_t[9]) an = dd_t[7:0]; else an = {a[6:0], b[7]};
                        bn = {b[6:0], !dd_t[9]};
                    end
                end
                ndn = nd - 5'd1;
                if (ndn != 5'd0) bus_rd(S_NX, 16'hFFFF);
                else begin ck_v = 1'b1; ck = nxt; end
            end
            S_DRD: begin ck_v = 1'b1; ck = nxt; end

            // ---------------- the opcode ----------------
            S_FETCH: if (pg == 2'd0 && h_lat) begin
                // HALT: this fetch is dropped, and PC stays
                bus_rd(S_HALT, 16'hFFFF);
            end else if (pg == 2'd0 && int_now) begin
                // an interrupt: this read at PC was the first of its
                // sequence; the second, then $FFFF and the stacking
                irq_take(2'd1);
            end else begin
                pcn = pc1;
                opn = Dq;
                if (Dq == 8'h10 || Dq == 8'h11) begin
                    if (pg == 2'd0) pgn = Dq[0] ? 2'd3 : 2'd2;
                    bus_rd(S_FETCH, pcn);
                end else begin
                    kindn = decode(pg, Dq);
                    w16opn = w16sel(pg, Dq);
                    stkn = (kindn == K_PSH || kindn == K_PUL || kindn == K_PSHW || kindn == K_PULW) && Dq[1];
                    case (kindn)
                        K_RMW, K_JMP: case (Dq[7:4])
                            4'h4, 4'h5: begin
                                ccn = alu_o[15:8];
                                if (pg == 2'd3) begin if (Dq[4]) fn = alu_o[7:0]; else en = alu_o[7:0]; end
                                else begin if (Dq[4]) bn = alu_o[7:0]; else an = alu_o[7:0]; end
                                if (nm) do_fin = 1'b1; else peeks(2'd1, 1'b0, C_END);
                            end
                            4'h0: bus_rd(S_DIR, pcn);
                            4'h6: bus_rd(S_IDX, pcn);
                            default: bus_rd(S_EXTH, pcn);
                        endcase
                        K_R16: begin
                            // NEGD COMD LSRD RORD ASRD LSLD ROLD DECD INCD TSTD
                            // CLRD, and the W ones there are
                            t16 = r16in;
                            case (Dq[3:0])
                                4'h0: begin t16 = sum[15:0]; ccn[1] = sum_v; ccn[0] = ~sum[16]; end
                                4'h3: begin t16 = ~r16in; ccn[1] = 1'b0; ccn[0] = 1'b1; end
                                4'h4: begin t16 = {1'b0, r16in[15:1]}; ccn[0] = r16in[0]; end
                                4'h6: begin t16 = {cc[0], r16in[15:1]}; ccn[0] = r16in[0]; end
                                4'h7: begin t16 = {r16in[15], r16in[15:1]}; ccn[0] = r16in[0]; end
                                4'h8: begin t16 = {r16in[14:0], 1'b0}; ccn[1] = r16in[15] ^ r16in[14]; ccn[0] = r16in[15]; end
                                4'h9: begin t16 = {r16in[14:0], cc[0]}; ccn[1] = r16in[15] ^ r16in[14]; ccn[0] = r16in[15]; end
                                4'hA: begin t16 = sum[15:0]; ccn[1] = (sum[15:0] == 16'h7FFF); end
                                4'hC: begin t16 = sum[15:0]; ccn[1] = (sum[15:0] == 16'h8000); end
                                4'hD: ccn[1] = 1'b0;
                                default: begin t16 = 16'd0; ccn[1] = 1'b0; ccn[0] = 1'b0; end
                            endcase
                            ccn[3] = t16[15]; ccn[2] = (t16 == 16'd0);
                            if (Dq[3:0] != 4'hD) begin if (Dq[4]) {en, fn} = t16; else {an, bn} = t16; end
                            if (nm) do_fin = 1'b1; else dummies(5'd1, C_END);
                        end
                        K_NOP:  peeks(2'd1, 1'b0, C_END);
                        K_SYNC: if (nm) begin ck_v = 1'b1; ck = C_SYNC; end
                                else peeks(2'd1, 1'b0, C_SYNC);
                        K_SEXW: begin
                            an = {8{e[7]}}; bn = {8{e[7]}};
                            ccn[3] = e[7]; ccn[2] = !e[7] && (wreg == 16'd0);
                            dummies(5'd3, C_END);
                        end
                        K_LBRA, K_LBSR, K_LBCC: begin srcn = 1'b1; bus_rd(S_RDH, pcn); end
                        K_DAA:  begin ccn = alu_o[15:8]; an = alu_o[7:0]; peeks(2'd1, 1'b0, C_END); end
                        K_SEX: begin
                            an = {8{bn[7]}};
                            ccn[3] = bn[7]; ccn[2] = (bn == 8'd0);
                            if (nm) do_fin = 1'b1; else peeks(2'd1, 1'b0, C_END);
                        end
                        K_ABX:  begin xn = sum[15:0]; peeks(2'd1, 1'b0, nm ? C_END : C_D1END); end
                        K_MUL: begin
                            t16 = an * bn;
                            an = t16[15:8]; bn = t16[7:0];
                            ccn[2] = (t16 == 16'd0); ccn[0] = t16[7];
                            peeks(2'd1, 1'b0, C_D9END);
                        end
                        K_RTS:  begin mskn = M_PC; stkn = 1'b0; pdonen = P_RTS;
                                      peeks(2'd1, 1'b0, C_PULGO); end
                        K_RTI:  begin mskn = M_CC; stkn = 1'b0; pdonen = P_RTI;
                                      peeks(2'd1, 1'b0, C_PULGO); end
                        K_SWI: begin
                            // 3F SWI (sets F, I), 103F SWI2, 113F SWI3
                            ccn = ccn | CC_E;
                            vmskn = (pg == 2'd0) ? 2'b11 : 2'b00;
                            ean   = (pg == 2'd0) ? 16'hFFFA : (pg == 2'd2) ? 16'hFFF4 : 16'hFFF2;
                            itypen = I_SWI; mskn = m_full; pdonen = P_VECD;
                            peeks(2'd1, 1'b0, C_STK);
                        end
                        K_PSHW: begin mskn = M_W; pdonen = P_END; hiphn = 1'b0; dummies(5'd2, C_PSHGO); end
                        K_PULW: begin mskn = M_W; pdonen = P_END; dummies(5'd2, C_PULGO); end
                        K_CCOP, K_CWAI, K_EXG, K_TFR, K_PSH, K_PUL, K_BRA, K_RR, K_BIT, K_TFM, K_MD:
                            begin srcn = 1'b1; bus_rd(S_RD, pcn); end
                        K_BSR:  if (Dq == 8'h8D) begin srcn = 1'b1; bus_rd(S_RD, pcn); end
                                else operand_mode(Dq[5:4], 1'b0);
                        K_LEA:  bus_rd(S_IDX, pcn);
                        K_IM:   begin srcn = 1'b1; bus_rd(S_RD, pcn); end
                        K_ALU8, K_ST8:  operand_mode(Dq[5:4], 1'b0);
                        K_W16, K_ST16, K_MULD, K_STQ:  operand_mode(Dq[5:4], 1'b1);
                        K_LDQ:  if (pg == 2'd0) begin srcn = 1'b1; hiphn = 1'b0; bus_rd(S_RDH, pcn); end
                                else operand_mode(Dq[5:4], 1'b1);
                        K_DIV:  operand_mode(Dq[5:4], Dq[1]);
                        default: begin                          // K_TRAP
                            iln = 1'b1;
                            trap_setup;
                            peeks(2'd2, 1'b0, C_STK);
                        end
                    endcase
                end
            end

            // ---------------- addressing ----------------
            S_DIR:  begin
                pcn = pc1; ean = {dp, Dq};
                if (nm) do_ea = 1'b1; else dummies(5'd1, C_EA);
            end
            S_EXTH: begin pcn = pc1; ean[15:8] = Dq; bus_rd(S_EXTL, pcn); end
            S_EXTL: begin
                pcn = pc1; ean[7:0] = Dq;
                if (nm) do_ea = 1'b1; else dummies(5'd1, C_EA);
            end

            S_IDX: begin
                pcn = pc1;
                pbn = Dq;
                indn = Dq[7] & Dq[4];
                // the modes on W: 8F 90 ,W  AF B0 n16,W  CF D0 ,W++  EF F0 ,--W
                iwn = iw_now;
                ndn = 5'd0; npn = 2'd1;
                if (iwn) begin
                    // through the adder on W, as the R modes are on R
                    case (Dq[6:5])
                        2'd0: begin ean = wreg; ndn = 5'd1; end
                        2'd1: ;                                       // the offset first
                        2'd2: begin ean = wreg; {en, fn} = sum[15:0]; ndn = 5'd2; end
                        default: begin ean = sum[15:0]; {en, fn} = sum[15:0]; ndn = 5'd2; end
                    endcase
                    if (Dq[6:5] == 2'd1) bus_rd(S_IX16H, pcn);
                    else begin ck_v = 1'b1; ck = C_IXT; end
                end else begin
                    t16 = ixreg;                        // the register afterwards
                    if (!Dq[7]) begin
                        ean = sum[15:0]; indn = 1'b0; ndn = 5'd1;
                    end else case (Dq[3:0])
                        4'h0: begin ean = ixreg;   t16 = sum[15:0]; ndn = nm ? 5'd1 : 5'd2; end
                        4'h1: begin ean = ixreg;   t16 = sum[15:0]; ndn = nm ? 5'd2 : 5'd3; end
                        4'h2: begin ean = sum[15:0]; t16 = sum[15:0]; ndn = nm ? 5'd1 : 5'd2; end
                        4'h3: begin ean = sum[15:0]; t16 = sum[15:0]; ndn = nm ? 5'd2 : 5'd3; end
                        4'h4: ean = ixreg;
                        4'h5, 4'h6, 4'h7, 4'hA: begin ean = sum[15:0]; ndn = 5'd1; end
                        4'hB: begin ean = sum[15:0]; npn = nm ? 2'd2 : 2'd3; ndn = nm ? 5'd1 : 5'd2; end
                        4'hE: begin ean = sum[15:0]; npn = 2'd0; ndn = 5'd2; end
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
                    else if (npn == 2'd0) begin ck_v = 1'b1; ck = C_IXT; end
                    else begin
                        pkon = 2'd0; pkincn = 1'b1; nxtn = C_IXT;
                        bus_rd(S_PK, pcn);
                    end
                end
            end
            S_IX8: begin
                pcn = pc1;
                ean = sum[15:0];
                dummies(5'd1, C_IXI);
            end
            S_IX16H: begin pcn = pc1; wn[15:8] = Dq; bus_rd(S_IX16L, pcn); end
            S_IX16L: begin
                pcn = pc1;
                ean = sum[15:0];
                if (iw) dummies(5'd1, C_IXI);                         // n16,W
                else if (pb[3:0] == 4'hF && nm) begin                 // [n16], native
                    ndn = 5'd0; ck_v = 1'b1; ck = C_IXT;
                end else begin
                    case (pb[3:0])
                        4'h9:    ndn = nm ? 5'd1 : 5'd2;
                        4'hD:    ndn = nm ? 5'd1 : 5'd3;
                        default: ndn = 5'd0;
                    endcase
                    npn = 2'd1; pkon = 2'd0; pkincn = 1'b0; nxtn = C_IXT;
                    bus_rd(S_PK, pcn);
                end
            end
            S_INDH: begin wn[15:8] = Dq; bus_rd(S_INDL, ea1); end
            S_INDL: begin ean = {w[15:8], Dq}; dummies(5'd1, C_EA); end

            // ---------------- operands ----------------
            S_RD: begin
                if (src) pcn = pc1;
                case (kind)
                    K_ALU8: begin
                        if (op[3:0] != 4'h1 && op[3:0] != 4'h5) begin
                            if (pg == 2'd3) begin if (op[6]) fn = alu_o[7:0]; else en = alu_o[7:0]; end
                            else begin if (op[6]) bn = alu_o[7:0]; else an = alu_o[7:0]; end
                        end
                        ccn = alu_o[15:8];
                        do_fin = 1'b1;
                    end
                    K_RMW: begin
                        ccn = alu_o[15:8]; wn[7:0] = alu_o[7:0];
                        if (op[3:0] == 4'hD) dummies(nm ? 5'd1 : 5'd2, C_END);
                        else                 dummies(5'd1, C_WR8);
                    end
                    K_IM: if (src) begin                // the immediate byte
                        wn[7:0] = Dq;
                        case (op[7:4])
                            4'h0: bus_rd(S_DIR, pcn);
                            4'h6: bus_rd(S_IDX, pcn);
                            default: bus_rd(S_EXTH, pcn);
                        endcase
                    end else begin                      // the byte at EA
                        ccn = alu_o[15:8];
                        if (op[3:0] == 4'hB) dummies(5'd1, C_END);          // TIM
                        else bus_wr(S_WR, ean, alu_o[7:0]);
                    end
                    K_BIT: if (src) begin               // the postbyte
                        pbn = Dq;
                        bus_rd(S_DIR, pcn);
                    end else begin                      // the byte at EA
                        // reg: 0 CC, 1 A, 2 B, 3 none (reads 0, writes CC)
                        case (pb[7:6]) 2'd1: t8 = a; 2'd2: t8 = b; 2'd0: t8 = cc; default: t8 = 8'd0; endcase
                        taken = Dq[pb[5:3]];
                        bt = t8[pb[2:0]];
                        case (op[2:0])
                            3'd0: bt = taken & bt;    3'd1: bt = ~taken & bt;
                            3'd2: bt = taken | bt;    3'd3: bt = ~taken | bt;
                            3'd4: bt = taken ^ bt;    3'd5: bt = ~taken ^ bt;
                            3'd6: bt = taken;         default: bt = t8[pb[5:3]];
                        endcase
                        if (op[2:0] == 3'd7) begin      // STBT
                            t8 = Dq; t8[pb[2:0]] = bt; wn[7:0] = t8;
                            dummies(5'd1, C_WR8);
                        end else begin
                            if (pb[7:6] == 2'd3) t8 = cc;           // read as 0, written into CC
                            t8[pb[2:0]] = bt;
                            case (pb[7:6]) 2'd1: an = t8; 2'd2: bn = t8; default: ccn = t8; endcase
                            dummies(5'd1, C_END);
                        end
                    end
                    K_RR:   begin pbn = Dq; dummies(5'd1, C_RR); end
                    K_TFM:  begin pbn = Dq; dummies(5'd3, C_TFM0); end
                    K_MD: begin
                        if (op[0]) begin                // LDMD: NM and FM
                            nmn = Dq[0]; fmn = Dq[1];
                            dummies(5'd2, C_END);
                        end else begin                  // BITMD: /0 and IL, cleared
                            ccn[2] = !((md_d0 & Dq[7]) | (md_il & Dq[6]));
                            if (Dq[7]) d0n = 1'b0;
                            if (Dq[6]) iln = 1'b0;
                            dummies(5'd1, C_END);
                        end
                    end
                    K_DIV:  begin wn[7:0] = Dq; dummies(5'd3, C_DIV1); end   // DIVD
                    K_BRA: begin
                        if (br_t) pcn = sum[15:0];
                        dummies(5'd1, C_END);
                    end
                    K_BSR: begin            // BSR: the offset
                        ean = sum[15:0];
                        if (nm) begin ck_v = 1'b1; ck = C_BSR; end else dummies(5'd1, C_BSR);
                    end
                    K_CCOP: begin           // 1A ORCC, 1C ANDCC
                        if (op == 8'h1A) ccn = ccn | Dq; else ccn = ccn & Dq;
                        peeks(2'd1, 1'b0, C_END);
                    end
                    K_CWAI: begin
                        ccn = (ccn & Dq) | CC_E;
                        mskn = m_full; pdonen = P_CWAI; itypen = I_SWI;
                        peeks(2'd1, 1'b0, C_STK);
                    end
                    K_TFR, K_EXG: begin
                        pbn = Dq; wn = xf_val;
                        dummies(5'd1, C_XF1);
                    end
                    K_PSH: begin
                        mskn = m10(Dq); stkn = op[1]; hiphn = 1'b0; pdonen = P_END;
                        dummies(nm ? 5'd1 : 5'd2, C_PSHPK);
                    end
                    K_PUL: begin
                        mskn = m10(Dq); stkn = op[1]; pdonen = P_PULDN;
                        dummies(nm ? 5'd1 : 5'd2, C_PULGO);
                    end
                    default: do_fin = 1'b1;
                endcase
            end
            S_RDH: begin
                if (src) pcn = pc1;
                wn[15:8] = Dq;
                if (kind == K_LDQ && !src) ean = ea1;
                bus_rd(S_RDL, src ? pcn : ea1);
            end
            S_RDL: begin
                if (src) pcn = pc1;
                t16 = {w[15:8], Dq};
                case (kind)
                    K_W16: begin
                        // one result for every 16-bit read: the operand for a
                        // load, the logic ops', or the adder's -- and one set
                        // of flags and one write from it
                        w16ld = (w16op == W_LDX) || (w16op == W_LDD) || (w16op == W_LDU) ||
                                (w16op == W_LDY) || (w16op == W_LDS) || (w16op == W_LDW);
                        w16lg = (w16op == W_ANDD) || (w16op == W_BITD) ||
                                (w16op == W_EORD) || (w16op == W_ORD);
                        v16 = w16ld ? t16 : (w16op == W_EORD) ? leor : (w16op == W_ORD) ? lor :
                              w16lg ? land : sum[15:0];
                        ccn[3] = v16[15]; ccn[2] = (v16 == 16'd0);
                        ccn[1] = (w16ld || w16lg) ? 1'b0 : sum_v;
                        if (!w16ld && !w16lg) ccn[0] = sum[16] ^ w16sub;
                        case (w16op)
                            W_LDX: xn = v16; W_LDU: un = v16; W_LDY: yn = v16; W_LDS: sn = v16;
                            W_LDD, W_SUBD, W_ADDD, W_SBCD, W_ADCD, W_ANDD, W_EORD, W_ORD: {an, bn} = v16;
                            W_LDW, W_SUBW, W_ADDW: {en, fn} = v16;
                            default: ;
                        endcase
                        // the loads end here; the rest have a dead cycle (not native)
                        if (w16ld || nm) do_fin = 1'b1; else dummies(5'd1, C_END);
                    end
                    K_LDQ: if (!hiph) begin             // D, then W
                        {an, bn} = t16; hiphn = 1'b1;
                        if (!src) ean = ea1;
                        bus_rd(S_RDH, src ? pcn : ea1);
                    end else begin
                        {en, fn} = t16;
                        ccn[3] = an[7];
                        if (src) ccn[2] = ({an, bn} == 16'd0);           // immediate: D only, V kept
                        else begin ccn[2] = ({an, bn, t16} == 32'd0); ccn[1] = 1'b0; end
                        do_fin = 1'b1;
                    end
                    K_DIV:  begin wn = t16; dummies(5'd3, C_DIV1); end      // DIVQ
                    K_MULD: begin wn = t16; dummies(5'd24, C_MUL2); end
                    K_LBRA: begin pcn = sum[15:0]; dummies(nm ? 5'd1 : 5'd2, C_END); end
                    K_LBSR: begin
                        ean = sum[15:0];
                        if (nm) begin ck_v = 1'b1; ck = C_BSR; end else dummies(5'd2, C_BSR);
                    end
                    default: begin          // K_LBCC
                        if (br_t) begin pcn = sum[15:0]; dummies(nm ? 5'd1 : 5'd2, C_END); end
                        else dummies(5'd1, C_END);
                    end
                endcase
            end
            S_WR:  do_fin = 1'b1;
            S_WRH: begin
                if (kind == K_STQ) ean = ea1;
                bus_wr(S_WRL, ea1, w[7:0]);
            end
            S_WRL: if (kind == K_STQ && !hiph) begin   // STQ: now W
                hiphn = 1'b1; wn = wreg; ean = ea1;
                bus_wr(S_WRH, ea1, e);
            end else do_fin = 1'b1;

            S_PSH: if (mskn == 10'd0) begin pd_v = 1'b1; pd = pdonen; end else do_push = 1'b1;
            S_PUL: begin
                casez (msk)
                    10'b??_????_???1: begin ccn = Dq; mskn[0] = 1'b0; end
                    10'b??_????_??10: begin an = Dq;  mskn[1] = 1'b0; end
                    10'b??_????_?100: begin bn = Dq;  mskn[2] = 1'b0; end
                    10'b??_????_1000: begin en = Dq;  mskn[3] = 1'b0; end
                    10'b??_???1_0000: begin fn = Dq;  mskn[4] = 1'b0; end
                    10'b??_??10_0000: begin dpn = Dq; mskn[5] = 1'b0; end
                    10'b??_?100_0000: begin if (!hiph) xn[15:8] = Dq; else begin xn[7:0] = Dq; mskn[6] = 1'b0; end
                                            hiphn = ~hiph; end
                    10'b??_1000_0000: begin if (!hiph) yn[15:8] = Dq; else begin yn[7:0] = Dq; mskn[7] = 1'b0; end
                                            hiphn = ~hiph; end
                    10'b?1_0000_0000: begin
                        if (stk) begin
                            if (!hiph) sn[15:8] = Dq; else begin sn[7:0] = Dq; mskn[8] = 1'b0; end
                        end else begin
                            if (!hiph) un[15:8] = Dq; else begin un[7:0] = Dq; mskn[8] = 1'b0; end
                        end
                        hiphn = ~hiph;
                    end
                    default: begin if (!hiph) pcn[15:8] = Dq; else begin pcn[7:0] = Dq; mskn[9] = 1'b0; end
                                   hiphn = ~hiph; end
                endcase
                if (mskn != 10'd0) do_pull = 1'b1; else begin pd_v = 1'b1; pd = pdonen; end
            end

            // TFM, a byte a time: read, a dead cycle, write.  An interrupt
            // can come in after the read; the read is thrown away and PC
            // put back on the TFM, which starts again after the RTI.
            S_TFR: if (int_now) begin
                pcn = sum[15:0];
                irq_take(2'd2);
            end else begin
                wn[7:0] = Dq;
                bus_rd(S_TFN, 16'hFFFF);
            end
            // Each pointer goes through the register write port, one a cycle:
            // the destination as its write is set up, the source after it.
            // A register that is both is stepped by both, as on the 6309.
            S_TFN: begin
                put_en = 1'b1; put_nib = pb[3:0]; put_val = sum[15:0];
                bus_wr(S_TFW, xf_val, w[7:0]);
            end
            S_TFW: begin
                put_en = 1'b1; put_nib = pb[7:4]; put_val = sum[15:0];
                {en, fn} = wdec;
                if (wdec == 16'd0) begin ccn[2] = 1'b1; do_fin = 1'b1; end
                else bus_rd(S_TFR, sum[15:0]);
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
            default: bus_rd(S_HALT, 16'hFFFF);
            endcase

            if (ck_v)    cont_now(ck);
            if (do_ea)   ea_done_now;
            if (pd_v)    pdone_now(pd);
            if (do_push) push_now;
            if (do_pull) pull_now;
            // the register write port: TFR, EXG and ADDR & co.  Before the
            // fetch is set up, so a PC written is where it fetches from.
            if (put_en)  rput(put_nib, put_val);
            if (do_fin)  finish_now;

            // NMI is armed by any change to S (and disarmed by RESET)
            if (nRESET && sn != s) armedn = 1'b1;

            a <= an; b <= bn; e <= en; f <= fn; dp <= dpn; cc <= ccn;
            x <= xn; y <= yn; u <= un; s <= sn; pc <= pcn; v <= vn;
            md_nm <= nmn; md_fm <= fmn; md_il <= iln; md_d0 <= d0n;
            st <= stn; kind <= kindn; nxt <= nxtn; op <= opn; pb <= pbn; msk <= mskn; pg <= pgn;
            ea <= ean; w <= wn; nd <= ndn; np <= npn; pko <= pkon; pkinc <= pkincn;
            ind <= indn; iw <= iwn; src <= srcn; stk <= stkn; hiph <= hiphn; pdone <= pdonen;
            vmsk <= vmskn; itype <= itypen; w16op <= w16opn;
            dv_ns <= nsn; dv_vs <= vsn; dcnt <= dcntn;
            nmi_armed <= armedn; nmi_pend <= pendn;
            i_s2 <= i_smp; f_s2 <= f_smp; n_s2 <= n_smp; h_s2 <= h_smp;
            i_lat <= i_s2; f_lat <= f_s2; h_lat <= h_s2;
            ADDR <= addrn; RnW <= rnwn; DOut <= doutn;
            FETCH <= (stn == S_FETCH) && (pgn == 2'd0);
        end
    end
endmodule

`undef R16
`undef R8
`default_nettype wire
