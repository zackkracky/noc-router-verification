# FPGA flow: known issues and corrections

Mistakes made while producing the FPGA numbers, and what is still not verified. RTL defects belong in [`docs/BUG_LOG.md`](../docs/BUG_LOG.md); none was found by this work.

## Mistakes found and fixed

| id | what was wrong | effect | fix |
|---|---|---|---|
| F-01 | First synthesis used the default coordinates (0,0), a mesh corner | XY routing never uses W or S there, so two output ports were removed: 2616 LUT instead of 3803 (Yosys) | all runs use interior coordinates |
| F-02 | The first Vivado sweep stopped as soon as an easy clock target was met | Vivado stops optimising then, so Fmax read too low: 76.0 MHz against 81.2 MHz with an 8 ns target, same RTL | one rule for every configuration: target = 85% of the synthesis estimate |
| F-03 | That sweep kept the best of 1 to 3 attempts, and the number of attempts differed between configurations | biased high, and not comparable | 10 fixed directives each; median, min and max |
| F-04 | All configurations were synthesised at 8 ns, far out of reach for 4 VCs | may have inflated the 4-VC LUT counts | synthesis is repeated at the place-and-route target |
| F-05 | Hold and pulse-width slack were not checked by the script | a run that fails hold could have been reported; the 20 earlier attempts were checked afterwards and all met hold | such a run is now FAILED |
| F-06 | Vivado hides a warning after 100 repeats, and the list was called harmless without seeing all of it | unseen warnings | limit raised to 100000 for the two messages that hit it |
| F-07 | The first version of the 10-run script dropped its source list between two synthesis passes | both pilot runs FAILED, no numbers affected | sources are read in each pass |
| F-08 | Resuming a sweep deleted the reports of finished runs | reports lost, CSV rows kept; found before any sweep | only unfinished runs are cleared |
| F-09 | Synthesis used 6 threads; its helper processes ran out of memory on the mesh, crashed, and Vivado carried on with one | synthesis could depend on free memory; found in the pilot, its 2 router runs (80.1 and 79.8 MHz) were discarded and redone | synthesis always uses one thread; every crash dump predates the recorded runs |
| F-10 | An early comparison, one router run against the best of three mesh runs, put the mesh about 3% slower | too optimistic | 10 runs each: the medians differ by 6.6% |

## Corrections to the Yosys text merged in #61

| id | claim | correction |
|---|---|---|
| C-01 | "Going from 2 to 4 VCs roughly doubles the LUTs" | true of the Yosys counts only. In Vivado it is 2.7x to 2.8x (median LUT, same depth) |
| C-02 | "a packed design may use fewer" LUTs than Yosys reports | only at 2 VCs (9% to 19% fewer) and at 3 VCs, depth 2 (11% fewer). At 3 VCs, depth 4 and 8 the two agree within 1%, and at 4 VCs Vivado uses 6% to 8% more |
| C-03 | the netlist simulation was a one-off and not in the repo | `netlist_sim.sh` runs it on the Vivado netlists |
| C-04 | 2 to 4 VCs costs "2.08x to 2.35x" in Yosys LUTs (also in #69) | from single runs. Over 6 router positions it is 1.97x to 2.49x, and at 2 VCs, depth 4 the count alone moves by 21% |

## Open limits

| id | limit | direction |
|---|---|---|
| L-01 | Nothing has run on a board. Every Fmax is a static timing estimate | unknown |
| L-02 | Vivado has no placement seed. The 10 runs use different directives, so they are 10 strategies, not random samples, and the spread is not a confidence interval | unknown |
| L-03 | The single-router runs are out of context: 681 ports have no timing and the clock has no jitter | optimistic by about 7% against the 3x3 mesh; use the mesh row |
| L-04 | The mesh is a 3x3 piece of an 8x8 mesh. It already fills 53% of the LUTs. At about 2980 LUTs per router a 4x4 mesh would need about 90%, and an 8x8 mesh does not fit this part | optimistic; not measured |
| L-05 | The mesh clock assumes 0.1 ns of oscillator jitter. Pin choices are legal for the part but not taken from a board file | small |
| L-06 | The 85% target is a rule, not an optimum. Targets came out at 80% to 91% of the period reached, tightest at 4 VCs, so configurations were not pushed equally hard | unknown, likely small |
| L-07 | Timing is for the slow corner of speed grade -1, the slowest | pessimistic for a typical chip |
| L-08 | The mesh RTL is simulated, its netlist is not. Router netlists are simulated without delays | not verified |
| L-09 | Mesh runs cover 2 VCs, depth 4 only | not measured elsewhere |
| L-10 | Mesh test packets have at most 4 flits and fixed source addresses, so some flit bits never change and Vivado removes their storage (3768 LUTRAM instead of 3960). The mesh LUT total also includes the 21 traffic endpoints | mesh area is not 9 times a router |
