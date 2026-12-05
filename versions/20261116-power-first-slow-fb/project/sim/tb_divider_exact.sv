`timescale 1ns/1ps
module tb_divider_exact;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,start=0;reg [2:0] op=1;
 reg signed [63:0] a=0,b=1;reg signed [127:0] wide=0;
 wire slow_busy,slow_done,slow_error,fast_busy,fast_done,fast_error;
 wire signed [63:0] slow_value,fast_value;wire signed [127:0] sp,fp;
 qmath #(.ENABLE_MULTIPLY(0)) slow(clk,rst_n,start,op,a,b,wide,slow_busy,slow_done,slow_error,slow_value,sp);
 qmath #(.ENABLE_MULTIPLY(0),.FAST_DIVIDE(1),.RADIX4_DIVIDE(1)) fast(clk,rst_n,start,op,a,b,wide,fast_busy,fast_done,fast_error,fast_value,fp);
 integer f,n,k,rc,operation,expected_error,ticks,slow_ticks,fast_ticks,total_slow=0,total_fast=0;
 reg signed [63:0] expected,sv,fv;
 reg se,fe,seen_slow,seen_fast;
 initial begin
  f=$fopen("sim/fixtures/divider_exact.txt","r");if(f==0)$fatal(1,"missing exact divider fixtures");
  rc=$fscanf(f,"%d\n",n);
  repeat(4)@(negedge clk);rst_n=1;
  for(k=0;k<n;k=k+1)begin
   @(negedge clk);
   rc=$fscanf(f,"%d %h %h %h %h %d\n",operation,a,b,wide,expected,expected_error);
   if(rc!=6)$fatal(1,"fixture format");op=operation;start=1;
   @(negedge clk);start=0;seen_slow=0;seen_fast=0;ticks=0;
   while(!seen_slow||!seen_fast)begin
    if(slow_done&&!seen_slow)begin seen_slow=1;sv=slow_value;se=slow_error;slow_ticks=ticks;end
    if(fast_done&&!seen_fast)begin seen_fast=1;fv=fast_value;fe=fast_error;fast_ticks=ticks;end
    if(!seen_slow||!seen_fast)begin @(negedge clk);ticks=ticks+1;if(ticks>200)$fatal(1,"arithmetic timeout");end
   end
   if(sv!==expected||fv!==expected||se!==expected_error[0]||fe!==expected_error[0])
    $fatal(1,"divider case %0d op=%0d slow=%0d fast=%0d expected=%0d errors=%b%b expected=%0d",k,op,sv,fv,expected,se,fe,expected_error);
   total_slow=total_slow+slow_ticks;total_fast=total_fast+fast_ticks;
  end
  if(total_fast>=total_slow)$fatal(1,"no divider speed improvement");
  $display("DIVIDER EXACT PASS: %0d independent integer cases, total_slow=%0d total_fast=%0d",n,total_slow,total_fast);
  $finish;
 end
 initial begin #5000000;$fatal(1,"divider test timeout");end
endmodule
