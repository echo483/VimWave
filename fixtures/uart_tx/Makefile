VERILATOR ?= verilator
IVERILOG  ?= iverilog
VVP       ?= vvp

.PHONY: all vcd clean

all: uart_tx.fst uart_tx_iverilog.vcd

uart_tx.fst: uart_tx.sv tb_uart_tx.cpp
	$(VERILATOR) --cc --exe --build --trace-fst -j 0 \
		--top-module uart_tx \
		uart_tx.sv tb_uart_tx.cpp
	./obj_dir/Vuart_tx

uart_tx_iverilog.vcd: uart_tx.sv tb_uart_tx.sv
	$(IVERILOG) -g2012 -o obj_dir_iv.vvp uart_tx.sv tb_uart_tx.sv
	$(VVP) obj_dir_iv.vvp

vcd: uart_tx_iverilog.vcd

clean:
	rm -rf obj_dir obj_dir_iv.vvp uart_tx.fst uart_tx_iverilog.vcd uart_tx.vcd
