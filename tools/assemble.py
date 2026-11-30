#!/usr/bin/env python3
"""Assemble the One-bit PLC's straight-line 16-byte program (stdlib only)."""

import argparse
import json
from pathlib import Path
import sys


OPCODES = {
    "NOP": 0x0, "LD": 0x1, "AND": 0x2, "OR": 0x3, "XOR": 0x4,
    "NOT": 0x5, "ST": 0x6, "STN": 0x7, "END": 0x8,
}
NO_OPERAND = {"NOP", "NOT", "END"}
OPERANDS = {
    **{f"I{i}": i for i in range(4)},
    **{f"Q{i}": 4 + i for i in range(4)},
    **{f"M{i}": 8 + i for i in range(4)},
    "0": 12, "1": 13,
}


def assemble(source):
    """Return exactly 16 integer bytes, padding unused slots with NOP.

    END is optional: the hardware also commits after slot 15. All source text
    is assembled, including instructions following END; only execution stops.
    """
    program = []
    for line_number, original in enumerate(source.splitlines(), 1):
        line = original.split("#", 1)[0].split(";", 1)[0].strip()
        if not line:
            continue
        fields = line.upper().split()
        mnemonic = fields[0]
        prefix = f"line {line_number}: "
        if mnemonic not in OPCODES:
            raise ValueError(prefix + f"unknown instruction {fields[0]!r}")
        if len(program) >= 16:
            raise ValueError(prefix + "program exceeds 16 instruction slots")
        if mnemonic in NO_OPERAND:
            if len(fields) != 1:
                raise ValueError(prefix + f"{mnemonic} takes no operand")
            operand = 0
        else:
            if len(fields) != 2 or fields[1] not in OPERANDS:
                raise ValueError(prefix + "expected one operand: I0..I3, Q0..Q3, M0..M3, 0, or 1")
            operand = OPERANDS[fields[1]]
            if mnemonic in {"ST", "STN"} and not 4 <= operand <= 11:
                raise ValueError(prefix + f"{mnemonic} destination must be Q0..Q3 or M0..M3")
        program.append((OPCODES[mnemonic] << 4) | operand)
    return program + [0] * (16 - len(program))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="PLC assembly input")
    parser.add_argument("-o", "--output", type=Path, help="write here instead of stdout")
    parser.add_argument("--format", choices=("hex", "json"), default="hex",
                        help="hex: one byte per line; json: a 16-element integer array")
    args = parser.parse_args()
    try:
        program = assemble(args.source.read_text(encoding="utf-8"))
        if args.format == "json":
            rendered = json.dumps(program) + "\n"
        else:
            rendered = "".join(f"{byte:02x}\n" for byte in program)
        if args.output:
            args.output.write_text(rendered, encoding="utf-8")
        else:
            sys.stdout.write(rendered)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
