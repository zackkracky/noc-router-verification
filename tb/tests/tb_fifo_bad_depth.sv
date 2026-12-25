//tb_fifo_bad_depth: input_fifo DEPTH=3 must fail lint on the DEPTH $error (make neg)
`default_nettype none
module tb_fifo_bad_depth;
    logic clk, rst_n, wr_valid, rd_ready;
    logic [7:0] wr_data, rd_data;
    logic rd_valid, full, empty, credit_out;
    logic [1:0] count;

    input_fifo #(.WIDTH(8), .DEPTH(3)) dut (
        .clk, .rst_n, .wr_valid, .wr_data, .rd_ready,
        .rd_valid, .rd_data, .count, .full, .empty, .credit_out
    );
endmodule
`default_nettype wire
