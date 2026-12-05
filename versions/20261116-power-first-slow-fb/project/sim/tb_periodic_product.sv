`timescale 1ns/1ps
module tb_periodic_product;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,valid=0;reg signed [64:0] a;reg signed [31:0] b;
 wire done;wire signed [96:0] product;
 ssvep_periodic_product dut(clk,rst_n,valid,a,b,done,product);
 reg [96:0] expected[0:1023];
 integer f,n,i,rc,received=0;reg [96:0] ex;
 always @(posedge clk)if(rst_n&&done)begin
  if(product!==expected[received])$fatal(1,"periodic product mismatch index=%0d",received);
  received=received+1;
 end
 initial begin
  f=$fopen("sim/fixtures/periodic_product.txt","r");
  rc=$fscanf(f,"%d\n",n);
  repeat(4)@(negedge clk);rst_n=1;
  for(i=0;i<n;i=i+1)begin
   rc=$fscanf(f,"%h %h %h\n",a,b,ex);if(rc!=3)$fatal(1,"fixture missing");
   expected[i]=ex;valid=1;@(negedge clk);
   if(i%7==0)begin valid=0;@(negedge clk);end
  end
  valid=0;repeat(8)@(negedge clk);
  if(received!=n)$fatal(1,"missing product");
  // Reset while products are in flight, then require no stale completion.
  valid=1;@(negedge clk);rst_n=0;valid=0;
  repeat(2)@(negedge clk);rst_n=1;repeat(6)begin
   @(negedge clk);if(done)$fatal(1,"stale product after reset");
  end
  $display("PERIODIC PRODUCT PASS: %0d independent 65x32 signed cases, gaps, streaming and in-flight reset",n);$finish;
 end
 initial begin #100000;$fatal(1,"product timeout");end
endmodule
