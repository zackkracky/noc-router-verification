// tb_random_uniform: env.run(300, UNIFORM, seed) through router_top; see random_case.sv.
// 300 > 256 pkt_ids, so the generator must wait for and reuse released IDs.
`default_nettype none
module tb_random_uniform;
  random_case #(.PATTERN (UNIFORM), .N_PKTS (300)) u_case ();
endmodule
`default_nettype wire
