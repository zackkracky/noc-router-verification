//tb_route: route_unit XY at all 64 router positions x 64 destinations vs a table-driven reference (sign of dx, then dy)
`timescale 1ns/1ps
`default_nettype none

module tb_route;
    import noc_pkg::*;

    localparam int unsigned NUM_VCS      = DEF_NUM_VCS;
    localparam int unsigned BUFFER_DEPTH = DEF_BUFFER_DEPTH;
    localparam int unsigned CNT_W        = cnt_w(BUFFER_DEPTH);
    localparam int unsigned NPOS         = 1 << COORD_W;                          //8 coordinates per axis

    logic [COORD_W-1:0] dst_x, dst_y;
    logic [PORT_W-1:0]  in_port;
    logic [NUM_PORTS-1:0][NUM_VCS-1:0][CNT_W-1:0] route_credit;
    logic [NPOS*NPOS-1:0][NUM_PORTS-1:0] out_port_onehot;                     //one per router position

    for (genvar gx = 0; gx < NPOS; gx++) begin : gen_x
        for (genvar gy = 0; gy < NPOS; gy++) begin : gen_y
            route_unit #(
                .ROUTE_ALGO   ("XY"),
                .X_COORD      (gx),
                .Y_COORD      (gy),
                .NUM_VCS      (NUM_VCS),
                .BUFFER_DEPTH (BUFFER_DEPTH)
            ) dut (
                .dst_x           (dst_x),
                .dst_y           (dst_y),
                .in_port         (in_port),
                .route_credit    (route_credit),
                .out_port_onehot (out_port_onehot[gx*NPOS+gy])
            );
        end
    end

    function automatic logic [NUM_PORTS-1:0] ref_route(input int rx, ry, tx, ty);  //independent of the RTL guards
        int dx = tx - rx;                                                       //signed, no underflow
        int dy = ty - ry;
        port_e p = (dx > 0) ? E : (dx < 0) ? W : (dy > 0) ? N : (dy < 0) ? S : L;
        return NUM_PORTS'(1) << int'(p);
    endfunction

    int checks = 0;
    logic [NUM_PORTS-1:0] exp_route;

    initial begin
        in_port      = PORT_W'(L);
        route_credit = '0;
        for (int rx = 0; rx < NPOS; rx++)
            for (int ry = 0; ry < NPOS; ry++)
                for (int tx = 0; tx < NPOS; tx++)
                    for (int ty = 0; ty < NPOS; ty++) begin
                        dst_x = COORD_W'(tx);
                        dst_y = COORD_W'(ty);
                        #1;
                        exp_route = ref_route(rx, ry, tx, ty);
                        if (out_port_onehot[rx*NPOS+ry] !== exp_route)
                            $fatal(1, "FAIL router=(%0d,%0d) dst=(%0d,%0d) exp=%b got=%b",
                                   rx, ry, tx, ty, exp_route, out_port_onehot[rx*NPOS+ry]);
                        checks++;
                    end
        $display("Checked %0d routes across %0d router positions", checks, NPOS*NPOS);
        $display("TEST PASSED");
        $finish;
    end

    string dumpfile;
    initial begin                                                               //waves only with +dumpfile= (WAVES=1)
        if ($value$plusargs("dumpfile=%s", dumpfile)) begin
            $dumpfile(dumpfile);
            $dumpvars(0, tb_route);
        end
    end

endmodule

`default_nettype wire
