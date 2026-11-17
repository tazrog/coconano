// tb_lock6309 -- cpu6309e (emulation mode) and cpu6809e side by side,
// compared every bus cycle.  tb_lock.v with cpu6809e as the reference and
// cpu6309e as the core under test; lockstep6309.py --emu drives it.  LIC is
// not compared: cpu6309e has none.
//
// (tb_lock.v's notes follow.)
//
//   vvp tb_lock.vvp +image=IMAGE.hex +cycles=N +seed=S [+irq=P] [+quiet]
//
// Each core runs on its own copy of a 64 KB RAM loaded from IMAGE, and the
// two are fed the same interrupt and HALT lines, toggled at random (seeded) --
// roughly once every P cycles each, default 400; P=0 leaves them all off.
// At the end of every bus cycle the address, R/W and, on a write, the data
// must agree.  The first cycle where they do not stops the run with the last
// 24 cycles of both cores printed, mc6809i's LIC marked "L" so the opcode
// fetches can be found, and "MISMATCH" in the output; otherwise it prints
// "LOCKSTEP OK <cycles>".
`timescale 1ns/1ps
module tb_lock6309;
    reg clk = 0;
    always #18.5 clk = ~clk;

    reg [4:0] phase = 0;
    reg E = 0, Q = 0;
    wire e_fall = (phase == 5'd29);
    wire q_fall = (phase == 5'd21);      // Q falls at this edge
    always @(posedge clk) begin
        phase <= e_fall ? 5'd0 : phase + 5'd1;
        E <= (phase >= 5'd14) && (phase < 5'd29);
        Q <= (phase >= 5'd6)  && (phase < 5'd21);
    end

    reg  [7:0] mem_n [0:65535];
    reg  [7:0] mem_m [0:65535];
    wire [15:0] addr_n, addr_m;
    wire [7:0]  dout_n, dout_m;
    wire        rnw_n, rnw_m, lic_n, lic_m;
    // Read data is registered on clk, as the board's block RAM gives it: a
    // combinational read of an array made iverilog evaluate mc6809i's
    // always @(*) next-state block before the data arrived and never again,
    // so it latched stale bytes (an [n16] read its pointer at the wrong
    // address) -- a simulator artefact, not the core.
    reg  [7:0]  din_n, din_m;
    always @(posedge clk) begin din_n <= mem_n[addr_n]; din_m <= mem_m[addr_m]; end

    reg nreset = 0, nreset_m = 0, nirq = 1, nfirq = 1, nnmi = 1, nhalt = 1;

    cpu6309e newc (
        .clk(clk), .e_fall(e_fall), .q_fall(q_fall), .D(din_n), .DOut(dout_n), .ADDR(addr_n), .RnW(rnw_n),
        .nIRQ(nirq), .nFIRQ(nfirq), .nNMI(nnmi), .nHALT(nhalt), .nRESET(nreset),
        .FETCH());
    assign lic_n = 1'b0;
    cpu6809e old (
        .clk(clk), .e_fall(e_fall), .q_fall(q_fall), .D(din_m), .DOut(dout_m), .ADDR(addr_m), .RnW(rnw_m),
        .nIRQ(nirq), .nFIRQ(nfirq), .nNMI(nnmi), .nHALT(nhalt), .nRESET(nreset_m),
        .LIC(lic_m));
    wire [111:0] regs_m = {16'd0, old.dp, old.cc, old.u, old.s, old.y, old.x, old.b, old.a};
    // the registers, compared whenever the new core is fetching an opcode: by
    // then both have finished the instruction before, so a difference that
    // never reached the bus (a flag, a pointer) is caught where it happened
    wire [95:0] regs_n = {newc.dp, newc.cc, newc.u, newc.s, newc.y, newc.x, newc.b, newc.a};
    wire        at_fetch = (newc.st == 6'd5) && (newc.pg == 2'd0);

    reg [8*256-1:0] image;
    integer limit, cyc, ecount, seed, per, i, k, lag;
    reg started_n, started_m, quiet, lic;
    reg [15:0] h_an [0:23], h_am [0:23];
    reg [7:0]  h_dn [0:23], h_dm [0:23];
    reg        h_rn [0:23], h_rm [0:23], h_lm [0:23], h_ln [0:23];
    integer    h_c  [0:23];
    reg [3:0]  h_l  [0:23];

    initial begin
        if (!$value$plusargs("image=%s", image)) begin $display("need +image="); $finish; end
        if (!$value$plusargs("cycles=%d", limit)) limit = 100000;
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        if (!$value$plusargs("irq=%d", per)) per = 400;
        if (!$value$plusargs("lag=%d", lag)) lag = 1;
        quiet = $test$plusargs("quiet");
        lic = $test$plusargs("lic");
        $readmemh(image, mem_n);
        $readmemh(image, mem_m);
        cyc = 0; ecount = 0; started_n = 0; started_m = 0;
    end

    always @(posedge clk) if (e_fall) begin
        ecount <= ecount + 1;
        if (ecount == 6) nreset <= 1'b1;
        if (ecount == 6 + lag) nreset_m <= 1'b1;
    end

    // The two cores take a different number of cycles out of reset -- the
    // data sheet has a dead cycle after the reset vector that mc6809i leaves
    // out -- so mc6809i is let out of reset `lag` cycles later, and both must
    // then make their first opcode fetch in the same cycle.
    wire [15:0] rvec = {mem_m[16'hFFFE], mem_m[16'hFFFF]};
    always @(posedge clk) if (e_fall && nreset) begin
        if (!rnw_n) mem_n[addr_n] <= dout_n;
        if (!rnw_m) mem_m[addr_m] <= dout_m;
        if (!started_n && rnw_n && addr_n == rvec && ecount > 8) started_n = 1;
        if (!started_m && rnw_m && addr_m == rvec && ecount > 8) started_m = 1;
        if (started_n != started_m) begin
            $display("RESET ALIGNMENT: 6309 %0d, 6809 %0d at E cycle %0d -- change +lag", started_n, started_m, ecount);
            $finish;
        end
        if (started_n && started_m) begin
            for (k = 0; k < 23; k = k + 1) begin
                h_an[k] = h_an[k+1]; h_am[k] = h_am[k+1]; h_dn[k] = h_dn[k+1]; h_dm[k] = h_dm[k+1];
                h_rn[k] = h_rn[k+1]; h_rm[k] = h_rm[k+1]; h_lm[k] = h_lm[k+1]; h_ln[k] = h_ln[k+1]; h_c[k] = h_c[k+1]; h_l[k] = h_l[k+1];
            end
            h_an[23] = addr_n; h_am[23] = addr_m; h_rn[23] = rnw_n; h_rm[23] = rnw_m;
            h_dn[23] = rnw_n ? din_n : dout_n; h_dm[23] = rnw_m ? din_m : dout_m;
            h_lm[23] = lic_m; h_ln[23] = lic_n; h_c[23] = cyc; h_l[23] = {!nirq, !nfirq, !nnmi, !nhalt};
            if (at_fetch && regs_n !== regs_m[95:0] && !(addr_n !== addr_m)) begin
                $display("MISMATCH at cycle %0d (seed %0d): registers before the fetch at %04x", cyc, seed, addr_n);
                $display("            A  B  X    Y    S    U    CC DP");
                $display("   new      %02x %02x %04x %04x %04x %04x %02x %02x", newc.a, newc.b, newc.x, newc.y,
                         newc.s, newc.u, newc.cc, newc.dp);
                $display("   cpu6809e %02x %02x %04x %04x %04x %04x %02x %02x", regs_m[7:0], regs_m[15:8],
                         regs_m[31:16], regs_m[47:32], regs_m[63:48], regs_m[79:64], regs_m[87:80], regs_m[95:88]);
            end
            if (lic && lic_n !== lic_m)
                $display("MISMATCH at cycle %0d (seed %0d): LIC new %0d, mc6809i %0d", cyc, seed, lic_n, lic_m);
            if (addr_n !== addr_m || rnw_n !== rnw_m || (!rnw_n && dout_n !== dout_m) ||
                (at_fetch && regs_n !== regs_m[95:0]) || (lic && lic_n !== lic_m)) begin
                $display("MISMATCH at cycle %0d (seed %0d)", cyc, seed);
                $display("  cycle   new           mc6809i       lines in the cycle: I F N H");
                for (k = 0; k < 24; k = k + 1)
                    if (h_c[k] >= 0)
                        $display("  %6d  %s %04x %02x %s  %s %04x %02x %s    %b %b %b %b%s", h_c[k],
                                 h_rn[k] ? "R" : "W", h_an[k], h_dn[k], h_ln[k] ? "L" : " ",
                                 h_rm[k] ? "R" : "W", h_am[k], h_dm[k], h_lm[k] ? "L" : " ",
                                 h_l[k][3], h_l[k][2], h_l[k][1], h_l[k][0],
                                 (h_an[k] !== h_am[k] || h_rn[k] !== h_rm[k]) ? "  <--" : "");
                $display("  lines: irq=%0d firq=%0d nmi=%0d halt=%0d", !nirq, !nfirq, !nnmi, !nhalt);
                $finish;
            end
            cyc = cyc + 1;
            if (per != 0) begin
                if (($random(seed) % per) == 0) nirq  <= ~nirq;
                if (($random(seed) % per) == 0) nfirq <= ~nfirq;
                if (($random(seed) % (per * 4)) == 0) nnmi <= ~nnmi;
                if (($random(seed) % (per * 4)) == 0) nhalt <= ~nhalt;
            end
            if (cyc >= limit) begin
                $display("LOCKSTEP OK %0d", cyc);
                $finish;
            end
        end
    end

    initial for (i = 0; i < 24; i = i + 1) h_c[i] = -1;
endmodule
