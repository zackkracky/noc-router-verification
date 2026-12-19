// generator: n packets under one traffic pattern, one mailbox per source port.
// pkt_id is global across ports and never reused while outstanding (INTERFACE s9).
typedef enum int unsigned {UNIFORM, HOTSPOT, ADVERSARIAL, NEIGHBOUR} pattern_e;

class generator #(
  parameter int unsigned FLIT_WIDTH = 64,
  parameter int unsigned NUM_VCS    = 2
);
  typedef flit_txn #(FLIT_WIDTH, NUM_VCS) txn_t;
  localparam int unsigned N_IDS = 1 << noc_pkg::PKT_ID_W;

  // Handle arrays are sized 2**PORT_W (8, ports 0..4 used): Verilator 5.020 emits a broken bounds
  // check (": 0U" for a null handle) when a 3-bit port index can exceed the array.
  mailbox #(txn_t) mbx [1 << noc_pkg::PORT_W];
  bit              id_busy [N_IDS];                    //set at issue, cleared by release()
  event            released;
  int unsigned     id_waits;                           //times run() blocked on an outstanding pkt_id
  int unsigned     xc, yc;
  noc_pkg::port_e  hot;                                //HOTSPOT / ADVERSARIAL target

  function new(input int unsigned x, input int unsigned y);
    xc = x; yc = y; id_waits = 0;
    for (int p = 0; p < int'(noc_pkg::NUM_PORTS); p++) mbx[p] = new();
  endfunction

  // UNIFORM: any of the 4 other ports. HOTSPOT: hot with p=1/2, else uniform.
  // ADVERSARIAL: every source to hot. NEIGHBOUR: fixed src -> src+1. Source == hot falls back to uniform.
  function noc_pkg::port_e pick_dst(input pattern_e pat, input noc_pkg::port_e src);
    noc_pkg::port_e d;
    case (pat)
      NEIGHBOUR:   return noc_pkg::port_e'((int'(src) + 1) % int'(noc_pkg::NUM_PORTS));
      HOTSPOT:     if (src != hot && $urandom_range(1, 0) == 1) return hot;
      ADVERSARIAL: if (src != hot) return hot;
      default: ;
    endcase
    do d = noc_pkg::port_e'($urandom_range(noc_pkg::NUM_PORTS - 1, 0)); while (d == src);
    return d;
  endfunction

  function void release_id(input logic [noc_pkg::PKT_ID_W-1:0] id);
    id_busy[id] = 1'b0;
    -> released;
  endfunction

  task run(input int unsigned n, input pattern_e pat);
    int unsigned id = 0;
    hot = noc_pkg::port_e'($urandom_range(noc_pkg::NUM_PORTS - 1, 0));
    for (int unsigned k = 0; k < n; k++) begin
      txn_t t = new();
      noc_pkg::port_e src = noc_pkg::port_e'($urandom_range(noc_pkg::NUM_PORTS - 1, 0));
      if (id_busy[id]) id_waits++;
      while (id_busy[id]) @(released);                 //wait: 256 IDs outstanding
      id_busy[id] = 1'b1;
      t.pick(src, pick_dst(pat, src), xc, yc, noc_pkg::PKT_ID_W'(id));
      if (!t.legal()) $fatal(1, "generator: illegal txn pkt_id=%0d src=%0d dst=%0d", id, src, t.dst_port);
      mbx[src].put(t);
      id = (id + 1) % N_IDS;
    end
  endtask
endclass
