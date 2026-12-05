# STATE

Updated: 2026-12-05 (Arnav). Single snapshot; history lives in SYNC.md. Repo facts refreshed to `main` at `7ff4d15` (#36-#48 merged 3-4 Dec).

## Phase
Phase 1b. The front half and the `router_top` integration merged on 3-4 Dec, during the exam blackout (3 Nov to 9 Dec; last paper 9 Dec). The Phase 1 exit test passes on Verilator: `tb_router_top` sends one packet on each of the 20 port pairs, then 60 packets from five inputs at once with VCs and credits, checked by the scoreboard. Phase 1 exit is declared once the same tests pass on Xcelium. The 5 Dec lab session was cancelled (lab access denied), so nothing has run on Xcelium or JasperGold since 28 Oct. No session 7-9 Dec. Work resumes 10 Dec.

## Next deadlines
| Date | Item | Owner |
|---|---|---|
| 2026-12-10 | Book a new lab date: Xcelium on all tests (Phase 1 exit), JasperGold FIFO proof, JasperGold analyze of the full router. The 5 Dec kit in project files is reused as is | Arnav |
| 2026-12-10 | Fix the Makefile so `xrun` gets `+seed=N`, before the lab run | Arnav |
| 2026-12-1x | `tb/sva/PLAN.md` v3 (58 properties) as a PR | Aashish |
| 2026-12-1x | INTERFACE.md spec-v1: four sign-offs on one commit, then tag | all |
| 2027-01-24 | Property plan freeze tag | Aashish |
| 2027-02-15 | Mutation campaign run 1 | Aashish |
| 2027-02-28 | Phase 2 exit | all |

## Open pull requests
None. #35 and #38 closed unmerged (re-cut as #36 and #41-#46). CI green on `7ff4d15`.

## Gate 1
Met late on 2026-10-21 by PR #18 (`7df0cca`): `input_fifo` passing `tb_fifo`, P01-P06 bound and passing, driver/monitor and `tb_fifo_link` on `main`.

## Status
| Item | Status | Owner |
|---|---|---|
| CI lint-and-sim | `make check SEEDS="1 2 3 4 5"` then `make neg` on every PR and push; Verilator 5.020. 92/92 and 9/9 on `7ff4d15` (#48) | Sachin, Arnav |
| `make regress` | seeded regression with reproduce lines (#47) | Sachin |
| INTERFACE.md (spec-v1) | DRAFT, untagged. s0 row refreshed by #48. No four sign-offs on one commit | Sachin (all four sign off) |
| `rtl/pkg/noc_pkg.sv` + `tb_noc_pkg` | on `main` (#14) | Arnav |
| `rtl/front/input_fifo.sv` + `tb_fifo` | on `main` (#13, #37); PM-001 fixed; 6 inline asserts still in RTL | Revanth |
| `rtl/front/route_unit.sv` + `tb_route` | on `main` (#36) | Revanth |
| `rtl/front/vc_allocator.sv` + `tb_vc_allocator{,_3vc,_4vc}` | on `main` (#39) | Revanth |
| `rtl/front/input_port.sv` + `tb_input_port*` (7 tests) | on `main` (#41-#46) | Revanth |
| `rtl/back/rr_arbiter.sv` + `tb_rr_arbiter` | on `main` (#16); M-001 5/5; D-003 | Arnav |
| `rtl/back/switch_allocator.sv` + `tb_switch_allocator` | on `main` (#20); M-002 7/7; D-001, D-002 | Arnav |
| `rtl/back/crossbar.sv` + `tb_crossbar` | on `main` (#29); M-004 5/5 | Arnav |
| `rtl/back/output_unit.sv` + `tb_output_unit` | on `main` (#30); M-005 7/7 | Arnav |
| `rtl/back/router_top.sv` + `tb_router_top` | on `main` (#48), integrated. 2 mutants killed (VC release disabled, output VC forced 0). Known survivor: `input_port` dequeue on `sa_grant` without the ACTIVE check; needs an `ip_sva` property | Arnav |
| `tb/sva/fifo_sva.sv` P01-P06 + `bind_all.sv` | on `main` (#17), CI on `tb_fifo`, `tb_fifo_link` | Aashish |
| `tb/sva/PLAN.md` | v2 on `main` (52). v3 (58, freeze candidate, 28 Oct) not yet on `main`; it is the plan of record and must land before any v3 ID is cited | Aashish |
| Link environment | on `main` (#18) | Sachin |
| Scoreboard v1 + XY reference model | on `main` (#40), `tb_scoreboard` | Aashish |
| Constrained-random class env, coverage | not started | Sachin, Aashish |
| Formal | `formal/fifo.tcl` on `main`. No proof has run: the 28 Oct run failed on TP-001 (fixed since) and the 5 Dec rerun was cancelled. `formal/env_rx.sv`, `formal/assume.sv` do not exist | Aashish, Arnav |
| `LICENSE` | Apache-2.0 (#34) | all |

Counters: RTL on `main`: `noc_pkg` plus 9 of 9 modules; front half 4/4, back half 4/4, `router_top` integrated. Tests on `main` 24 (`tb/tests/*.f`). SVA 6/58 (repo plan file still reads 6/52). Coverage n/a. Counted bugs (`B-nnn`) 0, floor 2 by 28 Feb. Records: PM-001 CLOSED, PM-002 and PM-003 FIXED pending verifier sign-off, TP-001 FIXED pending a clean `analyze`; none counts. Paper draft none; PAPER_PLAN v1.0 and VENUES v2 frozen.

## Lab sessions
- 28 Oct 2026 (`08c0fdf`): Xcelium, 8 tests, 48/48 pass (Q-001). JasperGold failed at `analyze` on TP-001 (Q-003).
- 4 Dec finding: the Makefile passes `+seed=N` to Verilator but not to `xrun`, so in Q-001 `tb_rr_arbiter` and `tb_switch_allocator` ran seed 1 five times. Tool issue, not a DUT bug.
- 5 Dec 2026: cancelled, lab access denied. Nothing ran.
- Not yet run on Xcelium: every test added after 28 Oct (front half, `crossbar`, `output_unit`, `router_top`, scoreboard).

## Blockers
1. No lab date. Phase 1 exit and the first JasperGold proof both wait on it.
2. `tb/sva/PLAN.md` v3 not on `main`.
3. INTERFACE.md spec-v1 not signed off.
4. Semester 6 dates unknown; its end-sem must finish before 17 May 2027.
5. `formal/env_rx.sv` and the VC-allocation wait bound are not written.

## Team
| Name | Code | GitHub | Owns |
|---|---|---|---|
| Revanth | R1 | @revantharigela | rtl/front: input_fifo, route_unit, input_port, vc_allocator |
| Arnav | R2 | @zackkracky | rtl/back, rtl/pkg: rr_arbiter, switch_allocator, crossbar, output_unit, router_top; coordinator |
| Sachin | V1 | @sachin19-02 | tb/env, tb/tests, Makefile, CI |
| Aashish | V2 | @coolboy965 | tb/sva, tb/cov, formal, scoreboard, bug log; docs editor |
