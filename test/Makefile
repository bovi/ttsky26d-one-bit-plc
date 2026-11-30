PYTHON ?= python3
IVERILOG ?= iverilog
VVP ?= vvp
GATES ?= no

.PHONY: all test trace clean
all: test

test:
	IVERILOG="$(IVERILOG)" VVP="$(VVP)" $(PYTHON) run_tests.py --gates "$(GATES)"

trace:
	IVERILOG="$(IVERILOG)" VVP="$(VVP)" $(PYTHON) run_tests.py --gates "$(GATES)" --trace

clean:
	rm -rf sim_build output results.xml
