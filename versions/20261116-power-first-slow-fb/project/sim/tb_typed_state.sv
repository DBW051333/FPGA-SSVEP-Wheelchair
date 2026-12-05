`timescale 1ns/1ps
module tb_typed_state;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg we=0;reg [13:0] ra=0,wa=0,rb=0;reg signed [63:0] wd=0;
 wire signed [63:0] qa,qb;
 ssvep_data_ram #(.COMPACT_BAD(1)) dut(clk,we,ra,wa,rb,wd,qa,qb);
 reg [63:0] expected[0:6143];integer i;
 initial begin
  $readmemh("assets/data.hex",expected);
  for(i=0;i<6144;i=i+1)begin
   @(negedge clk);ra=i;rb=6143-i;
   @(posedge clk);#1;
   if(qa!==expected[i]||qb!==expected[6143-i])$fatal(1,"typed initial image mismatch %0d",i);
  end
  for(i=0;i<6144;i=i+1)begin
   @(negedge clk);we=1;wa=i;rb=6143-i;
   wd=(i>=1799&&i<3299)?64'(i&1):(64'h8123456789abcdef^64'(i));expected[i]=wd;
   @(posedge clk);#1;
   if(qa!==wd)$fatal(1,"typed write-through mismatch %0d",i);
  end
  @(negedge clk);we=0;
  for(i=0;i<6144;i=i+1)begin
   @(negedge clk);ra=i;rb=6143-i;
   @(posedge clk);#1;
   if(qa!==expected[i]||qb!==expected[6143-i])$fatal(1,"typed updated image mismatch %0d",i);
  end
  $display("TYPED STATE PASS: 6144 logical addresses, full-width numeric writes and boolean writes, both ports and write-through");
  $finish;
 end
endmodule
