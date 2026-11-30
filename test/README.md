# Test the one-bit PLC

From the repository root, run the RTL simulation with Make, Python 3.8 or later,
and Icarus Verilog (`iverilog` and `vvp`).

```sh
make -C test
```

The test assembles all three example programs, checks their bytes against the
shipped `.hex` files, and loads them through the programming pins. It also checks
scan timing, simultaneous output updates, marker retention, reset, and faults.
A successful run prints `PASS`. The transcript is in `test/output/simulation.log`
and the JUnit results are in `test/results.xml`.

## View the pins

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
