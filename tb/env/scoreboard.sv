// scoreboard.sv - End-to-end NoC router scoreboard (V08 no_flit_lost) + XY reference model
`default_nettype none

module scoreboard #(
  parameter int unsigned FLIT_WIDTH    = noc_pkg::DEF_FLIT_WIDTH,
  parameter int unsigned NUM_VCS       = noc_pkg::DEF_NUM_VCS,
  parameter int unsigned X_COORD       = 3,
  parameter int unsigned Y_COORD       = 3,
  parameter int unsigned MAX_PKT_FLITS = 16
) (
  input wire logic clk,
  input wire logic rst_n
);
  import noc_pkg::*;

  localparam int unsigned VC_W      = vc_w(NUM_VCS);
  localparam int unsigned NUM_Q     = NUM_PORTS * NUM_VCS;
  localparam int unsigned Q_W       = $clog2(NUM_Q);
  localparam int unsigned MAX_PKTS  = (1 << PKT_ID_W);
  localparam logic [COORD_W-1:0] XC = COORD_W'(X_COORD);
  localparam logic [COORD_W-1:0] YC = COORD_W'(Y_COORD);

  // -------------------------------------------------------------------------
  // Golden XY Reference Model (independent of Revanth's route_unit RTL)
  // Direct comparisons avoid 3-bit unsigned-subtraction underflow.
  // Edge guards (0 / 7) prevent Verilator UNSIGNED / CMPCONST warnings.
  // -------------------------------------------------------------------------
  function automatic port_e expected_port(
    input logic [COORD_W-1:0] dst_x,
    input logic [COORD_W-1:0] dst_y
  );
    if ((X_COORD < 7) && (dst_x > XC))      return E;
    else if ((X_COORD > 0) && (dst_x < XC)) return W;
    else if ((Y_COORD < 7) && (dst_y > YC)) return N;
    else if ((Y_COORD > 0) && (dst_y < YC)) return S;
    else                                    return L;
  endfunction

  function automatic logic [Q_W-1:0] q_idx(
    input port_e           p,
    input logic [VC_W-1:0] v
  );
    return Q_W'((int'(p) * int'(NUM_VCS)) + int'(v));
  endfunction

  // -------------------------------------------------------------------------
  // Packet storage (indexed by pkt_id) + open-packet table per (out_port, out_vc)
  // -------------------------------------------------------------------------
  typedef struct {
    port_e                 exp_port;
    int unsigned           len;
    logic [FLIT_WIDTH-1:0] flits [MAX_PKT_FLITS];
  } pkt_t;

  pkt_t                  sb_pkt     [MAX_PKTS];
  bit                    pkt_live   [MAX_PKTS];
  bit                    pkt_open   [MAX_PKTS];

  bit                    ovc_active [NUM_Q];
  logic [PKT_ID_W-1:0]   ovc_pkt_id [NUM_Q];
  int unsigned           ovc_rx_idx [NUM_Q];

  int unsigned err_count = 0;

  /* verilator lint_off BLKSEQ */
  // Flush active packet tables on reset; never erase err_count
  task automatic flush();
    for (int i = 0; i < int'(MAX_PKTS); i++) begin
      pkt_live[i] = 1'b0;
      pkt_open[i] = 1'b0;
    end
    for (int i = 0; i < int'(NUM_Q); i++) begin
      ovc_active[i] = 1'b0;
      ovc_pkt_id[i] = '0;
      ovc_rx_idx[i] = 0;
    end
  endtask

  always @(posedge clk) begin
    if (!rst_n) begin
      flush();
    end
  end
  /* verilator lint_on BLKSEQ */

  // Driver hook: push a complete packet when injected (checks pkt_id uniqueness)
  task automatic push_sent_pkt(
    input logic [FLIT_WIDTH-1:0] pkt_flits[$]
  );
    pkt_t pkt;
    /* verilator lint_off UNUSEDSIGNAL */
    hdr_t head_hdr;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [PKT_ID_W-1:0] pid;

    if (pkt_flits.size() == 0 || pkt_flits.size() > int'(MAX_PKT_FLITS)) begin
      $error("SCOREBOARD MISMATCH: invalid pkt_flits size %0d", pkt_flits.size());
      err_count++;
      return;
    end

    head_hdr = hdr_t'(pkt_flits[0][FLIT_WIDTH-1 -: HDR_W]);
    pid      = head_hdr.pkt_id;

    if (pkt_live[pid]) begin
      $error("SCOREBOARD MISMATCH: duplicate outstanding pkt_id=%0d on push", pid);
      err_count++;
      return;
    end

    pkt.exp_port = expected_port(head_hdr.dst_x, head_hdr.dst_y);
    pkt.len      = pkt_flits.size();
    for (int i = 0; i < pkt_flits.size(); i++) begin
      pkt.flits[i] = pkt_flits[i];
    end

    sb_pkt[pid]   = pkt;
    pkt_live[pid] = 1'b1;
    pkt_open[pid] = 1'b0;
  endtask

  // Monitor hook: match on pkt_id at HEAD and track open packets by (out_port, out_vc)
  task automatic check_egress_flit(
    input int unsigned           cycle,
    input port_e                 out_port,
    input logic [VC_W-1:0]       out_vc,
    input logic [FLIT_WIDTH-1:0] flit
  );
    /* verilator lint_off UNUSEDSIGNAL */
    hdr_t hdr;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [PKT_ID_W-1:0] pid;
    logic [Q_W-1:0]      qi;
    int unsigned         idx;

    hdr = hdr_t'(flit[FLIT_WIDTH-1 -: HDR_W]);
    pid = hdr.pkt_id;
    qi  = q_idx(out_port, out_vc);

    if ((hdr.ftype == HEAD) || (hdr.ftype == HEAD_TAIL)) begin
      if (ovc_active[qi]) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d HEAD on active out_port=%0d out_vc=%0d (open pkt_id=%0d)",
               pid, cycle, out_port, out_vc, ovc_pkt_id[qi]);
        err_count++;
        return;
      end
      if (!pkt_live[pid]) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d unexpected HEAD on out_port=%0d out_vc=%0d",
               pid, cycle, out_port, out_vc);
        err_count++;
        return;
      end
      if (pkt_open[pid]) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d duplicate HEAD while already open",
               pid, cycle);
        err_count++;
        return;
      end

      if (out_port != sb_pkt[pid].exp_port) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d expected port=%0d, got port=%0d",
               pid, cycle, sb_pkt[pid].exp_port, out_port);
        err_count++;
      end

      if (flit !== sb_pkt[pid].flits[0]) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d flit[0] expected=%h, got=%h",
               pid, cycle, sb_pkt[pid].flits[0], flit);
        err_count++;
      end

      if (hdr.ftype == HEAD_TAIL) begin
        if (sb_pkt[pid].len != 1) begin
          $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d expected flit_count=%0d, got=1",
                 pid, cycle, sb_pkt[pid].len);
          err_count++;
        end
        pkt_live[pid] = 1'b0;
        pkt_open[pid] = 1'b0;
      end else begin
        pkt_open[pid]   = 1'b1;
        ovc_active[qi]  = 1'b1;
        ovc_pkt_id[qi]  = pid;
        ovc_rx_idx[qi]  = 1;
      end
    end else begin
      // BODY or TAIL: verify out_vc continuity against open packet on (out_port, out_vc)
      if (!ovc_active[qi]) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d %s on inactive out_port=%0d out_vc=%0d",
               pid, cycle, (hdr.ftype == TAIL) ? "TAIL" : "BODY", out_port, out_vc);
        err_count++;
        return;
      end
      if (pid != ovc_pkt_id[qi]) begin
        $error("SCOREBOARD MISMATCH: cycle=%0d out_vc continuity mismatch on out_port=%0d out_vc=%0d (expected pkt_id=%0d, got pkt_id=%0d)",
               cycle, out_port, out_vc, ovc_pkt_id[qi], pid);
        err_count++;
        return;
      end

      idx = ovc_rx_idx[qi];
      if (idx >= sb_pkt[pid].len) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d extra flit (expected len=%0d)",
               pid, cycle, sb_pkt[pid].len);
        err_count++;
      end else if (flit !== sb_pkt[pid].flits[idx]) begin
        $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d flit[%0d] expected=%h, got=%h",
               pid, cycle, idx, sb_pkt[pid].flits[idx], flit);
        err_count++;
      end

      ovc_rx_idx[qi]++;

      if (hdr.ftype == TAIL) begin
        if (ovc_rx_idx[qi] != sb_pkt[pid].len) begin
          $error("SCOREBOARD MISMATCH: pkt_id=%0d cycle=%0d expected flit_count=%0d, got=%0d",
                 pid, cycle, sb_pkt[pid].len, ovc_rx_idx[qi]);
          err_count++;
        end
        ovc_active[qi] = 1'b0;
        ovc_rx_idx[qi] = 0;
        pkt_live[pid]  = 1'b0;
        pkt_open[pid]  = 1'b0;
      end
    end
  endtask

  // End-of-test check: every pushed packet must be delivered (V08 no_flit_lost)
  task automatic check_end_of_test(output bit ok);
    ok = (err_count == 0);
    for (int i = 0; i < int'(MAX_PKTS); i++) begin
      if (pkt_live[i]) begin
        ok = 1'b0;
        $error("SCOREBOARD FAIL: V08 no_flit_lost undelivered pkt_id=%0d", i);
      end
    end
  endtask

endmodule

`default_nettype wire
