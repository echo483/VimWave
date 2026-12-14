# pinseq fixture: RTL sim, generic Yosys netlist, gate-level sim.
# Override tools on the command line, e.g. `make YOSYS=yosys`.
IVERILOG ?= iverilog
VVP      ?= vvp
YOSYS    ?= uvx --from yowasp-yosys yowasp-yosys

.DELETE_ON_ERROR:
.PHONY: all check clean
all: check

rtl.vcd: pinseq.sv tb_pinseq.sv
	$(IVERILOG) -g2012 -Wall -o rtl.vvp tb_pinseq.sv pinseq.sv
	$(VVP) -n rtl.vvp +vcd=$@ | tee rtl.log
	grep -q '^PASS' rtl.log

gates.v: pinseq.sv
	$(YOSYS) -q -l yosys.log -p 'read_verilog -sv pinseq.sv; synth -top pinseq; opt_clean -purge; stat; write_verilog -noattr gates.v'

# tb_pinseq.sv comes first so its `timescale also applies to gates.v.
gates.vcd: gates.v tb_pinseq.sv
	$(IVERILOG) -g2012 -o gates.vvp tb_pinseq.sv gates.v
	$(VVP) -n gates.vvp +vcd=$@ | tee gates.log
	grep -q '^PASS' gates.log

# Same timescale, names and settled values (delta order inside a step aside).
check: rtl.vcd gates.vcd
	python3 vcdcmp.py rtl.vcd gates.vcd

clean:
	rm -f *.vvp *.vcd *.log gates.v
