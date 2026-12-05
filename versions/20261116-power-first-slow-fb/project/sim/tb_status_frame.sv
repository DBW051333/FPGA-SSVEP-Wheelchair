`timescale 1ns/1ps
module tb_status_frame;
 reg clk=0;always #5 clk=~clk;reg rst_n=0;reg [11:0] x=0;reg [10:0] y=0;
 reg [23:0] status=0;wire [23:0] base_rgb,rgb;
 ssvep_renderer base(clk,rst_n,x,y,4'b0101,base_rgb);
 status_overlay overlay(clk,rst_n,x,y,status,base_rgb,rgb);
 integer xx,yy,fd,mode,i;reg [511:0] filename;
 // Four-cycle overlay latency; only pixels fed at least four cycles ago are captured.
 reg [23:0] pixel_history[0:4];reg [23:0] base_history,base_history2;
 reg [11:0] xhist[0:4];reg [10:0] yhist[0:4];
 reg inside_history[0:4];
 integer pixels,ink_count;
 initial begin
  repeat(5)@(negedge clk);rst_n=1;
  for(mode=0;mode<3;mode=mode+1)begin
   // Preview 0: unknown hardware. Preview 1/2: injected status, never physical IO.
   status=0;status[20]=mode!=0;status[4:2]=mode==0?5:3;status[1:0]=mode==1?0:2;
   status[7:5]=3;
   if(mode!=0)begin status[19:16]=15;status[10:8]=mode==1?1:5;
    status[13:11]=mode==1?5:1;status[14]=mode==1;status[15]=mode==2;end
   $sformat(filename,"output/status_preview_%0d.ppm",mode);fd=$fopen(filename,"w");
   $fdisplay(fd,"P3\n1280 720\n255");pixels=0;ink_count=0;
   for(i=0;i<5;i=i+1)begin xhist[i]=0;yhist[i]=0;inside_history[i]=1;end
   for(i=0;i<921605;i=i+1)begin
    @(negedge clk);
    if(i>=5)begin
     $fdisplay(fd,"%0d %0d %0d",rgb[23:16],rgb[15:8],rgb[7:0]);pixels=pixels+1;
     if(rgb===24'hE8F0F8)ink_count=ink_count+1;
     if(!inside_history[4]&&rgb!==base_history2)$fatal(1,"stimulus changed at %d,%d",xhist[4],yhist[4]);
    end
    base_history2=base_history;base_history=base_rgb;
    for(xx=4;xx>0;xx=xx-1)begin xhist[xx]=xhist[xx-1];yhist[xx]=yhist[xx-1];inside_history[xx]=inside_history[xx-1];end
    x=(i%1280);y=(i/1280);xhist[0]=x;yhist[0]=y;
    inside_history[0]=y<34||(x>=352&&x<928&&y>=260&&y<500);
   end
   $fclose(fd);if(pixels!=921600||ink_count<1000)$fatal(1,"blank/incomplete overlay");
  end
  $display("STATUS FRAME PASS: 3 complete frames, unknown/levels/mute/SOS/emotion, preserved stimuli");$finish;
 end
endmodule
