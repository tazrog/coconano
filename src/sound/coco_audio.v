// ---------------------------------------------------------------------------
// coco_audio.v -- CoCo 2 sound sources mixed into a 48 kHz PCM stream
//
// The machine has no sound chip.  Everything audible comes out of one analog
// IC (IC3, service manual 4.9) that contains a 6-bit DAC, a three-way source
// multiplexer and an enable, plus a single-bit line straight off PIA1.  The
// select lines are shared with the joystick comparator, so the same two bits
// choose which stick is being read AND which sound source reaches the output:
//
//   SelB SelA   joystick   sound source
//     0    0     Joy 0     DAC
//     0    1     Joy 1     cassette
//     1    0     Joy 2     cartridge
//     1    1     Joy 3     (no sound)
//
// SelA is PIA0 CA2, SelB is PIA0 CB2, and the enable (SNDEN) is PIA1 CB2.
// The manual is explicit about one thing that matters a great deal here:
// with SNDEN low, "all sound EXCEPT single bit sound is disabled".  The
// single-bit line is not one of the multiplexer's sources -- it is wired onto
// the output bus, and it moves that bus whether the mux is on or off.
//
// --- what the levels actually are ------------------------------------------
//
// The tables below are absolute voltages measured on real hardware by Ciaran
// Anscomb for XRoar (src/sound.c).  They matter because the single-bit line
// does not simply add to the DAC: it loads the bus, so enabling it changes
// the DAC's GAIN as well as its DC offset.  With the DAC selected, mux on:
//
//   single-bit pin an input   DAC spans 0.20 .. 4.70 V
//   single-bit driven low     DAC spans 0.18 .. 3.02 V
//   single-bit driven high    DAC spans 1.30 .. 4.70 V
//
// So a program that drives PB1 low is 4 dB quieter than one that leaves the
// pin alone, and toggling PB1 under a sustained note both shifts and squeezes
// the waveform.  That is the mechanism by which single-bit sound is audible.
// Modelling it as "add a fixed square wave" -- which this file used to do --
// gets the level wrong in every configuration and, worse, injects a click
// every time something writes PIA1 port B for an unrelated reason, because
// PB1 sits in the middle of the VDG mode bits.  Colour BASIC sets PIA1 DDRB
// to $F8, leaving PB1 an INPUT, so on a stock machine single-bit sound is off
// and the DAC gets the full 0.20-4.70 V span.
//
// --- and what happens when the mux is switched off --------------------------
//
// Nothing.  The bus holds its last voltage and the amplifier's coupling
// capacitor drains it away over tens of milliseconds.  So the bus holds here
// too, and a model that forces it to silence puts a full-amplitude step into
// the audio instead -- which was tried twice and heard as worse twice.
//
// That is not the whole of the "pop at each end of every sound" problem,
// though, and for a long time this file said it was.  The step is in the DAC's
// own DC, not in the switch: Colour BASIC's SOUND drives a unipolar staircase
// whose mean is half a volt short of mid-supply, so SNDEN rising and falling
// moves the bus average by 40% of full scale either way.  That is real, and a
// real machine has it too -- the difference is that a real machine's coupling
// capacitor is nowhere near as slow as the 3.7 Hz blocker at the end of this
// file, which stretched a click into a 40 ms thump.  See the DC blocker.
// ---------------------------------------------------------------------------

`default_nettype none

module coco_audio (
    input  wire        clk,           // 27 MHz
    input  wire        rst_n,

    input  wire [7:0]  pia1_pa_out,   // PA7..PA2 = 6-bit DAC
    input  wire [7:0]  pia1_pa_ddr,
    input  wire [7:0]  pia1_pb_out,   // PB1 = single-bit sound
    input  wire [7:0]  pia1_pb_ddr,   // PB1 direction: is the pin driven at all?
    input  wire        pia1_cb2,      // SNDEN
    input  wire        pia0_ca2,      // SelA
    input  wire        pia0_cb2,      // SelB
    input  wire        cas_in,        // squared cassette signal, as PIA1 PA0 sees it
    // Output volume over 64, from vol_osd.  64 is unity and the default, so at
    // full volume this stage is arithmetically absent and every level measured
    // elsewhere in this file still holds.  0 is mute.
    input  wire [6:0]  vol_mul,

    output reg         sample_stb,    // one clock per 48 kHz sample
    output reg signed [15:0] sample,
    output wire        pwm_out        // 1-bit sigma-delta, for a speaker
);

    localparam CLK_HZ = 27_000_000;
    localparam FS_HZ  = 48_000;

    // --- 48 kHz strobe ------------------------------------------------------
    // 27e6 / 48000 = 562.5 exactly, so adding the sample rate every clock and
    // subtracting the clock rate on overflow gives precisely 48000 strobes a
    // second with no drift.  The exactness matters: the sink recovers its
    // audio clock from the N/CTS pair, which asserts the rate really is 48 kHz.
    reg [25:0] acc;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc        <= 26'd0;
            sample_stb <= 1'b0;
        end else if (acc + FS_HZ >= CLK_HZ) begin
            acc        <= acc + FS_HZ - CLK_HZ;
            sample_stb <= 1'b1;
        end else begin
            acc        <= acc + FS_HZ;
            sample_stb <= 1'b0;
        end
    end

    // --- the audio bus -----------------------------------------------------
    //
    // Structure taken from XRoar's sound.c, which is the reference this core
    // is judged against and which in turn carries voltages measured off real
    // hardware.  Its mixer is, exactly:
    //
    //     if (mux_enabled) {
    //         sindex = sbs_enabled ? (sbs_level ? 2 : 1) : 0;
    //         gain   = source_gain_v  [mux_source][sindex];
    //         offset = source_offset_v[mux_source][sindex];
    //     } else {
    //         mux_output = 0.0;
    //         gain   = 0.0;
    //         offset = sbs_enabled ? source_offset_v[SOURCE_SINGLE_BIT][sindex]
    //                              : 0.0;
    //     }
    //     sample = mux_output * gain + offset;
    //
    // and its source order is DAC, TAPE, CART, AY, NONE, SINGLE_BIT indexed by
    // (CB2 << 1) | CA2 -- so the DAC really is multiplexer position 0, which
    // until now this core had assumed rather than checked.
    //
    // The secondary index is the single-bit line's state, and that is how the
    // single-bit SOUND reaches the bus while the multiplexer is enabled: the
    // DAC's floor moves from 0.18 V driven low to 1.30 V driven high.  It is
    // implicit, and that is exactly why it was fragile -- two switches were
    // once added to neutralise parts of this table and both silenced
    // single-bit tones as a side effect.  There are no such switches now.
    //
    // A previous attempt replaced all of this with a plain sum of sources.
    // That was wrong: it dropped the per-source gain changes, which are real,
    // and it was further from the reference rather than closer to it.
    localparam [12:0] MID_Q12 = 13'd2048;

    wire [1:0] src    = {pia0_cb2, pia0_ca2};
    wire       mux_en = pia1_cb2;
    wire       sbs_en = pia1_pb_ddr[1];
    wire       sbs_lv = pia1_pb_out[1];


    // 0 = single-bit pin undriven, 1 = driven low, 2 = driven high.
    //
    // This is the one thing in the whole audio path that changes the VOLUME
    // rather than the waveform, and it is worth being able to switch off.
    //
    // Physically it is real: the single-bit line and the DAC both drive the
    // summing node through resistors, so whether PB1 is an output at all, and
    // which way it is driving, changes how much of the node the DAC gets.
    // Measured off a real machine, the DAC's span is 4.50 V with the pin
    // undriven, 2.84 V driven low and 3.40 V driven high -- so a program that
    // merely makes PB1 an output drops the music 4.0 dB, and the floor moves
    // from 0.20 V to 1.30 V when it drives it high, which is 28% of full
    // scale arriving as a step.
    //
    // Correct, and also indistinguishable by ear from a fault -- which is why
    // there was once a switch to pin the gain to the undriven set.  It is
    // gone: the measured behaviour is the right one, and the switch's real
    // use was telling a modelling artefact from a bug while the sound was
    // still wrong.
    wire [1:0] sidx = sbs_en ? (sbs_lv ? 2'd2 : 2'd1) : 2'd0;

    // Undriven DAC bits contribute nothing.  Colour BASIC sets DDRA to $FE, so
    // in practice all six are outputs.
    wire [5:0] dac_pia = pia1_pa_out[7:2] & pia1_pa_ddr[7:2];
    wire [5:0] dac     = dac_pia;
    wire [12:0] dac_q12 = {dac, 6'd0} + {7'd0, dac};     // x65 -> 0..4095

    // What each multiplexer position is actually looking at.  Nothing is
    // plugged into the cartridge sound pin and position 3 is the Dragon's AY,
    // which a CoCo does not have -- both are zero, which is what XRoar does
    // with no delegate attached.  Only the cassette has a live signal.
    wire [12:0] cas_q12 = cas_in ? 13'd4095 : 13'd0;
    wire [12:0] sig_q12 = (src == 2'd0) ? dac_q12 :
                          (src == 2'd1) ? cas_q12 : MID_Q12;

    // Measured volts / 4.70 V, in Q12.  These are XRoar's tables verbatim.
    reg [12:0] gain_q12, offs_q12;
    always @(*) begin
        case ({src, sidx})
            // DAC:       4.50 / 2.84 / 3.40 V gain, 0.20 / 0.18 / 1.30 V offset
            4'b00_00: begin gain_q12 = 13'd3922; offs_q12 = 13'd174;  end
            4'b00_01: begin gain_q12 = 13'd2475; offs_q12 = 13'd157;  end
            4'b00_10: begin gain_q12 = 13'd2963; offs_q12 = 13'd1133; end
            // Tape:      0.50 / 0.40 / 0.50 V gain, 2.05 / 1.60 / 2.35 V offset
            4'b01_00: begin gain_q12 = 13'd436;  offs_q12 = 13'd1787; end
            4'b01_01: begin gain_q12 = 13'd349;  offs_q12 = 13'd1394; end
            4'b01_10: begin gain_q12 = 13'd436;  offs_q12 = 13'd2048; end
            // Cartridge: 4.70 / 2.84 / 3.40 V gain, 0.00 / 0.18 / 1.30 V offset
            4'b10_00: begin gain_q12 = 13'd4096; offs_q12 = 13'd0;    end
            4'b10_01: begin gain_q12 = 13'd2475; offs_q12 = 13'd157;  end
            4'b10_10: begin gain_q12 = 13'd2963; offs_q12 = 13'd1133; end
            // Position 3, the Dragon's AY: same rows, and no signal behind it
            4'b11_00: begin gain_q12 = 13'd4096; offs_q12 = 13'd0;    end
            4'b11_01: begin gain_q12 = 13'd2475; offs_q12 = 13'd157;  end
            default:  begin gain_q12 = 13'd2963; offs_q12 = 13'd1133; end
        endcase
    end

    // 3.90 V is where the single-bit line parks the bus with the multiplexer
    // disabled -- XRoar's SOURCE_SINGLE_BIT offset row, 0 / 0 / 3.90.
    localparam [12:0] SBS_HI = 13'd3399;

    reg  [25:0] prod;
    reg  [12:0] offs_d;
    reg  [12:0] gain_d;               // the row's gain, for the DC preload
    reg         mux_en_d, sbs_en_d, sbs_lv_d, none_d;
    reg  [12:0] dacq_d;               // the DAC alone, for the direct path
    reg         dacsel_d;             // ...and whether the mux is on it

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prod     <= 26'd0;
            offs_d   <= 13'd0;
            gain_d   <= 13'd0;
            mux_en_d <= 1'b0;
            sbs_en_d <= 1'b0;
            sbs_lv_d <= 1'b0;
            none_d   <= 1'b0;
            dacq_d   <= 13'd0;
            dacsel_d <= 1'b0;
        end else begin
            prod     <= sig_q12 * gain_q12;
            offs_d   <= offs_q12;
            gain_d   <= gain_q12;
            mux_en_d <= mux_en;
            sbs_en_d <= sbs_en;
            sbs_lv_d <= sbs_lv;
            none_d   <= (src == 2'd3);
            dacq_d   <= dac_q12;
            dacsel_d <= (src == 2'd0);
        end
    end

    // --- the single-bit line is an ADDITION, not an alternative --------------
    // PIA1 PB1 drives the audio summing node through its own resistor on real
    // hardware.  It is not switched by SNDEN and it does not replace the
    // multiplexer -- both arrive at the same node.
    //
    // Two DIFFERENT effects of one physical thing, and they must not be
    // confused again:
    //
    //   the SOUND    -- the line's own contribution to the summing node
    //   the LOADING  -- what it does to the DAC's span and floor
    //
    // The gain/offset table models both at once, which is elegant and was also
    // a trap: the two switches that once neutralised parts of it -- pin the
    // gain, bypass the model -- each silenced single-bit tones as a side
    // effect, because the table is where that sound lives too.  They needed an
    // additive term alongside, used exactly when the table was not carrying
    // it.  With the switches gone the table always carries it, and the term
    // with them.  Worth remembering before adding any switch here again.

    // The DAC level, held while the multiplexer is pointed elsewhere.  Held
    // separately from the sum so that a joystick scan freezes the DAC without
    // also freezing the single-bit line.
    reg  [12:0] dhold;
    wire [12:0] dnext = (mux_en_d && dacsel_d) ? dacq_d : dhold;

    reg [12:0] bus;

    // Position 3 is the one the manual calls "(no sound)", and an analogue
    // switch with no input selected does not output zero volts -- it outputs
    // nothing, and the bus keeps whatever charge it had.  Holding is both the
    // more physical answer and the quieter one, since the DC blocker takes a
    // held level away to silence on its own.  It also matters because position
    // 3 is one of the four a joystick scan passes through, so slamming to zero
    // there put a hard edge into the audio on every pass.
    //
    // Zeroing an undriven bus was tried, on the grounds that XRoar does it.
    // It measurably made things worse and was reverted.  Two attempts have now
    // been made to stop this bus holding -- a decay toward bias, then a hard
    // zero -- and both were reported as worse sound.  XRoar's mixer runs at a
    // different rate with different timing either side of it, so its choice
    // does not transfer.  Do not try a third without a measurement that
    // separates a transient from a note.
    //
    // --- direct mode ---------------------------------------------------------
    // Everything above this point is a model of the CoCo's ANALOGUE audio
    // circuit, and that is exactly what it sounds like.  Three measured
    // gain/offset sets per source; a DC floor that moves from 0.20 V to 1.30 V
    // when the single-bit line drives high; a bus that holds its charge when
    // nothing drives it.  Every one of those is real, and every one of them is
    // a level step, a volume change or a click that a listener hears as age.
    //
    // There was a switch here that took the model off -- one gain, no offsets,
    // no floors, the bus simply the DAC.  Deliberately less accurate, kept
    // only while the sound was still being argued about.  The model is right,
    // so it has gone.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)                   dhold <= 13'd0;
        else                          dhold <= dnext;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)                   bus <= 13'd0;
        else if (mux_en_d && !none_d) bus <= prod[24:12] + offs_d;
        // Position 3 leaves the bus exactly as SNDEN low does: driven by the
        // single-bit line if that pin is an output, and otherwise held.
        else if (sbs_en_d)            bus <= sbs_lv_d ? SBS_HI : 13'd0;
        // else HOLD: nothing is driving the bus, so it keeps its last voltage.
    end

    // --- pre-decimation low pass --------------------------------------------
    // This is the filter that actually decides whether the sound is smooth,
    // and the reason is what the source material is.  Clowns and Balloons --
    // and most CoCo music -- drives the DAC as a SQUARE wave: measured off the
    // real cartridge, only 3.3% of output samples change at all, the mean step
    // is 9807 of 32767, and the plateaus are 27 to 39 samples long, which is
    // the 661 and 786 Hz notes.  A square wave has odd harmonics forever, so
    // there is a great deal of energy above 24 kHz, and every bit of it folds
    // back into the audio band on decimation as INHARMONIC tones.  That is
    // what "not smooth" is: not a frequency response, a spray of partials
    // that do not belong to the note.
    //
    // A filter after the rate change cannot undo that, but it turns out it
    // can still help a lot, and understanding why took a measurement.  The
    // aliased junk lands mostly high in the band while a square wave's energy
    // is mostly low, so simply rolling off the top removes far more junk than
    // signal.  That is what the old 1-2-1 average was really doing -- not the
    // -39 dB of alias rejection its comment claimed, which a post-decimation
    // filter genuinely cannot deliver, but 10 dB of junk-to-harmonic ratio,
    // bought with 11.7 dB of treble at 15 kHz.  Removing it on the strength of
    // the rejection argument alone made the music rougher, correctly reported
    // as such, and that is what these three poles are here to fix properly.
    //
    // Attenuating before the rate change removes the junk at source instead,
    // so the treble does not have to be spent on it.  Three one-pole sections
    // at 16.8 kHz, measured on a square wave snapped to the E clock exactly
    // as a CPU write would be:
    //
    //                            inharmonic junk    3 kHz    8 kHz   15 kHz
    //   old, box + 1-2-1             -41.9 dB       -0.39    -2.90   -11.65
    //   box + compensator only       -31.3 dB       +0.03    +0.13    -0.06
    //   these three + compensator    -50.8 dB       -0.38    -2.53    -7.68
    //
    // Better than the old chain on every axis at once: 8.9 dB less junk than
    // it, and still 4 dB more treble at 15 kHz.
    //
    // Ten fractional bits are not optional.  y += (x - y) >> 8 on plain
    // integers cannot move at all while |x - y| < 256, which on a 0..4095 bus
    // is a sixteenth of full scale of pure dead zone; in Q10 the stall band is
    // a quarter of one bus LSB.
    localparam PRE_K = 8;
    localparam PRE_F = 10;

    wire signed [24:0] pre_in = $signed({2'b00, bus, {PRE_F{1'b0}}});

    reg signed [24:0] s1, s2, s3;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s1 <= 25'sd0;
            s2 <= 25'sd0;
            s3 <= 25'sd0;
        end else begin
            s1 <= s1 + ((pre_in - s1) >>> PRE_K);
            s2 <= s2 + ((s1     - s2) >>> PRE_K);
            s3 <= s3 + ((s2     - s3) >>> PRE_K);
        end
    end

    // Back to the plain 13-bit bus scale the boxcar expects.  The selected
    // stage tracks a non-negative input so it cannot go negative in practice,
    // but the shift is arithmetic and the clamp costs nothing.
    //
    // How many poles is a judgement call, not a fact, and it was made twice on
    // opposite impressions -- "not smooth" bought a third pole, "not clear"
    // would sell it again.  Measured on a 661 Hz square deliberately NOT a
    // submultiple of 48 kHz, so that aliases land between harmonics instead of
    // on top of them:
    //
    //                 inharmonic junk    3 kHz    8 kHz   15 kHz
    //   off               -23.6 dB       0.00     0.00     0.00
    //   1 pole            -28.6         -0.17    -1.01    -2.59
    //   2 poles           -32.3         -0.33    -2.02    -5.19
    //   3 poles           -34.5         -0.49    -3.02    -7.79
    //
    // Every pole is about 3.5 dB less junk for 2.6 dB less treble at 15 kHz,
    // all the way down, so there is no measurement that picks a winner -- it
    // depends entirely on which artefact the listener minds more.  XRoar, the
    // reference, band-limits nothing whatsoever and is therefore the "off"
    // row; its 48 kHz output measures 15.6 dB more energy in 20-24 kHz than
    // its own 192 kHz rendering of the same music, which is that aliasing.
    //
    // Where to tap used to be a setting -- one, two, three poles or none --
    // because how many to use is a judgement call rather than a measurement.
    // All three, which is what it defaulted to and what the numbers below
    // argue for, is now simply what it does.
    wire [12:0] pre_out = s3[24] ? 13'd0 : s3[PRE_F+12:PRE_F];

    // --- decimation ---------------------------------------------------------
    // 27 MHz down to 48 kHz.  The bus moves on a 37 ns grid, so its step edges
    // carry energy into the megahertz; without band-limiting first all of that
    // folds back into the audio band as inharmonic grit.
    //
    // Summing every clock between samples is a sinc with its first null at the
    // sample rate: deep where the aliases are, flat where the music is, and
    // cheaper than a filter -- an adder and a shift, no multiply.  The
    // accumulator RESETS each period, which matters more than it looks: at
    // 27 MHz / 48 kHz = 562.5 the strobe alternates between 562 and 563
    // clocks, and a window that restarts each time simply averages whatever
    // it is given.  A running CIC integrator does not survive that at all --
    // its accumulators grow without bound and a comb delay that jitters by
    // one sample never cancels them.  Built and measured: a third-order CIC
    // here diverges to full-scale saturation inside 40 output samples.
    //
    // This used to cascade the boxcar with a 1-2-1 average of the DECIMATED
    // stream, on the reasoning that the pair is a cubic sinc with -39 dB
    // sidelobes rather than the boxcar's -13 dB.  It is not, and it cost
    // 4.7 dB at 10 kHz for nothing.  A filter running at the output rate has
    // by construction almost the same response at f as at k*Fs +/- f, so it
    // attenuates an image and the signal that image lands on by the same
    // amount: the ratio between them -- the entire meaning of alias rejection
    // -- cannot move.  Swept numerically, worst case stayed exactly where the
    // boxcar left it, -13.9 dB, which is content near 40 kHz folding onto
    // 8 kHz.  Only filtering BEFORE the rate change can change that, and the
    // window would have to slide rather than reset -- 562 taps of shift
    // register, half the device's flip-flops.  Not worth it for a source
    // whose own reference emulator band-limits nothing whatsoever.
    //
    // So the 1-2-1 is gone and the treble it was taking comes back:
    //
    //                     8 kHz    10 kHz    15 kHz    worst image
    //   old (box+1-2-1)   -2.9     -4.6      -11.7       -13.9 dB
    //   box alone         -0.4     -0.6       -1.4       -13.9 dB
    //   box + comp        +0.1     +0.1       -0.1       -13.9 dB
    //
    // An earlier version put a one-pole IIR at 8.4 kHz here instead, which was
    // the wrong instrument twice over: at 6 dB/octave it is barely 9 dB down
    // by Nyquist, so it hardly touched the aliasing it was there for, while
    // taking the top off everything audible -- muffled and gritty at once.
    reg  [21:0] avg_acc;
    wire [12:0] avg_out = avg_acc[21:9];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)          avg_acc <= 22'd0;
        else if (sample_stb) avg_acc <= {9'd0, pre_out};
        else                 avg_acc <= avg_acc + {9'd0, pre_out};
    end

    // The sum is divided by 512 rather than the true 562.5, because a shift is
    // free and a divider is not.  That is a fixed 0.8 dB of gain, which is a
    // volume change and nothing else.

    // --- droop compensation -------------------------------------------------
    // The boxcar still sags a little towards Nyquist.  [-1, 18, -1]/16 rises
    // by just about the same amount, leaving the passband flat within 0.2 dB
    // to 15 kHz.  Being at the output rate it cannot touch the alias
    // rejection either way -- which is exactly why it is safe here and why
    // the 1-2-1 was pointless there.  It overshoots a step by only 6%, so the
    // output gain below stays where it was measured.
    reg [12:0] k0, k1, k2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            k0 <= 13'd0; k1 <= 13'd0; k2 <= 13'd0;
        end else if (sample_stb) begin
            k0 <= avg_out; k1 <= k0; k2 <= k1;
        end
    end

    wire [18:0] k1_18   = {2'd0, k1, 4'd0} + {4'd0, k1, 1'b0};   // 16*k1 + 2*k1
    wire [18:0] ends_sum = {6'd0, k0} + {6'd0, k2};

    // Signed, and kept signed downstream: the compensator legitimately
    // undershoots below zero just before a rising edge, and clamping that at
    // zero would clip the pre-echo back into the grit this is meant to remove.
    wire signed [19:0] comp_q = ($signed({1'b0, k1_18})
                              -  $signed({1'b0, ends_sum})) >>> 4;

    wire signed [13:0] filt = (comp_q >  20'sd8191) ?  14'sd8191
                            : (comp_q < -20'sd8192) ? -14'sd8192
                            :                          comp_q[13:0];

    // --- DC blocker ---------------------------------------------------------
    // The bus is an absolute voltage, not a waveform: silence sits at whatever
    // the last DAC value left behind, and every change of source or of the
    // single-bit state moves the floor by a large fraction of full scale.  The
    // amplifier is capacitor-coupled and none of that reaches the speaker, so
    // the same slow-moving average is removed here.
    //
    // The corner is about 3.7 Hz.  MiSTer's audio pipeline uses 15 Hz and this
    // followed it for a while, but on the same peak-versus-sustained
    // measurement that settled the decay above, 3.7 Hz is better on both
    // counts here -- bass rms 1615 against 1505, and a slightly LOWER
    // transient peak.  MiSTer filters and resamples differently enough either
    // side of its blocker that its choice does not transfer.
    localparam DC_K = 11;

    // filt << DC_K reaches 4502 * 512, so 26 bits stays comfortable (and left
    // as it is, so the corner can be moved again without resizing).
    reg  signed [25:0] dc_acc;
    wire signed [14:0] dc_y = dc_acc[DC_K+14:DC_K];

    // --- the click at each end of a note ------------------------------------
    // Measured, finally, rather than reasoned about.  tools/sound_trace.py
    // boots the real ROMs on the 6809 core in sim/, types SOUND, and logs every
    // change of the five signals this module reads.  What Colour BASIC actually
    // does is drive the DAC with a 0 / 31 / 63 / 31 staircase -- a three-level
    // triangle, not a square -- and raise SNDEN with the DAC still parked at 0.
    //
    // So the bus is unipolar: 174 at rest, and 174..4095 with a mean near 2103
    // while the note plays.  Every SNDEN edge is therefore a 1929-count step in
    // the bus's DC, and the blocker below needs 43 ms to integrate that away.
    // On the real trace, at the output:
    //
    //                      note pk   note rms   onset pk   60 ms after SNDEN low
    //   bus holds, 3.7 Hz    15533     10569      31171      13930 pk, 2989 rms
    //
    // The onset is 4.1 dB LOUDER than the note it belongs to and takes 40 ms to
    // settle; the tail sits at -14 791 and decays for as long again.  Sub-60 Hz
    // it carries 11 535 against the note's own 4845.  That is the pop.
    //
    // A faster corner cannot fix it.  Any linear high-pass has H(inf) = 1, so a
    // step arrives at full height whatever the corner is; sweeping DC_K down to
    // 6 (119 Hz) only reached 23 632 and cost real bass.  What fixes it is
    // telling the blocker where the new operating point IS instead of making it
    // integrate its way there -- the coupling capacitor arriving pre-charged.
    // On an SNDEN edge the accumulator is loaded with the DC the bus is about
    // to sit at:
    //
    //   mux turning ON    the selected row's centre, offs + gain/2, which is
    //                     exactly the mean of a source using its full span
    //   mux turning OFF   whatever the bus is about to hold, which is the same
    //                     expression the bus itself uses
    //
    // Measured on three consecutive notes with that in place: the tail drops
    // from 13 930 peak / 2989 rms to 119 / 26, the onset from 30 177 to 16 730
    // against a settled peak of 15 911, sub-60 Hz transient energy down 12 dB
    // at the start and 16 dB at the end, and the note's own rms unchanged in
    // the third digit (10 496 -> 10 495).
    //
    // The claim that used to sit here -- "a joystick scan does not reach it:
    // that changes `src`, not `mux_en`" -- is WRONG, and measurement is what
    // showed it.  Downland drops SNDEN while it sweeps the DAC to read the
    // stick, which is the polite thing to do and exactly what the real machine
    // wants, and it does so three times a frame: tools/sound_trace.py counts
    // 3306 SNDEN edges in 9.6 seconds, or 344 a second.
    //
    // So the preload was firing 344 times a second in any game that reads a
    // joystick, slamming the DC accumulator to a new value in the middle of
    // whatever note was playing.  It is meant for the two edges of a note, not
    // for a mute that lasts a few hundred microseconds.
    //
    // Hence ISOLATED edges only.  BASIC's SOUND puts its two edges hundreds of
    // milliseconds apart; a joystick mute and anything using SNDEN as an
    // output are milliseconds apart at most.  25 ms sits between with room on
    // both sides: below 40 Hz there is nothing an ear calls a note, and the
    // blocker's own corner is 3.7 Hz, so an edge that close to the last one
    // has no settled DC to remove anyway.
    reg mux_en_q;

    localparam [19:0] EDGE_GAP = 20'd675_000;        // 25 ms at 27 MHz
    reg [19:0] edge_age;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)                    edge_age <= EDGE_GAP;
        else if (mux_en_d != mux_en_q) edge_age <= 20'd0;
        else if (edge_age != EDGE_GAP) edge_age <= edge_age + 20'd1;
    end

    wire [12:0] dc_tgt = mux_en_d ? (offs_d + {1'b0, gain_d[12:1]})
                       : sbs_en_d ? (sbs_lv_d ? SBS_HI : 13'd0)
                       :            bus;

    wire dc_load = (mux_en_d != mux_en_q) && (edge_age == EDGE_GAP);
    wire signed [25:0] dc_pre = $signed({13'd0, dc_tgt}) <<< DC_K;

    wire signed [16:0] filt_s = {{3{filt[13]}}, filt};
    wire signed [16:0] dc_s   = {{2{dc_y[14]}}, dc_y};
    wire signed [16:0] diff   = filt_s - dc_s;

    // x7 to the output.  Modelled against the DAC trace taken out of the real
    // ROM, Colour BASIC's SOUND command peaks above 60% of full scale where
    // the old path managed 33%: it centred a 6-bit value on zero and shifted
    // it up by 8, spending most of the available range on nothing.  That is
    // 5.4 dB.
    //
    // This was long described as "the largest factor that clips no sample at
    // all".  That is not true and the claim is not being reinstated: a
    // synthetic full-scale square on the DAC with tape monitoring on reaches
    // about 5276 on the bus, which at x7 asks for 36 900 of a possible
    // 32 767, and bit-accurate modelling clipped 100 samples in a third of a
    // second.  x6 was tried for that reason and was reported as worse sound,
    // so x7 stands: the figure was measured against a real DAC trace, which
    // never asks for full scale and never has the tape monitor on at the same
    // time, and the clamp below catches the synthetic case.
    wire signed [20:0] dsx    = {{4{diff[16]}}, diff};
    wire signed [20:0] scaled = (dsx <<< 3) - dsx;

    // ...and then the volume, which is the only thing between here and the
    // HDMI packetiser and the 1-bit pin, so both move together.
    wire signed [28:0] vprod = scaled * $signed({1'b0, vol_mul});
    wire signed [28:0] vscaled = vprod >>> 6;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dc_acc   <= 26'sd0;
            sample   <= 16'sd0;
            mux_en_q <= 1'b0;
        end else begin
            mux_en_q <= mux_en_d;

            // The preload wins over the integrator on the one clock they can
            // coincide: the whole point is to discard the old operating point.
            if (dc_load)
                dc_acc <= dc_pre;
            else if (sample_stb)
                dc_acc <= dc_acc + {{12{filt[13]}}, filt}
                                 - {{11{dc_y[14]}}, dc_y};

            if (sample_stb)
                sample <= (vscaled >  29'sd32767) ?  16'sd32767
                        : (vscaled < -29'sd32768) ? -16'sd32768
                        :                            vscaled[15:0];
        end
    end

    // --- 1-bit sigma-delta output -------------------------------------------
    // Drives a pin that can feed a small amplifier or a piezo through an RC
    // filter.  Its real purpose is diagnostic: it proves whether the CoCo is
    // generating sound at all, independently of whether the HDMI sink is
    // accepting the audio stream.
    reg [16:0] sd_acc;
    wire [15:0] unsigned_sample = {~sample[15], sample[14:0]};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) sd_acc <= 17'd0;
        else        sd_acc <= {1'b0, sd_acc[15:0]} + {1'b0, unsigned_sample};
    end

    assign pwm_out = sd_acc[16];

endmodule

`default_nettype wire
