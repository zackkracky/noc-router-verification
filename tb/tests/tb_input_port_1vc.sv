//tb_input_port_1vc: tb_input_port_multivc at NUM_VCS=1; keeps the s6 NUM_VCS=1 bring-up cut tested
`timescale 1ns/1ps
`default_nettype none
module tb_input_port_1vc;
    tb_input_port_multivc #(.NUM_VCS(1)) u_case ();
endmodule
`default_nettype wire
