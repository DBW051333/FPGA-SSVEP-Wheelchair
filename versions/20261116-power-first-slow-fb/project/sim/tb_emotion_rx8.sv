`timescale 1ns/1ps
module tb_emotion_rx8;
 reg clk=0;always #5 clk=~clk;reg rst_n=0,bv=0,be=0;reg [7:0] bd=0;
 wire valid,gap;wire [255:0] samples;wire [15:0] seq;
 emotion_rx8 #(.CLOCK_HZ(10000)) dut(clk,rst_n,bv,be,bd,valid,samples,gap,seq);
 integer received=0,gaps=0,i;reg [255:0] captured;
 always @(posedge clk)begin
  if(valid)begin received=received+1;captured=samples;end
  if(gap)gaps=gaps+1;
 end
 task byte_in(input [7:0] v);begin
  @(negedge clk);bd=v;bv=1;@(negedge clk);bv=0;
 end endtask
 task frame(input [7:0] id,input integer sign_base,input [7:0] footer);
  integer c;reg signed [23:0] r;
  begin
   byte_in(8'ha0);byte_in(id);
   for(c=0;c<8;c=c+1)begin r=sign_base*(c+1);byte_in(r[23:16]);byte_in(r[15:8]);byte_in(r[7:0]);end
   repeat(6)byte_in(0);byte_in(footer);
  end
 endtask
 function automatic signed [31:0] uv(input integer raw);
  reg signed [55:0] x;begin x=$signed(raw)*56'sd96000011;uv=(x+56'sd8388608)>>>24;end
 endfunction
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  frame(254,100,8'hc0);frame(255,-200,8'hc0);repeat(3)@(negedge clk);
  if(received!=1)$fatal(1,"missing pair");
  for(i=0;i<4;i=i+1)begin
   if($signed(captured[i*32+:32])!==uv(-200*(i+1)))$fatal(1,"Cyton channel order");
   if($signed(captured[(i+4)*32+:32])!==uv(100*(i+1)))$fatal(1,"Daisy channel order");
  end
  frame(0,300,8'hc0);frame(1,-400,8'hc0);repeat(3)@(negedge clk);
  if(received!=2||seq!=1||gaps!=0)$fatal(1,"sequence wrap");
  frame(4,100,8'hc0);frame(5,100,8'hc0);repeat(3)@(negedge clk);
  if(gaps!=1)$fatal(1,"missing sequence gap");
  frame(6,100,8'hff);frame(7,100,8'hc0);repeat(3)@(negedge clk);
  if(received!=3)$fatal(1,"bad footer must reject pair");
  frame(8,100,8'hc0);byte_in(8'ha0);byte_in(9);repeat(5100)@(negedge clk);
  if(dut.have_even||dut.pos!=0)$fatal(1,"timeout retained stale pair");
  $display("EMOTION RX8 PASS: channel order, signed scaling, wrap, gaps, footer, timeout");$finish;
 end
 initial begin #2000000;$fatal(1,"RX8 timeout");end
endmodule
