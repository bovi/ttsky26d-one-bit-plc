#!/usr/bin/env python3
"""Check the post-route SKY130A timing and electrical limits at every PLC signoff corner."""

import argparse
import csv
import json
import math
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("submission", type=Path, help="extracted tt_submission directory")
    directory = parser.parse_args().submission
    config = json.loads((directory / "resolved.json").read_text())
    corners = {
        f"{rc}_{pvt}"
        for rc in ("min", "nom", "max")
        for pvt in ("ss_100C_1v60", "tt_025C_1v80", "ff_n40C_1v95")
    }
    if set(config["STA_CORNERS"]) != corners:
        raise SystemExit("Missing or unexpected SKY130A signoff corners")
    if config["CLOCK_PERIOD"] != 1000 or config["CLOCK_PORT"] != "clk":
        raise SystemExit("Expected a 1 MHz clock on clk")
    limits = {
        "MAX_FANOUT_CONSTRAINT": 10,
        "MAX_TRANSITION_CONSTRAINT": 0.75,  # ns
        "MAX_CAPACITANCE_CONSTRAINT": 0.2,  # pF
    }
    for key, limit in limits.items():
        if not 0 < config[key] <= limit:
            raise SystemExit(f"{key} must be positive and at most {limit}")

    with (directory / "stats/metrics.csv").open(newline="") as stream:
        metrics = {row["Metric"]: row["Value"] for row in csv.DictReader(stream)}

    checks = (
        "timing__setup__ws",
        "timing__hold__ws",
        "design__max_slew_violation__count",
        "design__max_cap_violation__count",
        "design__max_fanout_violation__count",
    )
    errors = []
    for name in (
        "timing__unannotated_net_filtered__count",
        "design__critical_disconnected_pin__count",
        "design__power_grid_violation__count",
    ):
        if name not in metrics or float(metrics[name]) != 0:
            errors.append(f"{name} = {metrics.get(name, 'missing')}")
    for corner in sorted(corners):
        for name in checks:
            key = f"{name}__corner:{corner}"
            if key not in metrics:
                errors.append(f"Missing metric: {key}")
                continue
            value = float(metrics[key])
            valid = value >= 0 if name.endswith("__ws") else value == 0
            if not math.isfinite(value) or not valid:
                errors.append(f"{key} = {value}")
    if errors:
        raise SystemExit("Post-route violations:\n" + "\n".join(errors))
    print("All nine corners pass setup, hold, slew, capacitance, and fanout checks.")


if __name__ == "__main__":
    main()
