//tb_router_top: router_top at (3,3); T1 one packet on each of the 20 port pairs + nominal HEAD latency, T2 all five inputs contending with random packets and credit delays, T3 slow credits until outputs run out; scoreboard V08
`timescale 1ns/1ps
`default_nettype none

module tb_router_top #(
    parameter int unsigned NUM_VCS      = 2,
    parameter int unsigned BUFFER_DEPTH = 4
);
    import noc_pkg::*;

    localparam int unsigned FLIT_WIDTH = DEF_FLIT_WIDTH;
    localparam int unsigned VC_W       = vc_w(NUM_VCS);
    localparam int unsigned PAY_W      = FLIT_WIDTH - HDR_W;
    localparam int unsigned XC = 3, YC = 3;
    localparam int unsigned HEAD_LAT   = 5;                                    //s7.1: driven before E0, output register loaded at E4
    localparam int unsigned T2_PKTS    = 12;                                   //packets per input in T2
    localparam int unsigned T2_CRD_DLY = 3;                                    //downstream credit return delay 0..3 cycles
    localparam int unsigned T3_CRD_DLY = 40;                                   //slow enough to use up 8 credits

    typedef logic [FLIT_WIDTH-1:0] flit_t;
    typedef flit_t pkt_q_t[$];

    logic clk = 1'b0, rst_n = 1'b0;
    logic [NUM_PORTS-1:0][FLIT_WIDTH-1:0] in_flit, out_flit;
    logic [NUM_PORTS-1:0]                 in_flit_valid, out_flit_valid;
    logic [NUM_PORTS-1:0][VC_W-1:0]       in_flit_vc, out_flit_vc;
    logic [NUM_PORTS-1:0]                 in_credit_valid, out_credit_valid;
    logic [NUM_PORTS-1:0][VC_W-1:0]       in_credit_vc, out_credit_vc;

    always #5 clk <= ~clk;

    router_top #(
        .FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH),
        .X_COORD (XC), .Y_COORD (YC), .ROUTE_ALGO ("XY")
    ) dut (.*);

    scoreboard #(
        .FLIT_WIDTH (FLIT_WIDTH), .NUM_VCS (NUM_VCS), .X_COORD (XC), .Y_COORD (YC)
    ) sb (.clk (clk), .rst_n (rst_n));

    int unsigned cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    //upstream sender per input port: one packet at a time on its VC, gated by router credits
    localparam int unsigned RB = 1024;                                         //ring depth; arrays of queues miscompile in this simulator
    flit_t       tx_flit [NUM_PORTS][RB];                                    //flits waiting per input, packets back to back
    int unsigned tx_vc   [NUM_PORTS][RB];                                    //input VC of each queued flit
    int unsigned tx_wr   [NUM_PORTS], tx_rd [NUM_PORTS];
    int          up_crd  [NUM_PORTS][NUM_VCS];                               //credits the router has given us
    //downstream sink per output: returns one credit per received flit after a random delay
    int unsigned crd_due [NUM_PORTS][RB];
    int unsigned crd_vc  [NUM_PORTS][RB];
    int unsigned crd_wr  [NUM_PORTS], crd_rd [NUM_PORTS];
    int unsigned rx_flits = 0, first_head_cyc = 0, first_inj_cyc = 0;
    bit          random_delay = 1'b0;
    int unsigned max_crd_dly = T2_CRD_DLY;
    int          owed [NUM_PORTS][NUM_VCS];                                  //flits sent downstream, credit not yet returned
    int unsigned dry_hits = 0;                                               //times an output VC used its last credit

    function automatic flit_t mk(input ftype_e ft, input logic [COORD_W-1:0] dx, dy,
                                 input logic [PKT_ID_W-1:0] id, input logic [FLIT_IDX_W-1:0] idx);
        hdr_t h = '{ftype: ft, dst_x: dx, dst_y: dy, src_x: 3'd0, src_y: 3'd0, pkt_id: id, flit_idx: idx};
        return {h, PAY_W'({id, idx, 8'hA5})};
    endfunction

    function automatic pkt_q_t mk_pkt(input port_e o, input int len, input logic [PKT_ID_W-1:0] id);
        logic [COORD_W-1:0] dx, dy;
        pkt_q_t q;
        q.delete();                                                            //local queues persist between calls in this simulator
        dx = COORD_W'(XC); dy = COORD_W'(YC);                                  //XY target that leaves on port o
        case (o)
            E: dx = COORD_W'(XC + 1 + $urandom_range(0, 7 - XC - 1));
            W: dx = COORD_W'($urandom_range(0, XC - 1));
            N: dy = COORD_W'(YC + 1 + $urandom_range(0, 7 - YC - 1));
            S: dy = COORD_W'($urandom_range(0, YC - 1));
            default: ;
        endcase
        for (int i = 0; i < len; i++)
            q.push_back(mk(len == 1 ? HEAD_TAIL : i == 0 ? HEAD : i == len - 1 ? TAIL : BODY,
                           dx, dy, id, FLIT_IDX_W'(i)));
        return q;
    endfunction

    task automatic queue_pkt(input port_e p, input pkt_q_t q, input int unsigned vc);  //scoreboard sees it at queue time
        sb.push_sent_pkt(q);
        for (int i = 0; i < q.size(); i++) begin
            tx_flit[p][tx_wr[p] % RB] = q[i];
            tx_vc[p][tx_wr[p] % RB]   = vc;
            tx_wr[p]++;
        end
    endtask

    //all TB drives and checks at negedge; router outputs are registered or stable there
    /* verilator lint_off UNUSEDSIGNAL */
    int unsigned vc_now;                                                       //VC of the next flit to send
    /* verilator lint_on UNUSEDSIGNAL */
    initial forever begin
        @(negedge clk);
        if (rst_n) begin
        for (int p = 0; p < int'(NUM_PORTS); p++) begin                       //credits back from the router
            if (in_credit_valid[p]) begin
                up_crd[p][in_credit_vc[p]]++;
                if (up_crd[p][in_credit_vc[p]] > int'(BUFFER_DEPTH)) $fatal(1, "input %0d VC%0d: credit above depth", p, in_credit_vc[p]);
            end
        end
        for (int o = 0; o < int'(NUM_PORTS); o++) begin                       //egress: scoreboard + schedule credit
            if (out_flit_valid[o]) begin
                if (rx_flits == 0) first_head_cyc = cyc;
                rx_flits++;
                owed[o][out_flit_vc[o]]++;
                if (owed[o][out_flit_vc[o]] > int'(BUFFER_DEPTH)) $fatal(1, "output %0d VC%0d: flit sent without credit", o, out_flit_vc[o]);
                if (owed[o][out_flit_vc[o]] == int'(BUFFER_DEPTH)) dry_hits++;
                sb.check_egress_flit(cyc, port_e'(o), out_flit_vc[o], out_flit[o]);
                crd_due[o][crd_wr[o] % RB] = cyc + 1 + (random_delay ? $urandom_range(0, max_crd_dly) : 0);
                crd_vc[o][crd_wr[o] % RB]  = int'(out_flit_vc[o]);
                crd_wr[o]++;
            end
            out_credit_valid[o] = 1'b0; out_credit_vc[o] = '0;                 //one credit per cycle per link
            if (crd_rd[o] != crd_wr[o] && crd_due[o][crd_rd[o] % RB] <= cyc) begin
                out_credit_valid[o] = 1'b1;
                out_credit_vc[o]    = VC_W'(crd_vc[o][crd_rd[o] % RB]);
                owed[o][crd_vc[o][crd_rd[o] % RB]]--;
                crd_rd[o]++;
            end
        end
        for (int p = 0; p < int'(NUM_PORTS); p++) begin                       //ingress: one flit per cycle if credit
            in_flit_valid[p] = 1'b0; in_flit[p] = '0; in_flit_vc[p] = '0;
            vc_now = tx_vc[p][tx_rd[p] % RB];
            if (tx_rd[p] != tx_wr[p] && up_crd[p][vc_now] > 0 && (!random_delay || $urandom_range(0, 3) != 0)) begin
                if (first_inj_cyc == 0) first_inj_cyc = cyc;
                up_crd[p][vc_now]--;
                in_flit_vc[p] = VC_W'(vc_now);
                in_flit[p] = tx_flit[p][tx_rd[p] % RB]; in_flit_valid[p] = 1'b1;
                tx_rd[p]++;
            end
        end
        end
    end

    function automatic bit idle();                                              //everything sent, delivered and credited back
        for (int p = 0; p < int'(NUM_PORTS); p++) begin
            if (tx_rd[p] != tx_wr[p] || crd_rd[p] != crd_wr[p]) return 1'b0;
            for (int v = 0; v < int'(NUM_VCS); v++) if (up_crd[p][v] != int'(BUFFER_DEPTH)) return 1'b0;
        end
        return 1'b1;
    endfunction

    task automatic drain(input string name, input int max_cyc);
        int n = 0;
        do begin @(negedge clk); n++; end while (!idle() && n < max_cyc);
        repeat (4) @(negedge clk);                                             //last credits settle
        if (!idle()) $fatal(1, "%s: not drained after %0d cycles", name, max_cyc);
        for (int o = 0; o < int'(NUM_PORTS); o++)
            for (int v = 0; v < int'(NUM_VCS); v++)
                if (dut.ocredit_count[o][v] != cnt_w(BUFFER_DEPTH)'(BUFFER_DEPTH)) $fatal(1, "%s: output %0d VC%0d credit %0d, expected %0d", name, o, v, dut.ocredit_count[o][v], BUFFER_DEPTH);
    endtask

    int id = 0;
    bit ok;

    task automatic queue_random();                                             //T2_PKTS per input, random outputs (no same-port), lengths 1..8, random VCs
        for (int k = 0; k < int'(T2_PKTS); k++)
            for (int p = 0; p < int'(NUM_PORTS); p++) begin
                int o;
                do o = $urandom_range(0, NUM_PORTS - 1); while (o == p);
                queue_pkt(port_e'(p), mk_pkt(port_e'(o), $urandom_range(1, 8), PKT_ID_W'(id)), $urandom_range(0, NUM_VCS - 1));
                id++;
            end
    endtask

    initial begin
        in_flit = '0; in_flit_valid = '0; in_flit_vc = '0; out_credit_valid = '0; out_credit_vc = '0;
        for (int p = 0; p < int'(NUM_PORTS); p++) begin
            tx_wr[p] = 0; tx_rd[p] = 0; crd_wr[p] = 0; crd_rd[p] = 0;
            for (int v = 0; v < int'(NUM_VCS); v++) begin up_crd[p][v] = int'(BUFFER_DEPTH); owed[p][v] = 0; end
        end
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        //T1: 20 port pairs, one at a time, lengths 1..3, VC rotates; first packet checks the nominal HEAD latency
        for (int p = 0; p < int'(NUM_PORTS); p++)
            for (int o = 0; o < int'(NUM_PORTS); o++) begin
                if (p == o) continue;                                          //same-port pairs excluded (INTERFACE s3)
                queue_pkt(port_e'(p), mk_pkt(port_e'(o), 1 + (id % 3), PKT_ID_W'(id)), id % int'(NUM_VCS));
                id++;
                drain($sformatf("T1 %0d->%0d", p, o), 40);
                if (id == 1 && first_head_cyc - first_inj_cyc != HEAD_LAT)
                    $fatal(1, "T1: uncontended HEAD latency %0d cycles, expected %0d (s7.1)", first_head_cyc - first_inj_cyc, HEAD_LAT);
            end
        $display("T1: 20 port pairs delivered, HEAD latency %0d cycles, all credits returned", HEAD_LAT);

        //T2: all inputs at once, random outputs (no same-port), lengths 1..8, random VCs, random credit and injection gaps
        random_delay = 1'b1;
        queue_random();
        drain("T2", 4000);
        $display("T2: %0d packets from 5 contending inputs delivered, %0d flits so far", T2_PKTS * NUM_PORTS, rx_flits);

        //T3: same traffic with slow credits; must reach zero credits, never send without one, and recover
        max_crd_dly = T3_CRD_DLY;
        dry_hits = 0;
        queue_random();
        drain("T3", 12000);
        if (dry_hits == 0) $fatal(1, "T3: no output VC ran out of credits, backpressure not tested");
        sb.check_end_of_test(ok);
        if (!ok) $fatal(1, "scoreboard end-of-test failed");
        $display("T3: slow credits, last credit used %0d times, all packets delivered intact, %0d flits total", dry_hits, rx_flits);

        $display("TEST PASSED");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "TEST TIMEOUT");
    end

    string dumpfile;
    initial begin                                                              //waves only with +dumpfile= (WAVES=1)
        if ($value$plusargs("dumpfile=%s", dumpfile)) begin
            $dumpfile(dumpfile);
            $dumpvars(0, tb_router_top);
        end
    end

endmodule

`default_nettype wire
