// sink_c: downstream model on one router output (Project Bible 7.1, mandatory) that also publishes
// each received flit as a flit_obs. Returns one credit per flit after 1..1+max_dly cycles, FIFO order.
class sink_c #(
  parameter int unsigned FLIT_WIDTH   = 64,
  parameter int unsigned NUM_VCS      = 2,
  parameter int unsigned BUFFER_DEPTH = 4
);
  localparam int unsigned VC_W = noc_pkg::vc_w(NUM_VCS);
  typedef flit_obs #(FLIT_WIDTH) obs_t;
  typedef virtual flit_if #(.FLIT_WIDTH(FLIT_WIDTH), .NUM_VCS(NUM_VCS)) vif_t;

  vif_t            vif;
  noc_pkg::port_e  port;
  mailbox #(obs_t) obs;                                //to scoreboard
  int unsigned     max_dly, cyc;
  int unsigned     due[$], dvc[$];                     //pending credit returns
  int unsigned     held [NUM_VCS];                     //flits in the modelled downstream buffer

  function new(input vif_t v, input noc_pkg::port_e p, input mailbox #(obs_t) o,
               input int unsigned dly);
    vif = v; port = p; obs = o; max_dly = dly; cyc = 0;
    for (int i = 0; i < int'(NUM_VCS); i++) held[i] = 0;
  endfunction

  function bit idle();
    return due.size() == 0;
  endfunction

  task run();
    forever begin
      @(negedge vif.clk);
      cyc++;
      vif.credit_valid = 1'b0; vif.credit_vc = '0;
      if (!vif.rst_n) begin
        due.delete(); dvc.delete();
        for (int i = 0; i < int'(NUM_VCS); i++) held[i] = 0;
        continue;
      end
      if (vif.flit_valid) begin
        obs_t o = new(cyc, port, int'(vif.flit_vc), vif.flit);
        obs.put(o);
        held[vif.flit_vc]++;                           //router must never exceed downstream credit
        if (held[vif.flit_vc] > BUFFER_DEPTH)
          $fatal(1, "sink_c: output %0d VC%0d overflow, %0d flits > depth %0d", port, vif.flit_vc,
                 held[vif.flit_vc], BUFFER_DEPTH);
        due.push_back(cyc + 1 + $urandom_range(max_dly, 0));
        dvc.push_back(int'(vif.flit_vc));
      end
      if (due.size() > 0 && due[0] <= cyc) begin       //one credit per cycle per link
        vif.credit_valid = 1'b1;
        vif.credit_vc    = VC_W'(dvc[0]);
        held[dvc[0]]--;
        void'(dvc.pop_front());
        void'(due.pop_front());
      end
    end
  endtask
endclass
