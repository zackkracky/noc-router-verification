# Lab qualification, 2026-12-16

Evidence for rows `Q-006` to `Q-009` in `docs/RESULTS.md` R1. Run on lab host cad4 against `main` at `7ff4d15`, downloaded as a GitHub zip. Two working folders: Team A (front half and router_top) and Team B (back half, infra, JasperGold).

| File | Backs | Contents |
|---|---|---|
| `tool-versions.txt` | all rows | tool versions, commit, zip hash, bench edits |
| `xcelium-summary.txt` | `Q-006`, `Q-007` | final `logs/summary.txt` verbatim, Team A (13 tests, 78/78) and Team B (10 tests, 60/60), then Team B's 16 reruns with `XRFLAGS=+seed=N`, 16/16. All PASS |
| `jasper-fifo.excerpt.log` | `Q-008` | `jg -batch formal/fifo.tcl`: every proven and covered line plus the report summary |
| `jasper-analyze-all.excerpt.log` | `Q-009` | analyze of 10 RTL files and elaborate of `router_top` |

Only the final passing runs are here. The failing runs stay in archives A-003 and A-004: make parse failures before the TP-003 bench edit, and Team B's first 54/60 before the TP-004 fix. Q-007 records them.

Redactions follow `docs/qual/2026-10-28/README.md`: `<lab-scratch>`, `<tool-install>`, `<user>`, `<lab-host>`. In the JasperGold excerpt, the banner, the Tcl echo, engine codes, ProofGrid scheduling lines and the duplicate prove summary are removed; in the analyze-all excerpt, the per-module compile lines. No PASS, FAIL, proven or covered line is removed.

Reproduce (lab machine, csh, from repo root, with TP-003 and TP-004 merged):

```
make check SIM=xcelium SEEDS="1 2 3 4 5" TESTS="<13 Team A tests>"
make check SIM=xcelium SEEDS="1 2 3 4 5" TESTS="<10 Team B tests>"
jg -batch formal/fifo.tcl
jg -batch formal/analyze_all.tcl
```
