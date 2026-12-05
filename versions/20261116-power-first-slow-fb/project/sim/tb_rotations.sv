`timescale 1ns/1ps
module tb_rotations;
 reg clk=0;always #5 clk=~clk;reg rst_n=0;wire ready,check_,fault;
 wire signed [63:0] a,b,c,d;reg [63:0] expected[0:16];integer checks=0,k;
 ssvep_engine #(.CODE_DEPTH(1024),.ERROR_PC(500),.CODE_FILE("sim/rotations/0_program.hex"),
 .DATA_LOW_FILE("sim/rotations/0_low.hex"),.DATA_HIGH_FILE("sim/rotations/0_high.hex")) dut(
 .clk(clk),.rst_n(rst_n),.sample_valid(1'b0),.sample_ready(ready),
 .sample0(32'sd0),.sample1(32'sd0),.sample2(32'sd0),.sample3(32'sd0),.sample_bad(4'd0),
 .sample_reset(1'b0),.sample_active(1'b0),.sample_method(1'b0),.sample_epoch(16'd0),.sample_sequence(16'd0),
 .check_valid(check_),.score0(a),.score1(b),.score2(c),.score3(d),.channel_mask(),.check_epoch(),.check_sequence(),
 .numeric_fault(fault),.debug_pc(),.cycle_counter());
 always @(posedge clk)if(rst_n&&check_)begin
  if(expected[0]||a!==expected[1+4*checks]||b!==expected[2+4*checks]||c!==expected[3+4*checks]||d!==expected[4+4*checks])
   $fatal(1,"rotation result mismatch case %0d row %0d",k,checks);
  checks=checks+1;
 end
 initial begin
  for(k=0;k<11;k=k+1)begin
   rst_n=0;repeat(5)@(negedge clk);
   $readmemh($sformatf("sim/rotations/%0d_program.hex",k),dut.program_rom.other.memory);
   $readmemh($sformatf("sim/rotations/%0d_low.hex",k),dut.data_ram.banked.low_bank.memory);
   $readmemh($sformatf("sim/rotations/%0d_high.hex",k),dut.data_ram.banked.high_bank.memory);
   $readmemh($sformatf("sim/rotations/%0d_expected.hex",k),expected);
   checks=0;rst_n=1;@(negedge clk);wait(ready);@(negedge clk);
   if(fault!==expected[0][0]||checks!=(expected[0]?0:4))$fatal(1,"rotation fault/check count mismatch case %0d",k);
  end
  $display("ROTATION PASS: eight full/symmetric cases, final-row signed add/sub overflow and multiply overflow");$finish;
 end
 initial begin #1000000;$fatal(1,"rotation timeout");end
endmodule
