//route_unit: combinational route compute, dst_x/dst_y in, out_port_onehot[NUM_PORTS] out; in_port/route_credit reserved for WF (INTERFACE.md s3)
`default_nettype none

module route_unit
  import noc_pkg::*;
#(
    parameter string       ROUTE_ALGO   = "XY",
    parameter int unsigned X_COORD      = 0,
    parameter int unsigned Y_COORD      = 0,
    parameter int unsigned NUM_VCS      = DEF_NUM_VCS,
    parameter int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH
) (
    input  wire logic [COORD_W-1:0] dst_x,
    input  wire logic [COORD_W-1:0] dst_y,

    /* verilator lint_off UNUSEDSIGNAL */  //XY ignores; reserved for WF (T11)
    input  wire logic [PORT_W-1:0] in_port,
    input  wire logic [NUM_PORTS-1:0][NUM_VCS-1:0][cnt_w(BUFFER_DEPTH)-1:0] route_credit,
    /* verilator lint_on UNUSEDSIGNAL */

    output logic [NUM_PORTS-1:0] out_port_onehot
);

    localparam logic [COORD_W-1:0] XC = COORD_W'(X_COORD);
    localparam logic [COORD_W-1:0] YC = COORD_W'(Y_COORD);

    if (ROUTE_ALGO == "XY") begin : gen_xy
        always_comb begin
            out_port_onehot = '0;
            if      ((X_COORD < 7) && (dst_x > XC)) out_port_onehot[E] = 1'b1;  //guards keep corners lint-clean (s3)
            else if ((X_COORD > 0) && (dst_x < XC)) out_port_onehot[W] = 1'b1;
            else if ((Y_COORD < 7) && (dst_y > YC)) out_port_onehot[N] = 1'b1;
            else if ((Y_COORD > 0) && (dst_y < YC)) out_port_onehot[S] = 1'b1;
            else                                    out_port_onehot[L] = 1'b1;
        end
    end else begin : gen_unsupported
        $error("route_unit: unsupported ROUTE_ALGO %s", ROUTE_ALGO);  //elaboration-time (IEEE 1800-2017 20.11)
    end

endmodule

`default_nettype wire
