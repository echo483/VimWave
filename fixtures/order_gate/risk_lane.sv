`timescale 1ns/1ps
// Pipelined 2-cycle Pre-Trade Risk Gate Lane (quant FPGA reference fixture).
// Exercises AXI-Stream valid/ready backpressure, wide price/position buses,
// FSM state decoding, reject-code decoding, and multi-instance scope switching.
module risk_lane #(
    parameter int LANE_ID = 0
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        kill_switch,

    // Risk limits (ticks / contracts)
    input  logic [31:0] cfg_min_price,
    input  logic [31:0] cfg_max_price,
    input  logic [15:0] cfg_max_pos,

    // Upstream order ingress (AXI-Stream-like)
    input  logic        s_valid,
    output logic        s_ready,
    input  logic [15:0] s_order_id,
    input  logic [31:0] s_price,
    input  logic [15:0] s_qty,

    // Downstream order egress
    output logic        m_valid,
    input  logic        m_ready,
    output logic        m_accept,
    output logic [2:0]  m_reject_code,
    output logic [15:0] m_order_id,
    output logic [31:0] m_price,
    output logic [15:0] m_qty,
    output logic [15:0] cur_pos
);
    typedef enum logic [1:0] {
        ST_ARMED        = 2'd0,
        ST_ACTIVE       = 2'd1,
        ST_BACKPRESSURE = 2'd2,
        ST_HALTED       = 2'd3
    } lane_state_t;

    localparam logic [2:0] RC_OK       = 3'd0;
    localparam logic [2:0] RC_COLLAR   = 3'd1;
    localparam logic [2:0] RC_POS_LIM  = 3'd2;
    localparam logic [2:0] RC_ZERO_QTY = 3'd3;
    localparam logic [2:0] RC_HALT     = 3'd4;

    lane_state_t lane_state;

    // Stage 1 pipeline registers (risk evaluation)
    logic        s1_valid;
    logic [15:0] s1_order_id;
    logic [31:0] s1_price;
    logic [15:0] s1_qty;
    logic [2:0]  s1_reject_code;

    wire pipe_stall = m_valid && !m_ready;
    assign s_ready  = !pipe_stall;

    // Combinational pre-trade checks on ingress beat
    logic        bad_collar;
    logic        bad_zero_qty;
    logic        bad_pos_lim;
    logic [2:0]  eval_reject_code;
    logic [16:0] proj_pos;

    always_comb begin
        bad_collar   = (s_price < cfg_min_price) || (s_price > cfg_max_price);
        bad_zero_qty = (s_qty == 16'd0);
        proj_pos     = {1'b0, cur_pos} + {1'b0, s_qty};
        bad_pos_lim  = proj_pos > {1'b0, cfg_max_pos};

        if (kill_switch) begin
            eval_reject_code = RC_HALT;
        end else if (bad_zero_qty) begin
            eval_reject_code = RC_ZERO_QTY;
        end else if (bad_collar) begin
            eval_reject_code = RC_COLLAR;
        end else if (bad_pos_lim) begin
            eval_reject_code = RC_POS_LIM;
        end else begin
            eval_reject_code = RC_OK;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lane_state     <= ST_ARMED;
            s1_valid       <= 1'b0;
            s1_order_id    <= 16'd0;
            s1_price       <= 32'd0;
            s1_qty         <= 16'd0;
            s1_reject_code <= RC_OK;
            m_valid        <= 1'b0;
            m_accept       <= 1'b0;
            m_reject_code  <= RC_OK;
            m_order_id     <= 16'd0;
            m_price        <= 32'd0;
            m_qty          <= 16'd0;
            cur_pos        <= 16'd0;
        end else begin
            // Track observable lane state
            if (kill_switch) begin
                lane_state <= ST_HALTED;
            end else if (pipe_stall) begin
                lane_state <= ST_BACKPRESSURE;
            end else if (s_valid || s1_valid || m_valid) begin
                lane_state <= ST_ACTIVE;
            end else begin
                lane_state <= ST_ARMED;
            end

            if (!pipe_stall) begin
                // Stage 1 capture
                s1_valid       <= s_valid;
                s1_order_id    <= s_order_id;
                s1_price       <= s_price;
                s1_qty         <= s_qty;
                s1_reject_code <= eval_reject_code;

                // Stage 2 egress commit
                m_valid        <= s1_valid;
                m_order_id     <= s1_order_id;
                m_price        <= s1_price;
                m_qty          <= s1_qty;
                m_reject_code  <= s1_reject_code;
                m_accept       <= s1_valid && (s1_reject_code == RC_OK) && !kill_switch;

                if (s1_valid && (s1_reject_code == RC_OK) && !kill_switch) begin
                    cur_pos <= cur_pos + s1_qty;
                end
            end
        end
    end
endmodule
