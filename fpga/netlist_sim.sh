#!/bin/bash
# netlist_sim.sh: run tb_router_top, seeds 1-3, on the post-route Vivado netlist of every router configuration
# usage: fpga/netlist_sim.sh WORK CELLS   (WORK as given to pnr.py --work, CELLS = <yosys>/share/yosys/xilinx/cells_sim.v)
# BREAK=1 inverts one LUT6 first: every configuration must then fail
set -u
cd "$(dirname "$0")/.."
export cells=$2 BREAK=${BREAK:-0}
one() {
  net=$1; cfg=$(basename "$(dirname "$(dirname "$net")")"); v=${cfg#*_v}; v=${v%_d*}; d=${cfg#*_d}
  o=fpga/build/netlist_sim/$cfg; rm -rf "$o"; mkdir -p "$o"
  sed -e 's/^module router_top$/module router_net/' -e '/^`ifndef GLBL/,$d' "$net" > "$o/net.v" # rename, drop glbl
  if [ "$BREAK" = 1 ]; then sed -i -E "0,/INIT\(64'h/s//INIT(~64'h/" "$o/net.v"; fi
  if ! verilator --binary --timing --assert --timescale 1ns/1ps -O1 -j 2 -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN \
      -Werror-PINMISSING -Werror-PINCONNECTEMPTY --top-module tb_router_top -GNUM_VCS="$v" -GBUFFER_DEPTH="$d" \
      --Mdir "$o/obj" -o sim "$cells" "$o/net.v" rtl/pkg/noc_pkg.sv fpga/netlist_wrap.sv tb/env/scoreboard.sv \
      tb/tests/tb_router_top.sv > "$o/build.log" 2>&1; then echo "$cfg BUILD FAILED, see $o/build.log"; return 1; fi
  rc=0
  for s in 1 2 3; do
    timeout 120 "$o/obj/sim" "+seed=$s" "+verilator+seed+$s" +verilator+rand+reset+2 > "$o/s$s.log" 2>&1
    if grep -qx 'TEST PASSED' "$o/s$s.log"; then echo "$cfg seed=$s PASS"; else echo "$cfg seed=$s FAIL"; rc=1; fi
  done
  return $rc
}
export -f one
ls "$1"/router_v*_d*/Default/netlist.v | xargs -P 4 -I{} bash -c 'one {}'
