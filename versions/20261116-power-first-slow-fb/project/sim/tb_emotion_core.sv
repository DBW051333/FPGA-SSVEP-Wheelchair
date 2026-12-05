`timescale 1ns/1ps
module tb_emotion_core;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,enable=1,valid=0,gap=0;reg [255:0] samples=0;
 wire busy,done,overrun;wire [1:0] label;wire signed [15:0] s0,s1,s2;
 emotion_core dut(clk,rst_n,enable,valid,gap,samples,busy,done,label,s0,s1,s2,overrun);
 reg [31:0] input_data[0:999];reg [15:0] expected[0:23];
 integer test_id,t,c;reg [511:0] name;
 initial begin
  $readmemh("sim/fixtures/emotion_expected.hex",expected);
  repeat(4)@(negedge clk);rst_n=1;
  for(test_id=0;test_id<6;test_id=test_id+1)begin
   $sformat(name,"sim/fixtures/emotion_input_%0d.hex",test_id);$readmemh(name,input_data);
   for(t=0;t<125;t=t+1)begin
    @(negedge clk);for(c=0;c<8;c=c+1)samples[c*32+:32]=input_data[t*8+c];valid=1;
    @(negedge clk);valid=0;
   end
   wait(done);@(negedge clk);
   if(label!==expected[test_id*4][1:0]||s0!==expected[test_id*4+1]||
      s1!==expected[test_id*4+2]||s2!==expected[test_id*4+3])
    $fatal(1,"vector %0d mismatch label=%0d scores=%0d,%0d,%0d expected=%0d,%0d,%0d,%0d",
     test_id,label,s0,s1,s2,expected[test_id*4],$signed(expected[test_id*4+1]),
     $signed(expected[test_id*4+2]),$signed(expected[test_id*4+3]));
   $display("EXACT vector %0d label=%0d logits=%0d,%0d,%0d",test_id,label,s0,s1,s2);
  end
  // Discontinuity discards a partial window; it must not emit a partial result.
  @(negedge clk);valid=1;repeat(30)@(negedge clk);valid=0;gap=1;
  @(negedge clk);gap=0;
  repeat(300)begin @(negedge clk);if(done||busy)$fatal(1,"partial window survived gap");end
  enable=0;@(negedge clk);if(busy||done)$fatal(1,"disable failed");
  $display("EMOTION CORE PASS: 6 bit-exact vectors, signed saturation, DC, gap, disable");$finish;
 end
 initial begin #10000000;$fatal(1,"emotion timeout state=%d",dut.state);end
endmodule
