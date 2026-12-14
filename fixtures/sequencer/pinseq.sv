// pinseq: a programmable pin sequencer.
//
// The core knows nothing about SPI, I2C or UART. It replays a list of
// timed pin words from a small program RAM; the protocol lives entirely in
// the program (see the "compiler" tasks in tb_pinseq.sv).
//
// Program word (16 bit):
//   [15]    last  - stop after this word (pins keep its value)
//   [14:9]  pins  - level driven on pins[5:0] while the word is active
//   [8:0]   hold  - word stays active for hold+1 clock cycles
//
// Usage: write words with prog_we/prog_addr/prog_data while idle, then
// pulse start for one cycle. busy stays high until the last word expires.
`timescale 1ns / 1ps

module pinseq #(
    parameter int        AW   = 7,            // 2**AW program words
    parameter logic [5:0] IDLE = 6'b111001    // pins after reset
) (
    input  logic          clk,
    input  logic          rst_n,
    input  logic          prog_we,
    input  logic [AW-1:0] prog_addr,
    input  logic [15:0]   prog_data,
    input  logic          start,
    output logic          busy,
    output logic [AW-1:0] pc,
    output logic [5:0]    pins
);
    logic [15:0] mem [0:(1<<AW)-1];
    logic [8:0]  cnt;

    wire [15:0] word = mem[pc];

    always_ff @(posedge clk)
        if (prog_we && !busy) mem[prog_addr] <= prog_data;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0;
            pc   <= '0;
            cnt  <= '0;
            pins <= IDLE;
        end else if (!busy) begin
            if (start) begin                 // load word 0
                busy <= 1'b1;
                pc   <= '0;
                cnt  <= mem[0][8:0];
                pins <= mem[0][14:9];
            end
        end else if (cnt != 0) begin
            cnt <= cnt - 1'b1;               // hold current word
        end else if (word[15]) begin
            busy <= 1'b0;                    // last word expired
        end else begin                       // advance to next word
            pc   <= pc + 1'b1;
            cnt  <= mem[pc + 1'b1][8:0];
            pins <= mem[pc + 1'b1][14:9];
        end
    end
endmodule
