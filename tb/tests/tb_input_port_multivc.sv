//tb_input_port_multivc: input_port at NUM_VCS VCs; T1 one packet per VC end to end, T2 two HEADs contend for the shared route unit (s3), rr rotation checked
`timescale 1ns/1ps
`default_nettype none

module tb_input_port_multivc #(
    parameter int unsigned NUM_VCS = 2
);
    import noc_pkg::*;

    localparam int unsigned FLIT_WIDTH   = DEF_FLIT_WIDTH;
    localparam int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH;
    localparam int unsigned VC_W         = vc_w(NUM_VCS);
    localparam int unsigned CNT_W        = cnt_w(BUFFER_DEPTH);
    localparam int unsigned PAY_W        = FLIT_WIDTH - HDR_W;
    localparam int unsigned XC = 3, YC = 3;                                    //router position

    logic clk = 1'b0, rst_n = 1'b0;
    logic [FLIT_WIDTH-1:0] in_flit;
    logic                  in_flit_valid;
    logic [VC_W-1:0]       in_flit_vc;
    logic [NUM_PORTS-1:0][NUM_VCS-1:0]            ocredit_avail;
    logic [NUM_PORTS-1:0][NUM_VCS-1:0][CNT_W-1:0] ocredit_count;
    logic [NUM_VCS-1:0]                  va_req, va_grant, va_release;
    logic [NUM_VCS-1:0][PORT_W-1:0]      va_out_port;
    logic [NUM_VCS-1:0][VC_W-1:0]        va_out_vc;
    logic [NUM_VCS-1:0]                  sa_req, sa_grant;
    logic [NUM_VCS-1:0][PORT_W-1:0]      sa_out_port;
    logic [NUM_VCS-1:0][VC_W-1:0]        sa_out_vc;
    logic [NUM_VCS-1:0][FLIT_WIDTH-1:0]  sa_flit;
    logic                                in_credit_valid;
    logic [VC_W-1:0]                     in_credit_vc;

    always #5 clk <= ~clk;

    input_port #(
        .FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH),
        .X_COORD (XC), .Y_COORD (YC), .ROUTE_ALGO ("XY"), .IN_PORT (int'(L))
    ) dut (.*);

    function automatic logic [FLIT_WIDTH-1:0] mk(input ftype_e ft, input logic [COORD_W-1:0] dx, dy,
                                                  input logic [PKT_ID_W-1:0] id, input logic [FLIT_IDX_W-1:0] idx);
        hdr_t h = '{ftype: ft, dst_x: dx, dst_y: dy, src_x: 3'd0, src_y: 3'd0, pkt_id: id, flit_idx: idx};
        return {h, PAY_W'({id, idx})};
    endfunction

    function automatic port_e xy(input int dx, dy);                            //reference route for (XC,YC)
        return (dx > XC) ? E : (dx < XC) ? W : (dy > YC) ? N : (dy < YC) ? S : L;
    endfunction

    task automatic push(input logic [VC_W-1:0] vc, input logic [FLIT_WIDTH-1:0] f);         //one flit, written at the next posedge
        in_flit = f; in_flit_vc = vc; in_flit_valid = 1'b1;
        @(negedge clk);
        in_flit_valid = 1'b0;
    endtask

    task automatic wait_state(input int vc, input vc_state_e s, input int max_cyc);
        for (int i = 0; i < max_cyc; i++) begin
            if (dut.state[vc] == s) return;
            @(negedge clk);
        end
        $fatal(1, "VC%0d did not reach %s within %0d cycles", vc, s.name(), max_cyc);
    endtask

    task automatic grant_va(input int vc, input logic [VC_W-1:0] ovc);                       //one-cycle VA grant
        if (va_req[vc] !== 1'b1) $fatal(1, "VC%0d: VA grant without va_req", vc);
        va_out_vc[vc] = ovc; va_grant[vc] = 1'b1;
        @(negedge clk);
        va_grant[vc] = 1'b0;
    endtask

    task automatic grant_sa(input int vc, input bit expect_release);             //one-cycle SA grant, checks release + credit
        if (sa_req[vc] !== 1'b1) $fatal(1, "VC%0d: SA grant without sa_req", vc);
        sa_grant[vc] = 1'b1;
        #1 if (va_release[vc] !== expect_release) $fatal(1, "VC%0d: va_release=%b, expected %b", vc, va_release[vc], expect_release);
        @(negedge clk);
        sa_grant[vc] = 1'b0;
        if (in_credit_valid !== 1'b1 || in_credit_vc !== VC_W'(vc)) $fatal(1, "VC%0d: no registered credit after dequeue", vc);
    endtask

    int dst_x [5] = '{4, 2, 3, 3, 3};                                         //E, W, N, S, L from (3,3)
    int dst_y [5] = '{3, 3, 4, 2, 3};

    //T2: VC a dequeues its TAIL at the edge VC b's HEAD is written, so both HEADs become visible in the same cycle.
    //VC a routed last, so a round-robin route arbiter must pick b; swapping a/b in round 2 shows no fixed priority.
    task automatic contend(input int a, input int b, input int round);
        push(VC_W'(a), mk(HEAD, 3'd4, 3'd3, PKT_ID_W'(40 + round), 8'd0));
        wait_state(a, WAIT_VC, 4); grant_va(a, '0);
        grant_sa(a, 1'b0);                                                     //HEAD out, VC a stays ACTIVE
        push(VC_W'(a), mk(TAIL, 3'd4, 3'd3, PKT_ID_W'(40 + round), 8'd1));
        push(VC_W'(a), mk(HEAD_TAIL, 3'd2, 3'd3, PKT_ID_W'(50 + round), 8'd0));  //queued behind the TAIL, routes W
        sa_grant[a] = 1'b1;                                                    //TAIL dequeue at Ek ...
        in_flit = mk(HEAD_TAIL, 3'd3, 3'd4, PKT_ID_W'(60 + round), 8'd0);      //... VC b HEAD written at Ek, routes N
        in_flit_vc = VC_W'(b); in_flit_valid = 1'b1;
        @(negedge clk);
        sa_grant[a] = 1'b0; in_flit_valid = 1'b0;
        if (dut.state[a] != IDLE || dut.state[b] != IDLE) $fatal(1, "C(k+1): both VCs must be IDLE with HEAD visible");
        @(negedge clk);                                                        //Ek+1: both enter ROUTING
        if (dut.state[a] != ROUTING || dut.state[b] != ROUTING) $fatal(1, "C(k+2): both VCs must be ROUTING");
        if (dut.route_req[a] !== 1'b1 || dut.route_req[b] !== 1'b1) $fatal(1, "route_req=%b, expected VC%0d and VC%0d", dut.route_req, a, b);
        @(negedge clk);                                                        //Ek+2: exactly one route commits
        if (dut.state[b] != WAIT_VC) $fatal(1, "round %0d: VC%0d (not served last) must win the route unit", round, b);
        if (dut.state[a] != ROUTING) $fatal(1, "round %0d: loser VC%0d must stay in ROUTING", round, a);
        @(negedge clk);                                                        //Ek+3: loser commits
        if (dut.state[a] != WAIT_VC) $fatal(1, "C(k+4): loser VC%0d must commit next cycle", a);
        if (va_out_port[a] !== PORT_W'(W) || va_out_port[b] !== PORT_W'(N)) $fatal(1, "contention corrupted a route: %0d %0d", va_out_port[a], va_out_port[b]);
        grant_va(a, '0); grant_va(b, VC_W'(1));
        grant_sa(a, 1'b1); grant_sa(b, 1'b1);
        @(negedge clk);
    endtask

    initial begin
        in_flit = '0; in_flit_valid = 1'b0; in_flit_vc = '0;
        ocredit_avail = '1; ocredit_count = '0;                                //credit everywhere: SA gated only by sa_grant
        va_grant = '0; va_out_vc = '0; sa_grant = '0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        //T1: one HEAD_TAIL per VC, serial, each to a different port; independent VA/SA and release
        for (int v = 0; v < int'(NUM_VCS); v++) push(VC_W'(v), mk(HEAD_TAIL, COORD_W'(dst_x[v % 5]), COORD_W'(dst_y[v % 5]), PKT_ID_W'(v), 8'd0));
        for (int v = 0; v < int'(NUM_VCS); v++) begin
            wait_state(v, WAIT_VC, 6);
            if (va_out_port[v] !== PORT_W'(xy(dst_x[v % 5], dst_y[v % 5]))) $fatal(1, "T1 VC%0d: route %0d", v, va_out_port[v]);
        end
        for (int v = 0; v < int'(NUM_VCS); v++) grant_va(v, VC_W'((v + 1) % int'(NUM_VCS)));
        for (int v = 0; v < int'(NUM_VCS); v++) begin
            if (sa_out_vc[v] !== VC_W'((v + 1) % int'(NUM_VCS))) $fatal(1, "T1 VC%0d: held VC lost", v);
            if (sa_flit[v] !== mk(HEAD_TAIL, COORD_W'(dst_x[v % 5]), COORD_W'(dst_y[v % 5]), PKT_ID_W'(v), 8'd0)) $fatal(1, "T1 VC%0d: flit corrupted", v);
            if (sa_out_port[v] !== va_out_port[v]) $fatal(1, "T1 VC%0d: SA port differs from routed port", v);
        end
        for (int v = 0; v < int'(NUM_VCS); v++) grant_sa(v, 1'b1);
        @(negedge clk);
        if (va_req !== '0 || sa_req !== '0) $fatal(1, "T1: all VCs must be idle");
        $display("T1: %0d VCs routed, allocated and released independently", NUM_VCS);

        if (NUM_VCS >= 2) begin
            contend(0, 1, 0);
            contend(1, 0, 1);
            $display("T2: two-HEAD route-unit contention, one commit per cycle, winner rotates (VC1 then VC0)");
        end

        $display("TEST PASSED");
        $finish;
    end

    initial begin
        #5000;
        $fatal(1, "TEST TIMEOUT");
    end

    string dumpfile;
    initial begin                                                              //waves only with +dumpfile= (WAVES=1)
        if ($value$plusargs("dumpfile=%s", dumpfile)) begin
            $dumpfile(dumpfile);
            $dumpvars(0, tb_input_port_multivc);
        end
    end

endmodule

`default_nettype wire
