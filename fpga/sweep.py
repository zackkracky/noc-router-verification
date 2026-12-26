#!/usr/bin/env python3
"""Synthesise router_top for NUM_VCS x BUFFER_DEPTH with Yosys; write results.csv and a Markdown table."""
import argparse
import csv
import json
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from itertools import product
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "fpga" / "build"
FIELDS = ["num_vcs", "buffer_depth", "status", "lut", "lut_logic", "lut_ram", "ff", "bram36"]
LUTRAM = {"RAM32M": 4, "RAM64M": 4, "RAM32X1D": 2, "RAM64X1D": 2}  # LUT sites per cell
FF = {"FDRE", "FDSE", "FDCE", "FDPE"}
BRAM = {"RAMB36E1": 1.0, "RAMB18E1": 0.5}
OTHER = {"CARRY4", "MUXF7", "MUXF8"}  # slice resources, no LUT


def count(cells):
    """Turn Yosys cell counts into LUT, FF and BRAM; an unknown cell is an error, not a silent zero."""
    r = dict(lut_logic=0, lut_ram=0, ff=0, bram36=0.0)
    for cell, n in cells.items():
        if re.fullmatch(r"LUT[1-6]|INV", cell):
            r["lut_logic"] += n
        elif cell in LUTRAM:
            r["lut_ram"] += n * LUTRAM[cell]
        elif cell in FF:
            r["ff"] += n
        elif cell in BRAM:
            r["bram36"] += n * BRAM[cell]
        elif cell not in OTHER:
            raise ValueError(f"unknown cell {cell}")
    r["lut"] = r["lut_logic"] + r["lut_ram"]
    if not r["lut"] or not r["ff"]:
        raise ValueError("no LUTs or no FFs in the report")
    return r


def run(cfg, args):
    vcs, depth = cfg
    row = dict.fromkeys(FIELDS, "FAILED") | {"num_vcs": vcs, "buffer_depth": depth}
    out = BUILD / f"v{vcs}_d{depth}"
    try:
        shutil.rmtree(out, ignore_errors=True)  # an old report must never be read as a new one
        out.mkdir(parents=True)
        cmd = [args.yosys, "-m", "slang", "-c", "fpga/run.tcl", "--",
               str(vcs), str(depth), str(args.x), str(args.y), str(out)]
        with open(out / "yosys.log", "w") as log:
            subprocess.run(cmd, cwd=ROOT, stdout=log, stderr=log, check=True, timeout=args.timeout)
        stat = json.loads((out / "stat.json").read_text())
        row |= count(stat["design"]["num_cells_by_type"]) | {"status": "OK"}
    except (OSError, subprocess.SubprocessError, ValueError, KeyError) as e:
        print(f"v{vcs}_d{depth} FAILED: {e}", file=sys.stderr)
    return row


def table(rows):
    head = ["NUM_VCS", "BUFFER_DEPTH", "LUT", "of which logic", "of which LUTRAM", "FF", "BRAM36"]
    keys = ["num_vcs", "buffer_depth", "lut", "lut_logic", "lut_ram", "ff", "bram36"]
    lines = [head, ["---:"] * len(head)] + [[f"{r[k]:g}" if isinstance(r[k], float) else str(r[k])
                                            for k in keys] for r in rows]
    return "".join("| " + " | ".join(x) + " |\n" for x in lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--vcs", type=int, nargs="+", default=[2, 3, 4])
    ap.add_argument("--depth", type=int, nargs="+", default=[2, 4, 8])
    ap.add_argument("--x", type=int, default=3, help="X_COORD; 0 or 7 lets synthesis remove a port")
    ap.add_argument("--y", type=int, default=3, help="Y_COORD")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--timeout", type=int, default=600, help="seconds per configuration")
    ap.add_argument("--yosys", default="yosys")
    ap.add_argument("--csv", type=Path, default=ROOT / "fpga" / "results.csv")
    args = ap.parse_args()

    with ThreadPoolExecutor(args.jobs) as pool:
        rows = list(pool.map(lambda c: run(c, args), product(args.vcs, args.depth)))
    with open(args.csv, "w", newline="") as f:
        w = csv.DictWriter(f, FIELDS, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    print(table(rows), end="")
    return any(r["status"] != "OK" for r in rows)


if __name__ == "__main__":
    sys.exit(main())
