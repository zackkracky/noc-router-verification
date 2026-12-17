//tb_seed: seed plumbing check (TP-002); +seed=N must arrive (make sim compares it to SEED), first unseeded $urandom must follow the simulator seed (make seedcheck)
`timescale 1ns/1ps

module tb_seed;
    int unsigned seed_v;
    int unsigned u0;

    initial begin
        if (!$value$plusargs("seed=%d", seed_v)) $fatal(1, "tb_seed: no +seed=N on the command line");
        u0 = $urandom;//not reseeded: depends only on -svseed / +verilator+seed
        $display("effective seed=%0d", seed_v);
        $display("urandom0=%08h", u0);
        $display("TEST PASSED");
        $finish;
    end
endmodule
