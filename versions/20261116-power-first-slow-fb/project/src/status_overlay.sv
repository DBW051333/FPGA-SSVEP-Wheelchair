// Five-stage text composition; base_rgb is the unchanged renderer's 3-stage RGB.
// status[1:0] emotion label; [4:2] state; [7:5] SSVEP code;
// [10:8] battery; [13:11] speed; [14] muted; [15] SOS;
// [19:16] valid(battery,speed,mute,SOS); [20] DEMO.
module status_overlay(input wire clk,rst_n,input wire [11:0] x,
 input wire [10:0] y,input wire [23:0] status,input wire [23:0] base_rgb,
 output reg [23:0] rgb);
 (* syn_romstyle="block_rom" *) reg [15:0] font[0:4095];initial $readmemh("assets/status_font.hex",font);
 function automatic [7:0] text_char(input integer text_id,input integer position);
  begin case(text_id*32+position)
`include "status_text.vh"
   default:text_char=0;
  endcase end
 endfunction
 reg [7:0] ch;integer lx,ly,scale,text_id,position;
 reg [23:0] color,ink_color;reg enabled,valid_text;
 wire [2:0] battery=status[10:8],speed=status[13:11],emotion_state=status[4:2];
 wire [1:0] emotion_label=status[1:0];wire [3:0] valid=status[19:16];
 reg [7:0] ch0,ch1;reg [3:0] row0,row_coord1,col0,col1,col2;
 reg [4:0] text_id0,position0;reg lookup0;
 reg en0,en1,en2,en3,text0,text1,text2,ink3;
 reg [15:0] row2;reg [23:0] bg0,bg1,bg2,bg3,fg0,fg1,fg2,fg3,base_delay;
 always @*begin
  ch=0;lx=0;ly=0;scale=1;text_id=-1;position=0;
  color=24'h101820;ink_color=24'hE8F0F8;enabled=0;valid_text=0;
  // Static status header remains outside all four stimulus rectangles.
  if(y<34)begin
   enabled=1;color=24'h1A2B3C;
   if(y>=8&&y<24)begin
    ly=y-8;
    if(x>=24&&x<72)begin text_id=0;lx=x-24;end
    if(x>=88&&x<104)begin
     ch=valid[0]&&battery>=1&&battery<=5?8'd16+battery:8'd13;lx=x-88;valid_text=1;
    end
    if(x>=112&&x<144)begin ch=x<128?8'd15:8'd21;lx=(x-112)%16;valid_text=1;end
    if(x>=224&&x<272)begin text_id=1;lx=x-224;end
    if(x>=288&&x<304)begin
     ch=valid[1]&&speed>=1&&speed<=5?8'd16+speed:8'd13;lx=x-288;valid_text=1;
    end
    if(x>=312&&x<344)begin ch=x<328?8'd15:8'd21;lx=(x-312)%16;valid_text=1;end
    if(x>=424&&x<472)begin text_id=2;lx=x-424;end
    if(x>=488&&x<520)begin text_id=!valid[2]?4:status[14]?5:6;lx=x-488;end
    if(x>=624&&x<688)begin text_id=3;lx=x-624;end
    if(x>=704&&x<736)begin text_id=!valid[3]?4:status[15]?5:6;lx=x-704;
     if(valid[3]&&status[15])ink_color=24'hFF7070;end
    if(x>=896&&x<1184)begin text_id=status[20]?17:20;lx=x-896;ink_color=24'hFFD080;end
   end
  end
  // Central non-flickering panel. Existing target positions/frequencies unchanged.
  if(x>=352&&x<928&&y>=260&&y<500)begin
   enabled=1;color=24'h152536;scale=2;
   if(y>=276&&y<308&&x>=432&&x<848)begin text_id=status[20]?7:18;lx=x-432;ly=y-276;end
   if(y>=328&&y<360&&x>=480&&x<800)begin
    text_id=emotion_state==3?(emotion_label==0?8:emotion_label==1?9:10):
     emotion_state==5?19:emotion_state==0?11:emotion_state==1?12:emotion_state==2?13:14;
    lx=x-480;ly=y-328;ink_color=emotion_state==3?24'h78DFC2:24'hBECBDC;
   end
   if(y>=388&&y<420&&x>=400&&x<592)begin text_id=15;lx=x-400;ly=y-388;end
   if(y>=388&&y<420&&x>=608&&x<800)begin
    ly=y-388;lx=(x-608)%32;position=(x-608)/32;valid_text=1;
    case(position)
     0:ch=status[7:5]>=3?8'd17:0;
     1:case(status[7:5])1:ch=23;2:ch=25;3:ch=17;4:ch=21;default:ch=13;endcase
     3:ch=40;4:ch=90;default:ch=0;
    endcase
   end
   if(y>=456&&y<472&&x>=496&&x<784)begin scale=1;text_id=status[20]?16:21;lx=x-496;ly=y-456;end
  end
  if(text_id>=0)begin position=scale==2?(lx>>5):(lx>>4);valid_text=1;end
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin
   ch0<=0;ch1<=0;row0<=0;row_coord1<=0;col0<=0;col1<=0;col2<=0;row2<=0;
   text_id0<=0;position0<=0;lookup0<=0;
   en0<=0;en1<=0;en2<=0;en3<=0;text0<=0;text1<=0;text2<=0;ink3<=0;
   bg0<=0;bg1<=0;bg2<=0;bg3<=0;fg0<=0;fg1<=0;fg2<=0;fg3<=0;rgb<=0;base_delay<=0;
  end else begin
   ch0<=ch;row0<=scale==2?(ly>>1):ly;col0<=scale==2?(lx>>1):lx;
   lookup0<=text_id>=0;text_id0<=text_id;position0<=position;
   en0<=enabled;text0<=valid_text;bg0<=color;fg0<=ink_color;
   ch1<=lookup0?text_char(text_id0,position0):ch0;row_coord1<=row0;col1<=col0;
   en1<=en0;text1<=text0;bg1<=bg0;fg1<=fg0;
   row2<=font[{ch1,row_coord1}];col2<=col1;en2<=en1;text2<=text1;bg2<=bg1;fg2<=fg1;
   ink3<=text2&&row2[15-col2];en3<=en2;bg3<=bg2;fg3<=fg2;
   base_delay<=base_rgb;rgb<=en3?(ink3?fg3:bg3):base_delay;
  end
endmodule
