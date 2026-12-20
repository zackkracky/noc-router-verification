// random_case: router_top at (3,3) driven by the class env; scoreboard (#40) checks every flit.
// env.run(N_PKTS, PATTERN, seed); seed from +seed=N (Makefile), default 1.
`timescale 1ns/1ps
`default_nettype none

module random_case #(
  parameter pattern_e    PATTERN      = UNIFORM,
  parameter int unsigned N_PKTS       = 200,
  parameter int unsigned NUM_VCS      = 2,
  parameter int unsigned BUFFER_DEPTH = 4
);
  import noc_pkg::*;

  localparam int unsigned FLIT_WIDTH = DEF_FLIT_WIDTH;
  localparam int unsigned VC_W       = vc_w(NUM_VCS);
  localparam int unsigned XC = 3, YC = 3;

  typedef env #(FLIT_WIDTH, NUM_VCS, BUFFER_DEPTH)                       env_t;
  typedef virtual flit_if #(.FLIT_WIDTH(FLIT_WIDTH), .NUM_VCS(NUM_VCS))  vif_t;

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk <= ~clk;

  logic [NUM_PORTS-1:0][FLIT_WIDTH-1:0] in_flit, out_flit;
  logic [NUM_PORTS-1:0]                 in_flit_valid, out_flit_valid;
  logic [NUM_PORTS-1:0][VC_W-1:0]       in_flit_vc, out_flit_vc;
  logic [NUM_PORTS-1:0]                 in_credit_valid, out_credit_valid;
  logic [NUM_PORTS-1:0][VC_W-1:0]       in_credit_vc, out_credit_vc;

  router_top #(
    .FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH),
    .X_COORD (XC), .Y_COORD (YC), .ROUTE_ALGO ("XY")
  ) dut (.*);

  scoreboard #(
    .FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS), .X_COORD (XC), .Y_COORD (YC)
  ) sb (.clk (clk), .rst_n (rst_n));

  //one flit_if per router input (env drives flits) and per output (env returns credits)
  vif_t in_vif [NUM_PORTS], out_vif [NUM_PORTS];
  for (genvar p = 0; p < NUM_PORTS; p++) begin : g_link
    flit_if #(.FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS)) in_l  (.clk (clk), .rst_n (rst_n));
    flit_if #(.FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS)) out_l (.clk (clk), .rst_n (rst_n));
    assign in_flit[p]          = in_l.flit;
    assign in_flit_valid[p]    = in_l.flit_valid;
    assign in_flit_vc[p]       = in_l.flit_vc;
    assign in_l.credit_valid   = in_credit_valid[p];
    assign in_l.credit_vc      = in_credit_vc[p];
    assign out_l.flit          = out_flit[p];
    assign out_l.flit_valid    = out_flit_valid[p];
    assign out_l.flit_vc       = out_flit_vc[p];
    assign out_credit_valid[p] = out_l.credit_valid;
    assign out_credit_vc[p]    = out_l.credit_vc;
    initial begin
      in_vif[p]  = in_l;
      out_vif[p] = out_l;
    end
  end

  env_t        e;
  int unsigned seed = 1;
  bit          ok, sb_ok;

  task automatic forward_sent();                        //packet enters the scoreboard as it starts
    flit_txn #(FLIT_WIDTH, NUM_VCS) t;
    forever begin
      e.sent.get(t);
      sb.push_sent_pkt(t.flits);
    end
  endtask

  task automatic forward_obs();                         //every output flit; TAIL frees its pkt_id
    flit_obs #(FLIT_WIDTH)          o;
    /* verilator lint_off UNUSEDSIGNAL */
    hdr_t        h;                                     //only ftype and pkt_id read here
    /* verilator lint_on UNUSEDSIGNAL */
    forever begin
      e.obs.get(o);
      sb.check_egress_flit(o.cycle, o.port, VC_W'(o.vc), o.flit);
      h = hdr_t'(o.flit[FLIT_WIDTH-1 -: HDR_W]);
      if (h.ftype == TAIL || h.ftype == HEAD_TAIL) e.pkt_done(h.pkt_id);
    end
  endtask

  initial begin
    void'($value$plusargs("seed=%d", seed));
    $display("effective seed=%0d", seed);              //checked against SEED by the Makefile seed fix
    @(negedge clk);                                     //in_vif/out_vif set at time 0
    e = new(XC, YC);
    for (int p = 0; p < int'(NUM_PORTS); p++) e.connect(port_e'(p), in_vif[p], out_vif[p]);
    e.start();                                          //s8: links driven idle during reset
    fork
      forward_sent();
      forward_obs();
    join_none
    repeat (3) @(negedge clk);                          //s8: reset low over at least two rising edges
    rst_n = 1'b1;
    e.run(N_PKTS, PATTERN, seed, ok);
    for (int o = 0; o < int'(NUM_PORTS); o++)
      for (int v = 0; v < int'(NUM_VCS); v++)
        if (dut.ocredit_count[o][v] != cnt_w(BUFFER_DEPTH)'(BUFFER_DEPTH)) begin
          ok = 1'b0;
          $error("output %0d VC%0d credit %0d, expected %0d", o, v, dut.ocredit_count[o][v], BUFFER_DEPTH);
        end
    if (N_PKTS > (1 << PKT_ID_W) && e.gen.id_waits == 0) begin   //reuse path must have run
      ok = 1'b0;
      $error("%0d packets but the generator never waited for a free pkt_id", N_PKTS);
    end
    sb.check_end_of_test(sb_ok);
    if (!ok || !sb_ok) $fatal(1, "%s seed=%0d FAILED", PATTERN.name(), seed);
    $display("TEST PASSED");
    $finish;
  end

  initial begin                                         //backstop only; env enforces n*200 cycles
    #(64'(N_PKTS) * 200 * 10 + 100000);
    $fatal(1, "TEST TIMEOUT");
  end

  string dumpfile;
  initial if ($value$plusargs("dumpfile=%s", dumpfile)) begin
    $dumpfile(dumpfile);
    $dumpvars;
  end
endmodule

`default_nettype wire
