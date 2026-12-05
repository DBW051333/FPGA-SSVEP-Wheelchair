`timescale 1ns/1ps
module tb_direct_watchdog;
 reg clk=0,src=0,run_=1,rst=0,valid=0;always #5 clk=~clk;always #7 if(run_)src=~src;
 wire [11:0] x,y;wire [3:0] led;wire mf,pf;wire [5:0] keys;
 motion_link #(.PULSE_CYCLES(200),.HEARTBEAT_CYCLES(3),.WATCHDOG_CYCLES(30),.CONTINUOUS_MODE(1),.DIRECT_EXECUTION(1)) m(src,clk,rst,valid,3'd1,x,y,led,mf);
 panel_key_link #(.PULSE_CYCLES(200),.HEARTBEAT_CYCLES(3),.WATCHDOG_CYCLES(30),.CONTINUOUS_MODE(1),.DIRECT_EXECUTION(1)) p(src,clk,rst,valid,3'd5,keys,pf);
 integer i;
 initial begin
  repeat(5)@(negedge clk);rst=1;repeat(15)@(negedge src);
  valid=1;@(negedge src);valid=0;wait(led==1&&keys==6'b010000);
  @(negedge src);run_=0;
  repeat(100)@(negedge clk);if(led!=1||keys!=6'b010000||mf||pf)$fatal(1,"heartbeat cut direct action");
  repeat(120)@(negedge clk);if(led!=0||keys!=0||x!=12'h666||y!=12'h666)$fatal(1,"direct timer failed to expire");
  run_=1;repeat(20)@(negedge src);valid=1;@(negedge src);valid=0;
  wait(led==1&&keys!=0);rst=0;#1;if(led!=0||keys!=0)$fatal(1,"reset did not cancel");
  $display("DIRECT WATCHDOG PASS: no heartbeat cutoff, timed release and reset cancellation");$finish;
 end
 initial begin #100000;$fatal(1,"direct test timeout");end
endmodule
