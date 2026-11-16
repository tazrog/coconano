// ---------------------------------------------------------------------------
// GIME (TCC1014) address decode and MMU -- the CoCo 3's 512K memory map
// ---------------------------------------------------------------------------
// This is the part that makes a CoCo 3 a 512K machine.  The 6809 has a 16-bit
// bus and can only ever see 64K; the MMU turns that into a 19-bit physical
// address, and 19 bits is 512K exactly.
//
// Eight 8K pages cover the CPU's 64K, so the page is cpu_addr[15:13] and the
// MMU holds one 6-bit bank number per page.  6 bits picks one of 64 banks,
// 64 x 8K = 512K, with no rounding anywhere: the CoCo 3's map is a power of
// two in every direction.
//
// There are TWO sets of eight, called tasks.  $FF91 bit 0 picks between them,
// so an operating system can switch a whole 64K map with one write -- OS-9
// Level II uses it for process switching.  Hence 16 entries indexed by
// {task, page}, which is XRoar's `TR | (A >> 13)` with TR being 0 or 8.
//
// Transcribed from XRoar's tcc1014.c (tcc1014_mem_cycle / tcc1014_decode;
// GPL, Ciaran Anscomb) rather than from the data sheet, because the corners
// below are what that emulator's bug reports actually found.  `sel` keeps
// XRoar's own S numbering so the two can be compared line by line --
// sim/gime_decode.py runs both over all 65536 addresses in every relevant
// register state.
//
// THE FOUR CORNERS, each of which is some real program's behaviour:
//
//   1. MMU DISABLED is not "no mapping".  The bank becomes $38|page, i.e. the
//      LAST 64K of the 512K.  That is what makes a CoCo 3 look like a 64K
//      CoCo before anything has configured it, and it is why the boot ROM can
//      run before it has written a single MMU register.
//
//   2. CRM ($FE00-$FEFF with MC3 set) forces RAM *and* bypasses the MMU for
//      those 256 bytes, so the interrupt vectors stay put whatever the MMU is
//      doing.  Without it, remapping the top page under yourself during an
//      interrupt is fatal.
//
//   3. RAM WINS OVER ROM when both decode.  Corner 2 can assert `ras` while
//      the ROM test also matches, and in XRoar the RAM access happens *after*
//      the select switch and overwrites the data bus (coco3.c read path:
//      `if (GIME->RAS)` follows `switch (GIME->S)`).  So `ras` is not "ROM
//      did not match" -- it is a separate, higher-priority answer, and the top
//      level must treat it that way.
//
//   4. $FFE0-$FFFF ALWAYS reads the internal ROM, even in all-RAM mode.  The
//      hardware vectors are not remappable at all; that is precisely why the
//      CoCo 3 has corner 2, and why the ROM's vectors point into $FExx.
// ---------------------------------------------------------------------------

module gime_mmu #(
    // 512 or 128.  A real CoCo 3 shipped as both, and the difference on real
    // hardware is simply how many address lines are wired to the RAM: the
    // GIME always computes a 6-bit bank, and a 128K machine only connects
    // enough of it to reach 16 banks, so the top two bits are dropped and
    // memory ALIASES every 128K.
    //
    // That aliasing is not a defect to paper over -- it is how the boot ROM
    // works out how much memory is fitted.  It writes high and looks for the
    // value appearing low.  Masking the bank reproduces it exactly, so the
    // ROM's own memory sizing gives the right answer for either build.
    //
    // 512K is the default because on this part it is FREE relative to 128K:
    // neither fits in block RAM (128 KB needs 64 BSRAM blocks and the
    // GW2AR-18C has 46, of which 26 are already spoken for), so both need the
    // same SDRAM controller and the same arbiter.  Choosing 128K would give up
    // three quarters of the memory to save 32 flops in the bank registers.
    parameter RAM_KB = 512
)(
    input  wire [15:0] cpu_addr,

    // --- from the GIME register file ---------------------------------------
    input  wire        mmu_en,          // $FF90 bit 6  MMUEN
    input  wire        mc3,             // $FF90 bit 3  constant RAM at $FE00
    input  wire        mc2,             // $FF90 bit 2  $FF40-$FF4F decoded
    input  wire        mc1,             // $FF90 bit 1  ROM map type
    input  wire        mc0,             // $FF90 bit 0
    input  wire        task_sel,        // $FF91 bit 0  0 = task 1, 1 = task 2
    input  wire        ty,              // SAM $FFDE/$FFDF: 1 = all-RAM mode

    // 16 banks of 6 bits: index {task, page}, task 1 in 0..7, task 2 in 8..15
    input  wire [5:0]  mmu_bank_0,  input wire [5:0] mmu_bank_1,
    input  wire [5:0]  mmu_bank_2,  input wire [5:0] mmu_bank_3,
    input  wire [5:0]  mmu_bank_4,  input wire [5:0] mmu_bank_5,
    input  wire [5:0]  mmu_bank_6,  input wire [5:0] mmu_bank_7,
    input  wire [5:0]  mmu_bank_8,  input wire [5:0] mmu_bank_9,
    input  wire [5:0]  mmu_bank_10, input wire [5:0] mmu_bank_11,
    input  wire [5:0]  mmu_bank_12, input wire [5:0] mmu_bank_13,
    input  wire [5:0]  mmu_bank_14, input wire [5:0] mmu_bank_15,

    // --- results ------------------------------------------------------------
    output wire [18:0] phys_addr,       // 19 bits = 512K
    output wire        ras,             // RAM, and it outranks `sel`
    output wire [2:0]  sel,             // XRoar's S; see localparams
    output wire        gime_reg,        // $FF90-$FFBF: the GIME answers itself
    output wire        sam_reg          // $FFC0-$FFDF: SAM compatibility bits
);

    // XRoar's S codes, verbatim, so model and RTL can be diffed.
    localparam [2:0] S_ROM  = 3'd0,     // internal ROM
                     S_CTS  = 3'd1,     // cartridge ROM
                     S_PIA  = 3'd2,     // $FF00-$FF3F
                     S_SCS  = 3'd6,     // cartridge I/O, $FF40-$FF5F
                     S_NONE = 3'd7;     // nothing drives the bus

    wire [2:0] page = cpu_addr[15:13];
    wire       hi   = (cpu_addr[15:8] == 8'hFF);

    // Corner 2: the constant-RAM window bypasses the MMU as well as forcing RAM.
    wire in_crm  = !hi && (cpu_addr[15:8] == 8'hFE) && mc3;
    wire use_mmu = mmu_en && !in_crm;

    // A 16:1 mux on six bits, NOT `mmu_bank >> (ix*6)`.  A variable shift of a
    // 96-bit vector is a barrel shifter, and barrel shifters are what stopped
    // this design routing once already (see coco2's file-creation notes) --
    // six 16:1 muxes is a handful of LUTs, a barrel shifter is hundreds.
    reg [5:0] bank_mmu;
    always @(*) begin
        case ({task_sel, page})
        4'd0:  bank_mmu = mmu_bank_0;   4'd1:  bank_mmu = mmu_bank_1;
        4'd2:  bank_mmu = mmu_bank_2;   4'd3:  bank_mmu = mmu_bank_3;
        4'd4:  bank_mmu = mmu_bank_4;   4'd5:  bank_mmu = mmu_bank_5;
        4'd6:  bank_mmu = mmu_bank_6;   4'd7:  bank_mmu = mmu_bank_7;
        4'd8:  bank_mmu = mmu_bank_8;   4'd9:  bank_mmu = mmu_bank_9;
        4'd10: bank_mmu = mmu_bank_10;  4'd11: bank_mmu = mmu_bank_11;
        4'd12: bank_mmu = mmu_bank_12;  4'd13: bank_mmu = mmu_bank_13;
        4'd14: bank_mmu = mmu_bank_14;  default: bank_mmu = mmu_bank_15;
        endcase
    end

    // Corner 1: MMU off maps to the top 64K of the 512K, not to bank 0.
    wire [5:0] bank = use_mmu ? bank_mmu : {3'b111, page};

    // How much of the bank actually reaches the memory.  512K wires all six
    // bits; 128K wires four, and banks repeat every 16.
    localparam [5:0] BANK_MASK = (RAM_KB == 128) ? 6'h0F : 6'h3F;

    // The mask applies to the PHYSICAL ADDRESS ONLY, never to the decode
    // below.  On real hardware the ROM/RAM decision is made inside the GIME
    // from the full 6-bit bank, while the missing address lines are a property
    // of the board outside it.  Masking before the `bank >= $3C` test would
    // turn every ROM access on a 128K machine into a RAM access -- the ROM
    // would simply never appear, and nothing would boot.
    assign phys_addr = {bank & BANK_MASK, cpu_addr[12:0]};

    // ROM decodes only in ROM mode (!TY) and only in the top 32K of the
    // physical space, banks $3C..$3F.  MC1/MC0 choose what sits there:
    //
    //   MC1=0  16K internal + 16K external: $3C/$3D internal, $3E/$3F cart
    //   MC1=1  32K of one, MC0 picking internal (0) or cartridge (1)
    wire rom_hit = !ty && (bank >= 6'h3C);
    wire rom_cts = mc1 ? mc0 : (bank >= 6'h3E);

    // --- below $FF00 --------------------------------------------------------
    // Corner 3 lives here: in_crm asserts `ras` even when rom_hit also
    // matched, and `ras` outranks `sel` at the top level.
    wire       lo_ras = !hi && (in_crm || !rom_hit);
    wire [2:0] lo_sel = rom_hit ? (rom_cts ? S_CTS : S_ROM) : S_NONE;

    // --- $FF00 and up -------------------------------------------------------
    // $FF00-$FF3F  PIA, but only with bit 4 clear: the GIME does not decode
    //              $FF10-$FF1F or $FF30-$FF3F (XRoar: `(A & 0x10) == 0`).
    // $FF40-$FF5F  cartridge I/O.  Below $FF50 it is gated by MC2, which is
    //              what switches the internal disk controller out.
    // $FF60-$FF8F  nothing.
    // $FF90-$FFBF  GIME registers, MMU banks, palette -- the GIME answers.
    // $FFC0-$FFDF  SAM compatibility register, write-only bit set/clear.
    // $FFE0-$FFFF  corner 4: always the internal ROM.
    wire is_pia = hi && (cpu_addr[7:6] == 2'b00) && !cpu_addr[4];
    wire is_scs = hi && (cpu_addr[7:5] == 3'b010)
                     && (mc2 || (cpu_addr[7:4] == 4'h5));
    wire is_vec = hi && (cpu_addr[7:5] == 3'b111);

    // $FF90-$FFBF, NOT $FF80-$FFBF: $FF80-$FF8F decodes to nothing at all.
    assign gime_reg = hi && ((cpu_addr[7:4] == 4'h9) || (cpu_addr[7:4] == 4'hA)
                                                     || (cpu_addr[7:4] == 4'hB));
    assign sam_reg  = hi && (cpu_addr[7:5] == 3'b110);          // $FFC0-$FFDF

    wire [2:0] hi_sel = is_pia ? S_PIA :
                        is_scs ? S_SCS :
                        is_vec ? S_ROM : S_NONE;

    assign sel = hi ? hi_sel : lo_sel;
    assign ras = lo_ras;

endmodule
