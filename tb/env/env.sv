// env: generator, 5 driver_c, 5 sink_c. start() during reset, then run(n, pattern, seed) ends when
// n packets are delivered, or FAILs after n*200 cycles. The test module owns the scoreboard and forwards sent/obs to it.
class env #(
  parameter int unsigned FLIT_WIDTH   = 64,
  parameter int unsigned NUM_VCS      = 2,
  parameter int unsigned BUFFER_DEPTH = 4
);
  typedef flit_txn #(FLIT_WIDTH, NUM_VCS)                  txn_t;
  typedef flit_obs #(FLIT_WIDTH)                           obs_t;
  typedef virtual flit_if #(.FLIT_WIDTH(FLIT_WIDTH), .NUM_VCS(NUM_VCS)) vif_t;
  localparam int unsigned MAX_C = (1 << noc_pkg::COORD_W) - 1;   //top mesh coordinate

  generator #(FLIT_WIDTH, NUM_VCS)               gen;
  driver_c  #(FLIT_WIDTH, NUM_VCS, BUFFER_DEPTH) drv [1 << noc_pkg::PORT_W];   //8, see generator.mbx
  sink_c    #(FLIT_WIDTH, NUM_VCS, BUFFER_DEPTH) snk [1 << noc_pkg::PORT_W];
  mailbox #(txn_t) sent;
  mailbox #(obs_t) obs;
  int unsigned     done_pkts;
  int unsigned     gap_pct, max_dly;

  function new(input int unsigned xc, input int unsigned yc,
               input int unsigned gap = 25, input int unsigned dly = 3);
    if (xc == 0 || xc >= MAX_C || yc == 0 || yc >= MAX_C)
      $fatal(1, "env: router (%0d,%0d) must be interior so every port has a destination", xc, yc);
    gen = new(xc, yc);
    sent = new(); obs = new();
    gap_pct = gap; max_dly = dly; done_pkts = 0;
  endfunction

  // Call once per port before run(): in_l faces a router input, out_l a router output.
  function void connect(input noc_pkg::port_e p, input vif_t in_l, input vif_t out_l);
    drv[p] = new(in_l, gen.mbx[p], sent, gap_pct);
    snk[p] = new(out_l, p, obs, max_dly);
  endfunction

  // The test calls this after the scoreboard has checked a TAIL or HEAD_TAIL.
  function void pkt_done(input logic [noc_pkg::PKT_ID_W-1:0] id);
    done_pkts++;
    gen.release_id(id);
  endfunction

  function bit idle();
    for (int p = 0; p < int'(noc_pkg::NUM_PORTS); p++)
      if (!drv[p].idle() || !snk[p].idle()) return 1'b0;
    return 1'b1;
  endfunction

  // Drivers and sinks run from reset on (INTERFACE s8): links idle and credits full before traffic.
  function void start();
    for (int p = 0; p < int'(noc_pkg::NUM_PORTS); p++) begin
      automatic noc_pkg::port_e q = noc_pkg::port_e'(p);
      fork
        drv[q].run();
        snk[q].run();
      join_none
    end
  endfunction

  task run(input int unsigned n, input pattern_e pat, input int unsigned seed, output bit ok);
    int unsigned cyc = 0;
    void'($urandom(seed));                             //generator inherits this thread's RNG state
    fork gen.run(n, pat); join_none
    while (done_pkts < n && cyc < n * 200) begin
      @(negedge drv[0].vif.clk);
      cyc++;
      if (!drv[0].vif.rst_n)                           //packets in flight would never free their pkt_id
        $fatal(1, "env: reset during run() is not supported (cycle %0d, %0d/%0d done)", cyc, done_pkts, n);
    end
    ok = (done_pkts == n);
    if (!ok) $error("env: TIMEOUT %0d/%0d packets after %0d cycles", done_pkts, n, cyc);
    for (int k = 0; k < 64 && !idle(); k++) @(negedge drv[0].vif.clk);   //last credits settle
    if (!idle()) begin
      ok = 1'b0;
      $error("env: credits not returned after drain");
    end
    $display("env: %s %0d/%0d packets, pattern=%s hot=%0d seed=%0d, %0d cycles, %0d pkt_id waits",
             ok ? "done" : "FAIL", done_pkts, n, pat.name(), gen.hot, seed, cyc, gen.id_waits);
  endtask
endclass
