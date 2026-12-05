`timescale 1ns/1ps
module tb_dashboard;
 reg clk=0;always #5 clk=~clk;reg rst=0;reg [11:0] x=0;reg [10:0] y=0;
 reg [1:0] page=0,session=0;reg [2:0] state_=0,code=0;reg [23:0] status=24'h0f5200;
 reg [4:0] bright=5'b11111;reg [39:0] luminance={5{8'd255}};wire [23:0] rgb,baseline_rgb,reference_rgb;reg [23:0] metrics=0;
 paged_dashboard dut(clk,rst,x,y,bright,page,session,state_,code,status,rgb,luminance,metrics);
 reference_metrics_dashboard previous_renderer(clk,rst,x,y,bright,page,session,state_,code,status,reference_rgb,luminance,metrics);
 baseline_dashboard baseline(clk,rst,x,y,bright,page,session,state_,code,status,baseline_rgb,luminance);
 integer fd,mode,i,xx,yy,lx,ly,ink;reg [511:0] filename;
 initial begin
  repeat(5)@(negedge clk);rst=1;
  for(mode=0;mode<6;mode=mode+1)begin
   page=mode<3?mode:0;session=page;state_=mode==3?2:mode==4?3:0;bright=mode==5?5'b00000:5'b11111;luminance=mode==5?40'd0:{5{8'd255}};code=0;metrics={7'd65,1'b1,1'b1,1'b1,9'd0,3'd3,2'(mode%3)};if(mode>=3)metrics[16]=0;
   $sformat(filename,"output/dashboard_%0d.ppm",mode);fd=$fopen(filename,"wb");$fwrite(fd,"P6\n1280 720\n255\n");ink=0;
   for(i=0;i<921607;i=i+1)begin
    @(negedge clk);
    if(i>=7)begin
     if(rgb!==reference_rgb)$fatal(1,"background timing refactor changed a pixel");
     xx=(i-7)%1280;yy=(i-7)/1280;lx=1279-xx;ly=719-yy;
     $fwrite(fd,"%c%c%c",rgb[23:16],rgb[15:8],rgb[7:0]);
     if(!((lx>=64&&lx<372&&ly>=482&&ly<650)||(lx>=908&&lx<1216&&ly>=482&&ly<650))&&rgb!==baseline_rgb)$fatal(1,"baseline pixels changed at %d,%d",lx,ly);
     if(rgb==(mode==5?24'hFFFFFF:24'h080808))ink=ink+1;
     if(lx==500&&ly==82&&rgb!==(mode==5?24'h000000:24'hffffff))$fatal(1,"top stimulus background");
     if(lx==920&&ly==300&&rgb!==(mode==5?24'h000000:24'hffffff))$fatal(1,"target background");
     if(lx==500&&ly==300&&rgb!==(page==0?(bright[4]?24'hffffff:24'h000000):24'h0D1825))$fatal(1,"center target missing/covered or visible on four-target page");
     if(lx==1000&&ly==60&&rgb!==24'h0D1825)$fatal(1,"old upper-right 17Hz box still visible");
    end
    x=1279-(i%1280);y=719-(i/1280);
   end
   $fclose(fd);if(ink<1000)$fatal(1,"blank icons/text");
  end
  $display("DASHBOARD PASS: six full frames, center bright/dark geometry, three pages, icons, Chinese text and recognition states");$finish;
 end
 initial begin #100000000;$fatal(1,"dashboard timeout");end
endmodule
