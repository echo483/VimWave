#include "Vorder_gate_top.h"
#include "verilated.h"
#include "verilated_fst_c.h"
#include <cstdint>

static vluint64_t sim_time = 0;

static void step_cycle(Vorder_gate_top* dut, VerilatedFstC* tfp) {
    dut->clk = 0;
    dut->eval();
    tfp->dump(sim_time);
    sim_time += 5; // 100 MHz clock (10 ns period)

    dut->clk = 1;
    dut->eval();
    tfp->dump(sim_time);
    sim_time += 5;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Verilated::traceEverOn(true);

    auto* dut = new Vorder_gate_top;
    auto* tfp = new VerilatedFstC;
    dut->trace(tfp, 99);
    tfp->set_time_unit("1ns");
    tfp->set_time_resolution("1ns");
    tfp->open("order_gate.fst");

    // Reset + configure collar [9900 .. 10100] ticks ($99.00 .. $101.00), max pos 100
    dut->rst_n = 0;
    dut->kill_switch = 0;
    dut->cfg_min_price = 9900;
    dut->cfg_max_price = 10100;
    dut->cfg_max_pos = 100;
    dut->bid_s_valid = 0;
    dut->bid_m_ready = 1;
    dut->ask_s_valid = 0;
    dut->ask_m_ready = 1;

    for (int i = 0; i < 3; ++i) step_cycle(dut, tfp);
    dut->rst_n = 1;
    step_cycle(dut, tfp);

    // Cycle 4: Clean bid order #0x1001 @ 10000 x 40 (ACCEPT) + ask order #0x2001 @ 10005 x 60 (ACCEPT)
    dut->bid_s_valid = 1;
    dut->bid_order_id = 0x1001;
    dut->bid_price = 10000;
    dut->bid_qty = 40;
    dut->ask_s_valid = 1;
    dut->ask_order_id = 0x2001;
    dut->ask_price = 10005;
    dut->ask_qty = 60;
    step_cycle(dut, tfp);

    // Cycle 5: Fat-finger bid #0x1002 @ 10950 x 10 (ERR_COLLAR) + idle ask
    dut->bid_s_valid = 1;
    dut->bid_order_id = 0x1002;
    dut->bid_price = 10950;
    dut->bid_qty = 10;
    dut->ask_s_valid = 0;
    step_cycle(dut, tfp);

    // Cycle 6: Valid bid #0x1003 @ 9995 x 30 (ACCEPT) + ask #0x2002 @ 10010 x 50 (ERR_POS_LIM: 60+50 > 100)
    dut->bid_s_valid = 1;
    dut->bid_order_id = 0x1003;
    dut->bid_price = 9995;
    dut->bid_qty = 30;
    dut->ask_s_valid = 1;
    dut->ask_order_id = 0x2002;
    dut->ask_price = 10010;
    dut->ask_qty = 50;
    step_cycle(dut, tfp);

    // Cycle 7-9: Backpressure stall on ask lane (`ask_m_ready = 0` for 3 cycles) while zero-qty bid arrives
    dut->bid_s_valid = 1;
    dut->bid_order_id = 0x1004;
    dut->bid_price = 10000;
    dut->bid_qty = 0; // ERR_ZERO_QTY
    dut->ask_s_valid = 1;
    dut->ask_order_id = 0x2003;
    dut->ask_price = 10002;
    dut->ask_qty = 20;
    dut->ask_m_ready = 0;
    step_cycle(dut, tfp);

    dut->bid_s_valid = 0;
    step_cycle(dut, tfp);
    step_cycle(dut, tfp);

    // Release backpressure on ask lane
    dut->ask_m_ready = 1;
    dut->ask_s_valid = 0;
    for (int i = 0; i < 3; ++i) step_cycle(dut, tfp);

    // Trigger emergency kill switch while an order arrives on bid lane (ERR_HALT)
    dut->kill_switch = 1;
    dut->bid_s_valid = 1;
    dut->bid_order_id = 0x1005;
    dut->bid_price = 10000;
    dut->bid_qty = 5;
    step_cycle(dut, tfp);

    dut->bid_s_valid = 0;
    for (int i = 0; i < 4; ++i) step_cycle(dut, tfp);

    tfp->close();
    delete tfp;
    delete dut;
    return 0;
}
