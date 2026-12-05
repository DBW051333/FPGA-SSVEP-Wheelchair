`timescale 1ns/1ps
module tb_reference_dpb;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg [11:0] a=0,b=0;wire signed [63:0] qa,qb,ga,gb;
 ssvep_reference_rom dut(clk,a,b,qa,qb);
 ssvep_reference_rom_generic golden(clk,a,b,ga,gb);
 reg [31:0] image[0:3071];integer i,j;
 task check;
 begin
  @(posedge clk);#1;
  if(qa!==ga||qb!==gb||qa!=={{32{image[a][31]}},image[a]}||qb!=={{32{image[b][31]}},image[b]})
   $fatal(1,"Reference ROM mismatch a=%d b=%d qa=%h ga=%h qb=%h gb=%h",a,b,qa,ga,qb,gb);
 end endtask
 initial begin
  $readmemh("assets/reference.hex",image);
  // Every address on both ports, simultaneous independent bank transitions.
  #100;
  for(j=0;j<3;j=j+1)for(i=0;i<3072;i=i+1)begin
   @(negedge clk);a=i;b=(3071-i+j*1024)%3072;check();
  end
  // Cross-product of boundary addresses and same-address reads.
  for(i=0;i<3072;i=i+1023)for(j=0;j<3072;j=j+1023)begin
   @(negedge clk);a=i;b=j;check();
  end
  $display("REFERENCE DPB PASS: both ports bit-exact, unchanged one-cycle latency");$finish;
 end
endmodule

