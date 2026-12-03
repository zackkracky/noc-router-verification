`timescale 1ns/1ps

module tb_vc_allocator #(
    parameter int NUM_VCS_T = noc_pkg::DEF_NUM_VCS
);

    import noc_pkg::*;

    localparam int VC_W_T = vc_w(NUM_VCS_T);

    logic clk;
    logic rst_n;

    logic [NUM_PORTS-1:0][NUM_VCS_T-1:0] va_req;
    logic [NUM_PORTS-1:0][NUM_VCS_T-1:0][PORT_W-1:0] va_out_port;
    logic [NUM_PORTS-1:0][NUM_VCS_T-1:0] va_release;

    logic [NUM_PORTS-1:0][NUM_VCS_T-1:0] va_grant;
    logic [NUM_PORTS-1:0][NUM_VCS_T-1:0][VC_W_T-1:0] va_out_vc;
    logic [NUM_PORTS-1:0][NUM_VCS_T-1:0] ovc_free;

    int errors = 0;

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    vc_allocator #(
        .NUM_VCS(NUM_VCS_T)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .va_req(va_req),
        .va_out_port(va_out_port),
        .va_release(va_release),
        .va_grant(va_grant),
        .va_out_vc(va_out_vc),
        .ovc_free(ovc_free)
    );

    task automatic check(input logic condition, input string message);
        if ((^va_out_vc) === 1'bx) begin
            errors++;
            $display("FAIL: va_out_vc contains unknown bits");
        end

        if (condition !== 1'b1) begin
            errors++;
            $display("FAIL: %s", message);
        end else begin
            $display("PASS: %s", message);
        end
    endtask

    task automatic reset_dut;
        @(negedge clk);
        rst_n = 0;
        va_req = '0;
        va_release = '0;
        va_out_port = '0;

        repeat (2) @(posedge clk);
        #1;
        check(&ovc_free, "reset makes every output VC free");

        @(negedge clk);
        rst_n = 1;
        #1;
    endtask

    initial begin
        rst_n = 0;
        va_req = '0;
        va_release = '0;
        va_out_port = '0;

        reset_dut();

        // Test 1: one requester receives an allocation.
        @(negedge clk);
        va_req[0][0] = 1;
        va_out_port[0][0] = PORT_W'(1);
        #1;

        check(va_grant[0][0], "single requester receives grant");
        check(va_out_vc[0][0] == VC_W_T'(0),
              "first free output VC is selected");

        @(posedge clk);
        #1;
        check(!ovc_free[1][0], "allocated output VC becomes busy");

        // Test 2: allocated input VC cannot receive another grant.
        #1;
        check(!va_grant[0][0], "active input VC is not granted again");

        // Test 3: another requester can use the remaining output VC.
        @(negedge clk);
        va_req[1][0] = 1;
        va_out_port[1][0] = PORT_W'(1);
        #1;

        check(va_grant[1][0],
              "second requester receives remaining free VC");
        check(va_out_vc[1][0] == VC_W_T'(1),
              "second requester receives output VC 1");

        @(posedge clk);
        #1;
        check(!ovc_free[1][1], "second output VC becomes busy");

        // Test 4: release frees the original allocation.
        @(negedge clk);
        va_release[0][0] = 1;
        #1;
        check(!ovc_free[1][0],
              "release does not free VC before clock edge");

        @(posedge clk);
        #1;
        check(ovc_free[1][0],
              "release frees output VC after clock edge");

        @(negedge clk);
        va_release[0][0] = 0;
        va_release[1][0] = 1;

        @(posedge clk);
        #1;
        check(ovc_free[1][1],
              "second allocation can also be released");

        // Test 5: two simultaneous requesters can receive
        // two different free output VCs in the same cycle.
        reset_dut();

        @(negedge clk);
        va_req[0][0] = 1;
        va_req[1][0] = 1;
        va_out_port[0][0] = PORT_W'(2);
        va_out_port[1][0] = PORT_W'(2);
        #1;

        check($countones(va_grant) == 2,
              "two simultaneous contenders receive two grants");

        check(va_grant[0][0] && va_grant[1][0],
              "both simultaneous requesters receive grants");

        check(va_out_vc[0][0] != va_out_vc[1][0],
              "simultaneous requesters receive distinct output VCs");

        check(
            ((va_out_vc[0][0] == VC_W_T'(0)) &&
             (va_out_vc[1][0] == VC_W_T'(1))) ||
            ((va_out_vc[0][0] == VC_W_T'(1)) &&
             (va_out_vc[1][0] == VC_W_T'(0))),
            "both free output VCs are allocated"
        );

        @(posedge clk);
        #1;

        check(!ovc_free[2][0] && !ovc_free[2][1],
              "both output VCs become busy after simultaneous allocation");

        check($countones(va_grant) == 0,
              "allocated input VCs are not granted again");

        // Test 6: round-robin fairness for one output VC.
        // Keep output VC 1 occupied so only output VC 0 arbitrates.
        reset_dut();

        @(negedge clk);
        va_req[4][1] = 1;
        va_out_port[4][1] = PORT_W'(2);
        #1;

        check(va_grant[4][1] &&
              va_out_vc[4][1] == VC_W_T'(0),
              "fairness setup allocates output VC 0");

        @(posedge clk);
        #1;

        @(negedge clk);
        va_req[4][0] = 1;
        va_out_port[4][0] = PORT_W'(2);
        #1;

        check(va_grant[4][0] &&
              va_out_vc[4][0] == VC_W_T'(1),
              "fairness setup reserves output VC 1");

        @(posedge clk);
        #1;

        // Reserve higher-numbered output VCs while VC 0 is still busy.
        // Use separate input VCs on port 3 for these reservations.
        for (int vc = 2; vc < NUM_VCS_T; vc++) begin
            int reserve_input_vc;
            reserve_input_vc = vc - 2;

            va_req[3][reserve_input_vc] = 1;
            va_out_port[3][reserve_input_vc] = PORT_W'(2);
            #1;

            check(va_grant[3][reserve_input_vc] &&
                  (va_out_vc[3][reserve_input_vc] == VC_W_T'(vc)),
                  $sformatf("fairness setup reserves output VC %0d", vc));

            @(posedge clk);
            #1;

            @(negedge clk);
            va_req[3][reserve_input_vc] = 0;
        end

        // Now release VC 0, leaving it as the only free output VC.
        va_req[4][1] = 0;
        va_release[4][1] = 1;

        @(posedge clk);
        #1;

        check(ovc_free[2][0],
              "output VC 0 is free for fairness test");

        for (int vc = 1; vc < NUM_VCS_T; vc++) begin
            check(!ovc_free[2][vc],
                  $sformatf("output VC %0d is reserved for fairness test", vc));
        end

        @(negedge clk);
        va_release[4][1] = 0;
        va_req[0][0] = 1;

        va_req[1][0] = 1;
        va_req[2][0] = 1;
        va_out_port[0][0] = PORT_W'(2);
        va_out_port[1][0] = PORT_W'(2);
        va_out_port[2][0] = PORT_W'(2);

        // Check the round-robin order while only output VC 0 is free.
        for (int k = 0; k < 4; k++) begin
            int expected_port;

            case (k)
                0: expected_port = 0;
                1: expected_port = 1;
                2: expected_port = 2;
                default: expected_port = 0;
            endcase

            #1;
            check(va_grant[expected_port][0] &&
                  (va_out_vc[expected_port][0] == VC_W_T'(0)) &&
                  ($countones(va_grant) == 1),
                  $sformatf("round-robin turn %0d goes to input %0d",
                            k, expected_port));

            @(posedge clk);
            #1;

            @(negedge clk);
            va_release[expected_port][0] = 1;

            @(posedge clk);
            #1;

            @(negedge clk);
            va_release[expected_port][0] = 0;
        end

        // Remove requests before the final result check.
        va_req[0][0] = 0;
        va_req[1][0] = 0;
        va_req[2][0] = 0;

        if (errors == 0) begin
            $display("--------------------------------");
            $display("TEST PASSED");
        end else begin
            $display("--------------------------------");
            $display("TEST FAILED: %0d errors", errors);
            $fatal(1);
        end

        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "TIMEOUT");
    end

endmodule
