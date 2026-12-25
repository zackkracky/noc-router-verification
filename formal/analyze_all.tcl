# analyze_all.tcl: Verific analyze of all RTL + elaborate router_top, no proofs (Q-009)
# usage (lab): jg -batch formal/analyze_all.tcl   (from repo root)
clear -all
analyze -sv12 \
  rtl/pkg/noc_pkg.sv \
  rtl/back/rr_arbiter.sv \
  rtl/front/input_fifo.sv \
  rtl/front/route_unit.sv \
  rtl/front/input_port.sv \
  rtl/front/vc_allocator.sv \
  rtl/back/switch_allocator.sv \
  rtl/back/crossbar.sv \
  rtl/back/output_unit.sv \
  rtl/back/router_top.sv                 ;# same RTL order as tb/tests/tb_router_top.f
elaborate -top router_top
puts "ANALYZE_ALL OK (10 files, router_top elaborated)"
exit
