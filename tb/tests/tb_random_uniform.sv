// tb_random_uniform: env.run(200, UNIFORM, seed) through router_top; see random_case.sv.
`default_nettype none
module tb_random_uniform;
  random_case #(.PATTERN (UNIFORM)) u_case ();
endmodule
`default_nettype wire
