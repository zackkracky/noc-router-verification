//router_top: 5-port wormhole router, flat INTERFACE.md s4 ports; input_port x5 + vc_allocator (front), granted-VC mux, SA, crossbar, output_unit x5 (back)
`default_nettype none
module router_top
  import noc_pkg::*;
#(
  parameter int unsigned FLIT_WIDTH   = DEF_FLIT_WIDTH,
  parameter int unsigned NUM_VCS      = DEF_NUM_VCS,
  parameter int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH,
  parameter int unsigned X_COORD      = 0,
  parameter int unsigned Y_COORD      = 0,
  parameter string       ROUTE_ALGO   = "XY",
  localparam int unsigned VC_W        = vc_w(NUM_VCS),
  localparam int unsigned CNT_W       = cnt_w(BUFFER_DEPTH)
) (
  input  wire logic                                 clk,
  input  wire logic                                 rst_n,
  input  wire logic [NUM_PORTS-1:0][FLIT_WIDTH-1:0] in_flit,         //from upstream
  input  wire logic [NUM_PORTS-1:0]                 in_flit_valid,
  input  wire logic [NUM_PORTS-1:0][VC_W-1:0]       in_flit_vc,
  input  wire logic [NUM_PORTS-1:0]                 out_credit_valid,//from downstream
  input  wire logic [NUM_PORTS-1:0][VC_W-1:0]       out_credit_vc,
  output logic      [NUM_PORTS-1:0]                 in_credit_valid, //to upstream
  output logic      [NUM_PORTS-1:0][VC_W-1:0]       in_credit_vc,
  output logic      [NUM_PORTS-1:0][FLIT_WIDTH-1:0] out_flit,        //to downstream
  output logic      [NUM_PORTS-1:0]                 out_flit_valid,
  output logic      [NUM_PORTS-1:0][VC_W-1:0]       out_flit_vc
);

  //front/back boundary, INTERFACE.md s7 names and indices
  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 sa_req;       //[p][v]
  logic [NUM_PORTS-1:0][NUM_VCS-1:0][PORT_W-1:0]     sa_out_port;  //[p][v] held route
  logic [NUM_PORTS-1:0][NUM_VCS-1:0][VC_W-1:0]       sa_out_vc;    //[p][v] held output VC
  logic [NUM_PORTS-1:0][NUM_VCS-1:0][FLIT_WIDTH-1:0] sa_flit;      //[p][v] FIFO head
  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 sa_grant;     //[p][v] final grant
  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 ocredit_avail;//[o][v]
  logic [NUM_PORTS-1:0][NUM_VCS-1:0][CNT_W-1:0]      ocredit_count;//[o][v]
  logic [NUM_PORTS-1:0][NUM_PORTS-1:0]               xbar_sel;     //[o][p]
  logic [NUM_PORTS-1:0][FLIT_WIDTH-1:0]              xb_flit;      //[p]
  logic [NUM_PORTS-1:0][VC_W-1:0]                    xb_vc;        //[p]
  logic [NUM_PORTS-1:0]                              issue;        //[o]
  logic [NUM_PORTS-1:0][FLIT_WIDTH-1:0]              issue_flit;   //[o]
  logic [NUM_PORTS-1:0][VC_W-1:0]                    issue_vc;     //[o]

  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 va_req;       //[p][v]
  logic [NUM_PORTS-1:0][NUM_VCS-1:0][PORT_W-1:0]     va_out_port;  //[p][v] stored route
  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 va_grant;     //[p][v]
  logic [NUM_PORTS-1:0][NUM_VCS-1:0][VC_W-1:0]       va_out_vc;    //[p][v] granted downstream VC
  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 va_release;   //[p][v] final grant dequeues TAIL/HEAD_TAIL
  /* verilator lint_off UNUSEDSIGNAL */
  logic [NUM_PORTS-1:0][NUM_VCS-1:0]                 ovc_free;     //[o][v] waveform debug only (s7)
  /* verilator lint_on UNUSEDSIGNAL */

  for (genvar p = 0; p < NUM_PORTS; p++) begin : g_in
    input_port #(
      .FLIT_WIDTH   (FLIT_WIDTH),
      .NUM_VCS      (NUM_VCS),
      .BUFFER_DEPTH (BUFFER_DEPTH),
      .X_COORD      (X_COORD),
      .Y_COORD      (Y_COORD),
      .ROUTE_ALGO   (ROUTE_ALGO),
      .IN_PORT      (p)                                    //physical ingress = port_e index
    ) u_input_port (
      .clk             (clk),
      .rst_n           (rst_n),
      .in_flit         (in_flit[p]),
      .in_flit_valid   (in_flit_valid[p]),
      .in_flit_vc      (in_flit_vc[p]),
      .ocredit_avail   (ocredit_avail),                     //all outputs: SA eligibility needs the held (o,v)
      .ocredit_count   (ocredit_count),                     //route_unit.route_credit, ignored by XY
      .va_req          (va_req[p]),
      .va_out_port     (va_out_port[p]),
      .va_grant        (va_grant[p]),
      .va_out_vc       (va_out_vc[p]),
      .va_release      (va_release[p]),
      .sa_req          (sa_req[p]),
      .sa_out_port     (sa_out_port[p]),
      .sa_out_vc       (sa_out_vc[p]),
      .sa_flit         (sa_flit[p]),
      .sa_grant        (sa_grant[p]),
      .in_credit_valid (in_credit_valid[p]),
      .in_credit_vc    (in_credit_vc[p])
    );
  end

  vc_allocator #(
    .NUM_VCS (NUM_VCS)
  ) u_vc_allocator (
    .clk         (clk),
    .rst_n       (rst_n),
    .va_req      (va_req),
    .va_out_port (va_out_port),
    .va_release  (va_release),
    .va_grant    (va_grant),
    .va_out_vc   (va_out_vc),
    .ovc_free    (ovc_free)
  );

  //granted-VC mux (s7): the final grant picks one VC per input, sa_grant[p] is onehot0 (R07)
  always_comb begin
    for (int unsigned p = 0; p < NUM_PORTS; p++) begin
      xb_flit[p] = '0;
      xb_vc[p]   = '0;
      for (int unsigned v = 0; v < NUM_VCS; v++) begin
        xb_flit[p] |= sa_flit[p][v]   & {FLIT_WIDTH{sa_grant[p][v]}};
        xb_vc[p]   |= sa_out_vc[p][v] & {VC_W{sa_grant[p][v]}};
      end
    end
  end

  switch_allocator #(
    .NUM_VCS (NUM_VCS)//its only parameter; NUM_PORTS and PORT_W come from noc_pkg
  ) u_switch_allocator (
    .clk         (clk),
    .rst_n       (rst_n),
    .sa_req      (sa_req),
    .sa_out_port (sa_out_port),
    .sa_grant    (sa_grant),
    .xbar_sel    (xbar_sel),
    .issue       (issue)
  );

  crossbar #(
    .FLIT_WIDTH (FLIT_WIDTH),
    .NUM_VCS    (NUM_VCS)
  ) u_crossbar (
    .xbar_sel   (xbar_sel),//already [o][p], no transpose
    .xb_flit    (xb_flit),
    .xb_vc      (xb_vc),
    .issue_flit (issue_flit),
    .issue_vc   (issue_vc)
  );

  for (genvar o = 0; o < NUM_PORTS; o++) begin : g_out
    output_unit #(
      .FLIT_WIDTH   (FLIT_WIDTH),
      .NUM_VCS      (NUM_VCS),
      .BUFFER_DEPTH (BUFFER_DEPTH)
    ) u_output_unit (
      .clk              (clk),
      .rst_n            (rst_n),
      .issue            (issue[o]),
      .issue_flit       (issue_flit[o]),
      .issue_vc         (issue_vc[o]),
      .out_credit_valid (out_credit_valid[o]),
      .out_credit_vc    (out_credit_vc[o]),
      .ocredit_avail    (ocredit_avail[o]),
      .ocredit_count    (ocredit_count[o]),
      .out_flit_valid   (out_flit_valid[o]),
      .out_flit_vc      (out_flit_vc[o]),
      .out_flit         (out_flit[o])
    );
  end

endmodule
`default_nettype wire
