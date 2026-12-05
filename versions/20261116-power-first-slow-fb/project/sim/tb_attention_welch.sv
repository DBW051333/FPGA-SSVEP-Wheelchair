`timescale 1ns/1ps
module tb_attention_welch;
 GSR GSR(.GSRI(1'b1));
 reg clk=0; always #5 clk=~clk;
 reg rst=0,sv=0;
 reg signed [31:0] a,b,c,d;
 wire ready,valid,updated,fault;
 wire [6:0] score;
 wire [2:0] channels;
 attention_welch dut(clk,rst,sv,a,b,c,d,ready,score,valid,updated,channels,fault);
 wire ref_ready,ref_valid,ref_updated,ref_fault;
 wire [6:0] ref_score;
 wire [2:0] ref_channels;
 attention_bandpower_reference ref_dut(clk,rst,sv,a,b,c,d,ref_ready,ref_score,
                                      ref_valid,ref_updated,ref_channels,ref_fault);
 always @(negedge clk) if(rst&&{ready,updated,valid,score,channels,fault}
     !=={ref_ready,ref_updated,ref_valid,ref_score,ref_channels,ref_fault})
  $fatal(1,"divider rewrite changed score or handshake");
 reg [31:0] data[0:5999];
 reg [15:0] expected[0:40];
 integer i,n=0,delta,max_delta=0;
 always @(negedge clk) if(updated) begin
  delta=int'(score)-int'(expected[n][7:0]);
  if(delta<0) delta=-delta;
  if(delta>max_delta)max_delta=delta;
  if(n>40||!valid||fault||channels!=expected[n][10:8]||delta>2)
    $fatal(1,"Window %0d score %0d expected %0d channels %0d expected %0d",n,score,expected[n][7:0],channels,expected[n][10:8]);
  n=n+1;
 end
 initial begin
  $readmemh("sim/attention_samples.hex",data);
  $readmemh("sim/attention_expected.hex",expected);
  repeat(4) @(negedge clk);rst=1;
  for(i=0;i<1500;i=i+1)begin
   @(negedge clk);while(!ready) @(negedge clk);
   {a,b,c,d}={data[4*i],data[4*i+1],data[4*i+2],data[4*i+3]};sv=1;
   @(negedge clk);sv=0;
   // Exercise one 125-Hz arrival during each spectral scan at 27 MHz.
   // Outside scans, accelerate the samples to keep the regression short.
   if(i>=499 && (i-499)%25==0 && i!=1499)
    repeat(216000) @(negedge clk);
   else
    wait(ready);
  end
  repeat(4) @(negedge clk);
  if(n!=41)$fatal(1,"Expected 41 windows, got %0d",n);
  $display("ATTENTION WELCH PASS: %0d windows, max score error %0d",n,max_delta);
  $finish;
 end
endmodule

