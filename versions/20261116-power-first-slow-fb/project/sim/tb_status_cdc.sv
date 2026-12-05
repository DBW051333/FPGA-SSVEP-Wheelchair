`timescale 1ns/1ps
module tb_status_cdc;
 reg a=0,b=0;always #7 a=~a;always #5 b=~b;
 reg rst=0,tick=0;reg [23:0] data=0;wire [23:0] result;
 status_cdc dut(a,rst,data,b,rst,tick,result);
 integer i;reg [23:0] previous;
 initial begin
  #40;rst=1;
  for(i=0;i<20;i=i+1)begin
   @(negedge a);data={i[7:0],~i[7:0],i[7:0]};
   repeat(20)@(negedge b);
   previous=result;repeat(4)begin @(negedge b);if(result!==previous)$fatal(1,"mid-frame update");end
   tick=1;@(negedge b);tick=0;
   if(result!==data)$fatal(1,"torn/stale mailbox %h %h",result,data);
  end
  $display("STATUS CDC PASS: atomic values, updates only at frame boundary");$finish;
 end
endmodule
