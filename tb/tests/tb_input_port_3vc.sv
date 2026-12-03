
`timescale 1ns/1ps
`default_nettype none

module tb_input_port_3vc;

    localparam int unsigned FLIT_WIDTH   = 64;
    localparam int unsigned NUM_VCS      = 3;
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

    assign unused_tb_outputs =
        ^{va_req, va_out_port, va_release, sa_req,
          sa_out_port, sa_out_vc, sa_flit};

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

        // --------------------------------------------------------
        // Inject three HEAD_TAIL packets into three input VCs.
        //
        // VC0 -> LOCAL (port 4)
        // VC1 -> EAST  (port 1)
        // VC2 -> WEST  (port 3)
        // --------------------------------------------------------

        // VC0: LOCAL destination (3,3)
        in_flit = '0;
        in_flit[FLIT_WIDTH-1 -: 2] = 2'd3;
        in_flit[FLIT_WIDTH-3 -: 3] = 3'd3;
        in_flit[FLIT_WIDTH-6 -: 3] = 3'd3;

        @(negedge clk);
        in_flit_vc    = VC_W'(0);
        in_flit_valid = 1'b1;

        @(negedge clk);
        in_flit_valid = 1'b0;

        // VC1: EAST destination (4,3)
        in_flit = '0;
        in_flit[FLIT_WIDTH-1 -: 2] = 2'd3;
        in_flit[FLIT_WIDTH-3 -: 3] = 3'd4;
        in_flit[FLIT_WIDTH-6 -: 3] = 3'd3;

        in_flit_vc    = VC_W'(1);
        in_flit_valid = 1'b1;

        @(negedge clk);
        in_flit_valid = 1'b0;

        // VC2: WEST destination (2,3)
        in_flit = '0;
        in_flit[FLIT_WIDTH-1 -: 2] = 2'd3;
        in_flit[FLIT_WIDTH-3 -: 3] = 3'd2;
        in_flit[FLIT_WIDTH-6 -: 3] = 3'd3;

        in_flit_vc    = VC_W'(2);
        in_flit_valid = 1'b1;

        @(negedge clk);
        in_flit_valid = 1'b0;

        // Allow shared route arbiter to process all three VCs.
        repeat (8) @(negedge clk);
        #1;

        if (va_req !== 3'b111)
            $fatal(1, "Expected VA requests from all three VCs: %b", va_req);

        if (va_out_port[0] !== 3'd4 ||
            va_out_port[1] !== 3'd1 ||
            va_out_port[2] !== 3'd3)
            $fatal(1, "Incorrect routes: %0d %0d %0d",
                   va_out_port[0], va_out_port[1], va_out_port[2]);

        checks = checks + 1;

        // --------------------------------------------------------
        // Grant all three VCs different output allocations.
        // --------------------------------------------------------

        va_out_vc[0] = VC_W'(1);
        va_out_vc[1] = VC_W'(0);
        va_out_vc[2] = VC_W'(1);
        va_grant = 3'b111;

        @(negedge clk);
        va_grant = '0;

        // Provide downstream credits.
        ocredit_avail[4][1] = 1'b1;
        ocredit_avail[1][0] = 1'b1;
        ocredit_avail[3][1] = 1'b1;

        #1;

        if (sa_req !== 3'b111)
            $fatal(1, "Expected SA requests from all three VCs: %b", sa_req);

        if (sa_out_port[0] !== 3'd4 || sa_out_vc[0] !== VC_W'(1))
            $fatal(1, "VC0 allocation incorrect");

        if (sa_out_port[1] !== 3'd1 || sa_out_vc[1] !== VC_W'(0))
            $fatal(1, "VC1 allocation incorrect");

        if (sa_out_port[2] !== 3'd3 || sa_out_vc[2] !== VC_W'(1))
            $fatal(1, "VC2 allocation incorrect");

        checks = checks + 1;

        // --------------------------------------------------------
        // Grant VC0 and verify upstream credit.
        // --------------------------------------------------------

        sa_grant = 3'b001;
        #1;

        if (va_release[0] !== 1'b1 || va_release[2:1] !== 2'b00)
            $fatal(1, "Incorrect release for VC0");

        @(negedge clk);
        sa_grant = '0;
        #1;

        if (in_credit_valid !== 1'b1 || in_credit_vc !== VC_W'(0))
            $fatal(1, "Incorrect upstream credit for VC0");

        if (sa_req !== 3'b110)
            $fatal(1, "VC1/VC2 requests lost after VC0 grant");

        checks = checks + 1;

        // --------------------------------------------------------
        // Grant VC1 and verify upstream credit.
        // --------------------------------------------------------

        @(negedge clk);
        sa_grant = 3'b010;
        #1;

        if (va_release[1] !== 1'b1 || va_release[2] !== 1'b0)
            $fatal(1, "Incorrect release for VC1");

        @(negedge clk);
        sa_grant = '0;
        #1;

        if (in_credit_valid !== 1'b1 || in_credit_vc !== VC_W'(1))
            $fatal(1, "Incorrect upstream credit for VC1");

        if (sa_req !== 3'b100)
            $fatal(1, "VC2 request lost after VC1 grant");

        checks = checks + 1;

        // --------------------------------------------------------
        // Grant VC2 and verify upstream credit.
        // --------------------------------------------------------

        @(negedge clk);
        sa_grant = 3'b100;
        #1;

        if (va_release[2] !== 1'b1)
            $fatal(1, "Incorrect release for VC2");

        @(negedge clk);
        sa_grant = '0;
        #1;

        if (in_credit_valid !== 1'b1 || in_credit_vc !== VC_W'(2))
            $fatal(1, "Incorrect upstream credit for VC2");

        checks = checks + 1;

        // All three VCs should return to idle.
        @(negedge clk);
        #1;

        if (sa_req !== '0 || va_req !== '0)
            $fatal(1, "All three input VCs should be idle");

        $display("Checked %0d three-VC scenarios", checks);
        $display("TEST PASSED");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "TEST TIMEOUT");
    end

endmodule

`default_nettype wire
