// Wire-level reference for one SPI mode 3 IMU register read, not a sensor model.
// Command = read flag | OUTX_L_G (0x22), followed by 12 zero dummy bytes.
`timescale 1ns/1ps
module burst;
    reg sck = 1, cs_n = 1, mosi = 0;
    reg [7:0] command = 8'h80 | 8'h22;
    integer frames;
    string output_path;
    task read_imu;
        #1000 cs_n = 0;
        for (integer i = 0; i < 104; i = i + 1) begin
            #250 sck = 0;
            mosi = i < 8 ? command[7-i] : 0;
            #250 sck = 1;
        end
        #250 cs_n = 1;
        #500;
    endtask

    initial begin
        if (!$value$plusargs("frames=%d", frames)) frames = 1;
        if (!$value$plusargs("vcd=%s", output_path)) output_path = "burst.vcd";
        $dumpfile(output_path);
        $dumpvars(0, sck, mosi, cs_n);
        repeat (frames) read_imu();
        $finish;
    end
endmodule
