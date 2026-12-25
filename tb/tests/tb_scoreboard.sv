//tb_scoreboard: scoreboard self-test; XY reference, interleaved VCs, HEAD_TAIL; +neg_* plusargs are the make neg expected-fail cases
`default_nettype none

module tb_scoreboard;
  import noc_pkg::*;

  localparam int unsigned FLIT_W = DEF_FLIT_WIDTH;
  localparam int unsigned NVCS   = DEF_NUM_VCS;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  initial forever #5 clk = ~clk;

  scoreboard #(
    .FLIT_WIDTH(FLIT_W),
    .NUM_VCS   (NVCS),
    .X_COORD   (3),
    .Y_COORD   (3)
  ) dut (.*);

  function automatic logic [FLIT_W-1:0] mk_flit(
    input ftype_e                ft,
    input logic [COORD_W-1:0]    dx,
    input logic [COORD_W-1:0]    dy,
    input logic [PKT_ID_W-1:0]   pid,
    input logic [FLIT_IDX_W-1:0] fidx,
    input logic [FLIT_W-HDR_W-1:0] pay
  );
    hdr_t h;
    h = '{ftype: ft, dst_x: dx, dst_y: dy, src_x: 3'd3, src_y: 3'd3, pkt_id: pid, flit_idx: fidx};
    return {h, pay};
  endfunction

  initial begin
    logic [FLIT_W-1:0] q1[$], q2[$];
    bit ok;

    // Reset pulses rst_n low -> always @(posedge clk) calls flush() automatically
    repeat (2) @(posedge clk);
    rst_n = 1'b1;
    @(posedge clk);

    if ($test$plusargs("neg_wrong_port")) begin
      q1.push_back(mk_flit(HEAD_TAIL, 3'd3, 3'd5, 8'd10, 8'd0, 34'hAA)); // expects N
      dut.push_sent_pkt(q1);
      dut.check_egress_flit(10, S, 1'b0, q1[0]); // wrong port S
      dut.check_end_of_test(ok);
      if (!ok) $fatal(1, "neg_wrong_port caught");
      $finish;
    end

    if ($test$plusargs("neg_bad_payload")) begin
      q1.push_back(mk_flit(HEAD, 3'd3, 3'd5, 8'd11, 8'd0, 34'h11));
      q1.push_back(mk_flit(TAIL, 3'd3, 3'd5, 8'd11, 8'd1, 34'h22));
      dut.push_sent_pkt(q1);
      dut.check_egress_flit(10, N, 1'b0, q1[0]);
      dut.check_egress_flit(11, N, 1'b0, mk_flit(TAIL, 3'd3, 3'd5, 8'd11, 8'd1, 34'hFF)); // corrupted
      dut.check_end_of_test(ok);
      if (!ok) $fatal(1, "neg_bad_payload caught");
      $finish;
    end

    if ($test$plusargs("neg_dropped_tail")) begin
      q1.push_back(mk_flit(HEAD, 3'd3, 3'd5, 8'd12, 8'd0, 34'h11));
      q1.push_back(mk_flit(TAIL, 3'd3, 3'd5, 8'd12, 8'd1, 34'h22));
      dut.push_sent_pkt(q1);
      dut.check_egress_flit(10, N, 1'b0, q1[0]); // TAIL never arrives
      dut.check_end_of_test(ok);
      if (!ok) $fatal(1, "neg_dropped_tail caught");
      $finish;
    end

    if ($test$plusargs("neg_extra_flit")) begin
      q1.push_back(mk_flit(HEAD, 3'd3, 3'd5, 8'd13, 8'd0, 34'h11));
      q1.push_back(mk_flit(BODY, 3'd3, 3'd5, 8'd13, 8'd1, 34'h22));
      q1.push_back(mk_flit(TAIL, 3'd3, 3'd5, 8'd13, 8'd2, 34'h33));
      dut.push_sent_pkt(q1);                                                 //well-formed H,B,T
      dut.check_egress_flit(10, N, 1'b0, q1[0]);
      dut.check_egress_flit(11, N, 1'b0, q1[1]);
      dut.check_egress_flit(12, N, 1'b0, q1[1]);                             //duplicated BODY
      dut.check_egress_flit(13, N, 1'b0, q1[2]);                             //TAIL arrives as a 4th flit
      dut.check_end_of_test(ok);
      if (!ok) $fatal(1, "neg_extra_flit caught");
      $finish;
    end

    if ($test$plusargs("neg_malformed_pkt")) begin
      q1.push_back(mk_flit(HEAD, 3'd3, 3'd5, 8'd15, 8'd0, 34'h11));
      q1.push_back(mk_flit(BODY, 3'd3, 3'd5, 8'd15, 8'd1, 34'h22));         //no TAIL
      dut.push_sent_pkt(q1);
      dut.check_end_of_test(ok);
      if (!ok) $fatal(1, "neg_malformed_pkt caught");
      $finish;
    end

    if ($test$plusargs("neg_reused_pkt_id")) begin
      q1.push_back(mk_flit(HEAD_TAIL, 3'd3, 3'd5, 8'd14, 8'd0, 34'h11));
      dut.push_sent_pkt(q1);
      dut.push_sent_pkt(q1); // duplicate live pkt_id
      dut.check_end_of_test(ok);
      if (!ok) $fatal(1, "neg_reused_pkt_id caught");
      $finish;
    end

    // Positive tests
    // 1. XY expected_port across all 5 directions from (3,3)
    assert (dut.expected_port(3'd4, 3'd3) == E) else $fatal(1, "XY E failed");
    assert (dut.expected_port(3'd2, 3'd3) == W) else $fatal(1, "XY W failed");
    assert (dut.expected_port(3'd3, 3'd4) == N) else $fatal(1, "XY N failed");
    assert (dut.expected_port(3'd3, 3'd2) == S) else $fatal(1, "XY S failed");
    assert (dut.expected_port(3'd3, 3'd3) == L) else $fatal(1, "XY L failed");

    // 2. Interleaved packets on same output port N, different out_vcs (0 and 1)
    q1.delete();
    q1.push_back(mk_flit(HEAD, 3'd3, 3'd5, 8'd1, 8'd0, 34'h11));
    q1.push_back(mk_flit(BODY, 3'd3, 3'd5, 8'd1, 8'd1, 34'h22));
    q1.push_back(mk_flit(TAIL, 3'd3, 3'd5, 8'd1, 8'd2, 34'h33));

    q2.delete();
    q2.push_back(mk_flit(HEAD, 3'd3, 3'd6, 8'd2, 8'd0, 34'h44));
    q2.push_back(mk_flit(TAIL, 3'd3, 3'd6, 8'd2, 8'd1, 34'h55));

    dut.push_sent_pkt(q1);
    dut.push_sent_pkt(q2);
    dut.check_egress_flit(10, N, 1'b0, q1[0]);
    dut.check_egress_flit(11, N, 1'b1, q2[0]);
    dut.check_egress_flit(12, N, 1'b0, q1[1]);
    dut.check_egress_flit(13, N, 1'b1, q2[1]);
    dut.check_egress_flit(14, N, 1'b0, q1[2]);

    // 3. Single-flit HEAD_TAIL packet -> E
    q1.delete();
    q1.push_back(mk_flit(HEAD_TAIL, 3'd6, 3'd1, 8'd3, 8'd0, 34'h66));
    dut.push_sent_pkt(q1);
    dut.check_egress_flit(20, E, 1'b1, q1[0]);

    dut.check_end_of_test(ok);
    if (!ok) $fatal(1, "Scoreboard end-of-test failed");

    $display("TEST PASSED");
    $finish;
  end
endmodule

`default_nettype wire
