//mesh_fpga_top: mesh_core on a real clock: 100 MHz pin, MMCM and global buffer; Xilinx 7-series only, never run on a board
`default_nettype none
module mesh_fpga_top #(
  parameter int unsigned NUM_VCS      = 2,
  parameter int unsigned BUFFER_DEPTH = 4,
  parameter int unsigned CLK_DIV8     = 64 //mesh clock period in 1/8 ns; the MMCM runs at 1000 MHz
) (
  input  wire logic       clk100,
  input  wire logic       rst_btn,
  output logic      [2:0] led     //error, active, clock locked
);

  logic fb, clk_mmcm, clk, locked, err, active;

  MMCME2_BASE #(
    .CLKIN1_PERIOD (10.0), .DIVCLK_DIVIDE (1), .CLKFBOUT_MULT_F (10.0), .CLKOUT0_DIVIDE_F (CLK_DIV8 / 8.0)
  ) u_mmcm (
    .CLKIN1 (clk100), .CLKFBIN (fb), .CLKFBOUT (fb), .CLKFBOUTB (), .CLKOUT0 (clk_mmcm), .CLKOUT0B (),
    .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (), .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (),
    .LOCKED (locked), .PWRDWN (1'b0), .RST (1'b0)
  );
  BUFG u_bufg (.I (clk_mmcm), .O (clk));

  (* ASYNC_REG = "TRUE" *) logic [1:0] rst_sync;
  logic rst_n;
  always_ff @(posedge clk) begin
    rst_sync <= {rst_sync[0], locked && !rst_btn};
    rst_n    <= rst_sync[1];
  end

  mesh_core #(.NUM_VCS (NUM_VCS), .BUFFER_DEPTH (BUFFER_DEPTH)) u_mesh (
    .clk (clk), .rst_n (rst_n), .run (1'b1), .err (err), .active (active)
  );

  always_ff @(posedge clk) led <= {locked, active, err};

endmodule
`default_nettype wire
