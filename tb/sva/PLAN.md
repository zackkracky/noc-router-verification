# SVA property plan (v3, freeze candidate)

Owner: Aashish (V2). Proposed 28 Oct 2026 against `main` at `08c0fdf`. Supersedes v2 (21 Oct) and the unmerged v2.1 draft.

Status: **58 planned. Phase 2 exit floor: 40 passing, each with at least one killed mutant and a reachable antecedent cover. Current: 6/58 written, bound and passing in CI (P01-P06).**

Freeze: this file becomes the measured property set when it is tagged `sva-plan-freeze` (s9). No paper mutant is written before that tag. VENUES.md rule 8 ("frozen at plan-v2") refers to this tag, not to a document version number.

Authority: signal names are those of `docs/INTERFACE.md` (s4 router ports, s5 timing, s6 FIFO, s7 boundary, s7.2 arbiter) and `rtl/pkg/noc_pkg.sv`. A property that contradicts INTERFACE.md is a defect in this file.

## 1. Rules

1. Independence: no RTL author writes properties for their own block. P/V: Aashish (FIFO, system, liveness). S: Sachin (link protocol). R: Revanth (Arnav's back half). A: Arnav (Revanth's front half, plus FIFO count-hold).
2. Bind only. One checker per block in `tb/sva/<block>_sva.sv`, attached in `tb/sva/bind_all.sv` as `u_<block>_sva`. No assertion inside RTL or inside a test module (s10 lists the three files that still violate this).
3. Every assertion: `@(posedge clk) disable iff (!rst_n)` (V07 is the only exception), label `a_<id>_<name>` with lowercase id, one-line intent comment, `$error("<ID> ...")`. Labels are referenced by BUG_LOG and the detection matrix; never rename after merge.
4. Every assertion with an implication gets a cover of its antecedent, `c_<id>_<name>`. A property whose antecedent cover is unreachable (Jasper) or unhit over the full regression (Xcelium) is vacuous and does not count.
5. Liveness ships in two forms: bounded `|-> ##[0:K]` for simulation (range starts at 0 because every grant in this design is combinational, INTERFACE.md s7.2) and unbounded `s_eventually` under `` `ifdef FORMAL ``. `K` is a named constant from s5, never a literal.
6. Environment constraints (rows marked env) are `assert` in simulation and `assume` under `` `ifdef FORMAL ``. Additional formal-only assumptions live in `formal/assume.sv` (s6) and are not counted.
7. A property counts toward the paper only if it kills at least one mutant in the detection matrix (rule 4 applies first).
8. Checker-local reference functions (`xy_ref`, `productive`) are written from INTERFACE.md s3 by the checker owner, never copied from `route_unit`.

Tool columns in the tables: Ver = Verilator 5.020 (`--assert`, no strong operators), Xcm = Xcelium, JG = JasperGold. `sim-only` = no meaningful formal form.

## 2. Property register

Notation: `hd(f)` = `hdr_t'(f[FLIT_WIDTH-1 -: HDR_W])`; `isH(f)` = `hd(f).ftype inside {HEAD, HEAD_TAIL}`; `isT(f)` = `hd(f).ftype inside {TAIL, HEAD_TAIL}`. `[o][v]`, `[p][v]` follow INTERFACE.md s7 dimensions; properties over arrays are generated per index.

### 2.1 FIFO, `fifo_sva` bound to `input_fifo` (9)

| ID | Label | Grp | Formula | Ver/Xcm/JG | Owner |
|---|---|---|---|---|---|
| P01 | no_write_when_full | protocol (env) | `full \|-> !wr_valid` | Y/Y/assume | Aashish |
| P02 | no_read_when_empty | protocol (env) | `empty \|-> !rd_ready` | Y/Y/assume | Aashish |
| P03 | count_in_range | safety | `count <= DEPTH` | Y/Y/Y | Aashish |
| P04 | count_inc | safety | `wr_valid && !full && !rd_ready \|=> count == $past(count)+1` | Y/Y/Y | Aashish |
| P05 | count_dec | safety | `rd_ready && rd_valid && (!wr_valid \|\| full) \|=> count == $past(count)-1` | Y/Y/Y | Aashish |
| P06 | credit_iff_dequeue | protocol | `credit_out == (rd_ready && rd_valid)` | Y/Y/Y | Aashish |
| A14 | fifo_count_hold | safety | `(wr_valid && !full) == (rd_ready && rd_valid) \|=> $stable(count)` | Y/Y/Y | Arnav |
| V16 | fifo_fwft_stable | safety | `rd_valid && !rd_ready \|=> rd_valid && $stable(rd_data)` (INTERFACE.md s6 FWFT requirement) | Y/Y/Y | Aashish |
| V17 | fifo_data_integrity | data | Symbolic slot: stable free `trk`; checker counts accepted writes `wn` and dequeues `rn`; captures `wr_data` when `enq && wn == trk`; asserts `deq && rn == trk \|-> rd_data == cap`. Sim: `trk` re-armed to `wn` each time the tracked word leaves | Y/Y/Y | Aashish |

P01-P06 IDs are fixed by INTERFACE.md s6 and already merged. V16 and V17 are the FWFT and data checks s6 asks this file to assign. V17 is the only port-level check that sees `rd_ptr`/`wr_ptr` faults; v2 left those to the scoreboard.

### 2.2 Link protocol, `link_sva` (9)

Bound twice, selected by `parameter bit ENV`: ENV=1 on every TB `flit_if` (input links; `assume` under `` `ifdef FORMAL ``, `assert` in simulation), ENV=0 inside `router_sva` on the five `router_top` output links (DUT checks). S06 is generated only at ENV=0; inputs carry no destination contract. The checker keeps per VC a shadow credit `lc[v]` (reset `BUFFER_DEPTH`, `-1` on a sampled flit, `+1` on a sampled credit) and framing state `open[v]`, `id[v]`, `nx[v]`.

| ID | Label | Grp | Formula | Ver/Xcm/JG | Owner |
|---|---|---|---|---|---|
| S01 | valid_known | protocol | `!$isunknown({flit_valid, credit_valid})`, and `flit_valid \|-> !$isunknown({flit, flit_vc})` | Y/Y/sim-only | Sachin |
| S02 | no_send_without_credit | protocol | `flit_valid \|-> lc[flit_vc] > 0` (link shadow; the issue-time check is R12) | Y/Y/Y | Sachin |
| S03 | flit_vc_in_range | protocol | `flit_valid \|-> flit_vc < NUM_VCS` (live only at NUM_VCS = 3) | Y/Y/Y | Sachin |
| S04 | credit_vc_in_range | protocol | `credit_valid \|-> credit_vc < NUM_VCS` | Y/Y/Y | Sachin |
| S05 | no_credit_for_empty | protocol | `credit_valid \|-> lc[credit_vc] < BUFFER_DEPTH` | Y/Y/Y | Sachin |
| S06 | dest_correct | safety | output links only: `out_flit_valid[o] && isH(out_flit[o]) \|-> xy_ref(hd.dst_x, hd.dst_y) == o`; never reads `route_unit` | Y/Y/Y | Sachin |
| S07 | body_needs_open | protocol | `flit_valid && !isH(flit) \|-> open[flit_vc]` | Y/Y/Y | Sachin |
| S08 | head_needs_closed | protocol | `flit_valid && isH(flit) \|-> !open[flit_vc] && hd.flit_idx == 0` | Y/Y/Y | Sachin |
| S09 | pkt_continuity | protocol | `flit_valid && !isH(flit) \|-> hd.pkt_id == id[flit_vc] && hd.flit_idx == nx[flit_vc]` (INTERFACE.md s2: VC continuity per link; on outputs this is the wormhole no-interleave check) | Y/Y/Y | Sachin |

### 2.3 Back half, cross-checks by Revanth (15)

`arb_sva` on `rr_arbiter` (every instance), `sa_sva` on `switch_allocator`, `xbar_sva` on `crossbar`, `out_sva` on `output_unit`.

| ID | Label | Grp | Block | Formula | Ver/Xcm/JG |
|---|---|---|---|---|---|
| R01 | arb_grant_onehot0 | safety | rr_arbiter | `$onehot0(grant) && grant_vld == \|req && (!grant_vld \|\| grant[grant_idx])` | Y/Y/Y |
| R02 | arb_grant_implies_req | safety | rr_arbiter | `(grant & ~req) == '0` | Y/Y/Y |
| R03 | arb_pointer_advance | safety | rr_arbiter | `ptr_q < N`; `en && grant_vld \|=> ptr_q == wrap($past(grant_idx)+1)`; `!(en && grant_vld) \|=> $stable(ptr_q)`. Only check that kills the port-equivalent no-wrap mutant | Y/Y/Y |
| R04 | arb_bounded_overtake | liveness | rr_arbiter | Safety form: per `i`, checker counts consumed grants to others while `req[i] && !grant[i]`; assert count `<= N_ARB = N-1`. Formal twin: `req[i] \|-> s_eventually grant[i]` under fair `en`. Bounded overtaking is inductive; no cycle bound to guess | Y/Y/Y |
| R05 | sa_grant_implies_req | safety | switch_allocator | `(sa_grant[p] & ~sa_req[p]) == '0` | Y/Y/Y |
| R06 | sa_out_onehot0 | safety | switch_allocator | `$onehot0(xbar_sel[o])` | Y/Y/Y |
| R07 | sa_one_grant_per_input | safety | switch_allocator | `$onehot0(sa_grant[p])` | Y/Y/Y |
| R08 | sa_stage_match | safety | switch_allocator | `sa_grant[p][v] \|-> xbar_sel[sa_out_port[p][v]][p]`; `xbar_sel[o][p] \|-> \|(sa_grant[p] & {v : sa_out_port[p][v] == o})` (INTERFACE.md s7) | Y/Y/Y |
| R09 | sa_starve_bound | liveness | switch_allocator | `sa_req[p][v] \|-> ##[0:N_SA] sa_grant[p][v]`; formal `s_eventually`. Block level assumes request persistence; router level A17 proves it | Y/Y/Y |
| R10 | xbar_select | safety | crossbar | `xbar_sel[o][p] \|-> issue_flit[o] == xb_flit[p] && issue_vc[o] == xb_vc[p]`; `issue[o] == \|xbar_sel[o]` | Y/Y/Y |
| R11 | credit_in_range | safety | output_unit | `ocredit_count[o][v] <= BUFFER_DEPTH && ocredit_avail[o][v] == (ocredit_count[o][v] != 0)` | Y/Y/Y |
| R12 | no_issue_at_zero | safety | output_unit | `issue[o] \|-> ocredit_avail[o][issue_vc[o]]` (pre-edge credit, INTERFACE.md s5.4) | Y/Y/Y |
| R13 | credit_update | safety | output_unit | `ocredit_count[o][v] == $past(ocredit_count[o][v] + ret_v - send_v)` with s5.4 `ret_v`, `send_v` | Y/Y/Y |
| R14 | out_reg_load | safety | output_unit | `out_flit_valid[o] == $past(issue[o])`; `out_flit_valid[o] \|-> out_flit[o] == $past(issue_flit[o]) && out_flit_vc[o] == $past(issue_vc[o])` (s5.2: no repeated flit) | Y/Y/Y |
| R15 | sa_stage1_en_final | safety | switch_allocator | per `p`: `g_input[p].u_vc_arbiter.en == \|sa_grant[p]` (s7.2: stage-1 rotates on final grant only) | Y/Y/Y |

### 2.4 Front half, cross-checks by Arnav (16, plus A14 in s2.1)

`route_sva` on `route_unit`, `ip_sva` on `input_port`, `va_sva` on `vc_allocator`. Front-half internal names (`vc_state`, `held_port`, `head_flit`) are fixed when Revanth's RTL lands; rows name the contract, not the variable. Checker shadow state is fixed here so two implementations cannot diverge: `va_sva` keeps `own[o][w]` (owner `(p,v)` or NONE; set on `va_grant[p][v]` using `(va_out_port, va_out_vc)[p][v]`, cleared on the matching `va_release[p][v]`, reset NONE) and derives `alloc[p][v] = (own[.][.] == (p,v) for some entry)`; updated at the clock, built from s7 boundary ports only, no RTL hierarchy references.

| ID | Label | Grp | Block | Formula | Ver/Xcm/JG |
|---|---|---|---|---|---|
| A01 | route_xy_order | safety | route_unit | `out_port_onehot == xy_ref(dst_x, dst_y)` (s3 table, dimension order; deadlock freedom of XY rests on this) | Y/Y/Y |
| A02 | route_no_uturn | safety | route_unit | `legal_in(in_port, dst) && in_port != L \|-> !out_port_onehot[in_port]`; `legal_in` = mesh-legal arrival (s3). Antecedent-guarded in sim, no assume needed | Y/Y/Y |
| A03 | route_onehot | safety | route_unit | `$onehot(out_port_onehot)` for every input (algorithm-independent; reused for WF) | Y/Y/Y |
| A04 | route_productive | safety | route_unit | `out_port_onehot[L] == at_dest` and each non-L choice reduces Manhattan distance (`E` only if `dst_x > X_COORD`, etc.). Minimal routing: the single-router livelock-freedom argument; holds for WF | Y/Y/Y |
| A05 | held_route_stable | safety | input_port | `$past(vc_state) inside {WAIT_VC, ACTIVE} && vc_state != IDLE \|-> $stable(held_port)`; `$past(vc_state) == ACTIVE && vc_state == ACTIVE \|-> $stable(sa_out_vc)` (s3: never reroute BODY/TAIL) | Y/Y/Y |
| A06 | idle_exit_on_head | safety | input_port | `$past(vc_state) == IDLE && vc_state != IDLE \|-> $past(rd_valid && isH(head_flit))` | Y/Y/Y |
| A07 | route_capture | safety | input_port | `$past(vc_state) == ROUTING && vc_state == WAIT_VC \|-> held_port == $past(enc(out_port_onehot))` | Y/Y/Y |
| A08 | no_request_in_idle | safety | input_port | `vc_state == IDLE \|-> !sa_req[p][v] && !va_req[p][v]` | Y/Y/Y |
| A09 | fsm_legal | safety | input_port | IDLE→{IDLE,ROUTING}; ROUTING→{ROUTING,WAIT_VC}; WAIT_VC→{WAIT_VC,ACTIVE} only via `$past(va_grant)`; ACTIVE→{ACTIVE,IDLE}, IDLE only via `$past(sa_grant && isT(head_flit))` | Y/Y/Y |
| A10 | credit_return_once | protocol | input_port | `in_credit_valid[p] == $past(\|sa_grant[p])`; `in_credit_valid[p] \|-> in_credit_vc[p] == $past(onehot2idx(sa_grant[p]))` (s5.3, T1) | Y/Y/Y |
| A11 | ovc_no_double_grant | safety | vc_allocator | no two `va_grant[p][v]` in one cycle carry the same `(va_out_port[p][v], va_out_vc[p][v])` | Y/Y/Y |
| A12 | release_on_tail | safety | vc_allocator | `va_release[p][v] == (sa_grant[p][v] && isT(sa_flit[p][v]))`; `va_release[p][v] \|=> ovc_free[own_o][own_w]` with `(own_o, own_w)` from the checker's shadow owner table | Y/Y/Y |
| A13 | one_ovc_per_input_vc | safety | vc_allocator | `va_grant[p][v] \|-> !alloc[p][v]` (shadow: set on grant, cleared on release) | Y/Y/Y |
| A15 | va_grant_only_free | safety | vc_allocator | `va_grant[p][v] \|-> ovc_free[va_out_port[p][v]][va_out_vc[p][v]]` pre-edge (s7: no reassignment on the release edge). With A11 and A13 this is single ownership | Y/Y/Y |
| A16 | va_grant_implies_req | safety | vc_allocator | `va_grant[p][v] \|-> va_req[p][v] && va_out_vc[p][v] < NUM_VCS` | Y/Y/Y |
| A17 | sa_req_persistent | safety | input_port | `sa_req[p][v] && !sa_grant[p][v] \|=> sa_req[p][v]`. Holds because only the owner debits its output VC (A11, A15) and the FIFO cannot empty without a grant. Discharges R09's assumption at router level | Y/Y/Y |

A17 proof sketch (the claim R09's router-level soundness rests on). `sa_req[p][v] = (vc_state == ACTIVE) && !empty && ocredit_avail[held_port][held_vc]` (s7). Across an edge with no `sa_grant[p][v]`, each conjunct is preserved: ACTIVE exits only through a final grant dequeuing TAIL/HEAD_TAIL (A09), so the state holds; the FIFO dequeues only on that same grant (s6: in the router `rd_ready = sa_grant[p][v]`), so `count` cannot fall and `!empty` holds; `held_port`/`held_vc` are stable while ACTIVE (A05); and the held output VC's counter debits only on `issue` for its owner (R13, s5.4 `send_v`) while ownership is unique (A11 + A13 + A15) and held by this `(p,v)` — no grant means no debit, returns only increment, so `ocredit_avail` holds. In JasperGold prove A17 with A05, A09, A11, A13, A15 and R13 as assumptions (assume-guarantee: each is a block-level safety proof).

### 2.5 System and liveness, `router_sva` bound to `router_top` (9)

| ID | Label | Grp | Formula | Ver/Xcm/JG | Owner |
|---|---|---|---|---|---|
| V07 | reset_quiescence | safety | no `disable iff`: `$rose(rst_n) \|-> !\|out_flit_valid && !\|in_credit_valid && all vc_state == IDLE && all FIFOs empty && all ocredit_count == BUFFER_DEPTH` (s8) | Y/Y/Y | Aashish |
| V08 | flit_conserve | data | per input `p`: `acc[p] - deq[p] == Σ_v count[p][v]`; per output `o`: `iss[o] - sent[o] == out_flit_valid[o]` (checker counters mod `2^(CNT_W+1)`). Catches drop and duplication | Y/Y/Y | Aashish |
| V09 | packet_integrity | data | Symbolic tracked flit (free stable input port, `pkt_id`, `flit_idx`): it leaves exactly once, unmodified, on `xy_ref(dst)`; tracked pair `(j, j+1)` never leaves out of order. Sim: re-armed on completion | Y/Y/Y | Aashish |
| V10 | drain_empty | liveness | `inj_off \|-> ##[0:W_DRAIN] (all FIFOs empty && !\|out_flit_valid && all ocredit_count == BUFFER_DEPTH)`; formal `s_eventually` (E06, E07) | Y/Y/Y | Aashish |
| V11 | va_bound_when_free | liveness | `va_req[p][v] && \|ovc_free[va_out_port[p][v]] \|-> ##[0:N_VA] va_grant[p][v]` while a free VC persists | Y/Y/Y | Aashish |
| V12 | head_to_vc_eventual | liveness | `vc_state == IDLE && rd_valid && isH(head_flit) \|-> ##[0:N_HV] va_grant[p][v]` under E05-E06 (covers shared-route-unit wait and busy-VC wait) | Y/Y/Y | Aashish |
| V13 | credit_conservation | data | per `(o,w)`: `ocredit_count + (out_flit_valid[o] && out_flit_vc[o]==w) + rx_occ[o][w] + rx_ret_pending[o][w] == BUFFER_DEPTH` (s5.4) against the TB receiver (sim) or the abstract receiver in `formal/env_rx.sv`. Primary induction lemma for JG | Y/Y/Y | Aashish |
| V14 | global_progress | liveness | `\|fifo_nonempty \|-> ##[0:W_PROG] (\|sa_grant)` under E05-E06: the router never deadlocks internally | Y/Y/Y | Aashish |
| V15 | pkt_completion | liveness | `sa_grant[p][v] && hd(sa_flit[p][v]).ftype == HEAD \|-> ##[0:N_PKT] (sa_grant[p][v] && isT(sa_flit[p][v]))` under E05-E06 | Y/Y/Y | Aashish |

Counts: P/V 17, S 9, R 15, A 17 = **58**. By group: protocol 12 (2 env), safety 35, data 4, liveness 7. The `data` group (V08, V09, V13, V17) is split from safety because the detection matrix needs data integrity as its own bug class; conservation and symbolic-tracking checks behave nothing like structural one-hot checks under mutation. s2.6 maps all 58 onto the seven mutant classes; s2.7 names the Phase 2 floor.

Livelock: impossible in one router with minimal routing; A04 (productive hops) plus V15 (bounded completion) is the argument. Mesh livelock under WF is a Phase 3 claim, not this plan.

### 2.6 Mutant classes and property coverage

`docs/MUTANTS.md` draws the 37 paper mutants from these seven classes. The classes are design-space categories and are fixed before the freeze; individual mutants stay unwritten until after it (s9). Covering properties are the expected killers at any observation point; the matrix records the actual ones.

| Class | Faults | Covering properties | Margin |
|---|---|---|---|
| M1 arbitration | pointer no-advance / no-wrap / stuck, `en` ignored, grant outside `req`, stage-1 rotation on a stage-2 loss | R01-R04, R09, R15 | wide |
| M2 credit / flow control | counter update faults, double debit, debit on acceptance, lost or duplicated return, send at zero | P06, S02, S05, A10, R11-R13, V13 | wide |
| M3 route compute | wrong dimension order, inverted compare, wrong port at coordinate edges 0/7, non-minimal hop | A01-A04, S06 (two observation points) | wide |
| M4 VC state / allocation | illegal FSM transition, early or missed release, double allocation, grant without request | A05-A09, A11-A13, A15, A16, V11, V12 | wide |
| M5 datapath | flit corruption, mux select fault, FIFO pointer stuck, dropped or duplicated flit, output register repeat | V08, V09, V16, V17, R10, R14 | wide |
| M6 link protocol / framing | VC out of range, BODY without HEAD, HEAD into an open packet, `pkt_id`/`flit_idx` discontinuity, X on valids | S01, S03, S04, S07-S09, P01, P02 | wide |
| M7 reset / init | missing reset term, wrong reset value, state surviving reset | V07, R03 (`ptr_q`), A09 (return to IDLE) | thin: V07 is the only router-level reset check. Cap M7 at 4 mutants in MUTANTS.md, or extend V07 into per-block reset checks before freeze |

### 2.7 The Phase 2 floor (40 of 58)

The "40 passing" of the exit criterion is a named set, so schedule pressure cuts from a list instead of renegotiating:

Floor (40): all of s2.1 and s2.2 (18); R01-R09, R15 (10); A01-A07, A09 (8); V07, V08, V13, V14 (4).

Droppable under pressure (18): A08, A10-A13, A15-A17, R10-R14, V09-V12, V15.

Split rule: a property is droppable only if every mutant class it covers keeps at least one floor property at a different observation point, so dropping costs matrix density, never a class. V14 is in the floor because internal deadlock freedom is a headline claim of the paper. A dropped row stays planned and reports as "unwritten" in the matrix; nothing in this file changes.

## 3. Changes v2 → v3

| ID | v2 | v3 | Reason |
|---|---|---|---|
| V08 | no_flit_lost (scoreboard) | flit_conserve | scoreboard checks are not SVA and cannot run in JG |
| V09 | no_reorder_per_vc (scoreboard) | packet_integrity (symbolic) | same; order within a packet is covered by the tracked pair |
| V10 | sa_starve_bound | drain_empty | duplicate of R09 |
| V12 | tail_eventual | head_to_vc_eventual | old V12 duplicated V15; ROUTING and busy-VC waits had no liveness check |
| V13 | credit_return_bound | credit_conservation | return timing is exact in A10 + P06; s5.4 invariant had no property |
| V16, V17 | — | fifo_fwft_stable, fifo_data_integrity | s6 asks for FWFT checks; V17 closes the pointer-stuck survivors |
| S02 | `flit_valid -> ocredit_avail` | link shadow credit | v2 form fails on correct RTL (s5.2, s9, s10) |
| S05 | prose | `lc < BUFFER_DEPTH` | made checkable from the link alone |
| S06 | credit_bound | dest_correct | duplicate of R11; independent routing check from the link |
| S08 | tail_closes | head_needs_closed + `flit_idx == 0` | old S08 restated S07 |
| S09 | — | pkt_continuity | s2 requires a VC-continuity checker on every link |
| R04 | `##[0:N-1]` cycles | bounded overtaking count | inductive safety form; cycles were the wrong unit (en is not always high) |
| R13 | inc_only_on_credit | credit_update (exact s5.4) | absorbs old R14 |
| R14 | simultaneous_send_ret | out_reg_load | special case of R13; s5.2 output-register rule had no check |
| R15 | — | sa_stage1_en_final | s7.2 caller rule; the stage-2-loss mutant class |
| A01 | "no Y→X turn" | s3 table | s3: N/S→E/W is legal in single-router tests |
| A02 | unconditional no-U-turn | guarded by `legal_in` | s3 |
| A04 | local_on_match | route_productive | implied by A01 for XY; productive-hop form is distinct and reused for WF |
| A07 | head_follows_route | route_capture | localises the capture; end-to-end route is S06 |
| A08 | no_body_in_idle | no_request_in_idle | checkable at the s7 boundary |
| A10 | `credit_valid` | `in_credit_valid[p]` | s4 router names |
| A11 | ovc_single_owner (prose) | no double grant in one cycle | with A13, A15 gives single ownership from ports only |
| A14 | vc_locked_until_tail | fifo_count_hold | restated A11 + A12; kills a FIFO survivor |
| A15 | release_bound | va_grant_only_free | same s7 rule, stated on ports |
| A16, A17 | — | va_grant_implies_req, sa_req_persistent | VA contract had no grant/request check; A17 makes R09 compositional |

v3 final (28 Oct): `data` group split from safety (V08, V09, V13, V17); s2.6 class map and s2.7 floor added; A17 proof sketch and the s2.4 shadow-state definition added; `link_sva` ENV bind parameter specified.

## 4. Not in this plan, and why

| Candidate | Decision |
|---|---|
| Scoreboard no-loss / order | Scoreboard is the constrained-random technique in the matrix; counting it as SVA double-counts |
| `sa_req` exact definition (`ACTIVE && !empty && ocredit_avail`) | Every violating mutant also fires R12 or A08; add only if a matrix survivor needs it (post-freeze addition, reported separately) |
| Mesh deadlock / livelock (Verbeek-Schmaltz conditions) | Phase 3, VLSID paper |
| Credit conservation on the input side | Equivalent to P06 + A10 + V08 |
| X-propagation proofs | S01 in simulation; Jasper X-prop app optional, not counted |

## 5. Liveness and fairness bounds

Constants live in `tb/sva/sva_params.svh`, included inside each checker that uses a bound (needs `+incdir+tb/sva` in the Makefile; the file has no include guard on purpose — defines are compilation-unit global, so a guard would empty the second inclusion). Each constant carries its status: ANALYTIC, MEASURED, ENV (testbench knob, assumed in formal) or PLAN.

| Constant | Value | Status | Used by |
|---|---|---|---|
| `N_ARB(N)` | `N-1` grants to others | measured tight (`tb_rr_arbiter`, N = 1..8); inductive proof target | R04 |
| `N_SA` | `(NUM_VCS-1)*NUM_PORTS + (NUM_PORTS-1)` = `NUM_VCS*NUM_PORTS-1` cycles | analytic upper bound (stage 1 commits on loss; each presentation loses at most `NUM_PORTS-1` times); measured 4/9/13/14 at NUM_VCS 1-4, tight only at NUM_VCS <= 2 | R09 |
| `N_VA` | `NUM_PORTS*NUM_VCS - 1` | PLAN (one grant per cycle over at most `NUM_PORTS*NUM_VCS` requesters, s7.2); pin at the VA design review (s9.4) | V11 |
| `L_MAX`, `G_MAX`, `D_MAX` | 8, 4, 8 initial | ENV (E05, E06); must equal the tb/env generator and receiver settings, CI fails on divergence | V10-V15 |
| `D_RET` | `D_MAX + 2` | derived: s5.3 hardware return path is 2 cycles (dequeue at Ek, `credit_valid` in C(k+1), counter usable C(k+2)) on top of the ENV dequeue delay | all credit waits |
| `N_PKT` | `L_MAX*(N_SA + 1 + G_MAX) + max(L_MAX - BUFFER_DEPTH, 0)*D_RET` | PLAN upper bound (per-flit SA win + issue + gap; every flit past `BUFFER_DEPTH` can wait a full return once the downstream buffer fills). 152 at defaults | V15 |
| `N_HV` | `(NUM_VCS-1) + 1 + N_VA` | PLAN: shared-route-unit wait (s3) + ROUTING cycle (s7.1) + VA wait. 11 at defaults | V12 |
| `W_PROG` | `D_RET + G_MAX + N_SA` | PLAN: all requesters credit-blocked, one return, next flit, one SA win. 23 at defaults | V14 |
| `W_DRAIN` | `NUM_PORTS*NUM_VCS*BUFFER_DEPTH*(N_SA+1) + L_MAX*G_MAX + D_RET` | PLAN, loose: one SA win per buffered flit; open packets finish arriving. 442 at defaults | V10 |

Bound values may change after freeze only by derivation or by measurement on unmutated RTL, recorded in `docs/RESULTS.md`; never to make a property pass on mutated RTL. Property text does not change. There is deliberately no shared fallback bound: one loose `N_ANY` would let a property's meaning drift whenever another property's worst case moved, and a bound nobody derived proves nothing in the matrix. The single N = 48 of v1/v2 is retired for the same reason.

## 6. Formal environment (`formal/`, not counted)

| ID | Assumption | Discharged by |
|---|---|---|
| E01 | Router input links obey S02-S05, S07-S09 (`link_sva` bound as assume on inputs) | TB driver in simulation |
| E02 | `sa_req[p][v] \|-> sa_out_port[p][v] < NUM_PORTS` (block-level SA; out-of-range route blocks an input, `tb_switch_allocator` phase 7) | input_port at router level |
| E03 | `legal_in(in_port, dst)` for A02 only | mesh traffic profile |
| E04 | Block-level request persistence for R09 | A17 at router level |
| E05 | An open input packet's next flit arrives within `G_MAX` cycles of available credit | TB generator profile |
| E06 | `formal/env_rx.sv`: abstract downstream receiver per output, depth `BUFFER_DEPTH`, nondeterministic consumption with return within `D_MAX` | TB receiver in simulation |
| E07 | `inj_off` is sticky; no new HEAD after it rises (V10) | TB drain phase |
| E08 | Symbolic trackers stable: `trk` (V17), tracked port/id/index (V09) | sim re-arm logic |

Engine plan: block-level proofs first (route_unit, rr_arbiter, input_fifo, switch_allocator, vc_allocator), then `router_top`. Proven block properties become assumptions at block boundaries for `router_top` (assume-guarantee). Helper lemmas (prefix `h_`, not counted): FIFO `count == (wr_ptr - rd_ptr) mod DEPTH` unless full, V13 and V08 as induction strengtheners, `alloc[p][v] == (vc_state == ACTIVE)`. Control properties run at `FLIT_WIDTH = 32`; V09/V17 use the symbolic tracker, so payload width does not grow the state space.

Scalability grid (paper): NUM_VCS {2, 4} × BUFFER_DEPTH {2, 4, 8}, two abstractions (full `router_top`; FIFOs replaced by count-only abstract FIFOs + tracker). Grid properties: V13 (inductive safety), A15 (ownership), V09 (data), R09 (liveness). Report per point: proven / bounded depth reached, wall time, peak memory, engine.

## 7. Covers (not counted)

1. `c_<id>` antecedent cover for every implication (rule 4).
2. Scenario covers, one each: all 20 non-self port pairs carry a HEAD; HEAD_TAIL end to end; registered `out_flit_valid` with remaining credit 0 (s5.5 C2); send and return on the same VC in one cycle (s5.5 C6); stage-2 loss with stage-1 pointer hold; output VC released and reacquired in the next cycle; all VCs of one output busy with a waiting HEAD; five inputs requesting one output; FIFO full and empty on every VC; reset mid-packet.
3. Jasper reports cover reachability (vacuity); Xcelium reports hit counts merged with covergroups in `make cov`.

## 8. Checker quality beyond mutants

Report two completeness measures side by side, per block: mutant kill ratio from the 37-mutant campaign, and Jasper COV checker coverage (proof-core / COI) of the same property set. Agreement supports the matrix; disagreement is a finding. The COV app's checker coverage and its merge with Xcelium coverage in vManager are documented by Cadence; confirm both on the lab installation in January.

## 9. Freeze protocol

Preconditions for the `sva-plan-freeze` tag:
1. `spec-v1` tagged, so every name in s2 is final for implemented blocks; front-half internal names are bound in the checker port list, not here.
2. All four owners approve this file in one PR (Sachin is the CODEOWNERS reviewer for `tb/sva/`).
3. s10 cleanup merged (no assertion outside bind checkers).
4. `N_VA` derived (s5).
5. The s2.6 M7 margin resolved: either MUTANTS.md caps the reset class at 4 mutants or V07 is extended per block.

After the tag:
- Property intent and formula are fixed. A change is allowed only to fix a failure on spec-conformant RTL, logged in s11 with the failing seed or counterexample, and never motivated by a surviving mutant.
- Properties added after the tag are reported in a separate "post-freeze" row of the matrix and do not count toward the 40.
- Paper mutants are written after the tag by a person who did not write the properties most likely to kill them, from the class list in `docs/MUTANTS.md`.
- Development mutants already used before the freeze (FIFO 9, `rr_arbiter` 6, `switch_allocator` 7) are excluded from the 37 or listed as "seen pre-freeze"; A14, V17 and R03 were chosen with knowledge of three of them.

Target date: 24 Jan 2027 (VENUES.md), before campaign run 1 (15 Feb).

## 10. Cleanup required before freeze

| File | Issue | Action |
|---|---|---|
| `rtl/front/input_fifo.sv` | six inline properties under `ifndef SYNTHESIS` (`no_overflow` … `count_holds_correctly`) | delete; covered by P01-P05, A14. Inline asserts would kill FIFO mutants outside the measured set |
| `rtl/front/input_fifo.sv` | `initial` DEPTH check in RTL | generate-time `$error` |
| `tb/tests/tb_fifo.sv` | three unnamed concurrent assertions on `dut.do_write` / `dut.do_read` | delete |
| `tb/sva/fifo_sva.sv` | ports lack `wr_data`, `rd_data`, `WIDTH` | add for V16, V17 |

## 11. Post-freeze change log

| Date | ID | Change | Evidence (seed / cex) | Approved by |
|---|---|---|---|---|
