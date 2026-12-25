//tb_smoke: toolchain smoke test, prints TEST PASSED
`timescale 1ns/1ps

module tb_smoke;
    initial begin
        $display("TEST PASSED");
        $finish;
    end
endmodule
