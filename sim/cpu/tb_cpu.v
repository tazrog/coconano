// tb_cpu -- one 6809 core on a flat 64 KB RAM, printing every bus cycle.
//
//   iverilog -g2012 -DCORE_NEW (or -DCORE_MI) -o tb.vvp tb_cpu.v <core files>
//   vvp tb.vvp +image=IMAGE.hex +cycles=N [+stim=STIM]
//
// The trace has the same form as sim/cpu/ref6809.c's, so a run of either
// core can be compared line for line with XRoar's 6809 and with each other
// (sim/cpu/lockstep.py does that).  Cycle 0 is the first cycle of the reset
// sequence's vector fetch minus one, the way ref6809 numbers it: the trace
// starts one cycle before the read of $FFFE.
//
// E and Q come from a 30-clock phase counter shaped like sam.v's, and
// `e_fall` is its wrap -- the strobe the machine uses -- so the cores see
// exactly the bus they see in coco3_top.  STIM lines are
// "<cycle> <irq> <firq> <nmi> <halt>", 1 = asserted, applied for that cycle
// and after.
`timescale 1ns/1ps
module tb_cpu;
    reg clk = 0;
    always #18.5 clk = ~clk;              // 27 MHz

    reg [4:0] phase = 0;
    reg E = 0, Q = 0;
    wire e_fall = (phase == 5'd29);
    wire q_fall = (phase == 5'd21);      // Q falls at this edge
    always @(posedge clk) begin
        phase <= e_fall ? 5'd0 : phase + 5'd1;
        E <= (phase >= 5'd14) && (phase < 5'd29);
        Q <= (phase >= 5'd6)  && (phase < 5'd21);
    end

    reg  [7:0] mem [0:65535];
    wire [15:0] addr;
    wire [7:0]  dout;
    wire        rnw, lic;
    // registered, as the board's block RAM is -- see tb_lock.v
    reg  [7:0]  din;
    always @(posedge clk) din <= mem[addr];

    reg nreset = 0, nirq = 1, nfirq = 1, nnmi = 1, nhalt = 1;

`ifdef CORE_MI
    mc6809i #(.ILLEGAL_INSTRUCTIONS("GHOST")) cpu (
        .D(din), .DOut(dout), .ADDR(addr), .RnW(rnw), .E(E), .Q(Q),
        .nIRQ(nirq), .nFIRQ(nfirq), .nNMI(nnmi), .nHALT(nhalt), .nRESET(nreset),
        .nDMABREQ(1'b1), .BS(), .BA(), .AVMA(), .BUSY(), .LIC(lic), .RegData());
`else
    cpu6809e cpu (
        .clk(clk), .e_fall(e_fall), .q_fall(q_fall), .D(din), .DOut(dout), .ADDR(addr), .RnW(rnw),
        .nIRQ(nirq), .nFIRQ(nfirq), .nNMI(nnmi), .nHALT(nhalt), .nRESET(nreset),
        .LIC(lic));
`endif

    // stimulus
    integer sf, n, sc, si, sfi, sn, sh;
    reg  stim_ok;
    reg  [31:0] next_c;
    reg  [3:0]  next_v;
    task read_stim;
        begin
            stim_ok = 0;
            if (sf != 0) begin
                n = $fscanf(sf, "%d %d %d %d %d\n", sc, si, sfi, sn, sh);
                if (n == 5) begin
                    stim_ok = 1; next_c = sc; next_v = {si[0], sfi[0], sn[0], sh[0]};
                end
            end
        end
    endtask

    reg [8*256-1:0] image, stimf;
    integer limit, cyc, ecount;
    reg started;
    initial begin
        if (!$value$plusargs("image=%s", image)) begin $display("need +image="); $finish; end
        if (!$value$plusargs("cycles=%d", limit)) limit = 1000;
        $readmemh(image, mem);
        sf = 0;
        if ($value$plusargs("stim=%s", stimf)) sf = $fopen(stimf, "r");
        read_stim;
        cyc = 0; ecount = 0; started = 0;
    end

    // reset for a few E cycles, then run
    always @(posedge clk) if (e_fall) begin
        ecount <= ecount + 1;
        if (ecount == 6) nreset <= 1'b1;
        if (ecount == 200000000) $finish;
    end

    // The trace starts at the first opcode fetch -- the first read at the
    // reset vector's target -- as cycle 0, which is how ref6809 numbers it
    // too, so the cores' different reset sequences do not matter.  The lines
    // a STIM entry gives for cycle c are the ones present as cycle c starts:
    // driven from the end of cycle c-2, so that a core sampling at each
    // cycle's end sees them at the end of c-1 -- XRoar's "start of c".
    wire [15:0] rvec = {mem[16'hFFFE], mem[16'hFFFF]};
    always @(posedge clk) if (e_fall && nreset) begin
        if (!started && rnw && addr == rvec && ecount > 8) begin
            started = 1;
            cyc = 0;
        end
        if (started) begin
            $display("%0d %s %04x %02x%s", cyc, rnw ? "R" : "W", addr, rnw ? din : dout,
                     lic ? " L" : "");
            cyc = cyc + 1;
            while (stim_ok && next_c <= cyc + 1) begin
                nirq  <= ~next_v[3];
                nfirq <= ~next_v[2];
                nnmi  <= ~next_v[1];
                nhalt <= ~next_v[0];
                read_stim;
            end
            if (cyc > limit) $finish;
        end
        if (!rnw) mem[addr] <= dout;
    end
endmodule
