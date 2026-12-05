`timescale 1ns/1ps
module tb_five_stimulus;
 reg clk=0,rst=0,frame=0;always #5 clk=~clk;
 wire [39:0] luminance;wire [4:0] bright;reg [4:0] previous;integer rises[0:4];integer f,k;
 ssvep_stimulus dut(clk,rst,frame,bright,luminance);
 initial begin
  for(k=0;k<5;k=k+1)rises[k]=0;
  repeat(3)@(negedge clk);rst=1;previous=bright;
  if(luminance!=={5{8'd128}})$fatal(1,"sine zero phase must be middle gray");
  for(f=0;f<60;f=f+1)begin
   frame=1;@(negedge clk);frame=0;
   for(k=0;k<5;k=k+1)begin if(bright[k]&&!previous[k])rises[k]=rises[k]+1;end
   previous=bright;
   for(k=0;k<5;k=k+1)if(luminance[k*8+:8]!==dut.sine_level(dut.phase[k]))$fatal(1,"sine level mismatch");
   repeat(2)@(negedge clk);
   if(bright!==previous)$fatal(1,"stimulus changed between frame ticks");
  end
  if(rises[0]!=7||rises[1]!=9||rises[2]!=11||rises[3]!=15||rises[4]!=17)$fatal(1,"incorrect frequency cycles");
  $display("FIVE STIMULUS PASS: 7/9/11/15/17 cycles per 60 frames; no intra-frame edges");$finish;
 end
endmodule
