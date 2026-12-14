.PHONY: build bench test test-rust test-rpc test-ui fixtures clean

build:
	cargo build --release

bench: build
	./target/release/vimwave-daemon --bench

fixtures:
	cd fixtures/compare && iverilog -g2012 -o burst.vvp burst.sv && vvp burst.vvp
	$(MAKE) -C fixtures/uart_tx all
	$(MAKE) -C fixtures/order_gate all

test-rust:
	cargo test --release -- --nocapture

test-rpc: build fixtures
	python3 tests/test_daemon_rpc.py
	python3 -B tests/test_decode.py
	python3 -B tests/test_compare.py

test-ui: build fixtures
	nvim --headless --clean -u NONE --cmd "set rtp+=$(CURDIR)" -l tests/run_ui_tests.lua

test: fixtures test-rust test-rpc test-ui

.PHONY: test-sequencer
test-sequencer: build
	$(MAKE) -C fixtures/sequencer check
	nvim --headless --clean -u NONE --cmd "set rtp+=$(CURDIR) columns=140" -l tests/sequencer.lua

clean:
	cargo clean
	$(MAKE) -C fixtures/uart_tx clean
	$(MAKE) -C fixtures/order_gate clean
