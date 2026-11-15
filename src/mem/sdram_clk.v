// ---------------------------------------------------------------------------
// The SDRAM's clock pair: 54 MHz and a phase-shifted copy for the device
// ---------------------------------------------------------------------------
// A second rPLL.  The GW2AR-18C has two and the CoCo 2 core uses one (CLKOUT =
// 135 MHz for the TMDS serialisers, with pclk = 27 MHz divided from it by
// CLKDIV), so this one is free.
//
// Why not reuse the first: the SDRAM wants ~54 MHz, and 54 is not an integer
// division of 135.  The nearest available was CLKOUTD at 135/2 = 67.5 MHz,
// which is above the controller's stated 66.7 MHz maximum for its timing
// parameters -- only by 1.2%, but it is not testable here, so it is not worth
// relying on.  CLKOUTP of the first PLL is no help either: it is a phase shift
// of 135 MHz, not of 54.
//
// Both PLLs lock to the same 27 MHz crystal, so pclk and sdram_clk are
// frequency-locked at exactly 1:2.  The arbiter still crosses between them
// with a toggle handshake rather than assuming a phase relationship, because
// two PLLs locked to a common reference are not the same thing as two outputs
// of one PLL.
//
// PSDA_SEL is the one value here that may need tuning against real silicon.
// "1000" is 8/16 of a period = 180 degrees, which is what the controller's
// comment asks for; nand2mario's own 27 MHz example uses "1010" (225 degrees)
// instead, which suggests he found margin there.  If the SDRAM reads back
// rubbish on hardware and everything else checks out, this is the parameter to
// move first -- one step at a time, 180 -> 202.5 -> 225.
// ---------------------------------------------------------------------------

module sdram_clk (
    input  wire clk27,
    output wire sdram_clk,        // 54 MHz, for the controller and arbiter
    output wire sdram_clk_ps,     // the same, phase shifted, for the device
    output wire clk27_out,        // CLKOUTD = 54 / 2: the Monitor edition's pclk
    output wire locked
);

    rPLL #(
        .FCLKIN("27"),
        .IDIV_SEL(0),             // /1
        .FBDIV_SEL(1),            // x2  -> 54 MHz
        .ODIV_SEL(16),            // VCO = 54 * 16 = 864 MHz, inside 400-1200
        .PSDA_SEL("1001"),        // CLKOUTP shifted 180 degrees
        .DYN_IDIV_SEL("false"),
        .DYN_FBDIV_SEL("false"),
        .DYN_ODIV_SEL("false"),
        .DYN_SDIV_SEL(2),
        .DYN_DA_EN("false"),
        .CLKOUT_BYPASS("false"),
        .CLKOUTP_BYPASS("false"),
        .CLKOUTD_BYPASS("false"),
        .CLKOUTD_SRC("CLKOUT"),
        .CLKOUTD3_SRC("CLKOUT"),
        .CLKFB_SEL("internal"),
        .DEVICE("GW2AR-18C")
    ) pll (
        .CLKOUT(sdram_clk),
        .CLKOUTP(sdram_clk_ps),
        .LOCK(locked),
        .CLKIN(clk27),
        .CLKFB(1'b0),
        .RESET(1'b0),
        .RESET_P(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0),
        .CLKOUTD(clk27_out), .CLKOUTD3()
    );

endmodule
