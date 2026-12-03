`timescale 1ns/1ps
`default_nettype none
/* verilator lint_off DECLFILENAME */

// One arbitration stage.
module vc_alloc_arb_stage #(
    parameter int unsigned N_REQ = 1
) (
    input  wire logic             clk,
    input  wire logic             rst_n,
    input  wire logic             stage_free,
    input  wire logic [N_REQ-1:0] base_req,
    input  wire logic [N_REQ-1:0] claimed_in,
    output wire logic [N_REQ-1:0] grant,
    output wire logic [N_REQ-1:0] claimed_out
);

    localparam int unsigned IDX_W = (N_REQ > 1) ? $clog2(N_REQ) : 1;

    wire logic [N_REQ-1:0] stage_req;
    wire logic [IDX_W-1:0] grant_idx;
    wire logic grant_vld;
    wire logic grant_idx_valid;

    assign stage_req = stage_free ? (base_req & ~claimed_in) : '0;
    assign claimed_out = claimed_in | grant;

    assign grant_idx_valid = (int'(grant_idx) < N_REQ);

    rr_arbiter #(
        .N(N_REQ)
    ) u_rr_arbiter (
        .clk       (clk),
        .rst_n     (rst_n),
        .req       (stage_req),
        .en        (grant_vld && grant_idx_valid),
        .grant     (grant),
        .grant_idx (grant_idx),
        .grant_vld (grant_vld)
    );

endmodule


// Recursive chain of output-VC arbitration stages.
module vc_alloc_arb_chain #(
    parameter int unsigned N_REQ = 1,
    parameter int unsigned STAGES = 1
) (
    input  wire logic                         clk,
    input  wire logic                         rst_n,
    input  wire logic [STAGES-1:0]             stage_free,
    input  wire logic [N_REQ-1:0]              base_req,
    input  wire logic [N_REQ-1:0]              claimed_in,
    output wire logic [STAGES-1:0][N_REQ-1:0]  grants
);

    if (STAGES == 1) begin : g_last_stage

        localparam int unsigned IDX_W =
            (N_REQ > 1) ? $clog2(N_REQ) : 1;

        wire logic [N_REQ-1:0] stage_req;
        wire logic [IDX_W-1:0] grant_idx;
        wire logic grant_vld;

        assign stage_req =
            stage_free[0] ? (base_req & ~claimed_in) : '0;

        rr_arbiter #(
            .N(N_REQ)
        ) u_rr_arbiter (
            .clk       (clk),
            .rst_n     (rst_n),
            .req       (stage_req),
            .en        (grant_vld && grants[0][grant_idx]),
            .grant     (grants[0]),
            .grant_idx (grant_idx),
            .grant_vld (grant_vld)
        );

    end else begin : g_more_stages

        wire logic [N_REQ-1:0] claimed_next;

        vc_alloc_arb_stage #(
            .N_REQ(N_REQ)
        ) u_stage (
            .clk         (clk),
            .rst_n       (rst_n),
            .stage_free  (stage_free[0]),
            .base_req    (base_req),
            .claimed_in  (claimed_in),
            .grant       (grants[0]),
            .claimed_out (claimed_next)
        );

        vc_alloc_arb_chain #(
            .N_REQ  (N_REQ),
            .STAGES (STAGES - 1)
        ) u_next_stages (
            .clk        (clk),
            .rst_n      (rst_n),
            .stage_free (stage_free[STAGES-1:1]),
            .base_req   (base_req),
            .claimed_in (claimed_next),
            .grants     (grants[STAGES-1:1])
        );

    end

endmodule

/* verilator lint_on DECLFILENAME */

module vc_allocator
    import noc_pkg::*;
#(
    parameter int unsigned NUM_VCS = DEF_NUM_VCS
) (
    input  wire logic clk,
    input  wire logic rst_n,

    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0] va_req,
    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0][PORT_W-1:0] va_out_port,
    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0] va_release,

    output logic [NUM_PORTS-1:0][NUM_VCS-1:0] va_grant,
    output logic [NUM_PORTS-1:0][NUM_VCS-1:0][vc_w(NUM_VCS)-1:0] va_out_vc,
    output logic [NUM_PORTS-1:0][NUM_VCS-1:0] ovc_free
);

    localparam int unsigned VC_W  = vc_w(NUM_VCS);
    localparam int unsigned N_REQ = NUM_PORTS * NUM_VCS;

    logic [NUM_VCS-1:0] busy_q [NUM_PORTS];
    logic [NUM_VCS-1:0] busy_d [NUM_PORTS];

    logic map_valid_q [NUM_PORTS][NUM_VCS];
    logic map_valid_d [NUM_PORTS][NUM_VCS];

    logic [PORT_W-1:0] map_port_q [NUM_PORTS][NUM_VCS];
    logic [PORT_W-1:0] map_port_d [NUM_PORTS][NUM_VCS];

    logic [VC_W-1:0] map_vc_q [NUM_PORTS][NUM_VCS];
    logic [VC_W-1:0] map_vc_d [NUM_PORTS][NUM_VCS];

    logic [N_REQ-1:0] base_req [NUM_PORTS];

    wire logic [NUM_VCS-1:0][N_REQ-1:0] chain_grant [NUM_PORTS];

    // Build request vectors for each output port.
    always_comb begin
        for (int unsigned o = 0; o < NUM_PORTS; o++) begin
            base_req[o] = '0;

            for (int unsigned p = 0; p < NUM_PORTS; p++) begin
                for (int unsigned v = 0; v < NUM_VCS; v++) begin
                    if (va_req[p][v] &&
                        !map_valid_q[p][v] &&
                        (va_out_port[p][v] == PORT_W'(o))) begin
                        base_req[o][(p * NUM_VCS) + v] = 1'b1;
                    end
                end
            end
        end
    end

    // One recursive arbitration chain per output port.
    for (genvar o = 0; o < NUM_PORTS; o++) begin : g_output_port

        vc_alloc_arb_chain #(
            .N_REQ  (N_REQ),
            .STAGES (NUM_VCS)
        ) u_arb_chain (
            .clk        (clk),
            .rst_n      (rst_n),
            .stage_free (~busy_q[o]),
            .base_req   (base_req[o]),
            .claimed_in ('0),
            .grants     (chain_grant[o])
        );

    end

    // Convert grants into input-port / input-VC outputs.
    always_comb begin
        va_grant  = '0;
        va_out_vc = '0;

        for (int unsigned o = 0; o < NUM_PORTS; o++) begin
            for (int unsigned ov = 0; ov < NUM_VCS; ov++) begin
                for (int unsigned p = 0; p < NUM_PORTS; p++) begin
                    for (int unsigned v = 0; v < NUM_VCS; v++) begin
                        if (chain_grant[o][ov][(p * NUM_VCS) + v]) begin
                            va_grant[p][v]  = 1'b1;
                            va_out_vc[p][v] = VC_W'(ov);
                        end
                    end
                end
            end
        end
    end

    // Output VC availability.
    always_comb begin
        for (int unsigned o = 0; o < NUM_PORTS; o++) begin
            for (int unsigned ov = 0; ov < NUM_VCS; ov++) begin
                ovc_free[o][ov] = !busy_q[o][ov];
            end
        end
    end

    // Calculate ownership next state.
    always_comb begin
        for (int unsigned o = 0; o < NUM_PORTS; o++) begin
            busy_d[o] = busy_q[o];

            for (int unsigned v = 0; v < NUM_VCS; v++) begin
                map_valid_d[o][v] = map_valid_q[o][v];
                map_port_d[o][v]  = map_port_q[o][v];
                map_vc_d[o][v]    = map_vc_q[o][v];
            end
        end

        // Release previously allocated output VCs.
        for (int unsigned p = 0; p < NUM_PORTS; p++) begin
            for (int unsigned v = 0; v < NUM_VCS; v++) begin
                if (va_release[p][v] && map_valid_q[p][v]) begin
                    busy_d[map_port_q[p][v]][map_vc_q[p][v]] = 1'b0;
                    map_valid_d[p][v] = 1'b0;
                end
            end
        end

        // Record newly accepted allocations.
        for (int unsigned o = 0; o < NUM_PORTS; o++) begin
            for (int unsigned ov = 0; ov < NUM_VCS; ov++) begin
                for (int unsigned p = 0; p < NUM_PORTS; p++) begin
                    for (int unsigned v = 0; v < NUM_VCS; v++) begin
                        if (chain_grant[o][ov][(p * NUM_VCS) + v]) begin
                            busy_d[o][ov] = 1'b1;
                            map_valid_d[p][v] = 1'b1;
                            map_port_d[p][v]  = PORT_W'(o);
                            map_vc_d[p][v]    = VC_W'(ov);
                        end
                    end
                end
            end
        end
    end

    // Register ownership state.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            for (int unsigned o = 0; o < NUM_PORTS; o++) begin
                busy_q[o] <= '0;

                for (int unsigned v = 0; v < NUM_VCS; v++) begin
                    map_valid_q[o][v] <= 1'b0;
                    map_port_q[o][v]  <= '0;
                    map_vc_q[o][v]    <= '0;
                end
            end
        end else begin
            for (int unsigned o = 0; o < NUM_PORTS; o++) begin
                busy_q[o] <= busy_d[o];

                for (int unsigned v = 0; v < NUM_VCS; v++) begin
                    map_valid_q[o][v] <= map_valid_d[o][v];
                    map_port_q[o][v]  <= map_port_d[o][v];
                    map_vc_q[o][v]    <= map_vc_d[o][v];
                end
            end
        end
    end

endmodule

`default_nettype wire
