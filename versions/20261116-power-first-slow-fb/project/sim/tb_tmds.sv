`timescale 1ns/1ps
module tb_tmds;
 reg passed=0;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,de=0,c0=0,c1=0;reg [7:0] data=0;
 wire [9:0] symbol;
 tmds_encode dut(clk,rst_n,data,de,c0,c1,symbol);
 reg [7:0] recovered,q;integer i,j,k,rd=0,ones;
 reg [9:0] controls[0:3];
 initial begin
  controls[0]=10'b1101010100;controls[1]=10'b0010101011;
  controls[2]=10'b0101010100;controls[3]=10'b1010101011;
  repeat(3) @(negedge clk);rst_n=1;
  for(i=0;i<4;i=i+1) begin
   {c1,c0}=i;@(negedge clk);
   if(symbol!==controls[i]) $fatal(1,"control symbol");
  end
  de=1;
  for(i=0;i<4096;i=i+1) begin
   // All values, followed by a pseudo-random sequence.
   data=(i<256)?i:$random;@(negedge clk);
   q=symbol[9]?~symbol[7:0]:symbol[7:0];
   recovered[0]=q[0];
   for(j=1;j<8;j=j+1) recovered[j]=q[j]^q[j-1]^(!symbol[8]);
   if(recovered!==data) $fatal(1,"TMDS round trip %d",i);
   ones=0;for(k=0;k<10;k=k+1) ones=ones+symbol[k];
   rd=rd+2*ones-10;
   if(rd>8||rd< -8) $fatal(1,"unbounded disparity %d",rd);
   if(dut.disparity!=rd) $fatal(1,"tracked disparity disagrees");
  end
  de=0;{c1,c0}=0;@(negedge clk);
  if(dut.disparity!==0) $fatal(1,"blanking disparity reset");
  $display("TMDS PASS: 4096 RGB bytes decoded, bounded disparity, four control symbols");passed=1;$finish;
 end
endmodule
