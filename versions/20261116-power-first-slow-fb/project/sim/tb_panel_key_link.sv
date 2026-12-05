`timescale 1ns/1ps
module tb_panel_key_link;
 reg clk=0,src=0,rst=0,valid=0,freeze=0;reg [2:0] code=0;
 always #5 clk=~clk;always #7 if(!freeze)src=~src;
 wire [5:0] keys;wire fault;
 panel_key_link #(.PULSE_CYCLES(100),.HEARTBEAT_CYCLES(8),.WATCHDOG_CYCLES(100)) dut(src,clk,rst,valid,code,keys,fault);
 task arm;begin rst=0;valid=0;repeat(8)@(negedge clk);rst=1;repeat(12)@(negedge src);end endtask
 task send(input [2:0] c);begin @(negedge src);code=c;valid=1;@(negedge src);valid=0;end endtask
 realtime began;
 initial begin
  for(integer c=1;c<=6;c=c+1)begin
   arm();send(c);wait(keys!=0);began=$realtime;if(keys!==(6'b1<<(c-1)))$fatal(1,"wrong key");
   wait(keys==0);if($realtime-began!=1000.0)$fatal(1,"key pulse duration");
   send(c);repeat(40)@(negedge clk);if(keys!=0)$fatal(1,"duplicate key replayed");
  end
  arm();send(0);repeat(40)@(negedge clk);if(keys!=0)$fatal(1,"invalid key");
  arm();send(6);wait(keys!=0);rst=0;#1;if(keys!=0)$fatal(1,"reset not immediate");
  arm();send(1);wait(keys!=0);freeze=1;repeat(120)@(negedge clk);
  if(!fault||keys!=0)$fatal(1,"watchdog failed");freeze=0;repeat(50)@(negedge clk);
  if(keys!=0)$fatal(1,"watchdog recovery replay");
  $display("PANEL KEY LINK PASS: six one-hot keys, exact pulse, no replay, reset and watchdog");$finish;
 end
 initial begin #100000;$fatal(1,"panel key link timeout");end
endmodule
