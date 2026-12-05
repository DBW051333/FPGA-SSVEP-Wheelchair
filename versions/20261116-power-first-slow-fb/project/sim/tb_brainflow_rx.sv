`timescale 1ns/1ps
module tb_brainflow_rx;
 reg clk=0;always #5 clk=~clk;reg rst_n=0,bv=0,be=0;reg [7:0] data=0;
 wire sv,overrun;wire signed [31:0] s0,s1,s2,s3;wire [15:0] seq;
 wire [31:0] malformed;
 attention_cyton_rx #(.CLOCK_HZ(10000)) dut(clk,rst_n,bv,be,data,sv,1'b1,s0,s1,s2,s3,seq,overrun,malformed,,,,);
 reg [31:0] expected[0:23];integer outputs=0,base;reg signed [63:0] delta;
 task byte_(input [7:0] b);begin @(negedge clk);bv=1;data=b;@(negedge clk);bv=0;end endtask
 task packet(input integer id,input integer a,b,c,d,input [7:0] footer);
 reg [23:0] raw;integer i;
 begin
  byte_(8'ha0);byte_(id);
  for(i=0;i<8;i=i+1)begin
   case(i)0:raw=a;1:raw=b;2:raw=c;3:raw=d;default:raw=0;endcase
   byte_(raw[23:16]);byte_(raw[15:8]);byte_(raw[7:0]);
  end
  repeat(6)byte_(0);byte_(footer);repeat(2)@(negedge clk);
 end endtask
 always @(negedge clk)if(sv)begin
  if(outputs>=6)$fatal(1,"extra selected-row sample");
  base=outputs*4;
  delta=$signed(s0)-$signed(expected[base]);if(delta< -1||delta>1)$fatal(1,"BrainFlow channel1 scale/sign mismatch");
  delta=$signed(s1)-$signed(expected[base+1]);if(delta< -1||delta>1)$fatal(1,"BrainFlow channel2 scale/sign mismatch");
  delta=$signed(s2)-$signed(expected[base+2]);if(delta< -1||delta>1)$fatal(1,"BrainFlow channel3 scale/sign mismatch");
  delta=$signed(s3)-$signed(expected[base+3]);if(delta< -1||delta>1)$fatal(1,"BrainFlow channel4 scale/sign mismatch");
  outputs=outputs+1;
 end
 initial begin
  $readmemh("sim/brainflow_q8.hex",expected);repeat(3)@(negedge clk);rst_n=1;
  packet(1,-8388608,-1,0,8388607,8'hc0); // Publish without any preceding even frame.
  if(outputs!=1||seq!=0)$fatal(1,"initial odd frame was discarded");
  packet(2,888,888,888,888,8'hc0);
  packet(5,1234,-2345,3456,-4567,8'hc0); // Missing adjacent even ID 4.
  if(outputs!=2||seq!=2)$fatal(1,"missing even frame blocked selected Cyton rows");
  packet(6,777,777,777,777,8'hc0);packet(7,-777,888,-999,1111,8'hc6);
  packet(9,123,123,123,123,8'h00); // Invalid footer must not publish.
  packet(11,0,10000,-10000,42,8'hc0);
  packet(255,1,2,3,4,8'hc0);packet(0,99,99,99,99,8'hc0);packet(1,-5,-6,-7,-8,8'hc0);
  if(outputs!=6||seq!=128||overrun||malformed!=1)$fatal(1,"wrap/footer/framing result");
  $display("BRAINFLOW RX PASS: signed Q8 within 1 LSB, Cyton rows, odd-frame publication, loss, wrap, bad footer");$finish;
 end
 initial begin #1000000;$fatal(1,"decoder timeout");end
endmodule
