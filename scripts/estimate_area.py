#!/usr/bin/env python3
"""Reproduce the preliminary cell-area estimate, not physical signoff.

Example: python3 scripts/estimate_area.py --lib /path/to/sky130_hd_tt.lib
Use --yosys yowasp-yosys when that is the installed Yosys command.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def quote_yosys(path):
    return '"' + str(path).replace('\\', '\\\\').replace('"', '\\"') + '"'


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--lib', type=Path, required=True)
    ap.add_argument('--yosys', default='yosys')
    args = ap.parse_args()
    lib = args.lib.resolve(strict=True)
    reports = ROOT / 'reports'
    reports.mkdir(exist_ok=True)
    lib_q = quote_yosys(lib)
    script = '\n'.join([
        'read_verilog src/project.v',
        'synth -top tt_um_bovi_one_bit_plc -noabc',
        'dfflibmap -liberty ' + lib_q,
        'abc -dont_use sky130_fd_sc_hd__lpflow_* '
        '-dont_use sky130_fd_sc_hd__clkinv_* -liberty ' + lib_q,
        'clean',
        'read_liberty -lib ' + lib_q,
        'check -assert',
        'tee -o reports/area.json stat -json -liberty ' + lib_q,
    ]) + '\n'
    (reports / 'area.ys').write_text(script)
    subprocess.run(shlex.split(args.yosys) + [
        '-Q', '-q', '-l', 'reports/synthesis.log', 'reports/area.ys'
    ], cwd=ROOT, check=True)
    result = json.loads((reports / 'area.json').read_text())['design']
    metadata = {
        'library_sha256': hashlib.sha256(lib.read_bytes()).hexdigest(),
        'rtl_sha256': hashlib.sha256((ROOT/'src/project.v').read_bytes()).hexdigest(),
        'standard_cells': result['num_cells'],
        'cell_area_um2': result['area'],
        'tile_area_um2': 161 * 111.52,
        'qualification': 'Preliminary mapping only; no placement, routing, CTS or physical signoff.',
    }
    (reports/'area_metadata.json').write_text(json.dumps(metadata, indent=2)+'\n')
    print(json.dumps(metadata, indent=2))


if __name__ == '__main__':
    main()
