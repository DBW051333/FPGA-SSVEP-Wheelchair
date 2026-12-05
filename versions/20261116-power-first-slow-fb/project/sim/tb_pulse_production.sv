`timescale 1ns/1ps
module tb_pulse_production;
 reg clk=0,src_clk=0,rst_n=0,valid=0;
 always #10 clk=~clk;
 always #18.518518519 src_clk=~src_clk;
 wire [11:0] x,y;wire [3:0] led;wire fault;
 motion_link #(.CONTINUOUS_MODE(1)) dut(src_clk,clk,rst_n,valid,3'd1,x,y,led,fault);
 realtime started;
 initial begin
  #100;rst_n=1;repeat(12)@(negedge src_clk);
  valid=1;@(negedge src_clk);valid=0;
  wait(led==1);started=$realtime;
  wait(led==0);
  if($realtime-started!=3000000000.0||x!=12'h666||y!=12'h666||fault)
   $fatal(1,"production pulse duration %f",$realtime-started);
  @(negedge src_clk);valid=1;@(negedge src_clk);valid=0;
  wait(led==1);rst_n=0;#1;if(led!=0)$fatal(1,"reset did not cancel restarted pulse");
  $display("PRODUCTION PULSE PASS: exactly 3000ms, new event re-arms and reset cancels");$finish;
 end
 initial begin #3001000000;$fatal(1,"production duration timeout");end
endmodule
