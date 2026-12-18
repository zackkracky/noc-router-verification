// tb_generator: flit_txn + generator without the router. Per pattern: every txn legal, destination
// routes to dst_port under XY (s3, written here independently), source coords are the neighbour,
// pkt_ids unique, grammar per s2, and the pattern's shape holds.
`timescale 1ns/1ps
`default_nettype none
module tb_generator;
  import noc_pkg::*;
  localparam int unsigned XC = 3, YC = 3, N_TXN = 200;
  localparam int unsigned FW = DEF_FLIT_WIDTH, NV = 2;
  typedef flit_txn #(FW, NV) txn_t;

  function automatic port_e xy(input logic [COORD_W-1:0] x, input logic [COORD_W-1:0] y);
    return (int'(x) > XC) ? E : (int'(x) < XC) ? W : (int'(y) > YC) ? N : (int'(y) < YC) ? S : L;
  endfunction

  task automatic check(input pattern_e pat);
    generator #(FW, NV) g = new(XC, YC);
    txn_t        t;
    hdr_t        h;
    bit          seen [256];
    int unsigned to_hot = 0, not_hot = 0, per_dst [NUM_PORTS];
    g.run(N_TXN, pat);
    for (int p = 0; p < int'(NUM_PORTS); p++) per_dst[p] = 0;
    for (int p = 0; p < int'(NUM_PORTS); p++)
      while (g.mbx[p].try_get(t) != 0) begin
        if (!t.legal() || int'(t.src_port) != p) $fatal(1, "%s: illegal txn pkt_id=%0d", pat.name(), t.pkt_id);
        if (xy(t.dst_x, t.dst_y) != t.dst_port) $fatal(1, "%s: (%0d,%0d) does not route to %0d", pat.name(), t.dst_x, t.dst_y, t.dst_port);
        if (xy(t.src_x, t.src_y) != t.src_port) $fatal(1, "%s: src (%0d,%0d) is not neighbour %0d", pat.name(), t.src_x, t.src_y, t.src_port);
        if (seen[t.pkt_id]) $fatal(1, "%s: pkt_id %0d reused while outstanding", pat.name(), t.pkt_id);
        seen[t.pkt_id] = 1'b1;
        for (int i = 0; i < int'(t.len); i++) begin
          h = hdr_t'(t.flits[i][FW-1 -: HDR_W]);
          if (h.pkt_id != t.pkt_id || int'(h.flit_idx) != i || h.dst_x != t.dst_x || h.dst_y != t.dst_y ||
              h.src_x != t.src_x || h.src_y != t.src_y ||
              h.ftype != ((t.len == 1) ? HEAD_TAIL : (i == 0) ? HEAD : (i == int'(t.len) - 1) ? TAIL : BODY))
            $fatal(1, "%s: pkt_id=%0d flit %0d header wrong", pat.name(), t.pkt_id, i);
        end
        per_dst[t.dst_port]++;
        if (t.src_port != g.hot) begin
          if (t.dst_port == g.hot) to_hot++; else not_hot++;
        end
        if (pat == NEIGHBOUR && int'(t.dst_port) != (p + 1) % int'(NUM_PORTS)) $fatal(1, "NEIGHBOUR: %0d -> %0d", p, t.dst_port);
        if (pat == ADVERSARIAL && t.src_port != g.hot && t.dst_port != g.hot) $fatal(1, "ADVERSARIAL: missed hot port");
        g.release_id(t.pkt_id);
      end
    for (int p = 0; p < int'(NUM_PORTS); p++)
      if (pat == UNIFORM && per_dst[p] == 0) $fatal(1, "UNIFORM: no packet to port %0d", p);
    if (pat == HOTSPOT && (to_hot * 100 < 45 * (to_hot + not_hot) || to_hot * 100 > 80 * (to_hot + not_hot)))
      $fatal(1, "HOTSPOT: %0d of %0d to hot, expected 62.5%% (45-80%% band)", to_hot, to_hot + not_hot);
    $display("%s: %0d txns legal, %0d of %0d non-hot sources to hot port %0d", pat.name(), N_TXN, to_hot,
             to_hot + not_hot, g.hot);
  endtask

  initial begin
    check(UNIFORM);
    check(HOTSPOT);
    check(ADVERSARIAL);
    check(NEIGHBOUR);
    $display("TEST PASSED");
    $finish;
  end
endmodule
`default_nettype wire
