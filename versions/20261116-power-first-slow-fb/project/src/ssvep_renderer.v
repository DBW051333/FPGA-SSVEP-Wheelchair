// Four 224x160 targets and non-flickering frequency labels. Three-stage RGB.
module ssvep_renderer(input clk,rst_n,input [11:0] x,input [10:0] y,
 input [3:0] bright,output reg [23:0] rgb);
 function [34:0] glyph(input [7:0] ch);
  begin case(ch)
   8'd49:glyph=35'b00100011000010000100001000010001110;
   8'd53:glyph=35'b11111100001000011110000010000111110;
   8'd55:glyph=35'b11111000010001000100010000100001000;
   8'd57:glyph=35'b01110100011000101111000010000101110;
   8'd72:glyph=35'b10001100011000111111100011000110001;
   8'd122:glyph=35'b00000000001111100010001000100011111;
   default:glyph=0;
  endcase end
 endfunction
 reg [23:0] color,p0,p1;reg [7:0] ch,s1_char;reg [5:0] s1_index;
 reg s1_valid,s2_ink;wire [34:0] s1_bitmap=glyph(s1_char);
 integer lx,ly,col,row,index;
 always @*begin
  color=24'h101820;lx=-1;ly=-1;index=-1;ch=32;col=0;row=0;
  // Static borders do not encode any predicted/ground-truth target.
  if(x>=524&&x<756&&y>=36&&y<204)begin color=24'h557080;
   if(x>=528&&x<752&&y>=40&&y<200)color=bright[0]?24'hFFFFFF:24'h080808;end
  if(x>=524&&x<756&&y>=516&&y<684)begin color=24'h557080;
   if(x>=528&&x<752&&y>=520&&y<680)color=bright[1]?24'hFFFFFF:24'h080808;end
  if(x>=92&&x<324&&y>=276&&y<444)begin color=24'h557080;
   if(x>=96&&x<320&&y>=280&&y<440)color=bright[2]?24'hFFFFFF:24'h080808;end
  if(x>=956&&x<1188&&y>=276&&y<444)begin color=24'h557080;
   if(x>=960&&x<1184&&y>=280&&y<440)color=bright[3]?24'hFFFFFF:24'h080808;end
  if(x>=592&&x<688&&y>=212&&y<240)begin lx=x-592;ly=y-212;index=0;end
  if(x>=592&&x<688&&y>=688&&y<716)begin lx=x-592;ly=y-688;index=1;end
  if(x>=160&&x<256&&y>=452&&y<480)begin lx=x-160;ly=y-452;index=2;end
  if(x>=1024&&x<1120&&y>=452&&y<480)begin lx=x-1024;ly=y-452;index=3;end
  if(index>=0)begin
   if(lx<24)begin col=lx>>2;if(index>=2)ch=49;end
   else if(lx<48)begin col=(lx-24)>>2;case(index)0:ch=55;1:ch=57;2:ch=49;3:ch=53;endcase end
   else if(lx<72)begin col=(lx-48)>>2;ch=72;end
   else begin col=(lx-72)>>2;ch=122;end
   row=ly>>2;
  end
 end
 // Geometry/character selection, glyph lookup, final composition are separate.
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin p0<=0;p1<=0;rgb<=0;s1_char<=32;s1_index<=0;s1_valid<=0;s2_ink<=0;end
  else begin
   p0<=color;s1_char<=ch;s1_index<=row*5+col;s1_valid<=index>=0&&col<5&&row<7;
   p1<=p0;s2_ink<=s1_valid&&s1_bitmap[34-s1_index];
   rgb<=s2_ink?24'hF0F0F0:p1;
  end
endmodule
