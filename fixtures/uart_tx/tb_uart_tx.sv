`timescale 1ns/1ps

module tb_uart_tx;
    logic       clk = 1'b0;
    logic       rst_n = 1'b0;
    logic       tx_valid = 1'b0;
    logic [7:0] tx_data = 8'h00;
    logic       tx_ready;
    logic       tx_out;

    uart_tx #(.CLKS_PER_BIT(4)) dut (
        .clk      (clk),
        .rst_n    (rst_n),
        .tx_valid (tx_valid),
        .tx_data  (tx_data),
        .tx_ready (tx_ready),
        .tx_out   (tx_out)
    );

    task automatic tick;
        begin
            clk = 1'b0; #1;
            clk = 1'b1; #1;
        end
    endtask

    initial begin
        $dumpfile("uart_tx_iverilog.vcd");
        $dumpvars(0, tb_uart_tx);

        // Reset
        rst_n = 1'b0;
        repeat (4) tick();
        rst_n = 1'b1;
        repeat (2) tick();

        // Transmit "JS" (0x4A, 0x53)
        while (!tx_ready) tick();
        tx_data = 8'h4A;
        tx_valid = 1'b1;
        tick();
        tx_valid = 1'b0;
        while (!tx_ready) tick();
        repeat (4) tick();

        while (!tx_ready) tick();
        tx_data = 8'h53;
        tx_valid = 1'b1;
        tick();
        tx_valid = 1'b0;
        while (!tx_ready) tick();
        repeat (4) tick();

        $finish;
    end
endmodule
