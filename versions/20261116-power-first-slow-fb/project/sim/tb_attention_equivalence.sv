`timescale 1ns/1ps
module tb_attention_equivalence;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,sv=0;
 reg signed [31:0] s0=0,s1=0,s2=0,s3=0;
 wire br,fr,bv,fv,bu,fu,bfault,ffault;
 wire [6:0] bs,fs;wire [2:0] bc,fc;
 baseline_attention_core baseline(clk,rst_n,sv,s0,s1,s2,s3,br,bs,bv,bu,bc,bfault);
 attention_core fast(clk,rst_n,sv,s0,s1,s2,s3,fr,fs,fv,fu,fc,ffault);
 reg [31:0] data[0:1999];reg [31:0] noise=32'h13579abc;
 reg [63:0] bpower[0:7],fpower[0:7];integer pr;
 always @(negedge clk)if(rst_n)begin
  if(baseline.state==8&&baseline.channel==0)begin
   for(integer q=0;q<4;q=q+1)begin bpower[q*2]=baseline.alpha[q];bpower[q*2+1]=baseline.beta[q];end
  end
  if(fast.state==8&&fast.channel==0)begin
   for(integer q=0;q<4;q=q+1)begin fpower[q*2]=fast.alpha[q];fpower[q*2+1]=fast.beta[q];end
  end
 end
 integer j,case_id=0,bcyles=0,fcycles=0;
 integer total_base=0,total_fast=0;
 always @(posedge clk)if(rst_n)begin
  if(!br)bcyles=bcyles+1;
  if(!fr)fcycles=fcycles+1;
 end
 task reset_cores;
 begin
  rst_n=0;sv=0;repeat(4)@(negedge clk);rst_n=1;
  wait(br&&fr);@(negedge clk);bcyles=0;fcycles=0;
 end endtask
 task compare_window;
 begin
  for(j=0;j<500;j=j+1)begin
   @(negedge clk);s0=data[j*4];s1=data[j*4+1];s2=data[j*4+2];s3=data[j*4+3];sv=1;
   @(negedge clk);sv=0;
   while(!br||!fr)@(negedge clk);
  end
  @(negedge clk);
  if({bs,bv,bc,bfault}!=={fs,fv,fc,ffault})$fatal(1,"attention output mismatch case=%0d",case_id);
  if(baseline.total_a!==fast.total_a||baseline.total_b!==fast.total_b||
     baseline.smooth_a!==fast.smooth_a||baseline.smooth_b!==fast.smooth_b)
   $fatal(1,"attention exact power/smoothing mismatch case=%0d base=%0d,%0d fast=%0d,%0d",case_id,baseline.total_a,baseline.total_b,fast.total_a,fast.total_b);
  for(pr=0;pr<8;pr=pr+1)if(bpower[pr]!==fpower[pr])$fatal(1,"per-channel band power mismatch case=%0d index=%0d",case_id,pr);
  if(fcycles>=bcyles)$fatal(1,"parallel DFT did not reduce busy cycles");
  $display("ATTENTION_CYCLES case=%0d baseline=%0d fast=%0d score=%0d valid=%0d channels=%0d",case_id,bcyles,fcycles,fs,fv,fc);
  total_base=total_base+bcyles;total_fast=total_fast+fcycles;
  bcyles=0;fcycles=0;case_id=case_id+1;
 end endtask
 task fixture(input string name);
 begin $readmemh(name,data);reset_cores();compare_window();end endtask
 integer w,i;
 initial begin
  fixture("sim/alpha.hex");fixture("sim/beta.hex");fixture("sim/mixed.hex");
  fixture("sim/dc_offset.hex");fixture("sim/one_bad.hex");fixture("sim/three_bad.hex");
  fixture("sim/flat.hex");fixture("sim/small_signal.hex");fixture("sim/small_dc.hex");
  fixture("sim/too_flat.hex");fixture("sim/large_std.hex");
  reset_cores();
  // Three consecutive windows exercise retention, phase wrap and score smoothing.
  for(w=0;w<3;w=w+1)begin
   for(i=0;i<2000;i=i+1)begin
    noise={noise[30:0],noise[31]^noise[21]^noise[1]^noise[0]};
    data[i]=$signed({1'b0,noise[18:0]})-32'sd262144+32'sd123456;
   end
   compare_window();
  end
  // Both cores must flag a sample presented while their datapaths are busy.
  reset_cores();@(negedge clk);sv=1;@(negedge clk);sv=0;
  repeat(3)@(negedge clk);sv=1;@(negedge clk);sv=0;
  repeat(2)@(negedge clk);
  if(!bfault||!ffault)$fatal(1,"busy-input fault mismatch");
  $display("ATTENTION EQUIVALENCE PASS: 14 exact windows, per-channel power/smoothing/output and overrun; total_baseline=%0d total_fast=%0d",total_base,total_fast);
  $finish;
 end
 initial begin #500000000;$fatal(1,"attention equivalence timeout");end
endmodule
