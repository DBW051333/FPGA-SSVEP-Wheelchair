`timescale 1ns/1ps
module tb_live_logic;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,tick=0;wire [4:0] bright;
 ssvep_stimulus stimulus(.clk(clk),.rst_n(rst_n),.frame_tick(tick),.bright(bright),.luminance());
 reg [2:0] code=0;wire ds,sclk,rclk;
 ssvep_segments #(.SCAN_CYCLES(128),.HALF_BIT_CYCLES(2)) display(clk,rst_n,code,ds,sclk,rclk);
 integer edges[0:4],onframes[0:4],prev[0:4];integer n,k,c;
 reg [15:0] shifted=0;integer bits=0,latches=0;reg [7:0] seen[0:7];
 always @(posedge sclk)begin shifted={shifted[14:0],ds};bits=bits+1;end
 always @(posedge rclk)begin
  if(bits!=16)$fatal(1,"595 transfer has %0d bits",bits);
  bits=0;latches=latches+1;
  case(shifted[7:0])
   1:seen[0]=shifted[15:8];2:seen[1]=shifted[15:8];4:seen[2]=shifted[15:8];8:seen[3]=shifted[15:8];
   16:seen[4]=shifted[15:8];32:seen[5]=shifted[15:8];64:seen[6]=shifted[15:8];128:seen[7]=shifted[15:8];
   default:$fatal(1,"595 digit selection not one-hot");
  endcase
 end
 function [7:0] pattern(input integer value);
  case(value)1:pattern=8'hF9;5:pattern=8'h92;7:pattern=8'hF8;9:pattern=8'h90;
   14:pattern=8'hBF;default:pattern=8'hFF;endcase
 endfunction
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  for(k=0;k<5;k=k+1)begin edges[k]=0;onframes[k]=0;prev[k]=bright[k];end
  for(n=0;n<1200;n=n+1)begin
   @(negedge clk);tick=1;@(negedge clk);tick=0;
   for(k=0;k<5;k=k+1)begin
    if(bright[k]&&!prev[k])edges[k]=edges[k]+1;
    if(bright[k])onframes[k]=onframes[k]+1;prev[k]=bright[k];
   end
  end
  if(edges[0]!=140||edges[1]!=180||edges[2]!=220||edges[3]!=300||edges[4]!=340)$fatal(1,"frequency count mismatch");
  for(k=0;k<5;k=k+1)if(onframes[k]!=600)$fatal(1,"stimulus duty count mismatch");
  for(c=0;c<5;c=c+1)begin
   @(negedge clk);code=c;repeat(3500)@(negedge clk);
   for(k=0;k<8;k=k+1)begin
    if(c==0)begin if(seen[k]!==pattern(k<4?14:15))$fatal(1,"none glyph mismatch %0d",k);end
    else if(k==0)begin
     case(c)1:n=7;2:n=9;3:n=1;4:n=5;endcase
     if(seen[k]!==pattern(n))$fatal(1,"units glyph mismatch %0d",c);
    end else if(k==1&&c>=3)begin if(seen[k]!==pattern(1))$fatal(1,"tens glyph mismatch");end
    else if(seen[k]!==pattern(15))$fatal(1,"unused digit not blank");
   end
  end
  $display("LIVE LOGIC PASS: 20s five frequencies, 50pct duty, 595 decoding none/7/9/11/15 (%0d latches)",latches);$finish;
 end
 initial begin #10000000;$fatal(1,"test timeout");end
endmodule
