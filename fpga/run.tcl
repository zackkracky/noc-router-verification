# run.tcl: Yosys synthesis of router_top for xc7 (Zynq-7020 family), one configuration
# usage, from the repo root: yosys -m slang -c fpga/run.tcl -- NUM_VCS BUFFER_DEPTH X_COORD Y_COORD OUTDIR
yosys -import

if {[llength $argv] != 5} { error "expected: NUM_VCS BUFFER_DEPTH X_COORD Y_COORD OUTDIR" }
lassign $argv vcs depth x y out

set srcs {
  rtl/pkg/noc_pkg.sv
  rtl/back/rr_arbiter.sv
  rtl/front/input_fifo.sv
  rtl/front/route_unit.sv
  rtl/front/input_port.sv
  rtl/front/vc_allocator.sv
  rtl/back/switch_allocator.sv
  rtl/back/crossbar.sv
  rtl/back/output_unit.sv
  rtl/back/router_top.sv
}

# SYNTHESIS drops the simulation-only assertions in input_fifo
yosys read_slang --top router_top -D SYNTHESIS \
  -G NUM_VCS=$vcs -G BUFFER_DEPTH=$depth -G X_COORD=$x -G Y_COORD=$y {*}$srcs

# no pads or clock buffer: ports are not mapped to pins (out of context)
yosys synth_xilinx -family xc7 -top router_top -flatten -noiopad -noclkbuf
yosys check -assert                       ;# stop on loops, multiple drivers, undriven nets
yosys tee -q -o $out/stat.json stat -json
yosys write_verilog -noattr $out/netlist.v
