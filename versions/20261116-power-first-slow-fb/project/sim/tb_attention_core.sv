`timescale 1ns/1ps
module tb_attention_core;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;reg rst_n=0,sv=0;
 reg signed [31:0] s0=0,s1=0,s2=0,s3=0;
 wire ready,valid,updated,fault;wire [6:0] score;wire [2:0] channels;
 reg [31:0] data[0:1999];integer j;
 attention_core dut(clk,rst_n,sv,s0,s1,s2,s3,ready,score,valid,updated,channels,fault);
 always @(negedge clk) if(dut.state==15) $display("QUALITY %d var=%d sq=%d sumsq=%d lo=%d hi=%d clip=%b ok=%b",dut.channel,dut.variance_n2,dut.n_squares,dut.sum_squared,dut.lo[dut.channel],dut.hi[dut.channel],dut.clipped,dut.channel_ok);
 task feed;
 begin
 rst_n=0;repeat(3)@(negedge clk);rst_n=1;wait(ready);
 for(j=0;j<500;j=j+1)begin
  @(negedge clk);s0=data[j*4];s1=data[j*4+1];s2=data[j*4+2];s3=data[j*4+3];sv=1;
  @(negedge clk);sv=0;wait(!ready);wait(ready);
 end
 repeat(2)@(negedge clk);
 end endtask
 initial begin
$readmemh("sim/alpha.hex",data);feed();
 if(valid!==1'b1||channels!=4||fault) $fatal(1,"alpha validity/channels/fault %d %d %d",valid,channels,fault);
if(score<0||score>2)$fatal(1,"alpha score %d expected 0",score);
$display("CASE alpha PASS score=%d channels=%d",score,channels);
$readmemh("sim/beta.hex",data);feed();
 if(valid!==1'b1||channels!=4||fault) $fatal(1,"beta validity/channels/fault %d %d %d",valid,channels,fault);
if(score<98||score>100)$fatal(1,"beta score %d expected 100",score);
$display("CASE beta PASS score=%d channels=%d",score,channels);
$readmemh("sim/mixed.hex",data);feed();
 if(valid!==1'b1||channels!=4||fault) $fatal(1,"mixed validity/channels/fault %d %d %d",valid,channels,fault);
if(score<31||score>35)$fatal(1,"mixed score %d expected 33",score);
$display("CASE mixed PASS score=%d channels=%d",score,channels);
$readmemh("sim/dc_offset.hex",data);feed();
 if(valid!==1'b1||channels!=4||fault) $fatal(1,"dc_offset validity/channels/fault %d %d %d",valid,channels,fault);
if(score<31||score>35)$fatal(1,"dc_offset score %d expected 33",score);
$display("CASE dc_offset PASS score=%d channels=%d",score,channels);
$readmemh("sim/one_bad.hex",data);feed();
 if(valid!==1'b1||channels!=3||fault) $fatal(1,"one_bad validity/channels/fault %d %d %d",valid,channels,fault);
if(score<61||score>65)$fatal(1,"one_bad score %d expected 63",score);
$display("CASE one_bad PASS score=%d channels=%d",score,channels);
$readmemh("sim/three_bad.hex",data);feed();
 if(valid!==1'b0||channels!=1||fault) $fatal(1,"three_bad validity/channels/fault %d %d %d",valid,channels,fault);
$display("CASE three_bad PASS score=%d channels=%d",score,channels);
$readmemh("sim/flat.hex",data);feed();
 if(valid!==1'b0||channels!=0||fault) $fatal(1,"flat validity/channels/fault %d %d %d",valid,channels,fault);
$display("CASE flat PASS score=%d channels=%d",score,channels);
$readmemh("sim/small_signal.hex",data);feed();
 if(valid!==1'b1||channels!=4||fault) $fatal(1,"small_signal validity/channels/fault %d %d %d",valid,channels,fault);
if(score<31||score>35)$fatal(1,"small_signal score %d expected 33",score);
$display("CASE small_signal PASS score=%d channels=%d",score,channels);
$readmemh("sim/small_dc.hex",data);feed();
 if(valid!==1'b1||channels!=4||fault) $fatal(1,"small_dc validity/channels/fault %d %d %d",valid,channels,fault);
if(score<31||score>35)$fatal(1,"small_dc score %d expected 33",score);
$display("CASE small_dc PASS score=%d channels=%d",score,channels);
$readmemh("sim/too_flat.hex",data);feed();
 if(valid!==1'b0||channels!=0||fault) $fatal(1,"too_flat validity/channels/fault %d %d %d",valid,channels,fault);
$display("CASE too_flat PASS score=%d channels=%d",score,channels);
$readmemh("sim/large_std.hex",data);feed();
 if(valid!==1'b0||channels!=0||fault) $fatal(1,"large_std validity/channels/fault %d %d %d",valid,channels,fault);
$display("CASE large_std PASS score=%d channels=%d",score,channels);
$display("ATTENTION CORE PASS");$finish;end
 initial begin #200000000;$fatal(1,"timeout");end
endmodule
