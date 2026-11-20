// ---------------------------------------------------------------------------
// sim_fast_stubs.v -- empty stand-ins for the blocks a program cannot see
//
// tools/coco3_sim.py --fast compiles these IN PLACE OF the HDMI transmitter,
// the sound path, the menu's drawing, the volume bar and the pillarbox.  None
// of them is on the 6809's bus: a program that runs with them runs the same
// without them, and iverilog spends most of every clock inside them.  The
// picture still comes out of gime_video, so --frame works; what is lost is
// the menu overlay on it and the TMDS stream.  Anything that tests THOSE
// blocks uses the real ones (the default).
// ---------------------------------------------------------------------------
`default_nettype none

module hdmi_tx #(parameter H_ACTIVE = 720) (
    input  wire        pclk, fclk, rst_n, audio_en,
    input  wire [9:0]  h_total, v_active, v_total,
    input  wire        pal, aspect16,
    input  wire [9:0]  cx, cy,
    input  wire [7:0]  red, green, blue,
    input  wire        hsync_n, vsync_n, de,
    input  wire        sample_stb,
    input  wire signed [15:0] sample,
    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p, tmds_d_n
);
    assign tmds_clk_p = 1'b0; assign tmds_clk_n = 1'b1;
    assign tmds_d_p = 3'd0;   assign tmds_d_n = 3'd7;
endmodule

module coco_audio (
    input  wire        clk, rst_n,
    input  wire [7:0]  pia1_pa_out, pia1_pa_ddr, pia1_pb_out, pia1_pb_ddr,
    input  wire        pia1_cb2, pia0_ca2, pia0_cb2, cas_in,
    input  wire [6:0]  vol_mul,
    output reg         sample_stb,
    output reg signed [15:0] sample,
    output wire        pwm_out
);
    initial begin sample_stb = 1'b0; sample = 16'sd0; end
    assign pwm_out = 1'b0;
endmodule

module vol_osd (
    input  wire        clk, rst_n,
    input  wire [9:0]  hcount, vcount, v_active,
    input  wire        key_up, key_down, key_mute,
    output wire [6:0]  vol_mul,
    output reg  [3:0]  level,
    output reg         muted,
    output wire        osd_on,
    output wire [23:0] osd_rgb
);
    initial begin level = 4'd10; muted = 1'b0; end
    assign vol_mul = 7'd64; assign osd_on = 1'b0; assign osd_rgb = 24'd0;
endmodule

module menu_overlay (
    input  wire        clk, rst_n,
    input  wire [9:0]  hcount, vcount, v_active,
    input  wire        active,
    input  wire [2:0]  level,
    input  wire [7:0]  sel, folder_base, folder_files, first_file, total_rows,
    input  wire [15:0] settings,
    input  wire [127:0] dir_bits,
    input  wire [1:0]  fold_cat, fold_depth,
    input  wire [3:0]  drv_listed,
    input  wire        tape_listed,
    input  wire [6:0]  rs_idx,
    input  wire        rs_seen, rs_std, ren_edit,
    input  wire [3:0]  ren_pos,
    input  wire [47:0] ren_keys,
    input  wire [6:0]  ren_idx,
    input  wire        ren_fail, ren_why,
    input  wire [3:0]  drv_have,
    input  wire [27:0] drv_idxs,
    input  wire [1:0]  act_drive, mk_stat,
    input  wire [7:0]  new_num,
    input  wire [2:0]  msg,
    input  wire        no_basic, tape_mounted,
    input  wire [6:0]  tape_idx,
    input  wire        tape_home, tape_atend, cfg_present, cfg_valid,
    input  wire        view_on, view_ready,
    input  wire [8:0]  view_start,
    input  wire [9:0]  view_len,
    output wire [9:0]  view_end,
    output wire [10:0] name_addr,
    input  wire [7:0]  name_char,
    output wire [10:0] cg_addr,
    input  wire [7:0]  cg_data,
    output reg         ovl_on,
    output reg  [23:0] ovl_rgb
);
    initial begin ovl_on = 1'b0; ovl_rgb = 24'd0; end
    assign name_addr = 11'd0; assign cg_addr = 11'd0; assign view_end = 10'd0;
endmodule

module pillarbox (
    input  wire        clk,
    input  wire [9:0]  hcount, vcount, wx, wy,
    input  wire [23:0] rgb_in,
    output reg  [23:0] rgb_out
);
    always @(posedge clk) rgb_out <= rgb_in;
endmodule

`default_nettype wire
