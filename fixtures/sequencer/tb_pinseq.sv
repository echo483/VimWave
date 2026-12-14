// Self-checking testbench for pinseq. The same file drives the RTL
// (pinseq.sv) and the Yosys netlist (gates.v); only $dumpfile differs, set
// with +vcd=<file>. Only the tb-level wires listed in $dumpvars are dumped,
// so rtl.vcd and gates.vcd carry identical signal names.
//
// The tb "compiles" three protocol transfers into timed pin words, loads
// them, runs the sequencer, and decodes the pins with independent monitors.
`timescale 1ns / 1ps

module tb;
    localparam int CLK_NS = 100;          // 10 MHz sequencer clock
    localparam int SPI_HALF = 5;          // SCLK 1 MHz   (5 cycles per half)
    localparam int I2C_Q    = 25;         // SCL 100 kHz  (4 x 25 cycles)
    localparam int UART_BIT = 10;         // 1 000 000 baud (10 cycles/bit)

    // pin index: 0 cs_n, 1 sclk, 2 mosi, 3 scl, 4 sda, 5 tx
    localparam logic [5:0] IDLE = 6'b111001;

    logic        clk = 0, rst_n = 0, prog_we = 0, start = 0;
    logic [6:0]  prog_addr = 0;
    logic [15:0] prog_data = 0;
    wire         busy;
    wire  [6:0]  pc;
    wire  [5:0]  pins;

    wire spi_cs_n = pins[0];
    wire spi_sclk = pins[1];
    wire spi_mosi = pins[2];
    wire i2c_scl  = pins[3];
    wire i2c_sda  = pins[4];
    wire uart_tx  = pins[5];

    pinseq dut (.clk, .rst_n, .prog_we, .prog_addr, .prog_data,
                .start, .busy, .pc, .pins);

    always #(CLK_NS/2) clk = ~clk;

    // ---------------- expected traffic ----------------
    byte spi_exp[$]  = '{8'h9A, 8'h51};
    byte i2c_exp[$]  = '{8'h90, 8'h2E};   // addr 0x48 + W, data 0x2E
    byte uart_exp[$] = '{8'h4B, 8'h0A};   // "K\n"

    // ---------------- program "compiler" ----------------
    logic [15:0] prog [128];
    int          n = 0;
    logic [5:0]  p = IDLE;                // pin state being built

    task emit(int cycles);      // drive p for `cycles` clocks
        if (cycles < 1 || cycles > 512) $fatal(1, "hold exceeds 9-bit encoding");
        if (n == 128) $fatal(1, "program exceeds 128 words");
        prog[n] = {1'b0, p, 9'(cycles - 1)};
        n++;
    endtask

    task spi_byte(byte b);      // mode 0, MSB first, cs_n held low
        for (int i = 7; i >= 0; i--) begin
            p[1] = 0; p[2] = b[i]; emit(SPI_HALF);   // setup on low SCLK
            p[1] = 1;              emit(SPI_HALF);   // sample on rising
        end
    endtask

    task i2c_bit(bit v);        // change SDA only while SCL low
        p[3] = 0; p[4] = v; emit(I2C_Q);
        p[3] = 1;           emit(2 * I2C_Q);
        p[3] = 0;           emit(I2C_Q);
    endtask

    task i2c_byte(byte b);      // 8 data bits + ACK (idealised 0)
        for (int i = 7; i >= 0; i--) i2c_bit(b[i]);
        i2c_bit(0);
    endtask

    task uart_byte(byte b);     // 8N1, LSB first
        p[5] = 0; emit(UART_BIT);
        for (int i = 0; i < 8; i++) begin p[5] = b[i]; emit(UART_BIT); end
        p[5] = 1; emit(UART_BIT);
    endtask

    task compile();
        emit(10);                                         // idle lead-in
        p[0] = 0; emit(SPI_HALF);                         // CS falls
        foreach (spi_exp[i]) spi_byte(spi_exp[i]);
        p[1] = 0; emit(SPI_HALF);
        p[0] = 1; p[2] = 0; emit(10);                     // CS rises
        p[4] = 0; emit(I2C_Q);                            // START
        foreach (i2c_exp[i]) i2c_byte(i2c_exp[i]);
        p[3] = 0; p[4] = 0; emit(I2C_Q);                  // STOP
        p[3] = 1;           emit(I2C_Q);
        p[4] = 1;           emit(2 * I2C_Q);
        foreach (uart_exp[i]) uart_byte(uart_exp[i]);
        emit(10);
        prog[n-1][15] = 1'b1;                             // mark last
    endtask

    // ---------------- independent monitors ----------------
    byte spi_got[$], i2c_got[$], uart_got[$];
    int  errors = 0;

    task fail(string msg);
        $display("FAIL @%0t: %s", $time, msg);
        errors++;
    endtask

    // SPI mode 0: sample MOSI on SCLK rise; SCLK must be low at CS edges.
    // Fixed wire contract, independent of the program's cycle constants.
    time last_spi, last_i2c;
    always @(negedge spi_cs_n) last_spi = 0;
    always @(spi_sclk) if (rst_n && !spi_cs_n) begin
        if (last_spi != 0 && $time - last_spi != 500ns) fail("SPI half-period");
        last_spi = $time;
    end
    always @(posedge i2c_scl) if (rst_n && busy) begin
        if (last_i2c != 0 && $time - last_i2c != 10us) fail("I2C period");
        last_i2c = $time;
    end
    byte spi_sh; int spi_n = 0;
    always @(posedge spi_sclk) if (!spi_cs_n) begin
        spi_sh = {spi_sh[6:0], spi_mosi};
        if (++spi_n == 8) begin spi_got.push_back(spi_sh); spi_n = 0; end
    end
    always @(spi_cs_n) if (rst_n && spi_sclk !== 0) fail("SCLK high at CS edge");
    always @(posedge spi_cs_n) if (spi_n != 0) fail("partial SPI byte");

    // I2C: START/STOP = SDA edge while SCL high. A bit is sampled on SCL
    // rise and committed on SCL fall, so the SCL rise before STOP is ignored.
    byte i2c_sh; int i2c_n = -1;          // -1: not inside a transfer
    bit  i2c_bit_v, i2c_seen;             // seen: SCL rose since START
    always @(negedge i2c_sda) if (i2c_scl === 1) begin
        i2c_n = 0; i2c_seen = 0;
    end
    always @(posedge i2c_sda) if (i2c_scl === 1) begin
        if (i2c_n > 0) fail("STOP mid-byte");
        i2c_n = -1;
    end
    always @(posedge i2c_scl) begin i2c_bit_v = i2c_sda; i2c_seen = 1; end
    always @(negedge i2c_scl) if (i2c_n >= 0 && i2c_seen) begin
        if (i2c_n < 8) i2c_sh = {i2c_sh[6:0], i2c_bit_v};
        if (++i2c_n == 9) begin
            if (i2c_bit_v !== 0) fail("I2C NACK");
            i2c_got.push_back(i2c_sh); i2c_n = 0;
        end
    end

    // UART 8N1: sample mid-bit, timed from the start-bit falling edge.
    localparam real BIT_NS = 1000.0; // fixed 1 Mbaud receiver
    always @(negedge uart_tx) if (rst_n && busy) begin : rx
        byte b;
        #(BIT_NS / 2) if (uart_tx !== 0) fail("UART false start");
        for (int i = 0; i < 8; i++) begin #(BIT_NS) b[i] = uart_tx; end
        #(BIT_NS) if (uart_tx !== 1) fail("UART framing error");
        uart_got.push_back(b);
    end

    task expect_bytes(string name, byte got[$], byte exp[$]);
        string s;
        s = "";
        foreach (got[i]) s = {s, $sformatf(" %02h", got[i])};
        $display("%-4s got:%s", name, s);
        if (got.size() != exp.size()) fail({name, " byte count"});
        else foreach (exp[i])
            if (got[i] !== exp[i]) fail($sformatf("%s[%0d] %02h != %02h",
                                                  name, i, got[i], exp[i]));
    endtask

    // ---------------- run ----------------
    string vcd;
    initial begin
        if (!$value$plusargs("vcd=%s", vcd)) vcd = "rtl.vcd";
        $dumpfile(vcd);
        $dumpvars(0, clk, rst_n, start, busy, pc, pins, spi_cs_n, spi_sclk,
                  spi_mosi, i2c_scl, i2c_sda, uart_tx);

        compile();
        $display("program: %0d words", n);
        repeat (2) @(posedge clk);
        rst_n <= 1; // release after sampling this edge
        for (int i = 0; i < n; i++) begin
            @(negedge clk); prog_we = 1; prog_addr = 7'(i); prog_data = prog[i];
        end
        @(negedge clk); prog_we = 0; start = 1;
        @(negedge clk); start = 0;
        if (!busy) fail("not busy after start");

        fork
            wait (!busy);
            begin #10ms; fail("timeout"); end
        join_any
        repeat (5) @(posedge clk);
        if (pins !== IDLE) fail("pins not idle at end");

        expect_bytes("SPI",  spi_got,  spi_exp);
        expect_bytes("I2C",  i2c_got,  i2c_exp);
        expect_bytes("UART", uart_got, uart_exp);
        if (errors == 0) $display("PASS %s", vcd);
        else             $fatal(1, "FAIL %s (%0d errors)", vcd, errors);
        $finish;
    end
endmodule
