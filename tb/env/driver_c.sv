// driver_c: Phase 1 credit-aware upstream sender as a class, one per router input.
// Negedge discipline as in tb_router_top: take returned credit, then drive at most one flit.
class driver_c #(
  parameter int unsigned FLIT_WIDTH   = 64,
  parameter int unsigned NUM_VCS      = 2,
  parameter int unsigned BUFFER_DEPTH = 4
);
  localparam int unsigned VC_W = noc_pkg::vc_w(NUM_VCS);
  typedef flit_txn #(FLIT_WIDTH, NUM_VCS) txn_t;
  typedef virtual flit_if #(.FLIT_WIDTH(FLIT_WIDTH), .NUM_VCS(NUM_VCS)) vif_t;

  vif_t            vif;
  mailbox #(txn_t) mbx;                                //from generator
  mailbox #(txn_t) sent;                               //to scoreboard, when the packet starts
  int              crd [NUM_VCS];                      //credits the router has given us
  int unsigned     gap_pct;                            //chance of an idle cycle despite credit

  function new(input vif_t v, input mailbox #(txn_t) m, input mailbox #(txn_t) s,
               input int unsigned gap);
    vif = v; mbx = m; sent = s; gap_pct = gap;
    for (int i = 0; i < int'(NUM_VCS); i++) crd[i] = int'(BUFFER_DEPTH);
  endfunction

  function bit idle();
    for (int i = 0; i < int'(NUM_VCS); i++) if (crd[i] != int'(BUFFER_DEPTH)) return 1'b0;
    return mbx.num() == 0;
  endfunction

  task run();
    txn_t        t = null;
    int unsigned i = 0;
    forever begin
      @(negedge vif.clk);
      vif.flit_valid = 1'b0; vif.flit = '0; vif.flit_vc = '0;
      if (!vif.rst_n) begin                            //s8: reset abandons the open packet
        for (int v = 0; v < int'(NUM_VCS); v++) crd[v] = int'(BUFFER_DEPTH);
        t = null;
        continue;
      end
      if (vif.credit_valid) begin
        if (int'(vif.credit_vc) >= int'(NUM_VCS)) $fatal(1, "driver_c: invalid credit VC");
        crd[vif.credit_vc]++;
        if (crd[vif.credit_vc] > int'(BUFFER_DEPTH)) $fatal(1, "driver_c: credit above depth");
      end
      if (t == null && mbx.try_get(t) != 0) begin
        i = 0;
        sent.put(t);
      end
      if (t != null && crd[t.vc] > 0 && $urandom_range(99, 0) >= gap_pct) begin
        crd[t.vc]--;
        vif.flit       = t.flits[i];
        vif.flit_vc    = VC_W'(t.vc);
        vif.flit_valid = 1'b1;
        i++;
        if (i == t.len) t = null;
      end
    end
  endtask
endclass
