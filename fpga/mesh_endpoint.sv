//mesh_endpoint: packet source and checking sink for one router link; synthesizable, err is sticky
`default_nettype none
module mesh_endpoint
  import noc_pkg::*;
#(
  parameter int unsigned NUM_VCS      = DEF_NUM_VCS,
  parameter int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH,
  parameter port_e       SIDE         = L, //router port this endpoint drives; L is a local core, others a mesh edge
  parameter int unsigned RX           = 0, //coordinates of the router it is attached to
  parameter int unsigned RY           = 0,
  localparam int unsigned FLIT_WIDTH  = DEF_FLIT_WIDTH,
  localparam int unsigned VC_W        = vc_w(NUM_VCS),
  localparam int unsigned CNT_W       = cnt_w(BUFFER_DEPTH)
) (
  input  wire logic                  clk,
  input  wire logic                  rst_n,
  input  wire logic                  run,          //0: finish the open packet, then stop
  output logic [FLIT_WIDTH-1:0]      tx_flit,      //to router input
  output logic                       tx_valid,
  output logic [VC_W-1:0]            tx_vc,
  input  wire logic                  tx_credit_valid,
  input  wire logic [VC_W-1:0]       tx_credit_vc,
  input  wire logic [FLIT_WIDTH-1:0] rx_flit,      //from router output
  input  wire logic                  rx_valid,
  input  wire logic [VC_W-1:0]       rx_vc,
  output logic                       rx_credit_valid,
  output logic [VC_W-1:0]            rx_credit_vc,
  output logic                       err
);

  localparam int unsigned PAY_W = FLIT_WIDTH - HDR_W;
  typedef logic [COORD_W-1:0] coord_t;
  localparam coord_t XC = coord_t'(RX), YC = coord_t'(RY);
  localparam coord_t SX = coord_t'((SIDE == E) ? RX + 1 : (SIDE == W) ? RX - 1 : RX); //source address: the neighbour it stands in for
  localparam coord_t SY = coord_t'((SIDE == N) ? RY + 1 : (SIDE == S) ? RY - 1 : RY);

  function automatic logic [PAY_W-1:0] payload(input logic [HDR_W-1:0] h); //receiver recomputes it from the header
    return PAY_W'({~h[3:0], h ^ 30'h2A5A_C396});
  endfunction

  //source: random VC, length 1-4 and XY-legal destination, one packet at a time
  logic [31:0]                   lfsr;
  logic [NUM_VCS-1:0][CNT_W-1:0] credit;
  logic                          busy, send;
  logic [1:0]                    last_idx, idx;
  logic [VC_W-1:0]               vc;
  coord_t                        dx, dy, pick_x, pick_y;
  logic [PKT_ID_W-1:0]           pkt_id;
  hdr_t                          hdr;

  always_comb begin
    pick_x = lfsr[2:0];
    pick_y = lfsr[5:3];
    case (SIDE)
      E: if (pick_x > XC) pick_x = XC;                          //entered from the east: cannot turn back
      W: if (pick_x < XC) pick_x = XC;
      N: begin pick_x = XC; if (pick_y > YC) pick_y = YC; end  //Y travel: X is already resolved
      S: begin pick_x = XC; if (pick_y < YC) pick_y = YC; end
      default: if (pick_x == XC && pick_y == YC) pick_x = ~XC;  //local never sends to itself
    endcase
  end

  assign send         = busy && (credit[vc] != '0);
  assign hdr.ftype    = (last_idx == 0) ? HEAD_TAIL : (idx == 0) ? HEAD : (idx == last_idx) ? TAIL : BODY;
  assign hdr.dst_x    = dx;
  assign hdr.dst_y    = dy;
  assign hdr.src_x    = SX;
  assign hdr.src_y    = SY;
  assign hdr.pkt_id   = pkt_id;
  assign hdr.flit_idx = FLIT_IDX_W'(idx);

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      lfsr     <= 32'h1ACE_B00C ^ (32'(RX) << 20) ^ (32'(RY) << 12) ^ (32'(SIDE) << 4); //different stream per endpoint
      busy     <= 1'b0;
      last_idx <= '0;
      idx      <= '0;
      vc       <= '0;
      dx       <= '0;
      dy       <= '0;
      pkt_id   <= '0;
      tx_valid <= 1'b0;
      tx_vc    <= '0;
      tx_flit  <= '0;
      for (int unsigned v = 0; v < NUM_VCS; v++) credit[v] <= CNT_W'(BUFFER_DEPTH);
    end else begin
      lfsr     <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
      tx_valid <= send;
      tx_vc    <= vc;
      tx_flit  <= {hdr, payload(hdr)};
      if (!busy) begin
        busy     <= run && lfsr[6];                             //random gap between packets
        last_idx <= lfsr[8:7];
        vc       <= (32'(lfsr[10:9]) < NUM_VCS) ? VC_W'(lfsr[10:9]) : '0;
        dx       <= pick_x;
        dy       <= pick_y;
        idx      <= '0;
      end else if (send) begin
        idx <= idx + 2'd1;
        if (idx == last_idx) begin
          busy   <= 1'b0;
          pkt_id <= pkt_id + PKT_ID_W'(1);
        end
      end
      for (int unsigned v = 0; v < NUM_VCS; v++)
        credit[v] <= credit[v] + CNT_W'(tx_credit_valid && tx_credit_vc == VC_W'(v)) - CNT_W'(send && vc == VC_W'(v));
    end
  end

  //sink: returns every credit next cycle, checks payload, exit port and per-VC packet order
  hdr_t                                rh;
  hdr_t [NUM_VCS-1:0]                  want;                    //next header expected on an open VC, ftype unused
  logic [NUM_VCS-1:0]                  open;
  logic                                is_head, is_last, bad_pay, bad_exit, bad_seq;

  assign rh      = hdr_t'(rx_flit[FLIT_WIDTH-1 -: HDR_W]);
  assign is_head = (rh.ftype == HEAD) || (rh.ftype == HEAD_TAIL);
  assign is_last = (rh.ftype == TAIL) || (rh.ftype == HEAD_TAIL);

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      rx_credit_valid <= 1'b0;
      rx_credit_vc    <= '0;
      open            <= '0;
      want            <= '0;
      bad_pay         <= 1'b0;
      bad_exit        <= 1'b0;
      bad_seq         <= 1'b0;
      err             <= 1'b0;
    end else begin
      rx_credit_valid <= rx_valid;
      rx_credit_vc    <= rx_vc;
      bad_pay         <= rx_valid && (rx_flit[PAY_W-1:0] != payload(rh));
      bad_exit        <= rx_valid && ((SIDE == E) ? !(rh.dst_x > XC) :
                                      (SIDE == W) ? !(rh.dst_x < XC) :
                                      (SIDE == N) ? !(rh.dst_x == XC && rh.dst_y > YC) :
                                      (SIDE == S) ? !(rh.dst_x == XC && rh.dst_y < YC) :
                                                    !(rh.dst_x == XC && rh.dst_y == YC));
      bad_seq         <= rx_valid && (is_head ? (open[rx_vc] || rh.flit_idx != '0)
                                              : (!open[rx_vc] || rh[HDR_W-FTYPE_W-1:0] != want[rx_vc][HDR_W-FTYPE_W-1:0]));
      err             <= err || bad_pay || bad_exit || bad_seq;
      if (rx_valid) begin
        open[rx_vc]          <= !is_last;
        want[rx_vc]          <= rh;
        want[rx_vc].flit_idx <= rh.flit_idx + FLIT_IDX_W'(1);
      end
    end
  end

endmodule
`default_nettype wire
