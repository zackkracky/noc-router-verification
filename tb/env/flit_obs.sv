// flit_obs: one flit seen on a router output, sink_c -> scoreboard.
class flit_obs #(parameter int unsigned FLIT_WIDTH = 64);
  /* verilator lint_off UNUSEDSIGNAL */                 //read by random_case.sv; lint misses class reads
  int unsigned           cycle;
  noc_pkg::port_e        port;
  int unsigned           vc;
  logic [FLIT_WIDTH-1:0] flit;
  /* verilator lint_on UNUSEDSIGNAL */

  function new(input int unsigned c, input noc_pkg::port_e p, input int unsigned v,
               input logic [FLIT_WIDTH-1:0] f);
    cycle = c; port = p; vc = v; flit = f;
  endfunction
endclass
