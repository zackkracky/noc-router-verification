//tb_input_port_4vc: tb_input_port_multivc at NUM_VCS=4
`timescale 1ns/1ps
`default_nettype none
module tb_input_port_4vc;
    tb_input_port_multivc #(.NUM_VCS(4)) u_case ();
endmodule
`default_nettype wire
