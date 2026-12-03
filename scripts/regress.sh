#!/usr/bin/env bash
# regress.sh SEEDS TESTS: run every test x seed, summary in logs/regress.log
set -u
SEEDS="${1:-1}"                       # changed: default seed 1
TESTS="${2:-}"                        # changed: no crash if missing
SIM="${SIM:-verilator}"               # new: same default as the Makefile
if [ -z "$TESTS" ]; then              # refuse an empty test list, like make check
  echo "FAIL: no tests given (expected tb/tests/*.f)"; exit 1
fi
mkdir -p logs/regress
: > logs/regress.log
fail=0
for t in $TESTS; do
  for s in $SEEDS; do
    t0=$(date +%s)
    if make -s sim TEST="$t" SEED="$s" SIM="$SIM" > "logs/regress/${t}_s${s}_${SIM}.log" 2>&1; then
      r=PASS
    else
      r=FAIL; fail=1
    fi
    printf '%-20s seed=%-4s %s %ss\n' "$t" "$s" "$r" "$(( $(date +%s) - t0 ))" | tee -a logs/regress.log
    if [ "$r" = FAIL ]; then
      echo "    reproduce: make sim TEST=$t SEED=$s SIM=$SIM" | tee -a logs/regress.log
    fi
  done
done
if [ "$fail" = 0 ]; then echo "regress: ALL PASS ($SIM)" | tee -a logs/regress.log
else echo "regress: FAILURES ($SIM), see reproduce lines above" | tee -a logs/regress.log; fi
exit $fail
