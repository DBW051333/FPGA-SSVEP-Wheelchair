`timescale 1ns/1ps
module tb_matrix_hardware;
 reg clk=0;always #5 clk=~clk;reg rst_n=0,start=0,transpose=0;
 wire done,fault,pv,pd,ov,wea,web;wire [7:0] aa,ab;
 wire signed [63:0] pa,pb,rounded,da,db;wire signed [127:0] product;
 reg signed [63:0] qa,qb;reg [63:0] memory[0:255];
 ssvep_matrix_mac dut(clk,rst_n,start,transpose,4'd0,4'd1,4'd2,done,fault,
  aa,ab,wea,web,da,db,qa,qb,pv,pa,pb,pd,product);
 ssvep_product_pipe multiplier(clk,rst_n,pv,pa,pb,pd,product,rounded,ov);
 always @(posedge clk)begin
  if(wea)begin memory[aa]<=da;qa<=da;end else qa<=memory[aa];
  if(web)begin memory[ab]<=db;qb<=db;end else qb<=memory[ab];
 end
 integer f,n,c,k,rc,tr,er,ticks;reg [63:0] a[0:15],b[0:15],expected[0:15];
 initial begin
  f=$fopen("sim/fixtures/matrix_hardware.txt","r");rc=$fscanf(f,"%d\n",n);
  repeat(4)@(negedge clk);rst_n=1;
  for(c=0;c<n;c=c+1)begin
   rc=$fscanf(f,"%d %d\n",tr,er);
   for(k=0;k<16;k=k+1)rc=$fscanf(f,"%h\n",a[k]);
   for(k=0;k<16;k=k+1)rc=$fscanf(f,"%h\n",b[k]);
   for(k=0;k<16;k=k+1)rc=$fscanf(f,"%h\n",expected[k]);
   @(negedge clk);for(k=0;k<16;k=k+1)begin memory[k]=a[k];memory[16+k]=b[k];end
   transpose=tr;start=1;@(negedge clk);start=0;
   wait(dut.state==dut.STREAM);@(negedge clk);
   // The cached left operand remains valid even if its RAM bank changes.
   for(k=0;k<16;k=k+1)memory[k]=0;
   ticks=0;
   while(!done)begin @(negedge clk);ticks=ticks+1;if(ticks>110)$fatal(1,"matrix timeout");end
   if(fault!==er[0])$fatal(1,"matrix fault mismatch case=%0d",c);
   for(k=0;k<16;k=k+1)if(memory[32+k]!==expected[k])$fatal(1,"matrix value mismatch case=%0d cell=%0d",c,k);
  end
  @(negedge clk);start=1;@(negedge clk);start=0;repeat(40)@(negedge clk);rst_n=0;
  repeat(3)@(negedge clk);rst_n=1;repeat(20)begin @(negedge clk);if(done)$fatal(1,"stale matrix completion after reset");end
  $display("MATRIX HARDWARE PASS: %0d independent signed/transpose/overflow cases, operand residency and in-flight reset",n);$finish;
 end
 initial begin #1000000;$fatal(1,"matrix test timeout");end
endmodule
