`timescale 1ns/1ps
module tb_timing;
 reg passed=0;
 reg clk=0;always #6.734 clk=~clk;
 reg rst_n=0;
 wire [11:0] x;wire [10:0] y;wire de,hs,vs,ft;
 video_timing dut(clk,rst_n,x,y,de,hs,vs,ft);
 integer i,active=0,hsc=0,vsc=0,frames=0;
 initial begin
  repeat(3) @(negedge clk);rst_n=1;
  for(i=0;i<1237500;i=i+1) begin
   if(x!==i%1650||y!==i/1650) $fatal(1,"scan order");
   active=active+de;hsc=hsc+hs;vsc=vsc+vs;frames=frames+ft;
   @(negedge clk);
  end
  if(active!=921600||hsc!=30000||vsc!=8250||frames!=1||x!==0||y!==0)
   $fatal(1,"timing totals %d %d %d %d",active,hsc,vsc,frames);
  $display("720P TIMING PASS: 1650x750, active 1280x720, HS40, VS5");passed=1;$finish;
 end
endmodule
