`timescale 1ns/1ps
// Reconstruct a complete image from the serialized pins, rather than the RGB bus.
// A test-only fifth serializer carries pixel tags to identify pipeline latency
// independently of the often-repeated colors and blanking control symbols.
module tb_frame;
 reg clk=0,rst_n=0;always #10 clk=~clk;
 wire [3:0] led;wire oe,cp,cn;wire [2:0] dp,dn;
 fusion_top dut(.clk(clk),.rst_n(rst_n),.key_n(2'b11),.receiver_rx(1'b1),
 .receiver_tx(),.panel_view_n(1'b1),.page_next_n(1'b1),.sw_n(6'd0),.mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),.led(led),.hdmi_oe(oe),
 .tmds_clk_p(cp),.tmds_clk_n(cn),.tmds_data_p(dp),.tmds_data_n(dn));
 GSR GSR(.GSRI(1'b1));
 reg [9:0] tag=0;
 wire tag_p,tag_n;
 tmds_lane tag_lane(dut.pclk,dut.fclk,dut.serializer_reset,tag,tag_p,tag_n);
 reg [9:0] stamps[0:15],er[0:15],eg[0:15],eb[0:15];
 reg [23:0] pixels[0:15],previous_rgb=0;
 reg active[0:15],previous_de=0;
 integer slot;
 always @(posedge dut.pclk or negedge dut.pixel_rst_n)
  if(!dut.pixel_rst_n) begin tag=0;previous_rgb=0;previous_de=0;end
  else begin
   slot=tag[3:0];stamps[slot]=tag;
   er[slot]=dut.tx.r;eg[slot]=dut.tx.g;eb[slot]=dut.tx.b;
   pixels[slot]=previous_rgb;active[slot]=previous_de;
   previous_rgb=dut.rgb;previous_de=dut.de_pipe[7];
   // Nonblocking update makes the tag captured by OSER10 equal to the slot above.
   tag<=tag+1'b1;
  end
 reg [9:0] got_tag,got_r,got_g,got_b,got_clock;
 reg [23:0] decoded;
 integer bitno,count=0,words=0,fd;reg capture=0,passed=0;
 function [7:0] decode(input [9:0] symbol);
  reg [7:0] qm,data;integer i;
  begin
   qm=symbol[9]?~symbol[7:0]:symbol[7:0];data[0]=qm[0];
   for(i=1;i<8;i=i+1) data[i]=qm[i]^qm[i-1]^!symbol[8];
   decode=data;
  end
 endfunction
 task receive_word;
  begin
   @(negedge cp);#0.05;
   got_tag[0]=tag_p;got_r[0]=dp[2];got_g[0]=dp[1];got_b[0]=dp[0];got_clock[0]=cp;
   for(bitno=1;bitno<10;bitno=bitno+1) begin
    @(dut.fclk);#0.05;
    got_tag[bitno]=tag_p;got_r[bitno]=dp[2];got_g[bitno]=dp[1];got_b[bitno]=dp[0];got_clock[bitno]=cp;
    if(dp!==~dn||cp!==~cn||tag_p!==~tag_n) $fatal(1,"output polarity");
   end
   if(got_clock!==10'b1111100000) $fatal(1,"clock word");
  end
 endtask
 initial begin
  #100;rst_n=1;wait(dut.pixel_rst_n);
  fd=$fopen("output/board_frame.ppm","w");$fdisplay(fd,"P3\n1280 720\n255");
  wait(dut.frame_tick);capture=1;
 end
 initial begin
  wait(dut.pixel_rst_n);repeat(20) @(negedge dut.pclk);
  while(count<921600) begin
   receive_word;slot=got_tag[3:0];
   if(stamps[slot]!==got_tag) $fatal(1,"pixel tag/history mismatch");
   if(got_r!==er[slot]||got_g!==eg[slot]||got_b!==eb[slot])
    $fatal(1,"serialized RGB/control mismatch at word %d",words);
   if(active[slot]) begin
    decoded={decode(got_r),decode(got_g),decode(got_b)};
    if(decoded!==pixels[slot]) $fatal(1,"decoded pixel mismatch");
    if(capture) begin
     $fdisplay(fd,"%0d %0d %0d",decoded[23:16],decoded[15:8],decoded[7:0]);count=count+1;
    end
   end
   words=words+1;
  end
  $fclose(fd);$display("FRAME PASS: actual TMDS pins decoded, 921600 pixels, %0d RGB/control words checked",words);passed=1;$finish;
 end
 initial begin #40000000;$fatal(1,"integrated TMDS frame timeout");end
endmodule
