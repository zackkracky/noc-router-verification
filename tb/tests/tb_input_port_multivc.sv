
`timescale 1ns/1ps
`default_nettype none

module tb_input_port_multivc;

    localparam int unsigned FLIT_WIDTH   = 64;
    localparam int unsigned NUM_VCS      = 2;
    localparam int unsigned BUFFER_DEPTH = 4;
    localparam int unsigned VC_W         = noc_pkg::vc_w(NUM_VCS);
    localparam int unsigned CNT_W        = noc_pkg::cnt_w(BUFFER_DEPTH);


    logic clk;
    logic rst_n;

    logic [FLIT_WIDTH-1:0] in_flit;
    logic in_flit_valid;
    logic [VC_W-1:0] in_flit_vc;

    logic [4:0][NUM_VCS-1:0] ocredit_avail;
    logic [4:0][NUM_VCS-1:0][CNT_W-1:0] ocredit_count;

    logic [NUM_VCS-1:0] va_req;
    logic [NUM_VCS-1:0][2:0] va_out_port;
    logic [NUM_VCS-1:0] va_grant;
    logic [NUM_VCS-1:0][VC_W-1:0] va_out_vc;
    logic [NUM_VCS-1:0] va_release;

    logic [NUM_VCS-1:0] sa_req;
    logic [NUM_VCS-1:0][2:0] sa_out_port;
    logic [NUM_VCS-1:0][VC_W-1:0] sa_out_vc;
    logic [NUM_VCS-1:0][FLIT_WIDTH-1:0] sa_flit;
    logic [NUM_VCS-1:0] sa_grant;

    logic in_credit_valid;
    logic [VC_W-1:0] in_credit_vc;

    integer checks;
    logic unused_tb_outputs;

    always #5 clk <= ~clk;

    assign unused_tb_outputs = ^{va_req, va_out_port, va_release, sa_req, sa_out_port, sa_out_vc, sa_flit};

    input_port #(
        .FLIT_WIDTH   (FLIT_WIDTH),
        .NUM_VCS      (NUM_VCS),
        .BUFFER_DEPTH (BUFFER_DEPTH),
        .X_COORD      (3),
        .Y_COORD      (3),
        .ROUTE_ALGO   ("XY"),
        .IN_PORT      (4)
    ) dut (
        .clk              (clk),
        .rst_n            (rst_n),
        .in_flit          (in_flit),
        .in_flit_valid    (in_flit_valid),
        .in_flit_vc       (in_flit_vc),
        .ocredit_avail    (ocredit_avail),
        .ocredit_count    (ocredit_count),
        .va_req           (va_req),
        .va_out_port      (va_out_port),
        .va_grant         (va_grant),
        .va_out_vc        (va_out_vc),
        .va_release       (va_release),
        .sa_req           (sa_req),
        .sa_out_port      (sa_out_port),
        .sa_out_vc        (sa_out_vc),
        .sa_flit          (sa_flit),
        .sa_grant         (sa_grant),
        .in_credit_valid  (in_credit_valid),
        .in_credit_vc     (in_credit_vc)
    );

    initial begin
        clk             = 1'b0;
        rst_n           = 1'b0;
        in_flit         = '0;
        in_flit_valid   = 1'b0;
        in_flit_vc      = '0;
        ocredit_avail   = '0;
        ocredit_count   = '0;
        va_grant        = '0;
        va_out_vc       = '0;
        sa_grant        = '0;
        checks          = 0;

        // Reset
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // Two independent input VCs with different routes
        // --------------------------------------------------------

        // VC 0: LOCAL destination, output VC 1.
        in_flit = '0;
        in_flit[FLIT_WIDTH-1 -: 2] = 2'd3; // HEAD_TAIL
        in_flit[FLIT_WIDTH-3 -: 3] = 3'd3;
        in_flit[FLIT_WIDTH-6 -: 3] = 3'd3;

        @(negedge clk);
        in_flit_vc    = VC_W'(0);
        in_flit_valid = 1'b1;

        @(negedge clk);
        in_flit_valid = 1'b0;

        // VC 1: EAST destination, output VC 0.
        in_flit = '0;
        in_flit[FLIT_WIDTH-1 -: 2] = 2'd3; // HEAD_TAIL
        in_flit[FLIT_WIDTH-3 -: 3] = 3'd4;
        in_flit[FLIT_WIDTH-6 -: 3] = 3'd3;

        @(negedge clk);
        in_flit_vc    = VC_W'(1);
        in_flit_valid = 1'b1;

        @(negedge clk);
        in_flit_valid = 1'b0;

        repeat (3) @(negedge clk);
        #1;

        if (va_req !== 2'b11)
            $fatal(1, "Expected independent VA requests from both VCs");

        if (va_out_port[0] !== 3'd4)
            $fatal(1, "VC 0 expected LOCAL route");

        if (va_out_port[1] !== 3'd1)
            $fatal(1, "VC 1 expected EAST route");

        checks = checks + 1;

        // Grant different output VCs to the two input VCs.
        va_out_vc[0] = VC_W'(1);
        va_out_vc[1] = VC_W'(0);
        va_grant = 2'b11;

        @(negedge clk);
        va_grant = '0;

        // Both output VCs now have credit.
        ocredit_avail[1][0] = 1'b1;
        ocredit_avail[4][1] = 1'b1;

        #1;
        if (sa_req !== 2'b11)
            $fatal(1, "Expected both active VCs to request switch service");

        if (sa_out_port[0] !== 3'd4 || sa_out_vc[0] !== VC_W'(1))
            $fatal(1, "VC 0 lost its LOCAL/output-VC-1 allocation");

        if (sa_out_port[1] !== 3'd1 || sa_out_vc[1] !== VC_W'(0))
            $fatal(1, "VC 1 lost its EAST/output-VC-0 allocation");

        checks = checks + 1;

        // Grant VC 0 only.
        sa_grant = 2'b01;
        #1;
        if (va_release[0] !== 1'b1 || va_release[1] !== 1'b0)
            $fatal(1, "Incorrect release signals for VC 0 grant");

        @(negedge clk);
        sa_grant = '0;
        #1;

        if (in_credit_valid !== 1'b1 || in_credit_vc !== VC_W'(0))
            $fatal(1, "VC 0 dequeue returned incorrect upstream credit");

        if (sa_req[1] !== 1'b1)
            $fatal(1, "VC 1 request was lost after VC 0 grant");

        checks = checks + 1;

        // Grant VC 1 in the following cycle.
        @(negedge clk);
        sa_grant[1] = 1'b1;
        #1;
        if (va_release[1] !== 1'b1)
            $fatal(1, "VC 1 did not release its output VC");

        @(negedge clk);
        sa_grant = '0;
        #1;

        if (in_credit_valid !== 1'b1 || in_credit_vc !== VC_W'(1))
            $fatal(1, "VC 1 dequeue returned incorrect upstream credit");

        checks = checks + 1;

        @(negedge clk);
        #1;
        if (sa_req !== '0 || va_req !== '0)
            $fatal(1, "Both input VCs should be idle after their packets");

        // --------------------------------------------------------
        $display("TEST PASSED");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "TEST TIMEOUT");
    end

endmodule

`default_nettype wire
