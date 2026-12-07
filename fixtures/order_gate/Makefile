.PHONY: all clean

all: order_gate.fst

order_gate.fst: risk_lane.sv order_gate_top.sv tb_order_gate.cpp
	verilator --cc --exe --build --trace-fst -Wall -Wno-UNUSED --top-module order_gate_top \
		risk_lane.sv order_gate_top.sv tb_order_gate.cpp -o Vorder_gate_top
	./obj_dir/Vorder_gate_top

clean:
	rm -rf obj_dir order_gate.fst
