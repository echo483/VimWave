#include "Vuart_tx.h"
#include "verilated.h"
#include "verilated_fst_c.h"

#include <cstdint>
#include <cstdio>
#include <memory>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Verilated::traceEverOn(true);

    auto dut = std::make_unique<Vuart_tx>();
    auto tfp = std::make_unique<VerilatedFstC>();

    dut->trace(tfp.get(), 99);
    tfp->open("uart_tx.fst");

    uint64_t sim_time = 0;
    auto tick = [&]() {
        dut->clk = 0;
        dut->eval();
        tfp->dump(sim_time++);

        dut->clk = 1;
        dut->eval();
        tfp->dump(sim_time++);
    };

    // Reset
    dut->rst_n = 0;
    dut->tx_valid = 0;
    dut->tx_data = 0;
    for (int i = 0; i < 4; ++i) tick();
    dut->rst_n = 1;
    for (int i = 0; i < 2; ++i) tick();

    // Transmit "JS" (0x4A, 0x53)
    const uint8_t payload[] = {0x4A, 0x53};
    for (uint8_t byte : payload) {
        while (!dut->tx_ready) tick();
        dut->tx_data = byte;
        dut->tx_valid = 1;
        tick();
        dut->tx_valid = 0;
        while (!dut->tx_ready) tick();
        for (int i = 0; i < 4; ++i) tick();
    }

    tfp->close();
    std::printf("Generated uart_tx.fst (%llu time steps)\n",
                static_cast<unsigned long long>(sim_time));
    return 0;
}
