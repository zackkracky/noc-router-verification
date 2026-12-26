# FPGA synthesis of `router_top`

LUT, FF and BRAM counts for 9 configurations, from a scripted Yosys flow. No board, no place-and-route, no Fmax.

| | |
|---|---|
| Tool | Yosys 0.71+140 (git sha1 0aea618d4) with the `slang` plugin, from OSS CAD Suite |
| Target | Xilinx 7-series cells (`synth_xilinx -family xc7`), the fabric of the Zynq-7020 (xc7z020clg484-1) |
| Fixed parameters | `FLIT_WIDTH=64`, `X_COORD=3`, `Y_COORD=3`, `ROUTE_ALGO="XY"` |
| RTL | commit `95215e5`, unmodified |

## Run

With `yosys` on `PATH`, from the repo root:

```bash
python3 fpga/sweep.py
```

This writes `fpga/results.csv` and prints the table below. Logs, JSON reports and netlists go to `fpga/build/` (not tracked). A run that fails shows as `FAILED` in every result column and the script exits non-zero. `--vcs`, `--depth`, `--x`, `--y` and `--jobs` change the sweep; `--csv` writes somewhere else.

## Results

| NUM_VCS | BUFFER_DEPTH | LUT | of which logic | of which LUTRAM | FF | BRAM36 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 2 | 3643 | 3203 | 440 | 595 | 0 |
| 2 | 4 | 3803 | 3363 | 440 | 645 | 0 |
| 2 | 8 | 3391 | 2951 | 440 | 695 | 0 |
| 3 | 2 | 5716 | 5056 | 660 | 760 | 0 |
| 3 | 4 | 5156 | 4496 | 660 | 835 | 0 |
| 3 | 8 | 5235 | 4575 | 660 | 910 | 0 |
| 4 | 2 | 7663 | 6783 | 880 | 905 | 0 |
| 4 | 4 | 7907 | 7027 | 880 | 1005 | 0 |
| 4 | 8 | 7983 | 7103 | 880 | 1105 | 0 |

LUT is LUT1-LUT6 and inverter cells plus 4 LUTs per `RAM32M`. LUT pairs that could share one LUT6 site are not merged, so a packed design may use fewer.

What the numbers show:

- `NUM_VCS` sets the cost. Going from 2 to 4 VCs roughly doubles the LUTs at every depth (2.08x to 2.35x).
- `BUFFER_DEPTH` barely matters. The FIFOs map to LUTRAM, and a `RAM32M` is 32 words deep, so depths 2, 4 and 8 use the same LUTRAM. This is also why BRAM is 0.
- LUT count is not monotonic in depth (2 VCs: 3643, 3803, 3391). Logic mapping is heuristic, so small differences between depths are not a trend.

## Router position changes the area

The RTL default is `X_COORD=0, Y_COORD=0`, a mesh corner. XY routing there never selects W or S, so synthesis removes both output ports. At 2 VCs and depth 4 the corner router is 2616 LUT and 455 FF, against 3803 LUT and 645 FF at (3,3). The table uses (3,3) because all five ports stay in use. To reproduce the corner: `python3 fpga/sweep.py --vcs 2 --depth 4 --x 0 --y 0 --csv /tmp/corner.csv`.

## Checks

- FF counts match a formula derived from the RTL registers in all 9 configurations: the declared registers plus `5 * NUM_VCS * log2(BUFFER_DEPTH)`. The extra bits are a second copy of each FIFO read pointer, which Yosys merges into the LUTRAM read port.
- `tb_router_top` passes on the synthesised netlist of all 9 configurations, seeds 1-3 (Verilator 5.032, Yosys `cells_sim.v` models). With one LUT inverted in the netlist it fails. This was a one-off run and is not scripted here.
- `yosys check -assert` runs in every configuration, so loops, multiple drivers and undriven nets stop the flow.

## Limits

- Synthesis only. There is no placement or routing, so there is no Fmax and no critical path. Those need Vivado.
- Vivado will give different LUT counts, because its optimisation and LUT packing differ.
- Out-of-context: no I/O pads or clock buffer. The default configuration has 682 port bits, more than the package has pins.
- `yosys.log` has one `ABC: Error` line from an optional optimisation step (`&mfs`) that ABC skips on this design. ABC's equivalence check of the mapped result passes straight after it.
