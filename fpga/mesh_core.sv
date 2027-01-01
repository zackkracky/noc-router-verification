//mesh_core: N x N routers from the middle of an 8x8 mesh, real router-to-router links, a mesh_endpoint on every local and edge port
`default_nettype none
module mesh_core
  import noc_pkg::*;
#(
  parameter int unsigned NUM_VCS      = DEF_NUM_VCS,
  parameter int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH,
  parameter int unsigned N_SIDE       = 3,
  parameter int unsigned BASE         = 2, //lowest coordinate; 1..6-N_SIDE keeps all five ports of every router in use
  localparam int unsigned VC_W        = vc_w(NUM_VCS)
) (
  input  wire logic clk,
  input  wire logic rst_n,
  input  wire logic run,
  output logic      err,    //sticky, any endpoint
  output logic      active  //toggles while flits arrive
);

  typedef struct packed { //one direction of a link plus the credits flowing the same way
    logic [DEF_FLIT_WIDTH-1:0] flit;
    logic                      valid;
    logic [VC_W-1:0]           vc;
    logic                      credit_valid;
    logic [VC_W-1:0]           credit_vc;
  } link_t;

  localparam int unsigned N_RTR = N_SIDE * N_SIDE;
  link_t [N_RTR-1:0][NUM_PORTS-1:0] from_rtr;
  logic  [N_RTR-1:0][NUM_PORTS-1:0] ep_err, ep_rx;
`ifndef SYNTHESIS
  logic  [N_RTR-1:0][NUM_PORTS-1:0] ep_tx;
`endif

  for (genvar r = 0; r < N_RTR; r++) begin : g_rtr
    localparam int unsigned X = r % N_SIDE, Y = r / N_SIDE;
    link_t [NUM_PORTS-1:0] to_rtr;

    for (genvar p = 0; p < NUM_PORTS; p++) begin : g_port
      localparam bit LINKED = (p == int'(N)) ? (Y < N_SIDE-1) : (p == int'(E)) ? (X < N_SIDE-1) :
                              (p == int'(S)) ? (Y > 0)        : (p == int'(W)) ? (X > 0) : 1'b0;
      if (LINKED) begin : g_link
        localparam int unsigned NB = (p == int'(N)) ? r + N_SIDE : (p == int'(E)) ? r + 1 : (p == int'(S)) ? r - N_SIDE : r - 1;
        assign to_rtr[p]    = from_rtr[NB][(p + 2) % 4]; //N faces S, E faces W
        assign ep_err[r][p] = 1'b0;
        assign ep_rx[r][p]  = 1'b0;
`ifndef SYNTHESIS
        assign ep_tx[r][p]  = 1'b0;
`endif
      end else begin : g_end
        mesh_endpoint #(
          .NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH), .SIDE (port_e'(p)), .RX (BASE + X), .RY (BASE + Y)
        ) u_ep (
          .clk (clk), .rst_n (rst_n), .run (run),
          .tx_flit (to_rtr[p].flit), .tx_valid (to_rtr[p].valid), .tx_vc (to_rtr[p].vc),
          .tx_credit_valid (from_rtr[r][p].credit_valid), .tx_credit_vc (from_rtr[r][p].credit_vc),
          .rx_flit (from_rtr[r][p].flit), .rx_valid (from_rtr[r][p].valid), .rx_vc (from_rtr[r][p].vc),
          .rx_credit_valid (to_rtr[p].credit_valid), .rx_credit_vc (to_rtr[p].credit_vc),
          .err (ep_err[r][p])
        );
        assign ep_rx[r][p] = from_rtr[r][p].valid;
`ifndef SYNTHESIS
        assign ep_tx[r][p] = to_rtr[p].valid;
`endif
      end
    end

    logic [NUM_PORTS-1:0][DEF_FLIT_WIDTH-1:0] in_flit, out_flit;
    logic [NUM_PORTS-1:0]                     in_v, out_v, in_cv, out_cv;
    logic [NUM_PORTS-1:0][VC_W-1:0]           in_vc, out_vc, in_cvc, out_cvc;
    for (genvar p = 0; p < NUM_PORTS; p++) begin : g_map
      assign in_flit[p]     = to_rtr[p].flit;
      assign in_v[p]        = to_rtr[p].valid;
      assign in_vc[p]       = to_rtr[p].vc;
      assign out_cv[p]      = to_rtr[p].credit_valid;
      assign out_cvc[p]     = to_rtr[p].credit_vc;
      assign from_rtr[r][p] = '{flit: out_flit[p], valid: out_v[p], vc: out_vc[p], credit_valid: in_cv[p], credit_vc: in_cvc[p]};
    end

    router_top #(
      .NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH), .X_COORD (BASE + X), .Y_COORD (BASE + Y)
    ) u_router (
      .clk (clk), .rst_n (rst_n),
      .in_flit (in_flit), .in_flit_valid (in_v), .in_flit_vc (in_vc),
      .out_credit_valid (out_cv), .out_credit_vc (out_cvc),
      .in_credit_valid (in_cv), .in_credit_vc (in_cvc),
      .out_flit (out_flit), .out_flit_valid (out_v), .out_flit_vc (out_vc)
    );
  end

`ifndef SYNTHESIS
  int unsigned sim_sent [N_RTR][NUM_PORTS], sim_recv [N_RTR][NUM_PORTS]; //per endpoint, read by tb_mesh_core; linked ports stay 0
  for (genvar r = 0; r < N_RTR; r++) begin : g_cnt
    for (genvar p = 0; p < NUM_PORTS; p++) begin : g_p
      always_ff @(posedge clk) begin
        if (!rst_n) begin
          sim_sent[r][p] <= 0;
          sim_recv[r][p] <= 0;
        end else begin
          sim_sent[r][p] <= sim_sent[r][p] + 32'(ep_tx[r][p]);
          sim_recv[r][p] <= sim_recv[r][p] + 32'(ep_rx[r][p]);
        end
      end
    end
  end
`endif

  logic [N_RTR-1:0] err_q, rx_q; //registered per router, so the status tree is never the critical path
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      err_q  <= '0;
      rx_q   <= '0;
      err    <= 1'b0;
      active <= 1'b0;
    end else begin
      for (int unsigned r = 0; r < N_RTR; r++) begin
        err_q[r] <= |ep_err[r];
        rx_q[r]  <= ^ep_rx[r];
      end
      err    <= |err_q;
      active <= active ^ (^rx_q);
    end
  end

endmodule
`default_nettype wire
