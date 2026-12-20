// flit_txn: one packet for the single-router random env (INTERFACE s2, s3, s9).
// Fields are picked with $urandom_range, then legal() checks them: Verilator 5.020 ignores
// constraint blocks (CONSTRAINTIGN) and randomize() still returns 1, so rand/constraint is not used.
class flit_txn #(
  parameter int unsigned FLIT_WIDTH = 64,
  parameter int unsigned NUM_VCS    = 2
);
  localparam int unsigned PAY_W = FLIT_WIDTH - noc_pkg::HDR_W;
  typedef logic [FLIT_WIDTH-1:0] flit_t;

  noc_pkg::port_e                src_port, dst_port;
  logic [noc_pkg::COORD_W-1:0]   dst_x, dst_y, src_x, src_y;
  int unsigned                   vc, len;
  logic [noc_pkg::PKT_ID_W-1:0]  pkt_id;
  flit_t                         flits[$];

  // Destination that leaves router (xc,yc) on dst (s3 table); src = upstream neighbour of src port.
  function void pick(input noc_pkg::port_e src, input noc_pkg::port_e dst,
                     input int unsigned xc, input int unsigned yc,
                     input logic [noc_pkg::PKT_ID_W-1:0] id);
    localparam int unsigned CW    = noc_pkg::COORD_W;
    localparam int unsigned MAX_C = (1 << CW) - 1;     //top mesh coordinate
    src_port = src; dst_port = dst; pkt_id = id;
    dst_x = CW'(xc); dst_y = CW'(yc);
    case (dst)
      noc_pkg::E: begin dst_x = CW'($urandom_range(MAX_C, xc + 1)); dst_y = CW'($urandom_range(MAX_C, 0)); end
      noc_pkg::W: begin dst_x = CW'($urandom_range(xc - 1, 0)); dst_y = CW'($urandom_range(MAX_C, 0)); end
      noc_pkg::N: dst_y = CW'($urandom_range(MAX_C, yc + 1));
      noc_pkg::S: dst_y = CW'($urandom_range(yc - 1, 0));
      default: ;
    endcase
    src_x = CW'(xc); src_y = CW'(yc);
    case (src)
      noc_pkg::N: src_y = CW'(yc + 1);
      noc_pkg::E: src_x = CW'(xc + 1);
      noc_pkg::S: src_y = CW'(yc - 1);
      noc_pkg::W: src_x = CW'(xc - 1);
      default: ;
    endcase
    vc  = $urandom_range(NUM_VCS - 1, 0);
    len = $urandom_range(8, 1);
    build();
  endfunction

  // s2 grammar: HEAD BODY* TAIL, or one HEAD_TAIL; flit_idx = position; random payload
  function void build();
    noc_pkg::hdr_t h;
    flits.delete();                                    //queues can persist between calls in Verilator
    for (int unsigned i = 0; i < len; i++) begin
      h.ftype    = (len == 1) ? noc_pkg::HEAD_TAIL : (i == 0) ? noc_pkg::HEAD :
                   (i == len - 1) ? noc_pkg::TAIL : noc_pkg::BODY;
      h.dst_x    = dst_x;  h.dst_y = dst_y;
      h.src_x    = src_x;  h.src_y = src_y;
      h.pkt_id   = pkt_id;
      h.flit_idx = noc_pkg::FLIT_IDX_W'(i);
      flits.push_back({h, PAY_W'({$urandom, $urandom})});
    end
  endfunction

  // Legal-destination rule for the single-router profile: no same-port pairs (s3, s9)
  function bit legal();
    return (dst_port != src_port) && (len >= 1) && (len <= 8) && (vc < NUM_VCS) &&
           (flits.size() == int'(len));
  endfunction
endclass
