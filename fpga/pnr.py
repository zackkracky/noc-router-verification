#!/usr/bin/env python3
"""Run Vivado place-and-route with 10 fixed placement directives per configuration; append one row per run to runs.csv.

Finished runs are skipped, so an interrupted sweep continues where it stopped. Failed runs stay in the file and are retried.
"""
import argparse
import csv
import hashlib
import re
import shutil
import subprocess
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "fpga" / "runs.csv"
# fixed before any run; Vivado has no placement seed, and these are the directives that apply to a single-die part
DIRECTIVES = ["Default", "Explore", "EarlyBlockPlacement", "ExtraNetDelay_high", "ExtraNetDelay_low",
              "AltSpreadLogic_high", "AltSpreadLogic_medium", "AltSpreadLogic_low", "ExtraPostPlacementOpt",
              "ExtraTimingOpt"]
CONFIGS = [("router", v, d) for d in (4, 2, 8) for v in (2, 3, 4)]
CONFIGS.insert(3, ("mesh3", 2, 4))  # most useful results first
FIELDS = ["design", "num_vcs", "buffer_depth", "directive", "status", "period_ns", "wns_ns", "whs_ns", "fmax_mhz", "lut",
          "slices", "ff", "bram36", "levels", "logic_ns", "route_ns", "start", "end", "critical_warnings", "vivado", "inputs",
          "date", "note"]


def inputs_hash():
    """Identifies RTL, mesh and flow: results from different inputs must not be mixed."""
    files = sorted((ROOT / "rtl").rglob("*.sv")) + sorted((ROOT / "fpga").glob("mesh_*.sv")) + [ROOT / "fpga/pnr.tcl"]
    return hashlib.sha256(b"".join(f.read_bytes() for f in files)).hexdigest()[:10]


def load():
    if not RUNS.exists():
        return []
    with open(RUNS, newline="") as f:
        return list(csv.DictReader(f))


def append(row):
    new = not RUNS.exists()
    with open(RUNS, "a", newline="") as f:
        w = csv.DictWriter(f, FIELDS, lineterminator="\n")
        if new:
            w.writeheader()
        w.writerow(row)


def grab(pattern, text, what):
    m = re.search(pattern, text, re.M)
    if not m:
        raise ValueError(f"{what} not found in report")
    return m.groups()


def parse(t):
    """One routed run. Raises on a missing value, a routing error or a hold or pulse-width violation."""
    util, timing, route = ((t / f"{n}.rpt").read_text() for n in ("util", "timing", "route"))
    path = dict(line.split(maxsplit=1) for line in (t / "path.txt").read_text().splitlines())
    if grab(r"nets with routing errors[ .]*:\s*(\d+)\s*:", route, "routing errors")[0] != "0":
        raise ValueError("routing errors")
    num = r"\s+(-?[\d.]+)"
    summary = grab(rf"^\s+WNS\(ns\).*\n[\s-]+\n{num * 12}", timing, "timing summary")
    whs, wpws = float(summary[4]), float(summary[8])
    if whs < 0 or wpws < 0:
        raise ValueError(f"hold slack {whs}, pulse width slack {wpws}")
    period, wns = float(path["PERIOD"]), float(path["SLACK"])

    def used(name):
        return float(grab(rf"^\|\s*{name}\*?\s*\|\s*([\d.]+)\s*\|", util, name)[0])
    return {"status": "OK", "period_ns": period, "wns_ns": wns, "whs_ns": whs, "fmax_mhz": round(1000 / (period - wns), 2),
            "lut": int(used("Slice LUTs")), "slices": int(used("Slice")), "ff": int(used("Slice Registers")), "bram36": used("Block RAM Tile"),
            "levels": path["LOGIC_LEVELS"], "logic_ns": path["DATAPATH_LOGIC_DELAY"], "route_ns": path["DATAPATH_NET_DELAY"],
            "start": path["STARTPOINT_PIN"], "end": path["ENDPOINT_PIN"], "critical_warnings": path["CRITICAL_WARNINGS"]}


def tool_path(path, windows):
    """Path as Vivado sees it: a Windows Vivado started from WSL needs Windows paths."""
    if not windows:
        return str(path)
    return subprocess.run(["wslpath", "-m", str(path)], capture_output=True, text=True, check=True).stdout.strip()


def run(cfg, todo, base, args):
    design, vcs, depth = cfg
    out = args.work / f"{design}_v{vcs}_d{depth}"
    for directive in todo:  # an old report must never be read as a new one; finished runs keep theirs
        shutil.rmtree(out / directive, ignore_errors=True)
    out.mkdir(parents=True, exist_ok=True)
    win = args.vivado.endswith(".bat")
    cmd = ["cmd.exe", "/c", args.vivado] if win else [args.vivado]
    cmd += ["-mode", "batch", "-nojournal", "-log", "vivado.log", "-source", tool_path(ROOT / "fpga/pnr.tcl", win),
            "-tclargs", design, tool_path(ROOT, win), tool_path(out, win), str(vcs), str(depth), *todo]
    left, version, last = list(todo), "", ""

    def record(directive, result):
        append(base | {"design": design, "num_vcs": vcs, "buffer_depth": depth, "directive": directive,
                       "vivado": version, "date": date.today().isoformat()} | result)
        left.remove(directive)
        print(f"{design} v{vcs} d{depth} {directive}: {result['status']} {result.get('fmax_mhz', result.get('note'))}", flush=True)

    with open(out / "console.log", "w") as log, subprocess.Popen(
            cmd, cwd=out, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace") as p:
        for line in p.stdout:
            log.write(line)
            last = line.strip() if line.startswith("ERROR") else last
            word = line.split()
            if line.startswith("RUN_INFO"):
                version = word[2]
            elif line.startswith("RUN_FAIL"):
                record(word[1], {"status": "FAILED", "note": line.split(maxsplit=2)[2].strip()[:200]})
            elif line.startswith("RUN_DONE"):
                try:
                    record(word[1], parse(out / word[1]))
                except (OSError, ValueError, KeyError) as e:
                    record(word[1], {"status": "FAILED", "note": f"{type(e).__name__}: {e}"[:200]})
    for directive in list(left):
        record(directive, {"status": "FAILED", "note": (last or f"Vivado exited with {p.returncode}")[:200]})


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--vivado", default="vivado", help="vivado, or a Windows path to vivado.bat from WSL")
    ap.add_argument("--work", type=Path, default=ROOT / "fpga/build/pnr", help="run folder; on /mnt/<drive> for a .bat")
    ap.add_argument("--only", nargs="+", metavar="DESIGN:VCS:DEPTH", help="default: all 10 configurations")
    ap.add_argument("--directives", nargs="+", choices=DIRECTIVES, default=DIRECTIVES, metavar="NAME")
    args = ap.parse_args()
    args.work = args.work.resolve()
    configs = [(d, int(v), int(b)) for d, v, b in (c.split(":") for c in args.only)] if args.only else CONFIGS
    h, rows = inputs_hash(), load()
    if any(r["inputs"] != h for r in rows):
        sys.exit(f"{RUNS.name} holds runs of different RTL or scripts (now {h}): move it away to start a new set")
    done = {(r["design"], int(r["num_vcs"]), int(r["buffer_depth"]), r["directive"]) for r in rows if r["status"] == "OK"}
    for cfg in configs:
        todo = [d for d in args.directives if (*cfg, d) not in done]
        if todo:
            run(cfg, todo, {"inputs": h}, args)
    want = {(*c, d) for c in configs for d in args.directives}
    ok = {(r["design"], int(r["num_vcs"]), int(r["buffer_depth"]), r["directive"]) for r in load() if r["status"] == "OK"}
    return bool(want - ok)


if __name__ == "__main__":
    sys.exit(main())
