# Test the one-bit PLC

From the repository root, run the RTL simulation with Make, Python 3.8 or later,
and Icarus Verilog (`iverilog` and `vvp`).

```sh
make -C test
```

Both the RTL and gate-level regressions run two tests through the chip's pins.

- The protocol test assembles and loads all three shipped examples. It checks
  programming, scan timing, simultaneous output updates, marker retention,
  reset, and faults.
- The instruction test executes every byte from `0x00` through `0xFF` in 16
  contexts each. It varies the inputs, working outputs, markers, and starting
  accumulator, then compares each cycle with a Python model. The 4,096 cases
  include reads of Q1–Q3, reads and writes of M2/M3, and all reserved opcodes.

Each test prints `PASS` on success. See `test/output/simulation.log` for the
transcript and `test/results.xml` for the two individual results.

## View the protocol test waveform

```sh
make -C test trace
gtkwave test/output/plc.vcd test/tb.gtkw
```

## Test the routed netlist

Use the `tt_submission.zip` artifact from the GDS build for the revision you are
testing. Set `PDK_ROOT` to the directory containing `sky130A` and its SKY130 HD
Verilog cell models. From the repository root, substitute your local paths.

```sh
unzip -p /path/to/tt_submission.zip tt_submission/tt_um_bovi_one_bit_plc.v > test/gate_level_netlist.v
PDK_ROOT=/path/to/pdk make -C test GATES=yes
```
