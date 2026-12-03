
`timescale 1ns/1ps
`default_nettype none

module tb_input_port_acceptance;

    localparam int unsigned FLIT_WIDTH   = 64;
    localparam int unsigned NUM_VCS      = 2;
    localparam int unsigned BUFFER_DEPTH = 4;
    localparam int unsigned VC_W         = noc_pkg::vc_w(NUM_VCS);
    localparam int unsigned CNT_W        = noc_pkg::cnt_w(BUFFER_DEPTH);

    localparam logic [1:0] HEAD     = 2'd0;
    localparam logic [1:0] BODY     = 2'd1;
    localparam logic [1:0] TAIL     = 2'd2;
    localparam logic [1:0] HEAD_TAIL = 2'd3;

    logic clk, rst_n;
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

    logic unused_outputs;
    integer checks;

    /* verilator lint_off BLKSEQ */
    always #5 clk = ~clk;
    /* verilator lint_on BLKSEQ */

    assign unused_outputs = ^{
        va_req, sa_req, va_out_port, va_release, sa_out_port,
        sa_out_vc, sa_flit
    };

    input_port #(
        .FLIT_WIDTH   (FLIT_WIDTH),
        .NUM_VCS      (NUM_VCS),
        .BUFFER_DEPTH (BUFFER_DEPTH),
        .X_COORD      (3),
        .Y_COORD      (3),
        .ROUTE_ALGO   ("XY"),
        .IN_PORT      (4)
    ) dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .in_flit         (in_flit),
        .in_flit_valid   (in_flit_valid),
        .in_flit_vc      (in_flit_vc),
        .ocredit_avail   (ocredit_avail),
        .ocredit_count   (ocredit_count),
        .va_req          (va_req),
        .va_out_port     (va_out_port),
        .va_grant        (va_grant),
        .va_out_vc       (va_out_vc),
        .va_release      (va_release),
        .sa_req          (sa_req),
        .sa_out_port     (sa_out_port),
        .sa_out_vc       (sa_out_vc),
        .sa_flit         (sa_flit),
        .sa_grant        (sa_grant),
        .in_credit_valid (in_credit_valid),
        .in_credit_vc    (in_credit_vc)
    );

    function automatic logic [FLIT_WIDTH-1:0] make_flit(
        input logic [1:0] ftype,
        input logic [2:0] dst_x,
        input logic [2:0] dst_y,
        input logic [7:0] marker
    );
        logic [FLIT_WIDTH-1:0] value;
        begin
            value = '0;
            value[FLIT_WIDTH-1 -: 2] = ftype;
            value[FLIT_WIDTH-3 -: 3] = dst_x;
            value[FLIT_WIDTH-6 -: 3] = dst_y;
            value[7:0] = marker;
            return value;
        end
    endfunction

    task automatic reset_dut;
        begin
            @(negedge clk);
            rst_n = 1'b0;
            in_flit_valid = 1'b0;
            in_flit = '0;
            in_flit_vc = '0;
            va_grant = '0;
            va_out_vc = '0;
            sa_grant = '0;
            ocredit_avail = '0;
            ocredit_count = '0;

            repeat (2) @(negedge clk);
            rst_n = 1'b1;
            @(negedge clk);
        end
    endtask

    task automatic inject(
        input logic [VC_W-1:0] vc,
        input logic [FLIT_WIDTH-1:0] data
    );
        begin
            in_flit_vc = vc;
            in_flit = data;
            in_flit_valid = 1'b1;
            @(negedge clk);
            in_flit_valid = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        in_flit = '0;
        in_flit_valid = 1'b0;
        in_flit_vc = '0;
        ocredit_avail = '0;
        ocredit_count = '0;
        va_grant = '0;
        va_out_vc = '0;
        sa_grant = '0;
        checks = 0;

        // =====================================================
        // TEST 1: Exact nominal HEAD timing from INTERFACE §7.1
        // =====================================================

        reset_dut();

        // C0: IDLE, FIFO empty. Present HEAD for acceptance at E0.
        if (dut.state[0] !== noc_pkg::IDLE ||
            dut.fifo_count[0] !== CNT_W'(0))
            $fatal(1, "C0: expected IDLE and empty FIFO");

        in_flit = make_flit(HEAD, 3'd3, 3'd3, 8'hA1);
        in_flit_vc = '0;
        in_flit_valid = 1'b1;

        @(posedge clk);
        #1;
        in_flit_valid = 1'b0;

        // C1: HEAD visible, state must still be IDLE.
        if (dut.state[0] !== noc_pkg::IDLE ||
            dut.fifo_count[0] !== CNT_W'(1))
            $fatal(1, "C1: expected IDLE with HEAD visible");

        checks++;

        // E1: IDLE -> ROUTING.
        @(posedge clk);
        #1;
        if (dut.state[0] !== noc_pkg::ROUTING)
            $fatal(1, "C2: expected ROUTING");

        checks++;

        // E2: route captured, ROUTING -> WAIT_VC.
        @(posedge clk);
        #1;
        if (dut.state[0] !== noc_pkg::WAIT_VC || va_req[0] !== 1'b1)
            $fatal(1, "C3: expected WAIT_VC and VA request");

        if (va_out_port[0] !== 3'd4)
            $fatal(1, "C3: expected LOCAL output route");

        checks++;

        // Grant output VC at E3.
        @(negedge clk);
        va_out_vc[0] = VC_W'(1);
        va_grant[0] = 1'b1;
        ocredit_avail[4][1] = 1'b1;

        @(posedge clk);
        #1;
        va_grant[0] = 1'b0;

        // C4: ACTIVE, HEAD requests switch traversal.
        if (dut.state[0] !== noc_pkg::ACTIVE || sa_req[0] !== 1'b1)
            $fatal(1, "C4: expected ACTIVE and SA request");

        if (sa_flit[0] !== make_flit(HEAD, 3'd3, 3'd3, 8'hA1))
            $fatal(1, "C4: incorrect HEAD at switch allocator");

        checks++;

        // Grant switch traversal at E4.
        @(negedge clk);
        sa_grant[0] = 1'b1;

        @(posedge clk);
        #1;
        sa_grant[0] = 1'b0;

        // C5: HEAD dequeued, VC remains ACTIVE, credit registered.
        if (dut.state[0] !== noc_pkg::ACTIVE)
            $fatal(1, "C5: expected VC0 to remain ACTIVE after HEAD dequeue");

        if (in_credit_valid !== 1'b1 ||
            in_credit_vc !== VC_W'(0))
            $fatal(1, "C5: expected registered credit for VC0");

        checks++;

        // Credit valid clears in the following cycle.
        @(posedge clk);
        #1;
        if (in_credit_valid !== 1'b0)
            $fatal(1, "Credit valid did not clear");

        checks++;

        $display("HEAD timing: C0-C5 checks passed");

        // =====================================================
        // TEST 2: FIFO full must reject a fifth flit
        // =====================================================

        reset_dut();

        // First flit is HEAD_TAIL, followed by three BODY flits.
        // No VA grant is provided, so no FIFO dequeue can occur.
        inject(VC_W'(1), make_flit(HEAD_TAIL, 3'd3, 3'd3, 8'hB1));
        inject(VC_W'(1), make_flit(BODY,      3'd0, 3'd0, 8'hB2));
        inject(VC_W'(1), make_flit(BODY,      3'd0, 3'd0, 8'hB3));
        inject(VC_W'(1), make_flit(BODY,      3'd0, 3'd0, 8'hB4));

        #1;
        if (dut.fifo_count[1] !== CNT_W'(4))
            $fatal(1, "FIFO full test: expected count 4, got %0d",
                   dut.fifo_count[1]);

        if (dut.fifo_full[1] !== 1'b1)
            $fatal(1, "FIFO full test: full flag not asserted");

        if (dut.fifo_rd_data[1] !==
            make_flit(HEAD_TAIL, 3'd3, 3'd3, 8'hB1))
            $fatal(1, "FIFO full test: original HEAD was not at FIFO head");

        checks++;

        // Attempt fifth write while full.
        inject(VC_W'(1), make_flit(TAIL, 3'd0, 3'd0, 8'hB5));

        #1;
        if (dut.fifo_count[1] !== CNT_W'(4))
            $fatal(1, "FIFO overflow: count changed after fifth write");

        if (dut.fifo_full[1] !== 1'b1)
            $fatal(1, "FIFO overflow: full flag unexpectedly cleared");

        if (dut.fifo_rd_data[1] !==
            make_flit(HEAD_TAIL, 3'd3, 3'd3, 8'hB1))
            $fatal(1, "FIFO overflow: original HEAD was overwritten");

        checks++;

        $display("FIFO full: fifth write rejected; count and HEAD preserved");

        $display("Checked %0d acceptance scenarios", checks);
        $display("TEST PASSED");
        $finish;
    end

    initial begin
        #2000;
        $fatal(1, "TEST TIMEOUT");
    end

endmodule

`default_nettype wire
