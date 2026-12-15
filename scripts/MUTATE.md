# mutate.py: mutation testing for the NoC router

## What it does

A passing test only means something if it would fail on wrong RTL. mutate.py plants one small
bug (a mutant) in a throwaway copy of the repo, builds it, and runs the unit test. If the test
fails, the mutant is KILLED. If it still prints TEST PASSED, it SURVIVED and the test has a blind
spot. Every mutant is an exact before/after line in `scripts/mutants/*.toml`, so any run can be
reproduced (the RESULTS.md R2 rule). Your working tree is never edited.

score = killed / (injected - equivalent - stillborn)

- KILLED: test failed or hung (`--timeout`, default 300 s)
- SURVIVED: test passed
- STILLBORN: mutant does not compile, left out of the score
- equivalent: declared in the TOML (RR-M6), expected to survive, left out of the score

Exit 1 if a non-equivalent mutant survives or a declared equivalent is killed; 2 if the registry
or the unmutated baseline fails.

## Setup

Python >= 3.11 (stdlib `tomllib`), plus the Verilator, make and g++ that `make sim` already needs.
No pip packages.

```
git checkout -b arnav/mutate-py
git apply mutate-py.patch
make mutate MUTFLAGS=--check        # every `before` occurs exactly once, no sim
make mutate SEEDS="1 2 3" JOBS=4    # full run, report in logs/mutate/summary.md
python3 scripts/mutate.py --block crossbar
```

## Adding a mutant

```
[[mutant]]
id     = "SA-M1"
class  = "stage 2 ignores stage 1"
before = '''exact text, once in the file'''
after  = '''replacement'''
# equivalent = true
# note = "why"
```

`row`, `block`, `file`, `test` at the top of a TOML apply to all its mutants. Literal strings
(`'''...'''`) keep quotes and backslashes verbatim.

## Limits

- Verilator only. For a lab Xcelium row, apply a mutant's `before`/`after` by hand and run `make sim SIM=xcelium`.
- `scripts/mutants/rr_arbiter.toml` rebuilds M-001 from the class names in SYNC.md; the 21 Oct originals were never recorded.
