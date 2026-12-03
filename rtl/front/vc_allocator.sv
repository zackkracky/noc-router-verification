//vc_allocator: per output port, NUM_VCS rr_arbiters chained by a claimed mask; va_req/va_out_port/va_release in, va_grant/va_out_vc/ovc_free out (INTERFACE.md s7)
`default_nettype none

module vc_allocator
  import noc_pkg::*;
#(
    parameter int unsigned NUM_VCS = DEF_NUM_VCS
) (
    input  wire logic clk,
    input  wire logic rst_n,

    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0]             va_req,
    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0][PORT_W-1:0] va_out_port,
    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0]             va_release,

    output logic [NUM_PORTS-1:0][NUM_VCS-1:0]                  va_grant,
    output logic [NUM_PORTS-1:0][NUM_VCS-1:0][vc_w(NUM_VCS)-1:0] va_out_vc,
    output logic [NUM_PORTS-1:0][NUM_VCS-1:0]                  ovc_free
);

    localparam int unsigned VC_W  = vc_w(NUM_VCS);
    localparam int unsigned N_REQ = NUM_PORTS * NUM_VCS;                      //requester r = p*NUM_VCS + v

    logic [NUM_PORTS-1:0][NUM_VCS-1:0]             busy_q, busy_d;           //[o][ov] output VC owned
    logic [NUM_PORTS-1:0][NUM_VCS-1:0]             map_valid_q, map_valid_d; //[p][v] input VC holds an output VC
    logic [NUM_PORTS-1:0][NUM_VCS-1:0][PORT_W-1:0] map_port_q, map_port_d;
    logic [NUM_PORTS-1:0][NUM_VCS-1:0][VC_W-1:0]   map_vc_q, map_vc_d;

    logic [NUM_PORTS-1:0][N_REQ-1:0]               base_req;                 //[o] flattened requesters
    logic [NUM_PORTS-1:0][NUM_VCS-1:0][N_REQ-1:0]  stage_req, ovc_grant;     //[o][ov]
    logic [NUM_PORTS-1:0][NUM_VCS-1:0]             ovc_grant_vld;
    logic [NUM_PORTS-1:0][NUM_VCS:0][N_REQ-1:0]    claimed /*verilator split_var*/;  //[o][ov] granted by stages < ov; split_var: chain, not a loop

    always_comb begin                                                         //unallocated requesters per output port
        base_req = '0;
        for (int unsigned p = 0; p < NUM_PORTS; p++)
            for (int unsigned v = 0; v < NUM_VCS; v++)
                if (va_req[p][v] && !map_valid_q[p][v])
                    base_req[va_out_port[p][v]][p*NUM_VCS+v] = 1'b1;
    end

    for (genvar o = 0; o < NUM_PORTS; o++) begin : g_out
        assign claimed[o][0] = '0;
        for (genvar ov = 0; ov < NUM_VCS; ov++) begin : g_ovc
            /* verilator lint_off UNUSEDSIGNAL */
            logic [$clog2(N_REQ)-1:0] grant_idx;                              //waveform debug only
            /* verilator lint_on UNUSEDSIGNAL */

            assign stage_req[o][ov] = busy_q[o][ov] ? '0 : (base_req[o] & ~claimed[o][ov]);  //request-side mask: no rejected grants

            rr_arbiter #(
                .N (N_REQ)
            ) u_arb (
                .clk       (clk),
                .rst_n     (rst_n),
                .req       (stage_req[o][ov]),
                .en        (ovc_grant_vld[o][ov]),                            //s7.2: every grant is consumed
                .grant     (ovc_grant[o][ov]),
                .grant_idx (grant_idx),
                .grant_vld (ovc_grant_vld[o][ov])
            );

            assign claimed[o][ov+1] = claimed[o][ov] | ovc_grant[o][ov];
        end
    end

    always_comb begin                                                         //fold [o][ov] grants back to [p][v]
        va_grant  = '0;
        va_out_vc = '0;
        for (int unsigned o = 0; o < NUM_PORTS; o++)
            for (int unsigned ov = 0; ov < NUM_VCS; ov++)
                for (int unsigned p = 0; p < NUM_PORTS; p++)
                    for (int unsigned v = 0; v < NUM_VCS; v++)
                        if (ovc_grant[o][ov][p*NUM_VCS+v]) begin
                            va_grant[p][v]  = 1'b1;
                            va_out_vc[p][v] = VC_W'(ov);
                        end
    end

    assign ovc_free = ~busy_q;                                                //pre-edge state (s7)

    always_comb begin                                                         //release then record; same (p,v) cannot do both
        busy_d      = busy_q;
        map_valid_d = map_valid_q;
        map_port_d  = map_port_q;
        map_vc_d    = map_vc_q;
        for (int unsigned p = 0; p < NUM_PORTS; p++)
            for (int unsigned v = 0; v < NUM_VCS; v++)
                if (va_release[p][v] && map_valid_q[p][v]) begin
                    busy_d[map_port_q[p][v]][map_vc_q[p][v]] = 1'b0;
                    map_valid_d[p][v] = 1'b0;
                end
        for (int unsigned p = 0; p < NUM_PORTS; p++)
            for (int unsigned v = 0; v < NUM_VCS; v++)
                if (va_grant[p][v]) begin
                    busy_d[va_out_port[p][v]][va_out_vc[p][v]] = 1'b1;
                    map_valid_d[p][v] = 1'b1;
                    map_port_d[p][v]  = va_out_port[p][v];
                    map_vc_d[p][v]    = va_out_vc[p][v];
                end
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy_q      <= '0;
            map_valid_q <= '0;
            map_port_q  <= '0;
            map_vc_q    <= '0;
        end else begin
            busy_q      <= busy_d;
            map_valid_q <= map_valid_d;
            map_port_q  <= map_port_d;
            map_vc_q    <= map_vc_d;
        end
    end

endmodule

`default_nettype wire
