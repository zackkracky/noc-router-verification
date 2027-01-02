//router_top: stands in for the RTL so tb_router_top can drive a Vivado netlist renamed to router_net
`default_nettype none
module router_top
  import noc_pkg::*;
#(
  parameter int unsigned FLIT_WIDTH   = DEF_FLIT_WIDTH,
  parameter int unsigned NUM_VCS      = DEF_NUM_VCS,
  parameter int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH,
  parameter int unsigned X_COORD      = 3, //fixed in the netlist
  parameter int unsigned Y_COORD      = 3,
  parameter string       ROUTE_ALGO   = "XY",
  localparam int unsigned VC_W        = vc_w(NUM_VCS),
  localparam int unsigned CNT_W       = cnt_w(BUFFER_DEPTH)
) (
  input  wire logic                                 clk,
  input  wire logic                                 rst_n,
  input  wire logic [NUM_PORTS-1:0][FLIT_WIDTH-1:0] in_flit,
  input  wire logic [NUM_PORTS-1:0]                 in_flit_valid,
  input  wire logic [NUM_PORTS-1:0][VC_W-1:0]       in_flit_vc,
  input  wire logic [NUM_PORTS-1:0]                 out_credit_valid,
  input  wire logic [NUM_PORTS-1:0][VC_W-1:0]       out_credit_vc,
  output logic      [NUM_PORTS-1:0]                 in_credit_valid,
  output logic      [NUM_PORTS-1:0][VC_W-1:0]       in_credit_vc,
  output logic      [NUM_PORTS-1:0][FLIT_WIDTH-1:0] out_flit,
  output logic      [NUM_PORTS-1:0]                 out_flit_valid,
  output logic      [NUM_PORTS-1:0][VC_W-1:0]       out_flit_vc
);
  router_net net ( //Vivado splits each array port into one port per router port
    .clk (clk), .rst_n (rst_n), .in_flit_valid (in_flit_valid), .out_credit_valid (out_credit_valid), .in_credit_valid (in_credit_valid), .out_flit_valid (out_flit_valid),
    .\in_flit[0] (in_flit[0]), .\in_flit[1] (in_flit[1]), .\in_flit[2] (in_flit[2]), .\in_flit[3] (in_flit[3]), .\in_flit[4] (in_flit[4]),
    .\in_flit_vc[0] (in_flit_vc[0]), .\in_flit_vc[1] (in_flit_vc[1]), .\in_flit_vc[2] (in_flit_vc[2]), .\in_flit_vc[3] (in_flit_vc[3]), .\in_flit_vc[4] (in_flit_vc[4]),
    .\out_credit_vc[0] (out_credit_vc[0]), .\out_credit_vc[1] (out_credit_vc[1]), .\out_credit_vc[2] (out_credit_vc[2]), .\out_credit_vc[3] (out_credit_vc[3]), .\out_credit_vc[4] (out_credit_vc[4]),
    .\in_credit_vc[0] (in_credit_vc[0]), .\in_credit_vc[1] (in_credit_vc[1]), .\in_credit_vc[2] (in_credit_vc[2]), .\in_credit_vc[3] (in_credit_vc[3]), .\in_credit_vc[4] (in_credit_vc[4]),
    .\out_flit[0] (out_flit[0]), .\out_flit[1] (out_flit[1]), .\out_flit[2] (out_flit[2]), .\out_flit[3] (out_flit[3]), .\out_flit[4] (out_flit[4]),
    .\out_flit_vc[0] (out_flit_vc[0]), .\out_flit_vc[1] (out_flit_vc[1]), .\out_flit_vc[2] (out_flit_vc[2]), .\out_flit_vc[3] (out_flit_vc[3]), .\out_flit_vc[4] (out_flit_vc[4])
  );

  logic [NUM_PORTS-1:0][NUM_VCS-1:0][CNT_W-1:0] ocredit_count; //rebuilt from the ports: the netlist has no such net
  always_ff @(posedge clk)
    for (int o = 0; o < int'(NUM_PORTS); o++)
      for (int v = 0; v < int'(NUM_VCS); v++)
        if (!rst_n) ocredit_count[o][v] <= CNT_W'(BUFFER_DEPTH);
        else ocredit_count[o][v] <= ocredit_count[o][v] + CNT_W'(out_credit_valid[o] && out_credit_vc[o] == VC_W'(v))
                                                        - CNT_W'(out_flit_valid[o] && out_flit_vc[o] == VC_W'(v));
endmodule
`default_nettype wire
