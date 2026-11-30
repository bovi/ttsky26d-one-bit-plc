## How it works

One-bit PLC is a programmable Boolean controller with four process inputs,
four outputs, four marker bits, one accumulator bit, and sixteen 8-bit
instructions. A scan captures the inputs, executes instructions from address
zero, and commits all four outputs simultaneously. There are no jumps.

The design clock target is **1 MHz**. All state changes on the rising edge
of `clk`, including reset when `rst_n` is low. The program is volatile.
After applying power, assert reset and load all sixteen slots.

### Scan semantics

Each scan has three phases:

1. **CAPTURE:** copy synchronized `I0..I3` into the input image, copy the
   previously committed outputs into the working output image, clear the
   accumulator, and select instruction zero.
2. **EXECUTE:** execute one instruction per clock. Reads of `I` always use
   the captured image. Reads and writes of `Q` use the working image. Marker
   reads and writes take effect within the current instruction sequence.
3. **COMMIT:** copy the working image to all four physical `Q` outputs and
   assert `SCAN` for one clock. Start the next capture on the following clock.

`END` terminates the instruction sequence. Executing slot 15 also terminates
it, even without `END`. In both cases, commit occurs in a separate following
clock so a store in the last slot is included.

For a program executing `N` instructions per scan, including `END` when
present, successive commits are **N + 2 clocks** apart. Thus the eight
instructions in `self_hold.plc` produce ten-clock scans, or 10 microseconds
at the 1 MHz target. A full sixteen-slot scan takes eighteen clocks.

An output that is not stored retains its previous committed value while
running. A later instruction reading `Q` sees any earlier store to that
working output in the same scan. Markers update immediately; only physical
outputs wait for commit.

### Stopping, resetting, and selecting the project

| Event | Outputs and execution state | Markers | Program readiness | Fault |
| --- | --- | --- | --- | --- |
| Reset asserted at a clock edge | Cleared; scan aborted | Cleared | Cleared | Cleared |
| Active programming mode entered | Cleared; scan aborted | Cleared | Cleared | Cleared |
| RUN low after synchronization | Cleared; scan aborted | Retained | Retained | Retained |
| `ena` low | Cleared at next clock; scan aborted | Retained | Retained | Retained |
| Normal scan completion | Working outputs committed together | Retained | Retained | Retained |

The instruction array itself has no reset. A separate resettable written
mask prevents its uninitialized or old contents from being executed.
`READY` means all sixteen distinct addresses have been written in the
current configuration session. It does not mean the bytecode has been
validated.

Stopping RUN discards the current scan’s pending output changes. Marker
writes from instructions already executed remain in effect. Because stopping clears the
committed outputs, a `Q`-based self-hold is lost on stop; use a marker when
state must survive a RUN pause.

Programming and execution require `ena` high. The table describes the
powered tile with a running clock. Under those conditions, driving `ena` low
halts execution and the input synchronizers continue to sample. Reselecting
with `PROG_MODE` high starts a fresh programming session. To pause on hardware
while preserving the program and markers, keep the tile selected and lower RUN.
Reset and reload the program after tile power is lost.

### Instruction encoding

Each byte contains a four-bit opcode in bits 7:4 and a four-bit operand in
bits 3:0. The assembler accepts one instruction per line and `;` or `#`
comments. Mnemonics and operand names are case-insensitive.

| Opcode | Assembly | Effect |
| --- | --- | --- |
| `0x0` | `NOP` | No change; operand bits ignored |
| `0x1` | `LD source` | ACC = source |
| `0x2` | `AND source` | ACC = ACC AND source |
| `0x3` | `OR source` | ACC = ACC OR source |
| `0x4` | `XOR source` | ACC = ACC XOR source |
| `0x5` | `NOT` | ACC = NOT ACC; operand bits ignored |
| `0x6` | `ST destination` | Destination = ACC; ACC unchanged |
| `0x7` | `STN destination` | Destination = NOT ACC; ACC unchanged |
| `0x8` | `END` | Finish execution, then commit; operand bits ignored |
| `0x9..0xF` | Reserved | No operation, but set sticky FAULT |

| Operand value | Assembly name | Read value | Writable? |
| --- | --- | --- | --- |
| `0x0..0x3` | `I0..I3` | Input snapshot | No |
| `0x4..0x7` | `Q0..Q3` | Working output image | Yes |
| `0x8..0xB` | `M0..M3` | Current marker value | Yes |
| `0xC` | `0` | Constant zero | No |
| `0xD` | `1` | Constant one | No |
| `0xE..0xF` | Reserved | Zero, and set FAULT when read | No |

An invalid store sets FAULT and changes no destination. NOP, NOT, and END
ignore all operand bits, including reserved values. Fault is sticky until
reset or a new programming session. Execution continues after a fault;
outputs can still be committed. There is no implicit fail-stop policy.

The assembler rejects invalid source syntax, unsupported opcodes, invalid
store destinations, and programs longer than sixteen instructions. It pads
short programs with `NOP` to produce all sixteen required bytes. It does not
insert an END instruction.

### Programming interface

| Signal | Normal operation | Programming mode |
| --- | --- | --- |
| `ui_in[3:0]` | Process inputs I3..I0 | Four-bit program address |
| `ui_in[4]` | Keep low | PROG_WRITE, rising-edge strobe |
| `ui_in[5]` | Zero | PROG_MODE, one |
| `ui_in[6]` | RUN | Ignored; hold zero for a controlled start |
| `ui_in[7]` | Reserved; hold zero | Reserved; hold zero |
| `uio_in[7:0]` | Ignored | Instruction byte |

`ui_in` and `uio_in` pass through two-stage synchronizers. The data/address
bus is a stable-data interface: independently synchronizing bus bits does
not by itself guarantee coherent words. The host must use the following
timing protocol, measured against the continuously running design clock.

1. Select the project (`ena` high), supply `clk`, and keep RUN and PROG_WRITE
   low. For initial setup, assert reset for at least four clocks, release it,
   and wait at least four clocks.
2. Assert PROG_MODE with PROG_WRITE still low. Wait at least four clocks
   before attempting a write. Entry clears the current session.
3. Set the four-bit address and its instruction byte while PROG_WRITE is low.
   In the example `.hex` files, line 1 is address 0 and line 16 is address 15.
   Hold the address and data stable for at least four clocks before raising
   PROG_WRITE.
4. Hold PROG_WRITE high for at least four clocks. Keep address and data
   stable. Exactly one instruction is written on the detected rising edge.
5. Lower PROG_WRITE. Keep the same address and data stable for at least four
   clocks before changing them for the next write.
6. Repeat for all sixteen addresses. Order does not matter, and an address
   can be overwritten. Repeated writes to one address do not count as
   writes to other addresses. Check that READY becomes high.
7. Keep PROG_WRITE and RUN low, deassert PROG_MODE, and set the process
   inputs. Wait at least four clocks, then assert RUN.

At 1 MHz, each four-clock interval is at least 4 microseconds. Longer waits
are acceptable. Hold control and data signals stable through the write
window; do not change address/data and raise the write strobe together.

If entry to active programming mode and a write rising edge are detected in
the same cycle, the write is **ignored**. Lower the strobe, satisfy the
timings, and issue a new rising edge. This prevents a partial first command
from surviving a configuration reset.

Program data pins are always inputs: `uio_out = 0` and `uio_oe = 0`. All
physical Q outputs are zero during programming. Leaving programming before
all sixteen addresses are written leaves READY low and execution inhibited,
even if RUN is high. Re-entering programming starts a fresh session, so
write all sixteen addresses again.

### Status outputs

| Pin | Meaning |
| --- | --- |
| `uo_out[3:0]` | Committed Q3..Q0 outputs |
| `uo_out[4]` | Live accumulator value; cleared at the next scan capture |
| `uo_out[5]` | SCAN pulse, high for one clock at commit |
| `uo_out[6]` | READY: all sixteen program slots written in this session |
| `uo_out[7]` | Sticky FAULT diagnostic |

Use a logic analyzer to observe ACC and SCAN at the normal clock frequency;
these signals change too quickly for a bare LED to show individual steps.

## How to test

Run `make -C test` from the repository root with Python 3 and Icarus
Verilog installed for port-level simulation. On the board, load one of the
following 16-byte examples and start the clocked scan with RUN high.

### Boolean comparison

Load `examples/boolean_demo.hex`, start the program, and change I0 and I1.
Wait for the input synchronizers and one complete scan before reading Q.
This example executes 12 instructions, so SCAN pulses every 14 clocks.

| I1 | I0 | Q0 AND | Q1 OR | Q2 XOR | Q3 NOT I0 |
| --- | --- | --- | --- | --- | --- |
| 0 | 0 | 0 | 0 | 0 | 1 |
| 0 | 1 | 0 | 1 | 1 | 0 |
| 1 | 0 | 0 | 1 | 1 | 1 |
| 1 | 1 | 1 | 1 | 0 | 0 |

While RUN stays high, new output values appear together at commit. A change to an input during
execution does not alter the current scan's captured input image.

### Self-hold

Load `examples/self_hold.hex`. With I1 low, hold I0 high long enough for a
scan to capture it: Q0 becomes high and stays high when I0 is released. I1
high clears Q0 and dominates I0. Taking RUN low clears Q0; restarting does
not restore that output-based latch.

### Marker retention

Load `examples/marker_retention.hex`. I0 sets M0 and Q0; I1 clears them with
priority. Taking RUN low clears Q0 but retains M0. On restart, Q0 is restored
from M0 unless I1 requests clear. Reset or entering programming clears M0.

## External hardware

A Tiny Tapeout demo board or compatible host supplies the clock, reset,
project selection, and logic-level input and programming signals. LEDs can
show Q outputs; a logic analyzer can show scan timing. Use appropriate
external interfaces for other sensors, loads, or voltage domains.

This project does not debounce mechanical inputs, capture arbitrarily short
pulses, or provide fieldbus, timers, counters, or safety functions. Short
input pulses can be missed between scan captures. Marker retention lasts
only while the chip remains powered and no reset or reprogramming occurs.
