`timescale 1ns/1ps
// Dual-lane L1 Tick-to-Trade Pre-Trade Risk Gate Top Module.
// Instantiates two independent `risk_lane` engines (`u_bid_lane` and `u_ask_lane`)
// to exercise hierarchical scope trees, fuzzy signal search, and multi-instance
// RTL scope switching (`:VimwaveScope`) inside Neovim.
module order_gate_top (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        kill_switch,

    input  logic [31:0] cfg_min_price,
    input  logic [31:0] cfg_max_price,
    input  logic [15:0] cfg_max_pos,

    // Bid lane
    input  logic        bid_s_valid,
    output logic        bid_s_ready,
    input  logic [15:0] bid_order_id,
    input  logic [31:0] bid_price,
    input  logic [15:0] bid_qty,
    output logic        bid_m_valid,
    input  logic        bid_m_ready,
    output logic        bid_m_accept,
    output logic [2:0]  bid_m_reject_code,
    output logic [15:0] bid_cur_pos,

    // Ask lane
    input  logic        ask_s_valid,
    output logic        ask_s_ready,
    input  logic [15:0] ask_order_id,
    input  logic [31:0] ask_price,
    input  logic [15:0] ask_qty,
    output logic        ask_m_valid,
    input  logic        ask_m_ready,
    output logic        ask_m_accept,
    output logic [2:0]  ask_m_reject_code,
    output logic [15:0] ask_cur_pos
);
    logic [31:0] tick_seq;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tick_seq <= 32'd0;
        end else begin
            tick_seq <= tick_seq + 32'd1;
        end
    end

    logic [15:0] bid_m_order_id_unused;
    logic [31:0] bid_m_price_unused;
    logic [15:0] bid_m_qty_unused;

    risk_lane #(.LANE_ID(0)) u_bid_lane (
        .clk           (clk),
        .rst_n         (rst_n),
        .kill_switch   (kill_switch),
        .cfg_min_price (cfg_min_price),
        .cfg_max_price (cfg_max_price),
        .cfg_max_pos   (cfg_max_pos),
        .s_valid       (bid_s_valid),
        .s_ready       (bid_s_ready),
        .s_order_id    (bid_order_id),
        .s_price       (bid_price),
        .s_qty         (bid_qty),
        .m_valid       (bid_m_valid),
        .m_ready       (bid_m_ready),
        .m_accept      (bid_m_accept),
        .m_reject_code (bid_m_reject_code),
        .m_order_id    (bid_m_order_id_unused),
        .m_price       (bid_m_price_unused),
        .m_qty         (bid_m_qty_unused),
        .cur_pos       (bid_cur_pos)
    );

    logic [15:0] ask_m_order_id_unused;
    logic [31:0] ask_m_price_unused;
    logic [15:0] ask_m_qty_unused;

    risk_lane #(.LANE_ID(1)) u_ask_lane (
        .clk           (clk),
        .rst_n         (rst_n),
        .kill_switch   (kill_switch),
        .cfg_min_price (cfg_min_price),
        .cfg_max_price (cfg_max_price),
        .cfg_max_pos   (cfg_max_pos),
        .s_valid       (ask_s_valid),
        .s_ready       (ask_s_ready),
        .s_order_id    (ask_order_id),
        .s_price       (ask_price),
        .s_qty         (ask_qty),
        .m_valid       (ask_m_valid),
        .m_ready       (ask_m_ready),
        .m_accept      (ask_m_accept),
        .m_reject_code (ask_m_reject_code),
        .m_order_id    (ask_m_order_id_unused),
        .m_price       (ask_m_price_unused),
        .m_qty         (ask_m_qty_unused),
        .cur_pos       (ask_cur_pos)
    );
endmodule
