![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# One-bit PLC

A small, programmable Boolean controller for one Tiny Tapeout SKY130 tile.
It takes an input snapshot, executes a short instruction sequence using a
one-bit accumulator, then updates all four physical outputs together.

## What is implemented

- Four process inputs, four outputs, and four marker bits.
- Sixteen writable 8-bit instructions, loaded through a parallel data bus.
- `LD`, `AND`, `OR`, `XOR`, `NOT`, `ST`, `STN`, `NOP`, and `END`.
- Separate capture, execute, and commit phases.
- A written-address mask that prevents execution until all sixteen slots have
  been loaded after reset or entry to programming mode.
- Markers retained across RUN stops and deselection, but cleared by reset or a
  new programming session. Retention requires power; it is not nonvolatile.
- Visible accumulator, scan-complete pulse, configuration-ready flag, and
  sticky fault flag.

The top module is `tt_um_bovi_one_bit_plc`. The target is one SKY130 tile
(`1x1`) at **1 MHz**.

## Quick start

```sh
python3 tools/assemble.py examples/self_hold.plc -o examples/self_hold.hex
python3 tools/assemble.py examples/boolean_demo.plc --format json
```

The assembler uses only Python's standard library. It produces exactly
sixteen bytes, padding unused slots with NOP. After reset, load **all sixteen
bytes**, including the padding, and check READY before asserting RUN. The
datasheet describes the pins and strobe timing. [Programming interface](docs/info.md#programming-interface)

Run the simulation from the repository root with `make -C test`. See the
test instructions for prerequisites and gate-level simulation. [Test guide](test/README.md)

The self-hold example implements:

```text
Q0_next = (I0 OR Q0_previous) AND NOT I1
```

Here `I0` is start and `I1` is a stop-dominant stop request. The Boolean example
places AND, OR, XOR, and NOT results on the four outputs. The marker example
demonstrates state that survives a RUN stop.

## Repository layout

| Path | Purpose |
| --- | --- |
| `src/project.v` | Tiny Tapeout wrapper and complete synchronous controller |
| `src/config.json` | Official SKY template configuration, with a 1 MHz clock target |
| `info.yaml` | Tiny Tapeout metadata and pin descriptions |
| `docs/info.md` | Architecture, instruction encoding, programming, timing, and limitations |
| `tools/assemble.py` | Checked assembly-to-bytecode conversion |
| `examples/` | Three small programs and their complete padded bytecode |
| `test/` | Port-level simulation and verification maintained with the project |

The configuration follows the official
[Tiny Tapeout SKY Verilog template](https://github.com/TinyTapeout/ttsky-verilog-template).
The ISA and application RTL are specific to this project; this is not an
MC14500-compatible implementation or an IEC 61131 runtime.

## Preliminary area estimate

The archived SKY130 high-density mapping used 507 cells, including 206
flip-flops. Their combined area was 7,685 µm², about 42.8% of the tile
rectangle before placement and routing. The report records the RTL and
library hashes. [Mapping metadata](reports/area_metadata.json)

To repeat the estimate with Yosys and the same Liberty file, run from the
repository root:

```sh
python3 scripts/estimate_area.py --lib /path/to/sky130_fd_sc_hd__tt_025C_1v80.lib
```

## Scope

This is a logic-level educational and experimental controller. Its pins
require appropriate external interfacing for real sensors and loads. It has
no fieldbus, timers, counters, interrupts, safety certification, input
debouncing, or built-in electrical isolation. A sticky fault is diagnostic:
it does not automatically stop execution or suppress a later output commit.
