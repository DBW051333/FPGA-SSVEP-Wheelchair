`timescale 1ns/1ps
`include "ssvep_hardware_layout.vh"
module tb_batch_sos;
 reg clk=0;always #5 clk=~clk;reg rst_n=0,start=0,mode=0,skip=0;
 reg [2:0] band=0;reg [3:0] initialize=0;reg [255:0] samples=0;
 wire done,fault,we,pv,pd,ov;wire [255:0] filtered;wire [13:0] aa,ab;
 wire signed [63:0] wd,pa,pb,rounded;wire signed [127:0] product;
 reg signed [63:0] qa,qb;reg [63:0] memory[0:6143],window_input[0:1247];
 ssvep_batch_sos dut(clk,rst_n,start,mode,skip,band,initialize,samples,done,fault,filtered,
  aa,ab,we,wd,qa,qb,pv,pa,pb,pd,ov,rounded);
 ssvep_product_pipe multiplier(clk,rst_n,pv,pa,pb,pd,product,rounded,ov);
 always @(posedge clk)begin
  if(we)begin memory[aa]<=wd;qa<=wd;end else qa<=memory[aa];
  qb<=memory[ab];
 end
 integer f,n,c,k,rc,bi,sk,ticks;reg [63:0] expected;reg [255:0] expected_samples;
 task run_filter;
 begin
  @(negedge clk);start=1;@(negedge clk);start=0;ticks=0;
  while(!done)begin @(negedge clk);ticks=ticks+1;if(ticks>100000)$fatal(1,"batch SOS timeout");end
  if(fault)$fatal(1,"batch SOS fault case=%0d",c);
 end endtask
 initial begin
  $readmemh("assets/data.hex",memory);$readmemh("sim/fixtures/sos_window_input.hex",window_input);
  repeat(4)@(negedge clk);rst_n=1;
  f=$fopen("sim/fixtures/sos_pre_hardware.txt","r");rc=$fscanf(f,"%d\n",n);
  for(c=0;c<n;c=c+1)begin
   rc=$fscanf(f,"%h %h %h\n",initialize,samples,expected_samples);mode=0;run_filter();
   if(filtered!==expected_samples)$fatal(1,"prefilter output mismatch frame=%0d",c);
   for(k=0;k<72;k=k+1)begin rc=$fscanf(f,"%h\n",expected);if(memory[17+k]!==expected)$fatal(1,"prefilter state mismatch frame=%0d word=%0d",c,k);end
  end
  for(k=0;k<1248;k=k+1)memory[3299+k]=window_input[k];
  f=$fopen("sim/fixtures/sos_window_hardware.txt","r");rc=$fscanf(f,"%d\n",n);
  for(c=0;c<n;c=c+1)begin
   rc=$fscanf(f,"%d %d\n",bi,sk);mode=1;band=bi;skip=sk;run_filter();
   for(k=0;k<1000;k=k+1)begin rc=$fscanf(f,"%h\n",expected);if(memory[4547+k]!==expected)$fatal(1,"window filter mismatch case=%0d word=%0d",c,k);end
   $display("BATCH_SOS_CYCLES band=%0d skip=%0d cycles=%0d",band,skip,ticks);
  end
  $display("BATCH SOS PASS: 24 four-channel prefilter frames and 10 complete windows, exact outputs and persistent states");$finish;
 end
 initial begin #100000000;$fatal(1,"SOS test timeout");end
endmodule
