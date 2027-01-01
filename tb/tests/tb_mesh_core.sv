//tb_mesh_core: 3x3 self-testing mesh (fpga/); random XY-legal traffic from 21 endpoints, then drain: no endpoint error, every flit sent is received
`timescale 1ns/1ps
`default_nettype none
module tb_mesh_core #(
  parameter int unsigned NUM_VCS      = 2,
  parameter int unsigned BUFFER_DEPTH = 4
);
  localparam int unsigned CYCLES = 20000;

  logic clk, rst_n, run, err, active;
  int unsigned toggles;

  mesh_core #(.NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH)) dut (.clk (clk), .rst_n (rst_n), .run (run), .err (err), .active (active));

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  logic active_q;
  always_ff @(posedge clk) begin
    active_q <= active;
    toggles  <= rst_n ? toggles + 32'(active != active_q) : 0;
  end

  initial begin
    int unsigned s, q, n, seed;
    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    rst_n = 1'b0;
    run   = 1'b0;
    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    repeat (seed * 37 % 1000) @(negedge clk); //the LFSRs free-run, so the seed moves every endpoint to other traffic
    run = 1'b1;
    repeat (CYCLES) @(negedge clk);
    run = 1'b0;
    repeat (2000) @(negedge clk); //drain
    s = 0;
    q = 0;
    n = 0;
    for (int r = 0; r < 9; r++)
      for (int p = 0; p < 5; p++) begin
        s += dut.sim_sent[r][p];
        q += dut.sim_recv[r][p];
        if (dut.sim_sent[r][p] >= 100 && dut.sim_recv[r][p] >= 100) n++;
      end
    if (err)           $fatal(1, "an endpoint reported a payload, exit port or order error");
    if (n != 21)       $fatal(1, "%0d of 21 endpoints both sent and received", n);
    if (s != q)        $fatal(1, "sent %0d flits, received %0d", s, q);
    if (toggles < 100) $fatal(1, "active output did not toggle");
    $display("%0d VCs depth %0d: %0d flits sent and received, no errors", NUM_VCS, BUFFER_DEPTH, s);
    $display("TEST PASSED");
    $finish;
  end
endmodule
`default_nettype wire
