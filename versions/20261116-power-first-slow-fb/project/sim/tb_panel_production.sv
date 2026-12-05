`timescale 1ns/1ps
module tb_panel_production;
 reg clk=0,src=0,rst=0,valid=0;always #10 clk=~clk;always #18.518518519 src=~src;
 wire [5:0] keys;wire fault;
 panel_key_link #(.CONTINUOUS_MODE(1)) dut(src,clk,rst,valid,3'd6,keys,fault);
 realtime began;
 initial begin
  #100;rst=1;repeat(12)@(negedge src);valid=1;@(negedge src);valid=0;
  wait(keys!=0);began=$realtime;if(keys!=6'b100000)$fatal(1,"production SOS key");
  wait(keys==0);if($realtime-began!=3000000000.0||fault)$fatal(1,"production key pulse not 3000ms");
  @(negedge src);valid=1;@(negedge src);valid=0;wait(keys!=0);rst=0;#1;
  if(keys!=0)$fatal(1,"reset did not cancel restarted key pulse");
  $display("PANEL PRODUCTION PASS: exact 3000ms pulse and explicit re-arm and reset cancellation at production clocks");$finish;
 end
 initial begin #3100000000;$fatal(1,"production key timeout");end
endmodule
