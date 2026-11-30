"""Generate programs and expected public outputs from the one-bit PLC instruction set."""

from itertools import product


def run_scan(program, inputs):
    """Return uo_out after each instruction and after the first scan commits."""
    outputs = [0] * 4
    markers = [0] * 4
    acc = 0
    fault = False
    samples = []

    for instruction in program:
        opcode, address = divmod(instruction, 16)
        if opcode in (1, 2, 3, 4):
            sources = inputs + outputs + markers + [0, 1]
            if address < len(sources):
                operand = sources[address]
            else:
                operand = 0
                fault = True
            if opcode == 1:
                acc = operand
            elif opcode == 2:
                acc &= operand
            elif opcode == 3:
                acc |= operand
            else:
                acc ^= operand
        elif opcode == 5:
            acc ^= 1
        elif opcode in (6, 7):
            value = acc if opcode == 6 else 1 - acc
            if 4 <= address <= 7:
                outputs[address - 4] = value
            elif 8 <= address <= 11:
                markers[address - 8] = value
            else:
                fault = True
        elif opcode > 8:
            fault = True

        # READY stays high. The physical outputs are zero until this scan commits.
        samples.append(0x40 | (acc << 4) | (int(fault) << 7))
        if opcode == 8:
            break

    committed_outputs = sum(value << bit for bit, value in enumerate(outputs))
    return samples, samples[-1] | 0x20 | committed_outputs


def packed_bytes(values):
    """Encode the first byte in the least significant bits of a Verilog word."""
    return bytes(reversed(values)).hex()


def generate_vectors(path):
    with path.open("w", encoding="ascii", newline="\n") as stream:
        for target, bit, invert, initial_acc in product(range(256), range(4), range(2), range(2)):
            # Over the eight profiles each of the twelve addresses has a distinct
            # bit signature. Complement pairs exercise both values for each address.
            values = [((address >> bit) & 1) ^ invert for address in range(12)]
            inputs = values[:4]
            program = []
            for value in (0, 1):
                program.append(0x1C + value)  # LD constant
                for address in range(4, 12):
                    if values[address] == value:
                        program.append(0x60 + address)  # ST working output or marker

            # Slot 10 initializes ACC and slot 11 executes the instruction under test.
            # LD M0 through LD M3 expose marker writes on ACC unless END terminates.
            program.extend([0x1C + initial_acc, target, 0x18, 0x19, 0x1A, 0x1B])
            assert len(program) == 16
            samples, commit = run_scan(program, inputs)
            input_bits = sum(value << bit for bit, value in enumerate(inputs))
            print(packed_bytes(program), f"{input_bits:x}", len(samples),
                  packed_bytes(samples), f"{commit:02x}", file=stream)
