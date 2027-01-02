# noc-router-verification

![CI](https://github.com/zackkracky/noc-router-verification/actions/workflows/ci.yml/badge.svg)

Parameterized 5-port wormhole NoC router (VCs, XY routing, round-robin switch allocation, credit flow control) and the SystemVerilog environment that verifies it. The verification methodology is the contribution; the router is the vehicle. The planned paper compares which bug classes constrained-random simulation, SVA in simulation and formal each catch, over 37 mutants in 7 classes.

Guide: Prof. P. Anuradha, CBIT. Current phase, gates and counters: [`docs/STATE.md`](docs/STATE.md). Weekly history: [`docs/SYNC.md`](docs/SYNC.md).

## Status

- All modules are on `main` and `router_top` is integrated. `tb_router_top` sends one packet on each of the 20 port pairs (HEAD latency 5 cycles, INTERFACE s7.1), then 60 packets from five contending inputs through the scoreboard.
- `make check` (lint + seeds) runs every `tb/tests/*.f` on every PR and push; `make neg` runs two expected-failure tests.
- SVA: P01-P06 (FIFO) bound to `input_fifo`, run in `tb_fifo` and `tb_fifo_link`. Plan: [`tb/sva/PLAN.md`](tb/sva/PLAN.md). Phase 2 floor: a named set of 40 properties passing, each with a registered mutant kill and a reachable antecedent cover.
- Formal: no property proven yet. Coverage: `tb/cov/` does not exist yet. Both are Phase 2 (Jan-Feb 2027).
- Phase 2 class TB: `flit_txn` + 4-pattern `generator` (`tb_generator`); class env (`driver_c`, `sink_c`, `env`) drives `router_top` in `tb_random_uniform`, 300 scoreboard-checked packets per seed (more than the 256 pkt_ids, so ID reuse is exercised). HOTSPOT, ADVERSARIAL, NEIGHBOUR tests follow.

## Results so far

Each row traces to [`docs/RESULTS.md`](docs/RESULTS.md) (commit, command, tool version). Mutants and real defects never share a table.

| id | Result | Standing |
|---|---|---|
| M-001 | `rr_arbiter`: 5/5 non-equivalent mutants killed; the sixth (no-wrap) is port-equivalent, separated only by an internal `ptr_q < N` property | pilot mutation |
| M-002 | `switch_allocator`: 7/7 mutants killed by a reference model plus s7 contract checks | pilot mutation |
| D-001 | `switch_allocator` max wait 4/9/13/14 cycles at `NUM_VCS` 1-4 vs `N_SA = NUM_VCS*NUM_PORTS-1` = 4/9/14/19; tight only at `NUM_VCS <= 2` | measured, not proven |
| D-002 | `switch_allocator` efficiency vs maximum bipartite matching: 1.0000/0.9136/0.8345/0.7795 at `NUM_VCS` 1-4 | measured |
| PM-001 | cross-written P06 failed at 95 ns on a FIFO whose own unit test passed (`credit_out` registered, not combinational) | pre-merge, not counted |
| TP-001 | JasperGold `analyze` rejected `input logic` under `` `default_nettype none `` in 5 files Verilator and Xcelium accepted | portability, not counted |

Counted RTL bugs (`B-nnn`): 0 of the 2 Phase 2 exit requires.

## Team

| Name | Code | GitHub | Owns | Paper section |
|---|---|---|---|---|
| Revanth | R1 | @revantharigela | `rtl/front/` | Router Architecture |
| Arnav | R2 | @zackkracky | `rtl/back/`, `rtl/pkg/`; coordinator | Results: area and timing |
| Sachin | V1 | @sachin19-02 | `tb/env/`, `tb/tests/`, Makefile, CI | Verification Methodology |
| Aashish | V2 | @coolboy965 | `tb/sva/`, `tb/cov/`, `formal/`, scoreboard, bug log | Intro, Related Work, Conclusion; editor |

Each RTL owner writes the assertions for the other half, never their own. Reviewer per path: [`.github/CODEOWNERS`](.github/CODEOWNERS).

## Quick start

Setup: [`docs/SETUP.md`](docs/SETUP.md) (WSL2 Ubuntu 24.04, Verilator 5.020+, Icarus 12, GTKWave; repo under `~/`). Xcelium and JasperGold are lab-only.

```bash
git clone git@github.com:zackkracky/noc-router-verification.git && cd noc-router-verification
make lint TEST=tb_noc_pkg
make sim  TEST=tb_noc_pkg SEED=1 WAVES=1   # logs/tb_noc_pkg_s1.fst
make waves TEST=tb_noc_pkg SEED=1          # GTKWave
make check SEEDS="1 2 3 4 5"               # what CI runs; logs/summary.txt
make neg                                   # expected failures; logs/negative-summary.txt
```

Every test must print `TEST PASSED`. CI (`lint-and-sim`) runs `make check SEEDS="1 2 3 4 5"` then `make neg`; `logs/` and waves of failing seeds are kept 14 days as the run artifact.

| Target | Variables | Does |
|---|---|---|
| `lint` | `TEST=` | Verilator `-Wall --lint-only`, warnings fatal |
| `lint-rtl` | `FILE=` | one RTL file with `noc_pkg`, submodules found in `rtl/front rtl/back` |
| `build` | `TEST=` | compile only |
| `sim` (`run`) | `TEST= SEED= WAVES=0/1 SIM=verilator/xcelium` | build, run, require `TEST PASSED`; logs in `logs/` |
| `waves` | `TEST= SEED=` | newest `.fst`/`.vcd`, with `tb/tests/waves/<TEST>.gtkw` if present |
| `check` | `SEEDS= TESTS= SIM=` | lint + sim per seed for every test; non-zero on any FAIL |
| `neg` | `WAVES=` | malformed framing and invalid VC must fail with the expected message |
| `regress` | `SEEDS= TESTS= SIM=` | `scripts/regress.sh`; prints a reproduce line per failure (#47) |
| `cov`, `formal` | | Phase 2 stubs |
| `clean` | | removes `obj_*`, `xcelium_*`, `logs/` |

Filelist: `tb/tests/<TEST>.f` if present, else `filelist.f`; `FILELIST=` overrides. Each test ships its own `.f` (package, interfaces, RTL, test); never edit `filelist.f` for one test. `SIM=xcelium` runs `xrun -svseed $(SEED)` with VCD.

## Layout

| Path | Contents |
|---|---|
| `rtl/pkg/` | `noc_pkg.sv`: constants, enums, 30-bit `hdr_t`, `vc_w()`/`cnt_w()` |
| `rtl/front/` | input FIFOs, routing, input port, VC allocator |
| `rtl/back/` | arbiter, switch allocator, crossbar, output units, `router_top` |
| `tb/env/` | `flit_if`, `flit_pkt`, driver, monitor (#18), scoreboard with XY reference model (#40); `flit_txn` and 4-pattern `generator` (`tb_generator`); class env `driver_c`, `sink_c`, `env` through `router_top` (`tb_random_*`) |
| `tb/tests/` | `tb_<name>.sv` + `tb_<name>.f` per test; `waves/` has a `.gtkw` per test |
| `tb/sva/` | `PLAN.md`, `<block>_sva.sv` per block, `bind_all.sv` (the only place SVA attaches) |
| `formal/` | JasperGold Tcl per block; `fifo.tcl` first |
| `scripts/` | `regress.sh` (#47); `cov_merge.py`, `mutate.py` in Phase 2 |
| `fpga/` | Vivado place-and-route of 9 `router_top` configurations and a 3x3 mesh: Fmax, area, critical path; Yosys synthesis sweep ([`fpga/README.md`](fpga/README.md), [`fpga/ISSUES.md`](fpga/ISSUES.md)) |
| `docs/` | see Documents |

`tb/cov/` and `docs/paper/` arrive with their first file. `LICENSE` changes need all four owners.

## Parameters

Contract: [`docs/INTERFACE.md`](docs/INTERFACE.md) (flit layout s2, link handshake s4-s5, credits s5). Any change is a PR reviewed by all four.

| Parameter | Default | Range | Notes |
|---|---|---|---|
| `FLIT_WIDTH` | 64 | 32-128 | payload = `FLIT_WIDTH - 30` |
| `NUM_VCS` | 2 | 2-4 | `VC_W = vc_w(NUM_VCS)`, floor 1 |
| `BUFFER_DEPTH` | 4 | 2, 4, 8 | `CNT_W = $clog2(DEPTH+1)`; credit counters reset to this |
| `X_COORD`, `Y_COORD` | 0, 0 | 0-7 | E is +x, N is +y |
| `ROUTE_ALGO` | `"XY"` | `"XY"`, `"WF"` (Phase 3) | on `route_unit` |

Ports `N=0 E=1 S=2 W=3 L=4`. Flit types `HEAD BODY TAIL HEAD_TAIL`. VC states `IDLE ROUTING WAIT_VC ACTIVE`. The VC travels on sideband `flit_vc`. Link is valid-only (no `ready`); credits return as `credit_valid` + `credit_vc`, one per cycle, registered once in `input_port`.

## Modules

Updated in the PR that lands or changes a module, together with `docs/INTERFACE.md`. All are lint-clean and pass on `main`.

| Module | File | Owner | Purpose | Test |
|---|---|---|---|---|
| `noc_pkg` | `rtl/pkg/noc_pkg.sv` | Arnav | constants, enums, `hdr_t`, width helpers | `tb_noc_pkg` (#14) |
| `input_fifo` | `rtl/front/input_fifo.sv` | Revanth | FWFT FIFO per VC, combinational `credit_out` on dequeue | `tb_fifo` (#13); PM-001 fixed pre-merge |
| `route_unit` | `rtl/front/route_unit.sv` | Revanth | combinational XY route, `out_port_onehot`; `route_credit` reserved for WF | `tb_route` (#36): 64 x 64 positions |
| `input_port` | `rtl/front/input_port.sv` | Revanth | `NUM_VCS` FIFOs, per-VC FSM, registered credit return, SA request | `tb_input_port*`, 7 tests (#41-#46) |
| `vc_allocator` | `rtl/front/vc_allocator.sv` | Revanth | output VC allocation, round-robin per output VC, one busy/owner table | `tb_vc_allocator*` (#39) |
| `rr_arbiter` | `rtl/back/rr_arbiter.sv` | Arnav | masked-priority RR, one-hot grant; shared by SA stage 1, SA stage 2, VA (INTERFACE s7.2) | `tb_rr_arbiter` (#16) |
| `switch_allocator` | `rtl/back/switch_allocator.sv` | Arnav | separable input-first SA, two `rr_arbiter` stages | `tb_switch_allocator` (#20); 7/7 mutants |
| `crossbar` | `rtl/back/crossbar.sv` | Arnav | 5x5 flit + VC mux on `xbar_sel[o][p]` | `tb_crossbar` (#29); 5/5 mutants |
| `output_unit` | `rtl/back/output_unit.sv` | Arnav | output register, per-VC credit counter; `ocredit_avail`/`ocredit_count` | `tb_output_unit` (#30); 7/7 mutants |
| `router_top` | `rtl/back/router_top.sv` | Arnav | 5 input ports, VA, SA, crossbar, 5 output units | `tb_router_top` (#48): 20 port pairs, contention, scoreboard |

## Coding conventions

Checked by `make lint` (`-Wall`, warnings fatal, never `-Wno-fatal`) and in review. Reference file: `rtl/front/input_fifo.sv`.

1. SystemVerilog-2017, one module per file, file name = module name.
2. `snake_case` everywhere; parameters `UPPER_CASE`; instances `u_<module>`.
3. `` `default_nettype none `` at top, `` `default_nettype wire `` at bottom. No `` `timescale `` in RTL.
4. One-line header comment (purpose, interface). Short trailing comments `// something`.
5. Synchronous active-low `rst_n`, `if (!rst_n)` first in `always_ff @(posedge clk)`.
6. `always_comb` / `always_ff` only. No `always @*`, `initial`, latches or `#` delays in RTL.
7. `logic` for internals and outputs; inputs are `input wire logic` (1800-2017 s23.2.2.3; JasperGold errors on bare `input logic`, TP-001). No `reg`, bare `wire` or `integer`.
8. FSMs: `typedef enum logic [N-1:0] {...} state_e`, next state in `always_comb`, every `case` has `default:`.
9. `VC_W`/`CNT_W` from `noc_pkg::vc_w()`/`cnt_w()`, never raw `$clog2`. No hardcoded widths. Verilator `WIDTH`, `UNUSED`, `LATCH`, `BLKSEQ`, `CASEINCOMPLETE` clean; the only `UNUSEDSIGNAL` waiver is the two WF ports in `route_unit`.
10. Port order `clk`, `rst_n`, inputs, outputs; one per line; parameters first with defaults.
11. `<=` in `always_ff`, `=` in `always_comb`, never mixed.
12. Shared types from `noc_pkg`; `flit_t` declared locally as `logic [FLIT_WIDTH-1:0]`.
13. `tb/` may use classes, queues, `$display`, `initial`; `rtl/` may not.
14. Tests: `tb_<name>.sv` + `tb_<name>.f`, module = file name, end with `$display("TEST PASSED")`.

Liveness: `##[0:N]` in simulation, `s_eventually` under `` `ifdef FORMAL ``.

## Process

(enforced) = checked by the `protect-main` ruleset or CI; the rest in review. A PR that breaks a rule is sent back. Authorship order is counted from merged history.

### Rules

1. Never push to `main`: branch, PR, one review, squash merge. No bypass, owner included. (enforced)
2. Branch `<name>/<short-task>` from fresh `main` (`revu/input-fifo`). Stack on an open PR only when your code needs its files; stay Draft until the base merges. Merge within 5 days; rebase or split after 2 weeks. Never commit to someone else's branch; delete yours after merge.
3. Commit `<scope>: <what changed>`, imperative, under 72 chars. Scopes: `rtl pkg fifo route vc_alloc sw_alloc arb xbar credit tb sva cov formal ci docs scripts make`. Body only when the why is not obvious. One logical change per commit (RTL + its test is one); `make lint` passes at every commit. Squash WIP before the PR.
4. No generated files (`obj_*`, `xcelium_*`, `logs/`, `*.fst`, `*.vcd`, `*.log`, coverage), secrets, absolute paths or editor settings. Push protection blocks tokens. (enforced)
5. PR: fill the template (what, why, command and seed, covering test/property), `Closes #<issue>`, under 400 changed lines, Ready only with `make check` green locally. Linear history: rebase on `origin/main`, `--force-with-lease`, own branch only. (enforced)
6. Reviewer from CODEOWNERS, never self-approve (enforced). Review within 24 h on weekdays or hand off. Order: functional, protocol, synthesizability, style; each comment gives line, failure, fix. Pull and run (`gh pr checkout <n> && make sim TEST=<test>`) before approving RTL or scoreboard changes.
7. Author answers every comment, merges after approval, edits the squash message, and owns `main` staying green.
8. Commit email matches your GitHub account. Push before closing the laptop.

### Every change carries proof

| Change | Must include |
|---|---|
| New module or interface | directed test exercising every port; Modules table and `docs/INTERFACE.md` in the same PR |
| RTL behavior change | test that fails on the old RTL |
| Bug fix | catching property or test that fails pre-fix; `docs/bugs/<ID>.md` (all fields) + `docs/BUG_LOG.md` row; closed by someone other than the fixer. `B-nnn` = merged RTL (counted), `PM-nnn` = branch catch, `TP-nnn` = tool finding |
| New SVA property | name, intent, clock/reset, group, `PLAN.md` row; liveness has a bounded form |
| New covergroup | named bins, explicit crosses, unreachable bins listed with reason |
| Parameter change | default stated, one test at a non-default value |

### Sync and tracking

- `git pull` only on `main` (`pull.ff only`); on a branch `git fetch && git rebase origin/main`. Pull at the start of every session. Stash for minutes only.
- Every task is an issue before it is a branch. Milestones: Phase 1 exit (Dec 2026), Phase 2 exit (Feb 2027), Paper (Apr 2027).
- RTL bugs: issue labelled `bug` + `docs/BUG_LOG.md` row.

### When something goes wrong

| Situation | Do |
|---|---|
| Committed to `main` locally | `git switch -c <name>/<task>`; `git switch main && git reset --hard origin/main` |
| Push rejected GH013 | you pushed to `main`; branch and open a PR |
| Merged PR broke `main` | Revert button, merge the revert, fix on a new branch the same day |
| Committed a secret or personal path | tell the team, rotate, drop the commit with `git rebase -i`, `--force-with-lease` (a delete commit keeps history) |
| Rebase conflict you do not understand | `git rebase --abort`, post the output |
| Lost work | `git reflog`, `git reset --hard HEAD@{n}` |
| Detached HEAD | `git switch -c rescue` |

This section wins for process; `docs/STATE.md` wins for dates and status. Change either by PR.

## Documents

| File | What | Owner |
|---|---|---|
| [`docs/INTERFACE.md`](docs/INTERFACE.md) | parameters, flit layout, routing, link, credits, front/back boundary, reset; `spec-v1` tagged when all four sign the same commit | Sachin |
| [`docs/STATE.md`](docs/STATE.md) | current snapshot: phase, gates, bugs, counters | Arnav |
| [`docs/SYNC.md`](docs/SYNC.md) | append-only sync: done / planned / blocked / decisions | everyone |
| [`docs/RESULTS.md`](docs/RESULTS.md) | every reported number: commit, command, tool version, log location; quote `SIM=` with every seed | |
| [`docs/BUG_LOG.md`](docs/BUG_LOG.md), `docs/bugs/` | defect index and one record per defect (`TEMPLATE.md`) | fix author |
| [`tb/sva/PLAN.md`](tb/sva/PLAN.md) | named properties, group, owner, status, bounds | Aashish |
| `docs/wavedrom/` | HEAD pipeline and credit-stall timing (INTERFACE s5) | Sachin |
| [`docs/SETUP.md`](docs/SETUP.md) | per-machine setup | |

## Tools

| Tool | Where | Use |
|---|---|---|
| Verilator 5.020+ | everyone | lint, sim, CI; `--assert` supports `##[0:N]`; ignores `constraint` blocks (CONSTRAINTIGN), so the class TB picks fields with `$urandom_range` |
| Icarus 12, GTKWave | everyone | fallback sim, `make waves` |
| Xcelium (xrun 22.09-s003) | lab | `SIM=xcelium` cross-check. 28 Oct 2026: 8 tests lint + seeds 1-5 reported green (Q-001), but the Makefile did not pass `SEED` to `xrun`, so seeds 2-5 reran seed 1; fix pending. Not yet run: every test added since, incl. `tb_crossbar`, `tb_output_unit`, `tb_router_top` |
| JasperGold 2022.09 | lab | Phase 2 formal. `formal/fifo.tcl` entry point; TP-001 fixed in #21, clean `analyze` re-run pending |

## References

Dally and Towles, *Principles and Practices of Interconnection Networks*, ch. 13, 16, 18, 19. Becker and Dally, "Allocator Implementations for NoC Routers", SC 2009. Peh and Dally, "A Delay Model and Speculative Architecture for Pipelined Routers", HPCA 2001.

## License

Apache-2.0, see [`LICENSE`](LICENSE). Copyright 2026 the noc-router-verification contributors. Covers RTL, testbenches, assertions, scripts and docs; contributions under the same terms.
