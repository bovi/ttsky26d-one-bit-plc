#!/usr/bin/env python3
"""Compile/run the public-pin HDL regression and emit JUnit-compatible results."""
from __future__ import annotations
import argparse
import os
from pathlib import Path
import shlex
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from isa_vectors import generate_vectors

HERE = Path(__file__).resolve().parent


def check_examples() -> None:
    examples = HERE.parent / "examples"
    assembler = HERE.parent / "tools/assemble.py"
    for name in ("boolean_demo", "self_hold", "marker_retention"):
        source = examples / f"{name}.plc"
        result = subprocess.run([sys.executable, str(assembler), str(source)],
                                capture_output=True, text=True, timeout=10)
        if result.returncode:
            raise RuntimeError(f"Failed to assemble {source.name}: {result.stderr.strip()}")
        shipped = (examples / f"{name}.hex").read_text(encoding="ascii").lower().split()
        if len(shipped) != 16 or shipped != result.stdout.split():
            raise RuntimeError(f"{name}.hex must contain the 16 bytes assembled from {source.name}")


def run_command(command: list[str], transcript: list[str]) -> str:
    transcript.append("$ " + shlex.join(command))
    result = subprocess.run(command, cwd=HERE, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=180)
    transcript.append(result.stdout)
    print(result.stdout, end="")
    result.check_returncode()
    return result.stdout


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--gates", choices=("yes", "no"), default="no")
    parser.add_argument("--trace", action="store_true")
    args = parser.parse_args()
    (HERE / "output").mkdir(exist_ok=True)
    build = HERE / "sim_build" / ("gl" if args.gates == "yes" else "rtl")
    build.mkdir(parents=True, exist_ok=True)
    compiler = shlex.split(os.environ.get("IVERILOG", "iverilog"))
    simulator = shlex.split(os.environ.get("VVP", "vvp"))
    compile_args = ["-g2012", "-Wall"]
    if args.gates == "yes":
        pdk = Path(os.environ.get("PDK_ROOT", "/missing/PDK_ROOT"))
        library = pdk / "sky130A/libs.ref/sky130_fd_sc_hd/verilog"
        compile_args += ["-DGL_TEST", "-DFUNCTIONAL", "-DUSE_POWER_PINS", "-DSIM", "-DUNIT_DELAY=#1"]
        sources = [library / "primitives.v", library / "sky130_fd_sc_hd.v", HERE / "gate_level_netlist.v"]
    else:
        sources = [HERE.parent / "src/project.v"]
    compile_args += [str(p) for p in sources]

    tests = (
        ("tb", "all_architecture_checks", "PASS:"),
        ("isa_tb", "all_instruction_bytes", "PASS: 4096 cases covering all 256 instruction bytes"),
    )
    suite = ET.Element("testsuite", name="one_bit_plc", tests=str(len(tests)), errors="0")
    logs = []
    failures = 0
    start = time.monotonic()
    for top, name, pass_prefix in tests:
        case = ET.SubElement(suite, "testcase", classname="plc.public_pin_regression", name=name)
        case_start = time.monotonic()
        transcript = []
        try:
            sim_args = []
            if top == "tb":
                check_examples()
                message = "Assembled all three examples and verified their checked-in bytecode."
                print(message)
                transcript.append(message)
                if args.trace:
                    sim_args.append("+TRACE")
            else:
                vectors = build / "isa_vectors.txt"
                generate_vectors(vectors)
                sim_args.append(f"+VECTORS={vectors}")
            executable = str(build / f"{top}.vvp")
            run_command(compiler + compile_args + ["-s", top, "-o", executable, str(HERE / f"{top}.v")], transcript)
            output = run_command(simulator + [executable] + sim_args, transcript)
            if not any(line.startswith(pass_prefix) for line in output.splitlines()):
                raise RuntimeError(f"{top} exited without its PASS marker")
        except (OSError, ValueError, AssertionError, RuntimeError, subprocess.SubprocessError) as exc:
            failures += 1
            transcript.append(str(exc))
            print(exc, file=sys.stderr)
            ET.SubElement(case, "failure", message=str(exc)).text = "\n".join(transcript)
        case.set("time", f"{time.monotonic() - case_start:.3f}")
        log = "\n".join(transcript)
        ET.SubElement(case, "system-out").text = log
        logs.append(log)

    (HERE / "output" / "simulation.log").write_text("\n".join(logs), encoding="utf-8")
    suite.set("failures", str(failures))
    suite.set("time", f"{time.monotonic() - start:.3f}")
    ET.ElementTree(suite).write(HERE / "results.xml", encoding="utf-8", xml_declaration=True)
    return int(failures > 0)


if __name__ == "__main__":
    raise SystemExit(main())
