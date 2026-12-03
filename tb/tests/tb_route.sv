`timescale 1ns/1ps
`default_nettype none

module tb_route;

    localparam int unsigned NUM_VCS = 2;
    localparam int unsigned BUFFER_DEPTH = 4;
    localparam int unsigned CNT_W = noc_pkg::cnt_w(BUFFER_DEPTH);

    logic [2:0] dst_x;
    logic [2:0] dst_y;
    logic [2:0] in_port;
    logic [4:0][NUM_VCS-1:0][CNT_W-1:0] route_credit;
    logic [8:0][4:0] out_port_onehot;

    integer rx;
    integer ry;
    integer x;
    integer y;
    integer checks;
    integer dut_idx;

    function automatic integer router_coord(input integer idx);
        case (idx)
            0: router_coord = 0;
            1: router_coord = 3;
            2: router_coord = 7;
            default: router_coord = -1;
        endcase
    endfunction

    function automatic logic [4:0] reference_route(
        input logic [2:0] router_x,
        input logic [2:0] router_y,
        input logic [2:0] target_x,
        input logic [2:0] target_y
    );
        begin
            if ((router_x < 3'd7) && (target_x > router_x))
                reference_route = 5'b00010;
            else if ((router_x > 3'd0) && (target_x < router_x))
                reference_route = 5'b01000;
            else if ((router_y < 3'd7) && (target_y > router_y))
                reference_route = 5'b00001;
            else if ((router_y > 3'd0) && (target_y < router_y))
                reference_route = 5'b00100;
            else
                reference_route = 5'b10000;
        end
    endfunction

    for (genvar gx = 0; gx < 3; gx++) begin : gen_x
        for (genvar gy = 0; gy < 3; gy++) begin : gen_y
            localparam int unsigned ROUTER_X =
                (gx == 0) ? 0 : (gx == 1) ? 3 : 7;
            localparam int unsigned ROUTER_Y =
                (gy == 0) ? 0 : (gy == 1) ? 3 : 7;

            route_unit #(
                .ROUTE_ALGO("XY"),
                .X_COORD(ROUTER_X),
                .Y_COORD(ROUTER_Y),
                .NUM_VCS(NUM_VCS),
                .BUFFER_DEPTH(BUFFER_DEPTH)
            ) dut (
                .dst_x(dst_x),
                .dst_y(dst_y),
                .in_port(in_port),
                .route_credit(route_credit),
                .out_port_onehot(out_port_onehot[gx*3+gy])
            );
        end
    end

    initial begin
        dst_x = '0;
        dst_y = '0;
        in_port = 3'd4;
        route_credit = '0;
        checks = 0;

        for (rx = 0; rx < 3; rx = rx + 1) begin
            for (ry = 0; ry < 3; ry = ry + 1) begin
                dut_idx = rx * 3 + ry;

                for (x = 0; x < 8; x = x + 1) begin
                    for (y = 0; y < 8; y = y + 1) begin
                        dst_x = x[2:0];
                        dst_y = y[2:0];

                        #1;

                        if (out_port_onehot[dut_idx] !==
                            reference_route(
                                3'(router_coord(rx)),
                                3'(router_coord(ry)),
                                dst_x,
                                dst_y
                            )) begin
                            $error(
                                "FAIL router=(%0d,%0d) dst=(%0d,%0d) expected=%b actual=%b",
                                router_coord(rx), router_coord(ry), x, y,
                                reference_route(
                                    3'(router_coord(rx)),
                                    3'(router_coord(ry)),
                                    dst_x,
                                    dst_y
                                ),
                                out_port_onehot[dut_idx]
                            );
                            $fatal(1);
                        end

                        if ($countones(out_port_onehot[dut_idx]) != 1)
                            $fatal(
                                1,
                                "Output is not one-hot: router=(%0d,%0d) dst=(%0d,%0d)",
                                router_coord(rx), router_coord(ry), x, y
                            );

                        checks = checks + 1;
                    end
                end
            end
        end

        $display("Checked %0d route combinations across 9 router positions", checks);
        $display("TEST PASSED");
        $finish;
    end

endmodule

`default_nettype wire
