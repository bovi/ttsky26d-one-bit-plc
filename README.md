# One-bit PLC

This Tiny Tapeout chip is a programmable logic controller (PLC) for four digital
inputs and four outputs. Each scan samples the inputs, runs a short program,
and updates all four outputs together. “One-bit” describes the accumulator,
which holds a single true or false value. The chip supports nine opcodes and
stores up to 16 instructions. Four internal bits, called markers, can remember
values between scans.

## Try it in simulation

From the repository root, run the following with Make, Python 3, and Icarus
Verilog installed.

```sh
make -C test
```

The testbench loads all three example programs through the chip's pins and
checks their outputs. It prints `PASS` when the checks succeed.
[Waveforms and gate-level tests](test/README.md)

## Run the start/stop example on a board

1. Select the PLC on the Tiny Tapeout board, supply a 1 MHz clock, and reset it.
2. Load all 16 bytes of the supplied `examples/self_hold.hex`, including its
   padding. The first line is address 0. Use the four-clock write sequence.
   [Pin assignments and loading instructions](docs/info.md#load-a-program)
3. When `READY` goes high, leave programming mode, wait four clocks, then
   assert `RUN`. With `I1` low, raise `I0` until `Q0` turns on. It stays on
   when `I0` goes low. Raising `I1` turns it off, even if `I0` is still high.

The start/stop program scans every 10 µs at 1 MHz. To write your own, edit a
copy of the assembly source and assemble it with Python. This command prints the
16 bytes for the supplied example, one per line.

```sh
python3 tools/assemble.py examples/self_hold.plc
```

[Example programs and bytecode](examples/) · [Instruction set and pinout](docs/info.md) · [SKY26d builds and layout files](https://github.com/bovi/ttsky26d-one-bit-plc/actions/workflows/gds.yaml)
