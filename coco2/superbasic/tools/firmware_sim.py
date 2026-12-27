#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""firmware_sim.py -- the Nano's own card loader (../src/sd/sd_store.v, in
Icarus Verilog) powered up on a FAT32 card with COCOBAS.ROM and DSUPER.ROM in
/ROMS/COCO2: every byte of the two must land where BASIC runs, and the disk
drives must be left on.  Once with the second file first in the folder and
once with it last.  The bench is sim/rtl/tb_sdfold.v's front half."""
import os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); C2 = os.path.join(HERE, '..', '..')
sys.path.insert(0, os.path.join(C2, 'tools'))
import fatimg
B = os.path.join(HERE, '..', 'build')
one = open(os.path.join(B, 'COCOBAS.ROM'), 'rb').read()
two = open(os.path.join(B, 'DSUPER.ROM'), 'rb').read()
RTL = os.path.join(C2, 'sim', 'rtl')
tb = open(os.path.join(RTL, 'tb_sdfold.v')).read()
cutat = '    // ---- the name RAM, read as the overlay reads it'
ports = '.rom_addr(), .rom_we(), .decb_loaded(), .dk_sig(),'
if tb.count(cutat) != 1 or tb.count(ports) != 1 or tb.count('.rom_nocart(),') != 1:
    sys.exit('firmware_sim: tb_sdfold.v has changed')
tb = tb[:tb.index(cutat)]
tb = tb.replace(ports, '.rom_addr(r_addr), .rom_we(r_we), .decb_loaded(r_decb), .dk_sig(),')
tb = tb.replace('.rom_nocart(),', '.rom_nocart(r_nocart),')
tb = tb.replace('module tb_sdfold;', '''module tb_sdfold;
    wire [13:0] r_addr; wire r_we, r_decb, r_nocart;''')
tb += '''
    reg [7:0] mem [0:65535];
    integer i;
    initial for (i = 0; i < 65536; i = i + 1) mem[i] = 8'h00;
    always @(posedge clk) begin
        if (r_we)              mem[16'h8000 + r_addr] <= wr_data;
        if (wr_en && busy && wr_addr >= 16'hC000) mem[wr_addr] <= wr_data;
    end
    initial begin
        repeat (20) @(posedge clk);
        #1 rst_n = 1;
        wait_idle(3000);
        $writememh("mem.hex", mem);
        $display("fails %0d decb %b nocart %b status %0d", fails, r_decb, r_nocart, status);
        $finish;
    end
endmodule
'''
def go(order):
    w = tempfile.mkdtemp(prefix='fwsim_')
    fatimg.make_image(os.path.join(w, 'card.img'), order)
    open(os.path.join(w, 'tb.v'), 'w').write(tb)
    subprocess.run(['iverilog', '-g2012', '-o', w + '/t.vvp', '-s', 'tb_sdfold', w + '/tb.v',
                    RTL + '/sd_card_model.v', C2 + '/src/sd/sd_store.v', C2 + '/src/sd/sd_spi.v'], check=True)
    return w, subprocess.Popen(['vvp', '-n', 't.vvp'], cwd=w, stdout=subprocess.PIPE, text=True)
A, D = ('ROMS/COCO2/COCOBAS.ROM', one), ('ROMS/COCO2/DSUPER.ROM', two)
runs = [(n, go(dict(o))) for n, o in (('COCOBAS first', [A, D]), ('DSUPER first', [D, A]))]
bad = 0
for name, (w, p) in runs:
    out = p.communicate()[0]
    m = bytearray()
    for l in open(os.path.join(w, 'mem.hex')):
        if not l.startswith('//'):
            m += bytes(int(v, 16) for v in l.split())
    ok = m[0x8000:0xC000] == one and m[0xC000:0xFF00] == two and 'fails 0 decb 1 nocart 0' in out
    n1 = sum(a != b for a, b in zip(m[0x8000:0xC000], one)); n2 = sum(a != b for a, b in zip(m[0xC000:0xFF00], two))
    print('%s %s: %d and %d bytes wrong; %s' % ('PASS' if ok else 'FAIL', name, n1, n2, out.strip().split('\n')[-1]))
    bad += not ok
    for f in os.listdir(w):
        os.remove(os.path.join(w, f))
    os.rmdir(w)
sys.exit(bad != 0)
