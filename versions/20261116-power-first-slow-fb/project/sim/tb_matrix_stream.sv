`timescale 1ns/1ps
module tb_matrix_stream;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;reg rst_n=0;wire ready,fault,check;wire [15:0] pc;
 ssvep_engine #(.ERROR_PC(2000),.CODE_FILE("sim/fixtures/matrix_program.hex"),
 .DATA_FILE("sim/fixtures/matrix_data.hex"),.DATA_LOW_FILE("sim/fixtures/matrix_low.hex"),
 .DATA_HIGH_FILE("sim/fixtures/matrix_high.hex")) dut(
 .clk(clk),.rst_n(rst_n),.sample_valid(1'b0),.sample_ready(ready),
 .sample0(32'd0),.sample1(32'd0),.sample2(32'd0),.sample3(32'd0),.sample_bad(4'd0),
 .sample_reset(1'b0),.sample_active(1'b0),.sample_method(1'b0),.sample_epoch(16'd0),.sample_sequence(16'd0),
 .check_valid(check),.numeric_fault(fault),.debug_pc(pc));
 reg [63:0] expected[0:95];integer i,round;
 initial begin
  $readmemh("sim/fixtures/matrix_expected.hex",expected);
  for(round=0;round<2;round=round+1)begin
   rst_n=0;repeat(5)@(negedge clk);rst_n=1;
   wait(ready);#1;
   if(!fault||pc!=2001)$fatal(1,"overflow did not enter fault recovery pc=%d",pc);
   for(i=0;i<96;i=i+1)
    if(dut.data_ram.banked.low_bank.memory[500+i]!==expected[i])
     $fatal(1,"matrix alias/transpose mismatch result=%d",i);
  end
  $display("MATRIX STREAM PASS: normal and transposed, separate/A/B aliased destinations, overflow and reset");$finish;
 end
 always @(posedge clk)if(rst_n&&check)$fatal(1,"unexpected accepted score");
 initial begin #20000000;$fatal(1,"matrix timeout");end
endmodule

