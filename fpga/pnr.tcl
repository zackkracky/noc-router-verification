# pnr.tcl: Vivado synthesis, then one place-and-route per placement directive
# args: DESIGN ROOT OUTDIR NUM_VCS BUFFER_DEPTH DIRECTIVE...
#   router: router_top at (3,3), out of context   mesh3: mesh_fpga_top, real clock and pins
lassign $argv design root out vcs depth
set directives [lrange $argv 5 end]
if {$design ni {router mesh3} || [llength $directives] == 0} { puts "ERROR: bad arguments: $argv"; exit 1 }
set part xc7z020clg484-1
if {[llength [get_parts -quiet $part]] != 1} { puts "ERROR: part $part is not installed"; exit 1 }
foreach id {{Synth 8-7129} {Route 35-198}} { set_msg_config -id $id -limit 100000 } ;# do not hide repeats

proc read_sources {} {
  global root design
  foreach f {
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
  } { read_verilog -sv $root/$f }
  if {$design eq "mesh3"} {
    foreach f {mesh_endpoint mesh_core mesh_fpga_top} { read_verilog -sv $root/fpga/$f.sv }
  }
}

proc worst {} { ;# worst register-to-register setup path
  set regs [all_registers]
  set p [get_timing_paths -from $regs -to $regs -setup -max_paths 1]
  if {[llength $p] != 1} { error "no register-to-register path" }
  return $p
}

proc synth {period} {
  global design part out vcs depth
  close_project -quiet ;# also drops the sources, so read them again
  read_sources
  set_param general.maxThreads 1 ;# more starts helper processes, which crashed when RAM ran out
  set f [open $out/clock.xdc w]
  if {$design eq "router"} {
    puts $f "create_clock -name clk -period $period \[get_ports clk\]"
    puts $f "set_property HD.CLK_SRC BUFGCTRL_X0Y0 \[get_ports clk\]"   ;# assumed buffer site, for realistic skew
  } else {
    puts $f "create_clock -name clk100 -period 10.000 \[get_ports clk100\]" ;# Vivado derives the mesh clock from the MMCM
    puts $f "set_input_jitter clk100 0.100"                              ;# assumed oscillator jitter
    puts $f "set_property PACKAGE_PIN Y9 \[get_ports clk100\]"           ;# clock-capable pin
    puts $f "set_property IOSTANDARD LVCMOS33 \[get_ports\]"
    puts $f "set_false_path -from \[get_ports rst_btn\]"                 ;# synchronised
    puts $f "set_false_path -to \[get_ports led*\]"
  }
  close $f
  if {$design eq "router"} {
    read_xdc -mode out_of_context $out/clock.xdc
    synth_design -top router_top -part $part -mode out_of_context \
      -generic NUM_VCS=$vcs -generic BUFFER_DEPTH=$depth -generic X_COORD=3 -generic Y_COORD=3
  } else {
    read_xdc $out/clock.xdc
    synth_design -top mesh_fpga_top -part $part \
      -generic NUM_VCS=$vcs -generic BUFFER_DEPTH=$depth -generic CLK_DIV8=[expr {round($period * 8)}]
  }
}

# target rule, fixed before any run: 85% of the synthesis estimate at 8 ns, in steps of 1/8 ns.
# Slightly out of reach on purpose: Vivado stops optimising once timing is met.
synth 8.000
set estimate [expr {8.0 - [get_property SLACK [worst]]}]
set period [format %.3f [expr {round($estimate * 0.85 * 8) / 8.0}]]
puts "RUN_INFO vivado [version -short] estimate $estimate target $period"
synth $period
write_checkpoint -force $out/synth.dcp
close_design

proc implement {d} {
  global out design
  open_checkpoint $out/synth.dcp
  set_param general.maxThreads 6
  opt_design
  place_design -directive $d
  phys_opt_design
  route_design
  set t $out/$d
  file mkdir $t
  report_utilization -file $t/util.rpt
  report_utilization -hierarchical -hierarchical_depth 4 -file $t/util_hier.rpt
  report_timing_summary -file $t/timing.rpt
  report_route_status -file $t/route.rpt
  set regs [all_registers]
  report_timing -from $regs -to $regs -setup -max_paths 5 -file $t/critical.rpt
  if {$design eq "router" && $d eq "Default"} { write_verilog -mode funcsim -force $t/netlist.v }
  set p [worst]
  set f [open $t/path.txt w]
  puts $f "PERIOD [get_property PERIOD [get_property ENDPOINT_CLOCK $p]]"
  puts $f "CRITICAL_WARNINGS [get_msg_config -severity {CRITICAL WARNING} -count]"
  foreach k {SLACK LOGIC_LEVELS DATAPATH_LOGIC_DELAY DATAPATH_NET_DELAY STARTPOINT_PIN ENDPOINT_PIN} {
    puts $f "$k [get_property $k $p]"
  }
  close $f
}

foreach d $directives {
  if {[catch {implement $d} msg]} { puts "RUN_FAIL $d [string map {\n { }} $msg]" } else { puts "RUN_DONE $d" }
  close_design -quiet
}
