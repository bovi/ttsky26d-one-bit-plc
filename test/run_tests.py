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
    compile_args = ["-g2012", "-Wall", "-s", "tb", "-o", str(build / "tb.vvp")]
    if args.gates == "yes":
        pdk = Path(os.environ.get("PDK_ROOT", "/missing/PDK_ROOT"))
        library = pdk / "sky130A/libs.ref/sky130_fd_sc_hd/verilog"
        compile_args += ["-DGL_TEST", "-DFUNCTIONAL", "-DUSE_POWER_PINS", "-DSIM", "-DUNIT_DELAY=#1"]
        sources = [library / "primitives.v", library / "sky130_fd_sc_hd.v", HERE / "gate_level_netlist.v"]
    else:
        sources = [HERE.parent / "src/project.v"]
    compile_args += [str(p) for p in sources] + [str(HERE / "tb.v")]
    start = time.monotonic()
    transcript: list[str] = []
    problem: str | None = None
    try:
        check_examples()
        examples_message = "Assembled all three examples and verified their checked-in bytecode."
        print(examples_message)
        transcript.append(examples_message)
        commands = [compiler + compile_args, simulator + [str(build / "tb.vvp")] + (["+TRACE"] if args.trace else [])]
        for command in commands:
            transcript.append("$ " + shlex.join(command))
            result = subprocess.run(command, cwd=HERE, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
            transcript.append(result.stdout)
            print(result.stdout, end="")
            if result.returncode:
                raise RuntimeError(f"Command exited with status {result.returncode}: {command[0]}")
        if "PASS:" not in transcript[-1]:
            raise RuntimeError("Simulation exited without the regression PASS marker")
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        problem = str(exc)
        transcript.append(problem)
        print(problem, file=sys.stderr)
    elapsed = time.monotonic() - start
    log = "\n".join(transcript)
    (HERE / "output" / "simulation.log").write_text(log, encoding="utf-8")
    suite = ET.Element("testsuite", name="one_bit_plc", tests="1", failures=str(int(problem is not None)), errors="0", time=f"{elapsed:.3f}")
    case = ET.SubElement(suite, "testcase", classname="plc.public_pin_regression", name="all_architecture_checks", time=f"{elapsed:.3f}")
    if problem:
        ET.SubElement(case, "failure", message=problem).text = log
    ET.SubElement(case, "system-out").text = log
    ET.ElementTree(suite).write(HERE / "results.xml", encoding="utf-8", xml_declaration=True)
    return int(problem is not None)

if __name__ == "__main__":
    raise SystemExit(main())
