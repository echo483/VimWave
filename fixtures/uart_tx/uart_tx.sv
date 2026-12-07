// Minimal synthesizable 8N1 UART transmitter.
// Serves as both a real Verilator FST test fixture for vimwave
// and a clean baseline block for Tiny Tapeout / protocol-emulator experiments.
module uart_tx #(
    parameter int CLKS_PER_BIT = 4
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       tx_valid,
    input  logic [7:0] tx_data,
    output logic       tx_ready,
    output logic       tx_out
);
    typedef enum logic [1:0] {
        ST_IDLE  = 2'd0,
        ST_START = 2'd1,
        ST_DATA  = 2'd2,
        ST_STOP  = 2'd3
    } state_t;

    state_t      state;
    logic [15:0] clk_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  shift_reg;

    assign tx_ready = (state == ST_IDLE);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= ST_IDLE;
            clk_cnt   <= '0;
            bit_idx   <= '0;
            shift_reg <= '0;
            tx_out    <= 1'b1;
        end else begin
            case (state)
                ST_IDLE: begin
                    tx_out  <= 1'b1;
                    clk_cnt <= '0;
                    bit_idx <= '0;
                    if (tx_valid) begin
                        shift_reg <= tx_data;
                        state     <= ST_START;
                    end
                end

                ST_START: begin
                    tx_out <= 1'b0;
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        state   <= ST_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                ST_DATA: begin
                    tx_out <= shift_reg[bit_idx];
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        if (bit_idx == 3'd7) begin
                            bit_idx <= '0;
                            state   <= ST_STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                ST_STOP: begin
                    tx_out <= 1'b1;
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        state   <= ST_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
            endcase
        end
    end
endmodule
