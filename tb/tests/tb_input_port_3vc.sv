//tb_input_port_3vc: tb_input_port_multivc at NUM_VCS=3
`timescale 1ns/1ps
`default_nettype none
module tb_input_port_3vc;
    tb_input_port_multivc #(.NUM_VCS(3)) u_case ();
endmodule
`default_nettype wire
