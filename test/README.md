# PLC verification

Run `make` here with Icarus Verilog (`iverilog` and `vvp`) and Python 3.8 or later installed.
No Python packages are required. A failing assertion makes `make` fail.
`make trace` additionally records `output/plc.vcd`. Open it with
`gtkwave output/plc.vcd tb.gtkw` to inspect the public pins.

The runner assembles each of the three example programs and compares all sixteen
bytes with the checked-in hex file. The testbench then loads those hex files
through the public programming pins and checks their behavior. The rest of the
regression uses short programs that exercise individual instructions and scan
timing.

The checks cover

- Reset, incomplete loading, overwrites, duplicate addresses and reverse-order programming.
- Four-clock write setup, high and hold times, and an ignored first strobe when
  programming mode and WRITE rise together.
- All 16 input patterns for AND/OR/XOR/NOT, plus constants and inverted stores.
- Reads of earlier stores in the working output image.
- Input snapshots across a scan and simultaneous output commits.
- A start/stop self-holding rung with stop priority.
- Marker retention across scans, a RUN stop and `ena` deselection, including
  a deselection after a marker store and before output commit.
- Early `END`, execution of slot 15 before automatic commit, and the exact
  intervals between commits for the eight-instruction self-hold example
  (ten clocks) and a full sixteen-instruction scan (eighteen clocks).
- Reserved opcodes, invalid source/destination addresses and continued execution after a sticky fault.
- Reprogramming invalidation and marker clearing.
- Gating program writes with `ena`, including reselecting with programming mode high.
- Continuous invariants: programming pins are inputs, SCAN is one clock wide,
  and outputs only change at commit while running.

`output/simulation.log` contains the actual transcript. `results.xml` is a
JUnit-compatible result, including a failure if a compiler or simulator is
unavailable. It never fabricates a passing result.

For gate-level functional simulation, place the hardened netlist at
`gate_level_netlist.v`, export `PDK_ROOT` pointing to a SKY130 installation, and
run `make GATES=yes`. This selects SKY130 functional standard-cell models and
power pins. This regression is functional verification; it does not replace
static timing analysis, DRC, LVS, or Tiny Tapeout prechecks.

The test clock is 5 MHz to allow functional cell-model settling. No maximum
operating frequency is established by these tests.
