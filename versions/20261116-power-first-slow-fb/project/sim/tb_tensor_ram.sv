`timescale 1ns/1ps
module tb_tensor_ram;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg wea=0,web=0;reg [7:0] aa=0,ab=1;reg [63:0] da=0,db=0;
 wire [63:0] qa,qb;reg [63:0] expected[0:255];integer k;
 ssvep_tensor_ram dut(clk,wea,web,aa,ab,da,db,qa,qb);
 initial begin
  for(k=0;k<256;k=k+1)expected[k]=64'h8123456789abcdef^(64'(k)<<32)^64'(k*17);
  for(k=0;k<256;k=k+2)begin
   @(negedge clk);aa=k;ab=k+1;da=expected[k];db=expected[k+1];wea=1;web=1;
   @(posedge clk);#1;if(qa!==da||qb!==db)$fatal(1,"tensor dual-write/forward mismatch index=%0d",k);
  end
  @(negedge clk);wea=0;web=0;
  for(k=0;k<256;k=k+1)begin
   @(negedge clk);aa=k;ab=255-k;
   @(posedge clk);#1;if(qa!==expected[k]||qb!==expected[255-k])$fatal(1,"tensor dual-read mismatch index=%0d",k);
  end
  $display("TENSOR RAM PASS: four physical DPBs, all 256 words, simultaneous writes, both read ports and write-through");$finish;
 end
endmodule
