#!/usr/bin/env python3
"""mutate.py: apply each mutant in scripts/mutants/*.toml alone to a copy of the repo and run its test.

KILLED = test failed or hung, SURVIVED = TEST PASSED, STILLBORN = does not compile.
score = killed / (injected - equivalent - stillborn). Exit 1 if a mutant survives or a declared
equivalent gets killed, 2 on registry or baseline error. Report: logs/mutate/summary.md.

  python3 scripts/mutate.py --check            # registry only, no sim
  python3 scripts/mutate.py -j 4 --seeds 1 2 3
"""
import argparse, shutil, subprocess, sys, tempfile, tomllib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "logs" / "mutate"


def load():
    muts = []
    for f in sorted((ROOT / "scripts" / "mutants").glob("*.toml")):
        doc = tomllib.loads(f.read_text())
        muts += [{k: doc[k] for k in ("row", "block", "file", "test")} | m for m in doc["mutant"]]
    return muts


def apply(m, src):
    n = src.count(m["before"])  # one exact site, else the row is not auditable
    if n != 1:
        raise ValueError(f"{m['id']}: before found {n}x in {m['file']}")
    return src.replace(m["before"], m["after"])


def first_error(log):
    return next((l.strip()[:120] for l in log.splitlines() if "FAIL" in l or "%Error" in l), "")


def run(test, m, seeds, timeout):
    """(verdict, evidence) for mutant m on a private copy; m=None is the unmutated baseline."""
    name = m["id"] if m else f"baseline_{test}"
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp) / "t"
        shutil.copytree(ROOT, tree, ignore=shutil.ignore_patterns(".git", "obj_*", "logs", "xcelium_*"))
        if m:
            p = tree / m["file"]
            p.write_text(apply(m, p.read_text()))
        b = subprocess.run(["make", "-s", "build", f"TEST={test}"], cwd=tree, capture_output=True, text=True)
        if b.returncode:
            (OUT / f"{name}_build.log").write_text(b.stdout + b.stderr)
            return "STILLBORN", first_error(b.stdout + b.stderr)
        for s in seeds:  # same plusargs and gate as `make sim`; shortcut: verilator only, use make sim SIM=xcelium for lab runs
            cmd = [f"obj_{test}/sim", f"+seed={s}", f"+verilator+seed+{s}", "+verilator+rand+reset+2"]
            try:
                r = subprocess.run(cmd, cwd=tree, capture_output=True, text=True, timeout=timeout)
            except subprocess.TimeoutExpired:
                return "KILLED", f"seed {s}: timeout"
            out = r.stdout + r.stderr
            (OUT / f"{name}_s{s}.log").write_text(out)
            if r.returncode or "TEST PASSED" not in out.splitlines():
                return "KILLED", f"seed {s}: {first_error(out)}"
        return "SURVIVED", ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--block", nargs="*")
    ap.add_argument("--seeds", nargs="*", type=int, default=[1])
    ap.add_argument("-j", type=int, default=2)
    ap.add_argument("--timeout", type=int, default=300)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()

    muts = [m for m in load() if not a.block or m["block"] in a.block]
    try:
        for m in muts:
            apply(m, (ROOT / m["file"]).read_text())
    except ValueError as e:
        print(f"registry: {e}"); return 2
    print(f"{len(muts)} mutants, each before unique")
    if a.check:
        return 0

    OUT.mkdir(parents=True, exist_ok=True)
    for t in sorted({m["test"] for m in muts}):  # a kill on a failing test means nothing
        v, e = run(t, None, a.seeds, a.timeout)
        if v != "SURVIVED":
            print(f"baseline {t} {v}: {e}"); return 2

    with ThreadPoolExecutor(a.j) as ex:
        res = list(ex.map(lambda m: run(m["test"], m, a.seeds, a.timeout), muts))

    sh = lambda *c: subprocess.run(c, cwd=ROOT, capture_output=True, text=True).stdout.strip()
    tick = lambda s: "`" + s.replace("|", "\\|") + "`"
    md, bad = [f"commit `{sh('git', 'rev-parse', '--short', 'HEAD')}`, {sh('verilator', '--version')}, seeds {a.seeds}", ""], []
    for row in sorted({m["row"] for m in muts}):
        rows = [(m, v, e) for m, (v, e) in zip(muts, res) if m["row"] == row]
        den = [v for m, v, _ in rows if not m.get("equivalent") and v != "STILLBORN"]
        md += [f"## {row} {rows[0][0]['block']}: {den.count('KILLED')}/{len(den)} killed", "",
               "| id | class | before | after | verdict | evidence |", "|---|---|---|---|---|---|"]
        for m, v, e in rows:
            eq = m.get("equivalent", False)
            if v != "STILLBORN" and (v == "SURVIVED") != eq:
                bad.append(m["id"])
            md.append(f"| {m['id']} | {m.get('class', '')} | {tick(m['before'])} | {tick(m['after'])} | "
                      f"{v}{' (equivalent)' if eq else ''} | {e.replace('|', '/') or m.get('note', '')} |")
        md.append("")
    (OUT / "summary.md").write_text("\n".join(md))
    print("\n".join(md) + (f"\nattention: {bad}" if bad else ""))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
