// Wire-level reference for one SPI mode 3 IMU register read, not a sensor model.
// Command = read flag | OUTX_L_G (0x22), followed by 12 zero dummy bytes.
`timescale 1ns/1ps
module burst;
    reg sck = 1, cs_n = 1, mosi = 0;
    reg [7:0] command = 8'h80 | 8'h22;
    initial begin
        $dumpfile("burst.vcd");
        $dumpvars(0, burst);
        #1000 cs_n = 0;
        for (integer i = 0; i < 104; i = i + 1) begin
            #250 sck = 0;
            mosi = i < 8 ? command[7-i] : 0;
            #250 sck = 1;
        end
        #250 cs_n = 1;
        #500 $finish;
    end
endmodule
