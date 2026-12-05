`timescale 1ns/1ps
module tb_ram_compact;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg we=0;reg [13:0] ra=0,wa=0,rb=0;reg signed [63:0] wd=0;wire signed [63:0] qa,qb;
 ssvep_data_ram dut(clk,we,ra,wa,rb,wd,qa,qb);
 reg [63:0] expected[0:6143];integer i;
 initial begin
  $readmemh("assets/data.hex",expected);
  for(i=0;i<6144;i=i+1)begin
   @(negedge clk);ra=i;rb=6143-i;
   @(posedge clk);#1;
   if(qa!==expected[i]||qb!==expected[6143-i])$fatal(1,"initial mismatch %d",i);
  end
  // Exercise every address after writes, including both sides of bank boundary.
  for(i=0;i<6144;i=i+1)begin
   @(negedge clk);we=1;wa=i;wd=64'h8123456789abcdef^i;expected[i]=wd;
   @(posedge clk);#1;
  end
  @(negedge clk);we=0;
  for(i=0;i<6144;i=i+1)begin
   @(negedge clk);ra=i;rb=6143-i;
   @(posedge clk);#1;
   if(qa!==expected[i]||qb!==expected[6143-i])$fatal(1,"write/read mismatch %d",i);
  end
  $display("COMPACT RAM PASS: full image, both read ports, all writes and bank boundary");$finish;
 end
endmodule

